extends "gs_bot_brain_state.gd"

## [GSBotBrain]'s rows to and from its native mind (GSSimBotMind): the fight step and the roaming steer packed
## into one call each, and the answer unpacked into the aim, the stream and the intent as the script would have
## left them. Split out of gs_bot_brain.gd for file size; nothing outside the brain names this script.

## The sight LOD last handed to [member _mind] (GSBotWorld.sight_far, sight_far_reuse).
var _lod_far := 0.0
var _lod_reuse := 0.0
## The [member GSBotWorld.contacts_version] whose packed scan [member _mind] holds ([method par_ready]); -1 none.
var _held_version := -1
## The perceive row [method think_mt_row] gave GSSimBotThinkMt this tick, and its answer ([method think_mt_put]).
var _mt_key := PackedFloat64Array()
var _mt_r := PackedInt32Array()
## Perceives answered from the threaded pass; and rows it answered that the brain then asked differently
## (always 0: a miss would mean the pass grew the sight cache on its own).
var mt_hits := 0
var mt_misses := 0


## Hands [member _mind] the world's sight LOD when it changed.
func _lod_sync(world: GSBotWorld) -> void:
	if world.sight_far != _lod_far or world.sight_far_reuse != _lod_reuse:
		_lod_far = world.sight_far
		_lod_reuse = world.sight_far_reuse
		_mind.set_sight_lod(_lod_far, _lod_reuse)


## The 13 numbers (GSSimBotThinkMt.ROW) [method think] will hand GSSimBotMind.perceive_held this tick, for the threaded perceive pass; call on the main thread after [method par_ready], before [method think].
## Empty when this tick's perceive is not a held one (dead, just respawned, blind, script). Repeats what think does first: the view, the LOD and the expired sight blockers.
func think_mt_row(me: GSBotContact, world: GSBotWorld, now: float) -> PackedFloat64Array:
	_settle()
	_mt_key = PackedFloat64Array()
	if me == null or not me.alive or not _was_alive or now < _blind_until or _mind == null or world == null:
		return _mt_key
	if _held_version < 0 or _held_version != world.contacts_version:
		return _mt_key
	if not _visible and world.scan_every > 1 and (_scan_turn + id) % world.scan_every != 0:
		return _mt_key
	aim.view_from(me.view_yaw, me.view_pitch)
	_lod_sync(world)
	world.prune_sight_blockers(now)
	var p := settings.profile
	var eye := me.eye()
	var flags := (1 if _visible else 0) | (2 if p.through_walls >= 0.5 else 0) | (4 if world.pair_sight_on() else 0)
	_mt_key = PackedFloat64Array([me.id, me.team, eye.x, eye.y, eye.z, aim.yaw, aim.pitch, p.fov * 0.5, p.sight,  # perf-lint: allow alloc the row this call answers to the threaded pass, one per bot per tick
		target_id, flags, now, world.sight_stamp()])
	return _mt_key


## The native mind (GSSimBotMind) GSSimBotThinkMt.perceive_all perceives for, beside [method think_mt_row]'s row.
func think_mt_mind() -> Object:
	return _mind


## The pass's answer to [method think_mt_row]: [chosen row, target dead], or -2s when it could not (think asks itself).
func think_mt_put(r: PackedInt32Array) -> void:
	if r.size() == 2 and r[0] != -2:
		_mt_r = r
	else:
		_mt_key = PackedFloat64Array()


## The native mind that holds the glance (_glance_next, _glance_until, _glance_off) between steers, or null: the
## script vars hold it.
var _glance_held: Object = null:
	set(value):
		if value != _glance_held:
			_glance_held = value
			_row_touch()


## Moves the glance into [param mind] (from the script vars, or from the mind that held it).
func _glance_hand_to(mind: Object) -> void:
	_glance_sync()
	mind.glance_load(PackedFloat64Array([_glance_next, _glance_until, _glance_off]))
	_glance_held = mind


## Copies the glance a native mind holds into the script vars (a test reads them); the mind keeps it.
func _glance_sync() -> void:
	if _glance_held == null:
		return
	var g: PackedFloat64Array = _glance_held.glance_state()
	_glance_next = g[0]
	_glance_until = g[1]
	_glance_off = g[2]
