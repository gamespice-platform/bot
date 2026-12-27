class_name GSBotPickup
extends RefCounted

## A quiet bot with a worse or empty weapon, or low ammo, notices a better one, walks to it and presses the use key; it returns what to do and the game's own use path does the taking.
## Better is the game's rating ([member GSBotContact.loadout], [method GSBotWorld.drops]); a game with its own idea of a goal overrides [method gain].

## Least gain worth a walk.
const MIN_GAIN := 0.1
## Under this fraction of ammunition a bot wants more of the same slot.
const LOW_AMMO := 0.3
## Flat metres from the weapon at which the bot stops and presses.
const REACH := 1.1
## Seconds a goal may take before it is given up.
const GIVE_UP := 12.0
## Seconds a goal that was tried or given up is left alone.
const RETRY := 20.0
## Seconds without a step after which the plan is forgotten (a fight came between).
const STALE := 0.5
## What [method step] gives with nothing to fetch: one read-only empty plan rather than a new one every think.
const NONE := {}
## Read-only "no drops" list, for a think that reads the drop table instead.
const _NO_DROPS: Array = []

## The native seat of the brain this serves (GSSimBotSeat), told of every write its row was made from; null without one.
var row_seat: Object = null

## Seconds the use key stays down: past the game's hold-to-swap time.
var hold_time: float = 0.8:
	set(value):
		if value != hold_time:
			hold_time = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change

var _goal: int = -1
var _noticed_at: float = 0.0
var _pressed_at: float = -1.0
var _last: float = -INF
var _skip: Dictionary = {}
## When a quiet bot next looks over the drops ([member GSBotProfile.replan_every]).
var _look_next: float = -INF
## The owning brain's profile clock ([GSBotClock]); null in one made without a brain.
var clock: GSBotClock = null
## 1 when this is GSBotPickup itself (a subclass may override [method gain], which the native choice cannot see); -1 unknown.
var _plain := -1
# The GSSimBotMind that keeps the errand now, null between thinks of its own; and who it asks for, during a native think.
var _held: Object = null:
	set(value):
		if value != _held:
			_held = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## The mind that chooses for a caller that hands none to [method step].
var _own: Object = null
var _me: GSBotContact = null
# Weak: the world holds each brain, which holds this; a strong one is a cycle that frees neither.
var _world: WeakRef = null
## The plan [method step] hands back, refilled each think (the brain reads it at once and keeps nothing).
var _plan: Dictionary = {"position": Vector3.ZERO, "use": false}  # perf-lint: allow untyped_array one plan per bot, made once


## The plan this tick: [code]{position, use}[/code], or empty when the bot has nothing to fetch. [param quiet] false (a fight, a sound, a hit) cancels it.
## The choice is GSSimBotMind's over [method GSBotWorld.drop_table], [param mind] or one of its own; only a subclass's [method gain] is asked drop by drop.
func step(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, quiet: bool, mind: Object = null) -> Dictionary:
	_take()
	if now - _last > STALE:
		cancel()
	_last = now
	if not quiet or p.pickup_weapons < 0.5 or world == null:
		cancel()
		return NONE
	var t_drops := Time.get_ticks_usec() if GSBotClock.on else 0
	var table: GSBotWorld.DropTable = world.drop_table() if plain() else null
	var drops := world.drops() if table == null else _NO_DROPS
	if t_drops:
		GSBotClock.add(clock, GSBotClock.Q_DROPS, t_drops)
	var at: Variant = null
	if table != null:
		var i := table.ids.find(_goal)
		if i >= 0:
			at = table.at[i]
	else:
		var d := _find(drops, _goal)
		at = null if d.is_empty() else d["position"]
	if _goal != -1 and at == null:
		cancel()
		return NONE
	if at == null:
		if p.replan_every > 0.0:
			if now < _look_next:
				return NONE
			_look_next = now + p.replan_every
		if table == null:
			var d := _choose(me, world, p, drops, now)
			if d.is_empty():
				return NONE
			_goal = int(d["id"])
			at = d["position"]
		else:
			if mind == null:
				_own = _own if _own != null else ClassDB.instantiate(&"GSSimBotMind")
				mind = _own
			var i := _choose_native(me, world, p, table, now, mind)
			if i < 0:
				return NONE
			_goal = table.ids[i]
			at = table.at[i]
		_noticed_at = now
	if now - _noticed_at > GIVE_UP:
		return _drop(now)
	if now - _noticed_at < p.reaction:
		return NONE
	var to: Vector3 = at
	var plan := _plan
	plan["position"] = to
	plan["use"] = false
	if absf(to.y - me.position.y) < 2.0 and Vector2(to.x - me.position.x, to.z - me.position.z).length() < REACH:
		if _pressed_at < 0.0:
			_pressed_at = now
		elif now - _pressed_at > hold_time:
			return _drop(now)
		plan["use"] = true
	return plan


## How much better a drop is than what [param me] holds in its slot (0.1 is worth a walk).
func gain(me: GSBotContact, drop: Dictionary) -> float:
	var mine: Variant = me.loadout.get(int(drop.get("slot", 0)))
	var value := float(drop.get("value", 0.0))
	if not (mine is Dictionary):
		return value
	var g := value - float(mine.get("value", 0.0))
	if float(mine.get("ammo", 1.0)) < LOW_AMMO and float(drop.get("ammo", 0.0)) > float(mine.get("ammo", 1.0)) + 0.3:
		g = maxf(g, -0.05) + 0.15
	return g


