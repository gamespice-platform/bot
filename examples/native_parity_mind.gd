extends RefCounted

## GSBotBrain's memory kept by the native mind (GSSimBotMind.sense) against script, to the bit: two brains of one id think
## whole ticks through the same scripted war (walls, sounds, hits, flashes, deaths, side changes, changed skill), one on the
## packed bodies or held ones as on a worker; the intent, every memory field, the aim's marks and the stream must agree.

const ROUNDS := 8
const THINKS := 900
const TICK := 1.0 / 30.0
const BODIES := 12
const PRESETS: Array[String] = ["easy", "medium", "hard", "nightmare"]
const PLACES: PackedVector3Array = [Vector3(-30, 0, -30), Vector3(30, 0, -30), Vector3(0, 0, 0), Vector3(-30, 0, 30), Vector3(30, 0, 30)]
const FIELDS: Array[StringName] = [
	&"target_id", &"_visible", &"_blind_until", &"_hurt_pending_at", &"_hurt_pending_from", &"_hurt_at", &"_hurt_from",
	&"_heard_seq", &"_heard_at", &"_heard_pos", &"_chase_sound", &"_last_seen_at", &"_last_seen_pos", &"_last_seen_vel",
	&"_lost_at", &"_peeking", &"_chase_lost", &"_grenade_ready", &"_known_enemy", &"_roll_stop", &"_roll_crouch",
	&"_roll_cover", &"_hesitate_until", &"_scene", &"_waypoint",
	&"_route", &"_route_rides", &"_route_goal",
]
const AIM_FIELDS: Array[StringName] = [&"target_id", &"react_at", &"engaged_at", &"seen_at", &"last_seen_at", &"yaw", &"pitch"]
const INTENT_FIELDS: Array[StringName] = [&"state", &"yaw", &"pitch", &"move", &"fire", &"crouch", &"jump", &"throw", &"target_id", &"ride"]


## An empty string when every think matched, else what differed; [param stats] gets the counts.
static func run(stats: Dictionary) -> String:
	if not GSBotBrain._sense_available() or not GSBotWorld.native_available():
		stats["skipped"] = true
		return ""
	for key: String in ["sensed", "held", "seen", "lost", "heard", "hurt", "blind", "recalled", "picked", "searched", "listened", "roamed", "cornered", "styled", "calm", "calm_acted", "fought", "fought_going"]:
		stats[key] = 0
	for round_ in ROUNDS:
		var why := _round(round_, stats)
		if why != "":
			return "mind round %d %s" % [round_, why]
	for key: String in ["seen", "lost", "heard", "hurt", "blind"]:
		if int(stats[key]) < ROUNDS:
			return "too little happened to compare the memory: %s" % stats
	if GSBotBrain._recall_available():
		for key: String in ["recalled", "picked", "searched", "listened"]:
			if int(stats[key]) == 0:
				return "no think %s natively: %s" % [key, stats]
	if GSBotBrain._roam_available():
		for key: String in ["roamed", "cornered"]:
			if int(stats[key]) == 0:
				return "no think %s natively: %s" % [key, stats]
	if GSBotBrain._fight_available() and int(stats["fought"]) == 0:
		return "no bot fought in GSSimBotMind.fight_act"
	if GSBotBrain._calm_available() and int(stats["calm_acted"]) == 0:
		return "no think acted natively in one call: %s" % stats
	return ""


static func _round(round_: int, stats: Dictionary) -> String:
	var dice := RandomNumberGenerator.new()
	dice.seed = 71 + round_
	var all: Array = []
	for i in BODIES:
		var c := GSBotContact.make(i + 1, Vector3(dice.randf_range(-35.0, 35.0), 0.0, dice.randf_range(-35.0, 35.0)))
		c.team = [0, 1, 2][i % 3]
		all.append(c)
	var me: GSBotContact = all[4]
	var wall := [false]
	var worlds: Array[GSBotWorld] = [_world(all, wall), _world(all, wall)]
	var preset := PRESETS[round_ % PRESETS.size()]
	var brains: Array[GSBotBrain] = [_brain(me.id, preset), _brain(me.id, preset)]
	brains[1].leave_native()
	if brains[0]._mind == null:
		return "the native brain has no mind"
	var now := 0.0
	for t in THINKS:
		now += TICK
		wall[0] = t % 150 > 110
		_stir(dice, t, now, me, all, worlds, brains, stats)
		var was := [brains[1]._visible, brains[1]._heard_at]
		var sensed := brains[0].senses_native
		var on_worker := t % 2 == 1 and GSBotBrain._held_available()
		var n := _think_held(brains[0], me, worlds[0], now) if on_worker else brains[0].think(me, worlds[0], now)
		var s := brains[1].think(me, worlds[1], now)
		if me.alive and brains[0].senses_native != sensed + 1:
			# A silent fall back to script would compare script with script.
			return "think %d: the native mind did not sense (held %s)" % [t, on_worker]
		var why := _differs(brains[0], brains[1], n, s)
		if why != "":
			return "(%s) think %d (held %s): %s" % [preset, t, on_worker, why]
		stats["searched"] += 1 if s.state == &"search" else 0
		stats["listened"] += 1 if s.state == &"listen" else 0
		stats["held"] += 1 if on_worker else 0
		stats["seen"] += 1 if brains[1]._visible and not was[0] else 0
		stats["lost"] += 1 if was[0] and not brains[1]._visible else 0
		stats["heard"] += 1 if brains[1]._heard_at > float(was[1]) else 0
		me.view_yaw = s.yaw
		me.view_pitch = s.pitch
	stats["sensed"] += brains[0].senses_native
	stats["recalled"] += brains[0].recalls_native
	stats["picked"] += brains[0].picks_native
	stats["roamed"] += brains[0].roams_native
	stats["styled"] += brains[0].styles_native
	stats["calm"] += brains[0].calms_native
	stats["calm_acted"] += brains[0].calms_acted
	stats["cornered"] += brains[0].corners_native
	stats["fought"] += brains[0].fights_native
	stats["fought_going"] += brains[0].fights_going
	return ""


