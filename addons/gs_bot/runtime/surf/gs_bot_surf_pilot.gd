class_name GSBotSurfPilot
extends "gs_bot_surf_pilot_cache.gd"

## Rides a surf ramp from what [GSBotSurfPlanner] found: it does what the nearest remembered
## state did, and looks a second and a half ahead before trusting that.
##
## The cache is every tick of every planned ride ([method nearest] finds the entry closest in
## position plus velocity times [constant VELOCITY_SECONDS]); [member tracking] repairs a sparse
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

var _override: int = -1
var _override_left: int = 0
var _tracked: int = -1
var _tracked_left: int = 0
var _following: int = -1
var _tick: int = 0

# The kept forecast: positions and velocities after each future tick from _pred_head on, the
# state at its far end and how many override ticks that end still had to run.
var _pred_p: PackedVector3Array = PackedVector3Array()
var _pred_v: PackedVector3Array = PackedVector3Array()
var _pred_head: int = 0
var _end: Variant = null
var _end_override: int = -1
var _end_override_left: int = 0
var _end_event: int = 0
var _cooldown: int = 0
var _hopeless_streak: int = 0
var _forecast_tick: int = -1000
var _fc_left: int = 0
var _fc_pending: bool = false
# A veto in progress: the state it started from, the action being tried, that action's future so
# far and the best found.
var _vt_pending: bool = false
var _vt_state: Variant = null
var _vt_a: int = 0
var _vt_s: Variant = null
var _vt_t: int = 0
var _vt_best: int = -1
var _vt_best_score: float = -INF
# What the last _survives scored: its score when it survived, else the ticks it lasted.
var _future_score := 0.0
var _vt_longest: int = -1
var _vt_longest_t: float = -1.0

## What a subclass may define for itself: a future's ticks then stay in script.
const AHEAD_HOOKS: PackedStringArray = ["policy", "command_for", "heading_of", "nearest"]
## Where [code]advance[/code]'s answer keeps the path: six values a tick.
const AHEAD_PATH := 55
## Whether futures may run in gs-sim, and the simulator [member _ahead_ok] was asked of.
var native_ahead: bool = true
var _ahead_sim: Variant = null
var _ahead_ok: bool = false
## Whether the whole pilot may run in gs-sim ([code]GSSimSurfPilot[/code]), where the simulator has `native_pilot`.
var native_drive: bool = true
## What a subclass may define for itself beside [constant AHEAD_HOOKS]: the pilot then stays in script.
const DRIVE_HOOKS: PackedStringArray = ["_keep_forecast", "_forecast", "_judge", "_veto", "_veto_run", "_veto_apply", "_run"]
# This ride's native pilot (null: script), whether it was asked for, the simulator it rides on and the counters before it.
var _drive: RefCounted = null
var _drive_asked: bool = false
var _drive_sim: Variant = null
var _drive_base: PackedInt64Array = PackedInt64Array([0, 0, 0, 0, 0, 0])
# What the last tick _run ran ended in.
var _ran_event: int = 0


## Uses [param other]'s cache, without copying it: many bots riding one ramp share one lookup.
## Neither may load into it afterwards (reload makes new arrays, so the other keeps the old).
func share_cache(other: GSBotSurfPilot) -> GSBotSurfPilot:
	entries = other.entries
	_ride_end = other._ride_end
	_grid = other._grid
	_coarse = other._coarse
	_near = other._near
	_rings = other._rings
	_shells = other._shells
	_sparse = other._sparse
	reference_yaw = other.reference_yaw
	_index = other._index if _native_lookup() else null
	return self


func _stock_script() -> Script:
	return GSBotSurfPilot


## Whether the ridden state has [code]is_grounded[/code]: -1 until asked, again after [method reset].
var _grounded_api: int = -1


# Riding.

## Start over (a new ride): nothing held, no forecast.
func reset() -> void:
	_override = -1
	_override_left = 0
	_tracked = -1
	_tracked_left = 0
	_following = -1
	_tick = 0
	_cooldown = 0
	_hopeless_streak = 0
	_forecast_tick = -1000
	_vt_pending = false
	_vt_state = null
	_grounded_api = -1
	_drive = null
	_drive_asked = false
	_drop_forecast()


