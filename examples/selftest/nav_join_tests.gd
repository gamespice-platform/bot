extends "res://examples/selftest/nav_tests.gd"
## The join-prep section of the bot suite: the islands and sides per edge the join's searches read, built a slice at
## a time, against the one-go answers.

const NavPrep := preload("res://addons/gs_bot/runtime/gs_bot_nav_prep.gd")


## Steps a prep of [param nav]'s bake to the end with a one-microsecond deadline per call; returns the calls.
static func _prep_sliced(nav: GSBotNav) -> Array:
	var prep := NavPrep.new(nav.mesh, nav._generation)
	var calls := 1
	while not prep.step(nav, Time.get_ticks_usec() + 1) and calls < 100000:
		calls += 1
	return [prep, calls]


## Sides per corner slot, counted with string keys of centimetre vertices.
static func _uses_by_strings(mesh: NavigationMesh) -> PackedInt32Array:
	var vertices := mesh.get_vertices()
	var count := {}
	var keys: Array[String] = []
	for i in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(i)
		for k in polygon.size():
			var a := str(Vector3i((vertices[polygon[k]] * 100.0).round()))
			var b := str(Vector3i((vertices[polygon[(k + 1) % polygon.size()]] * 100.0).round()))
			var key := a + "|" + b if a < b else b + "|" + a
			count[key] = int(count.get(key, 0)) + 1
			keys.append(key)
	var uses := PackedInt32Array()
	for key in keys:
		uses.append(int(count[key]))
	return uses