static func _world(all: Array, wall: Array) -> GSBotWorld:
	var world := GSBotWorld.new()
	world.contacts_fn = func() -> Array: return all
	world.waypoints_fn = func() -> PackedVector3Array: return PLACES
	world.line_of_sight_fn = func(a: Vector3, b: Vector3) -> bool: return not wall[0] and a.distance_to(b) < 30.0
	world.route_detail_fn = _route
	return world


## A route with corners close by, that a body stepping about passes; one in three starts a ride at its second corner.
static func _route(from: Vector3, to: Vector3) -> Dictionary:
	var ride := 7 if int(absf(from.x) * 10.0) % 3 == 0 else -1
	return {
		"points": PackedVector3Array([from + Vector3(0.5, 0, 0), from + Vector3(1.2, 0, 0.4), from + Vector3(0, 0, 1.6), to]),
		"rides": PackedInt32Array([-1, ride, -1, -1]),
	}


static func _brain(id: int, preset: String) -> GSBotBrain:
	var settings := GSBotSettings.new()
	settings.set_difficulty(preset)
	return GSBotBrain.new(id, settings)


## One tick of the war, the same for both brains: bodies step, die and rise, sounds, hits and flashes land, sides and skill change.
static func _stir(dice: RandomNumberGenerator, t: int, now: float, me: GSBotContact, all: Array, worlds: Array[GSBotWorld],
		brains: Array[GSBotBrain], stats: Dictionary) -> void:
	for c: GSBotContact in all:
		c.velocity = Vector3(dice.randf_range(-5.0, 5.0), 0.0, dice.randf_range(-5.0, 5.0))
		c.position += c.velocity * TICK
		if c != me and dice.randf() < 0.004:
			c.alive = not c.alive
	me.alive = t % 400 < 390
	me.team = [0, 1, 2][int(float(t) / 300.0) % 3]
	var target := brains[1].target_id
	if target > 0 and dice.randf() < 0.01:
		(all[target - 1] as GSBotContact).alive = false
	var from := (all[dice.randi_range(0, BODIES - 1)] as GSBotContact).eye()
	var loud := dice.randf() < 0.2
	var source := dice.randi_range(0, BODIES + 2)
	var at := me.position + Vector3(dice.randf_range(-40.0, 40.0), 0.0, dice.randf_range(-40.0, 40.0))
	var hit := dice.randf() < 0.02
	var flash := dice.randf() < 0.006
	for k in 2:
		worlds[k].contacts_version = t
		if loud:
			worlds[k].emit_sound(at, 1.0, source, now)
		if hit:
			brains[k].hurt(from, now)
		if flash:
			brains[k].blind_for(now, 0.8, from)
		_order(brains[k].goal, t, me.position)
		if t == 450:
			brains[k].settings.set_difficulty("hard")
	stats["hurt"] += 1 if hit else 0
	stats["blind"] += 1 if flash else 0


## Orders to go to a post and hold it, some urgent, some with no way to face, between spans of roaming free.
static func _order(goal: GSBotGoal, t: int, near: Vector3) -> void:
	if t % 60 != 0:
		return
	var turn := int(float(t) / 60.0) % 5
	goal.urgent = turn == 3
	goal.kind = &"defend" if turn in [1, 2, 3] else &""
	goal.face = Vector3(10, 0, -20) if turn == 1 else Vector3.INF
	match turn:
		1, 2: goal.dest = near + Vector3(0.6, 0, 0.6)
		3: goal.dest = PLACES[2]
		_: goal.dest = Vector3.INF


## A think as a threaded game does it: the bodies held on the main thread, the think on a worker.
static func _think_held(brain: GSBotBrain, me: GSBotContact, world: GSBotWorld, now: float) -> GSBotIntent:
	brain.par_ready(world)
	var box: Array[GSBotIntent] = [null]
	var task := WorkerThreadPool.add_task(func() -> void: box[0] = brain.think(me, world, now))
	WorkerThreadPool.wait_for_task_completion(task)
	return box[0]


static func _differs(n: GSBotBrain, s: GSBotBrain, ni: GSBotIntent, si: GSBotIntent) -> String:
	if n._rng._counter != s._rng._counter:
		return "stream native %d script %d" % [n._rng._counter, s._rng._counter]
	var why := _fields_differ(n, s, FIELDS)
	if why == "":
		why = _fields_differ(n.aim, s.aim, AIM_FIELDS)
	if why == "":
		why = _fields_differ(ni, si, INTENT_FIELDS)
	return why


static func _fields_differ(n: Object, s: Object, fields: Array[StringName]) -> String:
	for field in fields:
		var x: Variant = n.get(field)
		var y: Variant = s.get(field)
		if x != y and not (x is float and y is float and is_nan(x) and is_nan(y)):
			return "%s native %s script %s" % [field, var_to_str(x), var_to_str(y)]
	return ""
