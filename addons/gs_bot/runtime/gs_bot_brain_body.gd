extends "gs_bot_brain_fetch.gd"

## A whole think's choice, intent, tricks and unstick in one native call (GSSimBotMind.think_act), on what the mind keeps
## of the body between thinks: the engagement's rolls and marks, the strafe, the hesitation. Script answers what only the
## game can (waypoints, walls; routes and rides where gs_sim cannot ask for them) where the call says it stopped. Split out of gs_bot_brain.gd for file size;
## nothing else names it.

## Whether brains act a whole think in one native call, when every step of it is native; off, one call each in script's
## order. The same intent and draws.
static var native_body := true
static var _body_known := -1
const _NO_ROW: PackedFloat64Array = []

## How much of a think [method _think_native] did: nothing, the choice, the tricks as well, or all of it.
const T_SCRIPT := 0
const T_ACTED := 1
const T_TRICKED := 2
const T_DONE := 3
## GSSimBotMind.think_act's flags past act_calm's.
const B_SEEN := 8
const B_GOING := 16
const B_PRESS := 32
const B_GROUNDED := 64
const B_WALL_RUNNING := 128
const B_AIR_JUMP := 256
const B_RIDING := 512
const B_WAYS := 1024
## How many values its io and its answer hold.
const B_IO := 9
const B_ROW := 28
## Where it stopped.
const ST_DONE := 0
const ST_ROAM := 1
const ST_STYLE_WALK := 2
const ST_LISTEN_WALK := 3
const ST_GOING := 4
const ST_COVER_WALK := 5
const ST_VANTAGE := 6
const ST_HIDE := 7
const ST_HIDE_RELOAD := 8
const ST_WALL := 9
## Its answer's button bits.
const P_FIRE := 1
const P_CROUCH := 2
const P_JUMP := 4
const P_WALK := 8
const P_AIR_JUMP := 16
const P_THROW := 32
const P_USE := 64
## What happened in it.
const H_FIRST_SHOT := 1
const H_BUSY := 2
const H_SEARCHED := 8
const H_HEARD_OUT := 16
const H_PICKED := 512
## Its states (the first is the goal's own kind when there is one) and scenes by number.
const B_STATES: Array[StringName] = [&"roam", &"fight", &"retreat", &"cover", &"peek", &"sneak", &"reposition", &"vantage",
		&"rush", &"search", &"listen", &"pickup"]
const B_SCENES: Array[StringName] = [&"fight", &"close", &"chase", &"flee", &"roam", &"cover"]
const S_SEARCH := 9
const S_LISTEN := 10

## Thinks acted in that call, for a suite.
var bodies_native := 0
# The mind that keeps the body now, null while script does.
var _body_mind: Object = null:
	set(value):
		if value != _body_mind:
			_body_mind = value
			_row_touch()
var _body_row := PackedFloat64Array()
var _body_io := PackedFloat64Array()
# What GSSimBotMind.set_think last had the values of.
var _think_mind: Object = null
var _think_settings: GSBotSettings = null
var _think_rev := -1
var _think_slide := NAN
var _think_row := PackedFloat64Array()
# The style revision whose aim factors the aim has.
var _aim_style := -1


## Whether the gs_sim extension's GSSimBotMind acts whole thinks (and [member native_body] lets it).
static func _body_available() -> bool:
	if _body_known < 0:
		_body_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"think_act") else 0
	return native_body and _body_known == 1


## The style's own aim factors into the aim, once per change of style.
func _aim_styled() -> void:
	if style.rev == _aim_style:
		return
	_aim_style = style.rev
	aim.reach_k = style.reach_k
	aim.burst_k = style.burst_k


## Hands the body to the mind.
func _body_in() -> bool:
	var row := _body_row
	_body_row = PackedFloat64Array()  # one owner, so the writes below do not copy
	if row.size() != 11:
		row.resize(11)
	row[0] = aim.react_at
	row[1] = aim.engaged_at
	row[2] = aim.first_shot_at
	row[3] = aim.first_shot_error
	row[4] = _strafe
	row[5] = _strafe_until
	row[6] = _strafe_eased
	row[7] = _hesitate_until
	row[8] = 1.0 if _roll_stop else 0.0
	row[9] = 1.0 if _roll_crouch else 0.0
	row[10] = 1.0 if _roll_cover else 0.0
	_body_row = row
	if not _mind.body_load(row):
		return false
	_body_mind = _mind
	return true


## Takes the body back into script, which has the marks and rolls already ([method _sense_seen] and the first shot's event).
func _body_out() -> void:
	if _body_mind == null:
		return
	var row: PackedFloat64Array = _body_mind.body_state()
	_body_mind = null
	_strafe = row[4]
	_strafe_until = row[5]
	_strafe_eased = row[6]


