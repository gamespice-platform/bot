extends "res://examples/selftest/nav_tests.gd"
## The join-prep section of the bot suite (API level 38): the islands, polygon grid and sides per edge
## the join's searches read, built a slice at a time, natively or not, against the one-go builders.

const NavPrep := preload("res://addons/gs_bot/runtime/gs_bot_nav_prep.gd")


## Steps a prep of [param nav]'s bake to the end with a one-microsecond deadline per call; returns the calls.
static func _prep_sliced(nav: GSBotNav, native: bool) -> Array:
	var prep := NavPrep.new(nav.mesh, nav._generation, native)
	var calls := 1
	while not prep.step(nav, Time.get_ticks_usec() + 1) and calls < 100000:
		calls += 1
	return [prep, calls]


## Sides per corner slot the way the join counted them before (string keys of centimetre vertices).
static func _uses_by_strings(mesh: NavigationMesh) -> PackedInt32Array:
	var vertices := mesh.get_vertices()
	var count := {}
	var keys: Array[String] = []
	for i in mesh.get_polygon_count():
		var polygon := mesh.get_polygon(i)
		for k in polygon.size():
			var a := str(GSBotNavGeometry.vertex_key(vertices[polygon[k]]))
			var b := str(GSBotNavGeometry.vertex_key(vertices[polygon[(k + 1) % polygon.size()]]))
			var key := a + "|" + b if a < b else b + "|" + a
			count[key] = int(count.get(key, 0)) + 1
			keys.append(key)
	var uses := PackedInt32Array()
	for key in keys:
		uses.append(int(count[key]))
	return uses


## A lattice of points on, beside, above and below [param nav]'s floors, and points on their very edges.
static func _query_points(nav: GSBotNav) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for x in range(-8, 50):
		for z in range(-20, 18):
			for y: float in [-4.0, -3.02, -2.5, -0.9, -0.3, 0.0, 0.31, 0.95, 1.4]:
				points.append(Vector3(x * 0.97 + 0.013, y, z * 0.93 - 0.021))
	var vertices := nav.mesh.get_vertices()
	for i in nav.mesh.get_polygon_count():
		for index in nav.mesh.get_polygon(i):
			points.append(vertices[index])
			points.append(vertices[index] + Vector3(0.002, 0.5, -0.002))
	return points


static func _query_answers(nav: GSBotNav, points: Array[Vector3]) -> Array:
	var out: Array = []
	for at in points:
		out.append([nav.polygon_at(at, 1.0), nav.polygon_at(at, 0.25), nav.snap_within_metre(at)])
	return out


class OwnQueries extends GSBotNav:
	func polygon_at(at: Vector3, reach: float = 1.0) -> int:
		return super(at, reach)


## The native index, filed by the prep in slices or in one go, answers as the script grid does; a subclass with its
## own query stays on the script grid.
func _check_native_queries(nav: GSBotNav) -> void:
	if not ClassDB.class_exists(GSBotNav.POLY_CLASS):
		_check(true, "native queries: GSSimNavPoly not loaded here (gs-sim's selftest compares it)", "")
		_check(true, "native queries: an override has nothing to keep off here", "")
		return
	nav.native_queries = false
	nav._build_poly_grid(nav.mesh.get_vertices())
	var points := _query_points(nav)
	var script := _query_answers(nav, points)
	var on_script := nav._poly_index == null and not nav._poly_grid.is_empty()
	nav.native_queries = true
	nav._build_poly_grid(nav.mesh.get_vertices())
	var whole := nav._poly_index != null and nav._poly_grid.is_empty() and _query_answers(nav, points) == script
	nav._poly_drop()
	var prep := NavPrep.new(nav.mesh, nav._generation, false, true)
	while not prep.step(nav, Time.get_ticks_usec() + 1):
		pass
	var sliced := nav._poly_index != null and nav._poly_grid.is_empty() and _query_answers(nav, points) == script
	_check(on_script and whole and sliced, "native queries: the script grid's polygon and nearest point, filed whole or in slices",
		"script %s, whole %s, sliced %s over %d points" % [on_script, whole, sliced, points.size()])
	var own := OwnQueries.new()
	own.mesh = nav.mesh
	own._build_poly_grid(nav.mesh.get_vertices())
	_check(own._poly_index == null and not own._poly_grid.is_empty(), "native queries: a subclass with its own polygon_at stays on script", "")


