class_name GSBotThinkAll
extends RefCounted

## Every brain's think of one tick in GameSpice Sim ([code]GSSimBotSeats[/code]): the senses on its thread pool, then each
## bot's senses and decision on its own mind, whose row stays there between thinks. Script sees only the bots whose row
## must be checked and the thinks it has a part in. The answers are [method GSBotBrain.think]'s to the bit. A brain that
## needs script first (just respawned, a policy, a subclass with a think of its own) is left to its caller.

const CHANNEL := "gs.bot.think"
const SEATS_CLASS := &"GSSimBotSeats"

static var _known := -1
static var _told := ""
# GSSimBotSeats: the bots whose rows need no look by script.
static var _seats: Object = null
## Checks every row a seat vouches for against script as well, and counts the ones script would have written anew: a
## write that no setter reports. For a suite; it costs what the seats save.
static var audit := false
static var audit_stale := 0
## What a brain or a goal must leave alone for its bot to think without script.
const SEAT_HOOKS: PackedStringArray = ["row_plain", "row_intent", "row_sit", "_row_sync", "_settle", "_floor_sync"]
const DUE_HOOKS: PackedStringArray = ["due"]

## [method run_rows]' word per brain: the caller thinks, the intent is in the caller's array, or the mind has it
## ([method GSBotBrain.row_intent]).
const LEFT := 0
const TOLD := 1
const PLAIN := 2


## Whether the gs_sim library is loaded (its seats are made on the first ask).
static func available() -> bool:
	if _known < 0:
		_known = 1 if ClassDB.class_has_method(SEATS_CLASS, &"run_rows") else 0
		if _known == 1:
			_seats = ClassDB.instantiate(SEATS_CLASS)
			_seats.run_use(GSBotThinkAll, GSBotProfile, GSBotClock, GSBotBrain, GSBotIntent, GSBotObjective, GSBotMuster, _vouched)
	return _known == 1


## [method run_rows] for a caller that reads every intent at once: the intent per brain, null for each that is the
## caller's to think.
static func run(brains: Array[GSBotBrain], mes: Array[GSBotContact], world: GSBotWorld, now: float, threads: int) -> Array[GSBotIntent]:
	var out: Array[GSBotIntent] = []
	var words := run_rows(brains, mes, world, now, threads, out)
	if words.has(PLAIN):
		_seats.plain_intents(brains, words, out)
	return out


## One think at [param now] of every brain, whose body [param mes] (the world's table's contacts) holds row for row. A word
## per brain ([constant LEFT], [constant TOLD], [constant PLAIN]); [param out] gets the told ones' intents. Main thread,
## after the world's contacts are in and before anything else thinks.
static func run_rows(brains: Array[GSBotBrain], mes: Array[GSBotContact], world: GSBotWorld, now: float, threads: int,
		out: Array[GSBotIntent]) -> PackedByteArray:
	if available():
		return _seats.run_rows(brains, mes, world, now, threads, out)
	var words := PackedByteArray()
	words.resize(brains.size())
	out.clear()
	out.resize(brains.size())
	_say("gs_sim has no %s" % SEATS_CLASS)
	return words


## Says once why every think is script's, when the reason changes.
static func _say(why: String) -> void:
	if why == _told:
		return
	_told = why
	GSLog.info(CHANNEL, "bots think one by one", {"reason": why})


## Whether [param brain]'s seat may stand in for script: no game script has a say in its row.
static func _vouched(brain: GSBotBrain) -> bool:
	return (not GSNativeHooks.overridden(brain, GSBotBrain, SEAT_HOOKS, "the native bot seat")
			and not GSNativeHooks.overridden(brain.goal, GSBotGoal, DUE_HOOKS, "the native bot seat's job clock"))


## [member audit]'s log line for each row of [param stale]; gs-sim counts them.
# hot-script: rules logs when a script override keeps a turn off the native path. Per-tick work here: WRITE IT IN RUST.
static func _warn_stale(brains: Array[GSBotBrain], stale: PackedInt32Array) -> void:
	for i in stale:
		GSLog.warn(CHANNEL, "a seat vouched for a stale row", {"bot": brains[i].id})
