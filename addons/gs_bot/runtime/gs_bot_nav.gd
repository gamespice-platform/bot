class_name GSBotNav
extends "gs_bot_nav_core.gd"

## Where a bot can walk: a navigation mesh baked from a map's static colliders, and paths across it.
##
## Optional: the brain walks straight at waypoints otherwise. Pass only bodies that never move (a door baked shut is a wall). It owns its navigation map, so [method clear] frees all of it, and [method random_point] draws from the caller's [GSRandomStream]. Usage: docs/design.md.

## The edge searches (drops, hops, stitches) are here; the bake, routes and islands are in gs_bot_nav_core.gd, split out for file size.

## Adds one-way drop edges from the mesh's open borders down to lower floor, id [param first_id] up, one per [param spacing] metres of rim, past [param limit] (0 = no limit) only where they join two islands no edge of this search joins yet; returns how many.
## A landing is the nearest mesh point below the rim, kept only when it lies under the probe and physics rays out and down hit nothing.
func find_drops(first_id: int, min_drop: float = 1.2, max_drop: float = 24.0, spacing: float = 4.0, limit: int = 400, cost: float = 2.0) -> int:
	return _run_edges(begin_edges(&"drops", first_id, {"min_drop": min_drop, "max_drop": max_drop, "spacing": spacing, "limit": limit, "cost": cost}))


## Adds one-way hop edges from the mesh's rims across a gap to another island's floor (at most 0.9 m higher, any
## depth lower), id [param first_id] up: a jump a body makes at the rim. [param max_gap] metres is what a
## standing run-up clears. The landing must be another island, or the edge only shortens a walk.
func find_hops(first_id: int, max_gap: float = 4.0, spacing: float = 1.5, limit: int = 800, cost: float = 3.0) -> int:
	return _run_edges(begin_edges(&"hops", first_id, {"max_gap": max_gap, "spacing": spacing, "limit": limit, "cost": cost}))


## Joins neighbouring islands where their rims come within [param max_gap] metres sideways: the lower rim climbs at most [param max_rise] to the higher, the higher drops to the lower, and a chest-high ray between them is clear.
## Defaults are a jump's reach: [param max_rise] 0.95 clears a 48-unit crate (0.914 m), and the gap allowed shrinks linearly to half of [param max_gap] at that rise, since the apex is spent climbing. The mesh rounds floors to its cell height, so a pair it puts up to one cell over the limit is measured on the floors themselves. A wider or higher pair is left unlinked (a bot wedges at a rim it cannot cross). Rims closer than 0.5 m sideways drop at any height. One pair of edges per pair of islands (the closest of its eight nearest candidates that a ray sees across), at most [param limit] edges; returns how many. Hops only look off rims of one island at a time along one heading, so small islands beside a main one stayed apart.
const STITCH_CANDIDATES := 8


func find_stitches(first_id: int, max_gap: float = 3.0, max_rise: float = 0.95, limit: int = 600, cost: float = 3.0) -> int:
	var job := begin_edges(&"stitches", first_id, {"max_gap": max_gap, "max_rise": max_rise, "limit": limit, "cost": cost})
	var _done := step_edges(job)
	return int(job["added"])


func _run_edges(job: Dictionary) -> int:
	begin_batch()
	var _done := step_edges(job)
	end_batch()
	return int(job["added"])


