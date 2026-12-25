extends RefCounted

## The batched think (GSBotThinkAll.run_rows) picking waypoints in the mind (GSBotBrain.native_picks) against
## the same batch handing each pick to script: two copies of one squad roaming, hunting and fighting among the
## same places, compared to the bit every tick, and the brains' streams and memory every SETTLE ticks.

const TICK := 1.0 / 30.0
const ROUNDS := 8
const TICKS := 900
const BOTS := 8
const SETTLE := 97
const SIGHT := 14.0


static func run(stats: Dictionary) -> String:
	if not GSBotThinkAll.rows_available() or not ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"set_places"):
		stats["skipped"] = true
		return ""
	var tally := {"ticks": 0, "native_picks": 0, "script_picks": 0, "plain_picks": 0, "plain": 0, "plain_script": 0}
	var was := GSBotBrain.native_picks
	var why := ""
	for round_ in ROUNDS:
		why = _round(round_, tally)
		if why != "":
			why = "picks round %d: %s" % [round_, why]
			break
	GSBotBrain.native_picks = was
	stats.merge(tally)
	if why == "" and int(tally.plain_picks) < 20:
		why = "picks: only %d waypoints picked without script" % tally.plain_picks
	return why


static func _round(round_: int, tally: Dictionary) -> String:
	var sides: Array[Dictionary] = [_side(round_), _side(round_)]
	for tick in range(1, TICKS + 1):
		var now := tick * TICK
		var told: Array[Array] = []
		for k in 2:
			GSBotBrain.native_picks = k == 0
			told.append(_step(sides[k], tick, now, tally, k == 0))
		for i in BOTS:
			if told[0][i] != told[1][i]:
				return "tick %d bot %d: in the mind %s, in script %s" % [tick, i, told[0][i], told[1][i]]
		tally.ticks += 1
		if tick % SETTLE == 0:
			for i in BOTS:
				var a := _inside(sides[0].brains[i])
				var b := _inside(sides[1].brains[i])
				if a != b:
					return "tick %d bot %d settled: in the mind %s, in script %s" % [tick, i, a, b]
	for i in BOTS:
		tally.script_picks += (sides[1].brains[i] as GSBotBrain).picks_native
	return ""


static func _side(round_: int) -> Dictionary:
	var rng := GSRandomStream.new(round_).stream(&"picks")
	var places := PackedVector3Array()
	# Some places lie close together or at another height, where a pick is reached at once.
	for i in 24:
		places.append(Vector3(rng.next_range_f(-40.0, 40.0), rng.next_range_f(0.0, 4.0) if i % 4 == 0 else 0.0, rng.next_range_f(-40.0, 40.0)))
	var world := GSBotWorld.new()
	world.waypoints_fn = func() -> PackedVector3Array: return places
	world.route_fn = func(a: Vector3, b: Vector3) -> PackedVector3Array:
		return PackedVector3Array([a, Vector3(b.x, a.y, a.z), b]) if a.distance_to(b) > 12.0 else PackedVector3Array([a, b])
	world.line_of_sight_fn = func(a: Vector3, b: Vector3) -> bool: return a.distance_to(b) < SIGHT
	var brains: Array[GSBotBrain] = []
	var mes: Array[GSBotContact] = []
	for i in BOTS:
		var s := GSBotSettings.new()
		s.set_difficulty(["easy", "medium", "hard", "nightmare"][(round_ + i) % 4])
		s.profile.map_knowledge = [0.0, 0.5, 1.0][(round_ + i) % 3]
		brains.append(GSBotBrain.new(round_ * 31 + i, s))
		brains[i].id = i + 1
		var me := GSBotContact.make(i + 1, Vector3(rng.next_range_f(-40.0, 40.0), 0.0, rng.next_range_f(-40.0, 40.0)))
		me.team = 1 + i % 2
		me.grounded = true
		mes.append(me)
	world.contacts_fn = func() -> Array: return mes
	return {"world": world, "brains": brains, "mes": mes, "seen": 0, "at": PackedVector3Array(mes.map(func(m: GSBotContact) -> Vector3: return m.position))}


static func _step(side: Dictionary, tick: int, now: float, tally: Dictionary, native: bool) -> Array:
	var world: GSBotWorld = side.world
	var brains: Array[GSBotBrain] = side.brains
	var mes: Array[GSBotContact] = side.mes
	world.contacts_version = tick
	world.set_table(GSBotContactTable.from_contacts(tick, mes))
	var out: Array[GSBotIntent] = []
	var words := GSBotThinkAll.run_rows(brains, mes, world, now, 1, out)
	var rows := []
	var moves: Array[Vector2] = []
	for i in BOTS:
		var intent := out[i]
		if words[i] == GSBotThinkAll.PLAIN:
			intent = brains[i].row_intent()
			tally["plain" if native else "plain_script"] += 1
		elif words[i] == GSBotThinkAll.LEFT:
			intent = brains[i].think(mes[i], world, now)
		rows.append([intent.state, intent.yaw, intent.pitch, intent.move, intent.fire, intent.jump, intent.crouch,
				intent.target_id, brains[i].roam_target()])
		moves.append(intent.move)
	for i in BOTS:
		var me := mes[i]
		me.view_yaw = rows[i][1]
		me.view_pitch = rows[i][2]
		var yaw := deg_to_rad(me.view_yaw)
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		me.velocity = (Vector3(cos(yaw), 0.0, -sin(yaw)) * moves[i].x + fwd * moves[i].y) * 6.0
		me.position += me.velocity * TICK
		# Killed now and then, and back somewhere else.
		me.alive = (tick + i * 53) % 400 > 30
	if native:
		for i in BOTS:
			var to: Vector3 = rows[i][8]
			if words[i] == GSBotThinkAll.PLAIN and to != side.at[i] and to != Vector3.INF:
				tally.plain_picks += 1
			side.at[i] = to
		var picked := 0
		for b in brains:
			picked += b.picks_native
		tally.native_picks += picked - int(side.seen)
		side.seen = picked
	return rows


static func _inside(brain: GSBotBrain) -> Array:
	brain._settle()
	return [brain._rng._counter, brain._waypoint, brain._known_enemy, brain.aim.yaw, brain.aim.pitch, brain._now]
