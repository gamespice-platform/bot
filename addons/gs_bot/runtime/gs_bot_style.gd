class_name GSBotStyle
extends RefCounted

## How one bot plays the weapon in its hand: a sniper finds an angle, holds it, peeks and ducks back into cover; a shotgun rushes or flanks; a rifle strafes at mid range and reloads behind something. [b]A table of weighted styles per weapon class.[/b] [constant DEFAULTS] lists, per [member GSBotContact.weapon_class], a few styles with a weight; a bot rolls one from its own stream and keeps it, picking again on a respawn with chance `bot_style_variety`. A server changes the table with `bot_style_file` and `bot_style_weights`, see [method GSBotSettings.style_table].
## [b]A style is numbers, then phases.[/b] The numbers scale or bias the brain's profile, so the generic fight still runs underneath; the phases ([constant HIDE], [constant RETURN], [constant MOVE], [constant HOLD]) take the legs for a while. Each spawn jitters the numbers by up to `bot_style_variety`.
## [b]Cheap.[/b] Per tick a string compare and a few branches; cover costs up to six rays per peek, a vantage up to eighteen per hold, from this bot's own [GSRandomStream] ([code]gs_bot_style[/code]), so a bot with no weapon class, or `bot_styles 0`, plays exactly as before.

const CHANNEL := "gs.bot"
## Read-only "no rows for this weapon" default.
const _NO_ROWS: Array = []

## Phases.
const NONE := 0
const HIDE := 1
const RETURN := 2
const MOVE := 3
const HOLD := 4
const PHASE_NAMES: PackedStringArray = ["", "hide", "return", "move", "hold"]

## A fight closer than this is fought where it stands: no hiding, no flank.
const CLOSE := 5.0
## Metres from a spot that count as there.
const ARRIVE := 1.3
## Seconds a walk to a spot may take before it is given up.
const TRAVEL_MAX := 12.0
## Metres a vantage may be from the bot.
const VANTAGE_FAR := 60.0

## What a style row means when it leaves a key out: the generic fight.
const NEUTRAL := {
	"name": "generic", "weight": 1.0, "fight": "duel", "roam": "walk",
	"range": 1.0, "reach": 1.0, "strafe": 1.0, "burst": 1.0,
	"stop": 0.0, "crouch": 0.0, "aggression": 0.0, "peek_chance": 0.0,
	"peek": [1.0, 2.0], "hide": [1.0, 2.5], "patience": [6.0, 14.0],
	"reposition": 0.0, "sneak": 0.0, "flank": 0.0, "cover_reload": 0.0,
}

