class_name GSBotGoal
extends RefCounted

## One bot's current job in a flag or hill mode: where to go and how much else may distract it, re-planned every [constant REPLAN] seconds from the [GSBotObjective] the world holds.
## Carrying a flag: capture (run home, no pickups, fights on the move; urgent), but first return its own flag when that lies loose within NEAR_FLAG (nothing scores while it is away). Own flag dropped: return (defenders and supporters, and anybody close). Own flag carried: intercept (chase the carrier; defenders, supporters, anybody close). Attack: grab the enemy flag, or escort a teammate who has it. Support: escort a carrier, else hold the ground between the bases. Defend: patrol within bot_defend_radius of home, hold and watch the way in; does not chase a sound or a lost target beyond twice that. A hill instead: defend holds on it, attack takes it when another team has it (else hunts), support holds a ring around it facing in.
## bot_objective_focus is how often a defender or supporter keeps to its job; the rest of the time it roams a few seconds as in a free-for-all.
## An attacker never strays (a fresh one roamed back from its spawn), and anybody within [constant TAKE_RANGE] of the enemy flag lying loose takes it.

# No log channel: plans; the brain logs.

const REPLAN := 0.75
## A new destination this close to the old one keeps the old, so the route is not asked for again.
const KEEP := 3.0
## Within this of a destination the bot has arrived.
const ARRIVED := 2.0
## ...and within this of it in height: a bot on the floor under a platform is not at a spot on the platform.
const ARRIVED_HEIGHT := 1.5
## Anybody this close to their own loose flag goes for it, whatever their role.
const NEAR_FLAG := 22.0
## Anybody with a job this close to the enemy flag at home or dropped goes for it urgently: no fetch, no search, fights on the move.
## Without it an attacker 10 m from an undefended flag on cp-orange-x3 dropped its goal for a sound and walked away.
const TAKE_RANGE := 20.0
## The range of [constant TAKE_RANGE] while the bot's own flag is away: only one right at the enemy flag takes it.
const TAKE_CLOSE := 6.0
## Where a supporter with no carrier to escort holds, as a share of the way from its own base to the enemy's.
## Was 0.6: both teams' supporters then met in the middle and ground the attackers walking through them.
const SUPPORT_AT := 0.35
## How close an attacker with nobody to escort must be to its own flag, carried by an enemy, to turn back and intercept it.
## Every attacker on the map turned back for any carrier: on cp-orange-x3 (flags 113 m apart) the whole team crossed the map
## after one bot, the push on the enemy flag stopped, and the carrier met them all. Farther out an attacker keeps attacking.
const INTERCEPT_RANGE := 40.0
## An attacker at the enemy flag on its stand lifts it only once it has seen no enemy and taken no hit for this long: it fights
## the stand clear first, from [constant STANDOFF] m out. Lifted under fire, the carrier (a sidearm, slowed) died within 0.1 to 4 s
## of the stand, ten times out of ten after the opening rush, and a 25v25 on cp-orange-x3 scored once in 600 s or not at all.
const CLEAR_SEC := 1.5
## How far from the flag on its stand an attacker fights while the stand is contested: off the touch radius, inside the take range.
const STANDOFF := 7.0

var role: StringName = GSBotObjective.ROAM
## &"" when the bot has no job this moment (free roam or no objective).
var kind: StringName = &""
## The native seat of the brain this serves (GSSimBotSeat), told of every write its row was made from; null without one.
var row_seat: Object = null

var dest: Vector3 = Vector3.INF:
	set(value):
		if value != dest:
			dest = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## Carrying a flag: nothing but enemies in its face distracts it.
var urgent: bool = false:
	set(value):
		if value != urgent:
			urgent = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## Where [member leash] is measured from; INF for no leash.
var anchor: Vector3 = Vector3.INF:
	set(value):
		if value != anchor:
			anchor = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
var leash: float = INF:
	set(value):
		if value != leash:
			leash = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
## Where an arrived bot looks while it holds; INF to look about.
var face: Vector3 = Vector3.INF:
	set(value):
		if value != face:
			face = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change

var _next: float = -INF:
	set(value):
		if value != _next:
			_next = value
			if row_seat != null:
				row_seat.call(&"row_touch")  # perf-lint: allow dynamic_call an optional native class; only on a change
