extends "gs_bot_brain_memory.gd"

## [GSBotBrain]'s style in native calls: [method GSBotStyle.lead] and [method GSBotStyle.after_fight] with their legs
## and look, on the phase the mind keeps (GSSimBotMind.style_lead, style_after_fight). Script answers the queries only
## the game can: waypoints, walkable points, routes and rides. Split out of gs_bot_brain.gd for file size; nothing
## else names it.

## Whether brains play their style natively when the mind senses and steers; off, in script. The same choices and draws.
static var native_style := true
static var _style_known := -1

## GSSimBotMind.style_lead's and style_after_fight's first value.
const S_WALKED := 1
const S_VANTAGE := 2
const S_WALK := 3
const S_HIDE := 5
const S_HIDE_RELOAD := 6
const S_RUSH := 7
## GSSimBotMind.style_lead's look when the script walks.
const L_POINT := 1
const L_LEGS := 2
## GSSimBotMind.style_lead's states.
const STYLE_STATES: Array[StringName] = [&"", &"cover", &"peek", &"sneak", &"reposition", &"vantage", &"rush"]

## Styles led and fights styled natively, for a suite.
var styles_native := 0


## Whether the gs_sim extension's GSSimBotMind plays styles (and [member native_style] lets it).
static func _style_available() -> bool:
	if _style_known < 0:
		_style_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"style_lead") else 0
	return native_style and _style_known == 1


## Gets the mind ready for this bot's style: its phase and row, and the route. False when script must play it.
func _style_ready(me: GSBotContact, world: GSBotWorld) -> bool:
	if not _style_available() or me.id != id or _rules_id != id or not _sense_can(world) or not _act_on():
		return false
	if not style.home_to(_mind):
		return false
	_road_sync()
	return true


## [method GSBotStyle.lead] in the mind: 1 when a phase took this tick, 0 when none did, -1 when script must lead.
func _style_lead_native(me: GSBotContact, world: GSBotWorld, now: float, dt: float, out: GSBotIntent, free: bool) -> int:
	if not _style_ready(me, world):
		return -1
	if _mem_dirty:
		_memory_push()
	if _mind != _glance_held:
		_glance_hand_to(_mind)
	styles_native += 1
	var turn := aim.settings.profile
	var eye := me.eye()
	var r: PackedFloat64Array = _mind.style_lead(eye, me.position, aim.yaw, aim.pitch, now, dt, free, style._rng._counter,
		turn.prediction, turn.turn_smooth, turn.turn_rate)
	style.told(r[1], r[2], r[3])
	while int(r[0]) == S_VANTAGE:
		if not _style_vantage(me, world, now, Vector3(r[12], r[13], r[14])):
			return 0
		r = _mind.style_lead(eye, me.position, aim.yaw, aim.pitch, now, dt, free, style._rng._counter,
			turn.prediction, turn.turn_smooth, turn.turn_rate)
		style.told(r[1], r[2], r[3])
	if int(r[0]) == 0:
		return 0
	_style_apply(me, world, eye, r, dt, out)
	return 1


## GSSimBotMind.style_lead's answer [param r], a phase that took this tick, into the aim and the intent.
func _style_apply(me: GSBotContact, world: GSBotWorld, eye: Vector3, r: PackedFloat64Array, dt: float, out: GSBotIntent) -> void:
	var what := int(r[0])
	var state := STYLE_STATES[int(r[11])]
	out.state = state
	if what == S_WALK:
		var dir := _toward(me, world, Vector3(r[12], r[13], r[14]))
		_set_move(out, dir)
		out.walk = r[9] > 0.0
		_style_look(eye, dir, int(r[15]), Vector3(r[16], r[17], r[18]), dt)
	else:
		aim.yaw = r[4]
		aim.pitch = r[5]
		out.move = Vector2(r[6], r[7])
		if what == S_WALKED:
			out.walk = r[9] > 0.0
			_corners_passed(int(r[8]))
		else:
			out.crouch = r[10] > 0.0
	_scene = &"flee" if state == &"cover" and (what == S_WALKED or what == S_WALK) else &"cover"


## The look of a phase whose legs script walked toward [param dir].
func _style_look(eye: Vector3, dir: Vector2, kind: int, point: Vector3, dt: float) -> void:
	if kind == L_POINT:
		var _v := aim.look_at_point(eye, point, dt)
	elif kind == L_LEGS:
		var _w := aim.look_at_point(eye, eye + Vector3(dir.x, 0.0, dir.y), dt)


## [method GSBotStyle._to_vantage] in the mind over the world's waypoints: whether a phase was begun.
func _style_vantage(me: GSBotContact, world: GSBotWorld, now: float, away_from: Vector3) -> bool:
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	var points := world.waypoints()
	if t:
		GSBotClock.add(_clock, GSBotClock.Q_WAYPOINTS, t)
	var r: PackedFloat64Array = _mind.style_vantage(points, world.sight_callable(), me.position, away_from, now, style._rng._counter)
	style.told(r[1], r[2], r[3])
	return r[0] > 0.0


## [method GSBotStyle.after_fight] in the mind. False, with nothing changed, when script must do it.
func _style_fight_native(me: GSBotContact, c: GSBotContact, world: GSBotWorld, now: float, out: GSBotIntent) -> bool:
	if not _style_ready(me, world):
		return false
	styles_native += 1
	var r: PackedFloat64Array = _mind.style_after_fight(me.position, c.position, aim.yaw, now, out.fire, out.state == &"retreat",
		me.magazine, style._rng._counter)
	style.told(r[1], r[2], r[3])
	var what := int(r[0])
	if what == 0:
		return true
	if what == S_RUSH:
		out.move = Vector2(r[4], r[5])
		out.crouch = false
		out.state = &"rush"
		_scene = &"close"
		return true
	if what == S_HIDE or what == S_HIDE_RELOAD:
		_style_cover(me, c, world, now, what == S_HIDE_RELOAD, out)
	else:
		_style_legs(me, world, r, out)
	out.walk = false
	out.crouch = false
	out.state = &"cover"
	_scene = &"flee"
	return true


## Takes cover from [param c] and walks there.
func _style_cover(me: GSBotContact, c: GSBotContact, world: GSBotWorld, now: float, reload: bool, out: GSBotIntent) -> void:
	var r := _style_hide(me, c, world, now)
	GSLog.trace(CHANNEL, "bot takes cover", {"bot": id, "why": &"reload" if reload else &"peek", "style": style.label()})  # perf-lint: allow alloc once per cover taken
	_style_legs(me, world, r, out)


## The legs of style_after_fight's answer [param r]: walked in the mind, or toward the point in script.
func _style_legs(me: GSBotContact, world: GSBotWorld, r: PackedFloat64Array, out: GSBotIntent) -> void:
	if int(r[0]) == S_WALKED:
		out.move = Vector2(r[4], r[5])
		_corners_passed(int(r[6]))
	else:
		_set_move(out, _toward(me, world, Vector3(r[7], r[8], r[9])))


## [method GSBotStyle._hide] in the mind: style_after_fight's answer again, now with somewhere to go.
func _style_hide(me: GSBotContact, c: GSBotContact, world: GSBotWorld, now: float) -> PackedFloat64Array:
	var walkable := Callable(world, &"walkable_near") if world.walkable_fn.is_valid() else Callable()  # perf-lint: allow dynamic_call once per cover taken
	var r: PackedFloat64Array = _mind.style_hide(walkable, world.sight_callable(), me.position, c.position, c.eye(), aim.yaw, now,
		settings.profile.cover_crouch, style._rng._counter)
	style.told(r[1], r[2], r[3])
	return r
