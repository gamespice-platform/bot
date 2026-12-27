class_name GSBotScheduleColumns
extends RefCounted

## The bots' think schedules as packed columns, one row per bot in the order a game hands its bots in each tick (docs/native-bot-brain.md, step 4): [member every] (ticks a bot that just thought may sit out), [member last_think] and the coast [member view].
## A game writes a row when a bot thinks ([method set_row]) and blanks it otherwise ([method clear_row]); [method gate] finds every bot that coasts this tick and its view, in GameSpice Sim ([code]GSSimBotSchedule.gate[/code]).
## The rows are a game's record; this addon reads no bot of its own.

# No log channel: a record.

## gs-sim's gate, reached by name.
const NATIVE_CLASS := &"GSSimBotSchedule"

## Per row, the ticks the bot's last think covers when it may coast through them (above 1), else 0.
var every := PackedInt32Array()
## Per row, the tick of the bot's last think (-1 none).
var last_think := PackedInt64Array()
## Per row, four values: the view the coast turns from (yaw, pitch), then the one it turns to.
var view := PackedFloat32Array()
## [method gate]'s answer, rewritten each call: row, yaw, pitch per coasting bot, rows in order.
var coasting := PackedFloat64Array()
## [method gate_split]'s answer, rewritten each call: the coasting row count, then row, yaw, pitch per coasting bot
## (rows in order), then every other row in order, as floats.
var split := PackedFloat64Array()
## The coasting rows in [member split] (their triples start at index 1; the thinking rows at [code]1 + 3 * coast_count[/code]).
var coast_count := 0


## [param n] rows, every one blank (no bot may coast until it is written).
func reset(n: int) -> void:
	every.resize(n)
	every.fill(0)
	last_think.resize(n)
	last_think.fill(-1)
	view.resize(n * 4)
	view.fill(0.0)


## The rows there are.
func size() -> int:
	return every.size()


## Row [param i]: a bot that thought at [param tick] and may sit out [param ticks] ticks (0 or 1: none), its coast
## turning from [param from] to [param to].
func set_row(i: int, ticks: int, tick: int, from: Vector2, to: Vector2) -> void:
	every[i] = ticks if ticks > 1 else 0
	last_think[i] = tick
	view[i * 4] = from.x
	view[i * 4 + 1] = from.y
	view[i * 4 + 2] = to.x
	view[i * 4 + 3] = to.y


## Row [param i] blank: its bot does not coast until the row is written again.
func clear_row(i: int) -> void:
	every[i] = 0


## The bots that coast at [param tick] into [member coasting] (row, yaw, pitch each): a row coasts while its think's
## ticks have not run out, its view [code](step + 1) / every[/code] of the short turn from its from to its to.
## Returns [member coasting].
func gate(tick: int) -> PackedFloat64Array:
	coasting = ClassDB.class_call_static(NATIVE_CLASS, &"gate", every, last_think, view, tick)
	return coasting


## [method gate] plus the thinking rows in one pass into [member split]: coasting triples, then every other row in order.
## Rows in [param skip] (woken bots) never coast. Empty, with the native error
## logged, when a skip row is out of range.
func gate_split(tick: int, skip: PackedInt32Array) -> PackedFloat64Array:
	split = ClassDB.class_call_static(NATIVE_CLASS, &"gate_split", every, last_think, view, tick, skip)
	coast_count = int(split[0]) if not split.is_empty() else 0
	return split


## Hash of every column and the last answer: two gates of the same rows digest alike.
func digest() -> int:
	return hash([every, last_think, view, coasting, split])
