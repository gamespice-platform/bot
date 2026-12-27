class_name GSBotBrain
extends "gs_bot_brain_rows.gd"

## One bot's decisions: whom it sees, where it looks, when it pulls the trigger and how it
## moves, as a [GSBotIntent] each tick.
##
## [b]Built to look like a person, not to win.[/b] The four things that make a bot read as a
## machine are the four this models before anything else:
##
## [codeblock]
## 1. seeing through walls      it sees only inside its view cone, past a line-of-sight test
##                              the world answers; anything else it can only hear
## 2. reacting on the tick      bot_reaction, plus bot_notice for somebody off to the side;
##                              half of it for a target it was already pre-aiming
## 3. snapping its aim          the view turns at most bot_turn_rate, closing smoothly
##                              (bot_turn_smooth) and tracking motion only as well as
##                              bot_prediction lets it
## 4. hitting the first shot    aim starts bot_aim_error off, settles by half every
##                              bot_aim_settle seconds to bot_aim_floor, and a hit adds
##                              bot_flinch back
## [/codeblock]
##
## Then the fight itself: a preferred range, strafing that changes direction irregularly,
## bursts at range and a held trigger up close, standing still or crouching for a long burst,
## backing out when badly hurt, pre-aiming and re-peeking a corner a target went behind, a
## grenade at somebody who just took cover, turning to a gunshot or to whoever hit it, and
## roaming toward where it last knew of an enemy. Every one of those is a [GSBotProfile] field.
## The first four are [GSBotAim], which a game with decisions of its own uses by itself.
##
## [b]Pure.[/b] It reads a [GSBotContact] for itself and a [GSBotWorld], and returns an
## intent; it moves nothing. Its randomness is a [GSRandomStream] seeded from [member id], so
## two runs of the same inputs play the same bot, which is what lets a suite hold a bot still.
##
## [codeblock]
## var brain := GSBotBrain.new(bot_id, GSBotSettings.of(game))
## var intent := brain.think(me, world, now)
## intent.write_move(move_command)
## intent.write_fire(fire_command)
## [/codeblock]

## Per-phase microseconds of [method think] while [member phase_timers] is on: [constant PHASES] (bb_*), then the world queries asked (bq_*); [member phase_calls] counts laps and queries.
## Each brain times into its own [GSBotClock], so worker-thread brains time too; the caller of threaded thinks calls [method merge_phases] on the main thread after the join.
## Off by default (each lap is two clock reads). A profile tool turns it on, reads, then clears [member phase_us].
static var phase_timers := false:
	set(v):
		phase_timers = v
		GSBotClock.on = v
const PHASES: Array[StringName] = [&"bb_setup", &"bb_perceive", &"bb_hear", &"bb_goal", &"bb_act", &"bb_tricks", &"bb_unstick",
		&"bq_sight", &"bq_route", &"bq_ladder", &"bq_walkable", &"bq_waypoints", &"bq_wall", &"bq_sounds", &"bq_drops", &"bq_projectile",
		&"ba_fight", &"ba_fight_io", &"ba_style", &"ba_search", &"ba_listen", &"ba_roam", &"ba_pickup", &"ba_walk", &"ba_toward", &"ba_turn"]
static var phase_us := _zeros()
static var phase_calls := _zeros()

static var _held_known := -1
## [method par_ready]'s list for [method GSBotWorld.senses] when a contact table answers it (the list is not read).
const _NO_CONTACTS: Array = []
static func _zeros() -> PackedInt64Array:
	var a := PackedInt64Array()
	a.resize(GSBotClock.SLOTS)
	return a


func _init(p_id: int = 0, p_settings: GSBotSettings = null) -> void:
	id = p_id
	settings = p_settings if p_settings != null else GSBotSettings.new()
	aim = GSBotAim.new(p_id, settings)
	_rng = GSRandomStream.new(p_id).stream(&"gs_bot")  # a seed key, not a name: renaming it reshuffles every bot
	aim._set_brain_key(_rng._key)
	_mind = aim._n
	_unstick = GSBotUnstick.new(_rng)
	style = GSBotStyle.new(p_id)
	goal = GSBotGoal.new(p_id)
	_unstick.clock = _clock
	style.clock = _clock
	goal.clock = _clock
	pickup.clock = _clock
	tricks.clock = _clock
	aim.clock = _clock


