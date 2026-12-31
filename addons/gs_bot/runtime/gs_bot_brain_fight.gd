extends "gs_bot_brain_calm.gd"

## A fight in one native call, which keeps the profile and the standoff clock (GSSimBotMind.fight_act).
## Script still asks how fast the shot flies, and which way a carrier or an attacker is headed. Split out of
## gs_bot_brain.gd for file size; nothing else names it.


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
