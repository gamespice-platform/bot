extends "res://examples/selftest/nav_tile_tests.gd"
## The weapon-style sections of the bot suite: the table and its config, bots that differ, a
## sniper that peeks, hides and moves, a shotgun that rushes, and no style at all being the
## generic bot to the bit.


func _test_style_table() -> void:
	_section("styles: a weighted table per weapon class, set by file and weights")
	var classes := ["sniper", "rifle", "smg", "shotgun", "pistol", "heavy", "launcher", "melee", "throw"]
	var missing := classes.filter(func(k: String) -> bool: return not GSBotStyle.DEFAULTS.has(k))
	_check(missing.is_empty(), "the built-in table has a style for every common weapon class", str(missing))
	var rows := [{"weight": 1.0}, {"weight": 0.0}, {"weight": 3.0}]
	_check(GSBotStyle.pick(rows, 0.1) == 0 and GSBotStyle.pick(rows, 0.5) == 2, "a pick follows the weights and never lands on a zero")
	_check(GSBotStyle.pick([{"weight": 0.0}], 0.5) == -1, "a class whose styles all weigh nothing has none")

	var weighted := GSBotStyle.build_table(GSBotStyle.DEFAULTS, "", "sniper.camper=0, smg.flanker=7")
	var camper: Dictionary = (weighted["table"]["sniper"] as Array)[0]
	_check(bool(weighted["ok"]) and is_zero_approx(float(camper["weight"])), "bot_style_weights sets one style's weight", str(weighted["error"]))
	_check(float((GSBotStyle.DEFAULTS["sniper"] as Array)[0]["weight"]) > 0.0, "and leaves the built-in table alone")
	var bad := GSBotStyle.build_table(GSBotStyle.DEFAULTS, "", "sniper.nobody=2")
	_check(not bool(bad["ok"]) and bad["table"] == GSBotStyle.DEFAULTS, "a weight for a style that is not there is refused", str(bad["error"]))
	var json := '{"railgun": [{"name": "lurker", "fight": "peek", "range": 3.0}], "sniper": [{"name": "camper", "range": 4.0}]}'
	var filed := GSBotStyle.build_table(GSBotStyle.DEFAULTS, json, "")
	var sniper: Array = filed["table"]["sniper"]
	_check(bool(filed["ok"]) and filed["table"].has("railgun") and is_equal_approx(float(sniper[0]["range"]), 4.0) and sniper.size() == (GSBotStyle.DEFAULTS["sniper"] as Array).size(),
		"a style file adds a game's own class and changes only the keys it names", str(filed["error"]))
	_check(not bool(GSBotStyle.build_table(GSBotStyle.DEFAULTS, "[1, 2]", "")["ok"]), "a file that is not a class table is refused")

	var s := GSBotSettings.new()
	var stamp := s.style_stamp()
	var path := "user://gs_bot_style_test.json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(json)
	f.close()
	var res := s.set_style_config(path, "sniper.roamer=0")
	_check(res.ok and s.style_stamp() == stamp + 1 and s.style_table().has("railgun"), "bot_style_file and bot_style_weights reach the settings", (res.error.message if res.error else ""))
	var child := GSBotSettings.derived(s, GSBotPersona.new(), 3)
	_check(child.style_table().has("railgun") and child.style_stamp() == s.style_stamp(), "a bot's own settings read the server's table")
	_check(not s.set_style_config("user://no_such_style.json", "").ok and s.style_table().has("railgun"), "a missing file changes nothing")
	_check(s.set_style_config("", "").ok and s.style_table() == GSBotStyle.DEFAULTS, "both empty is the built-in table again")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_done()