var _free_until: float = -INF
var _hold_until: float = -INF
var _offset: float = 0.0
## The owning brain's profile clock ([GSBotClock]); null in one made without a brain.
var clock: GSBotClock = null
## When the bot last had an enemy in sight or was hit (the brain writes it before [method plan]); -INF for never.
var threat_at: float = -INF


func _init(p_id: int = 0) -> void:
	# Spread brains over the interval so a full server does not re-plan on one tick.
	_offset = fmod(float(absi(p_id)) * 0.137, REPLAN)


func due(now: float) -> bool:
	return now >= _next


## Forgets the job (a respawn); the next think plans again.
func reset() -> void:
	kind = &""
	dest = Vector3.INF
	urgent = false
	anchor = Vector3.INF
	leash = INF
	face = Vector3.INF
	_next = -INF
	_free_until = -INF
	_hold_until = -INF


## Whether [param at] is beyond the leash: the bot should go back to its post, not chase.
func strays(at: Vector3) -> bool:
	return anchor != Vector3.INF and at.distance_to(anchor) > leash


## An attacker for the flag fights on the way at any range, shooting on the move: one that stopped to trade (at range,
## then up close, then from a style's cover) died at the enemy's spawns and a 25v25 on cp-orange-x3 stayed 0-0.
func presses_on() -> bool:
	return kind == &"grab" and dest != Vector3.INF


## Whether the bot is at [member dest] and should hold there: close on the ground plane and on the same level
## (a bot under the platform its goal is on has the right x and z and has not arrived).
func arrived(at: Vector3) -> bool:
	return dest != Vector3.INF and absf(at.y - dest.y) < ARRIVED_HEIGHT and Vector2(at.x - dest.x, at.z - dest.z).length() < ARRIVED


func plan(me: GSBotContact, objective: GSBotObjective, world: GSBotWorld, p: GSBotProfile, rng: GSRandomStream, now: float) -> void:
	_next = now + (_offset if _next == -INF else REPLAN)
	if objective == null or not objective.active:
		_clear()
		return
	role = objective.role_of(me.id)
	var team := me.team
	if objective.has_point():
		_plan_point(me, objective, world, p, rng, now)
		return
	var enemy := objective.enemy_of(team, me.position)
	if objective.carrying(me.id) >= 0:
		# With the own flag lying loose close by, touching it sends it home, and only then does the capture count (fc_ctf_require_home).
		var loose := objective.flag_at(team) if objective.has_flag(team) and objective.state_of(team) == GSBotObjective.DROPPED else Vector3.INF
		if loose != Vector3.INF and me.position.distance_to(loose) < NEAR_FLAG:
			_aim_at(&"return", loose, true)
		else:
			_aim_at(&"capture", objective.capture_for(team), true)
		return
	if _takes_flag(me, objective, enemy):
		_aim_at(&"grab", _take_spot(me, objective, world, enemy, now), true)
		return
	urgent = false
	if _recover(me, objective, enemy):
		return
	if now < _free_until or role == GSBotObjective.ROAM:
		_clear()
		return
	if role != GSBotObjective.ATTACK and rng.next_unit() < (1.0 - p.objective_focus) * 0.15:
		# A spell off the job: a person on defence wanders. An attacker keeps going: one that roamed back from its spawn never reached the flag.
		_free_until = now + 4.0 + 4.0 * rng.next_unit()
		_clear()
		return
	var escort := _teammate_carrier(objective, team, enemy, me.id)
	match role:
		GSBotObjective.ATTACK:
			if escort != Vector3.INF:
				_aim_at(&"escort", escort, false)
			elif enemy >= 0 and _musters(me, objective, world, p, rng, now, enemy):
				return
			elif enemy >= 0:
				_aim_at(&"grab", objective.flag_at(enemy), false)
			else:
				_clear()
		GSBotObjective.SUPPORT:
			if escort != Vector3.INF:
				_aim_at(&"escort", escort, false)
			elif enemy >= 0 and objective.has_flag(team):
				if kind != &"hold" or (arrived(me.position) and now >= _hold_until):
					var mid := objective.home_of(team).lerp(objective.home_of(enemy), SUPPORT_AT)
					var spot := _spot_near(world, mid, p.defend_radius, rng)
					_aim_at(&"hold", spot, false)
					_hold_until = now + 3.0 + 4.0 * rng.next_unit()
				face = objective.home_of(enemy)
			else:
				_clear()
		GSBotObjective.DEFEND:
			var home := objective.home_of(team)
			if home == Vector3.INF:
				_clear()
				return
			if kind != &"defend" or (arrived(me.position) and now >= _hold_until):
				_aim_at(&"defend", _spot_near(world, home, p.defend_radius, rng), false)
				_hold_until = now + 2.0 + 4.0 * rng.next_unit()
			anchor = home
			leash = 2.0 * p.defend_radius
			face = objective.home_of(enemy) if enemy >= 0 else Vector3.INF


