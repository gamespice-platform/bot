class_name GSBotSettings
extends RefCounted

## The live bot settings of one game: the chosen preset, the individual overrides, and the
## cvars or console variables that change them.
##
## [codeblock]
## bot_difficulty   easy | medium | hard | nightmare   (default medium)
## bot_<field>      every row of GSBotProfile.SPEC: bot_reaction, bot_aim_error, ...
## bot_settings     (command) every value, overridden ones marked
## bot_settings_reset (command) drop the overrides, back to the preset's values
## [/codeblock]
##
## [b]An override outlives a preset change.[/b] A server's config sets cvars in the order
## its file lists them, and an owner who wrote `bot_reaction 0.4` above `bot_difficulty hard`
## meant both. So choosing a preset rewrites every setting the owner has NOT set; the ones
## they set stay, and `bot_settings_reset` is how they go back. The cvars themselves always
## hold the value the bots use, so `bot_reaction` typed alone answers truthfully.
##
## [b]Server and solo, one object.[/b] [method bind_cvars] takes GameSpice Server's
## `GSModule.add_cvar` and [method bind_console] GameSpice Console's `GSConsoleLocal`, both by
## duck typing, so this addon depends on GameSpice Core alone and a solo game with no server in
## the process has the same names.
##
## [b]Per game, never per process.[/b] [method attach] puts it on a node as metadata, never
## in [GSRegistry], because this family runs two servers in one process in its suites and
## they must not share a difficulty.

const CHANNEL := "gs.bot"

## Where [method attach] keeps this on a node.
const META := &"gs_bot_settings"

const CVAR_DIFFICULTY := "bot_difficulty"
## Where the start menu leaves the options of the match about to start: JSON with a `values` table by cvar name.
## Read by name, so this addon still depends on GameSpice Core alone (GameSpice Game's start options write it).
const START_OPTIONS_ENV := "GS_START_OPTIONS"
const COMMAND_SHOW := "bot_settings"
const COMMAND_RESET := "bot_settings_reset"
const CVAR_STYLE_FILE := "bot_style_file"
const CVAR_STYLE_WEIGHTS := "bot_style_weights"
const STYLE_FILE_HELP := "A JSON file of weapon class -> [style rows] over the built-in bot styles (GSBotStyle.DEFAULTS); empty for the built-in ones."
const STYLE_WEIGHTS_HELP := "Bot style weights over the table, class.style=weight comma separated (sniper.camper=6,smg.flanker=0)."

## Emitted after anything changed.
signal changed

## The values every bot uses now: the preset with the overrides on top. Never replaced, so a
## brain may hold it.
var profile: GSBotProfile = GSBotProfile.preset(GSBotProfile.DEFAULT_PRESET):
	set(value):
		if value != profile:
			profile = value
			GSBotProfile.moved += 1

## Fields set by hand, field -> value. They survive a preset change.
var overrides: Dictionary = {}

## Bumped on every change. A brain compares it rather than connecting a signal per bot.
## A field written straight on [member profile] does not count: the native mind keeps the old value until this moves, so write through this class or before the first think.
var revision: int = 0:
	set(value):
		if value != revision:
			revision = value
			GSBotProfile.moved += 1

## The cvar objects [method bind_cvars] made, name -> object, so a preset can write them.
var _cvars: Dictionary = {}

## True while this writes its own cvars, so their `changed` is not taken for an override.
var _writing: bool = false

## For [method derived]: what this follows, and the base revision it last derived from.
var _base: GSBotSettings = null:
	set(value):
		if value != _base:
			_base = value
			GSBotProfile.moved += 1
var _persona: GSBotPersona = null
var _seed: int = 0
var _base_revision: int = -1

## The style table [method set_style_config] built; empty is [constant GSBotStyle.DEFAULTS].
var _style_table: Dictionary = {}
var _style_file: String = ""
var _style_weights: String = ""
var _style_stamp: int = 0:
	set(value):
		if value != _style_stamp:
			_style_stamp = value
			GSBotProfile.moved += 1


## The difficulty the start menu chose is the preset a match begins with; without one it is the default.
func _init() -> void:
	var text := OS.get_environment(START_OPTIONS_ENV)
	if text == "":
		return
	var parsed: Variant = JSON.parse_string(text)
	var chosen: Variant = (parsed as Dictionary).get("values") if parsed is Dictionary else null
	if chosen is Dictionary and (chosen as Dictionary).has(CVAR_DIFFICULTY):
		var _res := set_difficulty(str(chosen[CVAR_DIFFICULTY]))


