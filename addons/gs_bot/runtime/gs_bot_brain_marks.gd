extends "gs_bot_brain_batch.gd"

## GSBotBrain's part that lets a kept row's mind mark an engagement, a kill and a style's walk to cover by itself
## (GSSimBotMind.row_settle_into). Without it, or where a subclass replaces one of them, script is told of each.

## What a subclass may replace of what the mind marks.
const MARK_HOOKS: PackedStringArray = ["_sense_apply", "_sense_seen", "_style_cover", "_style_hide", "_style_legs"]
## What a subclass may replace of what the mind does for a stuck bot and a wall run.
const FREE_HOOKS: PackedStringArray = ["_free_if_stuck", "_stuck_act", "_side_floor"]
const UNSTICK_HOOKS: PackedStringArray = ["step", "take", "_nudge"]
const TRICK_HOOKS: PackedStringArray = ["apply", "take", "_find_wall"]
const WORLD_HOOKS: PackedStringArray = ["walkable_near"]
const STYLE_HOOKS: PackedStringArray = ["engage", "on_kill", "told", "_hide"]

# The row options the mind does by itself for this row: O_MARKS, O_FREES.
var _row_does := 0
# The same as this brain's own methods and parts let it (-1 not asked yet), and the parts asked.
var _hooks_does := -1
var _hooks_style: GSBotStyle = null
var _hooks_unstick: GSBotUnstick = null
var _hooks_tricks: GSBotTricks = null
# The mind and world the walkable points and the walls were handed to, whether there are any such points, and what the
# world's own methods keep in script.
var _near_mind: Object = null
var _near_world := 0
var _near_can := false
var _near_script := 0


# hot-script: part of writing a row anew, only when GSSimBotSeats.rows_due says it may have changed
## What the mind may do for this row by itself: mark an engagement (O_MARKS), free a stuck bot and look for walls to run
## along (O_FREES, so only a stranded one is told). Hands it [param world]'s walkable points and walls once.
func _marks_ok(world: GSBotWorld, world_id: int) -> int:
	return _mind.stock_marks(self, world, world_id)
