extends RefCounted

## [GSBotBrain]'s state and its movement: the fields every decision reads, and how a bot walks, roams, searches and climbs.
## Split out of gs_bot_brain.gd for file size; nothing outside the brain names this script.


const CHANNEL := "gs.bot"


## Seconds a bot may fight within [constant STALE_MOVE] metres of one spot, against anybody, before it pushes in.
const STALE_FIGHT := 8.0
## How far a fighting bot has to get from where it stood for its fight to count as moving, metres.
const STALE_MOVE := 3.0


var id: int = 0
var settings: GSBotSettings = null:
	set(value):
		if value != settings:
			settings = value
			_row_touch()

## The view, the aim error, the reaction and the trigger.
var aim: GSBotAim = null:
	set(value):
		if value != aim:
			aim = value
			_row_touch()
## This brain's GSSimBotMind (the aim's, kept when the aim falls back to script): it holds the
## sight cache, and perceives when the world packed a native scan this tick. Null: all in script.
var _mind: Object = null:
	set(value):
		if value != _mind:
			_mind = value
			_row_touch()

## The latest intent, for describe().
var last: GSBotIntent = null:
	get:
		_tell_last()
		return last

# The target, as perceived.
var target_id: int = -1
var _visible: bool = false
## Thinks counted for [member GSBotWorld.scan_every] (the perception stride).
var _scan_turn: int = 0
## The body this brain thinks for, as the last perceive was told (pair sight asks by id).
var _me_id: int = 0

var _roll_stop: bool = false
var _roll_crouch: bool = false
var _roll_cover: bool = false

## Slide, wall run and the rest; the scenario and the target's height over the bot are set by whichever of fight, search, listen or roam ran this tick.
## This brain's profile clock ([GSBotClock]), handed to its parts that ask the world; see [member GSBotBrain.phase_us].
var _clock := GSBotClock.new()
var tricks := GSBotTricks.new():
	set(value):
		if value != tricks:
			tricks = value
			_row_touch()
var _scene: StringName = &"roam"
var _scene_up: float = 0.0

var _last_seen_pos: Vector3 = Vector3.INF
var _last_seen_vel: Vector3 = Vector3.ZERO
var _last_seen_at: float = -INF
var _lost_at: float = -INF
var _peeking: bool = false
var _chase_lost: bool = false
var _grenade_ready: bool = false
## Fetching a better weapon from the floor; see [GSBotPickup].
var pickup := GSBotPickup.new():
	set(value):
		if value != pickup:
			pickup = value
			_row_touch()
## The job in a flag mode, planned from [member GSBotWorld.objective]; idle without one.
var goal: GSBotGoal = null:
	set(value):
		if value != goal:
			goal = value
			_row_touch()
## The cloned policy, or null; it drives this bot only when [method GSBotPolicy.active] says so (`bot_policy` above 0, a passing gate for the map).
var policy: GSBotPolicy = null:
	set(value):
		if value != policy:
			policy = value
			_row_touch()

# Sound and pain.
var _heard_pos: Vector3 = Vector3.INF
var _heard_at: float = -INF
var _chase_sound: bool = false
var _heard_seq: int = 0
var _hurt_from: Vector3 = Vector3.INF
var _hurt_at: float = -INF
var _hurt_pending_at: float = INF
var _hurt_pending_from: Vector3 = Vector3.INF
var _known_enemy: Vector3 = Vector3.INF
var _blind_until: float = -INF
## Script wrote a field the native memory holds since the last think synced them; set it beside every such write.
var _mem_dirty := true:
	set(value):
		if value != _mem_dirty:
			_mem_dirty = value
			_row_touch()

# Movement.
var _strafe: float = 0.0
var _strafe_until: float = -INF
var _strafe_eased: float = 0.0
var _hesitate_until: float = -INF
# Where the bot has been fighting since when, for a standoff that never moves; reset by a pause in the fighting.
var _fight_spot: Vector3 = Vector3.INF
var _fight_since: float = -INF
var _fight_last: float = -INF
var _glance_next: float = 0.0
var _glance_until: float = -INF
var _glance_off: float = 0.0
var _waypoint: Vector3 = Vector3.INF
# The world's route to where the bot is walking, corner by corner, and the goal it was asked for.
var _route: PackedVector3Array = PackedVector3Array()
# Per corner of _route, the ride edge that starts there, or -1.
var _route_rides: PackedInt32Array = PackedInt32Array()
var _route_goal: Vector3 = Vector3.INF
# Script changed the route since the native mind last took it.
var _road_dirty := true:
	set(value):
		if value != _road_dirty:
			_road_dirty = value
			_row_touch()
