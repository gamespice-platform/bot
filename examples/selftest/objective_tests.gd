extends "res://examples/selftest/trick_tests.gd"

## Team jobs in a flag mode: role split, each role's goal, and a brain walking its job.

const RED_HOME := Vector3(0.0, 0.0, 0.0)
const BLUE_HOME := Vector3(60.0, 0.0, 0.0)
## How far along the line between the homes a supporter holds (gs-sim-brain goal.rs).
const SUPPORT_AT := 0.35


func _flags(blue_state: int = GSBotObjective.HOME, blue_at: Vector3 = BLUE_HOME, carrier: int = -1, red_state: int = GSBotObjective.HOME, red_at: Vector3 = RED_HOME) -> GSBotObjective:
	var o := GSBotObjective.new()
	o.set_flag(1, RED_HOME, red_at, -1, red_state, RED_HOME)
	o.set_flag(2, BLUE_HOME, blue_at, carrier, blue_state, BLUE_HOME)
	return o


func _red(id: int, at: Vector3) -> GSBotContact:
	var c := GSBotContact.make(id, at)
	c.team = 1
	return c


func _planned(o: GSBotObjective, me: GSBotContact, p: GSBotProfile, now: float = 0.0) -> GSBotGoal:
	var g := GSBotGoal.new(me.id)
	g.plan(me, o, null, p, GSRandomStream.new(me.id).stream(&"gs_bot"), now)
	return g


func _test_objective() -> void:
	_section("objective: roles by share and persona, goals by role, a brain walking its job")
	var p := GSBotProfile.new()

	var o := GSBotObjective.new()
	for id in 10:
		var _r := o.assign(100 + id, 1, p)
	var split := o.roles_in(1)
	print("       medium split of 10: %s" % split)
	_check(split[GSBotObjective.DEFEND] == 3 and split[GSBotObjective.ATTACK] == 4 and split[GSBotObjective.SUPPORT] == 3, "ten bots split 3/4/3 by the default shares", str(split))
	_check(o.assign(100, 1, p) == o.role_of(100), "a bot keeps its role on a second assign")
	o.release(100)
	_check(o.role_of(100) == GSBotObjective.ROAM, "a released bot has no role")

	var even := p.copy()
	even.role_defend = 1.0
	even.role_attack = 1.0
	even.role_support = 0.0
	var leaning := GSBotObjective.new()
	_check(leaning.assign(1, 1, even, Vector3(1.0, 0.0, 0.0)) == GSBotObjective.DEFEND, "a holder persona takes defence first")
	for id in 8:
		var _r := leaning.assign(2 + id, 1, even, Vector3(0.0, 0.0, 1.0))
	_check(leaning.roles_in(1)[GSBotObjective.SUPPORT] == 0, "a role with no share stays empty whatever the persona leans to")

	var holder := GSBotPersona.from_values("holder", {"hold": 4.0, "hunt": 1.0, "loot": 0.0, "support": 0.0, "scout": 0.0})
	var bias := holder.role_bias()
	_check(bias.x > bias.y and bias.z == 0.0, "a holding mix leans to defence", str(bias))

	var none := p.copy()
	none.role_defend = 0.0
	none.role_attack = 0.0
	none.role_support = 0.0
	_check(GSBotObjective.new().assign(1, 1, none) == GSBotObjective.ROAM, "all shares 0 leaves the bot roaming as before")

	# Goals.
	var flags := _flags()
	var _a := flags.assign(1, 1, even, Vector3(0.0, 1.0, 0.0))
	var _d := flags.assign(2, 1, even, Vector3(1.0, 0.0, 0.0))
	var focused := p.copy()
	focused.objective_focus = 1.0
	var grab := _planned(flags, _red(1, Vector3(10.0, 0.0, 0.0)), focused)
	_check(grab.kind == &"grab" and grab.dest == BLUE_HOME, "an attacker goes for the enemy flag", "%s %s" % [grab.kind, grab.dest])
	var guard := _planned(flags, _red(2, Vector3(5.0, 0.0, 0.0)), focused)
	_check(guard.kind == &"defend" and guard.dest.distance_to(RED_HOME) <= focused.defend_radius + 0.01, "a defender posts within bot_defend_radius of home", "%s %s" % [guard.kind, guard.dest])
	_check(guard.strays(Vector3(45.0, 0.0, 0.0)) and not guard.strays(Vector3(10.0, 0.0, 0.0)), "a defender is leashed to twice the radius")

	var carried := _flags(GSBotObjective.CARRIED, Vector3(50.0, 0.0, 0.0), 1)
	var _a2 := carried.assign(1, 1, even, Vector3(0.0, 1.0, 0.0))
	var attackers := p.copy()
	attackers.role_defend = 0.0
	attackers.role_support = 0.0
	var _a3 := carried.assign(3, 1, attackers)
	var run := _planned(carried, _red(1, Vector3(50.0, 0.0, 0.0)), focused)
	_check(run.kind == &"capture" and run.urgent and run.dest == RED_HOME, "the carrier runs home, urgent", "%s %s" % [run.kind, run.dest])
	var escort := _planned(carried, _red(3, Vector3(30.0, 0.0, 0.0)), focused)
	_check(escort.kind == &"escort" and escort.dest == Vector3(50.0, 0.0, 0.0), "a teammate escorts the carrier", "%s %s" % [escort.kind, escort.dest])

	var dropped := _flags(GSBotObjective.HOME, BLUE_HOME, -1, GSBotObjective.DROPPED, Vector3(20.0, 0.0, 0.0))
	var _d2 := dropped.assign(2, 1, even, Vector3(1.0, 0.0, 0.0))
	var back := _planned(dropped, _red(2, Vector3(5.0, 0.0, 0.0)), focused)
	_check(back.kind == &"return" and back.dest == Vector3(20.0, 0.0, 0.0), "a defender returns its dropped flag", "%s %s" % [back.kind, back.dest])

	_test_objective_fetch(even, focused)

	_test_objective_recover(dropped, focused, attackers)

	_test_objective_hill(p, even, focused, flags)

	_test_objective_brain(carried)
	_test_objective_press()
	_test_objective_take(flags, focused)
	_test_objective_support_hold(focused)
	_done()


