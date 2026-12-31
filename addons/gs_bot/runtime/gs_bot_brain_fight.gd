extends "gs_bot_brain_calm.gd"

## A fight in one native call, which keeps the profile and the standoff clock (GSSimBotMind.fight_act).
## Script still asks how fast the shot flies, and which way a carrier or an attacker is headed. Split out of
## gs_bot_brain.gd for file size; nothing else names it.


## Fight thinks taken natively, and those of them on the way to a goal, for a suite.
var fights_native := 0
var fights_going := 0
# What GSSimBotMind.set_fight last had the values of: the mind, the settings and style behind them, the engagement.
var _fight_mind: Object = null
var _fight_settings: GSBotSettings = null
var _fight_rev := -1
var _fight_style := -1
var _fight_engaged := NAN
var _fight_row := PackedFloat64Array()
