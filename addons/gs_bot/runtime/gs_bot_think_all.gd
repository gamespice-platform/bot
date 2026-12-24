class_name GSBotThinkAll
extends RefCounted

## Every brain's think of one tick in one native call (GameSpice Sim's [code]GSSimBotThinkAll[/code]): the senses on its
## thread pool, then each bot's senses and decision on its own mind. The answers are [method GSBotBrain.think]'s to the
## bit. A brain that needs script first (dead, just respawned, a goal to plan, a policy, a subclass with a think of its
## own) is left out and its caller asks [method GSBotBrain.think] as before.

const CHANNEL := "gs.bot.think"
const CLASS := &"GSSimBotThinkAll"
const ROWS_CLASS := &"GSSimBotRows"
const SEATS_CLASS := &"GSSimBotSeats"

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
# What [method run_rows] adds.
static var _rows_known := -1
static var _rows_call: Object = null
static var _rows_answer := 0
static var _rows_world := PackedInt64Array([0, 0, 0, 0, 0, -1])
## Values a plan in GSSimBotSeats.row_jobs.
const JOB := 16
static var _jobs_known := -1
static var _job_facts := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
static var _job_musters := PackedByteArray()
static var _more := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
static var _tick := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
# GSSimBotSeats, where gs_sim has it: the bots whose rows need no look by script.
static var _seats: Object = null
static var _facts := PackedInt64Array([0, 0, 0, 0])
static var _floor_rev := 0
static var _floor_known := -1
static var _floor_handed := -1
static var _floor_packed: Variant = null  # perf-lint: allow untyped the drop table's own array, or null
static var _floor_table: GSBotWorld.DropTable = null
static var _floor_version := -1
## Checks every row a seat vouches for against script as well, and counts the ones script would have written anew: a
## write that no setter reports. For a suite; it costs what the seats save.
static var audit := false
static var audit_stale := 0
## What a brain or a goal must leave alone for its bot to think without script.
const SEAT_HOOKS: PackedStringArray = ["row_ready", "row_take", "row_plain", "row_intent", "row_sit", "_row_holds", "_row_sync", "_settle", "_floor_sync"]
const DUE_HOOKS: PackedStringArray = ["due"]

## [method run_rows]' word per brain: the caller thinks, the intent is in the caller's array, or the mind has it
## ([method GSBotBrain.row_intent]).
const LEFT := 0
const TOLD := 1
const PLAIN := 2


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


## Whether gs_sim keeps the bots' rows in their minds (and [member native] lets it).
static func rows_available() -> bool:
	if _rows_known < 0:
		_rows_known = 1 if (available() and ClassDB.class_exists(ROWS_CLASS) and ClassDB.class_has_method(ROWS_CLASS, &"think_rows")
				and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"row_load")) else 0
		if _rows_known == 1:
			_rows_call = ClassDB.instantiate(ROWS_CLASS)
			_rows_answer = ClassDB.class_get_integer_constant(ROWS_CLASS, &"ANSWER")
			if ClassDB.class_exists(SEATS_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"row_told"):
				_seats = ClassDB.instantiate(SEATS_CLASS)
	return native and _rows_known == 1