## Whether this is GSBotPickup itself, so the native choice weighs a drop as [method gain] does.
func plain() -> bool:
	if _plain < 0:
		_plain = 1 if (get_script() as Script).get_base_script() == null else 0
	return _plain == 1


## Hands the errand to [param mind] for a native think of [param me] in [param world].
func _hand_to(mind: Object, me: GSBotContact, world: GSBotWorld) -> bool:
	if _held != mind:
		_take()
		var marks := PackedFloat64Array()
		marks.push_back(_noticed_at)
		marks.push_back(_pressed_at)
		marks.push_back(_last)
		marks.push_back(_look_next)
		var ids := PackedInt64Array()
		var until := PackedFloat64Array()
		for skipped: int in _skip:
			ids.push_back(skipped)
			until.push_back(float(_skip[skipped]))
		if not mind.fetch_load(_goal, marks, ids, until):
			return false
		_held = mind
	_me = me
	if _world == null or _world.get_ref() != world:
		_world = weakref(world)  # perf-lint: allow alloc once per bot and world
	return true


## Takes the errand back from the mind that has it.
func _take() -> void:
	if _held == null:
		return
	var mind := _held
	_held = null
	_goal = mind.fetch_goal()
	var marks: PackedFloat64Array = mind.fetch_marks()
	_noticed_at = marks[0]
	_pressed_at = marks[1]
	_last = marks[2]
	_look_next = marks[3]
	var ids: PackedInt64Array = mind.fetch_skips()
	var until: PackedFloat64Array = mind.fetch_skips_until()
	_skip.clear()
	for i in ids.size():
		_skip[ids[i]] = until[i]


## What the mind asks when it chooses a weapon: the loadout's rows and the world's sight.
func _asked() -> Array:  # perf-lint: allow untyped_array two unlike values, read by the native choice only
	return [_loadout(_me), (_world.get_ref() as GSBotWorld).sight_callable()]  # perf-lint: allow alloc once per choice


## The loadout's dictionary slots packed: slot, value, ammo.
static func _loadout(me: GSBotContact) -> PackedFloat64Array:
	var mine := PackedFloat64Array()
	for slot: Variant in me.loadout:
		var held: Variant = me.loadout[slot]
		if slot is int and held is Dictionary:
			mine.push_back(float(slot))
			mine.push_back(float(held.get("value", 0.0)))
			mine.push_back(float(held.get("ammo", 1.0)))
	return mine


## Whether [method step] would look at nothing on the floor now and answer nothing to fetch, so a native think may skip it.
func idle(now: float, p: GSBotProfile) -> bool:
	_take()
	return plain() and (p.pickup_weapons < 0.5 or (_goal == -1 and p.replan_every > 0.0 and now < _look_next))


## What [method step] leaves behind when it was [method idle].
func idled(now: float) -> void:
	cancel()
	_last = now


func cancel() -> void:
	_take()
	_goal = -1
	_pressed_at = -1.0


## The weapon being fetched, or -1.
func goal() -> int:
	_take()
	return _goal


func _drop(now: float) -> Dictionary:
	_skip[_goal] = now + RETRY
	cancel()
	return NONE


## The best drop for a subclass with its own [method gain].
func _choose(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, drops: Array, now: float) -> Dictionary:
	var best := NONE  # read-only empty answer; [method step] only reads it
	var best_score := -INF
	for d: Dictionary in drops:
		if float(_skip.get(int(d["id"]), -INF)) > now:
			continue
		var at: Vector3 = d["position"]
		var dist := me.position.distance_to(at)
		if dist > p.pickup_range:
			continue
		var g := gain(me, d)
		if g < MIN_GAIN:
			continue
		if p.through_walls < 0.5:
			var t_sight := Time.get_ticks_usec() if GSBotClock.on else 0
			var sees := world.line_of_sight(me.eye(), at + Vector3.UP * 0.3)
			if t_sight:
				GSBotClock.add(clock, GSBotClock.Q_SIGHT, t_sight)
			if not sees:
				continue
		var score := g - dist * 0.02
		if score > best_score:
			best_score = score
			best = d
	return best


## The best drop of [param table] by GSSimBotMind.pickup_choose: its row, below 0 for none. The loadout's dictionary slots and the skipped drops go packed; sight is
## [method GSBotWorld.sight_callable], asked only for a drop that would win.
func _choose_native(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, table: GSBotWorld.DropTable, now: float, mind: Object) -> int:
	var skip_ids := PackedInt64Array()
	var skip_until := PackedFloat64Array()
	for id: int in _skip:
		skip_ids.push_back(id)
		skip_until.push_back(float(_skip[id]))
	return int(mind.pickup_choose(table.ids, table.at, table.rows, _loadout(me), skip_ids, skip_until, me.position, me.eye(),
			p.pickup_range, not (p.through_walls < 0.5), now, world.sight_callable()))


static func _find(drops: Array, id: int) -> Dictionary:
	for d: Dictionary in drops:
		if int(d["id"]) == id:
			return d
	return NONE
