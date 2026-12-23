extends RefCounted

## A brain that leaves the native mind in the middle of a fight against one that was in script all along: from then on they
## must think the same, so nothing the mind kept (the strafe, the marks, the standoff's clock) may be lost in the hand-over.

const MindParity := preload("res://examples/native_parity_mind.gd")
const BRAINS := 12
const TICK := 1.0 / 30.0
## Longer than GSBotBrain.STALE_FIGHT, so a standoff begun in the mind goes stale in script.
const SECONDS := 14.0


## An empty string when every think matched, else what differed; [param stats] gets the counts.
static func run(stats: Dictionary) -> String:
	stats["fought"] = 0
	stats["left"] = 0
	stats["pushed"] = 0
	var body := GSBotBrain.native_body
	var why := ""
	for id in range(1, BRAINS + 1):
		GSBotBrain.native_body = body and id % 2 == 0  # odd ones fight through fight_act, even ones think whole
		why = _standoff(id, stats)
		if why != "":
			why = "standoff of bot %d %s" % [id, why]
			break
	GSBotBrain.native_body = body
	if why == "" and GSBotBrain._fight_available() and (int(stats["fought"]) == 0 or int(stats["pushed"]) == 0):
		return "no standoff begun in the mind went stale in script: %s" % stats
	return why


static func _standoff(id: int, stats: Dictionary) -> String:
	var preset: String = MindParity.PRESETS[id % 4]
	var brains: Array[GSBotBrain] = [MindParity._brain(id, preset), MindParity._brain(id, preset)]
	brains[1].leave_native()
	var me := GSBotContact.make(id, Vector3.ZERO)
	var them := GSBotContact.make(90, Vector3(0, 0, -minf(brains[0].settings.profile.range, 25.0)))
	me.team = 1
	them.team = 2
	var worlds: Array[GSBotWorld] = [MindParity._world([me, them], [false]), MindParity._world([me, them], [false])]
	var leave := 4.0 + 0.3 * id
	var now := 0.0
	while now < SECONDS:
		now += TICK
		them.velocity = Vector3(3.0 if fmod(now, 1.6) < 0.8 else -3.0, 0, 0)
		them.position += them.velocity * TICK
		if brains[0].aim.is_native() and now >= leave:
			stats["fought"] += brains[0].fights_native
			stats["left"] += 1
			brains[0].leave_native()
		var a := brains[0].think(me, worlds[0], now)
		var b := brains[1].think(me, worlds[1], now)
		for field: StringName in MindParity.INTENT_FIELDS:
			if a.get(field) != b.get(field):
				return "t=%.2f (left the mind at %.2f): %s %s, in script %s" % [now, leave, field, a.get(field), b.get(field)]
		if b.state == &"fight" and now - brains[1]._fight_since > GSBotBrain.STALE_FIGHT:
			stats["pushed"] += 1
	return ""
