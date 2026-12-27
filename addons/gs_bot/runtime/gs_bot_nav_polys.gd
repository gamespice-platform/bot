extends "gs_bot_nav_rides.gd"

## [GSBotNav]'s polygon queries, the nearest point and the polygon underfoot, from GameSpice Sim's index over the
## mesh. The base of gs_bot_nav_core.gd, split out for file size; nothing outside the nav
## names this script.

## The baked mesh, or null before [method bake].
var mesh: NavigationMesh = null

## The counts of the mesh [member _poly_index] is of (vertices, polygons).
var _poly_grid_for := Vector2i(-1, -1)
## [method snap] answers from the polygon index when it can; false asks the navigation server every time.
var grid_snap: bool = true
## GameSpice Sim's index over the polygons ([code]GSSimNavPoly[/code]), or null: not built, an empty mesh, or no library.
var _poly_index: Object = null


## [GSBotNav]'s script, which this file cannot name: it is one of its ancestors.
func _stock_script() -> Script:
	return null  # GSBotNav's.


## This bake's islands and polygon index, a slice or (0) in one go ([GSBotNav]'s).
func _prep_step(_until_usec: int, _afresh: bool = false) -> bool:
	return true


## The native path search over the same list, when there is one (gs_bot_nav_routes.gd).
func _native_routes_build(_vertices: PackedVector3Array, _polys: PackedInt32Array, _offsets: PackedInt32Array) -> void:
	pass


## Forgets the grid and the index, for a new mesh.
func _poly_drop() -> void:
	_poly_index = null
	_poly_grid_for = Vector2i(-1, -1)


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
	if grid_snap and mesh != null and _poly_index != null:
		var vertices := mesh.get_vertices()
		if _poly_grid_for == Vector2i(vertices.size(), mesh.get_polygon_count()):
			return _poly_index.closest(at)
	var near := NavigationServer3D.map_get_closest_point(_map, at)
	return near if near.distance_squared_to(at) < 1.0 else Vector3.INF


## The index of the polygon under [param at] (within [param reach] metres up or down, and inside
## its outline seen from above), or -1. Uses a polygon grid built on first call, cheap
## enough per tick; the grid is padded by a metre, so keep [param reach] near that.
func polygon_at(at: Vector3, reach: float = 1.0) -> int:
	if mesh == null:
		return -1
	var vertices := mesh.get_vertices()
	_poly_grid_ready(vertices)
	return _poly_index.polygon_at(at, reach) if _poly_index != null else -1


func _poly_grid_ready(vertices: PackedVector3Array) -> void:
	if _poly_grid_for != Vector2i(vertices.size(), mesh.get_polygon_count()):
		_build_poly_grid(vertices)


func _build_poly_grid(_vertices: PackedVector3Array) -> void:
	_poly_drop()
	var _ready := _prep_step(0, true)
