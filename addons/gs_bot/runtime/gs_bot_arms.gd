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
	world.drops_fn = func() -> Array: return drops_of(drops_source.call(), arsenal_source.call(), rater)
	# A lambda holds the packer: a bound method Callable would not keep the RefCounted alive, and the world would
	# silently fall back to the script pack.
	var packer := DropPacker.new(drops_source, arsenal_source, rater)
	world.drop_table_fn = func() -> Variant: return packer.table()


## [member GSBotWorld.drop_table_fn] as [method wire] sets it: [method pack_drops] of the sources, handing back the
## very same columns (the same [Array]) while nothing the last pack read changed: the drops object and its
## [code]revision()[/code], the catalogue object, and each definition it read (another object under the id, or its
## [code]revision[/code] after [code]touch()[/code]). Drops with no [code]revision()[/code] pack every time.
## When only the drops' positions moved (their [code]contents_revision()[/code] holds, GameSpice Weapon API 68), the
## ids and rows are kept and only the positions are read again through [code]positions_of(ids)[/code]: one packed
## array, no snapshot and no dictionary per drop; the same columns to the bit as a fresh pack.
## A rater's value is taken to depend on the definition alone, as [method rate]'s does, so a full pack also keeps
## each weapon's row while its definition and revision stand.
class DropPacker:
	var drops_source: Callable
	var arsenal_source: Callable
	var rater: Callable
	## What the last pack read of each weapon: id (StringName) -> definition, -> its revision, and -> the row built.
	var defs: Dictionary[StringName, Object] = {}
	var revs: Dictionary[StringName, Variant] = {}
	var rows: Dictionary[StringName, PackedFloat64Array] = {}
	## The pack before's, swapped with the above at each pack, so a pack builds no dictionaries.
	var last_defs: Dictionary[StringName, Object] = {}
	var last_revs: Dictionary[StringName, Variant] = {}
	var last_rows: Dictionary[StringName, PackedFloat64Array] = {}
	## The last keyed pack, or null (none, or the drops have no revision()).
	var packed: Variant = null
	## Packs from a snapshot, and refreshes of the positions alone (for the suite).
	var full_packs := 0
	var moves := 0
	var _drops_id := 0
	var _catalogue_id := 0
	var _rev := -1
	var _contents := -1
	## Whether the drops object [member _moves_of] has contents_revision() and positions_of().
	var _moves_of := 0
	var _moves_ok := false
	## Two [ids, at, rows] for the moves to fill in turn: the world holds the one handed last, so a move hands the
	## other (a different Array, which the world takes as new columns) and allocates none.
	var _flip: Array = [[null, null, null], [null, null, null]]  # perf-lint: allow untyped_array the pack's [ids, at, rows] as the world reads it
	var _flip_at := 0

	func _init(drops: Callable, arsenal: Callable, rate_fn: Callable) -> void:
		drops_source = drops
		arsenal_source = arsenal
		rater = rate_fn

	func table() -> Variant:
		var drops: Object = drops_source.call()  # perf-lint: allow dynamic_call the game's source, once per contacts version
		var arsenal: Object = arsenal_source.call()  # perf-lint: allow dynamic_call the game's source, once per contacts version
		var catalogue: Object = arsenal.get("catalogue") if arsenal != null else null  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var keyed := drops != null and catalogue != null and drops.has_method(&"revision")  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var rev: int = drops.call(&"revision") if keyed else -1  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if keyed and drops.get_instance_id() != _moves_of:
			_moves_of = drops.get_instance_id()
			_moves_ok = drops.has_method(&"contents_revision") and drops.has_method(&"positions_of")  # perf-lint: allow dynamic_call duck typed, once per drops object
		var contents: int = drops.call(&"contents_revision") if keyed and _moves_ok else -1  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if keyed and packed != null and drops.get_instance_id() == _drops_id and catalogue.get_instance_id() == _catalogue_id \
				and _defs_hold(catalogue):
			if rev == _rev:
				return packed
			if _moves_ok and contents == _contents:
				var last: Array = packed  # perf-lint: allow untyped_array the pack's [ids, at, rows] as the world reads it
				var ids: PackedInt64Array = last[0]
				var at: PackedVector3Array = drops.call(&"positions_of", ids)  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
				if at.size() == ids.size():
					_flip_at = 1 - _flip_at
					var next: Array = _flip[_flip_at]  # perf-lint: allow untyped_array the pack's [ids, at, rows] as the world reads it
					next[0] = ids
					next[1] = at
					next[2] = last[2]
					packed = next
					_rev = rev
					moves += 1
					return packed
		var fresh: Variant = GSBotArms.pack_drops(drops, arsenal, rater, self)
		full_packs += 1
		packed = fresh if keyed and fresh is Array else null
		_drops_id = drops.get_instance_id() if keyed else 0
		_catalogue_id = catalogue.get_instance_id() if keyed else 0
		_rev = rev
		_contents = contents
		return fresh

	func _defs_hold(catalogue: Object) -> bool:
		for id: StringName in defs:
			var def: Object = catalogue.call(&"get_def", id)  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
			if def != defs[id] or (def != null and def.get(&"revision") != revs[id]):  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
				return false
		return true


