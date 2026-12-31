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
