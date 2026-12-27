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
	if _hooks_does < 0 or style != _hooks_style or _unstick != _hooks_unstick or tricks != _hooks_tricks:
		_hooks_look()
	if _hooks_does == 0:
		return 0
	var can := world.walkable_fn.is_valid()
	if _near_mind != _mind or _near_world != world_id or _near_can != can:
		_near_world = world_id
		_near_can = can
		_near_hand(world)
	var does := _hooks_does & ~_near_script
	if GSLog.enabled(GSLog.Level.TRACE, CHANNEL) or (style.active and style._home != _mind):
		return does & ~O_MARKS
	return does


# hot-script: hook looks once per brain which overridable methods a subclass replaced
## Asks which of the mind's work this brain, its style, unstick and tricks leave alone.
func _hooks_look() -> void:
	_hooks_style = style
	_hooks_unstick = _unstick
	_hooks_tricks = tricks
	_hooks_does = 0
	if not (GSNativeHooks.overridden(self, _stock_script(), MARK_HOOKS, "the native bot marks")
			or GSNativeHooks.overridden(style, GSBotStyle, STYLE_HOOKS, "the native bot marks")):
		_hooks_does |= O_MARKS
	if not (GSNativeHooks.overridden(self, _stock_script(), FREE_HOOKS, "the native unstick")
			or GSNativeHooks.overridden(_unstick, GSBotUnstick, UNSTICK_HOOKS, "the native unstick")
			or GSNativeHooks.overridden(tricks, GSBotTricks, TRICK_HOOKS, "the native wall look")):
		_hooks_does |= O_FREES


# native-twin: GSSimBotMind.set_walkable
## Hands the mind its world's two queries, once per mind and world.
func _near_hand(world: GSBotWorld) -> void:
	_near_mind = _mind
	_near_script = 0
	if not _near_can and GSNativeHooks.overridden(world, GSBotWorld, WORLD_HOOKS, "the native unstick"):
		_near_script = O_FREES
	_mind.set_walkable(Callable(world, &"walkable_near") if _near_can else Callable())  # perf-lint: allow dynamic_call once per world
	_mind.set_wall(Callable(world, &"wall_ahead"))  # perf-lint: allow dynamic_call once per world
