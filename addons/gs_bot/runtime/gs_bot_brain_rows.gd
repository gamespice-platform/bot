extends "gs_bot_brain_marks.gd"

## GSBotBrain's part that leaves its row with the mind between thinks ([code]GSSimBotRows[/code], by GSBotThinkAll.run_rows).
## A think script has no part in answers with a mark: its intent stays in the mind until [method _settle] brings script's
## fields up to date for a reader or writer. A brain with script work every think writes a row each time.

## GSSimBotRows.think_rows' first value for a think the script has no part in.
const PLAIN := 3
## GSSimBotMind.row_settle's values, and where its memory begins.
const SETTLED := 71
const SETTLED_MEMORY := 41
## GSBotGoal's methods a native think answers for itself.
const GOAL_HOOKS: PackedStringArray = ["strays", "presses_on"]

## What a subclass may replace of a dead bot's think.
const DEAD_HOOKS: PackedStringArray = ["think", "_dead", "_row_end", "_forget_target", "_body_out"]

## Thinks of every brain that never reached script, for a suite.
static var rows_plain := 0

# Whether the mind's row serves the next think, and whether script is behind it.
var _row_kept := false
var _row_owed := false
# Whether the latest think was plain, and its intent once something asked for it.
var _row_plain := false
var _row_out: GSBotIntent = null
# Whether a dead think is this script's own (-1 not asked yet).
var _dead_plain := -1
# What the row was written from.
var _row_mind: Object = null
var _row_goal: GSBotGoal = null
var _row_goal_plain := false
var _row_dest := Vector3.INF
var _row_face := Vector3.INF
var _row_urgent := false
static var _job_told := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var _row_job := false
var _row_roles := -1
var _row_radius := NAN
var _row_focus := NAN
var _row_world := 0
var _row_fov := NAN
var _row_sight := NAN
var _row_through := false


# hot-script: writes a row anew, only when GSSimBotSeats.rows_due says it may have changed
## Readies the mind's row for a think at [param now], kept or new; false when [method think] must think. [param row] and
## [param more]: driver's scratch; [param per_world]: as [method batch_row] has it, the world's instance id at 4.
func row_ready(me: GSBotContact, world: GSBotWorld, now: float, per_world: PackedInt64Array, drops: GSBotWorld.DropTable,
		row: PackedFloat64Array, more: PackedFloat64Array) -> bool:
	_row_sync()
	_row_plain = false
	_row_out = null
	if _row_kept and me != null and _row_holds(me, world, now, per_world, drops):
		return true
	if not batch_row(me, world, now, per_world, row, 0, false):
		return false
	var p := settings.profile
	_me_id = me.id
	_row_mind = _mind
	_row_world = per_world[4]
	_row_dest = goal.dest
	_row_face = goal.face
	_row_urgent = goal.urgent
	_row_fov = p.fov
	_row_sight = p.sight
	_row_through = p.through_walls >= 0.5
	if goal != _row_goal:
		_row_goal = goal
		_row_goal_plain = not GSNativeHooks.overridden(goal, GSBotGoal, GOAL_HOOKS, "the native bot row")
	_row_kept = ((_batch_looks or goal.urgent) and policy == null and _climb == null and _ride_reached < 0
			and _unstick.level == 0 and not _stranded_logged and _hear_on() and _row_goal_plain)
	more[0] = _now
	more[1] = MAX_STEP
	more[2] = _scan_turn
	more[3] = id
	more[4] = 1.0 if pickup._held == _mind else 0.0
	more[5] = goal.leash
	more[6] = _fight_since
	more[7] = _fight_last
	_row_marks = _marks_ok(world, per_world[4])
	if _row_marks:
		row[31] = int(row[31]) | O_MARKS
	if _mind.row_load(row, 0, more, goal.anchor, _fight_spot, _row_kept):
		_row_job_begin(me, world, p, per_world)
		return true
	_row_kept = false
	return false


# hot-script: part of writing a row anew, only when GSSimBotSeats.rows_due says it may have changed
## Hands the row's mind the job to plan from now on, where the tick has given it the objective.
func _row_job_begin(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, per_world: PackedInt64Array) -> void:
	_row_job = world.objective != null and _batch_looks and _job_rides(per_world)
	if not _row_job:
		return
	_row_roles = per_world[5]
	_row_radius = p.defend_radius
	_row_focus = p.objective_focus
	var g := goal
	_job_told[0] = GOAL_KINDS.find(g.kind)
	_job_told[1] = g._free_until
	_job_told[2] = g._hold_until
	_job_told[3] = g._next
	_job_told[4] = g._offset
	_job_told[5] = p.defend_radius
	_job_told[6] = p.objective_focus
	_mind.row_job(maxi(GOAL_ROLES.find(world.objective.role_of(me.id)), 0), _job_told)