## [param brain] fighting in [param world] for [param seconds] with its legs walked at 4 m/s.
func _walk_fight(brain: GSBotBrain, me: GSBotContact, world: GSBotWorld, seconds: float, states: Dictionary) -> void:
	var t := 0.0
	while t < seconds:
		var intent := brain.think(me, world, t)
		me.view_yaw = intent.yaw
		me.view_pitch = intent.pitch
		var y := deg_to_rad(intent.yaw)
		var forward := Vector3(-sin(y), 0.0, -cos(y))
		var right := Vector3(cos(y), 0.0, -sin(y))
		var speed := 2.0 if intent.walk else 4.0
		me.position += (right * intent.move.x + forward * intent.move.y) * speed * TICK
		states[intent.state] = int(states.get(intent.state, 0)) + 1
		t += TICK


## A game that keeps its places in a list and hands that same list over at every ask.
func _test_waypoints_kept() -> void:
	var kept := {"places": PackedVector3Array([Vector3(1.0, 0.0, 0.0)])}
	var listed := GSBotWorld.new()
	listed.waypoints_fn = func() -> PackedVector3Array: return kept["places"]
	listed.extra_waypoints = PackedVector3Array([Vector3(2.0, 0.0, 0.0)])
	var _first := listed.waypoints()
	_check(listed.waypoints().size() == 2 and kept["places"].size() == 1, "asking for the waypoints leaves the game's own list alone",
			"%d asked, %d kept" % [listed.waypoints().size(), kept["places"].size()])


func _test_style_play() -> void:
	_test_waypoints_kept()
	_section("styles: bots differ, a sniper peeks and hides, a shotgun rushes, no style is the generic bot")
	# Twenty-four snipers off the built-in table.
	var labels := {}
	var ranges := {}
	for i in 24:
		var b := GSBotBrain.new(100 + i)
		var me := GSBotContact.make(100 + i, Vector3.ZERO)
		me.weapon_class = &"sniper"
		var _o := b.think(me, null, 0.0)
		labels[b.style.label()] = true
		ranges[snappedf(b.style.range_k, 0.001)] = true
	_check(labels.size() >= 2 and ranges.size() >= 12, "two dozen snipers play more than one style, and each its own range", "%s, %d ranges" % [labels.keys(), ranges.size()])
	var b0 := GSBotBrain.new(100)
	var me0 := GSBotContact.make(100, Vector3.ZERO)
	me0.weapon_class = &"sniper"
	var _o0 := b0.think(me0, null, 0.0)
	var first := b0.style.range_k
	me0.alive = false
	var _d := b0.think(me0, null, 1.0)
	me0.alive = true
	var _r := b0.think(me0, null, 2.0)
	_check(not is_equal_approx(first, b0.style.range_k), "a new life plays it a little differently", "%.3f then %.3f" % [first, b0.style.range_k])

	# A camping sniper 30 m from a standing enemy, a pillar to its east (x > 1.5 hides it), and
	# waypoints for vantages.
	var s := GSBotSettings.new()
	var _cfg := s.set_style_config("", "sniper.roamer=0,sniper.aggressive=0")
	var brain := GSBotBrain.new(7, s)
	var me := GSBotContact.make(1, Vector3.ZERO)
	me.weapon_class = &"sniper"
	var enemy := GSBotContact.make(2, Vector3(0.0, 0.0, -30.0))
	var world := GSBotWorld.new()
	world.contacts_fn = func() -> Array: return [me, enemy]
	world.line_of_sight_fn = func(a: Vector3, b: Vector3) -> bool: return a.x <= 1.5 and b.x <= 1.5
	world.waypoints_fn = func() -> PackedVector3Array:
		return PackedVector3Array([Vector3(-12.0, 2.0, 0.0), Vector3(-6.0, 0.0, 12.0), Vector3(0.0, 0.0, -30.0), Vector3(-14.0, 0.0, -24.0), Vector3(1.0, 0.0, 6.0)])
	var states := {}
	_walk_fight(brain, me, world, 40.0, states)
	var entered := brain.style.entered
	_check(brain.style.label() == "sniper/camper", "the weights chose the camper", brain.style.label())
	_check(int(entered.get("hide", 0)) >= 2 and states.has(&"cover"), "the sniper ducks into cover after its peeks", "%s %s" % [entered, states.keys()])
	_check(int(entered.get("return", 0)) + int(entered.get("move", 0)) >= 2, "and comes back to peek or moves to another angle", str(entered))
	_check(states.get(&"fight", 0) > 0 and states.size() >= 3, "between fighting from its peek", str(states))

	# A shotgun rusher 20 m off closes in.
	var g := GSBotSettings.new()
	var _gcfg := g.set_style_config("", "shotgun.flanker=0,shotgun.ambusher=0")
	var rusher := GSBotBrain.new(9, g)
	var me2 := GSBotContact.make(1, Vector3.ZERO)
	me2.weapon_class = &"shotgun"
	var foe := GSBotContact.make(2, Vector3(0.0, 0.0, -20.0))
	var open := GSBotWorld.new()
	open.contacts_fn = func() -> Array: return [me2, foe]
	open.line_of_sight_fn = func(_a: Vector3, _b: Vector3) -> bool: return true
	var rstates := {}
	_walk_fight(rusher, me2, open, 3.0, rstates)
	_check(rstates.has(&"rush") and me2.position.distance_to(foe.position) < 12.0, "a shotgun rusher closes in", "%.1f m, %s" % [me2.position.distance_to(foe.position), rstates.keys()])

	# No class, and a class with bot_styles 0: the same intents as each other, tick for tick.
	var runs: Array = []
	for mode in 2:
		var ps := GSBotSettings.new()
		if mode == 1:
			var _sv := ps.set_value("styles", "0")
		var nb := GSBotBrain.new(11, ps)
		var sc := _scene(Vector3(3.0, 0.0, -18.0))
		var m: GSBotContact = sc[0]
		if mode == 1:
			m.weapon_class = &"sniper"
		var trace := PackedStringArray()
		for intent: GSBotIntent in _run_bot(nb, m, sc[2], 3.0):
			trace.append("%s %s %.4f %.4f %s %s" % [intent.state, intent.move, intent.yaw, intent.pitch, intent.fire, intent.crouch])
		runs.append(trace)
	_check(runs[0] == runs[1], "bot_styles 0 with a class plays exactly as no class at all")
	_done()