## [method run] with each brain's row left in its mind between thinks; [param mes] must be the world's table's contacts.
## Answers a word per brain ([constant LEFT], [constant TOLD], [constant PLAIN]); the told ones' intents are in
## [param out], which it sizes.
static func run_rows(brains: Array[GSBotBrain], mes: Array[GSBotContact], world: GSBotWorld, now: float, threads: int,
		out: Array[GSBotIntent]) -> PackedByteArray:
	var n := brains.size()
	var words := PackedByteArray()
	words.resize(n)
	if not rows_available():
		out.assign(run(brains, mes, world, now, threads))
		for i in n:
			words[i] = TOLD if out[i] != null else LEFT
		return words
	out.clear()
	out.resize(n)
	var table := world.table() if world != null else null
	if table == null:
		_say("the world has no contact table")
		return words
	world.prune_sight_blockers(now)
	var senses := world.senses([])
	if senses == null:
		_say("the world has no native scan")
		return words
	var sounds := world.sound_rows()
	var drops := world.drop_table()
	var per_world := _rows_world
	per_world[0] = 4 if world.pair_sight_on() else 0
	per_world[1] = world.sight_stamp()
	per_world[2] = 0 if sounds.is_empty() else 1
	per_world[4] = world.get_instance_id()
	per_world[5] = -1
	var row := _rows
	_rows = PackedFloat64Array()
	if row.size() < _row:
		row.resize(_row)
	var more := _more
	_more = PackedFloat64Array()
	if _seats != null:
		_run_seats(brains, mes, world, now, senses, sounds, drops, threads, row, more, words, out)
		_rows = row
		_more = more
		return words
	var asked := PackedInt32Array()
	var magazines := PackedFloat64Array()
	var minds: Array = []  # perf-lint: allow untyped_array think_rows takes a plain VarArray; a typed array fails the call
	var bodies: Array = []  # perf-lint: allow untyped_array as minds
	for i in n:
		var brain := brains[i]
		var me := mes[i]
		if brain.row_ready(me, world, now, per_world, drops, row, more):
			asked.append(i)
			minds.append(brain.batch_mind())
			bodies.append(me)
			magazines.append(me.magazine)
	_rows = row
	_more = more
	if minds.is_empty():
		return words
	var tick := _tick_of(world, now, threads)
	var r: PackedFloat64Array = _rows_call.think_rows(senses, minds, bodies, magazines, table.floats, table.flags, table.velocities,
			world.sight_callable(), world.projectile_speed, sounds, tick)
	if r.size() != minds.size() * _rows_answer:
		return words
	for j in asked.size():
		var i := asked[j]
		var intent := brains[i].row_take(mes[i], world, now, senses, r, j * _rows_answer)
		if intent != null:
			out[i] = intent
			words[i] = TOLD
		elif brains[i].row_plain():
			words[i] = PLAIN
	return words


## Says once why every think is script's, when the reason changes.
static func _say(why: String) -> void:
	if why == _told:
		return
	_told = why
	GSLog.info(CHANNEL, "bots think one by one", {"reason": why})


# hot-script: packs the arguments of GSSimBotSeats.think_due once a tick
## [method GSSimBotRows.think_rows]' tick, from what [method run_rows] put in [member _rows_world].
static func _tick_of(world: GSBotWorld, now: float, threads: int) -> PackedFloat64Array:
	_tick[0] = now
	_tick[1] = _rows_world[1]
	_tick[2] = world.scan_every
	_tick[3] = 1.0 if _rows_world[0] else 0.0
	_tick[4] = world.last_sound()
	_tick[5] = threads
	return _tick


## [method run_rows] on GSSimBotSeats: script sees only the bots whose row must be checked and the thinks it has a part in.
static func _run_seats(brains: Array[GSBotBrain], mes: Array[GSBotContact], world: GSBotWorld, now: float, senses: Object,
		sounds: PackedFloat64Array, drops: GSBotWorld.DropTable, threads: int, row: PackedFloat64Array, more: PackedFloat64Array,
		words: PackedByteArray, out: Array[GSBotIntent]) -> void:
	var table := world.table()
	_facts[0] = GSBotProfile.moved
	_facts[1] = _floor_stamp(drops)
	_floor_due(drops, _facts[1])
	_facts[2] = _rows_world[4]
	_facts[3] = 1 if world.objective != null else 0
	_rows_world[5] = _jobs_due(world)
	var due: PackedInt32Array = _seats.call(&"rows_due", brains, mes, senses, table.flags, now, _facts)  # perf-lint: allow dynamic_call an optional native class; once a tick
	if audit:
		_audit(brains, mes, world, now, drops, due)
	for i in due:
		var brain := brains[i]
		if mes[i] != null and not mes[i].alive:
			var dead := brain.row_dead(now)
			out[i] = dead if dead != null else brain.think(mes[i], world, now)
			words[i] = TOLD
		elif brain.row_ready(mes[i], world, now, _rows_world, drops, row, more):
			brain.row_sit(_seats, i, mes[i], _vouched(brain))
	var r: Array = _seats.call(&"think_due", senses, table.floats, table.flags, table.velocities, world.sight_callable(),  # perf-lint: allow dynamic_call,untyped_array an optional native class; once a tick
			world.projectile_speed, sounds, _tick_of(world, now, threads))
	if r.size() != 3:
		return
	if _rows_world[5] >= 0:
		var jobs: PackedFloat64Array = _seats.call(&"row_jobs")  # perf-lint: allow dynamic_call an optional native class; once a tick
		for k in range(0, jobs.size(), JOB):
			brains[int(jobs[k])].row_jobbed(jobs, k, world.objective)
	var plain: PackedByteArray = r[0]
	var told: PackedInt32Array = r[1]
	var answers: PackedFloat64Array = r[2]
	for i in plain.size():
		if plain[i] != LEFT:
			words[i] = plain[i]
	var quiet := plain.count(PLAIN)
	GSBotBrain.batched += quiet
	GSBotBrain.rows_plain += quiet
	for j in told.size():
		var i := told[j]
		var intent := brains[i].row_take(mes[i], world, now, senses, answers, j * _rows_answer)
		if intent != null:
			out[i] = intent
			words[i] = TOLD