## Part of [method _test_objective]: a carrier fetches its own loose flag first.
func _test_objective_fetch(even: GSBotProfile, focused: GSBotProfile) -> void:
	# A carrier whose own flag lies loose nearby fetches it first: with the flag away from home nothing scores, and 64 bots at once left both flags loose and no capture in 240 s.
	var both := _flags(GSBotObjective.CARRIED, Vector3(30.0, 0.0, 0.0), 1, GSBotObjective.DROPPED, Vector3(20.0, 0.0, 0.0))
	var _a4 := both.assign(1, 1, even, Vector3(0.0, 1.0, 0.0))
	var fetch := _planned(both, _red(1, Vector3(30.0, 0.0, 0.0)), focused)
	_check(fetch.kind == &"return" and fetch.dest == Vector3(20.0, 0.0, 0.0), "a carrier near its dropped own flag returns it before running home", "%s %s" % [fetch.kind, fetch.dest])
	var far := _flags(GSBotObjective.CARRIED, Vector3(55.0, 0.0, 0.0), 1, GSBotObjective.DROPPED, Vector3(0.0, 0.0, 0.0))
	var _a5 := far.assign(1, 1, even, Vector3(0.0, 1.0, 0.0))
	var runs := _planned(far, _red(1, Vector3(55.0, 0.0, 0.0)), focused)
	_check(runs.kind == &"capture", "a carrier far from its dropped flag keeps running home", "%s" % runs.kind)


## Part of [method _test_objective]: an attacker whose own flag is away recovers it instead of grabbing again.
func _test_objective_recover(dropped: GSBotObjective, focused: GSBotProfile, attackers: GSBotProfile) -> void:
	# An attacker whose flag is away, with no teammate carrying, recovers it rather than grabbing again; with a carrier up front it still escorts.
	var _a6 := dropped.assign(3, 1, attackers)
	var recover := _planned(dropped, _red(3, Vector3(-5.0, 0.0, 0.0)), focused)
	_check(recover.kind == &"return" and recover.dest == Vector3(20.0, 0.0, 0.0), "an attacker with its flag loose and no carrier to escort returns it", "%s %s" % [recover.kind, recover.dest])
	var held := _flags(GSBotObjective.CARRIED, Vector3(50.0, 0.0, 0.0), 1, GSBotObjective.DROPPED, Vector3(20.0, 0.0, 0.0))
	var _a7 := held.assign(3, 1, attackers)
	var stays := _planned(held, _red(3, Vector3(-5.0, 0.0, 0.0)), focused)
	_check(stays.kind == &"escort", "an attacker with a teammate carrying still escorts", "%s" % stays.kind)

	var mid := _planned(dropped, _red(3, Vector3(40.0, 0.0, 0.0)), focused)
	_check(mid.kind != &"grab", "an attacker 15 m from the enemy flag with its own away does not grab it", "%s" % mid.kind)