# The ride a corner just reached, for this tick's intent.
var _ride_reached: int = -1
# The ladder being climbed, or null.
var _climb: GSBotClimb = null
var _unstick: GSBotUnstick = null:
	set(value):
		if value != _unstick:
			_unstick = value
			_row_touch()
## Whether this stranded episode was logged: the warning goes out once until the bot moves freely again.
var _stranded_logged := false
## How this bot plays the weapon in its hand (neutral when the game names no class).
var style: GSBotStyle = null:
	set(value):
		if value != style:
			style = value
			_row_touch()

# GSSimBotSeat, which lets the mind think without script; null until GSBotThinkAll seats this bot.
var _row_seat: Object = null

var _now: float = NAN
var _was_alive: bool = true:
	set(value):
		if value != _was_alive:
			_was_alive = value
			_row_touch()
var _rng: GSRandomStream = null


# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _roam(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> void:
	aim._n.think_roam(self, me, world, p, now, dt, out)


## Where a free-roaming bot is walking to now, [constant Vector3.INF] when it has none picked.
func roam_target() -> Vector3:
	return _waypoint


## Turns the view [param rate] deg/s on for [param dt] seconds, the same turn per elapsed second however often the bot thinks.
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _drift(rate: float, dt: float) -> void:
	aim._n.think_drift(self, rate, dt)


## True when a weapon on the floor has this tick: walk to it, look at it, press use near it.
func _fetch(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> bool:
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	var plan := pickup.step(me, world, p, now, true, _mind)
	if t:
		GSBotClock.add(_clock, GSBotClock.A_PICKUP, t)
	if plan.is_empty():
		return false
	var at: Vector3 = plan["position"]
	out.state = &"pickup"
	var _v := aim.look_at_point(me.eye(), at + Vector3.UP * 0.2, dt)
	if bool(plan["use"]):
		out.use = true
		_set_move(out, Vector2.ZERO)
	else:
		_set_move(out, _toward(me, world, at))
	return true


func _nearest_enemy(me: GSBotContact, world: GSBotWorld) -> Vector3:
	return aim._n.think_nearest_enemy(me, world)


## The flat direction to walk toward [param goal]: along the world's route to it when the world
## has one ([method GSBotWorld.route]), straight at it when not. The route is asked for once per
## goal and walked corner by corner; gs-sim passes the corners it reaches.
func _toward(me: GSBotContact, world: GSBotWorld, goal: Vector3) -> Vector2:  # hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
	return aim._n.think_toward(self, me, world, goal)


## A bot that pushes and does not move, in any state: re-plan, hop, crouch-hop and side-step, then walk to the nearest standable point.
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _free_if_stuck(me: GSBotContact, world: GSBotWorld, now: float, out: GSBotIntent) -> void:
	aim._n.think_free(self, me, world, now, out)


## What the unstick's step asks for, into the intent.
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _stuck_act(me: GSBotContact, world: GSBotWorld, out: GSBotIntent) -> void:
	aim._n.think_stuck(self, me, world, out)


## Whether the unstick's side-step lands on floor, so a bot freed by a door that opened does not step off a platform. A game that cannot say (INF) is taken to have floor.
# hot-script: hook a class may answer for its own floors; the stock answer is one native call.
func _side_floor(me: GSBotContact, world: GSBotWorld) -> bool:
	return aim._n.think_side_floor(self, me, world)


# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _set_move(out: GSBotIntent, world_dir: Vector2) -> void:
	aim._n.think_set_move(self, out, world_dir)


# hot-script: tells GSSimBotSeat of a change, only from a setter whose value moved
## Something the mind's row was made from changed: script checks it before the next think.
func _row_touch() -> void:
	if _row_seat != null:
		_row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change


## Brings the fields up to the latest think, when the mind answered it alone.
func _settle() -> void:
	pass  # gs_bot_brain_rows.gd's.


## Fills [member last] from the mind after a plain native think (gs_bot_brain_rows.gd's).
func _tell_last() -> void:
	pass


func describe() -> Dictionary:
	_settle()
	return {
		"id": id,
		"difficulty": settings.profile.preset_name,
		"state": last.state if last != null else &"",
		"target": target_id,
		"visible": _visible,
		"yaw": snappedf(aim.yaw, 0.1),
		"aim_error_deg": snappedf(aim.error_deg(_now if not is_nan(_now) else 0.0), 0.01),
		"role": goal.role,
		"goal": goal.kind,
		"style": style.label(),
		"style_phase": style.phase_name(),
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	var d := describe()
	for key in d:
		out.append("%s: %s" % [key, str(d[key])])
	return out
