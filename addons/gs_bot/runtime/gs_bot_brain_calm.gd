extends "gs_bot_brain_style.gd"

## What [GSBotBrain] does with nobody in sight, in one native call (GSSimBotMind.act_calm): its style's phase, else its
## search or listen, else its roam. Script still walks the roads, rides and pickups the mind cannot ask for. Split out of
## gs_bot_brain.gd for file size; nothing else names it.

## Whether brains with nobody in sight choose and act in one native call, when their style, recall and roam are all
## native; off, one call each in script's order. The same choices and draws.
static var native_calm := true
static var _calm_known := -1

## GSSimBotMind.act_calm's first value past style_lead's own.
const C_ROAM := 0
const C_RECALLED := 5
const C_ROAMED := 6
## GSSimBotMind.act_calm's flags.
const C_STYLE := 1
const C_FREE := 2
const C_TETHERED := 4
## Where the recall's and the roam's own rows start in the answer.
const C_ROW := 4

## Thinks with nobody in sight decided in one native call, and those that also acted there, for a suite.
var calms_native := 0
var calms_acted := 0
# The mind GSSimBotMind.set_calm was last given these values for.
var _calm_mind: Object = null
var _calm_memory := NAN
var _calm_glance := NAN
var _calm_prediction := NAN
var _calm_smooth := NAN
var _calm_rate := NAN


## Whether the gs_sim extension's GSSimBotMind acts calm bots (and [member native_calm] lets it).
static func _calm_available() -> bool:
	if _calm_known < 0:
		_calm_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"act_calm") else 0
	return native_calm and _calm_known == 1


## Whether the mind can act this calm think, with everything it reads handed over.
func _calm_ready(me: GSBotContact, world: GSBotWorld, p: GSBotProfile) -> bool:
	if not _calm_available() or me.id != id or _rules_id != id or not _sense_can(world) or not _act_on():
		return false
	if not _recall_available() or not _roam_available():
		return false
	if style.active and not (_style_available() and style.home_to(_mind)):
		return false
	if _mem_dirty:
		_memory_push()
	if _mind != _glance_held:
		_glance_hand_to(_mind)
	_road_sync()
	var turn := aim.settings.profile
	# By value: a game or a test may write a profile without a new revision.
	if (_mind != _calm_mind or p.memory != _calm_memory or p.glance != _calm_glance or turn.prediction != _calm_prediction
			or turn.turn_smooth != _calm_smooth or turn.turn_rate != _calm_rate):
		_calm_mind = _mind
		_calm_memory = p.memory
		_calm_glance = p.glance
		_calm_prediction = turn.prediction
		_calm_smooth = turn.turn_smooth
		_calm_rate = turn.turn_rate
		_mind.set_calm(_calm_memory, _calm_prediction, _calm_smooth, _calm_rate, _calm_glance)
	return true


## GSSimBotMind.roam's mode for this think, -1 when script must roam: it picks a waypoint, asks for a route or looks
## over the weapons on the floor, unless the mind [param looks] itself.
func _calm_mode(to: Vector3, p: GSBotProfile, now: float, looks: bool = false) -> int:
	if to == Vector3.INF or not (looks or goal.urgent or pickup.idle(now, p)):
		return -1
	if goal.dest == Vector3.INF:
		return G_WAYPOINT
	return G_URGENT if goal.urgent else G_POST


## GSBotBrain._act with nobody in sight, in one call on the mind. False, with nothing changed, when script must choose.
func _calm_native(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent, tethered: bool) -> bool:
	if not _calm_ready(me, world, p):
		return false
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	calms_native += 1
	var free := goal.dest == Vector3.INF
	var to := _waypoint if free else goal.dest
	var mode := _calm_mode(to, p, now)
	var flags := C_TETHERED if tethered else 0
	if style.active:
		styles_native += 1
		flags |= C_STYLE | (C_FREE if free and not tethered else 0)
	var eye := me.eye()
	var r: PackedFloat64Array
	while true:
		r = _mind.act_calm(flags, mode, eye, me.position, _last_seen_vel, to, goal.face, aim.yaw, aim.pitch, now, dt,
			style._rng._counter, _rng._counter)
		if flags & C_STYLE:
			style.told(r[1], r[2], r[3])
		if int(r[0]) != S_VANTAGE:
			break
		if not _style_vantage(me, world, now, Vector3(r[12], r[13], r[14])):
			flags &= ~C_STYLE  # nowhere to go: the rest of the think, without a phase
	var what := int(r[0])
	var part := GSBotClock.A_STYLE
	if what == C_ROAM:
		_roam(me, world, p, now, dt, out)
		part = GSBotClock.A_ROAM
	elif what == C_RECALLED:
		calms_acted += 1
		_recall_apply(me, world, r, C_ROW, out)
		part = GSBotClock.A_SEARCH if int(r[C_ROW]) == R_SEARCH else GSBotClock.A_LISTEN
	elif what == C_ROAMED:
		calms_acted += 1
		if not goal.urgent:
			pickup.idled(now)
		out.state = &"roam" if free else goal.kind
		_roam_apply(r, C_ROW, out)
		part = GSBotClock.A_ROAM
	else:
		calms_acted += 1
		_style_apply(me, world, eye, r, dt, out)
	if t:
		GSBotClock.add(_clock, part, t)
	return true
