extends "gs_bot_brain_batch.gd"

## GSBotBrain's part that lets a kept row's mind mark an engagement, a kill and a style's walk to cover by itself
## (GSSimBotMind.row_marks). Without it, or where a subclass replaces one of them, script is told of each.

## What a subclass may replace of what the mind marks.
const MARK_HOOKS: PackedStringArray = ["_sense_apply", "_sense_seen", "_style_cover", "_style_hide", "_style_legs"]
const STYLE_HOOKS: PackedStringArray = ["engage", "on_kill", "told", "_hide"]
## GSSimBotMind.row_marks' values, and where its phases begin.
const MARKS := 13
const MARKS_BEGUN := 8

# Whether the library marks (-1 not asked yet).
static var _marks_known := -1

# Whether the row at the mind marks.
var _row_marks := false
var _marks_plain := -1
var _marks_style: GSBotStyle = null
# The mind and world the walkable points were handed to, and whether there are any.
var _cover_mind: Object = null
var _cover_world := 0
var _cover_can := false


# hot-script: part of writing a row anew, only when GSSimBotSeats.rows_due says it may have changed
## Whether the mind may mark for this row; hands it [param world]'s walkable points once.
func _marks_ok(world: GSBotWorld, world_id: int) -> bool:
	if _marks_known < 0:
		_marks_known = 1 if ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"row_marks") else 0
	if _marks_known == 0 or GSLog.enabled(GSLog.Level.TRACE, CHANNEL) or (style.active and style._home != _mind):
		return false
	if _marks_plain < 0 or style != _marks_style:
		_marks_style = style
		_marks_plain = 0 if (GSNativeHooks.overridden(self, _stock_script(), MARK_HOOKS, "the native bot marks")
				or GSNativeHooks.overridden(style, GSBotStyle, STYLE_HOOKS, "the native bot marks")) else 1
	if _marks_plain == 0:
		return false
	var can := world.walkable_fn.is_valid()
	if _cover_mind != _mind or _cover_world != world_id or _cover_can != can:
		_cover_mind = _mind
		_cover_world = world_id
		_cover_can = can
		_mind.set_walkable(Callable(world, &"walkable_near") if can else Callable())  # perf-lint: allow dynamic_call once per world
	return true


# hot-script: copies the mind back to script fields, only when script joins a think after an engagement
## What [param mind]'s plain thinks marked. The mind has these already.
func _settle_marks(mind: Object) -> void:
	var m: PackedFloat64Array = mind.row_marks()
	if m.size() != MARKS:
		return
	aim.react_at = m[0]
	aim.engaged_at = m[1]
	aim.seen_at = NAN if m[1] == -INF else m[1]
	aim.first_shot_at = m[2]
	aim.first_shot_error = m[3]
	_hesitate_until = m[4]
	_roll_stop = m[5] != 0.0
	_roll_crouch = m[6] != 0.0
	_roll_cover = m[7] != 0.0
	for i in range(1, GSBotStyle.PHASE_NAMES.size()):
		var began := int(m[MARKS_BEGUN + i])
		if began > 0:
			var key := GSBotStyle.PHASE_NAMES[i]
			style.entered[key] = int(style.entered.get(key, 0)) + began
