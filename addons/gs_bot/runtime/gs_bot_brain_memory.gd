extends "gs_bot_brain_native.gd"

## [GSBotBrain]'s memory of its target, its pain and its sounds: noticing, losing and forgetting in script, and the
## same in one GSSimBotMind.sense call on the memory the mind keeps. The script fields stay current either way, so
## the script path can take over on any think. Split out of gs_bot_brain.gd for file size; nothing else names it.

## GSSimBotMind.roam's modes: walk to the waypoint, go to the goal, go to an urgent goal.
const G_WAYPOINT := 0
const G_POST := 1
const G_URGENT := 2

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
# What the mind's rules were last built from.
var _rules_settings: GSBotSettings = null
var _rules_rev := -1
var _rules_style := -1
var _rules_id := -1
var _rules_team := -1
var _rules_error := NAN
