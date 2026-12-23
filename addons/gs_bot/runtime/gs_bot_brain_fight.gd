extends "gs_bot_brain_calm.gd"

## [method GSBotBrain._fight] in one native call that keeps the profile and the standoff clock (GSSimBotMind.fight_act).
## Script still asks how fast the shot flies, and which way a carrier or an attacker is headed. Split out of
## gs_bot_brain.gd for file size; nothing else names it.

## Whether brains fight in GSSimBotMind.fight_act, a carrier's and an attacker's fight included; off, the older native
## step where it can, else script. The same choices and draws.
static var native_fight := true
static var _fight_known := -1

## GSSimBotMind.fight_act's flags.
const F_STOP := 1
const F_CROUCH := 2
const F_COVER := 4
## How many values it takes and answers.
const F_IO := 15
const F_ROW := 17

## Fight thinks taken natively, and those of them on the way to a goal, for a suite.
var fights_native := 0
var fights_going := 0
# What GSSimBotMind.set_fight last had the values of: the mind, the settings and style behind them, the engagement.
var _fight_mind: Object = null
var _fight_settings: GSBotSettings = null
var _fight_rev := -1
var _fight_style := -1
var _fight_engaged := NAN
var _fight_row := PackedFloat64Array()


## Whether the gs_sim extension's GSSimBotMind fights with its own profile (and [member native_fight] lets it).
static func _fight_available() -> bool:
	if _fight_known < 0:
		_fight_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"fight_act") else 0
	return native_fight and _fight_known == 1


## Metres a second [param me]'s shot flies, 0 for one that lands at once.
func _shot_speed(me: GSBotContact, world: GSBotWorld) -> float:
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	var speed := world.projectile_speed(me) if world != null else 0.0
	if t:
		GSBotClock.add(_clock, GSBotClock.Q_PROJECTILE, t)
	return speed


## Hands the mind the profile it fights with when the settings, the style or the engagement changed.
func _fight_sync(p: GSBotProfile) -> bool:
	if (aim._n == _fight_mind and settings == _fight_settings and settings.revision == _fight_rev and style.rev == _fight_style
			and aim.engaged_at == _fight_engaged):
		return true
	var row := _fight_row
	_fight_row = PackedFloat64Array()  # one owner, so the writes below do not copy
	if row.size() != 17:
		row.resize(17)
	row = aim._pack_profile(row, 0)
	row[12] = p.range * style.range_k
	row[13] = p.strafe * style.strafe_k
	row[14] = p.strafe_jitter
	row[15] = p.strafe_time
	row[16] = p.jump
	_fight_row = row
	if not aim._n.set_fight(row):
		return false
	_fight_mind = aim._n
	_fight_settings = settings
	_fight_rev = settings.revision
	_fight_style = style.rev
	_fight_engaged = aim.engaged_at
	return true


## Keeps the standoff's clock. The mind has its own; this one runs beside it, so a fight handed back to script goes on
## from where it was instead of starting over.
func _standoff(at: Vector3, now: float) -> void:
	if now - _fight_last > 2.0 or at.distance_to(_fight_spot) > STALE_MOVE:
		_fight_spot = at
		_fight_since = now
	_fight_last = now


## GSBotBrain._fight on the mind. False, with nothing changed, when script must fight.
func _fight_act(me: GSBotContact, c: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> bool:
	if aim._n == null or not _fight_available() or not aim._solver_ready() or not _fight_sync(p):
		return false
	var speed := _shot_speed(me, world)
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	var io := _fight_io
	_fight_io = PackedFloat64Array()  # one owner, so the writes below do not copy
	if io.size() != F_IO:
		io.resize(F_IO)
	io[0] = aim.yaw
	io[1] = aim.pitch
	io[2] = aim.react_at
	io[3] = aim.engaged_at
	io[4] = aim.first_shot_at
	io[5] = aim.first_shot_error
	io[6] = _rng._counter
	io[7] = now
	io[8] = dt
	io[9] = speed
	io[10] = me.health
	io[11] = _hesitate_until
	io[12] = _strafe
	io[13] = _strafe_until
	io[14] = _strafe_eased
	_fight_io = io
	var flags := (F_STOP if _roll_stop else 0) | (F_CROUCH if _roll_crouch else 0) | (F_COVER if _roll_cover else 0)
	var r: PackedFloat64Array = aim._n.fight_act(flags, me.eye(), c.aim_point(), c.velocity, me.position, c.position, io)
	if t:
		GSBotClock.add(_clock, GSBotClock.A_FIGHT_IO, t)
	if r.size() < F_ROW:
		aim._demote()
		return false
	fights_native += 1
	_standoff(me.position, now)
	var retreat := _fight_apply(me, c, r, out)
	if goal.urgent and goal.dest != Vector3.INF or not retreat and goal.presses_on():
		# A flag carrier shoots on the move and keeps running home; an attacker keeps going for the flag.
		fights_going += 1
		out.crouch = false
		_set_move(out, _toward(me, world, goal.dest) + Vector2(r[15], r[16]))
	return true