# hot-script: mirrors a job the mind planned, once every GSBotGoal.REPLAN a bot
## Takes the plan at [param k] in [param r] (GSSimBotSeats.row_jobs) into [member goal], before [method row_take].
func row_jobbed(r: PackedFloat64Array, k: int, objective: GSBotObjective) -> void:
	var g := goal
	var seat := g.row_seat
	g.row_seat = null  # the mind has all of this already: the seat holds
	if objective.active:
		g.role = objective.role_of(_me_id)
	g.kind = GOAL_KINDS[int(r[k + 1])]
	g.urgent = r[k + 2] != 0.0
	g.dest = Vector3(r[k + 3], r[k + 4], r[k + 5])
	g.anchor = Vector3(r[k + 6], r[k + 7], r[k + 8])
	g.leash = r[k + 9]
	g.face = Vector3(r[k + 10], r[k + 11], r[k + 12])
	g._free_until = r[k + 13]
	g._hold_until = r[k + 14]
	g._next = r[k + 15]
	g.row_seat = seat
	_row_dest = g.dest
	_row_face = g.face
	_row_urgent = g.urgent
	goals_native += 1


# native-twin: GSSimBotSeats.rows_due
## Whether everything the row and the mind were handed is still so. What moves with the body, the mind reads itself.
func _row_holds(me: GSBotContact, world: GSBotWorld, now: float, per_world: PackedInt64Array, drops: GSBotWorld.DropTable) -> bool:
	if (not me.alive or not _was_alive or _mem_dirty or policy != null or _mind != _row_mind or aim._n != _mind
			or aim.settings != settings or per_world[4] != _row_world):
		return false
	if (_body_mind != _mind or tricks._held != _mind or _unstick._held != _mind or _glance_held != _mind or _road_dirty
			or (style.active and style._home != _mind)):
		return false
	if goal != _row_goal or goal.dest != _row_dest or goal.face != _row_face or goal.urgent != _row_urgent:
		return false
	var p := settings.profile
	if _row_job:
		if per_world[5] != _row_roles or p.defend_radius != _row_radius or p.objective_focus != _row_focus:
			return false
	elif world.objective != null and goal.due(now):
		return false
	if (me.id != _rules_id or me.team != _rules_team or settings != _rules_settings or settings.revision != _rules_rev
			or style.rev != _rules_style or p.aim_error != _rules_error or me.weapon_class != style._held_name
			or settings.style_stamp() != style._table_stamp or tricks.slide_speed != _think_slide):
		return false
	# By value, as [method _calm_ready] does.
	var turn := aim.settings.profile
	if (p.fov != _row_fov or p.sight != _row_sight or (p.through_walls >= 0.5) != _row_through or p.memory != _calm_memory
			or p.glance != _calm_glance or turn.prediction != _calm_prediction or turn.turn_smooth != _calm_smooth
			or turn.turn_rate != _calm_rate):
		return false
	if _batch_picks and p.map_knowledge != _picks_knowledge:
		return false
	if world.sight_far != _lod_far or world.sight_far_reuse != _lod_reuse:
		return false
	if not _batch_looks:
		return true
	if pickup != _errand_pickup or pickup._held != _mind or pickup.hold_time != _errand_hold or drops == null or not _floor_sync(drops):
		return false
	return pickup._hand_to(_mind, me, world)  # it has the errand: only the body and the world it asks about


# hot-script: a dead bot's intent, the last view held; there is nothing to decide
## [method think] for a dead bot: its intent anew once a whole think found it dead, null while it needs that think.
func row_dead(now: float) -> GSBotIntent:
	if _dead_plain < 0:
		_dead_plain = 0 if GSNativeHooks.overridden(self, _stock_script(), DEAD_HOOKS, "a dead bot's intent") else 1
	if (_was_alive or _dead_plain == 0 or GSBotClock.on or target_id != -1 or _last_seen_pos != Vector3.INF
			or _last_seen_at != -INF):
		return null
	_now = now
	var out := GSBotIntent.new()
	out.state = &"dead"
	out.yaw = aim.yaw
	out.pitch = aim.pitch
	last = out
	return out


