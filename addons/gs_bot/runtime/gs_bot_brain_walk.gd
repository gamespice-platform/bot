extends "gs_bot_brain_goal.gd"

## The walk along the game's routes in the mind (GSSimBotMind.walk_to, and inside think_act): it asks the world for a route
## and the ladder behind a ride itself, passes corners and starts ladder rides; script keeps a copy of the route and the
## ride for the game to read. The profiler's route and ladder query parts are counted for script walks only. Split out of
## gs_bot_brain.gd for file size; nothing else names it.

## Whether brains walk natively where the gs_sim extension has it. The same corners and rides.
static var native_walk := true
static var _walk_known := -1

## What GSSimBotMind.walk_to and think_act say happened: a new route, a ride reached.
const W_ROUTE := 64
const W_RIDE := 128
## The end of a road that stops short of its goal: the goal is not to be had.
const W_ENDED := 1024

## Routes asked for and rides reached by the mind, for a suite.
var routes_native := 0
var rides_native := 0
# The mind that has the world's answers, that world's instance id and the team it answers for.
var _ways_mind: Object = null
var _ways_world := 0
var _ways_team := 0


## Whether the gs_sim extension's GSSimBotMind asks for routes itself (and [member native_walk] lets it).
static func _walk_available() -> bool:
	if _walk_known < 0:
		_walk_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"walk_to") else 0
	return native_walk and _walk_known == 1


## Whether the mind may walk by [param world], with its answers for [param team] and the route handed over.
func _walk_ready(world: GSBotWorld, team: int) -> bool:
	if world == null or _mind == null or not _walk_available():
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
	_walked(int(r[2]), int(r[3]), _now)
	return Vector2(r[0], r[1])


## Takes a native walk into script's copy: the [param passed] corners, or the whole of a new route, and the ride reached.
func _walked(passed: int, events: int, now: float) -> void:
	_corners_passed(passed)
	if events & W_ROUTE:
		routes_native += 1
		_route_goal = _mind.road_goal()
		_route = _mind.road_corners()
		_route_rides = _mind.road_rides()
		_road_mind = _mind
		_road_goal = _route_goal
		_road_dirty = false
	if events & W_ENDED and _route_goal == _waypoint:
		_waypoint = Vector3.INF  # as near as may be: somewhere else next
	if events & W_RIDE:
		rides_native += 1
		_ride_walked(_mind.ride_told(), now)


func _ride_walked(r: PackedFloat64Array, now: float) -> void:
	if r[0] >= 0.0:
		_ride_reached = int(r[0])
	if r.size() < 10:
		return
	var box := AABB(Vector3(r[1], r[2], r[3]), Vector3(r[4], r[5], r[6]))
	_climb = GSBotClimb.begin({"box": box, "to": Vector3(r[7], r[8], r[9])}, now)  # perf-lint: allow alloc once per ladder ride
	# The mind began the same ride as it got there.
	_climb_mind = _mind if _goal_available() else null
	if _climb_mind != null:
		climbs_native += 1
