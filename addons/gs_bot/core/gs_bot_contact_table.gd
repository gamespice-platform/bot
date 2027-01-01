class_name GSBotContactTable
extends GSSimBotContactTable

## Every body of one tick as packed columns, one row per body: what the sight scan and per-tick readers walk instead of one [GSBotContact] per body. A game fills it in one call (GameSpice Sim's [code]GSSimBotContacts.fill_table[/code]) and hands it to [method GSBotWorld.set_table].
## [b]The objects stay, as a view:[/b] [method contact] writes a row onto its [GSBotContact] the first time anybody asks this tick, so a body nobody looks at costs no object write.
## Fields a game writes on the objects itself ([member GSBotContact.loadout], [member GSBotContact.weapon_class], [member GSBotContact.magazine], [member GSBotContact.id]) are not columns: the view keeps them.

# No log channel: a record.

## [member flags] bits.
const ALIVE := 1
const GROUNDED := 2
const SLIDING := 4
const WALL_RUNNING := 8
const AIR_JUMP := 16
## [member floats] per row: eye height, aim height, view yaw, view pitch, health.
const FLOATS := 5

## The [member GSBotWorld.contacts_version] these rows are for.
var version: int = -1
var ids := PackedInt64Array()
var positions := PackedVector3Array()
var velocities := PackedVector3Array()
## [constant FLOATS] per row.
var floats := PackedFloat64Array()
var teams := PackedInt32Array()
## [constant ALIVE] and the motion bits per row.
var flags := PackedInt32Array()
## The sight rows: [method GSBotContact.aim_point], [method GSBotContact.eye] and alive (1 or 0) per row, to the bit.
var points := PackedVector3Array()
var eyes := PackedVector3Array()
var alive := PackedByteArray()
## The [GSBotContact] each row writes onto, in row order.
var views: Array = []

## Starts an empty table for [param p_version], to [method add] to (a game's script contact loop).
func begin(p_version: int) -> void:
	version = p_version
	# One by one: a loop over a list of them would clear copies.
	ids.clear()
	positions.clear()
	velocities.clear()
	floats.clear()
	teams.clear()
	flags.clear()
	points.clear()
	eyes.clear()
	alive.clear()
	views.clear()
	reset_index()


## Appends [param c] as a row; it is its own view, already written.
func add(c: GSBotContact) -> void:
	add_index(c.id)
	ids.append(c.id)
	positions.append(c.position)
	velocities.append(c.velocity)
	floats.append(c.eye_height)
	floats.append(c.aim_height)
	floats.append(c.view_yaw)
	floats.append(c.view_pitch)
	floats.append(c.health)
	teams.append(c.team)
	flags.append(flags_of(c))
	points.append(c.aim_point())
	eyes.append(c.eye())
	alive.append(1 if c.alive else 0)
	views.append(c)


## The table of the contacts in [param all] (anything else skipped), for [param p_version].
static func from_contacts(p_version: int, all: Array) -> GSBotContactTable:
	var t := GSBotContactTable.new()
	t.begin(p_version)
	for item in all:
		if item is GSBotContact:
			t.add(item as GSBotContact)
	return t


## [member flags] of [param c].
# hot-script: rules for tools and reports: only from_contacts in the suite. Per-tick work here: WRITE IT IN RUST.
static func flags_of(c: GSBotContact) -> int:
	return (ALIVE if c.alive else 0) | (GROUNDED if c.grounded else 0) | (SLIDING if c.sliding else 0) \
		| (WALL_RUNNING if c.wall_running else 0) | (AIR_JUMP if c.air_jump_ready else 0)


## A hash of every column, for a suite's on/off check.
func digest() -> int:
	return hash(var_to_bytes([ids, positions, velocities, floats, teams, flags, points, eyes, alive]))
