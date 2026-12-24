extends RefCounted

## Soft spacing between bodies that do not collide (team mates with team blocking off): bots steer apart instead of
## walking inside one another. It only turns what a bot would press; positions and collision are untouched.
##
## [method pushes] is GSNpcAiCrowdGrid's spacing push per body, among bodies of the same group, in gs-sim's
## GSSimCrowdGrid when the library has it ([member native]) and in script otherwise. [method nudge] adds it to a move.

const NATIVE_CLASS := &"GSSimCrowdGrid"

## Centre to centre distance under which two bodies are pushed apart, metres. 0 = off.
var radius: float = 0.9
## Share of a full move input the push adds.
var weight: float = 0.6
var native: bool = true

var _grid: RefCounted = null


## A unit flat push (or zero) per entry, away from the others of its group within [member radius]. An entry whose group
## is negative is neither pushed nor avoided. [param ids] must be distinct; they break the tie between coincident bodies.
func pushes(ids: PackedInt64Array, at: PackedVector3Array, groups: PackedInt32Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(ids.size())
	if radius <= 0.0:
		return out
	var members: Dictionary = {}
	for i in ids.size():
		if groups[i] < 0:
			continue
		if not members.has(groups[i]):
			members[groups[i]] = []
		members[groups[i]].append(i)
	if native and _grid == null and ClassDB.class_exists(NATIVE_CLASS):
		_grid = ClassDB.instantiate(NATIVE_CLASS)
	for group: int in members:
		var rows: Array = members[group]
		if rows.size() < 2:
			continue
		if native and _grid != null:
			_grid.call(&"setup", maxf(radius, 0.5))
			for i: int in rows:
				_grid.call(&"add", ids[i], at[i])
			for i: int in rows:
				out[i] = _grid.call(&"separation_of", ids[i], at[i], radius, radius, _tie(ids[i]))
		else:
			for i: int in rows:
				out[i] = _script_push(i, rows, ids, at)
	return out


## [param move] (x right, y forward, as GSFpsCommand's) with [param push] (world space) added for a view of
## [param yaw] degrees, no longer than a full input.
func nudge(move: Vector2, yaw: float, push: Vector3) -> Vector2:
	if push == Vector3.ZERO:
		return move
	var r := deg_to_rad(yaw)
	var local := Vector2(push.x * cos(r) - push.z * sin(r), -push.x * sin(r) - push.z * cos(r))
	return (move + local * weight).limit_length(1.0)


static func _tie(id: int) -> Vector3:
	var turn := float(id % 1024) * 2.399963
	return Vector3(cos(turn), 0.0, sin(turn))


func _script_push(i: int, rows: Array, ids: PackedInt64Array, at: PackedVector3Array) -> Vector3:
	var push := Vector3.ZERO
	var from := at[i]
	for j: int in rows:
		if j == i or from.distance_squared_to(at[j]) > radius * radius:
			continue
		var away := Vector3(from.x - at[j].x, 0.0, from.z - at[j].z)
		var distance := away.length()
		if distance < 0.05:
			push += _tie(ids[i]).normalized()
		else:
			push += away / distance * (1.0 - distance / radius)
	return push.normalized() if push.length() > 0.001 else Vector3.ZERO
