extends RefCounted
## Reads a converted map's brush movers for [GSBotLinks]: the doors that swing or slide out of the way, and the lifts that carry a body up.

## Seconds a lift edge costs: its start delay and its climb.
const LIFT_COST := 8.0
## Shortest climb that is a lift, not a plate or a step.
const LIFT_MIN_RISE := 1.0


## Adds map entity [param e] to [param into] when it is a solid slide that rests low, moves straight up and is wide enough to stand on. A door that slides up is too thin.
static func read_lift(e: Object, into: Array[Dictionary]) -> void:
	var mover: Object = e.get("mover")
	if mover == null or str(mover.get("kind")) != "slide" or not bool(mover.get("solid")) or bool(mover.get("start_open")):
		return
	var half: Vector3 = e.get("hit_half")
	var direction: Variant = mover.get("direction")
	var distance: Variant = mover.get("distance")
	if not direction is Vector3 or distance == null or half.x < 0.5 or half.z < 0.5:
		return
	var rise := (direction as Vector3).y * float(distance)
	if (direction as Vector3).normalized().y < 0.99 or rise < LIFT_MIN_RISE:
		return
	var frame: Transform3D = e.get("hit_frame")
	into.append({"ent": e, "top": frame.origin + Vector3.UP * half.y, "half": half, "rise": rise})


static func read_swing(e: Object, into: Array[Dictionary]) -> void:
	var mover: Object = e.get("mover")
	var node: Object = e.get("node")
	if mover == null or not node is Node3D or bool(mover.get("start_open")) or not bool(mover.get("solid")):
		return
	if str(mover.get("kind")) in ["slide", "rotate", "rotate_button"] and bool(mover.call("is_animatable")):
		into.append({"node": node, "mover": mover})
