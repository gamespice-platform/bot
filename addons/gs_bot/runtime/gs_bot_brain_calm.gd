extends "gs_bot_brain_style.gd"

## What [GSBotBrain] does with nobody in sight, in one native call (GSSimBotMind.act_calm): its style's phase, else its
## search or listen, else its roam. Script still walks the roads, rides and pickups the mind cannot ask for. Split out of
## gs_bot_brain.gd for file size; nothing else names it.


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


## Whether the mind can act this calm think, with everything it reads handed over.
func _calm_ready(me: GSBotContact, world: GSBotWorld, p: GSBotProfile) -> bool:
	if style.active and not style.home_to(_mind):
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