## Gets this brain ready to think on a worker thread this tick; call it on the main thread after the world's contacts are in
## ([member GSBotWorld.contacts_version] bumped) and before [method think]. The native mind takes a handle on the world's packed sight scan
## (a worker must not bind it while others do). Where native objects may not leave the main thread (the web) none is taken: think there.
func par_ready(world: GSBotWorld) -> void:
	_held_version = -1
	_mt_key = PackedFloat64Array()
	if phase_timers:
		_clock.fold(phase_us, phase_calls)
	if world == null or not _held_available():
		return
	# With a contact table the senses load from its rows and never read the list: asking contacts() here wrote every
	# row's view object each tick (the table's lazy sync) for nobody. A reader that wants a view still syncs its own.
	var senses := world.senses(world.contacts() if world.table() == null else _NO_CONTACTS)
	if senses == null:
		return
	_mind.hold_senses(senses)
	_held_version = world.contacts_version


## What this bot does this tick.
func think(me: GSBotContact, world: GSBotWorld, now: float) -> GSBotIntent:
	_row_end()
	if phase_timers:
		_clock.start()
	var p := settings.profile
	var dt := 0.0 if is_nan(_now) else clampf(now - _now, 0.0, MAX_STEP)
	_now = now
	var out := GSBotIntent.new()

	if me == null or not me.alive:
		return _dead(out)
	if not _was_alive:
		_respawned()

	aim.view_from(me.view_yaw, me.view_pitch)
	style.refresh(me, settings)
	_aim_styled()

	if world != null:
		world.prune_sight_blockers(now)
	# With a contact table the rows are read instead, and a body's object only where one is kept.
	var all := world.contacts() if world != null and world.table() == null else []
	if phase_timers:
		_clock.lap(0)
	var seen: GSBotContact = null
	if _sense_can(world) and _sense(me, world.senses(all), world, p, now):
		seen = _sensed
		_sensed = null
	else:
		_body_out()
		_notice_hurt(now)
		seen = _perceive(me, all, world, p, now)
	if phase_timers:
		_clock.lap(1)
	if world != null:
		_hear(me, all, world, p, now)
		if phase_timers:
			_clock.lap(2)
		if world.objective != null and goal.due(now):
			_plan_goal(me, world, p, now)
	if phase_timers:
		_clock.lap(3)
	var did := _think_native(me, seen, world, p, now, dt, out)
	if did == T_SCRIPT:
		_body_out()
		_act(me, seen, world, p, now, dt, out)
	return _finish(me, world, p, now, dt, did, out)


func _clock_fold() -> void:
	_clock.fold(phase_us, phase_calls)


