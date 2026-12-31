class_name GSBotAim
extends RefCounted

## A bot's eyes and trigger finger: how it turns its view, how far off its aim is, when it may
## shoot. The part of [GSBotBrain] a game with its own decisions uses on its own.
##
## [b]Why it is separate.[/b] Most games here already decide what their bots do (a stand-in
## that revives friends, a hunter that sweeps a room, a runner that follows a course), and
## what made all of them read as machines was the same few lines: the view set straight onto
## the target every tick, a sine-wave wobble for aim error, and a trigger held from the tick
## the target appeared. This is those lines done once, read from the same
## [GSBotSettings] as the brain, so `bot_difficulty` moves every game's bots the same way:
##
## [codeblock]
## var aim := GSBotAim.new(bot_id, GSBotSettings.of(game))
## aim.view_from(state.yaw, state.pitch)                  # the view going into the tick
## if aim.engage(zombie_id, eye, chest, now):             # a new target: reaction starts
##     pass
## var view := aim.track(eye, chest, zombie_velocity, now, dt)
## command.yaw = view.x; command.pitch = view.y
## fire = aim.trigger(now, eye.distance_to(chest))        # reacted, on aim, in range, bursts
## [/codeblock]
##
## Everything is in the command's degrees: yaw 0 looks down -Z, positive turns left.

# No log channel: arithmetic over the settings. The brain logs decisions.




## Asked again for the same target within this many seconds, the engagement simply goes on: a
## caller engages every tick it sees the target, and a game ticking 20 times a second must not
## look like a new sighting each time.
const CONTINUE_WINDOW := 0.25

## Within this many seconds of losing a target, seeing it again continues the engagement:
## the error keeps settling and the reaction is halved, which is what a held angle is.
const RESUME_WINDOW := 1.5

## The native seat of the brain this serves (GSSimBotSeat), told of every write its row was made from; null without one.
var row_seat: Object = null

var settings: GSBotSettings = null:
	set(value):
		if value != settings:
			settings = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change

## Optional `func(eye: Vector3, point: Vector3, velocity: Vector3) -> Vector3` returning the point to
## aim at (lead and drop). Unset (the default) keeps the plain aim; see [GSBotAimSolver].
var aim_solver: Callable = Callable()

## The view, command degrees. The caller syncs it with [method view_from] each tick.
var yaw: float = 0.0
var pitch: float = 0.0

## Whom it is engaged with, or -1.
var target_id: int = -1

var react_at: float = INF
var engaged_at: float = -INF
var seen_at: float = NAN
var last_seen_at: float = -INF
var first_shot_at: float = NAN
var first_shot_error: float = NAN

## Scales a [GSBotStyle] puts on bot_max_range and on bursts (longer bursts, shorter pauses
## above 1). 1 leaves the profile as it is.
var reach_k: float = 1.0
var burst_k: float = 1.0
var _rng: GSRandomStream = null
## The owning brain's profile clock ([GSBotClock]): [method turn_to] times into its ba_turn. Null: untimed.
var clock: GSBotClock = null

## GameSpice Sim's class that holds this aim's private state and does its arithmetic (and the brain's fight step).
const MIND_CLASS := &"GSSimBotMind"


## The native mind holding the private state: the error, the flick, the flinch, the burst and the aim stream's counter.
var _n: Object = null:
	set(value):
		if value != _n:
			_n = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change

## The solver the mind holds.
var _solver_had: Callable = Callable()


func _init(id: int = 0, p_settings: GSBotSettings = null) -> void:
	settings = p_settings if p_settings != null else GSBotSettings.new()
	_rng = GSRandomStream.new(id).stream(&"gs_bot_aim")  # a seed key, not a name: renaming it reshuffles every bot
	_n = ClassDB.instantiate(MIND_CLASS)
	_n.set_keys(_rng._key, 0)


## The brain's own stream key, for the native fight step ([GSBotBrain] sets it).
func _set_brain_key(key: int) -> void:
	_n.set_keys(_rng._key, key)