## gs-sim's native drop pack, reached by name (GSSimBotDrops.pack).
const DROPS_CLASS := &"GSSimBotDrops"
## 1 when the library has the pack, 0 not, -1 not asked yet.
static var _drops_known := -1


## [method drops_of] as [GSBotWorld]'s drop table columns ([code][ids, at, rows][/code]) in one native call
## (GSSimBotDrops.pack): the same columns to the bit, each weapon read once per pack rather than once per drop.
## null when the library has no pack or refuses an entry; the world then packs [method drops_of] in script.
static func pack_drops(drops: Object, arsenal: Object, rater: Callable = Callable(), seen: DropPacker = null) -> Variant:
	if _drops_known < 0:
		_drops_known = 1 if ClassDB.class_exists(DROPS_CLASS) and ClassDB.class_has_method(DROPS_CLASS, &"pack") else 0
	if _drops_known == 0:
		return null
	var catalogue: Object = arsenal.get("catalogue") if arsenal != null else null  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	if drops == null or catalogue == null:
		return [PackedInt64Array(), PackedVector3Array(), PackedFloat64Array()]
	# What drops_of reads of a weapon: slot, value, the rounds when full ([method ammo_fraction]) and whether infinite.
	# A packer's last rows are kept per weapon while the definition and its revision stand (the rater is the packer's).
	if seen != null:
		var held_defs := seen.last_defs
		var held_revs := seen.last_revs
		var held_rows := seen.last_rows
		seen.last_defs = seen.defs
		seen.last_revs = seen.revs
		seen.last_rows = seen.rows
		held_defs.clear()
		held_revs.clear()
		held_rows.clear()
		seen.defs = held_defs
		seen.revs = held_revs
		seen.rows = held_rows
	var def_row := func(id: Variant) -> PackedFloat64Array:
		var name := StringName(id)
		var def: Object = catalogue.call("get_def", name)  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var def_rev: Variant = def.get("revision") if def != null else null  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		if seen != null:
			seen.defs[name] = def
			seen.revs[name] = def_rev
		if def == null:
			return PackedFloat64Array()
		if seen != null and seen.last_rows.has(name) and seen.last_defs[name] == def and seen.last_revs[name] == def_rev:
			var kept: PackedFloat64Array = seen.last_rows[name]
			seen.rows[name] = kept
			return kept
		var infinite := bool(def.get("infinite_reserve"))  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var full := 0 if infinite else int(def.get("magazine")) + int(def.call("reserve_cap"))  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var value: Variant = rater.call(def) if rater.is_valid() else rate(def)  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
		var row := PackedFloat64Array([float(int(def.get("slot"))), float(value), float(full), 1.0 if infinite else 0.0])
		if seen != null:
			seen.rows[name] = row
		return row
	var packed: Array = ClassDB.class_call_static(DROPS_CLASS, &"pack", drops.call("snapshot"), def_row)  # perf-lint: allow dynamic_call duck typed: GameSpice Bot names no weapon addon
	return packed if packed.size() == 3 else null