## [method find_drops], [method find_hops] or [method find_stitches] ([param kind] `&"drops"`, `&"hops"`,
## `&"stitches"`) as a job [method step_edges] works through a slice at a time, for a map whose search
## outlasts a frame, checking [param until_usec] per rim sample. [param options] are those methods' parameters by name; a `limit` of 0 is no limit, and past one the drops and hops still join islands not joined yet. Same edges, ids and count (`"added"`).
func begin_edges(kind: StringName, first_id: int, options: Dictionary = {}) -> Dictionary:
	var job := {"kind": kind, "first_id": first_id, "generation": _generation, "stage": 0, "i": 0, "added": 0, "done": not _live()}
	var limit_default: int = 400 if kind == &"drops" else (800 if kind == &"hops" else 600)
	job["limit"] = int(options.get("limit", limit_default))
	job["cost"] = float(options.get("cost", 2.0 if kind == &"drops" else 3.0))
	match kind:
		&"drops":
			job["reaches"] = [0.9, 1.6]
			job["min_drop"] = float(options.get("min_drop", 1.2))
			job["max_drop"] = float(options.get("max_drop", 24.0))
			job["spacing"] = float(options.get("spacing", 4.0))
			job["other_island"] = false
		&"hops":
			var reaches: Array = []
			var max_gap := float(options.get("max_gap", 4.0))
			var gap := 2.0
			while gap <= max_gap + 0.01:
				reaches.append(gap)
				gap += 0.75
			job["reaches"] = reaches
			job["min_drop"] = -0.9
			job["max_drop"] = 24.0
			job["spacing"] = float(options.get("spacing", 1.5))
			job["other_island"] = true
		&"stitches":
			job["max_gap"] = float(options.get("max_gap", 3.0))
			job["max_rise"] = float(options.get("max_rise", 0.95))
		_:
			job["done"] = true
	return job


## Works on [param job] until it is done (true) or [method Time.get_ticks_usec] reaches [param until_usec]
## (false; 0 runs it out). Edges it adds reach the server's map when it is done; a job outlived by
## [method clear] or a new bake stops where it was.
func step_edges(job: Dictionary, until_usec: int = 0) -> bool:
	if bool(job["done"]):
		return true
	if int(job["generation"]) != _generation:
		job["done"] = true
		return true
	var was := _batching
	_batching = true
	var finished: bool = _step_stitches(job, until_usec) if job["kind"] == &"stitches" else _step_edges(job, until_usec)
	_batching = was
	if finished:
		job["done"] = true
		if not was:
			if _batch_dirty and _map.is_valid():
				NavigationServer3D.map_force_update(_map)
			_batch_dirty = false
	return finished


static func _past(until_usec: int) -> bool:
	return until_usec > 0 and Time.get_ticks_usec() >= until_usec


## Whether the edge searches' mesh passes (islands, edge uses) may run in GameSpice Sim ([code]GSSimNavJoin[/code])
## when its library is loaded; false keeps the script, which answers the same.
var native_join: bool = true
const GSBotNavPrep := preload("gs_bot_nav_prep.gd")
var _prep: GSBotNavPrep = null


func _stock_script() -> Script:
	return GSBotNav


## This bake's edge uses, islands and polygon grid, worked out from where the last call stopped; true when all are.
func _prep_step(until_usec: int) -> bool:
	if mesh == null:
		return true
	if _prep == null or not _prep.is_of(mesh, _generation):
		_prep = GSBotNavPrep.new(mesh, _generation, native_join, _native_polys())
	return _prep.is_done() or _prep.step(self, until_usec)


func _preparing() -> bool:
	return _prep != null and not _prep.is_done() and _prep.is_of(mesh, _generation)


## The polygon sides on polygon [param polygon]'s edge from corner [param k]; 1 is an open border.
func _edge_uses(polygon: int, k: int) -> int:
	return _prep.uses[_prep.offsets[polygon] + k]