## The styles per weapon class. Keys of a row: [code]fight[/code] (duel, peek, rush), [code]roam[/code] (walk, camp), scales of the profile ([code]range[/code], [code]reach[/code], [code]strafe[/code], [code]burst[/code]), biases added to the per-engagement chances ([code]stop[/code], [code]crouch[/code], [code]aggression[/code], [code]peek_chance[/code]),
## seconds as [lo, hi] ([code]peek[/code] exposed before hiding, [code]hide[/code] in cover, [code]patience[/code] holding a vantage), and chances ([code]reposition[/code] moving after a peek or kill, [code]sneak[/code], [code]flank[/code] rushing in from the side, [code]cover_reload[/code]).
const DEFAULTS := {
	"sniper": [
		{"name": "camper", "weight": 4.0, "fight": "peek", "roam": "camp", "range": 2.6, "reach": 2.2, "strafe": 0.3, "stop": 0.5, "crouch": 0.35, "aggression": -0.35, "peek_chance": 0.4, "peek": [1.2, 2.6], "hide": [1.2, 3.0], "patience": [8.0, 20.0], "reposition": 0.55, "sneak": 0.85, "cover_reload": 0.9},
		{"name": "roamer", "weight": 2.0, "fight": "peek", "roam": "walk", "range": 2.2, "reach": 2.0, "strafe": 0.5, "stop": 0.4, "crouch": 0.2, "aggression": -0.15, "peek_chance": 0.3, "peek": [0.8, 1.8], "hide": [0.8, 2.0], "reposition": 0.8, "sneak": 0.6, "cover_reload": 0.7},
		{"name": "aggressive", "weight": 1.0, "fight": "duel", "roam": "walk", "range": 1.6, "reach": 1.8, "strafe": 1.2, "stop": 0.2, "aggression": 0.2},
	],
	"marksman": [
		{"name": "anchor", "weight": 3.0, "fight": "peek", "roam": "walk", "range": 2.0, "reach": 1.6, "strafe": 0.5, "stop": 0.4, "crouch": 0.25, "peek_chance": 0.3, "peek": [1.0, 2.2], "hide": [1.0, 2.2], "reposition": 0.4, "sneak": 0.5, "cover_reload": 0.8},
		{"name": "roamer", "weight": 2.0, "fight": "duel", "roam": "walk", "range": 1.7, "reach": 1.5, "strafe": 0.9, "stop": 0.2},
		{"name": "camper", "weight": 1.0, "fight": "peek", "roam": "camp", "range": 2.2, "reach": 1.7, "strafe": 0.4, "stop": 0.4, "crouch": 0.3, "aggression": -0.25, "patience": [6.0, 14.0], "reposition": 0.5, "sneak": 0.7, "cover_reload": 0.8},
	],
	"rifle": [
		{"name": "strafer", "weight": 3.0, "fight": "duel", "roam": "walk", "range": 1.2, "strafe": 1.25, "burst": 0.8, "cover_reload": 0.7},
		{"name": "anchor", "weight": 2.0, "fight": "peek", "roam": "walk", "range": 1.5, "strafe": 0.6, "burst": 0.8, "stop": 0.25, "crouch": 0.2, "peek": [1.5, 3.0], "hide": [1.0, 2.0], "reposition": 0.3, "sneak": 0.4, "cover_reload": 0.9},
		{"name": "pusher", "weight": 1.5, "fight": "rush", "roam": "walk", "range": 0.8, "strafe": 1.2, "aggression": 0.3, "flank": 0.3, "cover_reload": 0.3},
	],
	"smg": [
		{"name": "rusher", "weight": 3.0, "fight": "rush", "roam": "walk", "range": 0.45, "strafe": 1.3, "burst": 1.5, "stop": -0.5, "crouch": -0.3, "aggression": 0.4, "flank": 0.25},
		{"name": "flanker", "weight": 2.0, "fight": "rush", "roam": "walk", "range": 0.5, "strafe": 1.1, "burst": 1.3, "stop": -0.4, "aggression": 0.2, "flank": 0.9, "sneak": 0.7},
		{"name": "skirmisher", "weight": 1.5, "fight": "duel", "roam": "walk", "range": 0.7, "strafe": 1.4, "burst": 1.2, "stop": -0.3, "cover_reload": 0.5},
	],
	"shotgun": [
		{"name": "rusher", "weight": 3.0, "fight": "rush", "roam": "walk", "range": 0.25, "reach": 0.6, "strafe": 1.2, "stop": -0.6, "crouch": -0.3, "aggression": 0.45, "flank": 0.2},
		{"name": "flanker", "weight": 2.0, "fight": "rush", "roam": "walk", "range": 0.3, "reach": 0.6, "strafe": 1.1, "stop": -0.5, "aggression": 0.25, "flank": 0.9, "sneak": 0.8},
		{"name": "ambusher", "weight": 1.0, "fight": "duel", "roam": "camp", "range": 0.3, "reach": 0.6, "strafe": 0.8, "stop": -0.3, "aggression": -0.2, "peek_chance": 0.3, "patience": [5.0, 12.0], "sneak": 0.9},
	],
	"pistol": [
		{"name": "duelist", "weight": 3.0, "fight": "duel", "roam": "walk", "range": 0.9, "strafe": 1.3, "burst": 1.2, "cover_reload": 0.5},
		{"name": "rusher", "weight": 1.5, "fight": "rush", "roam": "walk", "range": 0.5, "strafe": 1.2, "stop": -0.3, "aggression": 0.3, "flank": 0.4},
	],
	"heavy": [
		{"name": "suppressor", "weight": 2.0, "fight": "duel", "roam": "walk", "range": 1.4, "strafe": 0.5, "burst": 1.8, "stop": 0.4, "crouch": 0.3},
		{"name": "walker", "weight": 1.5, "fight": "rush", "roam": "walk", "range": 0.9, "strafe": 0.6, "burst": 1.6, "aggression": 0.2, "flank": 0.1},
	],
	"launcher": [
		{"name": "lobber", "weight": 2.0, "fight": "duel", "roam": "walk", "range": 1.5, "strafe": 0.9, "aggression": -0.1, "cover_reload": 0.6},
		{"name": "peeker", "weight": 1.5, "fight": "peek", "roam": "walk", "range": 1.4, "strafe": 0.7, "peek": [0.6, 1.4], "hide": [1.0, 2.0], "reposition": 0.4, "cover_reload": 0.8},
	],
	"melee": [
		{"name": "charger", "weight": 2.0, "fight": "rush", "roam": "walk", "range": 0.05, "reach": 0.15, "strafe": 0.8, "stop": -1.0, "crouch": -1.0, "aggression": 0.6, "flank": 0.15},
		{"name": "zigzag", "weight": 1.5, "fight": "rush", "roam": "walk", "range": 0.05, "reach": 0.15, "strafe": 1.6, "stop": -1.0, "crouch": -1.0, "aggression": 0.5, "flank": 0.6},
	],
	"throw": [
		{"name": "lobber", "weight": 1.0, "fight": "duel", "roam": "walk", "range": 1.2, "aggression": -0.1},
	],
}

