extends RefCounted

## What [GSBotNav]'s edge searches (drops, hops, stitches) read of one bake, worked out a slice at a time in GameSpice
## Sim ([code]GSSimBotNavPrep[/code]): polygons per edge, the islands ([method GSBotNav.islands]) and the index behind
## [method GSBotNav.polygon_at]. Preloaded by [GSBotNav], no class name.

const NATIVE_CLASS := &"GSSimBotNavPrep"
## Polygons gone through between two looks at the clock.
const POLYGONS_PER_LOOK := 256

## The bake this is of: [method GSBotNav.clear] or a new bake makes it stale.
var generation: int = -1
var mesh: NavigationMesh

## Every polygon's corners end to end; polygon i is polys[offsets[i]] up to polys[offsets[i + 1]].
var polys := PackedInt32Array()
var offsets := PackedInt32Array([0])
## Per corner slot (offsets[i] + k): the polygon sides on the edge from corner k to corner k + 1. Empty without the library.
var uses := PackedInt32Array()
## Per polygon: the lowest polygon index of its island.
var roots := PackedInt32Array()

var _prep: Object = null
var _size := Vector2i.ZERO
var _done := false


func _init(of_mesh: NavigationMesh, of_generation: int) -> void:
	mesh = of_mesh
	generation = of_generation
	_size = size_of(mesh)
	if ClassDB.class_exists(NATIVE_CLASS):
		_prep = ClassDB.instantiate(NATIVE_CLASS)
		_prep.begin(mesh)


## A mesh's vertex and polygon counts.
static func size_of(of_mesh: NavigationMesh) -> Vector2i:
	return Vector2i(of_mesh.get_vertices().size(), of_mesh.get_polygon_count())


## Whether this is of [param of_mesh] as baked in [param of_generation] (a mesh edited since has other counts).
func is_of(of_mesh: NavigationMesh, of_generation: int) -> bool:
	return mesh == of_mesh and generation == of_generation and _size == size_of(of_mesh)


func is_done() -> bool:
	return _done


## Works on until [param until_usec] (0 runs it out) and answers whether all is done; [param nav] has it from then on.
func step(nav: Object, until_usec: int) -> bool:
	if _done:
		return true
	if _prep != null and not _prep.step(POLYGONS_PER_LOOK, until_usec):
		return false
	_done = true
	nav.set(&"_poly_grid_for", _size)
	if _prep == null:
		return true
	polys = _prep.polys()
	offsets = _prep.offsets()
	uses = _prep.uses()
	roots = _prep.roots()
	nav.set(&"_islands", _prep.islands())
	nav.set(&"_island_of", _prep.island_of())
	nav.set(&"_poly_index", _prep.index())
	nav.call(&"_native_routes_build", _prep.vertices(), polys, offsets)
	_prep = null
	return true