func _step_edges(job: Dictionary, until_usec: int) -> bool:
	if int(job["stage"]) < 2:
		# the islands, the polygon grid and the edge uses, a slice at a time
		if not _prep_step(until_usec):
			return false
		job["stage"] = 2
		job["seen"] = {}
		if _past(until_usec):
			return false
	var vertices := mesh.get_vertices()
	var count := mesh.get_polygon_count()
	var seen: Dictionary = job["seen"]
	var reaches: Array = job["reaches"]
	var min_drop: float = job["min_drop"]
	var max_drop: float = job["max_drop"]
	var spacing: float = job["spacing"]
	var limit: int = job["limit"]
	var cost: float = job["cost"]
	var other_island: bool = job["other_island"]
	var first_id: int = job["first_id"]
	var added: int = job["added"]
	var i: int = job["i"]
	# where the last slice stopped inside polygon i: the side, and the rim sample on it
	var k0: int = job.get("k", 0)
	var s0: int = job.get("s", 0)
	# one sample at least per call, so a deadline already past still moves the job on
	var fresh := true
	while i < count:
		var polygon := mesh.get_polygon(i)
		var centre := Vector3.ZERO
		for index in polygon:
			centre += vertices[index]
		centre /= float(polygon.size())
		for k in range(k0, polygon.size()):
			var pa := vertices[polygon[k]]
			var pb := vertices[polygon[(k + 1) % polygon.size()]]
			if _edge_uses(i, k) != 1:
				continue
			var along := pb - pa
			var out := Vector3(along.z, 0.0, -along.x).normalized()
			if out.dot(Vector3(pa.x - centre.x, 0.0, pa.z - centre.z)) < 0.0:
				out = -out
			var steps := maxi(1, int(along.length() / spacing))
			for s in range(s0 if k == k0 else 0, steps):
				# the deadline per rim sample, each a handful of rays: one long rim side can outlast a frame
				if not fresh and _past(until_usec):
					job["i"] = i
					job["k"] = k
					job["s"] = s
					job["added"] = added
					return false
				fresh = false
				var rim := pa + along * ((float(s) + 0.5) / float(steps))
				if _buried(rim):
					continue
				var found := _drop_landing(rim, out, min_drop, max_drop, reaches, island_at(rim) if other_island else -2)
				if found == Vector3.INF or _buried(found):
					continue
				var cell := Vector4i(roundi(rim.x / spacing), roundi(rim.y), roundi(found.x / spacing), roundi(found.z / spacing))
				# per pair of islands: two floors a metre apart under one rim must not shadow each other
				var pair := Vector2i(island_at(rim), island_at(found))
				var cell_key := [cell.x, cell.y / 3, cell.z, cell.w, pair.x, pair.y]
				if seen.has(cell_key):
					continue
				# Polygons come in mesh order, so stopping at the limit left the rest of a big map without a link:
				# past it, only an edge that joins two islands nothing joined yet.
				if limit > 0 and added >= limit and (pair.x == pair.y or pair.x < 0 or pair.y < 0 or seen.has(pair)):
					continue
				seen[cell_key] = true
				seen[pair] = true
				add_ride(rim, found, first_id + added, cost)
				added += 1
		k0 = 0
		s0 = 0
		i += 1
	job["i"] = i
	job["k"] = 0
	job["s"] = 0
	job["added"] = added
	return true


func _step_stitches(job: Dictionary, until_usec: int) -> bool:
	var max_gap: float = job["max_gap"]
	var max_rise: float = job["max_rise"]
	var vertices := mesh.get_vertices()
	if int(job["stage"]) < 2:
		if not _prep_step(until_usec):
			return false
		# fewer than two islands has nothing to join, whatever the rim holds
		if islands().size() < 2:
			return true
		job["stage"] = 2
		var grid: Dictionary[Vector2i, PackedInt32Array] = {}
		job["grid"] = grid
		job["rim_at"] = PackedVector3Array()
		job["rim_of"] = PackedInt32Array()
		job["i"] = 0
		if _past(until_usec):
			return false
	if int(job["stage"]) == 2:
		if not _stitch_rim(job, until_usec, vertices, max_gap):
			return false
		job["stage"] = 3
		var best_at: Dictionary[Vector2i, PackedVector3Array] = {}
		var best_score: Dictionary[Vector2i, PackedFloat64Array] = {}
		job["best"] = best_at
		job["best_score"] = best_score
		job["i"] = 0
		if _past(until_usec):
			return false
	if int(job["stage"]) == 3:
		if not _stitch_best(job, until_usec, max_gap, max_rise):
			return false
		job["stage"] = 4
		var best_pairs: Dictionary[Vector2i, PackedVector3Array] = job["best"]
		var keys: Array[Vector2i] = best_pairs.keys()
		job["pairs"] = keys
		job["i"] = 0
		job.erase("grid")
		job.erase("rim_at")
		job.erase("rim_of")
		job.erase("best_score")
		# one ray query for the whole stage, its ends set per candidate
		job["ray"] = PhysicsRayQueryParameters3D.new()
		job["ray"].exclude = see_through
		if _past(until_usec):
			return false
	# the world's space once per slice, here rather than in the stage's loop
	var space := _space()
	var pairs: Array[Vector2i] = job["pairs"]
	var reached := _stitch_links(job["best"], pairs, space, job["ray"], int(job["i"]), int(job["added"]),
			int(job["first_id"]), int(job["limit"]), float(job["cost"]), max_rise, until_usec)
	job["i"] = reached.x
	job["added"] = reached.y
	return reached.x >= pairs.size()