## The settings on [param node], made (at the default preset) and attached if missing.
static func of(node: Object) -> GSBotSettings:
	if node == null:
		return GSBotSettings.new()
	if node.has_meta(META):
		var held: Variant = node.get_meta(META)
		if held is GSBotSettings:
			return held
	var made := GSBotSettings.new()
	node.set_meta(META, made)
	return made


## Puts [param settings] on [param node], replacing what was there.
static func attach(node: Object, settings: GSBotSettings) -> GSBotSettings:
	if node != null:
		node.set_meta(META, settings)
	return settings


## One bot's own settings: [param persona] over [param base] for [param bot_seed]. Call [method sync]
## before reading it; it follows the base when that changes (a cvar, a preset).
static func derived(base: GSBotSettings, persona: GSBotPersona, bot_seed: int) -> GSBotSettings:
	var out := GSBotSettings.new()
	out._base = base
	out._persona = persona
	out._seed = bot_seed
	out._base_revision = -1
	out.sync()
	return out


## Re-derives from the base when it changed since; true when it did. One int compare otherwise.
# hot-script: rules runs when a bot is made, its settings change or navigation is built. Per-tick work here: WRITE IT IN RUST.
func sync() -> bool:
	if _base == null or _base.revision == _base_revision:
		return false
	_base_revision = _base.revision
	_persona.derive_into(profile, _base.profile, _seed)
	_bump()
	return true


# hot-script: rules runs when a bot is made, its settings change or navigation is built. Per-tick work here: WRITE IT IN RUST.
func difficulty() -> String:
	return profile.preset_name


## Chooses a preset. Every setting not overridden takes the preset's value.
func set_difficulty(name: String) -> GSResult:
	var fresh := GSBotProfile.preset(name)
	if fresh == null:
		return GSResult.fail(GSError.CODE_INVALID, "bot_difficulty is %s, not '%s'." % [", ".join(GSBotProfile.PRESETS), name])

	var _applied := profile.apply_preset(name)
	for field: String in overrides:
		profile.set(StringName(field), float(overrides[field]))

	_write_cvars()
	_bump()
	GSLog.info(CHANNEL, "bot difficulty", {"preset": profile.preset_name, "overrides": overrides.keys()})
	return GSResult.success(profile.preset_name)


## Overrides one setting. [param field] is a SPEC field, without the `bot_` prefix.
func set_value(field: String, text: String) -> GSResult:
	var res := profile.set_field(field, text)
	if not res.ok:
		return res
	overrides[field] = float(res.value)
	_write_cvar(field)
	_bump()
	GSLog.debug(CHANNEL, "bot setting overridden", {"field": field, "value": res.value})
	return res


## Drops every override; the preset's values come back.
func reset_overrides() -> void:
	overrides.clear()
	var _res := set_difficulty(profile.preset_name)


func is_overridden(field: String) -> bool:
	return overrides.has(field)


# Styles

## The weapon-class style table every bot reads ([GSBotStyle]); a derived bot reads its base's.
func style_table() -> Dictionary:
	if _base != null:
		return _base.style_table()
	return _style_script().DEFAULTS if _style_table.is_empty() else _style_table


# GSBotStyle by path, not by name: it names this class back, and a script loop stays in memory
# for good (Godot 4.7).
static var _style: Script = null


static func _style_script() -> Script:
	if _style == null:
		_style = load("res://addons/gs_bot/runtime/gs_bot_style.gd")
	return _style


## Bumped when the table changes; a [GSBotStyle] compares it.
func style_stamp() -> int:
	return _base.style_stamp() if _base != null else _style_stamp


## Builds the style table from [param file] (JSON, see [method GSBotStyle.build_table]; empty
## for none) and [param weights] over the built-in one. On an error nothing changes.
func set_style_config(file: String, weights: String) -> GSResult:
	var text := ""
	var path := file.strip_edges()
	if path != "":
		if not FileAccess.file_exists(path):
			return GSResult.fail(GSError.CODE_INVALID, "bot_style_file: no file '%s'." % path)
		text = FileAccess.get_file_as_string(path)
	var style := _style_script()
	var built: Dictionary = style.build_table(style.DEFAULTS, text, weights.strip_edges())
	if not bool(built["ok"]):
		GSLog.warn(CHANNEL, "bot styles not changed", {"error": built["error"]})
		return GSResult.fail(GSError.CODE_INVALID, String(built["error"]))
	_style_table = {} if path == "" and weights.strip_edges() == "" else built["table"]
	_style_file = path
	_style_weights = weights.strip_edges()
	_style_stamp += 1
	GSLog.info(CHANNEL, "bot styles", {"file": _style_file, "weights": _style_weights})
	return GSResult.success(_style_stamp)


# Server cvars

