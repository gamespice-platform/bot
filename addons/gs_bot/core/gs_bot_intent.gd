class_name GSBotIntent
extends RefCounted

## What a bot would press this tick: a view, a movement stick and its buttons.
##
## [b]A bot is a player driven by the commands a client sends.[/b] So this is nothing but the
## content of those commands, and [method write_move] and [method write_fire] copy it into the
## game's own (GameSpice Player Controller's [code]GSFpsCommand[/code], GameSpice Weapon's
## [code]GSWeaponCommand[/code]) by duck typing, reading the button bits from the command's
## own script so this addon names neither. A bot can then never do anything a person could
## not: it walks through the same motor, shoots through the same arsenal, and is refused by
## the same checks.

# No log channel: a record.

## Degrees, the command's convention ([member GSBotContact.view_yaw]).
var yaw: float = 0.0
var pitch: float = 0.0

## Local movement: x strafes right, y moves forward. Length at most 1.
var move: Vector2 = Vector2.ZERO

var fire: bool = false
var crouch: bool = false
var jump: bool = false
var walk: bool = false

## Press the game's air-jump (a launch into the air) this tick. Written only where the game
## names the button, see [method write_move].
var air_jump: bool = false

## Throw a grenade (or whatever a game's throwable is) along the view this tick.
var throw: bool = false

## Press the use key this tick (take the weapon lying in front of it).
var use: bool = false

## The ride edge the bot's route reached this tick ([method GSBotWorld.route_detail]), or -1. A
## game that rides it hands the movement half of the command to its surf pilot until the ride
## ends, keeping the view and the trigger the brain's, and tells the brain
## ([method GSBotBrain.ride_ended]).
var ride: int = -1

## The bot has been stuck for `bot_stranded_sec` with every unstick step tried: it is on an island with
## no way off (a surf map without a ride cache). The game should respawn or teleport it to a spawn;
## the brain logs it loudly and, if the game does nothing, raises it again after another interval.
var stranded: bool = false

## Whom the bot is fighting, or -1.
var target_id: int = -1

## What the brain is doing, for describe() and a suite: fight, search, listen, roam, pickup, retreat, dead.
var state: StringName = &"roam"


## Copies the view, the movement and the movement buttons into [param command].
## [param air_jump_button] is the constant name a game's air-jump uses, when it has one.
func write_move(command: Object, air_jump_button: String = "") -> void:
	if command == null:
		return
	command.set(&"yaw", yaw)  # perf-lint: allow dynamic_call duck-typed command: set() leaves a command without the field alone
	command.set(&"pitch", pitch)  # perf-lint: allow dynamic_call duck-typed command: set() leaves a command without the field alone
	command.set(&"move", move.limit_length(1.0))  # perf-lint: allow dynamic_call duck-typed command: set() leaves a command without the field alone
	_button(command, "BUTTON_CROUCH", crouch)
	_button(command, "BUTTON_JUMP", jump)
	_button(command, "BUTTON_WALK", walk)
	if air_jump_button != "":
		_button(command, air_jump_button, air_jump)


## Copies the view and the trigger into [param command]. [param throw_button] is the
## constant name a game's throw uses, when it has one.
func write_fire(command: Object, throw_button: String = "") -> void:
	if command == null:
		return
	command.set(&"yaw", yaw)  # perf-lint: allow dynamic_call duck-typed command: set() leaves a command without the field alone
	command.set(&"pitch", pitch)  # perf-lint: allow dynamic_call duck-typed command: set() leaves a command without the field alone
	_button(command, "BUTTON_USE", use)
	_button(command, "BUTTON_ATTACK", fire)
	if throw_button != "":
		_button(command, throw_button, throw)


## Script -> its constant map, or an empty map when the script's commands have no set_button: get_script_constant_map
## builds a new Dictionary per call and has_method walks the script, six times per bot per tick, so each is asked once per script.
static var _constants: Dictionary[Script, Dictionary] = {}


static func _button(command: Object, constant: String, pressed: bool) -> void:
	var script := command.get_script() as Script
	if script == null:
		return
	var known: Variant = _constants.get(script)
	var constants: Dictionary = known if known != null else _learn(script, command)  # perf-lint: allow untyped_array the engine's constant map is a bare Dictionary
	if constants.has(constant):
		var cmd: Variant = command
		cmd.set_button(int(constants[constant]), pressed)


static func _learn(script: Script, command: Object) -> Dictionary:  # perf-lint: allow untyped_array the engine's constant map is a bare Dictionary
	var answers := command.has_method(&"set_button")  # perf-lint: allow dynamic_call once per command script
	var constants: Dictionary = script.get_script_constant_map() if answers else {}  # perf-lint: allow untyped_array the engine's constant map is a bare Dictionary
	_constants[script] = constants
	return constants


## The direction the intent looks along, -Z forward at yaw 0.
func forward() -> Vector3:
	return GSBotIntent.direction(yaw, pitch)


static func direction(p_yaw: float, p_pitch: float) -> Vector3:
	var y := deg_to_rad(p_yaw)
	var p := deg_to_rad(p_pitch)
	return Vector3(-sin(y) * cos(p), sin(p), -cos(y) * cos(p))


func describe() -> Dictionary:
	return {
		"state": state, "target": target_id, "yaw": snappedf(yaw, 0.1), "pitch": snappedf(pitch, 0.1),
		"move": move, "fire": fire, "crouch": crouch, "jump": jump, "throw": throw, "use": use, "ride": ride, "stranded": stranded,
	}