## The action the nearest remembered state took, or 0 (coast) with no entries.
func policy(state: Variant) -> int:
	var i := nearest(state)
	return 0 if i < 0 else int(entries[i * STRIDE + 6])


## This tick's action for a player in [param state]. Call once a tick, in order.
# native-twin: GSSimSurfPilot.turn
func action(state: Variant) -> int:
	if not _drive_asked:
		_open_drive()
	if _drive != null:
		var driven := _driven(state)
		if driven >= 0:
			return driven
	if _vt_pending:
		_veto_run()
		if not _vt_pending and rolling:
			_forecast(state, _override, _override_left)
	elif sim != null and horizon > 0 and not tracking:
		if rolling:
			_keep_forecast(state)
		elif _override_left <= 0 and _tick % check_every == 0:
			_check(state)
	elif sim != null and horizon > 0 and _override_left <= 0 and _tick % check_every == 0:
		_check(state)
	_tick += 1
	if _cooldown > 0:
		_cooldown -= 1
	if _override_left > 0:
		_override_left -= 1
		return _override
	if tracking and sim != null:
		if _tracked_left <= 0:
			_tracked = _track(state)
			_tracked_left = track_every
		_tracked_left -= 1
		return _tracked
	return policy(state)


## Asks for this ride's native pilot, once a ride: the rolling veto with nothing of it a subclass's own.
# hot-script: once a ride
func _open_drive() -> void:
	_drive_asked = true
	if (
		not native_drive or not native_ahead or not rolling or tracking or horizon <= 0 or sim == null or _index == null
		or not _advances() or not (sim as Object).has_method(&"native_pilot")  # perf-lint: allow dynamic_call once a ride
		or GSNativeHooks.overridden(self, GSBotSurfPilot, DRIVE_HOOKS, "the surf pilot")
	):
		return
	_drive_sim = sim
	_drive = sim.native_pilot(_index, PackedInt64Array([horizon, check_every, forecast_budget, veto_budget]), reference_yaw)  # perf-lint: allow alloc once a ride
	_drive_base = PackedInt64Array([checks, vetoes, hopeless, resyncs, lookahead_ticks, veto_ticks])  # perf-lint: allow alloc once a ride


## This tick's action from the native pilot, the counters kept in step; -1 when the rest of the ride is the script's.
# native-twin: GSSimSurfPilot.turn
func _driven(state: Variant) -> int:
	if native_ahead and is_same(sim, _drive_sim):
		var r: PackedFloat64Array = sim.pilot_turn(_drive, state, _command_ahead, _worth)
		if not r.is_empty():
			checks = _drive_base[0] + int(r[1])
			vetoes = _drive_base[1] + int(r[2])
			hopeless = _drive_base[2] + int(r[3])
			resyncs = _drive_base[3] + int(r[4])
			lookahead_ticks = _drive_base[4] + int(r[5])
			veto_ticks = _drive_base[5] + int(r[6])
			return int(r[0])
	_drive = null
	return -1


## The command of [param held] (-1: the policy's action) for a simulated state, for a tick the script must run.
# hot-script: a tick the motor has no native answer for
func _command_ahead(s: Variant, held: int) -> Object:
	return command_for(sim, held if held >= 0 else policy(s), s, reference_yaw)


# hot-script: the course's own score, once a simulated future
func _worth(s: Variant) -> float:
	return float(score.call(s)) if score.is_valid() else 0.0  # perf-lint: allow dynamic_call the course's injected score


## This tick's command for a player in [param state], the view along the heading.
func command(state: Variant) -> Object:
	return command_for(sim, action(state), state, reference_yaw)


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
	var survived := _survives(state, first, ticks)
	return [survived, _future_score]  # perf-lint: allow alloc public answer; the pilot's own check reads _survives


## [method future] without building its answer: whether it survived, the score left in [member _future_score].
# native-twin: GSSimAhead.run
func _survives(state: Variant, first: int, ticks: int) -> bool:
	var s: Variant = state.duplicate_state()
	var t := 0
	while t < ticks:
		var ran := _run(s, ticks - t, first, check_every - t if first >= 0 else 0)
		t += ran
		if first >= 0:
			veto_ticks += ran
		else:
			lookahead_ticks += ran
		if _ran_event == GSBotSurfCourse.EVENT_GOAL:
			_future_score = INF
			return true
		if _ran_event != GSBotSurfCourse.EVENT_NONE:
			_future_score = float(t - 1)
			return false
	_future_score = float(score.call(s)) if score.is_valid() else 0.0  # perf-lint: allow dynamic_call the planner's injected score
	return true


