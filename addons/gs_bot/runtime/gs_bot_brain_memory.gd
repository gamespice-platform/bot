extends "gs_bot_brain_native.gd"

## [GSBotBrain]'s memory of its target, its pain and its sounds: noticing, losing and forgetting in script, and the
## same in one GSSimBotMind.sense call on the memory the mind keeps. The script fields stay current either way, so
## the script path can take over on any think. Split out of gs_bot_brain.gd for file size; nothing else names it.

## Whether brains notice pain, perceive and hear in one native call (GSSimBotMind.sense) when they can; off, in
## the separate calls or in script. The same choices and draws.
static var native_sense := true
static var _sense_known := -1
## Whether brains with nobody in sight search, listen and pick waypoints in native calls on the mind's memory
## (GSSimBotMind.recall, waypoint) when they can sense there; off, in script. The same choices and draws.
static var native_recall := true
static var _recall_known := -1
## Whether roaming brains hold their goal's post or walk their route in one native call (GSSimBotMind.roam) when the
## mind steers; off, route in script and steer natively. The same choices and draws.
static var native_roam := true
static var _roam_known := -1

## GSSimBotMind.recall's first value: what the bot does.
const R_SEARCH := 1
const R_LISTEN_WALK := 3
## gs_sim_brain::recall::did's bits.
const D_THROW := 1
const D_SEARCHED := 2
const D_HEARD_OUT := 4
const D_LEGS := 8
## GSSimBotMind.waypoint's first value.
const W_NOWHERE := 0
const W_KNOWN := 2
const W_HUNT := 3
## GSSimBotMind.roam's modes: walk to the waypoint, go to the goal, go to an urgent goal.
const G_WAYPOINT := 0
const G_POST := 1
const G_URGENT := 2

## gs_sim_brain::memory::event's bits, in [method _sense]'s answer.
const E_HURT := 1
const E_DOWN := 2
const E_LOST := 4
const E_SEEN := 8
const E_REACT := 16
const E_ENGAGED := 32
const E_HESITATE := 64
const E_HEARD := 128
const E_PEEK := 256
const E_CHASE := 512
const E_GRENADE := 1024
const E_STOP := 2048
const E_CROUCH := 4096
const E_COVER := 8192
const E_CHASE_SOUND := 16384

## Whom [method _sense] sees this think; [method GSBotBrain.think] takes it.
var _sensed: GSBotContact = null
# Whether the mind already told the style of the target it met or killed (a row that marks).
var _marks_told := false
var _no_sounds := PackedFloat64Array()  # never written
## Thinks sensed natively, for a suite.
var senses_native := 0
## Searches and listens decided natively, and waypoints picked natively, for a suite.
var recalls_native := 0
var picks_native := 0
## Roams walked or held natively, and the route corners passed there, for a suite.
var roams_native := 0
var corners_native := 0
# The mind that holds the route, and the packed bodies (null: the held ones) and time of the last native sense.
var _road_mind: Object = null
var _road_goal := Vector3.INF  # the goal it holds it for
var _bodies: Object = null
var _bodies_at := NAN
# What the mind's rules were last built from; see _rules_sync.
var _rules_settings: GSBotSettings = null
var _rules_rev := -1
var _rules_style := -1
var _rules_id := -1
var _rules_team := -1
var _rules_error := NAN


## Whether the gs_sim extension's GSSimBotMind keeps the memory (and [member native_sense] lets it).
static func _sense_available() -> bool:
	if _sense_known < 0:
		_sense_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"sense") else 0
	return native_sense and _sense_known == 1


## Whether the mind may hear now; GSBotBrain answers it ([member GSBotBrain.native_hear]).
func _hear_on() -> bool:
	return false


## Whether [method _sense] may be asked in [param world]: the mind owns the aim, and the library has the call.
func _sense_can(world: GSBotWorld) -> bool:
	return _mind != null and world != null and aim._n == _mind and aim.settings == settings and _sense_available()


