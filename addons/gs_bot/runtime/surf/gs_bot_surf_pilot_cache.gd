extends RefCounted

## [GSBotSurfPilot]'s cache: the remembered ride states, the lookup of the nearest one, and the actions.
## Split out of gs_bot_surf_pilot.gd for file size; nothing outside the pilot names this script.

# No log channel: the game that rides says what happened.


## The actions, by index: [angle off the heading in degrees (+ is left), jump]. NAN is no movement key at all. Index 0 is coasting. Kept short on purpose: every action is a branch of the planner's search and a candidate in the veto. Relative to the velocity, because the same action means the same thing on the left face of a ramp at 600 u/s and at 900 u/s, which is what lets one recorded action be reused from a nearby state.
## [b]Two more are anchored to the ride, not the velocity[/b] (index [constant ANCHORED_FROM] on): a wish square to the course's reference yaw, either side. A wish square to the velocity turns the velocity with it, so held for long it circles off a ramp; a surfer holds the face with a wish that stays put while the velocity swings under it.
## On game-airdrift's stage the beam made that by alternating; down game-fatal-contact's combat surf ramps, whose first metres are nearly upright, it never did, and only a held world-fixed wish landed. Appended, so a cache's action numbers keep their meaning.
const ACTIONS: Array = [
	[NAN, false],
	[-90.0, false], [-60.0, false], [-30.0, false], [0.0, false],
	[30.0, false], [60.0, false], [90.0, false],
	[0.0, true],
	[-90.0, false], [90.0, false],
]

## Actions from this index are anchored to the reference yaw, not the heading.
const ANCHORED_FROM := 9

## Below this horizontal speed (m/s, about 60 genre u/s) the velocity has no direction worth
## steering by, and an action is taken relative to the reference yaw instead.
const HEADING_SPEED := 1.143

## Floats per entry: x, y, z, vx, vy, vz, action.
const STRIDE := 7

## How far (metres, and m/s) the real state may be from the forecast and still be it.
const FORECAST_SLACK := 0.01
## Simulator steps a veto spends in all (eight futures), for its latency estimate.
const VETO_STEPS := 2000
## The fewest ticks between two fresh forecasts. A bot whose game turns its keys for its own view
## walks off the forecast on the ground every tick (a backward key is slower there), and a fresh
## 192-tick forecast every tick was half a core (game-fatal-contact).
const RESYNC_GAP := 16

const CACHE_CLASS := &"GSSimSurfCache"
var entries: PackedFloat32Array = PackedFloat32Array()
## Per entry: the index one past the last entry of its ride.
var _ride_end: PackedInt32Array = PackedInt32Array()
var reference_yaw: float = 0.0
## The lookup over [member entries] (gs-sim's GSSimSurfCache), or null before a cache is loaded and without gs_sim.
var _index: Object = null

# The cache.


## Builds the lookup from [param data] (a cache file's ride entry): `entries` as rows of
## `[x, y, z, vx, vy, vz, action]` in units of [param metres_per_unit] metres, `lengths` (entries
## per ride), `reference_yaw`.
func load_stage(data: Dictionary, metres_per_unit: float = 1.0) -> void:
	var rides := PackedFloat32Array()
	for row: Variant in data.get("entries", []):
		var r: Array = row
		rides.append_array([float(r[0]) * metres_per_unit, float(r[1]) * metres_per_unit, float(r[2]) * metres_per_unit,
			float(r[3]) * metres_per_unit, float(r[4]) * metres_per_unit, float(r[5]) * metres_per_unit, float(r[6])])
	var lengths := PackedInt32Array()
	for n: Variant in data.get("lengths", []):
		lengths.append(int(n))
	load_entries(rides, lengths, float(data.get("reference_yaw", 0.0)))


