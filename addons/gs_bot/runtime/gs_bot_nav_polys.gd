extends "gs_bot_nav_rides.gd"

## [GSBotNav]'s polygon queries, the nearest point and the polygon underfoot, from a grid over the mesh: in GameSpice
## Sim when loaded, else in script. The base of gs_bot_nav_core.gd, split out for file size; nothing outside the nav
## names this script.

## The baked mesh, or null before [method bake].
var mesh: NavigationMesh = null

## Polygon indices bucketed by [constant GSBotNavGeometry.ISLAND_CELL] cell over their bounds, built the first time [method polygon_at] asks.
var _poly_grid: Dictionary[Vector2i, PackedInt32Array] = {}
var _poly_grid_for := Vector2i.ZERO
## Per polygon i: its padded bounds' low (2i) and high (2i + 1) corners, built with [member _poly_grid] (empty: no bounds reject).
var _poly_box := PackedVector3Array()
## [method snap] answers from the polygon grid when it can; false asks the navigation server every time.
var grid_snap: bool = true
## Whether [method polygon_at] and [method snap] may ask GameSpice Sim ([code]GSSimNavPoly[/code]) when its library
## is loaded; false keeps the script grid, which answers the same. Set it before the bake.
var native_queries: bool = true
## The native index answering in place of [member _poly_grid], which then stays empty; null: the script grid answers.
var _poly_index: Object = null

const POLY_CLASS := &"GSSimNavPoly"
## Overriding any of these keeps the queries on the script grid: the override may read [member _poly_grid].
const POLY_HOOKS: PackedStringArray = ["polygon_at", "snap_within_metre", "_grid_closest", "_poly_grid_ready", "_build_poly_grid"]


## [GSBotNav]'s script, which this file cannot name: it is one of its ancestors.
func _stock_script() -> Script:
	return null  # GSBotNav's.


## Whether the polygon queries go to the native index: switched on, in the library, and no subclass overrides one.
func _native_polys() -> bool:
	return native_queries and ClassDB.class_exists(POLY_CLASS) and not GSNativeHooks.overridden(self, _stock_script(), POLY_HOOKS, "the nav polygon queries")


## The whole mesh filed at once, or null when the library refuses it (an empty mesh, a corner past the vertices).
func _native_index(vertices: PackedVector3Array) -> Object:
	var polys := PackedInt32Array()
	var offsets := PackedInt32Array([0])
	for i in mesh.get_polygon_count():
		polys.append_array(mesh.get_polygon(i))
		var _filled := offsets.append(polys.size())
	_native_routes_build(vertices, polys, offsets)
	var index: Object = ClassDB.instantiate(POLY_CLASS)
	return index if index.begin(vertices, polys, offsets) and index.file(mesh.get_polygon_count()) else null


## The native path search over the same list, when there is one (gs_bot_nav_routes.gd).
func _native_routes_build(_vertices: PackedVector3Array, _polys: PackedInt32Array, _offsets: PackedInt32Array) -> void:
	pass


## Forgets the grid and the index, for a new mesh.
func _poly_drop() -> void:
	_poly_index = null
	_poly_grid.clear()
	_poly_box = PackedVector3Array()


## The nearest point on the mesh to [param at]: from the polygon grid's bucket when the mesh lies within a metre of it (the answer is the server's), else from [method NavigationServer3D.map_get_closest_point], which walks every polygon (5-6 ms on a 50k-polygon map).
## Reads the grid only once [GSBotNavPrep] or [method polygon_at] built it; never builds.
func snap(at: Vector3) -> Vector3:
	var near := snap_within_metre(at)
	if near != Vector3.INF:
		return near
	return NavigationServer3D.map_get_closest_point(_map, at)


## [method snap] for a caller that only wants the mesh within a metre of [param at]: [constant Vector3.INF] when
## the polygon grid is built and holds nothing that near (exact: the grid is padded by a metre), and the server's
## answer only when there is no grid to ask (or [member grid_snap] is off).
func snap_within_metre(at: Vector3) -> Vector3:
	if grid_snap and mesh != null and (_poly_index != null or not _poly_grid.is_empty()):
		var vertices := mesh.get_vertices()
		if _poly_grid_for == Vector2i(vertices.size(), mesh.get_polygon_count()):
			return _grid_closest(at, vertices)
	var near := NavigationServer3D.map_get_closest_point(_map, at)
	return near if near.distance_squared_to(at) < 1.0 else Vector3.INF


