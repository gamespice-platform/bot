class_name GSBotThinkTier
extends RefCounted

## Think-rate tiers for a crowd of bots: which bots run their brain every tick and which every few ticks. A bot a person can see, is fighting, or is near runs every tick, so the aim a person meets is the full one. The rest (bots fighting bots out of sight, bots roaming) think every [member near_every] ticks within [member far_range] of a person and every [member far_every] beyond, up to the beat [method until_beat] gives, so the thinkers spread over the ticks. Plain data in, a period out: the game's loop and a native brain share it.
## What a thinned bot skips is its brain, never its body: the game moves it every tick on the commands of its last think (held buttons, the view carried towards where it last looked), so its walk, its hitboxes and lag compensation are the same at any period. A bot a person was just hurt by, or that turns on a person, is full rate on its next think. Body tiers (API 22; on by default above [member body_above] players since API 23) go one step further for the bots nobody can meet: [method body_period] is how many ticks apart the game may run the motor of a bot that is near or far by the rules above (not seen, not fighting a person, not close or nearest), the game making the ticks up in one longer motor tick. Such a bot walks in steps and its hitboxes jump, which no person sees; anything the game cannot carry over (a jump, a push, the air) is its call.
## The answers come from GameSpice Sim ([code]GSSimThinkTier[/code]); this class holds the settings, which [method begin] hands over. [method schedule] is one think's [method period], [method until_beat] and [method body_period] from one look at the people.

## Players above which tiers apply; at or below it every bot thinks every tick. Negative: never.
var above: int = 16
## Period of an unwatched bot within [member far_range] metres of a person, and beyond it (or with no person).
var near_every: int = 2
var far_every: int = 4
var far_range: float = 40.0
## Within this many metres of a person a bot is full rate whatever the person faces.
var close_range: float = 12.0
## This many bots nearest each person are full rate.
var nearest: int = 3
## Period of a bot that fights a person but is farther than [member engaged_range] and outside every person's view
## cone: it cannot be seen shooting, and a person meets its aim only once it is seen or near. 1 (the default): a fighting
## bot is always full rate.
var engaged_far_every: int = 1
## Metres: a fighting bot nearer than this to a person is full rate whatever the person faces.
var engaged_range: float = 25.0
## Period of an idle bot (the game's word: it has no target, or it is dead) that is in a person's view cone but is neither within [member close_range] nor among the [member nearest]: in sight it shows only its walk, which the game carries between thinks, and the tick it picks a target it is no longer idle.
## Not stretched by [member load_scale]. 1: a seen bot is full rate whatever it does (the tiers before API 21).
var idle_view_every: int = 2
## Multiplies every period above 1 (the tiers under load): a game that measures its tick running over its budget raises
## it, 1 is the periods as set. Full-rate bots stay full rate, and no period passes [member max_period].
var load_scale: float = 1.0
## The longest period [member load_scale] may stretch a tier to: a bot that sits out more ticks than this cannot steer. 0 = no limit.
## [constant DEFAULT_MAX_PERIOD] by default. A negative value is an error and counts as 0.
var max_period: int = DEFAULT_MAX_PERIOD
const DEFAULT_MAX_PERIOD := 8
## Kept for callers that read the old constant.
const MAX_PERIOD := DEFAULT_MAX_PERIOD
## A bot within [member view_range] metres and inside a person's view cone (half angle [member view_half_angle]
## degrees) is full rate. A cone and no ray: a bot behind a wall counts as seen, which only costs time.
var view_range: float = 60.0
var view_half_angle: float = 60.0:
	set(value):
		view_half_angle = value
		_view_cos = cos(deg_to_rad(clampf(value, 0.0, 180.0)))

## Ticks between motor ticks of a bot [method period] calls near, and far ([method body_period]); 1: every bot's body moves every tick. Never stretched by [member load_scale], capped at [member max_period].
## Measured on 48 bots (staging02, windowed, 3 runs a side, 2/4 against 1/1): ticks per second +18%, dropped ticks per second -28%, the per-tick cost of the game -14%; the frame itself runs longer, because the game spends the gain on catch-up ticks.
var body_near_every: int = 2
var body_far_every: int = 4
## Players above which body tiers apply (on top of [member above]): a small game has too few bots to pay for steps
## in their bodies. Negative: never.
var body_above: int = 24

var _view_cos: float = cos(deg_to_rad(60.0))
var _on: bool = false
## Answers of [method period] since the tier was made, by reason, for a profile: off, engaged, pinned, close, view,
## idle_view, engaged_far, near, far.
var counts: Dictionary = {}
## Answers of [method body_period] above 1, by reason (near, far).
var body_counts: Dictionary = {}
## The native tier, when the library is loaded; [member _use] when the last [method begin] gave it the tick.
var _native: Object = null
var _native_pinned: int = 0
var _people: int = 0
## [method begin]'s settings for the native tier, written in place each tick (a fresh array per begin otherwise).
var _config := PackedFloat64Array()
var _warned := false
const _REASONS: Array[StringName] = [&"off", &"engaged", &"pinned", &"close", &"view", &"idle_view", &"engaged_far", &"near", &"far"]