## Hands the seats the objective, so that the minds plan the jobs that fall due this tick. Its roles stamp; -1 when the
## jobs are script's: no objective, a game's own objective or muster, or a gs_sim without it.
static func _jobs_due(world: GSBotWorld) -> int:
	var o := world.objective
	if o == null or not GSBotBrain._goal_available():
		return -1
	if _jobs_known < 0:
		_jobs_known = 1 if _seats.has_method(&"jobs_due") and ClassDB.class_has_method(&"GSSimBotMind", &"row_job") else 0
	if _jobs_known == 0 or o.get_script() != GSBotObjective or o.muster.get_script() != GSBotMuster:
		return -1
	var facts := _job_facts
	facts[0] = 1.0 if o.active else 0.0
	facts[1] = o.point.x
	facts[2] = o.point.y
	facts[3] = o.point.z
	facts[4] = o.point_radius
	facts[5] = o.point_owner
	facts[6] = o.roles_rev
	_job_musters.resize(o._known.size())
	for t in _job_musters.size():
		_job_musters[t] = 0 if o.muster.ready(t) else 1
	_seats.call(&"jobs_due", facts, _job_musters, o._known, o._home, o._flag, o._capture, o._state, o._carrier,  # perf-lint: allow dynamic_call an optional native class; once a tick
			world.waypoints, world.walkable_near)
	return o.roles_rev


## Whether [param brain]'s seat may stand in for script: no game script has a say in its row.
static func _vouched(brain: GSBotBrain) -> bool:
	return (not GSNativeHooks.overridden(brain, GSBotBrain, SEAT_HOOKS, "the native bot seat")
			and not GSNativeHooks.overridden(brain.goal, GSBotGoal, DUE_HOOKS, "the native bot seat's job clock"))


## A number that moves whenever [method GSBotBrain._floor_sync] would hand the drops over again; -1 without a table.
static func _floor_stamp(drops: GSBotWorld.DropTable) -> int:
	if drops == null:
		return -1
	var same := (is_same(drops.packed, _floor_packed) if drops.packed != null
			else _floor_packed == null and drops == _floor_table and drops.version == _floor_version)
	if not same:
		_floor_packed = drops.packed
		_floor_table = drops
		_floor_version = drops.version
		_floor_rev += 1
	return _floor_rev


## Hands the seats the drops under their [param stamp] when it moved, so that a bot whose drops alone changed is not due.
## Without GSSimBotSeats.floor_due (or for columns it refuses) script hands them to each mind.
static func _floor_due(drops: GSBotWorld.DropTable, stamp: int) -> void:
	if _floor_known < 0:
		_floor_known = 1 if _seats.has_method(&"floor_due") else 0
	if _floor_known == 0 or stamp < 0 or stamp == _floor_handed:
		return
	_floor_handed = stamp
	_seats.call(&"floor_due", stamp, drops.ids, drops.at, drops.rows)  # perf-lint: allow dynamic_call an optional native class; only when the drops moved


static func _audit(brains: Array[GSBotBrain], mes: Array[GSBotContact], world: GSBotWorld, now: float, drops: GSBotWorld.DropTable,
		due: PackedInt32Array) -> void:
	for i in brains.size():
		if not due.has(i) and brains[i].row_stale(mes[i], world, now, _rows_world, drops):
			audit_stale += 1
			GSLog.warn(CHANNEL, "a seat vouched for a stale row", {"bot": brains[i].id})