## _notice_hurt, _perceive and _hear in one call on the mind's memory, the target in [member _sensed]. False, with
## nothing changed, when there are no packed bodies ([param senses], or the held ones); the script then senses.
func _sense(me: GSBotContact, senses: Object, world: GSBotWorld, p: GSBotProfile, now: float) -> bool:
	var held := senses == null and _held_version >= 0 and _held_version == world.contacts_version
	if senses == null and not held:
		return false
	_lod_sync(world)
	_rules_sync(me, p)
	if _mem_dirty:
		_memory_push()
	var blind := now < _blind_until
	var skip := not blind and _scan_waits(world)
	var eye := me.eye()
	var stamp := world.sight_stamp()
	var flags := (2 if p.through_walls >= 0.5 else 0) | (4 if world.pair_sight_on() else 0)
	var answer := _no_answer
	if held and not blind and not skip:
		answer = _mt_answer(me.id, me.team, eye, p.fov * 0.5, p.sight, flags | (1 if _visible else 0), now, stamp)
	# Sounds the packed rows cannot tell are left to _hear, which runs next and returns at once when none are new.
	var newest := world.last_sound()
	var sounds := _no_sounds
	if newest != _heard_seq:
		if _hear_on():
			sounds = world.sound_rows()
		if sounds.is_empty():
			newest = _heard_seq
	if not blind and not skip:
		_me_id = me.id  # a sight query the call makes asks for this body
	var r: PackedFloat64Array = _mind.sense(senses, eye, me.position, aim.yaw, aim.pitch, flags | (8 if skip else 0), now,
		stamp, world.sight_callable(), answer, sounds, newest, _rng._counter)
	if r.size() != 8:
		return false
	senses_native += 1
	_bodies = senses
	_bodies_at = now
	if not blind:
		_scan_turn += 1
	_rng._counter = int(r[2])
	_heard_seq = newest
	_sense_apply(r, world, now)
	return true


## [method _sense]'s answer into the script's fields, in the order the script would have written them.
func _sense_apply(r: PackedFloat64Array, world: GSBotWorld, now: float) -> void:
	var e := int(r[1])
	if e == 0:
		return
	if e & E_HURT:
		_take_hurt(now)
	if e & E_DOWN:
		# The mind's aim has forgotten already.
		target_id = -1
		_visible = false
		_last_seen_pos = Vector3.INF
		_last_seen_at = -INF
		aim.target_id = -1
		aim.last_seen_at = -INF
		_style_sensed(e)
	if e & E_LOST:
		_visible = false
		_lost_at = now
		_peeking = e & E_PEEK != 0
		_chase_lost = e & E_CHASE != 0
		_grenade_ready = e & E_GRENADE != 0
	if e & E_SEEN:
		_sensed = world.sensed_at(int(r[0]))
		_sense_seen(_sensed, e, r[3], r[4], now)
	if e & E_HEARD:
		_heard_pos = Vector3(r[5], r[6], r[7])
		_heard_at = now
		_chase_sound = e & E_CHASE_SOUND != 0
		_known_enemy = _heard_pos


# hot-script: one call to the style, only when a target is met or killed
## The target killed (E_DOWN in [param e]) or met, for the style; nothing where the mind told it already.
func _style_sensed(e: int) -> void:
	if _marks_told:
		return
	if e & E_DOWN:
		style.on_kill()
	else:
		style.engage()


## The target [param c] seen this think: a new engagement's rolls, then where it is.
func _sense_seen(c: GSBotContact, e: int, react_at: float, hesitate_until: float, now: float) -> void:
	aim.target_id = c.id
	aim.last_seen_at = now
	if e & E_REACT:
		aim.react_at = react_at
	if e & E_ENGAGED:
		aim.engaged_at = now
		aim.seen_at = now
		aim.first_shot_at = NAN
		aim.first_shot_error = NAN
		_roll_stop = e & E_STOP != 0
		_roll_crouch = e & E_CROUCH != 0
		_roll_cover = e & E_COVER != 0
		if e & E_HESITATE:
			_hesitate_until = hesitate_until
		_style_sensed(E_ENGAGED)
		if GSLog.enabled(GSLog.Level.TRACE, CHANNEL):
			GSLog.trace(CHANNEL, "bot acquires a target", {"bot": id, "target": c.id})  # perf-lint: allow alloc behind GSLog.enabled
	_visible = true
	target_id = c.id
	_last_seen_pos = c.position
	_last_seen_vel = c.velocity
	_last_seen_at = now
	_known_enemy = c.position


## Whether the gs_sim extension's GSSimBotMind can search, listen and pick waypoints (and [member native_recall] lets it).
static func _recall_available() -> bool:
	if _recall_known < 0:
		_recall_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"recall") else 0
	return native_recall and _recall_known == 1