## Runs [param s] on, [param first] held its next [param held] ticks, then the policy: up to [param ticks] in one native
## call, else one here. Returns the ticks run, the last one's event in [member _ran_event]; [param keep] stores the path.
# native-twin: GSSimAhead.run
func _run(s: Variant, ticks: int, first: int, held: int, keep: bool = false) -> int:
	if native_ahead and _index != null and _advances():
		var r: PackedFloat64Array = sim.advance(s, _index, ticks, first if held > 0 else -1, maxi(held, 0), reference_yaw, keep)
		if not r.is_empty():
			if keep:
				for o in range(AHEAD_PATH, r.size(), 6):
					_pred_p.append(Vector3(r[o], r[o + 1], r[o + 2]))
					_pred_v.append(Vector3(r[o + 3], r[o + 4], r[o + 5]))
			_ran_event = maxi(int(r[0]), GSBotSurfCourse.EVENT_NONE)
			return int(r[1])
	_ran_event = sim.step(s, command_for(sim, first if held > 0 else policy(s), s, reference_yaw))
	if keep:
		_push(s)
	return 1


## Whether [member sim] runs whole futures and nothing they replace is a subclass's own; asked once a simulator.
# hot-script: a cached answer; the checks run once per simulator
func _advances() -> bool:
	if not is_same(_ahead_sim, sim):
		_ahead_sim = sim
		_ahead_ok = (
			(sim as Object).has_method(&"advance") and _index.has_method(&"set_moves")  # perf-lint: allow dynamic_call once a simulator, then cached
			and not GSNativeHooks.overridden(self, GSBotSurfPilot, AHEAD_HOOKS, "the surf look-ahead")
		)
	return _ahead_ok


## The veto: when the policy's own future falls, the action whose future survives best.
func _check(state: Variant) -> void:
	checks += 1
	if _survives(state, -1, horizon):
		return
	_veto(state)


func _veto(state: Variant) -> void:
	vetoes += 1
	_vt_pending = true
	_vt_state = state.duplicate_state()
	if veto_budget > 0:
		_advance_for_latency(_vt_state)
	_vt_a = 0
	_vt_s = null
	_vt_best = -1
	_vt_best_score = -INF
	_vt_longest = -1
	_vt_longest_t = -1.0
	_veto_run()


## A spread veto answers about VETO_STEPS / [member veto_budget] ticks late, so it starts that many
## ticks ahead (the held action, then the policy) and its answer fits the state it lands on.
# native-twin: GSSimAhead.run
func _advance_for_latency(s: Variant) -> void:
	var late := mini(ceili(float(VETO_STEPS) / float(veto_budget)), check_every)
	var i := 0
	while i < late:
		i += _run(s, late - i, _override, _override_left - i)
		if _ran_event != GSBotSurfCourse.EVENT_NONE:
			return


## A veto, then the forecast again from its action; with the veto unfinished the forecast waits for it.
func _veto_then_forecast(state: Variant) -> void:
	_veto(state)
	if not _vt_pending:
		_forecast(state, _override, _override_left)


## Runs up to [member forecast_budget] steps of the pending veto: every action's future in turn.
func _veto_run() -> void:
	var n := veto_budget if veto_budget > 0 else 1 << 30
	while _vt_a < ACTIONS.size() and n > 0:
		if _vt_s == null:
			_vt_s = _vt_state.duplicate_state()
			_vt_t = 0
		# At least one tick even at the horizon, as a step at a time always ran.
		var ran := _run(_vt_s, clampi(horizon - _vt_t, 1, n), _vt_a, check_every - _vt_t)
		var event := _ran_event
		veto_ticks += ran
		n -= ran
		_vt_t += ran
		var ended := true
		if event == GSBotSurfCourse.EVENT_GOAL or (event == GSBotSurfCourse.EVENT_NONE and _vt_t >= horizon):
			var sc: float = INF if event == GSBotSurfCourse.EVENT_GOAL else (float(score.call(_vt_s)) if score.is_valid() else 0.0)  # perf-lint: allow dynamic_call the planner's injected score
			if sc > _vt_best_score:
				_vt_best_score = sc
				_vt_best = _vt_a
		elif event != GSBotSurfCourse.EVENT_NONE:
			if float(_vt_t - 1) > _vt_longest_t:
				_vt_longest_t = float(_vt_t - 1)
				_vt_longest = _vt_a
		else:
			ended = false
		if ended:
			_vt_a += 1
			_vt_s = null
			if _vt_best_score == INF:
				# Reaching the goal scores INF and only a higher score replaces the best: no later
				# action can, so the rest are not run.
				_vt_a = ACTIONS.size()
	if _vt_a >= ACTIONS.size():
		_vt_pending = false
		_vt_state = null
		_veto_apply()