## polygon_at and snap_within_metre answer the same with the grid's bounds reject as testing every polygon of the
## bucket: over a lattice of points on, beside, above and below the floors, and points on their very edges.
func _check_bounds_reject(nav: GSBotNav) -> void:
	var points := _query_points(nav)
	var box := nav._poly_box
	var bounded := _query_answers(nav, points)
	nav._poly_box = PackedVector3Array()
	var differ := 0
	var hits := 0
	var first := ""
	for k in points.size():
		var at := points[k]
		var plain := [nav.polygon_at(at, 1.0), nav.polygon_at(at, 0.25), nav.snap_within_metre(at)]
		if plain[0] >= 0:
			hits += 1
		if plain != bounded[k]:
			differ += 1
			if first.is_empty():
				first = "%s: %s vs %s" % [at, bounded[k], plain]
	nav._poly_box = box
	_check(differ == 0 and hits > 100, "bounds reject: polygon_at and snap_within_metre answer as without it",
		"%d of %d points differ (%d on the mesh) %s" % [differ, points.size(), hits, first])


## GSSimNavRoute's corners and rides are the navigation server's, islands joined by a ride included; a subclass that
## links its own map stays on the server; the tick's count of searches says when an asker waits.
func _check_native_routes(nav: GSBotNav) -> void:
	nav.searches_per_tick = 1
	nav._search_tick = -1
	var before := nav.route_waits()
	nav._count_search()
	_check(not before and (nav.route_waits() or nav._search_tick != Engine.get_physics_frames()),
		"searches_per_tick: an asker waits once the tick's searches are spent", "")
	nav.searches_per_tick = 0
	if not ClassDB.class_exists(GSBotNav.ROUTE_CLASS):
		_check(true, "native routes: GSSimNavRoute not loaded here (gs-sim's selftest covers it)", "")
		return
	nav.add_ride(Vector3(4.0, 0.2, 0.0), Vector3(37.0, 0.2, 0.0), 7, 1.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var held := nav._route_search() != null
	var points := _query_points(nav)
	var differ := 0
	var asked := 0
	var first := ""
	for k in range(0, points.size(), 7):
		var from := points[k]
		var to := points[(k * 31 + 11) % points.size()]
		nav.native_routes = true
		var native := [nav.path(from, to), nav.route(from, to)]
		nav.native_routes = false
		var server := [nav.path(from, to), nav.route(from, to)]
		asked += 1
		if native != server:
			differ += 1
			if first.is_empty():
				first = "%s -> %s: %s vs %s" % [from, to, native, server]
	nav.native_routes = true
	_check(held and asked > 20 and differ == 0, "native routes: the navigation server's paths and rides",
		"held %s, %d of %d differ %s" % [held, differ, asked, first])
	_check_keep_off(nav)


## A side kept off a strip of the first floor ends short of the far side of it; everybody else crosses.
func _check_keep_off(nav: GSBotNav) -> void:
	var from := Vector3(-3.0, 0.2, 0.0)
	var to := Vector3(3.0, 0.2, 0.0)
	var open := nav.route(from, to)
	nav.keep_off(2, [AABB(Vector3(-1.0, -1.0, -8.0), Vector3(2.0, 2.0, 16.0))] as Array[AABB])
	_check(nav.keeps_off(2) and not nav.keeps_off(3) and nav.route_as(from, to, 3) == open, "keep_off: the other side's route is as it was")
	if not nav._route_search().has_method(&"route_for"):
		_check(nav.route_as(from, to, 2) == open, "keep_off: a gs_sim without it routes as before")
		nav.keep_off(2, [] as Array[AABB])
		_check(not nav.keeps_off(2), "keep_off: nothing gives the ground back")
		return
	var way := nav.route_as(from, to, 2)
	var points: PackedVector3Array = way["points"]
	_check(way.get("short", false) and not points.is_empty() and absf(points[points.size() - 1].x + 1.0) < 0.01, "keep_off: the side it hurts stops at the edge", str(way))
	nav.keep_off(2, [] as Array[AABB])
	_check(nav.route_as(from, to, 2) == open and not nav.keeps_off(2), "keep_off: nothing gives the ground back")


func _test_join_prep() -> void:
	_section("links: the join's islands, grid and edge sides, sliced and native, are the one-go builders' to the bit")
	var made := await _floors([Vector3.ZERO, Vector3(11.0, 0.0, 0.0), Vector3(0.0, -3.0, 10.0), Vector3(0.0, 0.0, -13.0),
			Vector3(40.0, 0.0, 0.0)], Vector3(10.0, 0.0, 10.0))
	var agent := {"radius": 0.35, "height": 1.0, "climb": 0.4}
	var nav := GSBotNav.new()
	nav.native_queries = false
	var baked := nav.bake(made[0], agent, 0, [made[1]]).ok
	var ran: Array = _prep_sliced(nav, false)
	var prep: RefCounted = ran[0]
	var sliced_islands: Array[Dictionary] = nav._islands.duplicate(true)
	var sliced_of: PackedInt32Array = nav._island_of
	var sliced_grid: Dictionary = nav._poly_grid.duplicate(true)
	var sliced_box: PackedVector3Array = nav._poly_box
	var whole_islands := GSBotNavGeometry.islands(nav.mesh)
	_check(baked and whole_islands.size() >= 3 and int(ran[1]) > 3 and not prep.get("ran_native"),
		"the floors are several islands, the script prep took many calls", "%d islands, %d calls" % [whole_islands.size(), ran[1]])
	_check(sliced_islands == whole_islands, "sliced islands: GSBotNavGeometry.islands' dictionaries in its order",
		"%s vs %s" % [sliced_islands.map(func(d: Dictionary) -> float: return d["area"]), whole_islands.map(func(d: Dictionary) -> float: return d["area"])])
	nav._islands = []
	var _again := nav.islands()
	_check(sliced_of == nav._island_of, "sliced island_of: every polygon's island as islands() gives it", "%s vs %s" % [sliced_of, nav._island_of])
	nav._build_poly_grid(nav.mesh.get_vertices())
	_check(sliced_grid == nav._poly_grid, "sliced grid: the one-go polygon grid", "%d vs %d cells" % [sliced_grid.size(), nav._poly_grid.size()])
	_check(sliced_box == nav._poly_box and sliced_box.size() == 2 * nav.mesh.get_polygon_count(),
		"sliced bounds: the one-go polygon bounds", "%d vs %d" % [sliced_box.size(), nav._poly_box.size()])
	_check_bounds_reject(nav)
	_check(prep.get("uses") == _uses_by_strings(nav.mesh), "script edge sides: the string-keyed count per corner", str(prep.get("uses")))
	if ClassDB.class_exists(NavPrep.NATIVE_CLASS):
		var native_ran: Array = _prep_sliced(nav, true)
		var native: RefCounted = native_ran[0]
		_check(native.get("ran_native") and native.get("uses") == prep.get("uses") and native.get("roots") == prep.get("roots")
			and nav._islands == whole_islands, "native: the script's edge sides, roots and islands", "%s vs %s" % [native.get("roots"), prep.get("roots")])
	else:
		_check(true, "native: GSSimNavJoin not loaded here (gs-sim's selftest and the games compare it)", "")
	_check_native_queries(nav)
	await _check_native_routes(nav)
	# The budgeted join and the script-only join add the very edges the unbudgeted native-or-not join does.
	var whole := GSBotNav.new()
	var budgeted := GSBotNav.new()
	var _b := whole.bake(made[0], agent, 0, [made[1]]).ok and budgeted.bake(made[0], agent, 0, [made[1]]).ok
	var at_once := GSBotLinks.new().join(whole)
	budgeted.native_join = false
	budgeted.native_queries = false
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


## A way longer than the engine's own search limit is found, on the native search and on the navigation server.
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
	for native: bool in [true, false]:
		nav.native_routes = native
		var route: PackedVector3Array = nav.route(from, to)["points"]
		var path := nav.path(from, to)
		var short := INF if route.is_empty() or path.is_empty() else maxf(route[route.size() - 1].distance_to(to), path[path.size() - 1].distance_to(to))
		_check(taken.ok and nav.is_ready() and short < 0.5, "%d polygons, native search %s: route and path arrive" % [count, native], "%.1f m short" % short)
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


func _add_box(body: StaticBody3D, size: Vector3, at: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)