## The view going into this tick, from the body.
func view_from(p_yaw: float, p_pitch: float) -> void:
	if not is_nan(p_yaw):
		yaw = p_yaw
		# A caller that sets only the yaw leaves the pitch NaN: look level rather than poison the forward.
		pitch = 0.0 if is_nan(p_pitch) else p_pitch


## Commits to [param id] at [param point], seen from [param eye]. True when this starts a new
## engagement (the reaction clock starts); false when it continues the current one or resumes
## one lost within [constant RESUME_WINDOW].
func engage(id: int, eye: Vector3, point: Vector3, now: float) -> bool:
	return _n.aim_engage(self, id, eye, point, now)


## Lets the target go (out of sight, dead, or something else matters more).
func release() -> void:
	_n.release()


## Forgets the target entirely: the next sight of it is a new engagement.
func forget() -> void:
	target_id = -1
	last_seen_at = -INF
	_n.forget()


## A hit: the aim gets worse for a moment.
func hurt() -> void:
	_n.hurt(settings.profile.flinch)


## Turns the view onto [param point] (the target's chest, say) as the settings allow, with
## the engagement's aim error, and returns the new (yaw, pitch). [param velocity] is the
## target's; [param projectile_speed] is 0 for a hitscan weapon.
func track(eye: Vector3, point: Vector3, velocity: Vector3, now: float, dt: float, projectile_speed: float = 0.0) -> Vector2:
	return _n.aim_track(self, eye, point, velocity, now, dt, projectile_speed)


## Turns the view toward [param point] with no aim error (looking, not shooting).
func look_at_point(eye: Vector3, point: Vector3, dt: float) -> Vector2:
	return _n.aim_look(self, eye, point, dt)


## Whether the trigger is down this tick: reacted, the view on its aim (within bot_fire_cone),
## within bot_max_range, and in a burst beyond bot_burst_range. Call once a tick, after
## [method track]; [param distance] is to the target.
func trigger(now: float, distance: float) -> bool:
	return _n.aim_trigger(self, now, distance)


## Records a shot at [param point] from [param eye], for [method engagement].
func note_shot(eye: Vector3, point: Vector3, now: float) -> void:
	if is_nan(first_shot_at):
		first_shot_at = now
		first_shot_error = _n.shot_error(yaw, pitch, eye, point)


## Whether the view is within bot_fire_cone of where the bot means to aim.
func on_aim() -> bool:
	return _n.on_aim(yaw, pitch, settings.profile.fire_cone)


## Degrees of aim error now: the opening error halving every aim_settle seconds down to the
## floor, plus whatever being hit added.
func error_deg(now: float) -> float:
	var p := settings.profile
	return _n.error_deg(now, engaged_at, p.aim_floor, p.aim_settle)


## Turns the view toward [param want] (yaw, pitch): the target's own motion carried as far as
## prediction lets it, the rest closed smoothly, and the whole step no faster than turn_rate.
func turn_to(want: Vector2, dt: float) -> void:
	var t := Time.get_ticks_usec() if GSBotClock.on else 0
	_turn(want, dt)
	if t:
		GSBotClock.add(clock, GSBotClock.A_TURN, t)


func _turn(want: Vector2, dt: float) -> void:
	var p := settings.profile
	var v: PackedFloat64Array = _n.turn(yaw, pitch, want, dt, p.prediction, p.turn_smooth, p.turn_rate)
	yaw = v[0]
	pitch = v[1]


func engagement() -> Dictionary:
	return {
		"target": target_id,
		"seen_at": seen_at,
		"react_at": react_at,
		"first_shot_at": first_shot_at,
		"first_shot_error_deg": first_shot_error,
	}


## (yaw, pitch) in command degrees from [param from] toward [param to].
static func angles_to(from: Vector3, to: Vector3) -> Vector2:
	var d := to - from
	return Vector2(rad_to_deg(atan2(-d.x, -d.z)), rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length())))


func describe() -> Dictionary:
	return {"target": target_id, "yaw": snappedf(yaw, 0.1), "pitch": snappedf(pitch, 0.1), "aim_error_deg": snappedf(error_deg(0.0 if is_nan(seen_at) else seen_at), 0.01)}
