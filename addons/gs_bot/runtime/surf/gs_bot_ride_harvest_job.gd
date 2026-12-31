class_name GSBotRideHarvestJob
extends GSJob

## Replays episodes for [GSBotRideHarvest] a few at a time inside [member GSBotRideConfig.budget_msec], so a server never stalls a frame on it.
##
## The result's value is [member verdicts]: per episode [code]{episode, ok, score, landed, starts}[/code].

var verdicts: Array = []
var _result_type := GSResult
var _stream_type := GSRandomStream

var _harvest: GSBotRideHarvest
var _episodes: Array
var _index: int = 0
## -1 is the unperturbed replay, 0 and up the perturbed starts.
var _start: int = -1
var _landed: int = 0
var _base_ok: bool = false
var _rng: GSRandomStream = null
var _run: GSBotRideHarvest.Run = null
var _stopped: bool = false


func _init(harvest: GSBotRideHarvest, episodes: Array) -> void:
	_harvest = harvest
	_episodes = episodes


func _step() -> bool:
	if GSSimRideHarvest.slice(self):
		return true
	_finish(GSResult.success(verdicts))
	return false


func _progress() -> float:
	return 1.0 if _episodes.is_empty() else float(_index) / _episodes.size()
