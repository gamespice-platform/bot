class_name GSBotRideQuantiser
extends RefCounted

## Turns a recorded ride into a pilot cache: each kept sample's command becomes the nearest [constant GSBotSurfPilot.ACTIONS] entry for that sample's velocity.
##
## The recording's schema names its fields [code]position[/code] and [code]velocity[/code] (3 each, metres and m/s) as observation and [code]yaw[/code] (degrees), [code]move[/code] (2: x right, y forward) and [code]jump[/code] (1) as action. [method layout] finds them, so a game may add fields around them.

const POSITION := "position"
const VELOCITY := "velocity"
const YAW := "yaw"
const MOVE := "move"
const JUMP := "jump"

## A stick shorter than this is no movement key.
const DEAD_ZONE := 0.1

## Index of [constant GSBotSurfPilot.ACTIONS] that jumps with the wish along the heading.
const JUMP_ACTION := 8


## Offsets of the five fields in a frame, or a failure naming the first one missing.
static func layout(schema: Variant) -> GSResult:
	var at := {}
	var offset := 0
	for group: Array in [schema.observation, schema.action]:
		for row: Array in group:
			at[String(row[0])] = offset
			offset += int(row[1])
	for field in [POSITION, VELOCITY, YAW, MOVE, JUMP]:
		if not at.has(field):
			return GSResult.fail(GSError.CODE_INVALID, "The ride schema has no '%s' field to quantise." % field)
	return GSResult.success(at)


## The pilot action nearest to a command: view [param yaw] degrees, stick [param move], [param jump], for a player moving at [param velocity].
static func action_for(yaw: float, move: Vector2, jump: bool, velocity: Vector3, reference: float) -> int:
	return GSSimRideHarvest.action_for(yaw, move, jump, velocity, reference)


## The pilot cache rows of [param ep] ([constant GSBotSurfPilot.STRIDE] floats: position, velocity, action), or an empty array when the schema lacks a field.
##
## The pilot reads its cache as one row a simulator tick (tracking looks [member GSBotSurfPilot.track_every] rows ahead), but a recording keeps a sample every [param hold] ticks, so each gap becomes [param hold] rows: position and velocity interpolated between the two samples, the action the first one's (it was held over the gap).
static func entries(ep: Variant, schema: Variant, reference: float, hold: int = 1) -> PackedFloat32Array:
	return GSSimRideHarvest.entries(ep, schema, reference, hold)


## A pilot carrying [param ep] as its only ride, tracking, and (with [param sim]) vetoing. [param setup] (the host's, may be invalid) gets the pilot first, to set what only a game knows: the reference yaw and the course's score.
static func pilot_for(ep: Variant, schema: Variant, sim: Variant, setup: Callable, tracking: bool, horizon: int, hold: int = 1) -> GSBotSurfPilot:
	var pilot := GSBotSurfPilot.new()
	if setup.is_valid():
		setup.call(pilot, ep)
	var rows := entries(ep, schema, pilot.reference_yaw, hold)
	pilot.load_entries(rows, PackedInt32Array([rows.size() / GSBotSurfPilot.STRIDE]), pilot.reference_yaw)
	pilot.sim = sim
	pilot.tracking = tracking
	pilot.horizon = horizon if sim != null else 0
	return pilot
