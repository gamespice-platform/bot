extends "gs_bot_brain_walk.gd"

## Weapons fetched off the floor inside a native think (GSSimBotMind.think_act): the mind keeps [GSBotPickup]'s errand and
## looks over the floor script loaded when it changed; the loadout and the sight are asked of [method GSBotPickup._asked] only
## when a weapon is chosen. Split out of gs_bot_brain.gd for file size; nothing else names it.

## Whether a native think fetches weapons itself where the gs_sim extension has it; off, it stops and script does. The same
## choices and steps.
static var native_fetch := true
static var _fetch_known := -1

## GSSimBotMind.think_act's flag to look the floor over, its event that it did, and its answer when a weapon is fetched.
const B_FETCH := 2048
const H_LOOKED := 256
const C_FETCHED := 7

## Thinks that looked the floor over natively, and those that went for a weapon, for a suite.
var looks_native := 0
var fetches_native := 0
# What GSSimBotMind.set_fetch last had the values of.
var _errand_mind: Object = null
var _errand_pickup: GSBotPickup = null
var _errand_settings: GSBotSettings = null
var _errand_rev := -1
var _errand_hold := NAN
# What GSSimBotMind.floor_load last had: the pack behind the table, or a script-packed table and its version.
var _floor_mind: Object = null
var _floor_packed: Variant = null
var _floor_table: GSBotWorld.DropTable = null
var _floor_version := -1
# True while script roams on after a native look over the floor.
var _floor_looked := false


## Whether the gs_sim extension's GSSimBotMind fetches weapons (and [member native_fetch] lets it).
static func _fetch_available() -> bool:
	if _fetch_known < 0:
		_fetch_known = 1 if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"fetch_load") else 0
	return native_fetch and _fetch_known == 1


## Whether the mind may look the floor over in this think, with the floor, the rules and the errand handed over.
func _fetch_ready(me: GSBotContact, world: GSBotWorld, p: GSBotProfile) -> bool:
	if goal.urgent or not _fetch_available() or _pickup_mind() == null or not pickup.plain():
		return false
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	var table := world.drop_table()
	if t:
		GSBotClock.add(_clock, GSBotClock.Q_DROPS, t)
	if table == null or not _floor_sync(table):
		return false
	if (_mind != _errand_mind or pickup != _errand_pickup or settings != _errand_settings or settings.revision != _errand_rev
			or pickup.hold_time != _errand_hold):
		_mind.set_fetch(p.pickup_weapons >= 0.5, not (p.through_walls < 0.5), p.replan_every, p.pickup_range, p.reaction,
				pickup.hold_time, Callable(pickup, &"_asked"))  # perf-lint: allow dynamic_call once per change of settings; the mind asks through it
		_errand_mind = _mind
		_errand_pickup = pickup
		_errand_settings = settings
		_errand_rev = settings.revision
		_errand_hold = pickup.hold_time
	return pickup._hand_to(_mind, me, world)


## Loads [param table] into the mind when its columns are not the ones it has.
func _floor_sync(table: GSBotWorld.DropTable) -> bool:
	if _mind == _floor_mind:
		if table.packed != null:
			if is_same(table.packed, _floor_packed):
				return true
		elif table == _floor_table and table.version == _floor_version:
			return true
	_floor_mind = null
	if not _mind.floor_load(table.ids, table.at, table.rows):
		return false
	_floor_mind = _mind
	_floor_packed = table.packed
	_floor_table = table if table.packed == null else null
	_floor_version = table.version
	return true


func _fetch(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> bool:
	if _floor_looked:
		return false
	return super(me, world, p, now, dt, out)