## Registers `bot_difficulty` and every `bot_<field>` through [param add], which is called as
## [code]add(name, default, description, flags)[/code] and returns the cvar (GameSpice Server's
## [code]GSModule.add_cvar[/code]), and the two commands through [param add_command] when it
## is valid ([code]add_command(name, handler, description)[/code], the handler taking a
## context with [code]reply[/code]). Returns the cvars made.
##
## The cvar's value is read back after registering: a server config that ran before the
## module did leaves a value waiting, and this is how it reaches the bots.
func bind_cvars(add: Callable, flags: int = 0, add_command: Callable = Callable()) -> Array:
	var made: Array = []

	var diff: Variant = add.call(
		CVAR_DIFFICULTY, profile.preset_name,
		"Bot difficulty preset: %s. Sets every bot_* setting not overridden by hand." % ", ".join(GSBotProfile.PRESETS),
		flags
	)
	if diff is Object and diff != null:
		var cv := diff as Object
		if cv.has_method(&"with_validator"):
			# A static method, not a lambda: a lambda's script can be gone before the console
			# that holds it at engine teardown, which aborts the process at exit.
			cv.call(&"with_validator", GSBotSettings._valid_preset)
		if cv.has_signal(&"changed"):
			cv.connect(&"changed", _on_difficulty_cvar.bind(cv))
		_cvars[CVAR_DIFFICULTY] = cv
		made.append(cv)

	for row: Array in GSBotProfile.SPEC:
		var field := String(row[GSBotProfile.COL_FIELD])
		var cvar_name := "bot_" + field
		var c: Variant = add.call(cvar_name, GSBotProfile._fmt(profile.get_field(field)), String(row[GSBotProfile.COL_HELP]), flags)
		if not (c is Object) or c == null:
			continue
		var cv := c as Object
		if cv.has_method(&"with_range"):
			# A guide maximum is not a limit: only the minimum, and a fact-maximum (a chance, the view cone), bound the cvar.
			if GSBotProfile.is_hard_max(field):
				cv.call(&"with_range", float(row[GSBotProfile.COL_MIN]), float(row[GSBotProfile.COL_MAX]))
			elif cv.has_method(&"with_min"):
				cv.call(&"with_min", float(row[GSBotProfile.COL_MIN]))
		if cv.has_signal(&"changed"):
			cv.connect(&"changed", _on_field_cvar.bind(field, cv))
		_cvars[cvar_name] = cv
		made.append(cv)

	for style_cvar: String in [CVAR_STYLE_FILE, CVAR_STYLE_WEIGHTS]:
		var sc: Variant = add.call(style_cvar, "", STYLE_FILE_HELP if style_cvar == CVAR_STYLE_FILE else STYLE_WEIGHTS_HELP, flags)
		if not (sc is Object) or sc == null:
			continue
		if (sc as Object).has_signal(&"changed"):
			(sc as Object).connect(&"changed", _on_style_cvar.bind(style_cvar, sc))
		_cvars[style_cvar] = sc
		made.append(sc)

	if add_command.is_valid():
		add_command.call(COMMAND_SHOW, _cmd_show, "Every bot setting; * marks one set by hand.")
		add_command.call(COMMAND_RESET, _cmd_reset, "Drop the hand-set bot settings, back to the preset.")

	# Values a config set before this registered. All read before any is applied: choosing
	# the preset writes every setting's cvar, which would wipe a waiting override.
	var waiting := _cvar_string(CVAR_DIFFICULTY)
	var waiting_fields := {}
	for row: Array in GSBotProfile.SPEC:
		var field := String(row[GSBotProfile.COL_FIELD])
		var text := _cvar_string("bot_" + field)
		if text != "" and text.is_valid_float() and not is_equal_approx(text.to_float(), profile.get_field(field)):
			waiting_fields[field] = text
	if waiting != "" and waiting != profile.preset_name:
		var _res := set_difficulty(waiting)
	for field: String in waiting_fields:
		var _set := set_value(field, waiting_fields[field])
	var style_file := _cvar_string(CVAR_STYLE_FILE)
	var style_weights := _cvar_string(CVAR_STYLE_WEIGHTS)
	if style_file != "" or style_weights != "":
		var _styled := set_style_config(style_file, style_weights)

	return made


static func _valid_preset(value: String) -> GSResult:
	if GSBotProfile.preset_column(value) >= 0:
		return GSResult.success(value.strip_edges().to_lower())
	return GSResult.fail(GSError.CODE_INVALID, "bot_difficulty is %s." % ", ".join(GSBotProfile.PRESETS))


func _on_difficulty_cvar(_old: String, new_value: String, _cv: Object) -> void:
	if _writing:
		return
	var _res := set_difficulty(new_value)


