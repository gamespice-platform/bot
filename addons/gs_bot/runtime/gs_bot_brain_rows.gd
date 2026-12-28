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


# hot-script: hands a checked row to GSSimBotSeats.row_seat, only after a change
## Seats this bot at [param at] in [param seats] (GSSimBotSeats) after GSSimBotSeats.ready_due readied its row: while nothing the row
## was made from is written again, its next thinks do not ask script. [param vouched] false asks every time.
func row_sit(seats: Object, at: int, me: GSBotContact, vouched: bool) -> void:
	if _row_seat == null:
		_row_seat = ClassDB.instantiate(&"GSSimBotSeat")
	var seat := _row_seat
	if me.row_seat != null and me.row_seat != seat:
		me.row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; a body changing brains
	me.row_seat = seat
	aim.row_seat = seat
	tricks.row_seat = seat
	pickup.row_seat = seat
	_unstick.row_seat = seat
	style.row_seat = seat
	goal.row_seat = seat
	seats.call(&"row_seat", at, seat, _mind, me.id, me.team, _row_kept and vouched, goal._next, _batch_looks)  # perf-lint: allow dynamic_call an optional native class; only on a change


# hot-script: only when script asks after plain thinks; the thinks themselves are GSSimBotSeats.think_due
## Learns of the plain thinks GSBotThinkAll did not tell this brain of.
func _row_sync() -> void:
	if _row_seat == null or _row_mind == null:
		return
	if int(_row_mind.call(&"row_told")) > 0:  # perf-lint: allow dynamic_call an optional native class; only for a reader
		_row_owed = true
		_row_plain = true
		_row_out = null


# hot-script: one read for a script reader; the mind holds the answer
func roam_target() -> Vector3:
	_row_sync()
	return _row_mind.row_waypoint() if _row_owed and _batch_picks else _waypoint


# hot-script: one flag for a script reader; the mind holds the answer
## Whether the latest think was the mind's alone.
func row_plain() -> bool:
	_row_sync()
	return _row_plain


# hot-script: unpacks a plain intent for a script reader; GSSimRosterBots.push reads it natively
## The intent of the latest think when it was plain, else null. The same object until the next think.
func row_intent() -> GSBotIntent:
	_row_sync()
	if not _row_plain or _row_out != null:
		return _row_out
	var r: PackedFloat64Array = _row_mind.row_intent()
	if r.size() != 7:
		return null
	var out := GSBotIntent.new()
	out.yaw = r[0]
	out.pitch = r[1]
	out.move = Vector2(r[2], r[3])
	var buttons := int(r[4])
	out.fire = buttons & P_FIRE != 0
	out.crouch = buttons & P_CROUCH != 0
	out.jump = buttons & P_JUMP != 0
	out.walk = buttons & P_WALK != 0
	out.air_jump = buttons & P_AIR_JUMP != 0
	out.use = buttons & P_USE != 0
	var state := int(r[5])
	out.state = goal.kind if state == 0 and goal.dest != Vector3.INF else B_STATES[state]
	out.target_id = int(r[6])
	_row_out = out
	last = out
	return out


# hot-script: only for a reader of the last intent, never for a plain think
func _tell_last() -> void:
	_row_sync()
	if _row_plain and _row_out == null:
		row_intent()


## Ends the mind's keeping of the row: script's fields as of the latest think, and no plain intent left to read.
func _row_end() -> void:
	_settle()
	_row_plain = false
	_row_out = null


# hot-script: copies the mind back to script fields, only when script joins a think
## Brings script's fields up to the last plain think, and has the next think write a new row. Call it before reading or
## writing what a think changes.
func _settle() -> void:
	_row_sync()
	_row_kept = false
	_row_touch()
	if not _row_owed:
		return
	_row_owed = false
	if _row_plain and _row_out == null:
		row_intent()  # for describe()
	_row_mind.row_settle_into(self)
