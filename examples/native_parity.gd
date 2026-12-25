extends Node

## Native against script brains (`godot --headless --path . res://examples/native_parity.tscn`): two brains with the same id in two copies of the same scripted fights, one thinking through gs_sim's GSSimBotMind and one in GDScript, compared to the bit every tick (intent, view, engagement, strafe, the random streams and the aim's private state).
## A third copy thinks natively on a worker thread (GSBotBrain.par_ready on the main thread first, then think through WorkerThreadPool), as a game's threaded bots do, and must match the same rows.
## Needs the gs_sim extension; without it there is nothing to compare and the scene says so and passes. The native side's world also bumps contacts_version every tick, so it perceives through GSSimBotMind.perceive over the native sight scan, with bystanders to choose among and the target killed late in some rounds.

const TricksParity := preload("res://examples/native_parity_tricks.gd")
const HearParity := preload("res://examples/native_parity_hear.gd")
const ActParity := preload("res://examples/native_parity_act.gd")
const PickupParity := preload("res://examples/native_parity_pickup.gd")
const DropsParity := preload("res://examples/native_parity_drops.gd")
const UnstickParity := preload("res://examples/native_parity_unstick.gd")
const FinishParity := preload("res://examples/native_parity_finish.gd")
const MindParity := preload("res://examples/native_parity_mind.gd")
const FallbackParity := preload("res://examples/native_parity_fallback.gd")
const PicksParity := preload("res://examples/native_parity_picks.gd")
const TICK := 1.0 / 30.0
const ROUNDS := 12
const SECONDS := 14.0
## Other enemies standing about, to choose among.
const BYSTANDERS := 6

var _ticks := 0
var _fights := 0
var _fires := 0
var _failed := ""
var _usec := [0, 0, 0]
## The native world's scan packing (GSBotWorld.senses), once per tick, outside the timed think.
var _scan_usec := 0
## Rounds whose worlds sighted by pairs (GSBotWorld.pair_sight_on: the library has pair sight, or none is loaded).
var _pair_rounds := 0
## Whether the gs_sim library can perceive on a worker (GSSimBotMind.perceive_held); older ones skip the worker copy.
var _held := false
## `-- --phases`: each side's think phases (GSBotBrain.PHASES), native then script, printed at the end.
var _phases: Array[PackedInt64Array] = []


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	if not GSBotAim.native_available():
		print("native parity: GSSimBotMind not loaded, nothing to compare (skipped)")
		get_tree().quit(0)
		return
	# `-- --script-perceive`: the native side perceives in script, to time the native perceive.
	if "--script-perceive" in OS.get_cmdline_user_args():
		GSBotBrain.native_perceive = false
	_held = GSBotBrain._held_available()
	if "--phases" in OS.get_cmdline_user_args():
		GSBotBrain.phase_timers = true
		for k in 3:
			var zero := PackedInt64Array()
			zero.resize(GSBotClock.SLOTS)
			_phases.append(zero)
	var presets := ["easy", "medium", "hard", "nightmare"]
	for round_ in ROUNDS:
		_round(round_, presets[round_ % presets.size()])
		if _failed != "":
			break
	if _failed == "" and (_fights < 100 or _fires < 20):
		_failed = "too little fighting to compare: %d fight ticks, %d shots" % [_fights, _fires]
	var trick_stats := {}
	if _failed == "":
		_failed = TricksParity.run(trick_stats)
	var hear_stats := {}
	if _failed == "":
		_failed = HearParity.run(hear_stats)
	var act_stats := {}
	if _failed == "":
		_failed = ActParity.run(act_stats)
	var pickup_stats := {}
	if _failed == "":
		_failed = PickupParity.run(pickup_stats)
	var drops_stats := {}
	if _failed == "":
		_failed = DropsParity.run(drops_stats)
	var unstick_stats := {}
	if _failed == "":
		_failed = UnstickParity.run(unstick_stats)
	var finish_stats := {}
	if _failed == "":
		_failed = FinishParity.run(finish_stats)
	var mind_stats := {}
	if _failed == "":
		_failed = MindParity.run(mind_stats)
	var fallback_stats := {}
	if _failed == "":
		_failed = FallbackParity.run(fallback_stats)
	var picks_stats := {}
	if _failed == "":
		_failed = PicksParity.run(picks_stats)
	if _failed != "":
		print("native parity: FAIL ", _failed)
		get_tree().quit(1)
		return
	print("native parity: ok, %d ticks over %d rounds (%d fighting, %d firing), native and script identical%s, %d with pair sight; tricks %s; hear %s; steer %s; pickup %s; drops %s; unstick %s; finish %s; mind %s; picks %s; think %.1f us native (perceive %s, + %.1f us scan per world per tick), %.1f us script" % [_ticks, ROUNDS, _fights, _fires, ", and native on a worker" if _held else " (no worker copy: library without perceive_held)", _pair_rounds, "skipped (library without tricks)" if trick_stats.has("skipped") else "identical over %d ticks %s" % [TricksParity.TICKS, trick_stats], "skipped (library without hear)" if hear_stats.has("skipped") else "identical %s" % hear_stats, "skipped (library without steer)" if act_stats.has("skipped") else "identical %s" % act_stats, "skipped (library without pickup_choose)" if pickup_stats.has("skipped") else "identical %s" % pickup_stats, "skipped (library without GSSimBotDrops)" if drops_stats.has("skipped") else "identical %s" % drops_stats, "skipped (library without unstick_step)" if unstick_stats.has("skipped") else "identical %s" % unstick_stats, "skipped (library without GSSimBotFinish)" if finish_stats.has("skipped") else "identical %s" % finish_stats, "skipped (library without sense)" if mind_stats.has("skipped") else "identical %s" % mind_stats, "skipped (library without set_places)" if picks_stats.has("skipped") else "identical %s" % picks_stats, float(_usec[0]) / _ticks, "native" if GSBotBrain.native_perceive else "script", float(_scan_usec) / _ticks, float(_usec[1]) / _ticks])
	if not _phases.is_empty():
		for i in GSBotClock.SLOTS:
			if _phases[0][i] + _phases[1][i] > 0:
				print("native parity phase %-12s %7.2f us native %7.2f us script" % [GSBotBrain.PHASES[i], float(_phases[0][i]) / _ticks, float(_phases[1][i]) / _ticks])
	get_tree().quit(0)


