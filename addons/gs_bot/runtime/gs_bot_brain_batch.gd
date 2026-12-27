extends "gs_bot_brain_body.gd"

## The script ends of [GSBotThinkAll]: one row in and one answer out per brain, round one native call that senses and
## decides for every bot of a tick. Split out of gs_bot_brain.gd for file size; nothing else names it.

## What the batch call answers without asking a brain; a subclass that defines one of these keeps its own think.
const HOOKS: PackedStringArray = ["think", "_act", "_sense", "_perceive", "_hear", "_notice_hurt", "_think_native", "_fight", "_roam",
	"_search", "_listen", "_calm_native", "_sense_can", "_scan_waits", "_quiet"]
## A row's option bits.
const O_URGENT := 1
const O_PRESSES := 2
const O_TETHERED := 4
const O_STYLE := 8
const O_FETCH := 16
const O_WAYS := 32
const O_RIDING := 64
const O_GROUNDED := 128
const O_WALL_RUNNING := 256
const O_AIR_JUMP := 512
const O_BLIND := 1024
const O_MARKS := 2048
const O_PICKS := 4096
const F_SKIP_SCAN := 8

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
## Whether a batched think picks its next waypoint in the mind (GSSimBotMind.set_places) where gs_sim has it.
static var native_picks := true
static var _picks_known := -1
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


## Writes this think's row (GSSimBotThinkAll.ROW values) into [param rows] from [param k] on, with everything the mind
## reads handed over. False when this think needs script first (dead, respawned, a goal to plan, a policy); nothing is
## lost by it: [method think] then does the same steps again. Main thread, after the world's contacts are in;
## [param per_world] is the driver's: sense flags, sight stamp, 1 when sounds are packed. [param shots] false leaves the
## shot speed out, for a call that asks for it itself.
func batch_row(me: GSBotContact, world: GSBotWorld, now: float, per_world: PackedInt64Array, rows: PackedFloat64Array, k: int, shots := true) -> bool:
	_settle()
	if me == null or not me.alive or not _was_alive:
		return false
	if _hooked < 0:
		_hooked = 1 if GSNativeHooks.overridden(self, _stock_script(), HOOKS, "the batched bot think") else 0
	if _hooked == 1 or not _sense_can(world) or (world.objective != null and goal.due(now) and not _job_rides(per_world)):
		return false
	if world.last_sound() != _heard_seq and (per_world[2] == 0 or not _hear_on()):
		return false
	var p := settings.profile
	aim.view_from(me.view_yaw, me.view_pitch)
	style.refresh(me, settings)
	_aim_styled()
	_lod_sync(world)
	_rules_sync(me, p)
	if _mem_dirty:
		_memory_push()
	# The body stands for a target: whether there is one is the call's to find, so the fight is handed over too.
	if not _body_ready(me, me, world, p):
		return false
	_batch_dt = 0.0 if is_nan(_now) else clampf(now - _now, 0.0, MAX_STEP)
	_batch_blind = now < _blind_until
	_batch_looks = _fetch_ready(me, world, p)
	if world.objective != null and not _batch_looks and goal.due(now):
		return false
	_batch_ways = _walk_ready(world, me.team)
	_batch_picks = _batch_ways and goal.dest == Vector3.INF and _picks_ready(world, p)
	var skip := not _batch_blind and _scan_waits(world)
	if not _batch_blind and not skip:
		_me_id = me.id  # a sight query the call makes asks for this body
	var flags := (2 if p.through_walls >= 0.5 else 0) | per_world[0]
	var eye := me.eye()
	var here := me.position
	var speed := me.velocity
	var dest := goal.dest
	rows[k] = me.id
	rows[k + 1] = me.team
	rows[k + 2] = eye.x
	rows[k + 3] = eye.y
	rows[k + 4] = eye.z
	rows[k + 5] = aim.yaw
	rows[k + 6] = aim.pitch
	rows[k + 7] = p.fov * 0.5
	rows[k + 8] = p.sight
	rows[k + 9] = target_id
	rows[k + 10] = flags | (1 if _visible else 0)
	rows[k + 11] = now
	rows[k + 12] = per_world[1]
	rows[k + 13] = flags | (F_SKIP_SCAN if skip else 0)
	rows[k + 14] = _batch_dt
	rows[k + 15] = _rng._counter
	rows[k + 16] = style._rng._counter
	rows[k + 17] = me.magazine
	rows[k + 18] = _shot_speed(me, world) if shots else 0.0
	rows[k + 19] = dest.x
	rows[k + 20] = dest.y
	rows[k + 21] = dest.z
	rows[k + 22] = goal.face.x
	rows[k + 23] = goal.face.y
	rows[k + 24] = goal.face.z
	rows[k + 25] = _waypoint.x
	rows[k + 26] = _waypoint.y
	rows[k + 27] = _waypoint.z
	rows[k + 28] = _last_seen_vel.x
	rows[k + 29] = _last_seen_vel.y
	rows[k + 30] = _last_seen_vel.z
	rows[k + 31] = _row_options(me)
	var to := _waypoint if dest == Vector3.INF else dest
	if _batch_picks and to == Vector3.INF:
		to = me.position  # the mind picks one
	rows[k + 32] = _calm_mode(to, p, now, _batch_looks)
	rows[k + 33] = me.health
	rows[k + 34] = here.x
	rows[k + 35] = here.y
	rows[k + 36] = here.z
	rows[k + 37] = speed.x
	rows[k + 38] = speed.y
	rows[k + 39] = speed.z
	return true