## Whether the mind can act this whole think, with everything it reads handed over.
func _body_ready(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile) -> bool:
	if not _body_available() or world == null or _mind == null or aim._n != _mind:
		return false
	if policy != null and policy.active(p, id):
		return false
	if not GSBotTricks._native_available() or not GSBotUnstick._native_available() or not _calm_ready(me, world, p):
		return false
	if seen != null and (not _fight_available() or not aim._solver_ready() or not _fight_sync(p)):
		return false
	if tricks._held != _mind:
		tricks._hand_to(_mind)
	if _unstick._held != _mind:
		_unstick._hand_to(_mind)
	if not _think_sync(p):
		return false
	return _body_mind == _mind or _body_in()


## Hands the mind the profile it moves with when it changed.
func _think_sync(p: GSBotProfile) -> bool:
	if (_mind == _think_mind and settings == _think_settings and settings.revision == _think_rev
			and tricks.slide_speed == _think_slide):
		return true
	var row := _think_row
	_think_row = PackedFloat64Array()  # one owner, so the writes below do not copy
	if row.size() != 9:
		row.resize(9)
	row[0] = p.jump
	row[1] = p.trick_chain
	row[2] = p.cover_crouch
	row[3] = p.trick_delay
	row[4] = p.air_jump
	row[5] = p.wall_run
	row[6] = p.slide
	row[7] = tricks.slide_speed
	row[8] = p.stranded_sec
	_think_row = row
	if not _mind.set_think(row):
		return false
	_think_mind = _mind
	_think_settings = settings
	_think_rev = settings.revision
	_think_slide = tricks.slide_speed
	return true