## A path and a route cross a ride between two islands; the tick's count of searches says when an asker waits.
func _check_routes(nav: GSBotNav) -> void:
	nav.searches_per_tick = 1
	nav._search_tick = -1
	var before := nav.route_waits()
	nav._searches = 1
	nav._search_tick = Engine.get_physics_frames()
	_check(not before and (nav.route_waits() or nav._search_tick != Engine.get_physics_frames()),
		"searches_per_tick: an asker waits once the tick's searches are spent", "")
	nav.searches_per_tick = 0
	nav.add_ride(Vector3(4.0, 0.2, 0.0), Vector3(37.0, 0.2, 0.0), 7, 1.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var to := Vector3(40.0, 0.2, 0.0)
	var way: PackedVector3Array = nav.route(Vector3(0.0, 0.2, 0.0), to)["points"]
	_check(nav._route_search() != null and not way.is_empty() and way[way.size() - 1].distance_to(to) < 1.0,
		"routes: gs-sim's search is held and crosses a ride to another island", str(way))
	_check_keep_off(nav)


## A side kept off a strip of the first floor ends short of the far side of it; everybody else crosses.
func _check_keep_off(nav: GSBotNav) -> void:
	var from := Vector3(-3.0, 0.2, 0.0)
	var to := Vector3(3.0, 0.2, 0.0)
	var open := nav.route(from, to)
	nav.keep_off(2, [AABB(Vector3(-1.0, -1.0, -8.0), Vector3(2.0, 2.0, 16.0))] as Array[AABB])
	_check(nav.keeps_off(2) and not nav.keeps_off(3) and nav.route_as(from, to, 3) == open, "keep_off: the other side's route is as it was")
	var way := nav.route_as(from, to, 2)
	var points: PackedVector3Array = way["points"]
	_check(way.get("short", false) and not points.is_empty() and absf(points[points.size() - 1].x + 1.0) < 0.01, "keep_off: the side it hurts stops at the edge", str(way))
	nav.keep_off(2, [] as Array[AABB])
	_check(nav.route_as(from, to, 2) == open and not nav.keeps_off(2), "keep_off: nothing gives the ground back")


func _test_join_prep() -> void:
	_section("links: the join's islands and edge sides, sliced, are the one-go answers")
	var made := await _floors([Vector3.ZERO, Vector3(11.0, 0.0, 0.0), Vector3(0.0, -3.0, 10.0), Vector3(0.0, 0.0, -13.0),
			Vector3(40.0, 0.0, 0.0)], Vector3(10.0, 0.0, 10.0))
	var agent := {"radius": 0.35, "height": 1.0, "climb": 0.4}
	var nav := GSBotNav.new()
	var baked := nav.bake(made[0], agent, 0, [made[1]]).ok
	var ran: Array = _prep_sliced(nav)
	var prep: RefCounted = ran[0]
	var sliced_islands: Array[Dictionary] = nav._islands.duplicate(true)
	var sliced_of: PackedInt32Array = nav._island_of
	_check(baked and sliced_islands.size() >= 3 and int(ran[1]) > 3,
		"the floors are several islands, the prep took many calls", "%d islands, %d calls" % [sliced_islands.size(), ran[1]])
	nav._islands = []
	var whole_islands := nav.islands()
	_check(sliced_islands == whole_islands, "sliced islands: islands() in its order", "%d vs %d" % [sliced_islands.size(), whole_islands.size()])
	_check(sliced_of == nav._island_of, "sliced island_of: every polygon's island as islands() gives it", "%s vs %s" % [sliced_of, nav._island_of])
	_check(prep.get("uses") == _uses_by_strings(nav.mesh), "edge sides: the string-keyed count per corner", str(prep.get("uses")))
	await _check_routes(nav)
	# The budgeted join adds the very edges the unbudgeted one does.
	var whole := GSBotNav.new()
	var budgeted := GSBotNav.new()
	var _b := whole.bake(made[0], agent, 0, [made[1]]).ok and budgeted.bake(made[0], agent, 0, [made[1]]).ok
	var at_once := GSBotLinks.new().join(whole)
	var links := GSBotLinks.new()
	links.slice_usec = 1
	var calls := 1
	while not links.join_step(budgeted) and calls < 100000:
		calls += 1
	_check(calls > 3 and links.joined == at_once and budgeted.rides() == whole.rides(),
		"slice_usec: many calls, the same stats and edges as one join", "%d calls, %s vs %s" % [calls, links.joined, at_once])
	nav.clear()
	whole.clear()
	budgeted.clear()
	made[0].queue_free()
	_done()


func _test_joins_and_limits() -> void:
	await _test_join_sliced()
	await _test_edge_limit()
	await _test_long_route()
	await _test_hatch()


## A search at its limit still joins the islands it has not joined, wherever they lie in the mesh.
func _test_edge_limit() -> void:
	_section("links: an edge limit cuts repeats, never the only link between two islands")
	var floors: Array = []
	for n in 4:
		floors.append(Vector3(n * 40.0, 3.0, 0.0))
		floors.append(Vector3(n * 40.0 + 10.4, 0.0, 0.0))
	var made := await _floors(floors, Vector3(10.0, 0.0, 10.0))
	var nav := GSBotNav.new()
	var baked := nav.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var all := GSBotNav.new()
	var _all_baked := all.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var limited := nav.find_drops(GSBotLinks.DROP_ID, GSBotLinks.DROP_MIN, 24.0, 2.0, 1)
	var unlimited := all.find_drops(GSBotLinks.DROP_ID, GSBotLinks.DROP_MIN, 24.0, 2.0, 0)
	var joined := 0
	for n in 4:
		var way: PackedVector3Array = nav.route(floors[n * 2], floors[n * 2 + 1])["points"]
		if not way.is_empty() and way[way.size() - 1].distance_to(floors[n * 2 + 1]) < 1.0:
			joined += 1
	_check(baked.ok and joined == 4, "a limit of 1 leaves all 4 ledges a way down", "%d of 4 joined" % joined)
	_check(limited == 4 and unlimited > limited, "and drops only the repeats", "%d limited, %d unlimited" % [limited, unlimited])
	nav.clear()
	all.clear()
	made[0].queue_free()
	_done()


## A way longer than the engine's own search limit is found.
func _test_long_route() -> void:
	_section("routes: a way through more polygons than one search is capped at arrives")
	var count := GSBotNav.SEARCH_MAX + 500
	var nav := GSBotNav.new()
	var made := NavigationMesh.new()
	made.cell_size = GSBotNav.CELL
	made.cell_height = GSBotNav.CELL_HEIGHT
	var step := GSBotNav.CELL * 4.0
	var vertices := PackedVector3Array()
	for n in count + 1:
		vertices.append(Vector3(n * step, 0.0, 0.0))
		vertices.append(Vector3(n * step, 0.0, step))
	made.vertices = vertices
	for n in count:
		made.add_polygon(PackedInt32Array([n * 2, n * 2 + 2, n * 2 + 3, n * 2 + 1]))
	nav.mesh = made
	var taken := nav._take_in()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var from := Vector3(step * 0.5, 0.0, step * 0.5)
	var to := Vector3((count - 0.5) * step, 0.0, step * 0.5)
	var route: PackedVector3Array = nav.route(from, to)["points"]
	var path := nav.path(from, to)
	var short := INF if route.is_empty() or path.is_empty() else maxf(route[route.size() - 1].distance_to(to), path[path.size() - 1].distance_to(to))
	_check(taken.ok and nav.is_ready() and short < 0.5, "%d polygons: route and path arrive" % count, "%.1f m short" % short)
	nav.clear()
	_done()


func _test_nav_freed_body() -> void:
	_section("walking: a body freed before the bake is skipped, never a null result")
	var root := Node3D.new()
	add_child(root)
	var still := StaticBody3D.new()
	root.add_child(still)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(30.0, 0.2, 30.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.1, 0.0)
	still.add_child(shape)
	var gone := StaticBody3D.new()
	root.add_child(gone)
	gone.free()
	await get_tree().physics_frame
	var nav := GSBotNav.new()
	var landed: Array = []
	var started := nav.bake_in_background(root, {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [gone, still],
		func(res: GSResult) -> void: landed.append(res.ok))
	_check(started != null and started.ok, "a freed body among the bake's bodies is skipped, the bake starts")
	var frames := 0
	while landed.is_empty() and frames < 600:
		await get_tree().process_frame
		frames += 1
	_check(landed == [true], "and the bake over the remaining bodies lands", str(landed))
	nav.clear()
	root.queue_free()
	_done()


## A walled room over a floor, its only way out a hatch that stands shut when the links are searched.
func _test_hatch() -> void:
	_section("a floor hatch: linked through its shut door only once the search may look through it")
	var root := Node3D.new()
	add_child(root)
	var still := StaticBody3D.new()
	root.add_child(still)
	var parts: Array = [[Vector3(30.0, 0.2, 30.0), Vector3(0.0, -0.1, 0.0)]]
	for side: float in [-1.0, 1.0]:
		parts.append([Vector3(3.0, 0.2, 8.0), Vector3(2.5 * side, 2.9, 0.0)])
		parts.append([Vector3(2.0, 0.2, 3.0), Vector3(0.0, 2.9, 2.5 * side)])
		parts.append([Vector3(0.4, 3.0, 8.8), Vector3(4.2 * side, 4.3, 0.0)])
		parts.append([Vector3(8.8, 3.0, 0.4), Vector3(0.0, 4.3, 4.2 * side)])
	for part: Array in parts:
		_add_box(still, part[0], part[1])
	var hatch := StaticBody3D.new()
	root.add_child(hatch)
	_add_box(hatch, Vector3(2.0, 0.2, 2.0), Vector3(0.0, 2.9, 0.0))
	await get_tree().physics_frame
	for open: bool in [false, true]:
		var nav := GSBotNav.new()
		nav.bake(root, {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [still])
		if open:
			nav.see_through = [hatch.get_rid()]
		GSBotLinks.new().join(nav)
		_check(nav.joined(Vector3(2.5, 3.0, 0.0), Vector3(10.0, 0.0, 0.0)) == open, "the room is joined to the floor below: %s" % open)
		nav.clear()
	root.queue_free()
	_done()


## A slide mover that carries a body up joins its shaft's floor to the floor at its top; a thin one is a door and does not.
func _test_lifts() -> void:
	_section("lifts: the floor a lift leads up to is joined to its shaft")
	var made := await _floors([Vector3(-5.0, 0.0, 0.0), Vector3(5.0, 4.0, 0.0)], Vector3(10.0, 0.0, 10.0))
	var fake := FakeWorld.new()
	for wide: float in [1.0, 0.1]:
		var lift := FakeEntity.new()
		lift.mover = FakeLift.new()
		lift.hit_half = Vector3(wide, 0.1, 1.0)
		lift.hit_frame = Transform3D(Basis.IDENTITY, Vector3(-1.0, 0.0, 0.0))
		fake.io.entities.append(lift)
	var links := GSBotLinks.read(fake)
	_check(links.lifts.size() == 1, "read: the wide one is a lift, the thin one is not", str(links.describe()))
	var nav := GSBotNav.new()
	var baked := nav.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var stats := links.join(nav)
	var goal := Vector3(6.0, 4.0, 0.0)
	var route := nav.route(Vector3(-7.0, 0.0, 0.0), goal)
	var points: PackedVector3Array = route["points"]
	_check(baked.ok and int(stats.get("lifts", 0)) == 1 and (route["rides"] as PackedInt32Array).has(GSBotLinks.LIFT_ID)
		and points[points.size() - 1].distance_to(goal) < 0.8, "the route up goes by the lift", str(stats))
	_check(not GSBotLinks.jumped(GSBotLinks.LIFT_ID), "a lift is not jumped")
	nav.clear()
	made[0].queue_free()
	_done()


func _add_box(body: StaticBody3D, size: Vector3, at: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)
