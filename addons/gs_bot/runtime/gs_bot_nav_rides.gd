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

## Whether the links differ from those [method _links_landed] last handed on; the map may not hold them yet either.
var _links_changed := false

var _batching := false
var _batch_dirty := false
# A map update running on the navigation server's threads ([method release]), and the iteration it started from.
var _settling := false
var _settle_from: int = 0
var _settle_until_msec: int = 0
var _release_background := false
# The map's own iterations were left threaded: the update landed on the server's frame, where this end cannot tell
# whether another build is running, and turning threads off under a running build strands it for good.
var _threads_on := false

## Seconds [method settled] waits for a background update before answering true anyway, with a warning (bots then
## start on the map as the server has it). 0 waits forever.
var settle_give_up_sec: float = 60.0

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
	var before := NavigationServer3D.map_get_iteration_id(_map)
	# Threads on before the sync: a threaded build is collected only while they are, so one stranded by turning them
	# off mid-build (here or by the core's _live) is picked up instead of blocking every later build. The sync picks up
	# a finished build, or starts it if the server's slot was busy.
	NavigationServer3D.map_set_use_async_iterations(_map, true)
	NavigationServer3D.map_force_update(_map)
	var now := NavigationServer3D.map_get_iteration_id(_map)
	if now == before and now == _settle_from:
		if settle_give_up_sec <= 0.0 or Time.get_ticks_msec() < _settle_until_msec:
			return false
		GSLog.warn("gs.bot.nav", "map update never landed; going on without waiting", {"iteration": now})
	_settling = false
	_threads_on = now == before
	if not _threads_on:
		# The id moved in this sync, which collects a build only after the step that starts one: nothing is building now,
		# so threads go off safely, and whatever was dirtied while the update ran is built here.
		NavigationServer3D.map_set_use_async_iterations(_map, false)
		NavigationServer3D.map_force_update(_map)
	# However the update landed: without this the native path search never gets the links and stays unused for good.
	_links_landed()
	return true


## Called when the map holds every link made (gs_bot_nav_routes.gd takes them for the native path search).
func _links_landed() -> void:
	pass


## One map update, on this thread or (with [param background]) the server's; a background update still running is
## waited out first, so updates land in order and a synchronous caller sees its links on return.
func _sync_map(background: bool) -> void:
	if not _map.is_valid():
		return
	# Taken before a running update is waited out: that wait's last sync builds whatever is dirty, these links too,
	# and an id taken after it waits for a build nothing is left to start (60 s of bots in the spawn bubble).
	var from := NavigationServer3D.map_get_iteration_id(_map)
	while not settled():
		OS.delay_usec(200)
	if not background and not _threads_on:
		NavigationServer3D.map_force_update(_map)
		_links_landed()
		return
	_settle_from = from
	_settle_until_msec = Time.get_ticks_msec() + int(settle_give_up_sec * 1000.0)
	NavigationServer3D.map_set_use_async_iterations(_map, true)
	NavigationServer3D.map_force_update(_map)
	_settling = true
	if background:
		var _landed := settled()
		return
	# threads were left on: block until the update lands in a sync of ours, which turns them off
	while not settled():
		OS.delay_usec(200)


## The ride edges added, as `{"id", "from", "to", "cost"}`.
func rides() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ride in _rides:
		out.append({"id": ride["id"], "from": ride["from"], "to": ride["to"], "cost": ride["cost"]})
	return out


func clear_rides() -> void:
	_ride_graph = null
	var linked := _rides.any(func(ride: Dictionary) -> bool: return (ride["rid"] as RID).is_valid())
	_unlink_all()
	_rides.clear()
	if linked: # nothing unlinked leaves the map clean, and an update of a clean map never lands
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
	_links_changed = true


func _unlink_all() -> void:
	for ride in _rides:
		var rid: RID = ride["rid"]
		if rid.is_valid():
			_links_changed = true
			NavigationServer3D.free_rid(rid)
		ride["rid"] = RID()
	_ride_of_link.clear()