# The table

## [param base] with [param json_text] (class -> list of style rows, replacing those classes; a row naming a style already there changes only the keys it gives) and then [param weights] ([code]class.style=weight[/code], comma separated) applied.
## Returns `{ok, table, error}`; on an error the table is [param base] untouched.
static func build_table(base: Dictionary, json_text: String, weights: String) -> Dictionary:
	var table := base.duplicate(true)
	if json_text.strip_edges() != "":
		var parsed: Variant = JSON.parse_string(json_text)
		if not (parsed is Dictionary):
			return {"ok": false, "table": base, "error": "the style file is not a JSON object of class -> [styles]"}
		var given: Dictionary = parsed
		for klass: Variant in given:
			var rows: Variant = given[klass]
			if not (rows is Array):
				return {"ok": false, "table": base, "error": "styles for '%s' are not a list" % str(klass)}
			var have: Array = table.get(str(klass), [])
			for row: Variant in rows:
				if not (row is Dictionary):
					return {"ok": false, "table": base, "error": "a style for '%s' is not an object" % str(klass)}
				var named := str((row as Dictionary).get("name", ""))
				var merged := false
				for old: Dictionary in have:
					if named != "" and str(old.get("name", "")) == named:
						old.merge(row, true)
						merged = true
						break
				if not merged:
					have.append((row as Dictionary).duplicate(true))
			table[str(klass)] = have
	for item in weights.split(",", false):
		var pair := item.strip_edges().split("=", false)
		var path := pair[0].strip_edges().split(".", false) if pair.size() == 2 else PackedStringArray()
		if path.size() != 2 or not pair[1].strip_edges().is_valid_float():
			return {"ok": false, "table": base, "error": "bot_style_weights wants class.style=weight, not '%s'" % item}
		var found := false
		for row: Dictionary in table.get(path[0], []):
			if str(row.get("name", "")) == path[1]:
				row["weight"] = maxf(0.0, pair[1].to_float())
				found = true
		if not found:
			return {"ok": false, "table": base, "error": "no style '%s' for class '%s'" % [path[1], path[0]]}
	return {"ok": true, "table": table, "error": ""}


## Index of the row [param u] (0..1) picks from [param rows] by weight; -1 when all weigh nothing.
static func pick(rows: Array, u: float) -> int:
	var total := 0.0
	for row: Dictionary in rows:
		total += maxf(0.0, float(row.get("weight", 1.0)))
	if total <= 0.0:
		return -1
	var at := u * total
	for i in rows.size():
		at -= maxf(0.0, float((rows[i] as Dictionary).get("weight", 1.0)))
		if at < 0.0:
			return i
	return rows.size() - 1