## Part of [method _test_objective]: a hill instead of flags, and how often objective_focus lets a bot off the job.
func _test_objective_hill(p: GSBotProfile, even: GSBotProfile, focused: GSBotProfile, flags: GSBotObjective) -> void:
	# A hill instead of flags: the same roles, each at its own distance from it.
	var hill_at := Vector3(30.0, 0.0, 0.0)
	var hill := GSBotObjective.new()
	hill.set_point(hill_at, 8.0, 2)
	var thirds := even.copy()
	thirds.role_support = 1.0
	var _h1 := hill.assign(1, 1, thirds, Vector3(0.0, 1.0, 0.0))
	var _h2 := hill.assign(2, 1, thirds, Vector3(1.0, 0.0, 0.0))
	var _h3 := hill.assign(3, 1, thirds, Vector3(0.0, 0.0, 1.0))
	var take := _planned(hill, _red(1, Vector3(0.0, 0.0, 0.0)), focused)
	_check(take.kind == &"grab" and take.dest.distance_to(hill_at) <= 4.01, "an attacker takes a hill another team holds", "%s %s" % [take.kind, take.dest])
	var sit := _planned(hill, _red(2, Vector3(0.0, 0.0, 0.0)), focused)
	_check(sit.kind == &"defend" and sit.dest.distance_to(hill_at) <= 5.61 and sit.strays(Vector3(60.0, 0.0, 0.0)), "a defender holds on the hill, leashed to it", "%s %s" % [sit.kind, sit.dest])
	var ring := _planned(hill, _red(3, Vector3(0.0, 0.0, 0.0)), focused)
	_check(ring.kind == &"hold" and ring.face == hill_at, "a supporter holds near the hill facing it", "%s %s" % [ring.kind, ring.face])
	hill.set_point(hill_at, 8.0, 1)
	_check(_planned(hill, _red(1, Vector3(0.0, 0.0, 0.0)), focused).kind == &"", "an attacker hunts away from a hill its team holds")
	hill.clear_flags()
	_check(not hill.active and not hill.has_point(), "clear_flags forgets the hill too")

	var under := GSBotGoal.new(1)
	under.dest = Vector3(10.0, 13.0, 10.0)
	_check(under.arrived(Vector3(10.5, 13.2, 10.0)) and not under.arrived(Vector3(10.0, 0.0, 10.0)), "a bot on the floor under its spot has not arrived, one on it has")

	# Bot 2 defends, bot 1 attacks.
	var spells := {}
	var focuses: Array[float] = [0.0, 1.0]
	for focus in focuses:
		for id in [1, 2]:
			spells["%d@%d" % [id, int(focus)]] = _spells(flags, id, p, focus)
	_check(int(spells["2@1"]) == 0 and int(spells["2@0"]) > 20, "bot_objective_focus 1 never strays off the job; 0 often does", str(spells))
	_check(int(spells["1@0"]) == 0, "an attacker never strays off for a spell, whatever its focus (a fresh one roamed back from its spawn)", str(spells))


## How many of 160 plans over 120 s leave bot [param id] off its job at [param focus].
func _spells(flags: GSBotObjective, id: int, p: GSBotProfile, focus: float) -> int:
	var loose := p.copy()
	loose.objective_focus = focus
	var g := GSBotGoal.new(id)
	var rng := GSRandomStream.new(5).stream(&"gs_bot")
	var free := 0
	var t := 0.0
	while t < 120.0:
		g.plan(_red(id, Vector3(10.0, 0.0, 0.0)), flags, null, loose, rng, t)
		if g.kind == &"":
			free += 1
		t += GSBotGoal.REPLAN
	return free


## The end of [method _test_objective]: a brain walking its job.
func _test_objective_brain(carried: GSBotObjective) -> void:
	# A brain walking its job: the carrier runs home on a flat floor.
	var me := _red(1, Vector3(50.0, 0.0, 0.0))
	var world := GSBotWorld.new()
	world.contacts_fn = func() -> Array: return [me]
	world.objective = carried
	var brain := GSBotBrain.new(1, GSBotSettings.new())
	var t := 0.0
	var states := {}
	while t < 12.0:
		var intent := brain.think(me, world, t)
		states[intent.state] = true
		me.view_yaw = intent.yaw
		me.view_pitch = intent.pitch
		var y := deg_to_rad(intent.yaw)
		var dir := Vector2(cos(y), -sin(y)) * intent.move.x + Vector2(-sin(y), -cos(y)) * intent.move.y
		me.position += Vector3(dir.x, 0.0, dir.y) * 6.0 * TICK
		carried.set_flag(2, BLUE_HOME, me.position, 1, GSBotObjective.CARRIED, BLUE_HOME)
		t += TICK
	print("       carrier ended at %s, states %s" % [me.position, states.keys()])
	_check(me.position.distance_to(RED_HOME) < 12.0, "a carrier brain walks the flag home", str(me.position))
	_check(states.has(&"capture"), "its state names the job")
	_check(brain.describe()["role"] == GSBotObjective.ATTACK, "describe reports the role")