func _veto_apply() -> void:
	var best := _vt_best
	if best < 0:
		# No way out in sight: put the fall off as long as possible, which is the most time for
		# the next check to find one.
		hopeless += 1
		_hopeless_streak += 1
		best = _vt_longest
	else:
		_hopeless_streak = 0
	if best >= 0:
		_override = best
		_override_left = check_every
		_tracked_left = 0
	# After a veto that found no way out, the next waits longer (twice, four times, at most eight
	# times as long): a doomed ride vetoing every check_every ticks was most of a hard edge's cost.
	_cooldown = check_every * (1 << mini(_hopeless_streak, 3))


## The rolling veto: keeps the forecast while the real state is on it, extends it by a tick at
## the far end, and vetoes when the far end falls. See the class notes.
func _keep_forecast(state: Variant) -> void:
	if _fc_pending:
		# The real state moves on while the forecast catches up; the head follows it.
		_pred_head += 1
		_run_forecast()
		if not _fc_pending:
			_judge(state)
		return
	var on_it := false
	if _end != null and _pred_head < _pred_p.size():
		var p: Vector3 = state.position
		var v: Vector3 = state.velocity
		on_it = p.distance_to(_pred_p[_pred_head]) <= FORECAST_SLACK and v.distance_to(_pred_v[_pred_head]) <= FORECAST_SLACK * 10.0
		_pred_head += 1
	if _end != null and not on_it and _tick > 0:
		resyncs += 1
	if not on_it:
		if _end != null and (_cooldown > 0 or _tick - _forecast_tick < RESYNC_GAP):
			# Just vetoed, or just forecast: wait, as the plain check does.
			return
		if _grounds(state) and state.is_grounded():
			# Walking to the ramp: nothing to fall from yet, and the forecast follows when it leaves.
			_drop_forecast()
			return
		_forecast(state, _override if _override_left > 0 else -1, _override_left)
		if not _fc_pending:
			_judge(state)
		return
	# On the forecast: one more tick at the far end, unless it already ended.
	if _end_event != GSBotSurfCourse.EVENT_NONE:
		if _end_event != GSBotSurfCourse.EVENT_GOAL and _cooldown <= 0:
			_veto_then_forecast(state)
		return
	lookahead_ticks += _run(_end, 1, _end_override, _end_override_left, true)
	_end_override_left = maxi(_end_override_left - 1, 0)
	_end_event = _ran_event
	if _pred_head > 512:
		_pred_p = _pred_p.slice(_pred_head)
		_pred_v = _pred_v.slice(_pred_head)
		_pred_head = 0
	if _end_event != GSBotSurfCourse.EVENT_NONE and _end_event != GSBotSurfCourse.EVENT_GOAL and _cooldown <= 0:
		_veto_then_forecast(state)


## A fresh forecast from [param state]: [param first] held for [param first_left] ticks, then the
## policy, [member horizon] ticks or until it ends.
func _forecast(state: Variant, first: int, first_left: int) -> void:
	checks += 1
	_forecast_tick = _tick
	_drop_forecast()
	_end = state.duplicate_state()
	_end_override = first
	_end_override_left = first_left if first >= 0 else 0
	_fc_left = horizon
	_fc_pending = true
	_run_forecast()


## Vetoes when a completed forecast ends in a fall, then forecasts again from the veto's action.
func _judge(state: Variant) -> void:
	if _end_event != GSBotSurfCourse.EVENT_NONE and _end_event != GSBotSurfCourse.EVENT_GOAL and _cooldown <= 0:
		_veto_then_forecast(state)


