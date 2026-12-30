extends "gs_bot_brain_goal.gd"

## The walk along the game's routes in the mind (GSSimBotMind.walk_to, and inside think_act): it asks the world for a route
## and the ladder behind a ride itself, passes corners and starts ladder rides; script keeps a copy of the route and the
## ride for the game to read. The profiler's route and ladder query parts are counted for script walks only. Split out of
## gs_bot_brain.gd for file size; nothing else names it.

## Routes asked for and rides reached by the mind, for a suite.
var routes_native := 0
var rides_native := 0
# The mind that has the world's answers, that world's instance id and the team it answers for.
var _ways_mind: Object = null
var _ways_world := 0
var _ways_team := 0


## Whether the mind may walk by [param world], with its answers for [param team] and the route handed over.
func _walk_ready(world: GSBotWorld, team: int) -> bool:
	if world == null or _mind == null:
		return false
	if _mind != _ways_mind or world.get_instance_id() != _ways_world or team != _ways_team:
		_mind.set_ways(Callable(world, &"route_detail_as").bind(team), Callable(world, &"ladder"))  # perf-lint: allow dynamic_call once per world and team; the mind asks through these
		_ways_mind = _mind
		_ways_world = world.get_instance_id()
		_ways_team = team
	_road_sync()
	return true


func _toward_route(me: GSBotContact, world: GSBotWorld, goal: Vector3) -> Vector2:
	if not _walk_ready(world, me.team):
		return super(me, world, goal)
	var r: PackedFloat64Array = _mind.walk_to(me.position, goal, _climb != null, _now)
	if r.size() != 4:
		return super(me, world, goal)
	_mind.think_walked(self, int(r[2]), int(r[3]), _now)
	return Vector2(r[0], r[1])