## Adds what [param brain]'s think timed to side [param k]'s phases, keeping it out of the shared statics.
func _fold_side(k: int, brain: GSBotBrain) -> void:
	var calls := PackedInt64Array()
	calls.resize(GSBotClock.SLOTS)
	brain._clock.fold(_phases[k], calls)
	for i in GSBotClock.SLOTS:
		_phases[k][i] += GSBotBrain.phase_us[i]
	GSBotBrain.phase_us = GSBotBrain._zeros()
	GSBotBrain.phase_calls = GSBotBrain._zeros()


func _settings(preset: String, round_: int) -> GSBotSettings:
	var s := GSBotSettings.new()
	s.set_difficulty(preset)
	var p := s.profile
	# Every branch of the fight step: strafe lengths eased or not, overshoot, lagged tracking,
	# stopping and crouching to shoot, retreating when hurt.
	p.strafe_jitter = 0.0 if round_ % 3 == 0 else 0.7
	p.overshoot = 0.0 if round_ % 4 == 1 else 0.5
	p.track_lag = 0.0 if round_ % 5 == 2 else 0.12
	if round_ % 2 == 0:
		p.stop_to_shoot = 0.8
		p.crouch = 0.8
		p.cover = 1.0
	return s


func _round(round_: int, preset: String) -> void:
	var rng := GSRandomStream.new(round_).stream(&"parity")
	var distance := rng.next_range_f(5.0, 40.0)
	var off := deg_to_rad(rng.next_range_f(-170.0, 170.0))
	var start := Vector3(-sin(off), 0.0, -cos(off)) * distance
	var spots: Array[Vector3] = []
	for b in BYSTANDERS:
		var a := deg_to_rad(rng.next_range_f(-180.0, 180.0))
		spots.append(Vector3(-sin(a), 0.0, -cos(a)) * rng.next_range_f(3.0, 60.0))
	var sides := _make_sides(round_, preset, start, spots)
	if (sides[0].world as GSBotWorld).pair_sight_on():
		_pair_rounds += 1
	if not (sides[0].brain as GSBotBrain).aim.is_native() or (sides[1].brain as GSBotBrain).aim.is_native() or GSBotBrain.native_perceive and (sides[0].brain as GSBotBrain)._mind == null or _held and (sides[2].brain as GSBotBrain)._mind == null:
		_failed = "round %d: could not set up one native and one script brain" % round_
		return

	var t := 0.0
	var dir := 1.0
	var tick := 0
	while t < SECONDS:
		tick += 1
		if fmod(t, 0.9) < TICK:
			dir = -dir
		var rows: Array = []
		rows.resize(sides.size())
		# Native and script take turns thinking first, so neither pays the other's cold caches every tick.
		for at in sides.size():
			var k := (1 - at if at < 2 else at) if tick % 2 == 1 else at
			var side: Dictionary = sides[k]
			var me: GSBotContact = side.me
			var them: GSBotContact = side.them
			var brain: GSBotBrain = side.brain
			# Out of sight for a while (search, look round), then back.
			side.wall[0] = t > 6.0 and t < 7.5
			if round_ % 3 == 1 and t > 11.0:
				them.alive = false
			if side.native:
				_prepare_native(side, tick)
			if absf(t - 3.0) < TICK * 0.5 or absf(t - 9.0) < TICK * 0.5:
				brain.hurt(them.eye(), t)
				me.health = 0.3 if t > 8.0 else 0.6
			var t0 := Time.get_ticks_usec()
			var intent: GSBotIntent
			if side.worker:
				brain.par_ready(side.world)
				if GSBotBrain.native_perceive and brain._held_version != tick:
					_failed = "round %d: par_ready held no scan" % round_
					return
				var box := [null]
				var task := WorkerThreadPool.add_task(func() -> void: box[0] = brain.think(me, side.world, t))
				WorkerThreadPool.wait_for_task_completion(task)
				intent = box[0]
			else:
				intent = brain.think(me, side.world, t)
			_usec[k] += Time.get_ticks_usec() - t0
			if _phases.size() > k:
				_fold_side(k, brain)
			_move(me, them, intent, dir)
			rows[k] = _row(brain, intent)
			if side.native and GSBotBrain.native_perceive and (side.world as GSBotWorld)._senses == null:
				_failed = "round %d: the native side never packed a native scan" % round_
				return
		var why := _differs(rows[0], rows[1])
		if why == "" and rows.size() > 2:
			why = _differs(rows[2], rows[1])
			if why != "":
				why = "worker: " + why
		if why != "":
			_failed = "round %d (%s) t=%.3f: %s" % [round_, preset, t, why]
			return
		_ticks += 1
		if (sides[0].brain as GSBotBrain).last.state in [&"fight", &"retreat"]:
			_fights += 1
		if (sides[0].brain as GSBotBrain).last.fire:
			_fires += 1
		t += TICK