## The nearest point of the polygons in [param at]'s grid bucket when closer than a metre, else [constant Vector3.INF].
func _grid_closest(at: Vector3, vertices: PackedVector3Array) -> Vector3:
	if _poly_index != null:
		return _poly_index.closest(at)
	var bucket: Variant = _poly_grid.get(Vector2i(floori(at.x / GSBotNavGeometry.ISLAND_CELL), floori(at.z / GSBotNavGeometry.ISLAND_CELL)))
	if bucket == null:
		return Vector3.INF
	var best := Vector3.INF
	var best_d := 1.0
	var bounded := _poly_box.size() == 2 * mesh.get_polygon_count()
	for i: int in bucket:
		# the bounds are no further than any point of the polygon: bounds no nearer than the best can't win
		if bounded and (_poly_box[2 * i] - at).max(at - _poly_box[2 * i + 1]).max(Vector3.ZERO).length_squared() >= best_d:
			continue
		var polygon := mesh.get_polygon(i)
		var a := vertices[polygon[0]]
		for k in range(1, polygon.size() - 1):
			var on := GSBotNavGeometry.closest_on_triangle(at, a, vertices[polygon[k]], vertices[polygon[k + 1]])
			var d := on.distance_squared_to(at)
			if d < best_d:
				best_d = d
				best = on
	return best


## The index of the polygon under [param at] (within [param reach] metres up or down, and inside
## its outline seen from above), or -1. Uses a polygon grid built on first call, cheap
## enough per tick; the grid is padded by a metre, so keep [param reach] near that.
func polygon_at(at: Vector3, reach: float = 1.0) -> int:
	if mesh == null:
		return -1
	var vertices := mesh.get_vertices()
	_poly_grid_ready(vertices)
	if _poly_index != null:
		return _poly_index.polygon_at(at, reach)
	var best := -1
	var best_dy := INF
	var bucket: Variant = _poly_grid.get(Vector2i(floori(at.x / GSBotNavGeometry.ISLAND_CELL), floori(at.z / GSBotNavGeometry.ISLAND_CELL)))
	if bucket == null:
		return -1
	var bounded := _poly_box.size() == 2 * mesh.get_polygon_count()
	for i: int in bucket:
		if bounded:
			# height_in's answers lie within the padded bounds: a point outside them, or past reach up or down, misses
			var lo := _poly_box[2 * i]
			var hi := _poly_box[2 * i + 1]
			if at.x < lo.x or at.x > hi.x or at.z < lo.z or at.z > hi.z or at.y < lo.y - reach or at.y > hi.y + reach:
				continue
		var polygon := mesh.get_polygon(i)
		for k in range(1, polygon.size() - 1):
			var a := vertices[polygon[0]]
			var b := vertices[polygon[k]]
			var c := vertices[polygon[k + 1]]
			var height := GSBotNavGeometry.height_in(at, a, b, c)
			if is_nan(height):
				continue
			var dy := absf(at.y - height)
			if dy <= reach and dy < best_dy:
				best_dy = dy
				best = i
	return best


func _poly_grid_ready(vertices: PackedVector3Array) -> void:
	if (_poly_index == null and _poly_grid.is_empty()) or _poly_grid_for != Vector2i(vertices.size(), mesh.get_polygon_count()):
		_build_poly_grid(vertices)


func _build_poly_grid(vertices: PackedVector3Array) -> void:
	_poly_drop()
	_poly_grid_for = Vector2i(vertices.size(), mesh.get_polygon_count())
	if _native_polys():
		_poly_index = _native_index(vertices)
		if _poly_index != null:
			return
	var _sized := _poly_box.resize(2 * mesh.get_polygon_count())
	for i in range(mesh.get_polygon_count()):
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for index in mesh.get_polygon(i):
			lo = lo.min(vertices[index])
			hi = hi.max(vertices[index])
		var pad := GSBotNavGeometry.grid_polygon(_poly_grid, i, lo, hi)
		_poly_box[2 * i] = lo - pad
		_poly_box[2 * i + 1] = hi + pad
