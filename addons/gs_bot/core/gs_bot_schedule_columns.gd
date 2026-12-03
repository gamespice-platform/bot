class_name GSBotScheduleColumns
extends RefCounted

## The bots' think schedules as packed columns, one row per bot in the order a game hands its bots in each tick
## (docs/native-bot-brain.md, step 4): how many ticks a bot that just thought may sit out ([member every], 0 when it
## may not), the tick it last thought ([member last_think]) and the view its coast turns from and to ([member view]).
## A game writes a row when a bot thinks ([method set_row]) and blanks it when the bot takes any other path
## ([method clear_row]); [method gate] then finds every bot that coasts this tick and the view it holds, in one native
## call (GameSpice Sim's [code]GSSimBotSchedule.gate[/code]) when the library has it and [member native_enabled] is on,
## else in script, to the bit the same. The rows are a game's record; this addon reads no bot of its own.

# No log channel: a record.

## gs-sim's gate, reached by name.
const NATIVE_CLASS := &"GSSimBotSchedule"
## Off: [method gate] runs in script (a game's cvar, Fatal Contact's [code]bot_native_think[/code]).
static var native_enabled := true
## 1 when the library has the gate, 0 not, -1 not asked yet.
static var _native_known := -1
## 1 when the library has the split gate ([method gate_split]), 0 not, -1 not asked yet.
static var _split_known := -1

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


## Whether [method gate] can run natively in this build.
static func native_available() -> bool:
	if _native_known < 0:
		_native_known = 1 if ClassDB.class_exists(NATIVE_CLASS) and ClassDB.class_has_method(NATIVE_CLASS, &"gate") else 0
	return _native_known == 1


## Whether [method gate_split] can run natively in this build.
static func split_available() -> bool:
	if _split_known < 0:
		_split_known = 1 if ClassDB.class_exists(NATIVE_CLASS) and ClassDB.class_has_method(NATIVE_CLASS, &"gate_split") else 0
	return _split_known == 1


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
## Natively when it can; [param native] false forces script. Returns [member coasting].
func gate(tick: int, native := true) -> PackedFloat64Array:
	if native and native_enabled and native_available():
		coasting = ClassDB.class_call_static(NATIVE_CLASS, &"gate", every, last_think, view, tick)
		return coasting
	coasting.clear()
	for i in every.size():
		var ticks := every[i]
		var last := last_think[i]
		if ticks <= 1 or last < 0 or tick <= last or tick - last >= ticks:
			continue
		var fraction := float(tick - last + 1) / float(ticks)
		var fx := float(view[i * 4])
		var fy := float(view[i * 4 + 1])
		coasting.append(i)
		coasting.append(fx + (fposmod(float(view[i * 4 + 2]) - fx + 180.0, 360.0) - 180.0) * fraction)
		coasting.append(fy + (float(view[i * 4 + 3]) - fy) * fraction)
	return coasting


## [method gate] plus the thinking rows in one pass into [member split]: coasting triples, then every other row in order.
## Rows in [param skip] (woken bots) never coast; [param native] false forces script. Empty, with the native error
## logged, when a skip row is out of range (the script skips it).
func gate_split(tick: int, skip: PackedInt32Array, native := true) -> PackedFloat64Array:
	if native and native_enabled and split_available():
		split = ClassDB.class_call_static(NATIVE_CLASS, &"gate_split", every, last_think, view, tick, skip)
		coast_count = int(split[0]) if not split.is_empty() else 0
		return split
	var n := every.size()
	split.resize(1 + n * 3)
	var at := 1
	for i in n:
		var ticks := every[i]
		var last := last_think[i]
		if ticks <= 1 or last < 0 or tick <= last or tick - last >= ticks or skip.has(i):
			continue
		var fraction := float(tick - last + 1) / float(ticks)
		var fx := float(view[i * 4])
		var fy := float(view[i * 4 + 1])
		split[at] = i
		split[at + 1] = fx + (fposmod(float(view[i * 4 + 2]) - fx + 180.0, 360.0) - 180.0) * fraction
		split[at + 2] = fy + (float(view[i * 4 + 3]) - fy) * fraction
		at += 3
	coast_count = (at - 1) / 3
	split[0] = coast_count
	var k := 1
	for i in n:
		if k < at and int(split[k]) == i:
			k += 3
			continue
		split[at] = i
		at += 1
	split.resize(at)
	return split


## Hash of every column and the last answer: a native gate digests as the script one.
func digest() -> int:
	return hash([every, last_think, view, coasting, split])