## Readies a native side's world for [param tick]: its contact rows, and the native scan packed before the think.
func _prepare_native(side: Dictionary, tick: int) -> void:
	var world: GSBotWorld = side.world
	world.contacts_version = tick
	if side.rows:
		_hand_rows(world, side.all, tick)
	# The world's native scan is packed once per tick for all its bots (one bot here): timed apart from the think.
	if not side.worker:
		var t_scan := Time.get_ticks_usec()
		var _scan: Object = world.senses(world.contacts())
		_scan_usec += Time.get_ticks_usec() - t_scan


## Moves [param me] by [param intent] for one tick, and [param them] across its line of sight in [param dir].
func _move(me: GSBotContact, them: GSBotContact, intent: GSBotIntent, dir: float) -> void:
	me.view_yaw = intent.yaw
	me.view_pitch = intent.pitch
	var yr := deg_to_rad(intent.yaw)
	var fwd := Vector3(-sin(yr), 0.0, -cos(yr))
	var right := Vector3(cos(yr), 0.0, -sin(yr))
	me.velocity = (right * intent.move.x + fwd * intent.move.y) * 5.0
	me.position += me.velocity * TICK
	var across := (me.position - them.position).cross(Vector3.UP).normalized()
	them.velocity = across * 4.0 * dir
	them.position += them.velocity * TICK


## The contact table of [param all] for [param tick] as a game fills it in its own contact loop (field by field, not
## through GSBotWorld.rows_of), handed to [param world]; the brain on it must still match the script brain to the bit.
func _hand_rows(world: GSBotWorld, all: Array, tick: int) -> void:
	var ids := PackedInt64Array()
	var points := PackedVector3Array()
	var teams := PackedInt32Array()
	var alive := PackedByteArray()
	var eyes := PackedVector3Array()
	var positions := PackedVector3Array()
	for c: GSBotContact in all:
		var at := c.position
		ids.append(c.id)
		points.append(at + Vector3.UP * c.aim_height)
		teams.append(c.team)
		alive.append(1 if c.alive else 0)
		eyes.append(at + Vector3.UP * c.eye_height)
		positions.append(at)
	world.set_rows(tick, all, ids, points, teams, alive, eyes, positions)
	if GSBotWorld.rows_of(all) != [all, ids, points, teams, alive, eyes, positions]:
		_failed = "tick %d: a game-filled contact table differs from GSBotWorld.rows_of" % tick


