extends "gs_bot_brain_fight.gd"

## [method GSBotGoal.plan] and the ladder ride ([GSBotClimb]) in the mind (GSSimBotMind.goal_plan, climb_begin, climb_step).
## Script still answers the world's waypoints and walkable points, asked only when a plan needs them. Split out of
## gs_bot_brain.gd for file size; nothing else names it.

## Whether brains plan their goal and climb ladders in GSSimBotMind; off, script. The same jobs, draws and legs.
static var native_goal := true
static var _goal_known := -1

## GSSimBotMind.goal_plan's roles and jobs, by number.
const GOAL_ROLES: Array[StringName] = [GSBotObjective.ROAM, GSBotObjective.DEFEND, GSBotObjective.ATTACK, GSBotObjective.SUPPORT]
const GOAL_KINDS: Array[StringName] = [&"", &"return", &"capture", &"grab", &"intercept", &"escort", &"hold", &"defend"]
## How many values it takes and answers.
const GOAL_IO := 25
const GOAL_ROW := 15

## Goals planned and ladders begun natively, for a suite.
## [GSBotGoal]'s methods a native plan answers for itself.
const PLAN_HOOKS: PackedStringArray = ["plan", "due", "strays", "presses_on", "arrived", "_plan_point", "_aim_at", "_clear",
		"_takes_flag", "_recover", "_take_spot", "_musters", "_teammate_carrier", "_spot_near"]
var _goal_seen: GSBotGoal = null
var _goal_stock_is := false
var goals_native := 0
var climbs_native := 0
var _goal_io := PackedFloat64Array()
# The mind that holds the ride under way; null for a script ride.
var _climb_mind: Object = null


## Whether the gs_sim extension's GSSimBotMind plans goals and climbs (and [member native_goal] lets it).
static func _goal_available() -> bool:
	if _goal_known < 0:
		_goal_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"goal_plan") else 0
	return native_goal and _goal_known == 1


## Plans the job that is due, on the mind when it can.
func _plan_goal(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float) -> void:
	goal.threat_at = now if _visible else maxf(_hurt_at, _last_seen_at)
	if not world.objective.active or not _goal_available() or not _goal_stock() or not _goal_native(me, world, p, now):
		goal.plan(me, world.objective, world, p, _rng, now)


# hot-script: looks a goal's class up once per goal, so that an override is never skipped
## Whether the goal plans as [GSBotGoal] does, so that the mind may plan for it.
func _goal_stock() -> bool:
	if goal != _goal_seen:
		_goal_seen = goal
		_goal_stock_is = not GSNativeHooks.overridden(goal, GSBotGoal, PLAN_HOOKS, "the native bot job")
	return _goal_stock_is


## GSBotGoal.plan for an active objective on the mind. False, with nothing changed, when script must plan.
func _goal_native(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float) -> bool:
	var mind := _mind if _mind != null else aim._n
	if mind == null:
		return false
	var o := world.objective
	var g := goal
	var role := o.role_of(me.id)
	var io := _goal_io
	_goal_io = PackedFloat64Array()  # one owner, so the writes below do not copy
	if io.size() != GOAL_IO:
		io.resize(GOAL_IO)
	io[0] = now
	io[1] = g._free_until
	io[2] = g._hold_until
	io[3] = g.threat_at
	io[4] = GOAL_KINDS.find(g.kind)
	io[5] = g.dest.x
	io[6] = g.dest.y
	io[7] = g.dest.z
	io[8] = g.anchor.x
	io[9] = g.anchor.y
	io[10] = g.anchor.z
	io[11] = g.leash
	io[12] = g.face.x
	io[13] = g.face.y
	io[14] = g.face.z
	io[15] = _rng._counter
	io[16] = p.defend_radius
	io[17] = p.objective_focus
	io[18] = o.point.x
	io[19] = o.point.y
	io[20] = o.point.z
	io[21] = o.point_radius
	io[22] = o.point_owner
	io[23] = 0.0 if o.muster.ready(me.team) else 1.0
	io[24] = 1.0 if g.urgent else 0.0
	_goal_io = io
	# The two world queries as callables, made once per plan (every GSBotGoal.REPLAN), not per tick.
	var r: PackedFloat64Array = mind.goal_plan(me.id, me.team, maxi(GOAL_ROLES.find(role), 0), me.position,
			o._known, o._home, o._flag, o._capture, o._state, o._carrier, io, world.waypoints, world.walkable_near)
	if r.size() < GOAL_ROW:
		return false
	goals_native += 1
	g._next = now + (g._offset if g._next == -INF else GSBotGoal.REPLAN)
	g.role = role
	g.kind = GOAL_KINDS[int(r[0])]
	g.urgent = r[1] != 0.0
	g.dest = Vector3(r[2], r[3], r[4])
	g.anchor = Vector3(r[5], r[6], r[7])
	g.leash = r[8]
	g.face = Vector3(r[9], r[10], r[11])
	g._free_until = r[12]
	g._hold_until = r[13]
	_rng._counter = int(r[14])
	return true


func _climb_begun() -> void:
	_climb_mind = null
	var mind := _mind if _mind != null else aim._n
	if mind != null and _goal_available():
		mind.climb_begin(_climb.box, _climb.to, _climb.since)
		_climb_mind = mind
		climbs_native += 1


func _climb_step(me: GSBotContact, now: float, out: GSBotIntent) -> void:
	if _climb_mind == null:
		super(me, now, out)
		return
	var r: PackedFloat64Array = _climb_mind.climb_step(me.position, now)
	if r.is_empty():
		_end_climb()
		return
	_climb_out(r[0], Vector2(0.0, r[1]), r[2] != 0.0, out)


func _end_climb() -> void:
	super()
	_climb_mind = null