# One bot

## The native seat of the brain this serves (GSSimBotSeat), told of every write its row was made from; null without one.
var row_seat: Object = null

## True while a style plays (a class with a style, bot_styles above 0).
var active: bool = false:
	set(value):
		if value != active:
			active = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
var klass: String = ""
## The style row in play, NEUTRAL's keys filled in.
var row: Dictionary = {}

## The scales and biases the brain reads, 1 and 0 when inactive.
var range_k: float = 1.0
var reach_k: float = 1.0
var strafe_k: float = 1.0
var burst_k: float = 1.0
var stop_b: float = 0.0
var crouch_b: float = 0.0
var aggression_b: float = 0.0
var peek_b: float = 0.0
## Bumped whenever the values above are set again.
var rev: int = 0:
	set(value):
		if value != rev:
			rev = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change

var phase: int = NONE
var phase_until: float = -INF
var phase_since: float = -INF
## Where the phase goes (cover, vantage) and where the bot peeked from.
var spot: Vector3 = Vector3.INF
var peek_spot: Vector3 = Vector3.INF
## Where the threat was when the bot hid, and what a vantage faces.
var threat: Vector3 = Vector3.INF
var face: Vector3 = Vector3.INF

## Counts for a suite: phases entered by name.
var entered: Dictionary = {}

var _rng: GSRandomStream = null
## The owning brain's profile clock ([GSBotClock]); null in one made without a brain.
var clock: GSBotClock = null
## class -> picked row index, kept across lives.
var _picked: Dictionary = {}
var _settings_rev: int = -1
var _table_stamp: int = -1:
	set(value):
		if value != _table_stamp:
			_table_stamp = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## Whether this life's jitter is rolled.
var _rolled: bool = false
## This life's jitter.
var _j_range: float = 1.0
var _j_strafe: float = 1.0
var _j_aggr: float = 0.0
var _j_patience: float = 1.0
var _j_peek: float = 1.0
## This engagement's.
var _exposed_since: float = -INF
var _shots: int = 0
var _peek_len: float = 1.5
var _flank: float = 0.0
var _reload_hide: bool = false
var _killed: bool = false
var _sneak: bool = false
var _hold_crouch: bool = false
var _vantage_next: float = -INF
## The mind (GSSimBotMind) that holds the phase and this engagement's values; null while script does.
var _home: Object = null:
	set(value):
		if value != _home:
			_home = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## The [member rev] the mind has the row of.
var _home_rev: int = -1
## The weapon class of [member klass] as the contact gives it: comparing it builds no String.
var _held_name: StringName = &"":
	set(value):
		if value != _held_name:
			_held_name = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change


func _init(id: int = 0) -> void:
	_rng = GSRandomStream.new(id).stream(&"gs_bot_style")  # a seed key, not a name: renaming it reshuffles every bot


func label() -> String:
	return "%s/%s" % [klass, str(row.get("name", ""))] if active else ""


func phase_name() -> String:
	return PHASE_NAMES[phase]


static var _native_style := GSSimBotStyleState.new()
var _neutral: Dictionary = NEUTRAL
var _default_table: Dictionary = DEFAULTS


## Follows the weapon in hand and the settings.
func refresh(me: GSBotContact, settings: GSBotSettings) -> void:
	_native_style.refresh(self, me, settings)


## A new life, with this life's jitter and choices.
func respawn(settings: GSBotSettings) -> void:
	_native_style.respawn(self, settings)


func engage() -> void:
	_native_style.engage(self)


func on_kill() -> void:
	_native_style.on_kill(self)


## Hands the phase to the mind with the row it plays by.
func home_to(mind: Object) -> bool:
	return _native_style.home_to(self, mind)


# Places

## Directions tried for cover, degrees off straight away from the threat, and how far.
const COVER_TURNS: PackedFloat32Array = [0.0, 55.0, 110.0]
const COVER_REACH: PackedFloat32Array = [3.5, 7.0]
const COVER_RAYS := 6

