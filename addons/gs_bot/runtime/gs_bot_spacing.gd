extends RefCounted

## Soft spacing between bodies that do not collide (team mates with team blocking off): bots steer apart instead of
## walking inside one another. It only turns what a bot would press; positions and collision are untouched.
##
## [method pushes] is GSNpcAiCrowdGrid's spacing push per body, among bodies of the same group, worked out for the
## whole crowd in one call to GameSpice Sim ([code]GSSimBotPushes[/code]). [method nudge] adds it to a move.

const NATIVE_CLASS := &"GSSimBotPushes"

## Centre to centre distance under which two bodies are pushed apart, metres. 0 = off.
var radius: float = 0.9
## Share of a full move input the push adds.
var weight: float = 0.6

var _pushes: Object = ClassDB.instantiate(NATIVE_CLASS) if ClassDB.class_exists(NATIVE_CLASS) else null


## A unit flat push (or zero) per entry, away from the others of its group within [member radius]. An entry whose group
## is negative is neither pushed nor avoided. [param ids] must be distinct; they break the tie between coincident bodies.
## Without GameSpice Sim's library nobody is pushed.
func pushes(ids: PackedInt64Array, at: PackedVector3Array, groups: PackedInt32Array) -> PackedVector3Array:  # hot-script: hook the stock spacing is native; asked only for a subclass. Per-tick work here: WRITE IT IN RUST.
	if _pushes != null:
		return _pushes.pushes(ids, at, groups, radius)
	var out := PackedVector3Array()
	var _sized := out.resize(ids.size())
	return out


## [param move] (x right, y forward, as GSFpsCommand's) with [param push] (world space) added for a view of
## [param yaw] degrees, no longer than a full input.
# hot-script: hook the stock spacing is native; asked only for a subclass. Per-tick work here: WRITE IT IN RUST.
func nudge(move: Vector2, yaw: float, push: Vector3) -> Vector2:
	if push == Vector3.ZERO:
		return move
	var r := deg_to_rad(yaw)
	var local := Vector2(push.x * cos(r) - push.z * sin(r), -push.x * sin(r) - push.z * cos(r))
	return (move + local * weight).limit_length(1.0)