## Stage 4 of [method _step_stitches]: one ride per island pair (two when the rise allows), through the closest pair that sees across ([param space] null sees across everything), from pair [param from] with [param added] rides so far. Returns the next pair and the rides added; the next pair is [code]pairs.size()[/code] when every pair is done or [param limit] is reached.
func _stitch_links(best_of: Dictionary[Vector2i, PackedVector3Array], pairs: Array[Vector2i], space: PhysicsDirectSpaceState3D,
		ray: PhysicsRayQueryParameters3D, from: int, added: int, first_id: int, limit: int, cost: float, max_rise: float, until_usec: int) -> Vector2i:
	var chest := Vector3(0.0, 0.9, 0.0)
	var rounded := max_rise + mesh.cell_height + 0.01
	var n := from
	while n < pairs.size():
		var pair: Vector2i = pairs[n]
		n += 1
		# the closest pair may lie through a wall (a doorway's jamb); the next closest that sees across is the link
		var v := Vector3.INF
		var w := Vector3.INF
		var candidates := best_of[pair]
		for c in range(0, candidates.size(), 2):
			if space != null:
				ray.from = candidates[c] + chest
				ray.to = candidates[c + 1] + chest
			if space == null or space.intersect_ray(ray).is_empty():
				v = candidates[c]
				w = candidates[c + 1]
				break
		if v != Vector3.INF and not _buried(v) and not _buried(w):
			var low := v if v.y <= w.y else w
			var high := w if v.y <= w.y else v
			add_ride(high, low, first_id + added, cost)
			added += 1
			var rise := high.y - low.y
			if rise > max_rise and rise <= rounded and space != null:
				# the solid floors' own heights, which the bake rounds to its cell height
				ray.from = high + Vector3(0.0, 0.5, 0.0)
				ray.to = high - Vector3(0.0, 0.5, 0.0)
				var top := space.intersect_ray(ray)
				ray.from = low + Vector3(0.0, 0.5, 0.0)
				ray.to = low - Vector3(0.0, 0.5, 0.0)
				var foot := space.intersect_ray(ray)
				if not top.is_empty() and not foot.is_empty():
					rise = (top["position"] as Vector3).y - (foot["position"] as Vector3).y
			if rise <= max_rise:
				add_ride(low, high, first_id + added, cost)
				added += 1
			if limit > 0 and added >= limit:
				return Vector2i(pairs.size(), added)
		if _past(until_usec):
			break
	return Vector2i(n, added)


## Stage 2 of [method _step_stitches]: the open-border points of every polygon, gridded by [param max_gap]. True when every polygon is seen.
func _stitch_rim(job: Dictionary, until_usec: int, vertices: PackedVector3Array, max_gap: float) -> bool:
	var grid: Dictionary[Vector2i, PackedInt32Array] = job["grid"]
	var rim_at: PackedVector3Array = job["rim_at"]
	var rim_of: PackedInt32Array = job["rim_of"]
	var count := mesh.get_polygon_count()
	var i: int = job["i"]
	while i < count:
		var polygon := mesh.get_polygon(i)
		var owner := _island_of[i] if i < _island_of.size() else -1
		for k in polygon.size():
			var pa := vertices[polygon[k]]
			var pb := vertices[polygon[(k + 1) % polygon.size()]]
			if _edge_uses(i, k) != 1:
				continue
			# two points per rim edge, so a long wall of mesh still has candidates along it
			for p: Vector3 in [pa, pa.lerp(pb, 0.5)]:
				var cell := Vector2i(floori(p.x / max_gap), floori(p.z / max_gap))
				var in_cell: PackedInt32Array = grid.get(cell, PackedInt32Array())
				var _grew := in_cell.append(rim_at.size())
				grid[cell] = in_cell
				var _at := rim_at.append(p)
				var _of := rim_of.append(owner)
		i += 1
		if i % 64 == 0 and _past(until_usec):
			break
	# packed arrays are values: the job keeps what this stage added
	job["rim_at"] = rim_at
	job["rim_of"] = rim_of
	job["i"] = i
	return i >= count