func _act(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> void:
	# A carrier runs home, an attacker keeps going for the flag and a defender keeps to its post rather than chase
	# what it lost or heard: an attacker that went after every shot it heard never got past midfield (cp-orange-x3).
	var tethered := goal.urgent or goal.strays(me.position) or goal.presses_on()

	_scene = &"roam"
	_scene_up = 0.0
	var quiet := seen == null and _quiet(now, p)
	if not quiet:
		pickup.cancel()
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	if seen != null:
		_fight(me, seen, world, p, now, dt, out)
		if t:
			GSBotClock.add(_clock, GSBotClock.A_FIGHT, t)
		if style.active and not (goal.urgent or goal.presses_on()):
			var t_style := Time.get_ticks_usec() if t else 0
			if not _style_fight_native(me, seen, world, now, out):
				style.after_fight(self, me, seen, world, now, dt, out)
			if t_style:
				GSBotClock.add(_clock, GSBotClock.A_STYLE, t_style)
	elif _calm_native(me, world, p, now, dt, out, tethered):
		pass
	elif style.active and _lead(me, world, now, dt, out, not tethered and goal.dest == Vector3.INF):
		pass
	elif not tethered and not quiet and _recall(me, world, p, now, dt, out):
		pass
	else:
		t = Time.get_ticks_usec() if t else 0
		_roam(me, world, p, now, dt, out)
		if t:
			GSBotClock.add(_clock, GSBotClock.A_ROAM, t)


## [method GSBotStyle.lead], timed as ba_style.
func _lead(me: GSBotContact, world: GSBotWorld, now: float, dt: float, out: GSBotIntent, free: bool) -> bool:
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	var native := _style_lead_native(me, world, now, dt, out, free)
	var led := native > 0 if native >= 0 else style.lead(self, me, world, now, dt, out, free)
	if t:
		GSBotClock.add(_clock, GSBotClock.A_STYLE, t)
	return led


func _dead(out: GSBotIntent) -> GSBotIntent:
	_was_alive = false
	_body_out()
	_forget_target()
	tricks.reset()
	out.state = &"dead"
	out.yaw = aim.yaw
	out.pitch = aim.pitch
	last = out
	return out


# A respawn: a new life starts with no target, no plan and the view the spawn gave.
func _respawned() -> void:
	_was_alive = true
	_body_out()
	_forget_target()
	_waypoint = Vector3.INF
	_route_goal = Vector3.INF
	_ride_reached = -1
	_climb = null
	_heard_at = -INF
	_hurt_at = -INF
	_hurt_pending_at = INF
	_mem_dirty = true
	goal.reset()
	style.respawn(settings)


## Adds the clocks of [param brains] (that thought on worker threads this tick) into [member phase_us] and
## [member phase_calls]; call it on the main thread after the join, once a tick. A no-op while [member phase_timers] is off.
static func merge_phases(brains: Array) -> void:
	if not phase_timers:
		return
	for b: Variant in brains:
		var brain := b as GSBotBrain
		if brain != null:
			brain._clock.fold(phase_us, phase_calls)


## The game's rider is done with a ride ([member GSBotIntent.ride]): [param arrived] or not, the
## route is asked for again from where the bot is now, because a ride lands anywhere on the far
## platform (or, failing, wherever the pit sent it).
func ride_ended(_arrived: bool) -> void:
	_settle()
	_route_goal = Vector3.INF
	_route = PackedVector3Array()
	_route_rides = PackedInt32Array()
	_unstick.reset()


## Being hit. [param from] is where the shot came from (INF when unknown).
func hurt(from: Vector3, now: float) -> void:
	_settle()
	_mem_dirty = true
	aim.hurt()
	if from != Vector3.INF and settings.profile.hurt_delay > 0.0:
		_hurt_pending_from = from
		_hurt_pending_at = now + settings.profile.hurt_delay * (0.6 + 0.8 * _rng.next_unit())
	elif from != Vector3.INF:
		_hurt_from = from
		_hurt_at = now
		_known_enemy = from


## Flashed: sees nothing for [param seconds] (hearing and pain still work). [param from] is where the
## flash went off, so the bot turns toward it afterwards (INF when unknown).
func blind_for(now: float, seconds: float, from: Vector3 = Vector3.INF) -> void:
	_settle()
	_mem_dirty = true
	_blind_until = maxf(_blind_until, now + seconds)
	if from != Vector3.INF:
		_known_enemy = from


func is_blind(now: float) -> bool:
	return now < _blind_until


## The current or last engagement, for a suite: when the target was first seen, when the bot
## could first fire, when it first did, and how far off the target its view was then.
func engagement() -> Dictionary:
	_settle()
	var out := aim.engagement()
	out["aim_error_deg"] = aim.error_deg(_now if not is_nan(_now) else 0.0)
	return out


# --- Seeing ---------------------------------------------------------------------

func _perceive(me: GSBotContact, all: Array, world: GSBotWorld, p: GSBotProfile, now: float) -> GSBotContact:
	_mem_dirty = true
	if now < _blind_until:
		if _visible:
			_lose(p, now)
		return null
	if _scan_waits(world):
		_scan_turn += 1
		return null
	_scan_turn += 1
	_me_id = me.id
	var eye := me.eye()
	var half := p.fov * 0.5
	var through := p.through_walls >= 0.5 or world == null
	# The native mind scans, keeps or picks and asks sight in one call over the world's packed bodies.
	# On a worker the world hands out no scan; the mind then reads the one [method par_ready] held.
	var senses := world.senses(all) if world != null else null
	var held := senses == null and world != null and _held_version >= 0 and _held_version == world.contacts_version
	var chosen: GSBotContact = null
	if senses != null or held:
		var los := world.sight_callable()
		_lod_sync(world)
		var flags := (1 if _visible else 0) | (2 if through else 0) | (4 if world.pair_sight_on() else 0)
		var r: PackedInt32Array
		if held:
			r = _perceive_held_mt(me.id, me.team, eye, half, p.sight, flags, now, world.sight_stamp(), los)
		else:
			r = _mind.perceive(senses, me.id, me.team, eye, aim.yaw, aim.pitch, half, p.sight, target_id, flags, now, world.sight_stamp(), los)
		if r.size() == 2:
			if r[1] != 0:
				_target_down()
			if r[0] >= 0:
				chosen = world.sensed_at(r[0])

	if chosen == null:
		if _visible:
			_lose(p, now)
		return null

	if aim.engage(chosen.id, eye, chosen.aim_point(), now):
		# A new engagement: how this fight will go, rolled once.
		_roll_stop = _rng.next_unit() < p.stop_to_shoot + style.stop_b
		_roll_crouch = _rng.next_unit() < p.crouch + style.crouch_b
		_roll_cover = _rng.next_unit() < p.cover
		if p.hesitate > 0.0:
			_hesitate_until = now + p.hesitate * (0.3 + 0.7 * _rng.next_unit())
		style.engage()
		if GSLog.enabled(GSLog.Level.TRACE, CHANNEL):
			GSLog.trace(CHANNEL, "bot acquires a target", {"bot": id, "target": chosen.id})  # perf-lint: allow alloc behind GSLog.enabled

	_visible = true
	target_id = chosen.id
	_last_seen_pos = chosen.position
	_last_seen_vel = chosen.velocity
	_last_seen_at = now
	_known_enemy = chosen.position
	return chosen


## [method _hear]'s loop in the native mind. False when it cannot (no packed bodies for the sources'
## teams, or sound rows out of step): the sounds wait for the next think.
func _hear_native(me: GSBotContact, all: Array, world: GSBotWorld, p: GSBotProfile, now: float, newest: int) -> bool:
	var senses := world.senses(all)
	if senses == null and not (_held_version >= 0 and _held_version == world.contacts_version):
		return false
	var rows := world.sound_rows()
	if rows.is_empty():
		return false
	var here := me.position
	var io := _hear_io
	_hear_io = PackedFloat64Array()  # one owner, so the writes below do not copy
	if io.size() != 10:
		io.resize(10)
	io[0] = _heard_seq
	io[1] = now
	io[2] = here.x
	io[3] = here.y
	io[4] = here.z
	io[5] = p.hearing
	io[6] = me.id
	io[7] = me.team
	io[8] = p.aggression + style.aggression_b
	io[9] = _rng._counter
	_hear_io = io
	var r: PackedFloat64Array = _mind.hear(senses, rows, io)
	if r.size() != 6:
		return false
	_heard_seq = newest
	_rng._counter = int(r[5])
	if r[0] != 0.0:
		_heard_pos = Vector3(r[1], r[2], r[3])
		_heard_at = now
		_chase_sound = r[4] != 0.0
		_known_enemy = _heard_pos
	return true


## Whether the gs_sim extension's GSSimBotMind can perceive on a worker over a held scan (hold_senses,
## perceive_held) and its objects may be called off the main thread at all (worker_safe: not on the web).
static func _held_available() -> bool:
	if _held_known < 0:
		_held_known = 0
		if ClassDB.class_exists(GSBotAim.MIND_CLASS) and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"perceive_held") \
				and ClassDB.class_has_method(GSBotAim.MIND_CLASS, &"worker_safe") \
				and ClassDB.class_call_static(GSBotAim.MIND_CLASS, &"worker_safe"):
			_held_known = 1
	return _held_known == 1


# --- Hearing --------------------------------------------------------------------

func _hear(me: GSBotContact, all: Array, world: GSBotWorld, p: GSBotProfile, now: float) -> void:
	var newest := world.last_sound()
	if newest == _heard_seq:
		return
	_mem_dirty = true
	_hear_native(me, all, world, p, now, newest)


# --- Doing ----------------------------------------------------------------------

func _fight(me: GSBotContact, c: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, out: GSBotIntent) -> void:
	_fight_act(me, c, world, p, now, dt, out)