## The hill: everybody near it, each role at its own distance.
func _plan_point(me: GSBotContact, objective: GSBotObjective, world: GSBotWorld, p: GSBotProfile, rng: GSRandomStream, now: float) -> void:
	urgent = false
	if now < _free_until or role == GSBotObjective.ROAM:
		_clear()
		return
	if role != GSBotObjective.ATTACK and rng.next_unit() < (1.0 - p.objective_focus) * 0.15:
		_free_until = now + 4.0 + 4.0 * rng.next_unit()
		_clear()
		return
	var hill := objective.point
	var radius := objective.point_radius
	match role:
		GSBotObjective.DEFEND:
			if kind != &"defend" or (arrived(me.position) and now >= _hold_until):
				_aim_at(&"defend", _spot_near(world, hill, radius * 0.7, rng), false)
				_hold_until = now + 2.0 + 4.0 * rng.next_unit()
			anchor = hill
			leash = maxf(2.0 * radius, p.defend_radius)
		GSBotObjective.ATTACK:
			if objective.point_owner == me.team:
				# Ours: the attackers go out and meet the next push instead of standing on it.
				_clear()
			elif kind != &"grab" or (arrived(me.position) and now >= _hold_until):
				_aim_at(&"grab", _spot_near(world, hill, radius * 0.5, rng), false)
				_hold_until = now + 2.0 + 2.0 * rng.next_unit()
		GSBotObjective.SUPPORT:
			if kind != &"hold" or (arrived(me.position) and now >= _hold_until):
				_aim_at(&"hold", _spot_near(world, hill, radius * 1.6, rng), false)
				_hold_until = now + 3.0 + 4.0 * rng.next_unit()
			face = hill


func describe() -> Dictionary:
	return {"role": role, "goal": kind, "urgent": urgent}


func _aim_at(p_kind: StringName, at: Vector3, p_urgent: bool) -> void:
	if p_kind != kind or dest == Vector3.INF or at == Vector3.INF or at.distance_to(dest) > KEEP:
		dest = at
	kind = p_kind
	urgent = p_urgent
	anchor = Vector3.INF
	leash = INF
	face = Vector3.INF


func _clear() -> void:
	kind = &""
	dest = Vector3.INF
	urgent = false
	anchor = Vector3.INF
	leash = INF
	face = Vector3.INF


## Whether [param me] is within [constant TAKE_RANGE] of [param enemy]'s flag, at home or dropped, and has a job to take it for.
func _takes_flag(me: GSBotContact, objective: GSBotObjective, enemy: int) -> bool:
	if enemy < 0 or role == GSBotObjective.ROAM or objective.state_of(enemy) == GSBotObjective.CARRIED:
		return false
	var at := objective.flag_at(enemy)
	if at == Vector3.INF:
		return false
	# With its own flag away a capture cannot count (fc_ctf_require_home): only one at the enemy flag takes it, the rest recover their own.
	var own_away := objective.has_flag(me.team) and objective.state_of(me.team) != GSBotObjective.HOME
	return me.position.distance_to(at) < (TAKE_CLOSE if own_away else TAKE_RANGE)