# hot-script: finishes a think the native decision handed back to script
## Takes the call's answer from [param k] on in [param r]. The intent when script had a part in the think; null for a plain
## one ([method row_plain], its intent is [method row_intent]) and for one that did not run (call [method think]).
func row_take(me: GSBotContact, world: GSBotWorld, now: float, senses: Object, r: PackedFloat64Array, k: int) -> GSBotIntent:
	if int(r[k]) == PLAIN:
		_row_owed = true
		_row_plain = true
		batched += 1
		rows_plain += 1
		return null
	_row_sync()
	_row_plain = false
	_row_out = null
	_settle()
	if not _row_marks or int(r[k]) != 2:
		return batch_take(me, world, now, senses, r, k)
	if int(r[k + 2]) & E_ENGAGED and style.active:
		style._rng._counter = int(r[k + 17])  # the mind drew the engagement's rolls
	_marks_told = true
	var out := batch_take(me, world, now, senses, r, k)
	_marks_told = false
	return out


# hot-script: hands a checked row to GSSimBotSeats.row_seat, only after a change
## Seats this bot at [param at] in [param seats] (GSSimBotSeats) after [method row_ready] said yes: while nothing the row
## was made from is written again, its next thinks do not ask script. [param vouched] false asks every time.
func row_sit(seats: Object, at: int, me: GSBotContact, vouched: bool) -> void:
	if _row_seat == null:
		_row_seat = ClassDB.instantiate(&"GSSimBotSeat")
	var seat := _row_seat
	if me.row_seat != null and me.row_seat != seat:
		me.row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; a body changing brains
	me.row_seat = seat
	aim.row_seat = seat
	tricks.row_seat = seat
	pickup.row_seat = seat
	_unstick.row_seat = seat
	style.row_seat = seat
	goal.row_seat = seat
	seats.call(&"row_seat", at, seat, _mind, me.id, me.team, _row_kept and vouched, goal._next, _batch_looks)  # perf-lint: allow dynamic_call an optional native class; only on a change


# hot-script: the audit of GSSimBotSeats, off outside a suite
## Whether a bot its seat vouched for would have had to write a new row, for [member GSBotThinkAll.audit].
func row_stale(me: GSBotContact, world: GSBotWorld, now: float, per_world: PackedInt64Array, drops: GSBotWorld.DropTable) -> bool:
	return not (_row_kept and _row_holds(me, world, now, per_world, drops))


# hot-script: only when script asks after plain thinks; the thinks themselves are GSSimBotSeats.think_due
## Learns of the plain thinks GSBotThinkAll did not tell this brain of.
func _row_sync() -> void:
	if _row_seat == null or _row_mind == null:
		return
	if int(_row_mind.call(&"row_told")) > 0:  # perf-lint: allow dynamic_call an optional native class; only for a reader
		_row_owed = true
		_row_plain = true
		_row_out = null


# hot-script: one read for a script reader; the mind holds the answer
func roam_target() -> Vector3:
	_row_sync()
	return _row_mind.row_waypoint() if _row_owed and _batch_picks else _waypoint


# hot-script: one flag for a script reader; the mind holds the answer
## Whether the latest think was the mind's alone.
func row_plain() -> bool:
	_row_sync()
	return _row_plain


# hot-script: unpacks a plain intent for a script reader; GSSimRosterBots.push reads it natively
## The intent of the latest think when it was plain, else null. The same object until the next think.
func row_intent() -> GSBotIntent:
	_row_sync()
	if not _row_plain or _row_out != null:
		return _row_out
	var r: PackedFloat64Array = _row_mind.row_intent()
	if r.size() != 7:
		return null
	var out := GSBotIntent.new()
	out.yaw = r[0]
	out.pitch = r[1]
	out.move = Vector2(r[2], r[3])
	var buttons := int(r[4])
	out.fire = buttons & P_FIRE != 0
	out.crouch = buttons & P_CROUCH != 0
	out.jump = buttons & P_JUMP != 0
	out.walk = buttons & P_WALK != 0
	out.air_jump = buttons & P_AIR_JUMP != 0
	out.use = buttons & P_USE != 0
	var state := int(r[5])
	out.state = goal.kind if state == 0 and goal.dest != Vector3.INF else B_STATES[state]
	out.target_id = int(r[6])
	_row_out = out
	last = out
	return out


