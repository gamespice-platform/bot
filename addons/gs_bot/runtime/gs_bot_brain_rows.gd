extends "gs_bot_brain_marks.gd"

## GSBotBrain's part that leaves its row with the mind between thinks ([code]GSSimBotRows[/code], by GSBotThinkAll.run_rows).
## A think script has no part in answers with a mark: its intent stays in the mind until [method _settle] brings script's
## fields up to date for a reader or writer. A brain with script work every think writes a row each time.

## GSBotGoal's methods a native think answers for itself.
const GOAL_HOOKS: PackedStringArray = ["strays", "presses_on"]

## What a subclass may replace of a dead bot's think.
const DEAD_HOOKS: PackedStringArray = ["think", "_dead", "_row_end", "_forget_target", "_body_out"]

## Thinks of every brain that never reached script, for a suite.
static var rows_plain := 0

# Whether the mind's row serves the next think, and whether script is behind it.
var _row_kept := false
var _row_owed := false
# Whether the latest think was plain, and its intent once something asked for it.
var _row_plain := false
var _row_out: GSBotIntent = null
# Whether a dead think is this script's own (-1 not asked yet).
var _dead_plain := -1
# What the row was written from.
var _row_mind: Object = null
var _row_goal: GSBotGoal = null
var _row_goal_plain := false
var _row_dest := Vector3.INF
var _row_face := Vector3.INF
var _row_urgent := false
var _row_job := false
var _row_roles := -1
var _row_radius := NAN
var _row_focus := NAN
var _row_world := 0
var _row_fov := NAN
var _row_sight := NAN
var _row_through := false


## Asks once whether a dead think is this script's own, for GSSimBotSeats.ready_due.
func _ask_dead() -> void:
	_dead_plain = 0 if GSNativeHooks.overridden(self, _stock_script(), DEAD_HOOKS, "a dead bot's intent") else 1


## Asks whether a native think may answer for [member goal], for GSSimBotSeats.ready_due when it is another goal.
func _ask_goal() -> void:
	_row_goal = goal
	_row_goal_plain = not GSNativeHooks.overridden(goal, GSBotGoal, GOAL_HOOKS, "the native bot row")


## Learns of the plain thinks GSBotThinkAll did not tell this brain of (GSSimBotSeat.sync_brain).
func _row_sync() -> void:
	if _row_seat != null:
		_row_seat.sync_brain(self)


# hot-script: one read for a script reader; the mind holds the answer
func roam_target() -> Vector3:
	_row_sync()
	return _row_mind.row_waypoint() if _row_owed and _batch_picks else _waypoint


# hot-script: one flag for a script reader; the mind holds the answer
## Whether the latest think was the mind's alone.
func row_plain() -> bool:
	_row_sync()
	return _row_plain


## The intent of the latest think when it was plain, else null. The same object until the next think.
func row_intent() -> GSBotIntent:
	return _row_seat.brain_intent(self) if _row_seat != null else null


func _tell_last() -> void:
	row_intent()


## Ends the mind's keeping of the row: script's fields as of the latest think, and no plain intent left to read.
func _row_end() -> void:
	_settle()
	_row_plain = false
	_row_out = null


## Brings script's fields up to the last plain think, and has the next think write a new row. Call it before reading or
## writing what a think changes.
func _settle() -> void:
	if _row_seat != null:
		_row_seat.settle_brain(self)
	else:
		_row_kept = false
