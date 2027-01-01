extends "gs_bot_brain_memory.gd"

## [GSBotBrain]'s style in native calls: [method GSBotStyle.lead] and [method GSBotStyle.after_fight] with their legs
## and look, on the phase the mind keeps (GSSimBotMind.style_lead, style_after_fight). Script answers the queries only
## the game can: waypoints, walkable points, routes and rides. Split out of gs_bot_brain.gd for file size; nothing
## else names it.


## Styles led and fights styled natively, for a suite.
var styles_native := 0


## The look of a phase whose legs script walked toward [param dir].
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _style_look(eye: Vector3, dir: Vector2, kind: int, point: Vector3, dt: float) -> void:
	aim._n.think_style_look(self, eye, dir, kind, point, dt)


## [method GSBotStyle._to_vantage] in the mind over the world's waypoints: whether a phase was begun.
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _style_vantage(me: GSBotContact, world: GSBotWorld, now: float, away_from: Vector3) -> bool:
	return _mind.vantage_taken(self, me, world, now, away_from)


## Takes cover from [param c] and walks there.
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _style_cover(me: GSBotContact, c: GSBotContact, world: GSBotWorld, now: float, reload: bool, out: GSBotIntent) -> void:
	_mind.think_cover(self, me, c, world, now, reload, out)


## The legs of style_after_fight's answer [param r]: walked in the mind, or toward the point.
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _style_legs(me: GSBotContact, world: GSBotWorld, r: PackedFloat64Array, out: GSBotIntent) -> void:
	_mind.think_legs(self, me, world, r, out)


## [method GSBotStyle._hide] in the mind: style_after_fight's answer again, now with somewhere to go.
# hot-script: hook a game may override it: gs-sim runs the stock body itself and calls this only when a game class overrides it. Per-tick work here: WRITE IT IN RUST.
func _style_hide(me: GSBotContact, c: GSBotContact, world: GSBotWorld, now: float) -> PackedFloat64Array:
	return _mind.think_hide(self, me, c, world, now)