func _on_field_cvar(_old: String, new_value: String, field: String, _cv: Object) -> void:
	if _writing:
		return
	var _res := set_value(field, new_value)


func _on_style_cvar(_old: String, new_value: String, which: String, _cv: Object) -> void:
	if _writing:
		return
	var _res := set_style_config(new_value if which == CVAR_STYLE_FILE else _style_file,
		new_value if which == CVAR_STYLE_WEIGHTS else _style_weights)


func _cmd_show(ctx: Object) -> void:
	for line in describe_lines():
		if ctx != null and ctx.has_method(&"reply"):
			ctx.call(&"reply", line)


func _cmd_reset(ctx: Object) -> void:
	reset_overrides()
	if ctx != null and ctx.has_method(&"reply"):
		ctx.call(&"reply", "bot settings back to %s" % profile.preset_name)


func _cvar_string(cvar_name: String) -> String:
	var cv: Variant = _cvars.get(cvar_name)
	if cv is Object and cv != null and (cv as Object).has_method(&"get_string"):
		return String((cv as Object).call(&"get_string"))
	return ""


func _write_cvars() -> void:
	if _cvars.has(CVAR_DIFFICULTY):
		_force(_cvars[CVAR_DIFFICULTY], profile.preset_name)
	for field in GSBotProfile.fields():
		_write_cvar(field)


func _write_cvar(field: String) -> void:
	var cv: Variant = _cvars.get("bot_" + field)
	if cv is Object and cv != null:
		_force(cv, GSBotProfile._fmt(profile.get_field(field)))


func _force(cv: Object, text: String) -> void:
	if cv.has_method(&"get_string") and String(cv.call(&"get_string")) == text:
		return
	_writing = true
	if cv.has_method(&"force_set"):
		cv.call(&"force_set", text)
	elif cv.has_method(&"set_value"):
		cv.call(&"set_value", text)
	_writing = false


# Solo console

## Adds `bot_difficulty`, every `bot_<field>` and the two commands to [param local], anything
## with GameSpice Console's [code]add_var(name, help, get, set)[/code] and
## [code]add_command(name, help, fn)[/code]. False when it has neither.
func bind_console(local: Object) -> bool:
	if local == null or not local.has_method(&"add_var"):
		return false

	local.call(&"add_var", StringName(CVAR_DIFFICULTY),
		"Bot difficulty preset: %s." % ", ".join(GSBotProfile.PRESETS),
		func() -> Variant: return profile.preset_name,
		func(v: Variant) -> Variant: return set_difficulty(str(v))
	)

	for row: Array in GSBotProfile.SPEC:
		var field := String(row[GSBotProfile.COL_FIELD])
		local.call(&"add_var", StringName("bot_" + field), String(row[GSBotProfile.COL_HELP]),
			func() -> Variant: return GSBotProfile._fmt(profile.get_field(field)),
			func(v: Variant) -> Variant: return set_value(field, str(v))
		)

	local.call(&"add_var", StringName(CVAR_STYLE_FILE), STYLE_FILE_HELP,
		func() -> Variant: return _style_file,
		func(v: Variant) -> Variant: return set_style_config(str(v), _style_weights)
	)
	local.call(&"add_var", StringName(CVAR_STYLE_WEIGHTS), STYLE_WEIGHTS_HELP,
		func() -> Variant: return _style_weights,
		func(v: Variant) -> Variant: return set_style_config(_style_file, str(v))
	)

	if local.has_method(&"add_command"):
		local.call(&"add_command", StringName(COMMAND_SHOW), "Every bot setting; * marks one set by hand.",
			func(_a: PackedStringArray) -> Variant: return describe_lines()
		)
		local.call(&"add_command", StringName(COMMAND_RESET), "Drop the hand-set bot settings, back to the preset.",
			func(_a: PackedStringArray) -> Variant:
				reset_overrides()
				return "bot settings back to %s" % profile.preset_name
		)
	return true


# Reading it

# hot-script: rules runs when a bot is made, its settings change or navigation is built. Per-tick work here: WRITE IT IN RUST.
func _bump() -> void:
	revision += 1
	changed.emit()


func describe() -> Dictionary:
	var out := {"difficulty": profile.preset_name, "overrides": overrides.duplicate(), "revision": revision}
	if _persona != null:
		out["persona"] = String(_persona.id)
	return out


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray(["bot_difficulty %s" % profile.preset_name])
	for field in GSBotProfile.fields():
		out.append("%s bot_%-14s %s" % ["*" if overrides.has(field) else " ", field, GSBotProfile._fmt(profile.get_field(field))])
	return out