# hot-script: only a think the mind left to script after its senses; the usual one is GSSimBotSeats.think_due
## The rest of such a think, its job first: the mind plans none it thought no further for.
func _think_sensed(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, out: GSBotIntent) -> int:
	batch_sensed += 1
	if world.objective != null and goal.due(now):
		_plan_goal(me, world, p, now)
	return _think_native(me, seen, world, p, now, _batch_dt, out)


# hot-script: part of writing a row anew, only when GSSimBotSeats.rows_due says it may have changed
## The row's O_* bits.
func _row_options(me: GSBotContact) -> int:
	var presses := goal.presses_on()
	return ((O_URGENT if goal.urgent else 0) | (O_PRESSES if presses else 0)
			| (O_TETHERED if goal.urgent or presses or goal.strays(me.position) else 0) | (O_STYLE if style.active else 0)
			| (O_FETCH if _batch_looks else 0) | (O_WAYS if _batch_ways else 0) | (O_PICKS if _batch_picks else 0) | (O_RIDING if _climb != null else 0)
			| (O_GROUNDED if me.grounded else 0) | (O_WALL_RUNNING if me.wall_running else 0)
			| (O_AIR_JUMP if me.air_jump_ready else 0) | (O_BLIND if _batch_blind else 0))


# hot-script: part of writing a row anew, only when GSSimBotSeats.rows_due says it may have changed
## Whether the mind picks this bot's next waypoint; hands it the world's places where they changed.
func _picks_ready(world: GSBotWorld, p: GSBotProfile) -> bool:
	if _picks_known < 0:
		_picks_known = 1 if ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"set_places") else 0
	if not native_picks or _picks_known != 1 or not _recall_available() or not _roam_available():
		return false
	if _pick_hooked < 0:
		_pick_hooked = 1 if GSNativeHooks.overridden(self, _stock_script(), PICK_HOOKS, "the native waypoint pick") else 0
	if _pick_hooked == 1:
		return false
	var at := world.get_instance_id()
	if _mind != _picks_mind or at != _picks_world or p.map_knowledge != _picks_knowledge:
		_mind.set_places(Callable(world, &"waypoints"), p.map_knowledge)  # perf-lint: allow dynamic_call an optional native class; only for a new world or profile
		_picks_mind = _mind
		_picks_world = at
		_picks_knowledge = p.map_knowledge
	return true


## The native mind [method batch_row]'s row is for.
func batch_mind() -> Object:
	return _mind


## The rest of a think the call answered from [param k] on in [param r]: what it sensed and decided into the script's
## fields, then what it left to script. [param senses] is the packed scan it read. Null when it did not run (call [method think]).
func batch_take(me: GSBotContact, world: GSBotWorld, now: float, senses: Object, r: PackedFloat64Array, k: int) -> GSBotIntent:
	var ran := int(r[k])
	if ran == 0:
		return null
	if GSBotClock.on:
		_clock.start()
	_now = now
	var p := settings.profile
	senses_native += 1
	_held_version = world.contacts_version
	_bodies = senses
	_bodies_at = now
	if not _batch_blind:
		_scan_turn += 1
	_rng._counter = int(r[k + 3])
	_heard_seq = world.last_sound()
	var seen: GSBotContact = null
	if r[k + 2] != 0.0:
		_sense_apply(r.slice(k + 1, k + 9), world, now)
		seen = _sensed
		_sensed = null
	var out := GSBotIntent.new()
	var did := T_SCRIPT
	if ran == 2:
		batched += 1
		did = _think_ask(me, seen, world, p, now, _batch_dt, out, _batch_looks and seen == null, _batch_ways, r.slice(k + 9, k + 9 + B_ROW))
	else:
		did = _think_sensed(me, seen, world, p, now, out)
	if did == T_SCRIPT:
		_body_out()
		_act(me, seen, world, p, now, _batch_dt, out)
	return _finish(me, world, p, now, _batch_dt, did, out)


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