## Builds the lookup from rides in metres (the planner's), [param lengths] entries each.
func load_entries(rides: PackedFloat32Array, lengths: PackedInt32Array, yaw: float) -> void:
	# A copy: packed arrays are shared by reference, and the planner keeps appending to the one it
	# hands in, which left the ride ends short of the entries (game-dev/docs/gdscript-hazards.md).
	entries = rides.duplicate()
	reference_yaw = yaw
	_ride_end = PackedInt32Array()
	var at := 0
	for n: int in lengths:
		for _i in range(n):
			_ride_end.append(at + n)
		at += n
	while _ride_end.size() < size():
		_ride_end.append(size())
	_index = ClassDB.instantiate(CACHE_CLASS) if ClassDB.class_exists(CACHE_CLASS) else null
	if _index != null:
		_index.load(entries)
		if _index.has_method(&"set_ride_ends"):
			_index.call(&"set_ride_ends", _ride_end)  # perf-lint: allow dynamic_call once per loaded cache
		if _index.has_method(&"set_moves"):
			_tell_moves()


## Gives the native lookup [constant ACTIONS], so gs-sim's GSSimAhead can turn an entry's action into a command itself.
# hot-script: runs once per loaded cache
func _tell_moves() -> void:
	var turns := PackedFloat64Array()
	var jumping := PackedByteArray()
	for action: Array in ACTIONS:
		turns.append(float(action[0]))
		jumping.append(int(bool(action[1])))
	var _told: bool = _index.call(&"set_moves", turns, jumping, ANCHORED_FROM, HEADING_SPEED)  # perf-lint: allow dynamic_call once per loaded cache


func size() -> int:
	return entries.size() / STRIDE


## A ride's entries as a cache file keeps them: rows in units of [param metres_per_unit] metres,
## to a tenth of a unit.
static func entries_to_rows(rides: PackedFloat32Array, metres_per_unit: float = 1.0) -> Array:
	var rows: Array = []
	var k := 1.0 / metres_per_unit
	for i in range(rides.size() / STRIDE):
		var o := i * STRIDE
		rows.append([snappedf(rides[o] * k, 0.1), snappedf(rides[o + 1] * k, 0.1), snappedf(rides[o + 2] * k, 0.1),
			snappedf(rides[o + 3] * k, 0.1), snappedf(rides[o + 4] * k, 0.1), snappedf(rides[o + 5] * k, 0.1), int(rides[o + 6])])
	return rows


# Actions.

## The direction the player is going, as a yaw: the velocity's, or [param reference] when there
## is too little of it to have one.
static func heading_of(state: Variant, reference: float) -> float:
	var v: Vector3 = state.velocity
	var flat := Vector2(v.x, v.z)
	if flat.length() < HEADING_SPEED:
		return reference
	return rad_to_deg(atan2(-flat.x, -flat.y))


## The yaw the wish of [param action] points along from [param state], or NAN for no key.
static func wish_yaw(action: int, state: Variant, reference: float) -> float:
	var angle: float = ACTIONS[action][0]
	if is_nan(angle):
		return NAN
	return (reference if action >= ANCHORED_FROM else heading_of(state, reference)) + angle


## The stick that points the wish along [param yaw] for a view at [param view_yaw]: (x right, y forward).
## With the view at yaw v, forward is (-sin v, -cos v) and right is (cos v, -sin v); a wish at angle r to the left of it is forward*cos(r) - right*sin(r), keys (-sin r, cos r).
## What lets a bot surf and aim elsewhere: the motor only reads the wish direction in the air.
static func move_toward(yaw: float, view_yaw: float) -> Vector2:
	if is_nan(yaw):
		return Vector2.ZERO
	var r := deg_to_rad(yaw - view_yaw)
	return Vector2(-sin(r), cos(r))


## Whether [param action] holds jump.
static func jumps(action: int) -> bool:
	return bool(ACTIONS[action][1])


## The command for [param action] from [param state] on [param p_sim], the view along the heading.
static func command_for(p_sim: Variant, action: int, state: Variant, reference: float) -> Object:
	var heading := heading_of(state, reference)
	var angle: float = ACTIONS[action][0]
	var move := Vector2.ZERO
	if not is_nan(angle):
		# The wish's angle from the view: from the heading, or, anchored, from the reference.
		var a := deg_to_rad(angle + (reference - heading if action >= ANCHORED_FROM else 0.0))
		move = Vector2(-sin(a), cos(a))
	return p_sim.command(heading, move, bool(ACTIONS[action][1]))


## The index of the entry nearest [param state], or -1 with no entries or no gs_sim. A subclass may override it.
func nearest(state: Variant) -> int:
	return _index.nearest(state.position, state.velocity) if _index != null else -1