## An attacker that sees an enemy beside its way keeps going for the flag and fights on the move.
## Standing to hold range instead, a whole 25v25 attack died 45 to 70 m short of the flag and never took it (cp-orange-x3).
func _test_objective_press() -> void:
	var me := _red(1, Vector3(5.0, 0.0, 0.0))
	me.view_yaw = 180.0
	var foe := GSBotContact.make(9, Vector3(8.0, 0.0, 12.0), 2)
	var world := GSBotWorld.new()
	world.contacts_fn = func() -> Array: return [me, foe]
	world.objective = _flags()
	var attack := GSBotProfile.new()
	attack.role_attack = 1.0
	attack.role_defend = 0.0
	attack.role_support = 0.0
	var _role := world.objective.assign(1, 1, attack)
	var settings := GSBotSettings.new()
	var _f := settings.set_value("objective_focus", "1")
	var _s := settings.set_value("styles", "0")
	var brain := GSBotBrain.new(1, settings)
	var t := 0.0
	var states := {}
	while t < 10.0:
		var intent := brain.think(me, world, t)
		states[intent.state] = true
		me.view_yaw = intent.yaw
		me.view_pitch = intent.pitch
		var y := deg_to_rad(intent.yaw)
		var dir := Vector2(cos(y), -sin(y)) * intent.move.x + Vector2(-sin(y), -cos(y)) * intent.move.y
		me.position += Vector3(dir.x, 0.0, dir.y) * 6.0 * TICK
		t += TICK
	print("       attacker under fire ended at %s, states %s" % [me.position, states.keys()])
	_check(brain.goal.kind == &"grab" and states.has(&"fight"), "an attacker fights an enemy beside its way", "%s %s" % [brain.goal.kind, states.keys()])
	_check(me.position.distance_to(BLUE_HOME) < 25.0, "and keeps going for the flag while it fights, not holding range", str(me.position))


## An attacker close to the enemy flag lying loose takes it, urgent: a hit from behind does not turn it round.
## Not urgent, an attacker 10 m from an undefended flag went after a sound and walked away (cp-orange-x3).
func _test_objective_take(flags: GSBotObjective, focused: GSBotProfile) -> void:
	var near := _planned(flags, _red(1, BLUE_HOME - Vector3(10.0, 0.0, 0.0)), focused)
	_check(near.kind == &"grab" and near.urgent and near.dest == BLUE_HOME, "an attacker 10 m from the enemy flag takes it, urgent", "%s %s" % [near.kind, near.urgent])
	var me := _red(1, BLUE_HOME - Vector3(10.0, 0.0, 0.0))
	me.view_yaw = -90.0
	var world := GSBotWorld.new()
	world.contacts_fn = func() -> Array: return [me]
	world.objective = flags
	var settings := GSBotSettings.new()
	var _f := settings.set_value("objective_focus", "0")
	var _s := settings.set_value("styles", "0")
	var brain := GSBotBrain.new(1, settings)
	var t := 0.0
	var closest := INF
	while t < 6.0:
		if is_equal_approx(t, 0.5):
			brain.hurt(Vector3(20.0, 0.0, 30.0), t)
		var intent := brain.think(me, world, t)
		me.view_yaw = intent.yaw
		me.view_pitch = intent.pitch
		var y := deg_to_rad(intent.yaw)
		var dir := Vector2(cos(y), -sin(y)) * intent.move.x + Vector2(-sin(y), -cos(y)) * intent.move.y
		me.position += Vector3(dir.x, 0.0, dir.y) * 6.0 * TICK
		closest = minf(closest, me.position.distance_to(BLUE_HOME))
		t += TICK
	print("       attacker hit from behind came within %.1f m of the flag, goal %s" % [closest, brain.goal.kind])
	_check(closest < 1.5, "and walks onto it though hit from behind at focus 0, not turning after the shot", "%.1f m" % closest)


