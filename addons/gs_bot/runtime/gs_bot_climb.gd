class_name GSBotClimb
extends RefCounted

## One ladder ride, shared by the brain and any game that steers its own stand-ins: face the ladder, push forward so the controller's ladder mode climbs, hop off at the top onto the landing (walking away while on it would descend).
##
## [method step] each tick with the feet position; apply the result to the command, and drop the climb when [code]done[/code].

var box := AABB()
var to := Vector3.ZERO
var since := 0.0

# The ride itself (GSSimBotClimb), made at the first step.
var _native: RefCounted = null


## [param ladder] is a [method GSBotLinks.ladder_of] answer.
static func begin(ladder: Dictionary, now: float) -> GSBotClimb:
	var c := GSBotClimb.new()
	c.box = ladder["box"]
	c.to = ladder["to"]
	c.since = now
	return c


## `{"yaw": degrees, "move": Vector2, "jump": bool, "done": bool}`; with done set the rest is to be ignored.
func step(pos: Vector3, now: float) -> Dictionary:
	if _native == null:
		_native = ClassDB.instantiate(&"GSSimBotClimb")
		_native.call(&"begin", box.position, box.size, to, since)  # perf-lint: allow dynamic_call once a ride
	return _native.call(&"step", pos, now)  # perf-lint: allow dynamic_call one per climbing bot