## Joins the recovery of the own flag (return it, or intercept its carrier) when this bot's role and the flags call for it; true when it did.
func _recover(me: GSBotContact, objective: GSBotObjective, enemy: int) -> bool:
	var team := me.team
	var own_state := objective.state_of(team) if objective.has_flag(team) else GSBotObjective.HOME
	var own_at := objective.flag_at(team)
	var near_own := own_at != Vector3.INF and me.position.distance_to(own_at) < NEAR_FLAG
	# An attacker joins the recovery when its own flag is loose, or carried within INTERCEPT_RANGE, and nobody is to be escorted
	# (with its own flag away no capture counts, fc_ctf_require_home; 32 attackers a side kept both flags loose for good),
	# and when its team's carrier already waits at the capture point (escorting it there wins nothing).
	var carrier := _teammate_carrier(objective, team, enemy, me.id)
	var waiting := carrier != Vector3.INF and carrier.distance_to(objective.capture_for(team)) < NEAR_FLAG
	var reach := own_state == GSBotObjective.DROPPED or (own_at != Vector3.INF and me.position.distance_to(own_at) < INTERCEPT_RANGE)
	var recovers := role != GSBotObjective.ATTACK or near_own or waiting or (carrier == Vector3.INF and reach)
	# A standoff: both flags carried and the team's carrier waiting at home. Defenders stay home and guard it unless the own flag
	# is loose or close; attackers go for the enemy carrier urgently, through the fight between the bases rather than into it.
	var standoff := waiting and own_state == GSBotObjective.CARRIED
	if standoff and role == GSBotObjective.DEFEND and not near_own and not reach:
		recovers = false
	if own_state != GSBotObjective.HOME and recovers and role != GSBotObjective.ROAM:
		_aim_at(&"return" if own_state == GSBotObjective.DROPPED else &"intercept", own_at, standoff and role == GSBotObjective.ATTACK)
		return true
	return false


## Where a bot taking [param enemy]'s flag goes: onto the flag, or while the flag is on its stand and the bot is under
## threat ([constant CLEAR_SEC]), a point [constant STANDOFF] m out on its own side, to fight the stand clear first.
## A loose flag is taken at once: its own team returns it with a touch.
func _take_spot(me: GSBotContact, objective: GSBotObjective, world: GSBotWorld, enemy: int, now: float) -> Vector3:
	var at := objective.flag_at(enemy)
	if objective.state_of(enemy) != GSBotObjective.HOME or now - threat_at >= CLEAR_SEC:
		return at
	var away := Vector3(me.position.x - at.x, 0.0, me.position.z - at.z)
	if away.length() < 0.5:
		away = Vector3(objective.home_of(me.team).x - at.x, 0.0, objective.home_of(me.team).z - at.z)
	if away.length() < 0.5:
		return at
	var spot := at + away.normalized() * STANDOFF
	var walk := world.walkable_near(spot) if world != null else Vector3.INF
	return walk if walk != Vector3.INF and walk.distance_to(spot) < 3.0 else spot


## An attacker of a long route waits at the staging point until its team's wave goes ([GSBotMuster]); true while it does.
func _musters(me: GSBotContact, objective: GSBotObjective, world: GSBotWorld, p: GSBotProfile, rng: GSRandomStream, now: float, enemy: int) -> bool:
	var muster := objective.muster
	if muster.ready(me.team) or not muster.before_stage(objective, me.team, me.position):
		return false
	if kind != &"hold" or dest == Vector3.INF:
		_aim_at(&"hold", _spot_near(world, muster.stage_of(objective, me.team), p.defend_radius, rng), false)
	face = objective.home_of(enemy)
	return true


## Where a teammate carrying [param enemy]'s flag is, or INF.
func _teammate_carrier(objective: GSBotObjective, team: int, enemy: int, me_id: int) -> Vector3:
	if enemy < 0 or objective.state_of(enemy) != GSBotObjective.CARRIED or objective.carrier_of(enemy) == me_id:
		return Vector3.INF
	# The carrier is on this team by construction: only a team's rival carries its flag.
	return objective.flag_at(enemy)


## A waypoint within [param radius] of [param centre] (one in five tries), else a point on a ring
## around it, put on the walkable surface when the world knows one.
func _spot_near(world: GSBotWorld, centre: Vector3, radius: float, rng: GSRandomStream) -> Vector3:
	if world != null:
		var t_way := Time.get_ticks_usec() if GSBotClock.on else 0
		var points := world.waypoints()
		if t_way:
			GSBotClock.add(clock, GSBotClock.Q_WAYPOINTS, t_way)
		if not points.is_empty():
			for i in 5:
				var point := points[rng.next_range_i(0, points.size() - 1)]
				if point.distance_to(centre) <= radius:
					return point
	var angle := rng.next_unit() * TAU
	var at := centre + Vector3(cos(angle), 0.0, sin(angle)) * radius * (0.3 + 0.5 * rng.next_unit())
	if world != null:
		var t_walk := Time.get_ticks_usec() if GSBotClock.on else 0
		var walk := world.walkable_near(at)
		if t_walk:
			GSBotClock.add(clock, GSBotClock.Q_WALKABLE, t_walk)
		if walk != Vector3.INF:
			return walk
	return at
