extends "gs_bot_brain_fight.gd"

## [method GSBotGoal.plan] and the ladder ride ([GSBotClimb]) in the mind (GSSimBotMind.goal_plan, climb_begin, climb_step).
## Script still answers the world's waypoints and walkable points, asked only when a plan needs them. Split out of
## gs_bot_brain.gd for file size; nothing else names it.


## Goals planned and ladders begun natively, for a suite.
var goals_native := 0
var climbs_native := 0
# The goal last looked up, and whether it plans as GSBotGoal does.
var _goal_seen: GSBotGoal = null
var _goal_stock_is := false
# The mind that holds the ride under way; null for a script ride.
var _climb_mind: Object = null
