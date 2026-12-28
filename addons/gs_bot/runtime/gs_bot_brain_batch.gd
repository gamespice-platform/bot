extends "gs_bot_brain_body.gd"

## The script ends of [GSBotThinkAll]: one row in and one answer out per brain, round one native call that senses and
## decides for every bot of a tick. Split out of gs_bot_brain.gd for file size; nothing else names it.

## What the batch call answers without asking a brain; a subclass that defines one of these keeps its own think.
const HOOKS: PackedStringArray = ["think", "_act", "_sense", "_perceive", "_hear", "_notice_hurt", "_think_native", "_fight", "_roam",
	"_calm_native", "_sense_can", "_scan_waits", "_quiet"]
## The row's option bits the brain answers for ([method _marks_ok]); gs-sim writes the rest.
const O_MARKS := 2048
const O_FREES := 8192

## Thinks the batch call decided whole, and those it sensed for and script finished.
static var batched := 0
static var batch_sensed := 0
# Whether a subclass's own methods keep this brain out of the batch: -1 not asked.
var _hooked := -1
# What the row said, for the answer.
var _batch_dt := 0.0
var _batch_blind := false
var _batch_ways := false
## What a subclass may replace of picking a waypoint and walking to it.
const PICK_HOOKS: PackedStringArray = ["_pick_waypoint", "_waypoint_native", "_nearest_enemy", "_prey", "_walk",
		"_toward_route", "_roam_native"]
var _pick_hooked := -1
var _picks_mind: Object = null
var _picks_world := 0
var _picks_knowledge := NAN
var _batch_picks := false
var _batch_looks := false


func _act(_me: GSBotContact, _seen: GSBotContact, _world: GSBotWorld, _p: GSBotProfile, _tick_now: float, _dt: float, _out: GSBotIntent) -> void:
	pass  # GSBotBrain's.


## GSBotBrain's script, found up the chain as the one built on gs_bot_brain_rows.gd. GSBotBrain must not hand over its own name
## instead: a class naming itself as a value made Godot keep 15 MB more of parsed scripts in a game (Fatal Contact).
func _stock_script() -> Script:
	var script: Script = get_script()
	while script != null:
		var base := script.get_base_script()
		if base != null and base.resource_path.get_file() == "gs_bot_brain_rows.gd":
			break
		script = base
	return script


## Adds this brain's clock to the totals, which are GSBotBrain's statics.
func _clock_fold() -> void:
	pass  # GSBotBrain's.


# hot-script: the gate of GSSimBotSeats.jobs_due, one read of the tick's own stamp
## Whether a job that falls due is planned by the call itself: [param per_world] has the objective's roles stamp at 5
## when GSSimBotSeats has the objective.
func _job_rides(per_world: PackedInt64Array) -> bool:
	return per_world.size() > 5 and per_world[5] >= 0 and _goal_stock()


# gs-sim writes a think's row and takes its answer back (src/gs_bot), calling the methods here by name. A subclass
# with `batch_row`, `row_sit` or `batch_take` of its own is called instead.

## Asks once whether a subclass's own methods keep this brain out of the batch.
func _ask_hooked() -> void:
	_hooked = 1 if GSNativeHooks.overridden(self, _stock_script(), HOOKS, "the batched bot think") else 0


## Asks once whether picking a waypoint is this script's own.
func _ask_pick_hooked() -> void:
	_pick_hooked = 1 if GSNativeHooks.overridden(self, _stock_script(), PICK_HOOKS, "the native waypoint pick") else 0


# hot-script: only a think the mind left to script after its senses; the usual one is GSSimBotSeats.think_due
## The rest of such a think, its job first: the mind plans none it thought no further for.
func _think_sensed(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, out: GSBotIntent) -> int:
	batch_sensed += 1
	if world.objective != null and goal.due(now):
		_plan_goal(me, world, p, now)
	return _think_native(me, seen, world, p, now, _batch_dt, out)


## The end of a think of which [param did] (T_*) is done: tricks, a policy, the climb and the unstick.
func _finish(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, did: int, out: GSBotIntent) -> GSBotIntent:
	out.yaw = aim.yaw
	out.pitch = aim.pitch
	if GSBotClock.on:
		_clock.lap(4)
	if did < T_TRICKED:
		tricks.apply(me, world, p, _rng, _scene, _scene_up, aim.yaw, now, dt, out, _mind if _mind != null else aim._n)
	out.target_id = target_id if _visible else -1
	if policy != null and _climb == null and _ride_reached < 0 and policy.active(p, id):
		policy.apply(me, world, p, dt, out)
		# The view stays the brain's: its aim carries on from where the policy turned it.
		aim.yaw = out.yaw
		aim.pitch = out.pitch
	if GSBotClock.on:
		_clock.lap(5)
	if _climb != null:
		_climb_step(me, now, out)
		_unstick.reset(me.position, now)
	elif did < T_DONE:
		_free_if_stuck(me, world, now, out)
	if GSBotClock.on:
		_clock.lap(6)
		if OS.get_thread_caller_id() == OS.get_main_thread_id():
			_clock_fold()
	_ride_out(out)
	last = out
	return out


## Tells the game which ride edge the bot reached, jumping as a hop or stitch starts.
# hot-script: one id test as a ride edge starts, on the script's own answer.
func _ride_out(out: GSBotIntent) -> void:
	out.jump = out.jump or GSBotLinks.jumped(_ride_reached)
	out.ride = _ride_reached
	_ride_reached = -1
