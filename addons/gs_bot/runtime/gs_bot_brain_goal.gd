extends "gs_bot_brain_fight.gd"

## [method GSBotGoal.plan] and the ladder ride ([GSBotClimb]) in the mind (GSSimBotMind.goal_plan, climb_begin, climb_step).
## Script still answers the world's waypoints and walkable points, asked only when a plan needs them. Split out of
## gs_bot_brain.gd for file size; nothing else names it.


## Goals planned and ladders begun natively, for a suite.
## [GSBotGoal]'s methods a native plan answers for itself.
const PLAN_HOOKS: PackedStringArray = ["plan", "due", "strays", "presses_on", "arrived", "_plan_point", "_aim_at", "_clear",
		"_takes_flag", "_recover", "_take_spot", "_musters", "_teammate_carrier", "_spot_near"]
var _goal_seen: GSBotGoal = null
var _goal_stock_is := false
var goals_native := 0
var climbs_native := 0
# The mind that holds the ride under way; null for a script ride.
var _climb_mind: Object = null


# hot-script: looks a goal's class up once per goal, so that an override is never skipped
## Whether the goal plans as [GSBotGoal] does, so that the mind may plan for it.
func _goal_stock() -> bool:
	if goal != _goal_seen:
		_goal_seen = goal
		_goal_stock_is = not GSNativeHooks.overridden(goal, GSBotGoal, PLAN_HOOKS, "the native bot job")
	return _goal_stock_is