func _test_intent_table() -> void:
	_section("intent table: intents as packed columns, the command columns in script as GSBotIntent writes them")
	var a := GSBotIntent.new()
	a.yaw = 12.5
	a.move = Vector2(3.0, 4.0)
	a.fire = true
	a.walk = true
	a.state = &"fight"
	var b := GSBotIntent.new()
	b.move = Vector2(0.3, 0.0)
	b.jump = true
	b.use = true
	b.stranded = true
	var t := GSBotIntentTable.new()
	t.pack([a, null, b])
	_check(t.buttons == PackedInt32Array([GSBotIntentTable.FIRE | GSBotIntentTable.WALK, 0, GSBotIntentTable.JUMP | GSBotIntentTable.USE | GSBotIntentTable.STRANDED]), "the buttons pack one bit each", str(t.buttons))
	_check(t.state[1] == -1 and t.state_names[t.state[0]] == &"fight" and t.state_names[t.state[2]] == &"roam", "states index a name table; a missing row is -1")
	var move_map := PackedInt32Array([0, 2, 1, 8, 32, 0, 0, 0])
	var fire_map := PackedInt32Array([1, 0, 0, 0, 0, 0, 8, 0])
	t.finish(move_map, fire_map, false)
	_check(t.cmd_move[0] == Vector2(3.0, 4.0).limit_length(1.0) and t.cmd_move[2] == Vector2(0.3, 0.0), "the stick is limited to length 1", str(t.cmd_move))
	_check(t.move_buttons == PackedInt32Array([8, 0, 1]) and t.fire_buttons == PackedInt32Array([1, 0, 8]), "the command buttons follow the maps", "%s %s" % [t.move_buttons, t.fire_buttons])
	var n := GSBotIntentTable.new()
	n.pack([a, null, b])
	n.finish(move_map, fire_map)
	_check(n.digest() == t.digest(), "the native finish (%s) digests as the script one" % ("on" if GSBotIntentTable.native_available() else "absent, script both ways"))
	_done()