## _search or _listen, whichever the memory calls for, in one call on the mind. False, with nothing changed, when it
## calls for neither or the mind cannot; script then chooses.
func _recall(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> bool:
	if not _recall_available() or not _sense_can(world):
		return false
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	if _mem_dirty:
		_memory_push()
	var r: PackedFloat64Array = _mind.recall(me.eye(), me.position, _last_seen_vel, aim.yaw, aim.pitch, now, dt, p.memory,
		p.prediction, p.turn_smooth, p.turn_rate)
	var what := int(r[0])
	if what == 0:
		return false
	_recall_apply(me, world, r, 0, out)
	if t:
		GSBotClock.add(_clock, GSBotClock.A_SEARCH if what == R_SEARCH else GSBotClock.A_LISTEN, t)
	return true


## GSSimBotMind.recall's answer, from [param i] on in [param r], into the script's fields and the intent.
func _recall_apply(me: GSBotContact, world: GSBotWorld, r: PackedFloat64Array, i: int, out: GSBotIntent) -> void:
	recalls_native += 1
	var what := int(r[i])
	var did := int(r[i + 5])
	aim.yaw = r[i + 1]
	aim.pitch = r[i + 2]
	if what == R_SEARCH:
		out.state = &"search"
		_scene = &"cover" if _peeking else &"chase"
	else:
		out.state = &"listen"
		_scene = &"chase" if _chase_sound else &"cover"
	# The mind's memory has these already.
	if did & D_THROW:
		out.throw = true
		_grenade_ready = false
	if did & D_SEARCHED:
		_last_seen_pos = Vector3.INF
	if did & D_HEARD_OUT:
		_heard_at = -INF
		_hurt_at = -INF
	if did & D_LEGS:
		out.move = Vector2(r[i + 3], r[i + 4])
	elif what == R_LISTEN_WALK:
		_set_move(out, _toward(me, world, Vector3(r[i + 6], r[i + 7], r[i + 8])))


## Whether the gs_sim extension's GSSimBotMind can roam and find the nearest enemy (and [member native_roam] lets it).
static func _roam_available() -> bool:
	if _roam_known < 0:
		_roam_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"roam") else 0
	return native_roam and _roam_known == 1