## One bot world and brain per mode: native on the main thread, script, and (held) native on a worker.
func _make_sides(round_: int, preset: String, start: Vector3, spots: Array[Vector3]) -> Array:
	var sides: Array = []
	for mode in ([0, 1, 2] if _held else [0, 1]):
		# 0 native on the main thread, 1 script, 2 native on a worker.
		var native: bool = mode != 1
		# Rounds 2 and 3 of every four sight by pairs (GSBotWorld.pair_sight: one ray from the lower id's eye); in
		# round 3 the bot has the higher id, so its rays are cast from the other body back to it.
		var me := GSBotContact.make(50 if round_ % 4 == 3 else 1, Vector3.ZERO)
		var them := GSBotContact.make(2, start)
		var all: Array = [me, them]
		for b in BYSTANDERS:
			all.append(GSBotContact.make(10 + b, spots[b]))
		var world := GSBotWorld.new()
		world.pair_sight = round_ % 4 >= 2
		world.sight_grid = 8.0 if round_ % 2 == 0 else 0.0
		var wall := [false]
		world.contacts_fn = func() -> Array: return all
		# The wall hides the target, and the far side of the field from the near.
		world.line_of_sight_fn = func(a: Vector3, b: Vector3) -> bool: return not wall[0] and (a.distance_to(b) < 30.0 or b.x > a.x)
		var brain := GSBotBrain.new(round_ * 13 + 5, _settings(preset, round_))
		if not native:
			brain.aim._demote()
			brain._mind = null
		# Odd rounds the last native side is handed its contact table (GSBotWorld.set_rows) as a game fills it.
		var rows: bool = native and round_ % 2 == 1 and mode == (2 if _held else 0)
		sides.append({"me": me, "them": them, "all": all, "world": world, "wall": wall, "brain": brain, "native": native, "worker": mode == 2, "rows": rows})
	return sides


func _row(brain: GSBotBrain, intent: GSBotIntent) -> Array:
	var a := brain.aim
	var row: Array = [
		intent.state, intent.yaw, intent.pitch, intent.fire, intent.crouch, intent.jump,
		intent.move.x, intent.move.y, intent.throw, intent.target_id,
		a.target_id, a.react_at, a.engaged_at, a.seen_at, a.last_seen_at, a.first_shot_at, a.first_shot_error,
		brain._rng._counter, brain._strafe, brain._strafe_until, brain._strafe_eased, brain._scene,
	]
	row.append_array(_aim_state(a))
	return row


## The aim's private state in GSSimBotMind.state()'s order, wherever it lives.
func _aim_state(a: GSBotAim) -> Array:
	if a._n != null:
		return Array(a._n.state())
	return [
		a._err_mag0, a._err_angle, a._err_spin, a._over.x, a._over.y,
		a._vel_est.x, a._vel_est.y, a._vel_est.z, a._prev_gap, a._flinch,
		a._want.x, a._want.y, a._want_prev.x, a._want_prev.y,
		1.0 if a._in_burst else 0.0, a._burst_until, a._pause_until, float(a._rng._counter),
	]


const NAMES := [
	"state", "yaw", "pitch", "fire", "crouch", "jump", "move.x", "move.y", "throw", "intent.target",
	"aim.target", "react_at", "engaged_at", "seen_at", "last_seen_at", "first_shot_at", "first_shot_error",
	"brain counter", "strafe", "strafe_until", "strafe_eased", "scene",
	"err_mag0", "err_angle", "err_spin", "over.x", "over.y", "vel_est.x", "vel_est.y", "vel_est.z",
	"prev_gap", "flinch", "want.x", "want.y", "want_prev.x", "want_prev.y", "in_burst",
	"burst_until", "pause_until", "aim counter",
]


func _differs(n: Array, s: Array) -> String:
	for i in n.size():
		var x: Variant = n[i]
		var y: Variant = s[i]
		if typeof(x) == TYPE_INT and typeof(y) == TYPE_FLOAT or typeof(x) == TYPE_FLOAT and typeof(y) == TYPE_INT:
			x = float(x)
			y = float(y)
		if typeof(x) == TYPE_FLOAT and typeof(y) == TYPE_FLOAT:
			if is_nan(x) and is_nan(y):
				continue
			if x == y:
				continue
		elif typeof(x) == typeof(y) and x == y:
			continue
		return "%s native %s script %s" % [NAMES[i] if i < NAMES.size() else str(i), var_to_str(x), var_to_str(y)]
	return ""
