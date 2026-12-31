extends "gs_bot_brain_native.gd"

## [GSBotBrain]'s memory of its target, its pain and its sounds: noticing, losing and forgetting in script, and the
## same in one GSSimBotMind.sense call on the memory the mind keeps. The script fields stay current either way, so
## the script path can take over on any think. Split out of gs_bot_brain.gd for file size; nothing else names it.

## GSSimBotMind.roam's modes: walk to the waypoint, go to the goal, go to an urgent goal.
const G_WAYPOINT := 0
const G_POST := 1
const G_URGENT := 2

## Whom the sensing sees this think; [method GSBotBrain.think] takes it.
var _sensed: GSBotContact = null
# Whether the mind already told the style of the target it met or killed (a row that marks).
var _marks_told := false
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


## The sensing's answer into the script's fields; the target seen, if any, in [member _sensed].
func _sense_apply(r: PackedFloat64Array, world: GSBotWorld, now: float) -> void:
	_sensed = _mind.sense_taken(self, r, world, now)


## The target [param c] seen this think, with the event bits [param e]: a new engagement's rolls, then where it is.
func _sense_seen(c: GSBotContact, e: int, react_at: float, hesitate_until: float, now: float) -> void:
	_mind.sense_seen(self, c, e, react_at, hesitate_until, now)


## Hands the mind the route when script has changed it, or forgotten its goal, since.
func _road_sync() -> void:
	if not _road_dirty and _mind == _road_mind and _route_goal == _road_goal:
		return
	_mind.road_load(_route_goal, _route, _route_rides)
	_road_mind = _mind
	_road_goal = _route_goal
	_road_dirty = false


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


func _memory_push() -> void:
	_mind.memory_take(self)


func _forget_target() -> void:
	aim._n.life_forget(self)