## Runs up to [member forecast_budget] steps of the pending forecast.
func _run_forecast() -> void:
	var n := forecast_budget if forecast_budget > 0 else _fc_left
	while _fc_left > 0 and n > 0:
		var ran := _run(_end, mini(n, _fc_left), _end_override, _end_override_left, true)
		n -= ran
		_fc_left -= ran
		_end_override_left = maxi(_end_override_left - ran, 0)
		_end_event = _ran_event
		lookahead_ticks += ran
		if _end_event != GSBotSurfCourse.EVENT_NONE:
			_fc_left = 0
	_fc_pending = _fc_left > 0


func _push(s: Variant) -> void:
	_pred_p.append(s.position)
	_pred_v.append(s.velocity)


func _drop_forecast() -> void:
	_pred_p = PackedVector3Array()
	_pred_v = PackedVector3Array()
	_pred_head = 0
	_end = null
	_end_event = GSBotSurfCourse.EVENT_NONE
	_end_override_left = 0
	_fc_left = 0
	_fc_pending = false


# Tracking.

## The action whose [member track_every]-tick future ends nearest where the nearest remembered
## ride was that many ticks later. One that reaches the goal wins outright; one that falls is
## never chosen while another does not.
func _track(state: Variant) -> int:
	var i := _follow(state)
	if i < 0:
		return 0
	var target := mini(i + track_every, _ride_end[i] - 1)
	var best := int(entries[i * STRIDE + 6])
	var best_d := INF
	for a in range(ACTIONS.size()):
		var s: Variant = state.duplicate_state()
		var event := 0
		var t := 0
		while t < track_every and event == 0:
			t += _run(s, track_every - t, a, track_every - t)
			event = _ran_event
		if event == GSBotSurfCourse.EVENT_GOAL:
			return a
		if event != 0:
			continue
		var d := _distance(target, s.position, s.velocity)
		if d < best_d:
			best_d = d
			best = a
	return best


## How far along its ride (entries) the followed entry may move in one look, how much nearer
## (squared distance, times) another ride must be to switch to it, and a floor under that in
## square metres so two rides a few centimetres apart do not trade places.
const FOLLOW_WINDOW := 48
const SWITCH_RATIO := 4.0
const SWITCH_SLACK := 0.25


## The entry to track from: the next stretch of the ride already being followed, unless another
## ride is much nearer. [b]Sticky, because the rides disagree.[/b] Re-matching to the globally
## nearest entry every 8 ticks hopped between rides on different lines (one face of an A-frame
## ramp and the other), and a mix of two good lines is a bad one.
func _follow(state: Variant) -> int:
	var position: Vector3 = state.position
	var velocity: Vector3 = state.velocity
	var anywhere := nearest(state)
	if anywhere < 0 or _following < 0 or _following >= size():
		_following = anywhere
		return anywhere
	var best := -1
	var best_d := INF
	var end := mini(_ride_end[_following], _following + FOLLOW_WINDOW)
	for i in range(_following, end):
		var d := _distance(i, position, velocity)
		if d < best_d:
			best_d = d
			best = i
	if best < 0 or best_d > SWITCH_RATIO * _distance(anywhere, position, velocity) + SWITCH_SLACK:
		best = anywhere
	_following = best
	return best


func describe() -> Dictionary:
	return {"entries": size(), "tracking": tracking, "horizon": horizon, "rolling": rolling,
		"checks": checks, "vetoes": vetoes, "hopeless": hopeless, "resyncs": resyncs,
		"lookahead_ticks": lookahead_ticks, "veto_ticks": veto_ticks}


func describe_lines() -> PackedStringArray:
	var d := describe()
	return PackedStringArray(["surf pilot  %d entries, horizon %d%s; %d futures, %d vetoes (%d hopeless), %d resyncs" % [
		d["entries"], d["horizon"], " rolling" if rolling else "", d["checks"], d["vetoes"], d["hopeless"], d["resyncs"]]])


## Whether [param state] answers [code]is_grounded[/code] (duck typed), asked once a ride.
func _grounds(state: Variant) -> bool:
	if _grounded_api < 0:
		_grounded_api = 1 if (state as Object).has_method(&"is_grounded") else 0  # perf-lint: allow dynamic_call once a ride, then cached
	return _grounded_api == 1