# hot-script: only for a reader of the last intent, never for a plain think
func _tell_last() -> void:
	_row_sync()
	if _row_plain and _row_out == null:
		row_intent()


## Ends the mind's keeping of the row: script's fields as of the latest think, and no plain intent left to read.
func _row_end() -> void:
	_settle()
	_row_plain = false
	_row_out = null


# hot-script: copies the mind back to script fields, only when script joins a think
## Brings script's fields up to the last plain think, and has the next think write a new row. Call it before reading or
## writing what a think changes.
func _settle() -> void:
	_row_sync()
	_row_kept = false
	_row_touch()
	if not _row_owed:
		return
	_row_owed = false
	if _row_plain and _row_out == null:
		row_intent()  # for describe()
	var r: PackedFloat64Array = _row_mind.row_settle()
	if r.size() != SETTLED:
		return
	_now = r[0]
	_batch_dt = r[1]
	var options := int(r[2])
	_batch_blind = options & O_BLIND != 0
	_batch_looks = options & O_FETCH != 0
	_batch_ways = options & O_WAYS != 0
	if options & O_PICKS:
		_waypoint = _row_mind.row_waypoint()
	_scan_turn = int(r[3])
	aim.yaw = r[4]
	aim.pitch = r[5]
	_rng._counter = int(r[6])
	if int(r[7]) & 2:
		_settle_marks(_row_mind)
	if int(r[7]) & 1:
		style.told(r[8], r[9], 0.0)
	_scene = B_SCENES[int(r[10])]
	_scene_up = r[11]
	_last_seen_vel = Vector3(r[12], r[13], r[14])
	_fight_spot = Vector3(r[15], r[16], r[17])
	_fight_since = r[18]
	_fight_last = r[19]
	if r[20] != 0.0:
		pickup.cancel()
	_settle_road(int(r[21]), r[22] != 0.0)
	_settle_counts(r)
	_settle_memory(r)


## The route asked for last ([param asked]) and the corners [param passed] on it since.
func _settle_road(passed: int, asked: bool) -> void:
	if asked:
		var road: Array = _row_mind.row_road()  # perf-lint: allow untyped_array goal, corners and rides, from the mind
		if road.size() == 3:
			_route_goal = road[0]
			_route = road[1]
			_route_rides = road[2]
			_road_mind = _row_mind
			_road_goal = _route_goal
			_road_dirty = false
	if passed > 0:
		_route = _route.slice(passed)
		_route_rides = _route_rides.slice(passed)


func _settle_counts(r: PackedFloat64Array) -> void:
	var thinks := int(r[23])
	senses_native += thinks
	bodies_native += thinks
	styles_native += int(r[24])
	fights_native += int(r[25])
	fights_going += int(r[26])
	calms_native += int(r[27])
	calms_acted += int(r[28])
	recalls_native += int(r[29])
	roams_native += int(r[30])
	fetches_native += int(r[31])
	looks_native += int(r[32])
	routes_native += int(r[33])
	corners_native += int(r[34])
	tricks.count_all(r, 35)


## [method _memory_row], the other way. The mind has these already, so they are not marked as script's writes.
func _settle_memory(r: PackedFloat64Array) -> void:
	var m := SETTLED_MEMORY
	target_id = int(r[m])
	_visible = r[m + 1] != 0.0
	_blind_until = r[m + 2]
	_hurt_pending_at = r[m + 3]
	_hurt_pending_from = Vector3(r[m + 4], r[m + 5], r[m + 6])
	_hurt_at = r[m + 7]
	_hurt_from = Vector3(r[m + 8], r[m + 9], r[m + 10])
	_heard_seq = int(r[m + 11])
	_heard_at = r[m + 12]
	_heard_pos = Vector3(r[m + 13], r[m + 14], r[m + 15])
	_chase_sound = r[m + 16] != 0.0
	_last_seen_at = r[m + 17]
	_last_seen_pos = Vector3(r[m + 18], r[m + 19], r[m + 20])
	_lost_at = r[m + 21]
	_peeking = r[m + 22] != 0.0
	_chase_lost = r[m + 23] != 0.0
	_grenade_ready = r[m + 24] != 0.0
	_known_enemy = Vector3(r[m + 25], r[m + 26], r[m + 27])
	aim.target_id = int(r[m + 28])
	aim.last_seen_at = r[m + 29]
