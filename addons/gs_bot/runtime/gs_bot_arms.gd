class_name GSBotArms
extends RefCounted

## The generic half of feeding [GSBotPickup]: rates weapons by damage per second and builds a contact's [member GSBotContact.loadout] and the world's [member GSBotWorld.drops_fn]
## from a GameSpice Weapon arsenal and drop set. Duck typed (no GameSpice Weapon class is named), so GameSpice Bot compiles without it.
## Wire it with [code]GSBotArms.wire(world, drops_fn, arsenal_fn)[/code] and [code]contact.loadout = GSBotArms.loadout_of(player.arsenal)[/code].

## Damage per second that rates 1.0.
const FULL_DPS := 12.0 * 20.0
## Ticks per second the weapon definition's intervals are in.
const TICK_RATE := 20.0


## Damage per second of a weapon definition, 0 to 1: crude on purpose, a game with a better idea
## passes its own rating to [method loadout_of] and [method drops_of].
static func rate(def: Object) -> float:
	if def == null:
		return 0.0
	var damage := 10.0
	var pellets := 1.0
	var tuning: Variant = def.get("tuning")  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	if tuning is Object:
		var t: Object = tuning
		var d: Variant = t.get("damage")  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if d != null:
			damage = float(d)
		var p: Variant = t.get("pellets")  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if p != null:
			pellets = float(p)
	var interval := maxi(int(def.get("use_interval_ticks")), 1)  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	return clampf(damage * pellets * TICK_RATE / float(interval) / FULL_DPS, 0.0, 1.0)


## Fraction of a full load a weapon has: magazine plus reserve against its caps.
static func ammo_fraction(def: Object, magazine: int, reserve: int) -> float:
	if def == null or bool(def.get("infinite_reserve")):  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		return 1.0
	var full := int(def.get("magazine")) + int(def.call("reserve_cap"))  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	return clampf(float(magazine + reserve) / float(maxi(full, 1)), 0.0, 1.0)


## [code]{slot: {value, ammo}}[/code] for what [param arsenal] carries; empty when it has none.
## [param rater] is [code]Callable(def) -> float[/code], [method rate] when invalid.
static func loadout_of(arsenal: Object, rater: Callable = Callable()) -> Dictionary:
	var out := {}
	if arsenal == null:
		return out
	var ammo: Object = arsenal.call("ammo")  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	var custom := rater.is_valid()
	for slot in range(1, 10):
		var held: Object = arsenal.call("slot_at", slot)  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if held == null:
			continue
		var def: Object = held.get("def")  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if def == null:
			continue
		var type: StringName = def.get("ammo_type")  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var reserve: int = int(ammo.call("count", type)) if ammo != null and type != &"" else 0  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		out[slot] = {"value": rater.call(def) if custom else rate(def),
			"ammo": ammo_fraction(def, int(held.get("magazine")), reserve)}  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	return out


## The weapons lying in [param drops] in the shape [member GSBotWorld.drops_fn] wants; the
## definitions come from [param arsenal]'s catalogue.
static func drops_of(drops: Object, arsenal: Object, rater: Callable = Callable()) -> Array:
	var out := []
	var catalogue: Object = arsenal.get("catalogue") if arsenal != null else null  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	if drops == null or catalogue == null:
		return out
	var custom := rater.is_valid()
	for d: Dictionary in drops.call("snapshot"):  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var state: Dictionary = d["state"]
		var def: Object = catalogue.call("get_def", StringName(state["id"]))  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if def == null:
			continue
		out.append({"id": d["id"], "position": (d["at"] as Transform3D).origin, "slot": int(def.get("slot")),
			"value": rater.call(def) if custom else rate(def),  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
			"ammo": ammo_fraction(def, int(state.get("magazine", 0)), int(state.get("reserve", 0)))})  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	return out


## Sets [member GSBotWorld.drops_fn]. [param drops_source] returns the drop set (or null),
## [param arsenal_source] any arsenal whose catalogue knows the weapons.
static func wire(world: GSBotWorld, drops_source: Callable, arsenal_source: Callable, rater: Callable = Callable()) -> void:
	world.drops_fn = func() -> Array: return drops_of(drops_source.call(), arsenal_source.call(), rater)  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
	world._drop_packer = DropPacker.new(drops_source, arsenal_source, rater)
	world._stock_drop_fn = world.drops_fn


## What [method GSBotWorld.drop_table] packs from after [method wire], natively (GameSpice Sim's gs_bot/drop_table.rs), handing back the very same columns (the same [Array]) while nothing the last pack read changed: the drops' [code]revision()[/code], the catalogue object, and each definition read. Drops with no [code]revision()[/code] pack every time.
## When only positions moved ([code]contents_revision()[/code] holds, GameSpice Weapon API 68), ids and rows are kept and positions are re-read through [code]positions_of(ids)[/code]; the same columns to the bit as a fresh pack.
## A rater's value is taken to depend on the definition alone, so a full pack also keeps each weapon's row while its definition and revision stand.
class DropPacker:
	var drops_source: Callable
	var arsenal_source: Callable
	var rater: Callable
	## What the last pack read of each weapon: id (StringName) -> definition, -> its revision, and -> the row built.
	var defs: Dictionary[StringName, Object] = {}
	var revs: Dictionary[StringName, Variant] = {}
	var rows: Dictionary[StringName, PackedFloat64Array] = {}
	## The last keyed pack, or null (none, or the drops have no revision()).
	var packed: Variant = null
	## Packs from a snapshot, and refreshes of the positions alone (for the suite).
	var full_packs := 0
	var moves := 0
	var _drops_id := 0
	var _catalogue_id := 0
	var _rev := -1
	var _contents := -1
	## Two [ids, at, rows] for the moves to fill in turn: the world holds the one handed last, so a move hands the
	## other (a different Array, which the world takes as new columns) and allocates none.
	var _flip: Array = [[null, null, null], [null, null, null]]  # perf-lint: allow untyped_array the pack's [ids, at, rows] as the world reads it
	var _flip_at := 0

	func _init(drops: Callable, arsenal: Callable, rate_fn: Callable) -> void:
		drops_source = drops
		arsenal_source = arsenal
		rater = rate_fn
