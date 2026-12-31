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
var _phase_script := GSBotBrain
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
# native-twin: GSSimBotMind.think_whole
func think(me: GSBotContact, world: GSBotWorld, now: float) -> GSBotIntent:
	return _mind.think_whole(self, me, world, now, GSBotIntent.new())


func _clock_fold() -> void:
	_clock.fold(phase_us, phase_calls)


func _dead(out: GSBotIntent) -> GSBotIntent:
	aim._n.life_dead(self, out)
	return out


# A respawn: a new life starts with no target, no plan and the view the spawn gave.
func _respawned() -> void:
	aim._n.life_respawned(self)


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


# --- Doing ----------------------------------------------------------------------
