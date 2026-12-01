extends RefCounted

## [GSBotNav]'s ride edges: the links a map gets for edges that are ridden, not walked, held or batched into one map
## update, on this thread or the navigation server's. The base of gs_bot_nav_core.gd, split out for file size;
## nothing outside the nav names this script.

var _map: RID = RID()

## Ride edges: `{"id", "from", "to", "cost", "rid"}`, linked into the map whenever it is baked.
var _rides: Array[Dictionary] = []
## Link RID -> ride id, for [method route].
var _ride_of_link: Dictionary = {}
## Island -> islands one ride edge reaches, for [method joined]; null until asked.
var _ride_graph: Variant = null

var _batching := false
var _batch_dirty := false
# A map update running on the navigation server's threads ([method release]), and the iteration it started from.
var _settling := false
var _settle_from: int = 0
var _release_background := false

## Set while a game steps a [method begin_edges] job over frames: [method is_ready] answers false, so no
## route is laid over a half-joined mesh, and bots start once it is cleared. [method clear] clears it.
var held := false:
	set(on):
		var was := held
		held = on
		# joined() snaps through closest() only when ready, so a graph cached while held is stale
		_ride_graph = null
		if was and not on:
			_link_pending(_release_background)


## Adds a one-way edge from [param from] to [param to] that is ridden, not walked (a surf ramp, a drop), under [param id]; [method route] crosses it when cheaper and says where. [param cost] scales its length. Kept across a re-bake; [method clear_rides] drops them.
## It is a navigation link because the bake leaves out faces steeper than the slope limit, so surf maps are islands.
func add_ride(from: Vector3, to: Vector3, id: int, cost: float = 1.0) -> void:
	var ride := {"id": id, "from": from, "to": to, "cost": cost, "rid": RID()}
	_rides.append(ride)
	_ride_graph = null
	# Held: the rides wait unlinked and go to the server together when the hold ends, as each link added
	# dirties the map and the server re-syncs all of it in the next physics step, a frame's worth of work per slice.
	if _map.is_valid() and not held:
		_link(ride)
		if _batching:
			_batch_dirty = true
		else:
			_sync_map(false)


## Holds back the server's map update until [method end_batch], for a run of [method add_ride] calls: each update costs time in the size of the whole map.
func begin_batch() -> void:
	_batching = true


func end_batch() -> void:
	_batching = false
	if _batch_dirty:
		_sync_map(false)
	_batch_dirty = false


## Ends [member held] and any [method begin_batch], links the rides they kept back and sends the map its one update:
## on this thread, or with [param background] on the navigation server's threads, the map's link sync costing time
## in links times polygons (a second on a big converted map). [method is_ready] answers false until [method settled].
func release(background: bool) -> void:
	_batching = false
	_release_background = background
	if held:
		held = false
	else:
		_link_pending(background)
	_release_background = false


## True once the map update [method release] started in the background has landed, at once with none. Ask from the
## main thread, once a frame: it swaps in a finished update and turns the map's own iterations back to synchronous.
func settled() -> bool:
	if not _settling:
		return true
	if not _map.is_valid():
		_settling = false
		return true
	if NavigationServer3D.map_get_iteration_id(_map) == _settle_from:
		# picks up the threaded build if it has finished (or starts it, if the server's slot was busy)
		NavigationServer3D.map_force_update(_map)
		if NavigationServer3D.map_get_iteration_id(_map) == _settle_from:
			return false
	_settling = false
	NavigationServer3D.map_set_use_async_iterations(_map, false)
	return true


## One map update, on this thread or (with [param background]) the server's; a background update still running is
## waited out first, so updates land in order and a synchronous caller sees its links on return.
func _sync_map(background: bool) -> void:
	if not _map.is_valid():
		return
	while not settled():
		OS.delay_usec(200)
	if not background:
		NavigationServer3D.map_force_update(_map)
		return
	_settle_from = NavigationServer3D.map_get_iteration_id(_map)
	NavigationServer3D.map_set_use_async_iterations(_map, true)
	NavigationServer3D.map_force_update(_map)
	_settling = true
	var _landed := settled()


## The ride edges added, as `{"id", "from", "to", "cost"}`.
func rides() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ride in _rides:
		out.append({"id": ride["id"], "from": ride["from"], "to": ride["to"], "cost": ride["cost"]})
	return out


func clear_rides() -> void:
	_ride_graph = null
	_unlink_all()
	_rides.clear()
	_sync_map(false)


## Sends the server the rides added while [member held] or batched, in one map update.
func _link_pending(background: bool) -> void:
	if not _map.is_valid():
		return
	var any := _batch_dirty
	for ride in _rides:
		if not (ride["rid"] as RID).is_valid():
			_link(ride)
			any = true
	_batch_dirty = false
	if any:
		_sync_map(background)


func _link(ride: Dictionary) -> void:
	var link := NavigationServer3D.link_create()
	NavigationServer3D.link_set_map(link, _map)
	NavigationServer3D.link_set_bidirectional(link, false)
	NavigationServer3D.link_set_start_position(link, ride["from"])
	NavigationServer3D.link_set_end_position(link, ride["to"])
	NavigationServer3D.link_set_travel_cost(link, float(ride["cost"]))
	ride["rid"] = link
	_ride_of_link[link] = int(ride["id"])


func _unlink_all() -> void:
	for ride in _rides:
		var rid: RID = ride["rid"]
		if rid.is_valid():
			NavigationServer3D.free_rid(rid)
		ride["rid"] = RID()
	_ride_of_link.clear()
