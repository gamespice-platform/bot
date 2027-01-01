class_name GSBotTricks
extends RefCounted

## The movement tricks a bot chains: slide, jump, wall run, wall jump, duck, air-jump.
## It only presses buttons a person could ([member GSBotIntent.crouch], jump, air_jump), so the
## motor refuses what a body cannot do; frequency and timing are SPEC rows on a seeded stream.

## Default flat speeds below which no slide or wall run is tried: the motor needs about this much.
const SLIDE_SPEED := 6.5
const WALL_RUN_SPEED := 9.5

enum Phase { IDLE, SLIDE_WAIT, SLIDING, AIR, RIDE }

## The native seat of the brain this serves (GSSimBotSeat), told of every write its row was made from; null without one.
var row_seat: Object = null

## The mind holding this bot's trick state, or null while the script vars hold it.
var _held: Object = null:
	set(value):
		if value != _held:
			_held = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## How many of each the bot started, for describe() and a suite.
var counts: Dictionary = {&"slide": 0, &"hop": 0, &"wall": 0, &"wall_jump": 0, &"crouch": 0, &"air_jump": 0}

## Per-game speeds, set from the motor's slide and wall-run minimums (a slower run needs lower gates).
var slide_speed: float = SLIDE_SPEED:
	set(value):
		if value != slide_speed:
			slide_speed = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
var wall_run_speed: float = WALL_RUN_SPEED

var _phase: Phase = Phase.IDLE
var _at: float = 0.0
var _until: float = 0.0
var _look_at: float = 0.0
var _quiet_until: float = 0.0
var _wall: Vector3 = Vector3.ZERO
var _chain: bool = false
var _duck_until: float = -INF
var _duck_next: float = 0.0
var _air_next: float = 0.0
var _was_crouch: bool = false
## The mind of a bot that hands none to [method apply], keyed with its stream.
var _own: Object = null
## The owning brain's profile clock ([GSBotClock]); null in one made without a brain.
var clock: GSBotClock = null


## Forgets a plan: a respawn, or a trick the world changed under.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func reset() -> void:
	_phase = Phase.IDLE
	_wall = Vector3.ZERO
	_duck_until = -INF
	if _held != null:
		_held.tricks_reset()


## Adds this tick's tricks to [param out]. [param scenario] is one of close, chase, flee, cover,
## fight or roam; [param up] is how far above the bot its target stands (0 with none).
## [param mind] is the brain's GSSimBotMind (keyed with [param rng]'s key), or null for one of its own.
func apply(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, rng: GSRandomStream, scenario: StringName, up: float, yaw: float, now: float, dt: float, out: GSBotIntent, mind: Object = null) -> void:
	ClassDB.class_call_static(&"GSSimBotMind", &"tricks_apply", self, me, world, p, rng, scenario, up, yaw, now, dt, out, mind)