## GSBotBrain._act, the tricks and the unstick on the mind: how much of it was done (T_*). T_SCRIPT changed nothing.
func _think_native(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> int:
	if not _body_ready(me, seen, world, p):
		return T_SCRIPT
	var looks := seen == null and _fetch_ready(me, world, p)
	return _think_ask(me, seen, world, p, now, dt, out, looks, _walk_ready(world, me.team), _NO_ROW)


## [method _think_native] on a mind that has everything: [param looks] when it may look the floor over, [param ways] when
## it may walk. [param told] is the call's answer when a batch already asked it (GSBotThinkAll), else empty.
func _think_ask(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent,
		looks: bool, ways: bool, told: PackedFloat64Array) -> int:
	var free := goal.dest == Vector3.INF
	var presses := goal.presses_on()
	var flags := ((B_GROUNDED if me.grounded else 0) | (B_WALL_RUNNING if me.wall_running else 0)
			| (B_AIR_JUMP if me.air_jump_ready else 0) | (B_RIDING if _climb != null else 0))
	var to := goal.dest
	var mode := -1
	var speed := 0.0
	var a := goal.face
	var b := _last_seen_vel
	var c := Vector3.ZERO
	if seen != null:
		flags |= B_SEEN | (B_GOING if goal.urgent and not free else 0) | (B_PRESS if presses else 0)
		if style.active and not (goal.urgent or presses):
			flags |= C_STYLE
		speed = _shot_speed(me, world)
		a = seen.aim_point()
		b = seen.velocity
		c = seen.position
	else:
		var tethered := goal.urgent or goal.strays(me.position) or presses
		if free:
			to = _waypoint
		if looks:
			flags |= B_FETCH
		mode = _calm_mode(to, p, now, looks)
		if tethered:
			flags |= C_TETHERED
		if style.active:
			flags |= C_STYLE | (C_FREE if free and not tethered else 0)
	if ways:
		flags |= B_WAYS
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	var io := _body_io
	_body_io = PackedFloat64Array()  # one owner, so the writes below do not copy
	if io.size() != B_IO:
		io.resize(B_IO)
	io[0] = aim.yaw
	io[1] = aim.pitch
	io[2] = _rng._counter
	io[3] = style._rng._counter
	io[4] = now
	io[5] = dt
	io[6] = speed
	io[7] = me.health
	io[8] = me.magazine
	var r := told
	while true:
		if r.is_empty():
			r = _mind.think_act(flags, mode, me.eye(), me.position, me.velocity, to, a, b, c, io)
		if r.size() != B_ROW:
			_body_io = io
			aim._demote()
			return T_SCRIPT
		if flags & C_STYLE:
			style.told(r[8], r[9], r[10])
		if int(r[0]) != ST_VANTAGE:
			break
		if not _style_vantage(me, world, now, Vector3(r[17], r[18], r[19])):
			flags &= ~C_STYLE  # nowhere to go: the rest of the think, without a phase
		io[3] = style._rng._counter
		r = _NO_ROW
	_body_io = io
	bodies_native += 1
	if seen != null:
		_standoff(me.position, now)
	_body_apply(me, seen, now, r, out)
	_body_count(int(r[15]), int(r[6]), seen != null, flags, t)
	return _body_rest(me, seen, world, p, now, dt, r, out)


# hot-script: a sound given up or a waypoint picked, now and then
## What a think did that the script's fields mirror.
func _body_told(events: int) -> void:
	if events & H_HEARD_OUT:
		_heard_at = -INF
		_hurt_at = -INF
	if events & H_PICKED:
		var told: PackedVector3Array = _mind.pick_told()
		_waypoint = told[0]
		_known_enemy = told[1]
		picks_native += 1


## GSSimBotMind.think_act's answer [param r] into the script's fields and the intent.
func _body_apply(me: GSBotContact, seen: GSBotContact, now: float, r: PackedFloat64Array, out: GSBotIntent) -> void:
	var events := int(r[12])
	if events & H_LOOKED:
		looks_native += 1
	elif events & H_BUSY:
		if pickup._held != _mind:  # else the mind dropped its errand itself
			pickup.cancel()
	elif int(r[15]) == C_ROAMED and not goal.urgent:
		pickup.idled(now)
	if events & H_FIRST_SHOT:
		aim.first_shot_at = r[26]
		aim.first_shot_error = r[27]
	if events & H_SEARCHED:
		_last_seen_pos = Vector3.INF
	if events & (H_HEARD_OUT | H_PICKED):
		_body_told(events)
	_rng._counter = int(r[7])
	aim.yaw = r[1]
	aim.pitch = r[2]
	var state := int(r[6])
	out.state = goal.kind if state == 0 and goal.dest != Vector3.INF else B_STATES[state]
	out.move = Vector2(r[3], r[4])
	var buttons := int(r[5])
	if buttons:
		out.fire = buttons & P_FIRE != 0
		out.crouch = buttons & P_CROUCH != 0
		out.jump = buttons & P_JUMP != 0
		out.walk = buttons & P_WALK != 0
		out.air_jump = buttons & P_AIR_JUMP != 0
		if buttons & P_USE:
			out.use = true
		if buttons & P_THROW:
			out.throw = true
			_grenade_ready = false
	_scene = B_SCENES[int(r[16])]
	_scene_up = seen.position.y - me.position.y if seen != null else 0.0
	_walked(int(r[11]), events, now)


## The suite's counters and the profiler's parts, as the steps of their own keep them; [param t] when it began, 0 untimed.
func _body_count(what: int, state: int, fought: bool, flags: int, t: int) -> void:
	var part := GSBotClock.A_STYLE
	if flags & C_STYLE:
		styles_native += 1
	if fought:
		fights_native += 1
		if flags & B_GOING or flags & B_PRESS and state != 2:
			fights_going += 1
		part = GSBotClock.A_FIGHT
	else:
		calms_native += 1
		if what != C_ROAM:
			calms_acted += 1
		if what == C_RECALLED:
			recalls_native += 1
			part = GSBotClock.A_SEARCH if state == S_SEARCH else GSBotClock.A_LISTEN
		elif what == C_ROAMED:
			roams_native += 1
			part = GSBotClock.A_ROAM
		elif what == C_FETCHED:
			fetches_native += 1
			part = GSBotClock.A_PICKUP
	if t:
		GSBotClock.add(_clock, part, t)


## Does in script what the mind stopped for, and says how much of the think is done.
func _body_rest(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float,
		r: PackedFloat64Array, out: GSBotIntent) -> int:
	var at := Vector3(r[17], r[18], r[19])
	match int(r[0]):
		ST_DONE:
			tricks.count(int(r[14]))
			var stuck := int(r[13])
			# With nothing to free it from and nothing left of the last time, there is nothing to say.
			if _climb == null and (stuck != 0 or _unstick.level != 0 or _stranded_logged):
				if _unstick.take(stuck, me.position, world) == 0:
					_stranded_logged = false
				else:
					_stuck_act(me, world, out)
			return T_DONE
		ST_WALL:
			tricks.take(GSBotTricks.R_PROBE, _mind, me, world, _rng, out)
			return T_TRICKED
		ST_ROAM:
			var t := Time.get_ticks_usec() if GSBotClock.on else 0
			_floor_looked = int(r[12]) & H_LOOKED != 0
			_roam(me, world, p, now, dt, out)
			_floor_looked = false
			if t:
				GSBotClock.add(_clock, GSBotClock.A_ROAM, t)
		ST_STYLE_WALK:
			var dir := _toward(me, world, at)
			_set_move(out, dir)
			_style_look(me.eye(), dir, int(r[20]), Vector3(r[21], r[22], r[23]), dt)
		ST_GOING:
			_set_move(out, _toward(me, world, goal.dest) + Vector2(r[24], r[25]))
		ST_HIDE, ST_HIDE_RELOAD:
			_style_cover(me, seen, world, now, int(r[0]) == ST_HIDE_RELOAD, out)
		_:
			_set_move(out, _toward(me, world, at))
	return T_ACTED