## A supporter with no carrier to escort holds on its own side of the middle, not in the attackers' way.
## At 0.6 both teams' supporters met in midfield on cp-orange-x3 and the 25v25 attack never got through (0-0).
## Where a supporter holds, as a share of the way from its own flag to the other (gs-sim's SUPPORT_AT).
const SUPPORT_AT := 0.35


func _test_objective_support_hold(focused: GSBotProfile) -> void:
	var flags := _flags()
	var supporters := focused.copy()
	supporters.role_defend = 0.0
	supporters.role_attack = 0.0
	var _s := flags.assign(200, 1, supporters)
	var hold := _planned(flags, _red(200, Vector3(2.0, 0.0, 0.0)), supporters)
	_check(hold.kind == &"hold" and hold.dest.distance_to(RED_HOME.lerp(BLUE_HOME, SUPPORT_AT)) <= supporters.defend_radius + 0.01 and SUPPORT_AT < 0.5, "a supporter holds on its own side of the middle", "%s %s" % [hold.kind, hold.dest])


## A team-wide cap on the bots that pursue the enemy flag: 32 attackers a side never let a capture count (the own flag was always away), 0 lifts it.
func _test_objective_cap() -> void:
	_section("objective: attack_cap keeps the pursuit of the enemy flag to a few bots")
	var p := GSBotProfile.new()
	var capped := GSBotObjective.new()
	for id in 32:
		var _r := capped.assign(300 + id, 1, p)
	var split := capped.roles_in(1)
	_check(split[GSBotObjective.ATTACK] == int(p.attack_cap) and p.attack_cap > 0.0, "32 bots field no more attackers than attack_cap", str(split))
	_check(split[GSBotObjective.DEFEND] + split[GSBotObjective.SUPPORT] == 32 - int(p.attack_cap), "the rest defend or support", str(split))
	var open := p.copy()
	open.attack_cap = 0.0
	var free := GSBotObjective.new()
	for id in 32:
		var _r := free.assign(400 + id, 1, open)
	_check(free.roles_in(1)[GSBotObjective.ATTACK] >= 12, "attack_cap 0 is unlimited: the share decides", str(free.roles_in(1)))
	var other := GSBotObjective.new()
	for id in 32:
		var _r := other.assign(500 + id, 1, p)
		var _s := other.assign(600 + id, 2, p)
	_check(other.roles_in(2)[GSBotObjective.ATTACK] == int(p.attack_cap), "the cap is per team", str(other.roles_in(2)))
	_done()
	_test_objective_cap_distance()


## The cap follows the trip: bots from far-apart flags die one by one on the way (cp-orange-x3, 110 m, 25 a side: the capped 4 never reached the flag), so the cap grows with the flag distance.
func _test_objective_cap_distance() -> void:
	_section("objective: attack_cap grows with the distance between the flags")
	var p := GSBotProfile.new()
	var near := GSBotObjective.new()
	near.set_flag(1, Vector3.ZERO, Vector3.ZERO, -1, 0, Vector3.INF)
	near.set_flag(2, Vector3(30.0, 0.0, 0.0), Vector3(30.0, 0.0, 0.0), -1, 0, Vector3.INF)
	var far := GSBotObjective.new()
	far.set_flag(1, Vector3.ZERO, Vector3.ZERO, -1, 0, Vector3.INF)
	far.set_flag(2, Vector3(0.0, 0.0, 110.0), Vector3(0.0, 0.0, 110.0), -1, 0, Vector3.INF)
	for id in 25:
		var _a := near.assign(700 + id, 1, p)
		var _b := far.assign(800 + id, 1, p)
	_check(near.roles_in(1)[GSBotObjective.ATTACK] == int(p.attack_cap), "flags 30 m apart keep attack_cap", str(near.roles_in(1)))
	_check(far.roles_in(1)[GSBotObjective.ATTACK] >= 2 * int(p.attack_cap), "flags 110 m apart field at least twice as many attackers", str(far.roles_in(1)))
	var open := p.copy()
	open.attack_cap = 0.0
	var free := GSBotObjective.new()
	free.set_flag(1, Vector3.ZERO, Vector3.ZERO, -1, 0, Vector3.INF)
	free.set_flag(2, Vector3(0.0, 0.0, 110.0), Vector3(0.0, 0.0, 110.0), -1, 0, Vector3.INF)
	for id in 25:
		var _c := free.assign(900 + id, 1, open)
	_check(free.roles_in(1)[GSBotObjective.ATTACK] >= 9, "attack_cap 0 stays unlimited at any distance", str(free.roles_in(1)))
	_done()