func _init() -> void:
	_config.resize(16)
	if ClassDB.class_exists(&"GSSimThinkTier"):
		_native = ClassDB.instantiate(&"GSSimThinkTier")
	else:
		push_error("GSBotThinkTier needs GameSpice Sim's library")


## Whether tiers apply to a game of [param players] players.
func applies(players: int) -> bool:
	return above >= 0 and players > above and maxi(near_every, far_every) > 1


## Starts a tick: the people's eyes and unit view directions (parallel), and the bots' ids and positions
## (parallel) for the nearest-bots rule. [param players] is everyone in the game, for [method applies].
func begin(players: int, eyes: PackedVector3Array, looks: PackedVector3Array, bot_ids: PackedInt32Array, bot_positions: PackedVector3Array) -> void:
	_on = applies(players)
	_people = eyes.size()
	_flush()
	if max_period < 0 and not _warned:
		_warned = true
		push_error("GSBotThinkTier.max_period %d is negative (0 is unlimited); the periods are held to nothing" % max_period)  # perf-lint: allow string_build once per tier, behind _warned
	_config[0] = above
	_config[1] = near_every
	_config[2] = far_every
	_config[3] = far_range
	_config[4] = close_range
	_config[5] = nearest
	_config[6] = engaged_far_every
	_config[7] = engaged_range
	_config[8] = idle_view_every
	_config[9] = load_scale
	_config[10] = view_range
	_config[11] = _view_cos
	_config[12] = body_near_every
	_config[13] = body_far_every
	_config[14] = body_above
	_config[15] = maxi(max_period, 0)
	_native.configure(_config)
	_native_pinned = _native.begin(players, eyes, looks, bot_ids, bot_positions)


## Whether the last [method begin] turned tiers on.
func is_on() -> bool:
	return _on


## Ticks between thinks for bot [param id] at [param position] (1 = every tick). [param engaged] is the game's
## word that it fights a person or was just hurt by one; [param idle] that it has no target at all, or is dead (a bot
## fighting another bot is neither). Engaged wins over idle.
func period(id: int, position: Vector3, engaged: bool, idle: bool = false) -> int:
	return _native.period(id, position, engaged, idle)


## One think's schedule for bot [param id] (as [method period]): x is [method until_beat] from [param tick] with
## [param seed] at the larger of its period and [param floor_every]; y is its [method body_period] when it then coasts (x above 1
## and [param coastable], the game's word that it may), else 1. Counted as those calls would be, from one classification.
func schedule(id: int, position: Vector3, engaged: bool, idle: bool, tick: int, seed: int, floor_every: int, coastable: bool) -> Vector2i:
	return _native.schedule(id, position, engaged, idle, tick, seed, floor_every, coastable)


## Ticks between motor ticks for the same bot as [method period] (1 = every tick): above 1 only for a bot near or far,
## at [member body_near_every] or [member body_far_every]. Counted in [member body_counts], not [member counts].
func body_period(id: int, position: Vector3, engaged: bool, idle: bool = false) -> int:
	return _native.body_period(id, position, engaged, idle)


## Ticks from a think at [param tick] to the next beat of a bot with [param seed] at period [param every] (1..every):
## the bot sits out the ticks between. Counting to a beat, not a full period, keeps the bots spread over the ticks
## when a bot's period changes or it thinks off its beat.
static func until_beat(tick: int, seed: int, every: int) -> int:
	return 1 if every <= 1 else every - posmod(tick + seed, every)


## Adds the native tier's counts since the last flush to [member counts] and [member body_counts].
func _flush() -> void:
	if _native == null:
		return
	var c: PackedInt64Array = _native.take_counts()
	for r in _REASONS.size():
		if c[r] > 0:
			counts[_REASONS[r]] = int(counts.get(_REASONS[r], 0)) + c[r]
	if c[9] > 0:
		body_counts[&"near"] = int(body_counts.get(&"near", 0)) + c[9]
	if c[10] > 0:
		body_counts[&"far"] = int(body_counts.get(&"far", 0)) + c[10]


func describe() -> Dictionary:
	_flush()
	return {"above": above, "near_every": near_every, "far_every": far_every, "far_range": far_range,
		"close_range": close_range, "engaged_far_every": engaged_far_every, "engaged_range": engaged_range, "idle_view_every": idle_view_every, "load_scale": load_scale, "nearest": nearest, "view_range": view_range,
		"view_half_angle": view_half_angle, "body_near_every": body_near_every, "body_far_every": body_far_every, "body_counts": body_counts, "on": _on, "people": _people, "pinned": _native_pinned, "counts": counts}
