class_name GSBotUnstick
extends RefCounted

## Notices a bot that pushes to move and gets nowhere, and escalates: re-plan and hop, then crouch-hop and side-step, then a nudge toward the nearest standable point.

## From this level the bot is walked toward a standable point.
const NUDGE_LEVEL := 3


## Whether a bot with this [param move] and [param state] is travelling, so no progress means stuck. A duel strafes on the spot by
## design, but a retreat runs away and a bot jammed in a wall while retreating is as stuck as one walking to a goal.
static func travelling(move: Vector2, state: StringName) -> bool:
	return move.length() > 0.3 and state != &"dead" and state != &"fight"


var level: int = 0
## What the brain does this tick; read after [method step].
var jump := false
var crouch := false
var strafe := 0.0
var replan := false
var nudge_to := Vector3.INF
## Times a window ended stuck, over the bot's life.
var total: int = 0
## True for the one step [param after] of [method step] fires.
var stranded := false

var _stuck_since: float = INF

var _anchor: Vector3 = Vector3.INF
var _anchor_at: float = 0.0
var _pushed: float = 0.0
var _seen: float = 0.0
var _side: float = 1.0
var _rng: GSRandomStream = null
## The native seat of the brain this serves (GSSimBotSeat), told of every write its row was made from; null without one.
var row_seat: Object = null

## The mind holding the state between steps, or null while the script vars hold it.
var _held: Object = null:
	set(value):
		if value != _held:
			_held = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## The mind of a walker that hands none to [method step], made at its first step.
var _own: Object = null
## The owning brain's profile clock ([GSBotClock]); null in one made without a brain.
var clock: GSBotClock = null


func _init(p_rng: GSRandomStream = null) -> void:
	_rng = p_rng


## [param pushing] is whether the intent walks this tick. [param after] is `bot_stranded_sec` (0 never): stuck that long past the nudge level sets [member stranded] for one step. [param mind] is the brain's GSSimBotMind, or null for one of its own. Returns the level, 0 when free.
func step(position: Vector3, pushing: bool, now: float, world: GSBotWorld, after: float = 0.0, mind: Object = null) -> int:
	return ClassDB.class_call_static(&"GSSimBotMind", &"unstick_run", self, position, pushing, now, world, after, mind)


## Forget the history: a respawn, a teleport, a finished ride or ladder.
func reset(position: Vector3 = Vector3.INF, now: float = 0.0) -> void:
	ClassDB.class_call_static(&"GSSimBotMind", &"unstick_forget", self, position, now)