## Stage 3 of [method _step_stitches]: the closest candidate pairs of rim points per pair of islands. True when every rim point is seen.
func _stitch_best(job: Dictionary, until_usec: int, max_gap: float, max_rise: float) -> bool:
	var grid: Dictionary[Vector2i, PackedInt32Array] = job["grid"]
	var rim_at: PackedVector3Array = job["rim_at"]
	var rim_of: PackedInt32Array = job["rim_of"]
	var best_at: Dictionary[Vector2i, PackedVector3Array] = job["best"]
	var best_score: Dictionary[Vector2i, PackedFloat64Array] = job["best_score"]
	var none := PackedInt32Array()
	# a pair the mesh rounded up over the limit is measured in _stitch_links
	var top_rise := max_rise + mesh.cell_height + 0.01
	var i: int = job["i"]
	while i < rim_at.size():
		var v := rim_at[i]
		var a := rim_of[i]
		var cv := Vector2i(floori(v.x / max_gap), floori(v.z / max_gap))
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var near: PackedInt32Array = grid.get(Vector2i(cv.x + dx, cv.y + dz), none)
				for j in near:
					var w := rim_at[j]
					var b := rim_of[j]
					if b == a or a < 0 or b < 0 or a > b:
						continue
					var flat := Vector2(v.x - w.x, v.z - w.z).length()
					var dy := absf(v.y - w.y)
					if flat > max_gap * (1.0 - 0.5 * minf(dy / max_rise, 1.0)) or dy > 24.0 or (dy > top_rise and flat > 0.5):
						continue
					var score := flat + dy
					var pair := Vector2i(a, b)
					# the closest STITCH_CANDIDATES, nearest first: (v, w) at 2k, 2k + 1, score at k
					var scores: PackedFloat64Array = best_score.get(pair, PackedFloat64Array())
					var at: PackedVector3Array = best_at.get(pair, PackedVector3Array())
					var k := scores.bsearch(score, false)
					if k >= STITCH_CANDIDATES:
						continue
					var _s := scores.insert(k, score)
					var _v := at.insert(2 * k, w)
					var _w := at.insert(2 * k, v)
					if scores.size() > STITCH_CANDIDATES:
						var _sr := scores.resize(STITCH_CANDIDATES)
						var _ar := at.resize(2 * STITCH_CANDIDATES)
					best_score[pair] = scores
					best_at[pair] = at
		i += 1
		if i % 64 == 0 and _past(until_usec):
			break
	job["i"] = i
	return i >= rim_at.size()


## Whether a point a little above [param feet] lies inside a solid body: a scrap of mesh a bake leaves inside a wall's footprint, which no body stands on or reaches.
func _buried(feet: Vector3) -> bool:
	var space := _space()
	if space == null:
		return false
	var query := PhysicsPointQueryParameters3D.new()
	query.position = feet + Vector3(0.0, 0.5, 0.0)
	query.exclude = see_through
	return not space.intersect_point(query, 1).is_empty()


func _clear_fall(rim: Vector3, column: Vector3, landing: Vector3) -> bool:
	var space := _space()
	if space == null:
		return true
	var up := Vector3(0.0, 1.0, 0.0)
	for leg in [[rim + up, column + up], [column + up, landing + up * 0.6], [rim + up * 0.3, column + up * 0.3]]:
		var query := PhysicsRayQueryParameters3D.create(leg[0], leg[1])
		query.exclude = see_through
		if not space.intersect_ray(query).is_empty():
			return false
	return true


