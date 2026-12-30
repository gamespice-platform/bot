extends "gs_bot_brain_body.gd"

## The script ends of [GSBotThinkAll]: one row in and one answer out per brain, round one native call that senses and
## decides for every bot of a tick. Split out of gs_bot_brain.gd for file size; nothing else names it.

## The row's option bits the brain answers for ([method _marks_ok]); gs-sim writes the rest.
const O_MARKS := 2048
const O_FREES := 8192

## Thinks the batch call decided whole, and those it sensed for and script finished.
static var batched := 0
static var batch_sensed := 0
# Whether a subclass's own methods keep this brain out of the batch: -1 not asked.
var _hooked := -1
# What the row said, for the answer.
var _batch_dt := 0.0
var _batch_blind := false
var _batch_ways := false
var _pick_hooked := -1
var _picks_mind: Object = null
var _picks_world := 0
var _picks_knowledge := NAN
var _batch_picks := false
var _batch_looks := false


func _act(_me: GSBotContact, _seen: GSBotContact, _world: GSBotWorld, _p: GSBotProfile, _tick_now: float, _dt: float, _out: GSBotIntent) -> void:
	pass  # GSBotBrain's.


## GSBotBrain's script, found up the chain as the one built on gs_bot_brain_rows.gd. GSBotBrain must not hand over its own name
## instead: a class naming itself as a value made Godot keep 15 MB more of parsed scripts in a game (Fatal Contact).
func _stock_script() -> Script:
	var script: Script = get_script()
	while script != null:
		var base := script.get_base_script()
		if base != null and base.resource_path.get_file() == "gs_bot_brain_rows.gd":
			break
		script = base
	return script


## Adds this brain's clock to the totals, which are GSBotBrain's statics.
func _clock_fold() -> void:
	pass  # GSBotBrain's.


# gs-sim writes a think's row and takes its answer back (src/gs_bot), calling the methods here by name. A subclass
# with `batch_row`, `row_sit` or `batch_take` of its own is called instead.

# hot-script: only a think the mind left to script after its senses; the usual one is GSSimBotSeats.think_due
## The rest of such a think, its job first: the mind plans none it thought no further for.
func _think_sensed(me: GSBotContact, seen: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, out: GSBotIntent) -> int:
	batch_sensed += 1
	if world.objective != null and goal.due(now):
		_plan_goal(me, world, p, now)
	return _think_native(me, seen, world, p, now, _batch_dt, out)


## The end of a think of which [param did] (T_*) is done: tricks, a policy, the climb and the unstick.
func _finish(me: GSBotContact, world: GSBotWorld, p: GSBotProfile, now: float, dt: float, did: int, out: GSBotIntent) -> GSBotIntent:
	aim._n.think_end(self, me, world, p, now, dt, did, out)
	return out