## Holding the goal's post, or a step along the route to the goal or the waypoint, in one call on the mind. False,
## with nothing changed, when script must pick a waypoint, ask for a route or take a ride.
func _roam_native(me: GSBotContact, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> bool:
	var free := goal.dest == Vector3.INF
	var to := _waypoint if free else goal.dest
	# Script forgets a route by its goal alone, so the mind's is good only while the two agree.
	if to == Vector3.INF or to != _route_goal or me.id != id or _rules_id != id:
		return false
	if _mind == null or aim._n != _mind or not _act_on() or not _roam_available():
		return false
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	if _mind != _glance_held:
		_glance_hand_to(_mind)
	_road_sync()
	var turn := aim.settings.profile
	var mode := G_WAYPOINT if free else (G_URGENT if goal.urgent else G_POST)
	var r: PackedFloat64Array = _mind.roam(mode, me.eye(), me.position, to, goal.face, aim.yaw, aim.pitch, now, dt,
		p.glance, _rng._counter, turn.prediction, turn.turn_smooth, turn.turn_rate)
	if r.size() != 6:
		return false
	_roam_apply(r, 0, out)
	if t:
		GSBotClock.add(_clock, GSBotClock.A_TURN if r[5] < 0.0 else GSBotClock.A_WALK, t)
	return true


## GSSimBotMind.roam's answer, from [param i] on in [param r], into the script's fields and the intent.
func _roam_apply(r: PackedFloat64Array, i: int, out: GSBotIntent) -> void:
	roams_native += 1
	aim.yaw = r[i]
	aim.pitch = r[i + 1]
	_rng._counter = int(r[i + 2])
	out.move = Vector2(r[i + 3], r[i + 4])
	_corners_passed(int(r[i + 5]))


## Hands the mind the route when script has changed it, or forgotten its goal, since.
func _road_sync() -> void:
	if not _road_dirty and _mind == _road_mind and _route_goal == _road_goal:
		return
	_mind.road_load(_route_goal, _route, _route_rides)
	_road_mind = _mind
	_road_goal = _route_goal
	_road_dirty = false


## Drops the [param passed] corners the mind has passed already from the script's route.
func _corners_passed(passed: int) -> void:
	if passed <= 0:
		return
	corners_native += passed
	_route = _route.slice(passed)
	_route_rides = _route_rides.slice(passed)


## [method _nearest_enemy] among the bodies this think sensed natively, else in script.
func _prey(me: GSBotContact, world: GSBotWorld) -> Vector3:
	if _roam_available() and _bodies_at == _now and _rules_id == me.id:
		var at: Vector3 = _mind.nearest_enemy(_bodies, me.position)
		if not is_nan(at.x):
			return at
	return _nearest_enemy(me, world)


## [method _pick_waypoint]'s choice among [param points] in the mind, with [method _prey] looked up for a hunt.
func _waypoint_native(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, points: PackedVector3Array) -> Vector3:
	if not _recall_available() or not _sense_can(world):
		return SCRIPT_PICK
	if _mem_dirty:
		_memory_push()
	var r: PackedFloat64Array = _mind.waypoint(points, me.position, p.map_knowledge, _rng._counter)
	if int(r[0]) == W_HUNT:
		r = _mind.waypoint_hunt(points, me.position, _prey(me, world), int(r[1]))
	picks_native += 1
	_rng._counter = int(r[1])
	if int(r[0]) == W_NOWHERE:
		return Vector3.INF
	if int(r[0]) == W_KNOWN:
		_known_enemy = Vector3.INF
	return Vector3(r[2], r[3], r[4])


## Hands the mind the profile and style values it senses with, when any may have changed.
func _rules_sync(me: GSBotContact, p: GSBotProfile) -> void:
	if (settings == _rules_settings and settings.revision == _rules_rev and style.rev == _rules_style
			and me.id == _rules_id and me.team == _rules_team and p.aim_error == _rules_error):
		return
	_rules_settings = settings
	_rules_rev = settings.revision
	_rules_style = style.rev
	_rules_id = me.id
	_rules_team = me.team
	_rules_error = p.aim_error
	_mind.set_rules(me.id, me.team, PackedFloat64Array([p.fov * 0.5, p.sight, p.hearing, p.stop_to_shoot + style.stop_b,  # perf-lint: allow alloc only when a setting, the style or the team changed
		p.crouch + style.crouch_b, p.cover, p.hesitate, p.peek + style.peek_b, p.aggression + style.aggression_b, p.grenades,
		p.reaction, p.react_jitter, p.notice, p.aim_error, p.memory]))


## The script's fields in GSSimBotMind.memory_load's order.
func _memory_row() -> PackedFloat64Array:
	return PackedFloat64Array([target_id, 1.0 if _visible else 0.0, _blind_until, _hurt_pending_at,  # perf-lint: allow alloc only after script wrote the memory
		_hurt_pending_from.x, _hurt_pending_from.y, _hurt_pending_from.z, _hurt_at, _hurt_from.x, _hurt_from.y, _hurt_from.z,
		_heard_seq, _heard_at, _heard_pos.x, _heard_pos.y, _heard_pos.z, 1.0 if _chase_sound else 0.0,
		_last_seen_at, _last_seen_pos.x, _last_seen_pos.y, _last_seen_pos.z, _lost_at, 1.0 if _peeking else 0.0,
		1.0 if _chase_lost else 0.0, 1.0 if _grenade_ready else 0.0, _known_enemy.x, _known_enemy.y, _known_enemy.z,
		aim.target_id, aim.last_seen_at])


func _memory_push() -> void:
	if _mind.memory_load(_memory_row()):
		_mem_dirty = false


func _notice_hurt(now: float) -> void:
	if now >= _hurt_pending_at:
		# The shooter is only noticed a moment after the hit: pain first, then the turn.
		_take_hurt(now)


func _take_hurt(now: float) -> void:
	_hurt_from = _hurt_pending_from
	_hurt_at = now
	_known_enemy = _hurt_pending_from
	_hurt_pending_at = INF


func _lose(p: GSBotProfile, now: float) -> void:
	_visible = false
	_lost_at = now
	aim.release()
	_peeking = _rng.next_unit() < p.peek + style.peek_b
	_chase_lost = _rng.next_unit() < p.aggression + style.aggression_b
	_grenade_ready = _rng.next_unit() < p.grenades


## The target died in plain view: forgotten, and the style hears of the kill.
func _target_down() -> void:
	_forget_target()
	style.on_kill()


func _forget_target() -> void:
	target_id = -1
	_visible = false
	_last_seen_pos = Vector3.INF
	_last_seen_at = -INF
	aim.forget()
	_mem_dirty = true
