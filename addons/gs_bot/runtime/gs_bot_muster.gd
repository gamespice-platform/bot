class_name GSBotMuster
extends RefCounted

## Sends a team's attackers across a long route together. Bots sent one by one over 110 m (cp-orange-x3) met the other team's holders alone and died a few at a time, and a 25v25 stayed 0-0 for 14 minutes; gathered at a staging point on the way, they go as one wave.
## [b]Main thread only.[/b] The game calls [method update] once per tick with its contacts (after [method GSBotObjective.set_flag]); brains read [method ready] and [method stage_of]. A game that never calls update never musters: [method ready] is true.

## Staging point, as a share of the way from a team's base to the enemy's: past the supporters' line, short of the enemy's holders.
const STAGE_AT := 0.3
## Flat distance (m) from the staging point that counts as gathered.
const RADIUS := 14.0
## Share of the attackers still on their way to the staging point (or at it) that must be there for the wave to go.
const SHARE := 0.7
## Seconds a first arrival waits for the rest before the wave goes anyway (nobody waits forever).
const WAIT := 20.0
## Seconds after a launch in which every attacker at the staging point goes, so one that replans late is not left behind.
const WINDOW := 6.0

## A game that overrides one of these is asked per attacker; else GameSpice Sim answers itself.
const STAGE_HOOKS: PackedStringArray = ["before_stage", "_flat"]
const JOB_HOOKS: PackedStringArray = ["role_of", "carrying"]

## Off by default (gs-bot 65): a team's wave, gathered 0.3 of the way out, met the other team's gathering at 0.7 of the way and the
## two wiped each other out mid-map; on cp-orange-x3 25v25 that scored only in the opening rush (2 captures in 4 x 600 s), against
## 12 with attackers going one by one (with the gs-bot 65 intercept, stand and standoff changes). A game may still turn it on; off, [method ready] is always true.
var enabled := false

var _ready := {}
var _since := {}
var _launched := {}
var _native: RefCounted = null
var _ask_stage := false
var _ask_jobs := false
var _jobs_script: Script = null


## Whether [param team]'s attackers may leave for the enemy flag: true until the game calls [method update], and on a short route.
func ready(team: int) -> bool:
	return not enabled or _ready.get(team, true)


## Where the attackers of [param team] gather, or Vector3.INF with no long route.
func stage_of(objective: GSBotObjective, team: int) -> Vector3:
	if not objective.has_flag(team) or objective.cap_scale() <= 1.0:
		return Vector3.INF
	var enemy := objective.enemy_of(team, objective.home_of(team))
	if enemy < 0:
		return Vector3.INF
	return objective.home_of(team).lerp(objective.home_of(enemy), STAGE_AT)


## Whether a bot of [param team] at [param at] has yet to pass the staging point on its way to the enemy flag.
func before_stage(objective: GSBotObjective, team: int, at: Vector3) -> bool:
	var stage := stage_of(objective, team)
	if stage == Vector3.INF:
		return false
	var foe := objective.home_of(objective.enemy_of(team, objective.home_of(team)))
	return _flat(at, foe) > _flat(stage, foe)


func update(objective: GSBotObjective, contacts: Array, now: float) -> void:
	if not enabled:
		# Off, [method ready] never reads what this counts: two walks over every contact a tick for nothing.
		if not _ready.is_empty():
			_ready.clear()
			_since.clear()
			_launched.clear()
		return
	if _native == null:
		_native = GSNativeHooks.make(&"GSSimBotMuster", "attackers do not muster")
		if _native == null:
			return
		_ask_stage = GSNativeHooks.overridden(self, GSBotMuster, STAGE_HOOKS, "the native bot muster")
	var script: Script = objective.get_script()
	if script != _jobs_script:
		_jobs_script = script
		_ask_jobs = GSNativeHooks.overridden(objective, GSBotObjective, JOB_HOOKS, "the native bot muster's jobs")
	_native.call(&"update", self, objective, contacts, now, _ask_jobs, _ask_stage)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
