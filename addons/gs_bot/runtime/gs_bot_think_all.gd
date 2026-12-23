class_name GSBotThinkAll
extends RefCounted

## Every brain's think of one tick in one native call (GameSpice Sim's [code]GSSimBotThinkAll[/code]): the senses on its
## thread pool, then each bot's senses and decision on its own mind. The answers are [method GSBotBrain.think]'s to the
## bit. A brain that needs script first (dead, just respawned, a goal to plan, a policy, a subclass with a think of its
## own) is left out and its caller asks [method GSBotBrain.think] as before.

const CHANNEL := "gs.bot.think"
const CLASS := &"GSSimBotThinkAll"

## Whether [method run] uses the native call where gs_sim has it; off, every brain is left to [method GSBotBrain.think].
static var native := true
static var _known := -1
static var _call: Object = null
static var _row := 0
static var _answer := 0
# Reused call to call (main thread).
static var _rows := PackedFloat64Array()
static var _per_world := PackedInt64Array([0, 0, 0])
static var _told := ""


## Whether the gs_sim extension has the call (and [member native] lets it).
static func available() -> bool:
	if _known < 0:
		_known = 1 if ClassDB.class_exists(CLASS) and ClassDB.class_has_method(CLASS, &"think_all") else 0
		if _known == 1:
			_call = ClassDB.instantiate(CLASS)
			_row = ClassDB.class_get_integer_constant(CLASS, &"ROW")
			_answer = ClassDB.class_get_integer_constant(CLASS, &"ANSWER")
	return native and _known == 1


## One think at [param now] of every brain in [param brains], whose body [param mes] holds row for row, in the one
## [param world] they share, on up to [param threads] threads for the scans. The intent per brain, null for each that is
## the caller's to think. Main thread, after the world's contacts (a [GSBotContactTable]) are in, before anything else thinks.
static func run(brains: Array[GSBotBrain], mes: Array[GSBotContact], world: GSBotWorld, now: float, threads: int) -> Array[GSBotIntent]:
	var out: Array[GSBotIntent] = []
	out.resize(brains.size())
	if not available():
		_say("gs_sim has no %s" % CLASS if native else "switched off")
		return out
	var table := world.table() if world != null else null
	if table == null:
		_say("the world has no contact table")
		return out
	world.prune_sight_blockers(now)
	var senses := world.senses([])
	if senses == null:
		_say("the world has no native scan")
		return out
	var sounds := world.sound_rows()
	var per_world := _per_world
	per_world[0] = 4 if world.pair_sight_on() else 0
	per_world[1] = world.sight_stamp()
	per_world[2] = 0 if sounds.is_empty() else 1
	var rows := _rows
	_rows = PackedFloat64Array()  # one owner, so the writes below do not copy
	rows.resize(brains.size() * _row)
	var asked := PackedInt32Array()
	var minds: Array = []  # perf-lint: allow untyped_array think_all takes a plain VarArray; a typed array fails the call
	for i in brains.size():
		if brains[i].batch_row(mes[i], world, now, per_world, rows, minds.size() * _row):
			asked.append(i)
			minds.append(brains[i].batch_mind())
	rows.resize(minds.size() * _row)
	if not minds.is_empty():
		var r: PackedFloat64Array = _call.think_all(senses, minds, rows, table.velocities, world.sight_callable(), sounds,
				world.last_sound(), threads)
		if r.size() == minds.size() * _answer:
			for j in asked.size():
				var i := asked[j]
				out[i] = brains[i].batch_take(mes[i], world, now, senses, r, j * _answer)
	_rows = rows
	return out


## Says once why every think is script's, when the reason changes.
static func _say(why: String) -> void:
	if why == _told:
		return
	_told = why
	GSLog.info(CHANNEL, "bots think one by one", {"reason": why})