## A standable spot near [param here] that [param threat_eye] cannot see (a crouched head), tried
## away from the threat and to either side; failing that, a few metres straight back.
static func cover_near(here: Vector3, threat_pos: Vector3, threat_eye: Vector3, world: GSBotWorld, rng: GSRandomStream,
		clock: GSBotClock = null) -> Vector3:
	var away := Vector2(here.x - threat_pos.x, here.z - threat_pos.z)
	away = away.normalized() if away.length() > 0.01 else Vector2(0.0, 1.0)
	var flip := 1.0 if rng.next_unit() < 0.5 else -1.0
	var snaps := world.walkable_fn.is_valid()
	var rays := 0
	for reach in COVER_REACH:
		for turn in COVER_TURNS:
			for sgn in 2:
				if turn == 0.0 and sgn == 1:
					continue
				var d := away.rotated(deg_to_rad(turn) * flip * (1.0 if sgn == 0 else -1.0))
				var at := here + Vector3(d.x, 0.0, d.y) * reach
				if snaps:
					var t_walk := Time.get_ticks_usec() if GSBotClock.on else 0
					at = world.walkable_near(at)
					if t_walk:
						GSBotClock.add(clock, GSBotClock.Q_WALKABLE, t_walk)
					if at == Vector3.INF:
						continue
				rays += 1
				var t_sight := Time.get_ticks_usec() if GSBotClock.on else 0
				var open := world.line_of_sight(threat_eye, at + Vector3.UP * 0.9)
				if t_sight:
					GSBotClock.add(clock, GSBotClock.Q_SIGHT, t_sight)
				if not open:
					return at
				if rays >= COVER_RAYS:
					return _back_off(here, away, world, snaps, clock)
	return _back_off(here, away, world, snaps, clock)


static func _back_off(here: Vector3, away: Vector2, world: GSBotWorld, snaps: bool, clock: GSBotClock = null) -> Vector3:
	var at := here + Vector3(away.x, 0.0, away.y) * 5.0
	if snaps:
		var t_walk := Time.get_ticks_usec() if GSBotClock.on else 0
		var snapped := world.walkable_near(at)
		if t_walk:
			GSBotClock.add(clock, GSBotClock.Q_WALKABLE, t_walk)
		return snapped if snapped != Vector3.INF else here
	return at


## A vantage: a waypoint that sees other waypoints far off, higher the better, not too near
## [param away_from]. `{at, face}` or empty.
static func vantage(here: Vector3, away_from: Vector3, world: GSBotWorld, rng: GSRandomStream,
		clock: GSBotClock = null) -> Dictionary:
	var t_way := Time.get_ticks_usec() if GSBotClock.on else 0
	var points := world.waypoints()
	if t_way:
		GSBotClock.add(clock, GSBotClock.Q_WAYPOINTS, t_way)
	var n := points.size()
	if n == 0:
		return {}
	var best: Dictionary = {}
	var best_score := -INF
	for _i in 6:
		var at := points[mini(n - 1, int(rng.next_unit() * n))]
		var far := at.distance_to(here)
		if far > VANTAGE_FAR or (away_from != Vector3.INF and at.distance_to(away_from) < 4.0):
			continue
		var eye := at + Vector3.UP * 1.6
		var seen := 0
		var face := Vector3.INF
		for _j in 3:
			var q := points[mini(n - 1, int(rng.next_unit() * n))]
			var gap := q.distance_to(at)
			if gap < 8.0 or gap > 70.0:
				continue
			var t_sight := Time.get_ticks_usec() if GSBotClock.on else 0
			var sees := world.line_of_sight(eye, q + Vector3.UP * 1.2)
			if t_sight:
				GSBotClock.add(clock, GSBotClock.Q_SIGHT, t_sight)
			if sees:
				seen += 1
				if face == Vector3.INF:
					face = q
		var score := float(seen) + (at.y - here.y) * 0.1 - far * 0.02 + rng.next_unit() * 0.5
		if score > best_score:
			best_score = score
			best = {"at": at, "face": face}
	return best


func describe() -> Dictionary:
	return {"style": label(), "phase": phase_name()}
