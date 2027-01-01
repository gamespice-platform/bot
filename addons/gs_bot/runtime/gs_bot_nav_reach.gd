extends RefCounted
## Ride reachability between nav islands, for [method GSBotNavCore.joined]: built once with the ride graph, so
## joined() is a lookup rather than a walk per call.

const NO_NEXT: Array = []  ## Read-only "no edges" default for graph lookups.


## Per island with a ride out of it, which islands rides reach from there (a walk over each from [param graph]).
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
static func reach_of(graph: Dictionary) -> Dictionary[int, PackedByteArray]:  # perf-lint: allow untyped_array the ride graph as _rides_between_islands builds it
	var size := 0
	for a: int in graph:
		size = maxi(size, a + 1)
		for b: int in graph[a]:
			size = maxi(size, b + 1)
	var out: Dictionary[int, PackedByteArray] = {}
	var queue := PackedInt32Array()
	for start: int in graph:
		var seen := PackedByteArray()
		seen.resize(size)
		seen[start] = 1
		queue.clear()
		queue.push_back(start)
		while not queue.is_empty():
			var at := queue[queue.size() - 1]
			queue.resize(queue.size() - 1)
			for next: int in graph.get(at, NO_NEXT):
				if seen[next] == 0:
					seen[next] = 1
					queue.push_back(next)
		out[start] = seen
	return out