func _drop_landing(rim: Vector3, out: Vector3, min_drop: float, max_drop: float, reaches: Array, not_island: int = -2) -> Vector3:
	var space := _space()
	# one query object for every ray of this call: from/to are rewritten per ray instead of a new object each
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new() if space != null else null
	if ray != null:
		ray.exclude = see_through
	var lift := Vector3(0.0, 1.0, 0.0)
	var chest := Vector3(0.0, 0.5, 0.0)
	var below := Vector3(0.0, -max_drop - 1.0, 0.0)
	var rim_up := rim + lift
	for reach: float in reaches:
		var column: Vector3 = rim + out * reach
		if space != null:
			# the ground under the column, however much mesh lies nearer than it
			var column_up := column + lift
			ray.from = rim_up
			ray.to = column_up
			if not space.intersect_ray(ray).is_empty():
				continue
			ray.from = column_up
			ray.to = column_up + below
			var hit := space.intersect_ray(ray)
			if hit.is_empty():
				continue
			var ground: Vector3 = hit["position"]
			# the landing test below wants the mesh within 0.6 m across and 0.8 m up or down, so within a metre: a grid
			# with nothing that near is an exact miss, without the server's pass over every polygon
			var spot := snap_within_metre(ground)
			if spot == Vector3.INF:
				continue
			# the nearest mesh can lie behind a wall the column stopped short of
			ray.from = ground + chest
			ray.to = spot + chest
			if not space.intersect_ray(ray).is_empty():
				continue
			var fall := rim.y - spot.y
			if fall >= min_drop and fall <= max_drop and Vector2(spot.x - ground.x, spot.z - ground.z).length() < 0.6 \
					and absf(spot.y - ground.y) < 0.8 and (not_island == -2 or island_at(spot) != not_island):
				return spot
			continue
		for depth in [min_drop + 0.3, 3.0, 6.0, 10.0, 16.0, 24.0]:
			if depth > max_drop:
				break
			var probe := column + Vector3(0.0, -depth, 0.0)
			var near := snap(probe)
			if rim.y - near.y >= min_drop and rim.y - near.y <= max_drop \
					and Vector2(near.x - column.x, near.z - column.z).length() < 0.6 and _clear_fall(rim, column, near):
				return near
	return Vector3.INF


## [param count] places spread over the mesh's largest island: farthest-point picks from random
## candidates, so rooms and corridors a spawn list never names get a waypoint. Empty when unbaked.
func spread_points(count: int, stream: GSRandomStream, min_gap: float = 6.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	if not is_baked() or count <= 0:
		return out
	var main := islands()
	var candidates: Array[Vector3] = []
	for _i in range(count * 8):
		var at := random_point(stream)
		if main.is_empty() or island_at(at, 0.6) == 0:
			candidates.append(at)
	if candidates.is_empty():
		return out
	var gaps: Array[float] = []
	gaps.resize(candidates.size())
	gaps.fill(INF)
	var next := 0
	while out.size() < count:
		var chosen := candidates[next]
		out.append(chosen)
		var far := -1.0
		for i in range(candidates.size()):
			gaps[i] = minf(gaps[i], candidates[i].distance_to(chosen))
			if gaps[i] > far:
				far = gaps[i]
				next = i
		if far < min_gap:
			break
	return out


## Builds now everything [method joined], [method route] and [method path] would build on first ask (islands, triangle grids, polygon grid, ride graph, synced flag), so worker threads can then ask at once without a lock. True when ready; false (ask under a lock) before the bake lands or while held.
## Call it on the main thread, again after any ride change ([method add_ride], [method clear_rides]).
func warm_queries() -> bool:
	if not is_ready():
		return false
	for island in islands():
		if not island.has("grid"):
			island["grid"] = GSBotNavGeometry.grid(mesh, island)
	_poly_grid_ready(mesh.get_vertices())
	var _graph := _rides_between_islands()
	return true
