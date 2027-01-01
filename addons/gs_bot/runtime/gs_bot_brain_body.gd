extends "gs_bot_brain_fetch.gd"

## A whole think's choice, intent, tricks and unstick in one native call (GSSimBotMind.think_act), on what the mind keeps
## of the body between thinks: the engagement's rolls and marks, the strafe, the hesitation. Script answers what only the
## game can (waypoints, walls; routes and rides where gs_sim cannot ask for them) where the call says it stopped. Split out of gs_bot_brain.gd for file size;
## nothing else names it.


## How much of a think its native call did: nothing, the choice, the tricks as well, or all of it.
const T_SCRIPT := 0
const T_ACTED := 1
const T_TRICKED := 2
const T_DONE := 3

## Thinks acted in that call, for a suite.
var bodies_native := 0
# The mind that keeps the body now, null while script does.
var _body_mind: Object = null:
	set(value):
		if value != _body_mind:
			_body_mind = value
			_row_touch()
var _body_row := PackedFloat64Array()
# What GSSimBotMind.set_think last had the values of.
var _think_mind: Object = null
var _think_settings: GSBotSettings = null
var _think_rev := -1
var _think_slide := NAN
var _think_row := PackedFloat64Array()
# The style revision whose aim factors the aim has.
var _aim_style := -1


## The style's own aim factors into the aim, once per change of style.
# hot-script: hook asked only for a subclass that overrides it. Per-tick work here: WRITE IT IN RUST.
func _aim_styled() -> void:
	_mind.take_style(self, style)
