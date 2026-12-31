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
	var job := {"kind": kind, "first_id": first_id, "generation": _generation, "added": 0, "done": not GSSimBotNavigation.live(self)}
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
		&"lifts":
			var rows := PackedVector3Array()
			for lift: Dictionary in options.get("lifts", []):
				rows.append_array(PackedVector3Array([lift["top"], lift["half"], Vector3.UP * float(lift["rise"])]))
			job["rows"] = rows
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
	var finished: bool = _step_edges(job, until_usec)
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


const GSBotNavPrep := preload("gs_bot_nav_prep.gd")
var _prep: GSBotNavPrep = null


func _stock_script() -> Script:
	return GSBotNav


## This bake's edge uses, islands and polygon grid, worked out from where the last call stopped ([param afresh]: from the start when they were done); true when all are.
func _prep_step(until_usec: int, afresh: bool = false) -> bool:
	if mesh == null:
		return true
	if _prep == null or (afresh and _prep.is_done()) or not _prep.is_of(mesh, _generation):
		_prep = GSBotNavPrep.new(mesh, _generation)
	return _prep.is_done() or _prep.step(self, until_usec)


func _preparing() -> bool:
	return _prep != null and not _prep.is_done() and _prep.is_of(mesh, _generation)


## The search itself, in GameSpice Sim: the slices' rays, the landings and the pairs of rims run whole there.
const NATIVE_EDGES := &"GSSimBotNavEdges"


## One slice of [param job]: the prep, then the search, whose new edges become rides here.
func _step_edges(job: Dictionary, until_usec: int) -> bool:
	if not job.has("search"):
		if not _prep_step(until_usec):
			return false
		if not ClassDB.class_exists(NATIVE_EDGES):
			return true
		var made: Object = ClassDB.instantiate(NATIVE_EDGES)
		made.over(_map, _poly_index, mesh.get_vertices(), _prep.polys, _prep.offsets, _prep.uses, _island_of)
		if job["kind"] == &"stitches":
			made.begin_stitches(job["max_gap"], job["max_rise"], mesh.cell_height, job["limit"])
		elif job["kind"] == &"lifts":
			made.begin_lifts(job["rows"])
		else:
			made.begin_falls(PackedFloat64Array(job["reaches"]), job["min_drop"], job["max_drop"], job["spacing"], job["other_island"], job["limit"])
		job["search"] = made
		if _past(until_usec):
			return false
	var search: Object = job["search"]
	var finished: bool = search.step(_space(), see_through, until_usec)
	var edges: PackedVector3Array = search.take()
	var id: int = int(job["first_id"]) + int(job["added"])
	for i in range(0, edges.size(), 2):
		add_ride(edges[i], edges[i + 1], id, job["cost"])
		id += 1
	job["added"] = id - int(job["first_id"])
	return finished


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


## Builds now everything [method joined], [method route] and [method path] would build on first ask (islands, polygon index, ride graph, synced flag), so worker threads can then ask at once without a lock. True when ready; false (ask under a lock) before the bake lands or while held.
## Call it on the main thread, again after any ride change ([method add_ride], [method clear_rides]).
func warm_queries() -> bool:
	if not is_ready():
		return false
	var _all := islands()
	_poly_grid_ready(mesh.get_vertices())
	var _graph := _rides_between_islands()
	return true