func _test_schedule_columns() -> void:
	_section("schedule columns: the bots that coast a tick and their views, from packed rows")
	var c := GSBotScheduleColumns.new()
	c.reset(4)
	c.set_row(0, 4, 10, Vector2(350.0, 5.0), Vector2(10.0, -5.0))
	c.set_row(1, 1, 10, Vector2.ZERO, Vector2.ZERO)
	c.set_row(2, 3, 11, Vector2(0.0, 0.0), Vector2(90.0, 30.0))
	c.set_row(3, 5, 10, Vector2(0.0, 0.0), Vector2(1.0, 1.0))
	c.clear_row(3)
	var got := c.gate(12, false)
	_check(got.size() == 6 and int(got[0]) == 0 and int(got[3]) == 2, "rows inside their think's ticks coast; every 1 and a blank row do not", str(got))
	_check(is_equal_approx(got[1], 365.0) and is_equal_approx(got[2], -2.5), "the view turns the short way, (step + 1) / every of it", str(got))
	_check(c.gate(14, false).size() == 0 and c.gate(10, false).size() == 0, "no row coasts on its think tick or once its ticks run out")
	var s := c.gate(12, false).duplicate()
	var n := c.gate(12)
	_check(n == s, "the native gate (%s) answers as the script one" % ("on" if GSBotScheduleColumns.native_available() else "absent, script both ways"), "%s %s" % [n, s])
	var sp := c.gate_split(12, PackedInt32Array([2]), false)
	_check(sp == PackedFloat64Array([1, 0, 365.0, -2.5, 1, 2, 3]), "the split gate: a skipped row thinks, the rest follow the coasting triples in order", str(sp))
	_check(_split_parity(), "the native split gate (%s) answers as the script one over seeded bot counts and ticks" % ("on" if GSBotScheduleColumns.split_available() else "absent, script both ways"))
	_done()


## Seeded random columns over several bot counts and 60 ticks each: the split gate, native and script, digests the
## same, its coasting triples are what [method GSBotScheduleColumns.gate] answers less the skipped rows, and every row
## lands on exactly one side.
func _split_parity() -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5eed
	var ok := true
	for bots: int in [0, 1, 7, 31, 64]:
		var c := GSBotScheduleColumns.new()
		c.reset(bots)
		for tick in range(100, 160):
			var skip := PackedInt32Array()
			for i in bots:
				if rng.randi_range(0, 3) > 0:
					c.set_row(i, rng.randi_range(0, 6), tick - rng.randi_range(0, 6), Vector2(rng.randf_range(-360.0, 360.0), rng.randf_range(-89.0, 89.0)), Vector2(rng.randf_range(-360.0, 360.0), rng.randf_range(-89.0, 89.0)))
				elif rng.randi_range(0, 1) == 0:
					c.clear_row(i)
				if rng.randi_range(0, 4) == 0:
					skip.append(i)
			var slow := c.gate_split(tick, skip, false).duplicate()
			var slow_count := c.coast_count
			var fast := c.gate_split(tick, skip)
			if fast != slow or c.coast_count != slow_count:
				_check(false, "native and script split gates agree", "bots %d tick %d: %s %s" % [bots, tick, fast, slow])
				ok = false
			var whole := c.gate(tick, false)
			var kept := PackedFloat64Array()
			for k in range(0, whole.size(), 3):
				if not skip.has(int(whole[k])):
					kept.append_array(whole.slice(k, k + 3))
			var seen := PackedInt32Array()
			seen.resize(bots)
			for k in slow_count:
				seen[int(slow[1 + k * 3])] += 1
			for k in range(1 + slow_count * 3, slow.size()):
				seen[int(slow[k])] += 1
			if slow.slice(1, 1 + slow_count * 3) != kept or seen.count(1) != bots:
				_check(false, "the split coasts what gate does less the skipped rows and covers every row once", "bots %d tick %d: %s" % [bots, tick, slow])
				ok = false
	return ok
