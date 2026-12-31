class_name GSBotGoal
extends RefCounted

## One bot's current job in a flag or hill mode: where to go and how much else may distract it, re-planned every [constant REPLAN] seconds from the [GSBotObjective] the world holds.
## Carrying a flag: capture (run home, no pickups, fights on the move; urgent), but first return its own flag when that lies loose within NEAR_FLAG (nothing scores while it is away). Own flag dropped: return (defenders and supporters, and anybody close). Own flag carried: intercept (chase the carrier; defenders, supporters, anybody close). Attack: grab the enemy flag, or escort a teammate who has it. Support: escort a carrier, else hold the ground between the bases. Defend: patrol within bot_defend_radius of home, hold and watch the way in; does not chase a sound or a lost target beyond twice that. A hill instead: defend holds on it, attack takes it when another team has it (else hunts), support holds a ring around it facing in.
## bot_objective_focus is how often a defender or supporter keeps to its job; the rest of the time it roams a few seconds as in a free-for-all.
## An attacker never strays (a fresh one roamed back from its spawn), and anybody within [constant TAKE_RANGE] of the enemy flag lying loose takes it.

# No log channel: plans; the brain logs.

const REPLAN := 0.75
## Within this of a destination the bot has arrived.
const ARRIVED := 2.0
## ...and within this of it in height: a bot on the floor under a platform is not at a spot on the platform.
const ARRIVED_HEIGHT := 1.5
var role: StringName = GSBotObjective.ROAM
## &"" when the bot has no job this moment (free roam or no objective).
var kind: StringName = &""
## The native seat of the brain this serves (GSSimBotSeat), told of every write its row was made from; null without one.
var row_seat: Object = null

var dest: Vector3 = Vector3.INF:
	set(value):
		if value != dest:
			dest = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## Carrying a flag: nothing but enemies in its face distracts it.
var urgent: bool = false:
	set(value):
		if value != urgent:
			urgent = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## Where [member leash] is measured from; INF for no leash.
var anchor: Vector3 = Vector3.INF:
	set(value):
		if value != anchor:
			anchor = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
var leash: float = INF:
	set(value):
		if value != leash:
			leash = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## Where an arrived bot looks while it holds; INF to look about.
var face: Vector3 = Vector3.INF:
	set(value):
		if value != face:
			face = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change

var _next: float = -INF:
	set(value):
		if value != _next:
			_next = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
var _free_until: float = -INF
var _hold_until: float = -INF
var _offset: float = 0.0
## The owning brain's profile clock ([GSBotClock]); null in one made without a brain.
var clock: GSBotClock = null
## When the bot last had an enemy in sight or was hit (the brain writes it before [method plan]); -INF for never.
var threat_at: float = -INF


func _init(p_id: int = 0) -> void:
	# Spread brains over the interval so a full server does not re-plan on one tick.
	_offset = fmod(float(absi(p_id)) * 0.137, REPLAN)


func due(now: float) -> bool:
	return now >= _next


## Forgets the job (a respawn); the next think plans again.
func reset() -> void:
	kind = &""
	dest = Vector3.INF
	urgent = false
	anchor = Vector3.INF
	leash = INF
	face = Vector3.INF
	_next = -INF
	_free_until = -INF
	_hold_until = -INF


## Whether [param at] is beyond the leash: the bot should go back to its post, not chase.
func strays(at: Vector3) -> bool:
	return anchor != Vector3.INF and at.distance_to(anchor) > leash


## An attacker for the flag fights on the way at any range, shooting on the move: one that stopped to trade (at range,
## then up close, then from a style's cover) died at the enemy's spawns and a 25v25 on cp-orange-x3 stayed 0-0.
func presses_on() -> bool:
	return kind == &"grab" and dest != Vector3.INF


## Whether the bot is at [member dest] and should hold there: close on the ground plane and on the same level
## (a bot under the platform its goal is on has the right x and z and has not arrived).
func arrived(at: Vector3) -> bool:
	return dest != Vector3.INF and absf(at.y - dest.y) < ARRIVED_HEIGHT and Vector2(at.x - dest.x, at.z - dest.z).length() < ARRIVED


static var _planner := GSSimBotGoal.new()


func plan(me: GSBotContact, objective: GSBotObjective, world: GSBotWorld, p: GSBotProfile, rng: GSRandomStream, now: float) -> void:
	_planner.plan(self, me, objective, world, p, rng, now)


func describe() -> Dictionary:
	return {"role": role, "goal": kind, "urgent": urgent}
