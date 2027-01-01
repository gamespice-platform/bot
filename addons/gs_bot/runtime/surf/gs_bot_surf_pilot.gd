class_name GSBotSurfPilot
extends "gs_bot_surf_pilot_cache.gd"

## Rides a surf ramp from what [GSBotSurfPlanner] found: it does what the nearest remembered
## state did, and looks a second and a half ahead before trusting that.
##
## The cache is every tick of every planned ride ([method nearest] finds the entry closest in
## position plus velocity times a quarter of a second); [member tracking] repairs a sparse
## cache; the veto runs the policy [member horizon] ticks ahead and swaps in a surviving action;
## [member rolling] keeps that future instead of recomputing it. Numbers and reasoning:
## docs/surfing.md, "The pilot".
##
## A simulator is duck typed (GameSpice Player Controller's [code]GSFpsSimulator[/code]):
## `step(state, command) -> int`, `command(yaw, move, jump)`, `delta`; states have
## `position`, `velocity`, `duplicate_state()`. So this addon names no other.
## Where it also has `advance(state, policy, ticks, first, held, reference, path) -> PackedFloat64Array` the futures run
## in gs-sim, many ticks a call (docs/surfing.md, "The pilot").
## The cache, its lookup and the actions are in gs_bot_surf_pilot_cache.gd, split out for file size.

# No log channel: the game that rides says what happened.

## The turn of a subclass with hooks of its own, and the ask for the native pilot (gs-sim; holds nothing).
static var _hooks: RefCounted = GSNativeHooks.make(&"GSSimSurfHooks", "surf bots do not ride")

## The simulator tracking and the veto run on. Without one the pilot only copies actions.
var sim: Variant = null
## `func(state) -> float`, higher is further along. The course's [code]score[/code].
var score: Callable = Callable()

## Ticks each tracked action is held, and whether to track at all.
var track_every: int = 8
var tracking: bool = false
## How often a fresh future is asked for, how far ahead it looks (ticks), and whether it is
## kept and extended instead (see the class notes). [member horizon] 0 turns the veto off.
var check_every: int = 24
var horizon: int = 192
var rolling: bool = true
## Most simulator steps one tick spends on a fresh forecast (0 = all of it in one tick). The rest
## resumes on the next ticks and the veto is judged once the forecast completes.
var forecast_budget: int = 24
## The same for a veto (up to eight futures, about 2,000 steps, ~300 ms in one tick).
## The veto starts the ticks it will be late ahead of the real state; 0 runs it all in one tick. 40 (it was 48) takes five riders on surf_ski_2 from about 24 to about 20 ms tick p95 with as many rides landed; 32 was cheaper again but landed fewer (its answer comes later).
## See docs/surfing.md.
var veto_budget: int = 40

## Statistics: futures run afresh, vetoes taken, how many of those found no way out, and how
## often a kept forecast stopped matching.
var checks: int = 0
var vetoes: int = 0
var hopeless: int = 0
var resyncs: int = 0
## Simulated ticks spent looking ahead (the forecast, or the plain check's future) and spent on
## vetoes (every action's future when the policy's falls): the run-time cost, split.
var lookahead_ticks: int = 0
var veto_ticks: int = 0

# What the last future scored: its score when it survived, else the ticks it lasted.
var _future_score := 0.0
# A scripted pilot's forecast, veto and held action between turns (gs-sim's; made on its first turn).
var _turns: RefCounted = null

## The simulator [member _ahead_ok] was asked of.
var _ahead_sim: Variant = null
var _ahead_ok: bool = false
# This ride's native pilot, whether it was asked for, whether a subclass decides in script instead, the simulator it
# rides on and the counters before it.
var _drive: RefCounted = null
var _drive_asked: bool = false
var _scripted: bool = false
var _drive_sim: Variant = null
var _drive_base: PackedInt64Array = PackedInt64Array([0, 0, 0, 0, 0, 0])


## Uses [param other]'s cache, without copying it: many bots riding one ramp share one lookup.
## Neither may load into it afterwards (reload makes new arrays, so the other keeps the old).
# hot-script: rules runs once at load or setup. Per-tick work here: WRITE IT IN RUST.
func share_cache(other: GSBotSurfPilot) -> GSBotSurfPilot:
	entries = other.entries
	_ride_end = other._ride_end
	reference_yaw = other.reference_yaw
	_index = other._index
	return self


# Riding.

## Start over (a new ride): nothing held, no forecast.
# hot-script: rules runs once at load or setup: once a ride. Per-tick work here: WRITE IT IN RUST.
func reset() -> void:
	_drive = null
	_drive_asked = false
	_scripted = false
	_turns = null


## The action the nearest remembered state took, or 0 (coast) with no entries.
func policy(state: Variant) -> int:
	var i := nearest(state)
	return 0 if i < 0 else int(entries[i * STRIDE + 6])


## This tick's action for a player in [param state]. Call once a tick, in order. The ride is gs-sim's
## ([code]GSSimSurfPilot[/code]); without one (no entries, or a simulator that has no native pilot) it copies actions.
# native-twin: GSSimSurfHooks.act
func action(state: Variant) -> int:
	return _hooks.act(self, state)


## The command of [param held] (-1: the policy's action) for a simulated state, for a tick the script must run.
# hot-script: a tick the motor has no native answer for
func _command_ahead(s: Variant, held: int) -> Object:
	return command_for(sim, held if held >= 0 else policy(s), s, reference_yaw)


# hot-script: the course's own score, once a simulated future
func _worth(s: Variant) -> float:
	return float(score.call(s)) if score.is_valid() else 0.0  # perf-lint: allow dynamic_call the course's injected score


## This tick's command for a player in [param state], the view along the heading.
func command(state: Variant) -> Object:
	return GSSimRideHarvest.command(self, state)


## Rides from [param start] (not changed) on [param ride_sim] for at most [param max_ticks].
## Returns `{"event": int, "ticks": int, "trail": Array}`, the trail a copy of the state every
## [param keep_every] ticks (the first is the start), which is where the planner's repair starts
## looking from.
func ride(start: Variant, ride_sim: Variant, max_ticks: int, keep_every: int = 16) -> Dictionary:
	reset()
	var s: Variant = start.duplicate_state()
	var trail: Array = []
	var event := 0
	var t := 0
	while t < max_ticks and event == 0:
		if t % keep_every == 0:
			trail.append(s.duplicate_state())
		event = ride_sim.step(s, command_for(ride_sim, action(s), s, reference_yaw))
		t += 1
	return {"event": event, "ticks": t, "trail": trail}


# The future.

## Runs the policy [param ticks] ahead from a copy of [param state], first holding
## [param first] for [member check_every] ticks when it is not -1. Returns
## `[survived: bool, score (survived) or ticks survived (fell)]`.
func future(state: Variant, first: int, ticks: int) -> Array:
	var survived: bool = _hooks.survives(self, state, first, ticks)
	return [survived, _future_score]


func describe() -> Dictionary:
	return {"entries": size(), "tracking": tracking, "horizon": horizon, "rolling": rolling,
		"checks": checks, "vetoes": vetoes, "hopeless": hopeless, "resyncs": resyncs,
		"lookahead_ticks": lookahead_ticks, "veto_ticks": veto_ticks}


func describe_lines() -> PackedStringArray:
	var d := describe()
	return PackedStringArray(["surf pilot  %d entries, horizon %d%s; %d futures, %d vetoes (%d hopeless), %d resyncs" % [
		d["entries"], d["horizon"], " rolling" if rolling else "", d["checks"], d["vetoes"], d["hopeless"], d["resyncs"]]])
