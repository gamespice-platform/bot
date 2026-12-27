extends "gs_bot_nav_polys.gd"

## [GSBotNav]'s path search in GameSpice Sim ([code]GSSimNavRoute[/code]): the baked polygons and the linked ride edges,
## searched without the navigation server, which stays the fallback. And the count a game holds its searches to per
## tick. The base of gs_bot_nav_core.gd, split out for file size; nothing outside the nav names this script.

const ROUTE_CLASS := &"GSSimNavRoute"
## Overriding any of these keeps the search on the navigation server: the override may link or build another map.
const ROUTE_HOOKS: PackedStringArray = ["_link", "_unlink_all", "_sync_map", "_take_in", "_native_routes_build", "closest", "snap", "joined", "islands", "island_at"]

## Whether [method GSBotNav.path] and [method GSBotNav.route] may ask GameSpice Sim when its library is loaded; false
## asks the navigation server every time.
## Only a nav baked with it on has the native search.
var native_routes: bool = true
## Path searches a physics tick has room for before [method route_waits] answers true; 0 is no limit. Only the asker
## heeds it: [method GSBotNav.path] and [method GSBotNav.route] always answer.
var searches_per_tick: int = 0

## The native search over this mesh, or null: the navigation server answers.
var _routes: Object = null
# The ground a side keeps off: side -> Array[AABB] of where its feet may not be.
var _kept := {}
var _searches: int = 0
var _search_tick: int = -1


## Whether this physics tick's [member searches_per_tick] are spent: a bot that can walk on as it was asks again next
## think ([method GSBotWorld.route_detail] answering [code]"later"[/code]).
func route_waits() -> bool:
	return searches_per_tick > 0 and _searches >= searches_per_tick and _search_tick == Engine.get_physics_frames()


func _count_search() -> void:
	var tick := Engine.get_physics_frames()
	if tick != _search_tick:
		_search_tick = tick
		_searches = 0
	_searches += 1


## Keeps the bodies of [param side] out of [param boxes] (where their feet may not be: [member GSBotLinks.guarded]) in
## [method GSBotNav.route_as], for a hurt volume that spares the other side; none lets them go everywhere again. Every other route
## is as it was. It outlasts a bake. Without GameSpice Sim's search nothing is kept off.
# hot-script: once a map and side
func keep_off(side: int, boxes: Array[AABB]) -> void:
	if boxes.is_empty():
		var _was := _kept.erase(side)
	else:
		_kept[side] = boxes.duplicate()
	_hand_kept(side, boxes)


## Whether [param side]'s routes go round ground of its own.
func keeps_off(side: int) -> bool:
	return _kept.has(side)


# hot-script: once a side and bake
func _hand_kept(side: int, boxes: Array[AABB]) -> void:
	if _routes == null:
		return
	var lows := PackedVector3Array()
	var highs := PackedVector3Array()
	for box in boxes:
		var _l := lows.append(box.position)
		var _h := highs.append(box.end)
	if int(_routes.avoid(side, lows, highs)) < 0:
		GSLog.warn("gs.bot.nav", "the path search took no ground to keep off", {"side": side, "boxes": boxes.size()})


## The native search when it holds the links the server's map does, else null.
func _route_search() -> Object:
	return _routes if native_routes and not _links_changed else null


## Takes the polygons [GSBotNavPrep] or the polygon grid listed, with the map's own cells, and the links made so far.
func _native_routes_build(vertices: PackedVector3Array, polys: PackedInt32Array, offsets: PackedInt32Array) -> void:
	_routes = null
	if not native_routes or not _map.is_valid() or not ClassDB.class_exists(ROUTE_CLASS):
		return
	if GSNativeHooks.overridden(self, _stock_script(), ROUTE_HOOKS, "the nav path search"):
		return
	var search: Object = ClassDB.instantiate(ROUTE_CLASS)
	if not search.has_method(&"way_from"):
		return  # a library before GameSpice Sim's API 203
	var cell := NavigationServer3D.map_get_cell_size(_map)
	var height := NavigationServer3D.map_get_cell_height(_map)
	if search.begin(vertices, polys, offsets, cell, height, NavigationServer3D.map_get_merge_rasterizer_cell_scale(_map)):
		_routes = search
		_links_changed = true
		_links_landed()
		for side: int in _kept:
			_hand_kept(side, _kept[side])


## The ride edges linked now, in the order the server holds them.
func _links_landed() -> void:
	if _routes == null or not _links_changed:
		return
	var from := PackedVector3Array()
	var to := PackedVector3Array()
	var ids := PackedInt32Array()
	var costs := PackedFloat32Array()
	for ride in _rides:
		if not (ride["rid"] as RID).is_valid():
			continue
		var _f := from.append(ride["from"])
		var _t := to.append(ride["to"])
		var _i := ids.append(int(ride["id"]))
		var _c := costs.append(float(ride["cost"]))
	if _routes.links(from, to, ids, costs):
		_links_changed = false
	else:
		_routes = null


func _poly_drop() -> void:
	super()
	_routes = null
