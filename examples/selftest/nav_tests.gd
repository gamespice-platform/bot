extends "res://examples/selftest/policy_tests.gd"
## The navigation section of the bot suite: links, ladders, doors, stitches, routes, the bake and its cache, with the fake world they stand on.


class FakeVolume extends RefCounted:
	var kind := ""
	var spawnflags := 1
	var filter := ""
	var target := ""
	var entity := -1
	var record := {}
	var box := AABB()

	func bounds() -> AABB:
		return box


class FakeRider extends RefCounted:
	var parentname := "train"


class FakeNode extends RefCounted:
	var volume: FakeVolume = null
	var entity: Object = null
	var on := true

	func active() -> bool:
		return on


class FakeMover extends RefCounted:
	var touch := true


class FakeEntity extends RefCounted:
	var mover: FakeMover = FakeMover.new()
	var node: Node3D = null
	var index := 0
	var hit_half := Vector3.ZERO
	var hit_frame := Transform3D.IDENTITY


class FakeIo extends RefCounted:
	var destinations := {}
	var entities: Array = []


class FakeWorld extends RefCounted:
	var io := FakeIo.new()
	var volumes := FakeVolumes.new()
	var ladders: Array[AABB] = []

	func ladder_boxes() -> Array[AABB]:
		return ladders


class FakeVolumes extends RefCounted:
	var nodes: Array = []


static func _fake_volume(world: FakeWorld, kind: String, box: AABB, fields: Dictionary = {}, on: bool = true) -> void:
	var v := FakeVolume.new()
	v.kind = kind
	v.box = box
	v.entity = world.volumes.nodes.size()
	for k: String in fields:
		if k == "damage":
			v.record = {"damage": fields[k]}
		else:
			v.set(k, fields[k])
	var n := FakeNode.new()
	n.volume = v
	n.on = on
	world.volumes.nodes.append(n)


func _floors(centres: Array, size: Vector3) -> Array:
	var root := Node3D.new()
	add_child(root)
	var still := StaticBody3D.new()
	root.add_child(still)
	for centre: Vector3 in centres:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(size.x, 0.2, size.z)
		shape.shape = box
		shape.position = centre + Vector3(0.0, -0.1, 0.0)
		still.add_child(shape)
	await get_tree().physics_frame
	return [root, still]


## find_stitches joins islands a jump crosses and leaves a wide gap or a tall rise alone.
func _test_stitches() -> void:
	_section("stitches: a jumpable gap between islands is joined, an impossible gap or rise is not")
	var cases := [
		["near", Vector3(11.0, 0.0, 0.0), true],
		["wide gap", Vector3(13.0, 0.0, 0.0), false],
		["tall rise", Vector3(11.0, 1.2, 0.0), false],
		["low rise", Vector3(10.6, 0.5, 0.0), true],
		["just too tall", Vector3(11.0, 1.0, 0.0), true],
	]
	# a 48-unit crate (0.914 m) the mesh rounds to 0.9 or 1.0, by where its foot lies: a ride up either way
	for foot: float in [0.0, 0.03, 0.05, 0.08, -0.76]:
		cases.append(["48-unit crate from %.2f" % foot, Vector3(11.0, foot + 0.9144, 0.0), true, foot])
	for c: Array in cases:
		var foot: float = c[3] if c.size() > 3 else 0.0
		var made := await _floors([Vector3(0.0, foot, 0.0), c[1]], Vector3(10.0, 0.0, 10.0))
		var nav := GSBotNav.new()
		var baked := nav.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
		var count := nav.find_stitches(GSBotLinks.STITCH_ID)
		if c.size() > 3:
			_check(nav.joined(Vector3(0.0, foot, 0.0), c[1]), "stitch %s: the ride goes up" % c[0], "%d rides" % count)
		_check(baked.ok and (count > 0) == c[2], "stitch %s: %s" % [c[0], "joined" if c[2] else "left apart"], str(count))
		if c[0] == "just too tall":
			_check(not nav.joined(Vector3.ZERO, c[1]), "stitch just too tall: a drop, no ride up", "%d rides" % count)
		nav.clear()
		made[0].queue_free()
	_done()


## join_step spreads join's drop, hop and stitch search over calls and adds the very edges join does.
func _test_join_sliced() -> void:
	_section("links: join_step adds join's edges a slice at a time, the nav held unready until done")
	var made := await _floors([Vector3.ZERO, Vector3(11.0, 0.0, 0.0), Vector3(0.0, -3.0, 10.0), Vector3(0.0, 0.0, -13.0)], Vector3(10.0, 0.0, 10.0))
	var agent := {"radius": 0.35, "height": 1.0, "climb": 0.4}
	var whole := GSBotNav.new()
	var sliced := GSBotNav.new()
	var baked := whole.bake(made[0], agent, 0, [made[1]]).ok and sliced.bake(made[0], agent, 0, [made[1]]).ok
	var at_once := GSBotLinks.new().join(whole)
	var links := GSBotLinks.new()
	var calls := 1
	var held := true
	while not links.join_step(sliced, Time.get_ticks_usec() + 1) and calls < 100000:
		calls += 1
		var way: PackedVector3Array = sliced.route(Vector3.ZERO, Vector3(11.0, 0.0, 0.0))["points"]
		held = held and not sliced.is_ready() and way.is_empty()
	_check(baked and int(at_once.get("drops", 0)) > 0 and int(at_once.get("hops", 0)) > 0 and int(at_once.get("stitches", 0)) > 0,
		"the floors have drops, hops and stitches to find", str(at_once))
	_check(calls > 3 and held and sliced.is_ready(), "sliced: many calls, no route between them, ready after", str(calls))
	_check(links.joined == at_once and sliced.rides() == whole.rides(), "sliced: the same stats and the same edges, ids and order",
		"%s vs %s, %d vs %d edges" % [links.joined, at_once, sliced.rides().size(), whole.rides().size()])
	# Rides found while held reach the server together when the hold ends: every one a live link.
	_check(sliced._ride_of_link.size() == sliced.rides().size() and not sliced.rides().is_empty(), "sliced: every edge is a link on the server once the hold ends",
		"%d links, %d edges" % [sliced._ride_of_link.size(), sliced.rides().size()])
	# The finders called on a nav never held: the search must not see its own hold (closest() then answers its input).
	var plain := GSBotNav.new()
	var _plain_baked := plain.bake(made[0], agent, 0, [made[1]])
	var _d := plain.find_drops(GSBotLinks.DROP_ID, GSBotLinks.DROP_MIN)
	var _h := plain.find_hops(GSBotLinks.HOP_ID)
	var _s := plain.find_stitches(GSBotLinks.STITCH_ID)
	_check(sliced.rides() == plain.rides(), "sliced: the edges the finders add on a nav never held",
		"%d vs %d edges" % [sliced.rides().size(), plain.rides().size()])
	plain.clear()
	whole.clear()
	sliced.clear()
	made[0].queue_free()
	_done()


## Teleports and touch doors read from a map's entities; a teleport is an edge the path crosses.
func _test_links() -> void:
	_section("links: a map's teleports join the mesh, touch doors are found, what a runner cannot fire is left out")
	var made := await _floors([Vector3(0.0, 0.0, 0.0), Vector3(30.0, 0.0, 0.0)], Vector3(10.0, 0.0, 10.0))
	var world := FakeWorld.new()
	world.io.destinations = {"far": {"at": [30.0, 0.05, 0.0]}, "air": {"at": [30.0, 20.0, 0.0]}}
	_fake_volume(world, "teleport", AABB(Vector3(3.0, 0.0, -1.0), Vector3(1.0, 2.0, 2.0)), {"target": "far"})
	_fake_volume(world, "teleport", AABB(Vector3(-3.0, 0.0, -1.0), Vector3(1.0, 2.0, 2.0)), {"target": "far"}, false)
	_fake_volume(world, "teleport", AABB(Vector3(-3.0, 0.0, 3.0), Vector3(1.0, 2.0, 1.0)), {"target": "far", "filter": "terrorists"})
	_fake_volume(world, "teleport", AABB(Vector3(-3.0, 0.0, -4.0), Vector3(1.0, 2.0, 1.0)), {"target": "far", "spawnflags": 2})
	_fake_volume(world, "teleport", AABB(Vector3(-3.0, 0.0, 2.0), Vector3(1.0, 2.0, 1.0)), {"target": "nowhere"})
	_fake_volume(world, "teleport", AABB(Vector3(0.0, 8.0, 0.0), Vector3(1.0, 2.0, 1.0)), {"target": "far"})
	_fake_volume(world, "teleport", AABB(Vector3(1.0, 0.0, 3.0), Vector3(1.0, 2.0, 1.0)), {"target": "air"})
	var door := FakeEntity.new()
	door.index = 41
	door.hit_half = Vector3(0.1, 1.5, 1.0)
	door.hit_frame = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, -4.0))
	world.io.entities.append(door)
	var button := FakeEntity.new()
	button.mover.touch = false
	button.hit_half = Vector3.ONE
	world.io.entities.append(button)

	var links := GSBotLinks.read(world)
	_check(links.teleports.size() == 3 and links.skipped == {"disabled": 1, "filtered": 1, "flags": 1, "no_destination": 1},
		"read: three teleports a runner can fire, four left out with their reasons", str(links.describe()))
	_check(links.doors.size() == 1 and int(links.doors[0]["index"]) == 41, "read: one touch door; a mover that is not touched is not one")
	_check(links.doors_touched(Vector3(0.0, 0.0, -3.5), 0.35, 1.8) == PackedInt32Array([41])
		and links.doors_touched(Vector3(0.0, 0.0, 0.0), 0.35, 1.8).is_empty(), "a body walking into the door touches it, one across the room does not")

	var nav := GSBotNav.new()
	var baked := nav.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var goal := Vector3(30.0, 0.0, 0.0)
	var before := nav.path(Vector3(-2.0, 0.0, 0.0), goal)
	_check(baked.ok and (before.is_empty() or before[before.size() - 1].x < 6.0), "without the links the far floor is out of reach")
	var stats := links.join(nav)
	_check(int(stats.get("joined", 0)) == 1 and int(stats.get("off_mesh", 0)) == 1 and int(stats.get("stranded", 0)) == 1, "join: the one on the floor joins, the one in mid-air has no floor, the one landing in mid-air is stranded", str(stats))
	var after := nav.path(Vector3(-2.0, 0.0, 0.0), goal)
	_check(not after.is_empty() and after[after.size() - 1].distance_to(goal) < 0.8, "with them the path reaches the far floor")
	var hop := nav.route(Vector3(-2.0, 0.0, 0.0), goal)
	var mark := (hop["rides"] as PackedInt32Array).find(GSBotLinks.TELEPORT_ID)
	var points: PackedVector3Array = hop["points"]
	_check(mark >= 0 and points[mark].x > 2.9 and points[mark].x < 4.1 and points[mark + 1].distance_to(Vector3(30.0, 0.05, 0.0)) < 0.6,
		"the route says where the teleport starts (inside its box) and lands", str(hop["rides"]))
	var empty := GSBotLinks.read(null)
	_check(empty.teleports.is_empty() and empty.kills.is_empty() and empty.doors.is_empty(), "no map, no links")
	nav.clear()
	made[0].queue_free()
	_done()


## One roaming bot on a toy body for [param seconds]: ground below x 0, a platform 4 m up from x 0, a ladder on its face.
## The body climbs as GameSpice Player Controller's ladder mode does: forward into the ladder's face is up.
## With [param links] and [param door_x], a touch door stands across the corridor at that x and holds the body back until [method GSBotLinks.doors_touched] names it.
func _ladder_run(world: GSBotWorld, ladder: AABB, seconds: float, links: GSBotLinks = null, door_x: float = 0.0, start_x: float = -6.0) -> Dictionary:
	var me := GSBotContact.make(1, Vector3(start_x, 0.0, 0.0))
	var door_open := links == null
	me.view_yaw = 90.0
	me.view_pitch = 0.0
	world.contacts_fn = func() -> Array: return [me]
	var brain := GSBotBrain.new(5)
	var t := 0.0
	var top := 0.0
	var climbed := false
	var opened_at := -1.0
	while t < seconds:
		var intent := brain.think(me, world, t)
		me.view_yaw = intent.yaw
		me.view_pitch = intent.pitch
		var y := deg_to_rad(intent.yaw)
		var forward := Vector3(-sin(y), 0.0, -cos(y))
		var right := Vector3(cos(y), 0.0, -sin(y))
		var wish := (right * intent.move.x + forward * intent.move.y) * 3.81
		var hull := AABB(me.position - Vector3(0.4, 0.0, 0.4), Vector3(0.8, 1.8, 0.8))
		if links != null and not door_open and not links.doors_touched(me.position, 0.35, 1.8).is_empty():
			door_open = true
			opened_at = t
		var away := Vector3(-1.0, 0.0, 0.0)
		if hull.intersects(ladder) and -wish.dot(away) > 0.1 and me.position.y < 4.0:
			me.position.y += -wish.dot(away) * TICK
			climbed = true
		else:
			me.position += wish * TICK
			if not door_open:
				me.position.x = minf(me.position.x, door_x - 0.45)
			if me.position.y < 3.9:
				me.position.x = minf(me.position.x, -0.55)
			var floor_y := 4.0 if me.position.y >= 3.9 and me.position.x > -0.6 else 0.0
			me.position.y = maxf(floor_y, me.position.y - 10.0 * TICK)
		top = maxf(top, me.position.y)
		t += TICK
	return {"position": me.position, "top": top, "climbed": climbed, "door_open": door_open, "opened_at": opened_at}


## A bot reaches a platform only a ladder leads to: the nav links it, the brain walks to its foot, climbs and steps off.
func _test_ladders() -> void:
	_section("ladders: a platform only a ladder reaches is reached")
	var made := await _floors([Vector3(-5.0, 0.0, 0.0), Vector3(5.0, 4.0, 0.0)], Vector3(10.0, 0.0, 10.0))
	var ladder := AABB(Vector3(-0.2, 0.0, -0.5), Vector3(0.2, 4.0, 1.0))
	var fake := FakeWorld.new()
	fake.ladders.append(ladder)
	fake.ladders.append(AABB(Vector3(-0.2, 0.0, 3.0), Vector3(0.2, 0.5, 1.0)))
	var links := GSBotLinks.read(fake)
	var nav := GSBotNav.new()
	var baked := nav.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var goal := Vector3(5.0, 4.0, -3.0)
	var walked := nav.path(Vector3(-6.0, 0.0, 0.0), goal)
	_check(baked.ok and (walked.is_empty() or walked[walked.size() - 1].distance_to(goal) > 1.0), "without ladder links the platform is out of reach")
	var world := GSBotWorld.new()
	world.waypoints_fn = func() -> PackedVector3Array: return PackedVector3Array([goal])
	world.route_detail_fn = func(from: Vector3, to: Vector3) -> Dictionary: return nav.route(from, to)
	var without := _ladder_run(world, ladder, 30.0)
	_check((without["top"] as float) < 0.5, "with no ladder links a bot never leaves the floor", str(without))
	var stats := links.join(nav)
	_check(links.ladders.size() == 2 and int(stats.get("ladders", 0)) == 1, "one of two ladders joins: the stub that rises under a metre does not", str(stats))
	var route := nav.route(Vector3(-6.0, 0.0, 0.0), goal)
	var rides: PackedInt32Array = route["rides"]
	var points: PackedVector3Array = route["points"]
	var mark := rides.find(GSBotLinks.LADDER_ID)
	_check(mark >= 0 and points[mark].y < 0.5 and points[mark + 1].y > 3.5, "the route crosses the ladder from its foot to its top", str(rides))
	_check(not links.ladder_of(GSBotLinks.LADDER_ID).is_empty() and links.ladder_of(GSBotLinks.LADDER_ID + 1).is_empty(), "ladder_of answers for the joined ladder only")

	world.ladder_fn = links.ladder_of
	var run := _ladder_run(world, ladder, 30.0)
	var at: Vector3 = run["position"]
	_check(run["climbed"] and at.y > 3.9 and at.x > 0.3, "with it the bot climbs and is on the platform", str(run))
	nav.clear()
	var nav2 := GSBotNav.new()
	nav2.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var shared := GSBotLinks.link_ladders(nav2, [ladder, AABB(Vector3(-0.2, 0.0, 3.0), Vector3(0.2, 0.5, 1.0))])
	_check(shared != null and not shared.ladder_of(GSBotLinks.LADDER_ID).is_empty(), "link_ladders joins the tall ladder and hands back ladder_of")
	_check(GSBotLinks.link_ladders(nav2, []) == null and GSBotLinks.link_ladders(nav2, [AABB(Vector3(-0.2, 0.0, 3.0), Vector3(0.2, 0.5, 1.0))]) == null, "no ladders, or none tall enough, give null")
	nav2.clear()
	made[0].queue_free()
	_done()


class FakeSlide extends FakeMover:
	var start_open := false
	var solid := true
	var kind := "slide"

	func is_animatable() -> bool:
		return true

	func transform_at(_a: float, _b: float) -> Transform3D:
		return Transform3D(Basis.IDENTITY, Vector3(0.0, 3.0, 0.0))


class FakeLift extends FakeSlide:
	var direction := Vector3.UP
	var distance := 4.0


## A ride down: pushed into the face until the controller has the climber on, then backed down, done at the foot; aimed at the
## middle of the thin axis, so a climber still faces the face.
func _test_climb_down() -> void:
	_section("ladders: a ride down pushes into the face, then backs down, and is done at the foot")
	var box := AABB(Vector3(-0.5, 0.0, -0.1), Vector3(1.0, 4.0, 0.2))
	var ride := GSBotClimb.begin({"box": box, "to": Vector3(0.0, 0.0, 1.0)}, 10.0)
	var grab := ride.step(Vector3(-0.4, 4.0, 0.5), 10.1)
	_check(not grab["done"] and grab["move"] == Vector2(0.0, 1.0) and absf(float(grab["yaw"])) < 0.01,
		"the descent first pushes into the face, on the thin axis (yaw %s)" % [grab.get("yaw")])
	var down := ride.step(Vector3(0.0, 3.0, 0.5), 11.5)
	_check(not down["done"] and down["move"] == Vector2(0.0, -1.0), "then backs down the ladder", str(down))
	_check(ride.step(Vector3(0.0, 0.2, 0.5), 13.0)["done"], "and is done at the foot")
	_done()


## A touch door shuts the corridor to the ladder: the bake sees it posed open, the bot walks into it, it opens, then the ladder is climbed.
func _test_door_then_ladder() -> void:
	_section("door then ladder: a bot opens a touch door in its way, then climbs")
	var made := await _floors([Vector3(-5.0, 0.0, 0.0), Vector3(5.0, 4.0, 0.0)], Vector3(10.0, 0.0, 10.0))
	var root: Node3D = made[0]
	var door_node := StaticBody3D.new()
	var door_shape := CollisionShape3D.new()
	var door_box := BoxShape3D.new()
	door_box.size = Vector3(0.2, 2.5, 10.0)
	door_shape.shape = door_box
	door_node.add_child(door_shape)
	door_node.position = Vector3(-6.5, 1.25, 0.0)
	root.add_child(door_node)
	await get_tree().physics_frame
	var ladder := AABB(Vector3(-0.2, 0.0, -0.5), Vector3(0.2, 4.0, 1.0))
	var fake := FakeWorld.new()
	fake.ladders.append(ladder)
	var door := FakeEntity.new()
	door.index = 7
	door.mover = FakeSlide.new()
	door.node = door_node
	door.hit_half = Vector3(0.1, 1.25, 5.0)
	door.hit_frame = Transform3D(Basis.IDENTITY, Vector3(-6.5, 1.25, 0.0))
	fake.io.entities.append(door)
	var links := GSBotLinks.read(fake)
	_check(links.doors.size() == 1 and links.swings.size() == 1 and links.ladders.size() == 1, "read: the door is a touch door and a swing, the ladder is kept", str(links.describe()))
	var params := {"radius": 0.35, "height": 1.0, "climb": 0.4}
	var shut := GSBotNav.new()
	var shut_baked := shut.bake(root, params, 0, [made[1], door_node])
	var wall := Vector3(-3.0, 0.0, 0.0)
	var shut_walk := shut.path(Vector3(-9.0, 0.0, 0.0), wall) if shut_baked.ok else PackedVector3Array()
	shut.clear()
	_check(shut_baked.ok and (shut_walk.is_empty() or shut_walk[shut_walk.size() - 1].distance_to(wall) > 1.0), "baked shut, the door walls the corridor off")
	var undo := links.pose_open()
	var nav := GSBotNav.new()
	var baked := nav.bake(root, params, 0, [made[1], door_node])
	links.restore(undo)
	_check(baked.ok and is_equal_approx(door_node.position.y, 1.25), "baked with the door posed open, put back after")
	links.join(nav)
	var goal := Vector3(5.0, 4.0, -3.0)
	var world := GSBotWorld.new()
	world.waypoints_fn = func() -> PackedVector3Array: return PackedVector3Array([goal])
	world.route_detail_fn = func(from: Vector3, to: Vector3) -> Dictionary: return nav.route(from, to)
	world.ladder_fn = links.ladder_of
	var stuck := _ladder_run(world, ladder, 40.0, GSBotLinks.new(), -6.5, -9.0)
	_check(not stuck["door_open"] and not stuck["climbed"] and (stuck["position"] as Vector3).x < -6.5, "control: nothing opens the door, the bot stays behind it", str(stuck))
	var run := _ladder_run(world, ladder, 40.0, links, -6.5, -9.0)
	var at: Vector3 = run["position"]
	_check(run["door_open"] and (run["opened_at"] as float) > 0.0, "the bot walked into the door and opened it", str(run))
	_check(run["climbed"] and at.y > 3.9 and at.x > 0.3, "and then climbed the ladder to the platform", str(run))
	nav.clear()
	root.queue_free()
	_done()


## A shot button from GameSpice Map's export is a gadget only when a game applies the export.
func _test_unlock_export() -> void:
	_section("unlock export: opt-in shoot gadgets and door hints")
	var made := await _floors([Vector3(0.0, 0.0, 0.0)], Vector3(20.0, 0.0, 6.0))
	var nav := GSBotNav.new()
	var baked := nav.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var export := {"openers": {7: {"index": 7, "kind": "shoot", "name": "job", "box": AABB(Vector3(4.0, 0.0, -1.0), Vector3(1.0, 1.0, 1.0))}},
		"doors": [{"entity": 9, "box": AABB(Vector3(8.0, 0.0, -1.0), Vector3(0.2, 2.0, 2.0)), "opens": "output", "opened_by": [{"index": 7, "kind": "shoot", "hops": 2}]}],
		"teleports": []}
	var plain := GSBotLinks.read(FakeWorld.new())
	_check(baked.ok and plain.gadgets.is_empty() and plain.next_gadget(nav, Vector3(-6.0, 0.0, 0.0), {}, true).is_empty(), "without the export nothing is added")
	var links := GSBotLinks.read(FakeWorld.new(), {"nav_export": export})
	_check(links.gadgets.size() == 1 and links.gadgets[0]["kind"] == "shoot" and (links.gadgets[0]["feeds"] as PackedInt32Array) == PackedInt32Array([9]),
		"with it the shot button is a gadget that feeds the door", str(links.gadgets))
	_check(links.unlock_doors.size() == 1 and int(links.unlock_doors[0]["entity"]) == 9, "the door keeps its opener hint")
	var next := links.next_gadget(nav, Vector3(-6.0, 0.0, 0.0), {}, true)
	_check(not next.is_empty() and int(next["index"]) == 7, "a blocked bot is sent to it", str(next))
	_check(links.next_gadget(nav, Vector3(-6.0, 0.0, 0.0), {}).is_empty(), "it is not wanted for a teleport, so only the blocked pass takes it")
	_check(links.at_gadget(links.gadgets[0], Vector3(3.0, 0.0, 0.0)) and not links.at_gadget(links.gadgets[0], Vector3(-6.0, 0.0, 0.0)), "in reach of the shot, and not far off")
	nav.clear()
	made[0].queue_free()
	_done()


## Kill volumes cut out of the mesh: a path stops short of one, a harmless volume is not cut.
func _test_kill_avoidance() -> void:
	_section("kill avoidance: a path ends short of a kill volume")
	var made := await _floors([Vector3(0.0, 0.0, 0.0)], Vector3(40.0, 0.0, 6.0))
	var world := FakeWorld.new()
	_fake_volume(world, "hurt", AABB(Vector3(-1.0, -0.2, -4.0), Vector3(2.0, 1.0, 8.0)), {"damage": 1000.0})
	_fake_volume(world, "hurt", AABB(Vector3(8.0, -0.2, -4.0), Vector3(2.0, 1.0, 8.0)), {"damage": 10.0})
	_fake_volume(world, "hurt", AABB(Vector3(14.0, -0.2, -4.0), Vector3(2.0, 1.0, 8.0)), {"damage": 1000.0}, false)
	_fake_volume(world, "hurt", AABB(Vector3(-12.0, 6.0, -4.0), Vector3(2.0, 1.0, 8.0)), {"damage": 1000.0})
	var links := GSBotLinks.read(world)
	_check(links.kills.size() == 2 and links.skipped == {"disabled": 1}, "read: only enabled volumes that kill count (the weak and the disabled do not)", str(links.describe()))
	_check(is_equal_approx(links.kills[0].size.x, 2.8), "a kill box is grown by the margin", str(links.kills[0]))
	var rail := FakeWorld.new()
	_fake_volume(rail, "hurt", AABB(Vector3.ZERO, Vector3.ONE), {"damage": 1000.0})
	_fake_volume(rail, "hurt", AABB(Vector3.ZERO, Vector3.ONE), {"damage": 1000.0})
	rail.volumes.nodes[0].entity = FakeRider.new()
	_fake_volume(rail, "hurt", AABB(Vector3.ZERO, Vector3.ONE), {"damage": 1000.0})
	rail.volumes.nodes[2].volume.filter = "red_only"
	var riding := GSBotLinks.read(rail)
	_check(riding.guarded.is_empty(), "a filtered hurt is not listed unless asked for")
	var guards := GSBotLinks.read(rail, {"guard": 20.0, "body": 2.0}).guarded
	var rest: AABB = rail.volumes.nodes[2].volume.bounds()
	_check(guards.size() == 1 and guards[0]["filter"] == "red_only" and guards[0]["node"] == rail.volumes.nodes[2]
		and (guards[0]["box"] as AABB).is_equal_approx(AABB(rest.position - Vector3(0.4, 2.0, 0.4), rest.size + Vector3(0.8, 2.0, 0.8))),
		"guard: the filtered hurt, as the box its victims' feet stay out of", str(guards))
	_check(riding.kills.size() == 1 and riding.skipped == {"carried": 1, "filtered": 1}, "a kill volume on a mover, or for one side, is left out", str(riding.describe()))

	var plain := GSBotNav.new()
	var open := plain.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var end := Vector3(15.0, 0.0, 0.0)
	var through := plain.path(Vector3(-15.0, 0.0, 0.0), end)
	_check(open.ok and not through.is_empty() and through[through.size() - 1].distance_to(end) < 0.6, "without avoidance the path crosses the kill volume")
	plain.clear()

	var nav := GSBotNav.new()
	links.carve(nav)
	var baked := nav.bake(made[0], {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [made[1]])
	var stopped := nav.path(Vector3(-15.0, 0.0, 0.0), end)
	var last: Vector3 = stopped[stopped.size() - 1] if not stopped.is_empty() else Vector3.INF
	_check(baked.ok and not stopped.is_empty() and last.x < -1.0 and last.x > -3.5, "with it the path stops short of the volume", str(last))
	var same_side := nav.path(Vector3(-15.0, 0.0, 0.0), Vector3(-6.0, 0.0, 2.0))
	_check(not same_side.is_empty() and same_side[same_side.size() - 1].distance_to(Vector3(-6.0, 0.0, 2.0)) < 0.6, "and its own side of the floor is still walked")
	var weak := nav.path(Vector3(5.0, 0.0, 0.0), Vector3(12.0, 0.0, 0.0))
	_check(not weak.is_empty() and weak[weak.size() - 1].distance_to(Vector3(12.0, 0.0, 0.0)) < 0.6, "a volume that does not kill is walked through")
	_check(nav.describe()["avoid"] == 2, "describe counts the boxes avoided")
	nav.clear()
	made[0].queue_free()
	_done()


## A wall from (0, 0, -5) to (0, 0, 5), two metres high: what [method _wall_los] answers.
static func _wall_los(a: Vector3, b: Vector3) -> bool:
	if signf(a.x) == signf(b.x) or a.x == 0.0 or b.x == 0.0:
		return true
	var f := a.x / (a.x - b.x)
	var hit := a.lerp(b, f)
	return hit.y > 2.0 or absf(hit.z) > 5.0


func _test_hiding() -> void:
	_section("hiding: out of sight lines, apart, and away")
	# Watchers all on the west of the wall; one spot behind it, one in front.
	var watchers := PackedVector3Array()
	for i in range(10):
		watchers.append(Vector3(-6.0, 1.6, -4.0 + i))
	var spots := GSBotHiding.survey(PackedVector3Array([Vector3(2.0, 0.0, 0.0), Vector3(-2.0, 0.0, 0.0), Vector3(2.0, 0.0, 12.0)]), watchers, _wall_los)
	_check(is_zero_approx(float(spots[0]["exposure"])) and is_equal_approx(float(spots[1]["exposure"]), 1.0),
		"a spot behind the wall is hidden from every watcher, one in front from all", "%s" % [spots.map(func(s: Dictionary) -> float: return s["exposure"])])
	_check(float(spots[2]["exposure"]) > 0.5, "and one past the wall's end is seen round it")
	var stream := GSRandomStream.new(7)
	var best := GSBotHiding.choose(spots, Vector3.ZERO, PackedVector3Array([Vector3(-8.0, 0.0, 0.0)]), PackedVector3Array(), stream, 1.0)
	_check((best["at"] as Vector3).is_equal_approx(Vector3(2.0, 0.0, 0.0)), "a skilled hider picks the hidden one")
	var apart := GSBotHiding.choose(spots, Vector3.ZERO, PackedVector3Array(), PackedVector3Array([Vector3(2.0, 0.0, 0.5)]), stream, 1.0)
	_check(not (apart["at"] as Vector3).is_equal_approx(Vector3(2.0, 0.0, 0.0)), "but not the one beside a spot another hider took")
	var none := GSBotHiding.choose(spots, Vector3.ZERO, PackedVector3Array(), PackedVector3Array(), stream, 1.0, func(_at: Vector3) -> bool: return false)
	_check(none.is_empty(), "and nothing when nothing is reachable")
	var away := GSBotHiding.flee_spot(spots, Vector3(0.5, 0.0, -2.5), Vector3(-3.0, 0.0, -3.0), Vector3(-3.0, 1.6, -3.0), _wall_los, PackedVector3Array(), 25.0, 2.0)
	_check(not away.is_empty() and (away["at"] as Vector3).x > 0.0, "running from a seeker goes behind the wall, not past it")
	_done()


func _test_stranded() -> void:
	_section("stranded: stuck on a sealed island for bot_stranded_sec reports once per interval; moving or 0 never does")
	var world := GSBotWorld.new()
	world.walkable_fn = func(_at: Vector3) -> Vector3: return Vector3.INF
	var un := GSBotUnstick.new(GSRandomStream.new(1))
	var fired: Array[float] = []
	for i in 20 * 64:
		var t := float(i) / 64.0
		un.step(Vector3.ZERO, true, t, world, 6.0)
		if un.stranded:
			fired.append(t)
	_check(fired.size() >= 2 and fired[0] > 5.0 and fired[0] < 9.0, "reported once the interval passed", str(fired))
	_check(fired.size() >= 2 and absf((fired[1] - fired[0]) - 6.0) < 0.1, "and again a full interval later if the game did nothing", str(fired))
	var off := GSBotUnstick.new(GSRandomStream.new(1))
	var any_off := false
	for i in 20 * 64:
		off.step(Vector3.ZERO, true, float(i) / 64.0, world, 0.0)
		any_off = any_off or off.stranded
	_check(not any_off, "stranded_sec 0 never reports")
	var walker := GSBotUnstick.new(GSRandomStream.new(1))
	var any_walk := false
	for i in 20 * 64:
		walker.step(Vector3(float(i) * 0.05, 0.0, 0.0), true, float(i) / 64.0, world, 6.0)
		any_walk = any_walk or walker.stranded
	_check(not any_walk, "a bot that moves is not stranded")
	# The body never moves (a wall, a sealed island): the brain must carry the flag on the intent.
	var sealed := GSBotWorld.new()
	sealed.waypoints_fn = func() -> PackedVector3Array: return PackedVector3Array([Vector3(10.0, 0.0, 0.0)])
	var me := GSBotContact.make(7, Vector3.ZERO)
	sealed.contacts_fn = func() -> Array: return [me]
	var brain := GSBotBrain.new(7)
	var seen := 0
	for i in 20 * 64:
		var intent := brain.think(me, sealed, float(i) / 64.0)
		seen += 1 if intent.stranded else 0
	_check(seen >= 2, "the brain sets GSBotIntent.stranded when held still", str(seen))
	_done()


func _test_search() -> void:
	_section("searching: likely places first, crossed off once seen, a sound brings them back")
	var search := GSBotSearch.new()
	search.setup([{"at": Vector3(0.0, 0.0, -8.0), "exposure": 0.0}, {"at": Vector3(0.0, 0.0, 8.0), "exposure": 1.0}], 0.5)
	var stream := GSRandomStream.new(3)
	var first := search.next(Vector3.ZERO, 0.0, PackedVector3Array(), stream)
	_check((first["at"] as Vector3).z < 0.0, "with map knowledge the hidden place is first")
	var claimed := search.next(Vector3.ZERO, 0.0, PackedVector3Array([Vector3(0.0, 0.0, -8.0)]), stream)
	_check((claimed["at"] as Vector3).z > 0.0, "and another seeker's place is left to them")
	var seen := search.observe(Vector3(0.0, 1.6, 0.0), Vector3(0.0, 0.0, -1.0), 110.0, 50.0, func(_a: Vector3, _b: Vector3) -> bool: return true, 1.0)
	_check(seen == 1 and search.unlooked(1.0) == 1, "looking at it crosses it off, and only what is in the cone")
	search.heard(Vector3(0.0, 0.0, -7.0), 2.0)
	_check(search.unlooked(2.0) == 2, "a sound near it puts it back")
	_done()


## A roaming bot with one place to go, walked at 4 m/s for [param seconds]: where it went.
func _walk_roam(world: GSBotWorld, seconds: float) -> PackedVector3Array:
	var me := GSBotContact.make(1, Vector3.ZERO)
	world.contacts_fn = func() -> Array: return [me]
	var brain := GSBotBrain.new(5)
	var trail := PackedVector3Array()
	var t := 0.0
	while t < seconds:
		var intent := brain.think(me, world, t)
		me.view_yaw = intent.yaw
		me.view_pitch = intent.pitch
		var y := deg_to_rad(intent.yaw)
		var forward := Vector3(-sin(y), 0.0, -cos(y))
		var right := Vector3(cos(y), 0.0, -sin(y))
		me.position += (right * intent.move.x + forward * intent.move.y) * 4.0 * TICK
		trail.append(me.position)
		t += TICK
	return trail


func _test_route() -> void:
	_section("roaming: a route from the world is walked corner by corner")
	var goal := Vector3(10.0, 0.0, 0.0)
	var straight := GSBotWorld.new()
	straight.waypoints_fn = func() -> PackedVector3Array: return PackedVector3Array([goal])
	var plain := _walk_roam(straight, 1.5)
	var off_line := 0.0
	for at in plain:
		off_line = maxf(off_line, absf(at.z))
	_check(plain[plain.size() - 1].x > 4.0 and off_line < 1.0, "with no route it walks straight at the waypoint", "x %.1f, %.1f m off the line" % [plain[plain.size() - 1].x, off_line])

	var asked := [0]
	var routed := GSBotWorld.new()
	routed.waypoints_fn = func() -> PackedVector3Array: return PackedVector3Array([goal])
	# Round the end of a wall standing between the bot and the waypoint.
	routed.route_fn = func(_from: Vector3, to: Vector3) -> PackedVector3Array:
		asked[0] += 1
		return PackedVector3Array([Vector3(0.0, 0.0, 6.0), Vector3(8.0, 0.0, 6.0), to])
	var trail := _walk_roam(routed, 7.0)
	var rounded := false
	var arrived := false
	for at in trail:
		rounded = rounded or (at.z > 5.0 and at.x < 1.5)
		arrived = arrived or (rounded and at.distance_to(goal) < 2.5)
	_check(rounded, "with a route it goes to the first corner first, not at the waypoint")
	_check(arrived and asked[0] == 1, "and on to the waypoint, asking for the route once", "asked %d" % asked[0])
	_done()


func _test_nav() -> void:
	_section("walking: a mesh baked from colliders, a path round a wall")
	var root := Node3D.new()
	add_child(root)
	var still := StaticBody3D.new()
	root.add_child(still)
	for part: Array in [[Vector3(30.0, 0.2, 30.0), Vector3(0.0, -0.1, 0.0)], [Vector3(0.4, 3.0, 20.0), Vector3(0.0, 1.5, -4.0)]]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = part[0]
		shape.shape = box
		shape.position = part[1]
		still.add_child(shape)
	# A "door" body across the gap: not passed in, so not baked.
	var door := StaticBody3D.new()
	root.add_child(door)
	var panel := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(0.4, 3.0, 8.0)
	panel.shape = slab
	panel.position = Vector3(0.0, 1.5, 10.0)
	door.add_child(panel)
	await get_tree().physics_frame
	var nav := GSBotNav.new()
	var baked := nav.bake(root, {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [still])
	_check(baked.ok and nav.is_ready(), "it bakes and is ready on the same tick", str(baked.error.message if not baked.ok else ""))
	var length := nav.path_length(Vector3(-5.0, 0.0, -10.0), Vector3(5.0, 0.0, -10.0))
	_check(length > 12.0 and length < INF, "the path goes round the wall's end, not through it (10 m straight)", "%.1f m" % length)
	var through := nav.path_length(Vector3(-5.0, 0.0, 10.0), Vector3(5.0, 0.0, 10.0))
	_check(through < 12.0, "and through the doorway whose door was left out of the bake", "%.1f m" % through)
	var a := nav.random_point(GSRandomStream.new(9))
	var b := nav.random_point(GSRandomStream.new(9))
	_check(a.is_equal_approx(b) and absf(a.y) < 0.5, "a random point is on the floor, the same for the same seed")
	var polygons := nav.mesh.get_polygon_count()
	nav.clear()

	# In the background: nothing until it lands, then the same mesh, on the main thread.
	var landed: Array = []
	var started := nav.bake_in_background(root, {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [still],
		func(res: GSResult) -> void: landed.append([res.ok, OS.get_thread_caller_id() == OS.get_main_thread_id()]))
	var waiting := nav.is_baking() and nav.path(Vector3(-5.0, 0.0, -10.0), Vector3(5.0, 0.0, -10.0)).is_empty()
	_check(started.ok and (waiting or not GSPlatform.has_threads()), "a background bake starts, and answers no path before it lands")
	var frames := 0
	while landed.is_empty() and frames < 600:
		await get_tree().process_frame
		frames += 1
	_check(landed.size() == 1 and landed[0][0] and landed[0][1] and not nav.is_baking(),
		"it lands once, on the main thread", "%s after %d frames" % [str(landed), frames])
	var round_length := nav.path_length(Vector3(-5.0, 0.0, -10.0), Vector3(5.0, 0.0, -10.0))
	_check(nav.mesh.get_polygon_count() == polygons and round_length > 12.0 and round_length < INF,
		"the same mesh, and the same way round the wall", "%d polygons, %.1f m" % [nav.mesh.get_polygon_count(), round_length])

	# Taken in on the server's threads: ready some frames later, the same way round, its threads off once in.
	nav.take_in_async = true
	var later: Array = []
	var _late := nav.bake_in_background(root, {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [still],
		func(res: GSResult) -> void: later.append(res.ok))
	frames = 0
	while (later.is_empty() or not nav.is_ready()) and frames < 600:
		await get_tree().process_frame
		frames += 1
	var async_length := nav.path_length(Vector3(-5.0, 0.0, -10.0), Vector3(5.0, 0.0, -10.0))
	_check(later == [true] and nav.is_ready() and is_equal_approx(async_length, round_length),
		"taken in on the server's threads, it turns ready with the same way round", "%.1f m after %d frames" % [async_length, frames])
	for i in 3: # the server applies a map's settings on its next sync, in a physics step
		await get_tree().physics_frame
	_check(not NavigationServer3D.map_get_use_async_iterations(nav._map), "and the map's threads are off once it is in")
	nav.take_in_async = false

	# A bake cleared before it lands is dropped, never taken in over what replaced it.
	var stale: Array = []
	var _again := nav.bake_in_background(root, {"radius": 0.35, "height": 1.0, "climb": 0.4}, 0, [still],
		func(res: GSResult) -> void: stale.append(res.ok))
	nav.clear()
	for i in 60:
		await get_tree().process_frame
	_check(stale.is_empty() and not nav.is_baked() and not nav.is_baking(), "a bake cleared before it lands is dropped", str(stale))
	root.queue_free()
	_done()


func _test_nav_cache() -> void:
	_section("nav cache: off by default, hit on the same geometry, invalidated when it changes")
	var dir := "user://gs_bot_nav_cache_test"
	var agent := {"radius": 0.35, "height": 1.0, "climb": 0.4}
	var root := Node3D.new()
	add_child(root)
	var body := StaticBody3D.new()
	root.add_child(body)
	var floor_shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(20.0, 0.2, 20.0)
	floor_shape.shape = floor_box
	floor_shape.position = Vector3(0.0, -0.1, 0.0)
	body.add_child(floor_shape)
	await get_tree().physics_frame

	var plain := GSBotNav.new()
	_check(plain.cache_path().is_empty() and plain.bake(root, agent).ok and not plain.last_bake_cached, "off by default: no path, no cache hit")

	var nav := GSBotNav.new()
	nav.cache_dir = dir
	nav.cache_id = "toy map"
	DirAccess.remove_absolute(nav.cache_path())
	var first := nav.bake(root, agent)
	var polygons := nav.mesh.get_polygon_count()
	_check(first.ok and not nav.last_bake_cached and FileAccess.file_exists(nav.cache_path()), "a first bake misses and writes the file")

	var again := GSBotNav.new()
	again.cache_dir = dir
	again.cache_id = "toy map"
	var hit := again.bake(root, agent)
	_check(hit.ok and again.last_bake_cached and again.mesh.get_polygon_count() == polygons, "the same geometry hits and gives the same mesh", str(again.mesh.get_polygon_count()))
	_check(again.is_ready() and again.path_length(Vector3(-5.0, 0.0, -5.0), Vector3(5.0, 0.0, 5.0)) < INF, "a cached mesh answers paths")

	var landed: Array = []
	var bg := GSBotNav.new()
	bg.cache_dir = dir
	bg.cache_id = "toy map"
	var _started := bg.bake_in_background(root, agent, 0, [], func(res: GSResult) -> void: landed.append(res.ok))
	for i in 600:
		if not landed.is_empty():
			break
		await get_tree().process_frame
	_check(landed == [true] and bg.last_bake_cached, "a background bake of a cached map lands from the cache")

	var wall := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(0.4, 3.0, 12.0)
	wall.shape = wall_box
	wall.position = Vector3(0.0, 1.5, 0.0)
	body.add_child(wall)
	await get_tree().physics_frame
	var changed := GSBotNav.new()
	changed.cache_dir = dir
	changed.cache_id = "toy map"
	var rebaked := changed.bake(root, agent)
	_check(rebaked.ok and not changed.last_bake_cached and changed.mesh.get_polygon_count() != polygons, "changed geometry misses and rebakes", "%d vs %d" % [changed.mesh.get_polygon_count(), polygons])

	var after := GSBotNav.new()
	after.cache_dir = dir
	after.cache_id = "toy map"
	_check(after.bake(root, agent).ok and after.last_bake_cached, "the file was replaced: the new geometry now hits")

	var other := GSBotNav.new()
	other.cache_dir = dir
	other.cache_id = "other map"
	_check(other.bake(root, agent).ok and not other.last_bake_cached, "another map id has its own file")
	DirAccess.remove_absolute(nav.cache_path())
	DirAccess.remove_absolute(other.cache_path())
	root.queue_free()
	_done()


## A per-bake cell: the radius rounds to it, the map takes it, the cache keys on it, and a door the default rounding shuts opens.
func _test_nav_cell() -> void:
	_section("nav cell: a bake's own cell size rounds the radius, sets the map, keys the cache, opens a narrow door")
	var root := Node3D.new()
	add_child(root)
	var body := StaticBody3D.new()
	root.add_child(body)
	var boxes := [[Vector3(20.0, 0.2, 20.0), Vector3(0.0, -0.1, 0.0)],
		[Vector3(0.4, 3.0, 9.4), Vector3(0.0, 1.5, -5.3)], [Vector3(0.4, 3.0, 9.4), Vector3(0.0, 1.5, 5.3)]]
	for b: Array in boxes:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = b[0]
		shape.shape = box
		shape.position = b[1]
		body.add_child(shape)
	await get_tree().physics_frame
	var from := Vector3(-6.0, 0.0, 0.0)
	var to := Vector3(6.0, 0.0, 0.0)

	var plain := GSBotNav.new()
	var shut := plain.bake(root, {"radius": 0.4064, "height": 1.83, "climb": 0.4})
	_check(shut.ok and is_equal_approx(plain.mesh.cell_size, GSBotNav.CELL) and is_equal_approx(plain.mesh.agent_radius, 0.525),
		"default cell: 0.4064 m rounds to 0.525 m", str(plain.mesh.agent_radius))
	_check(plain.path_length(from, to) == INF, "and a 1.2 m door is shut to it", str(plain.path_length(from, to)))

	var fine := GSBotNav.new()
	var dir := "user://gs_bot_nav_cell_test"
	fine.cache_dir = dir
	fine.cache_id = "door"
	DirAccess.remove_absolute(fine.cache_path())
	var open := fine.bake(root, {"radius": 0.4064, "height": 1.83, "climb": 0.4, "cell": 0.1355, "cell_height": 0.05})
	_check(open.ok and is_equal_approx(fine.mesh.cell_size, 0.1355) and absf(fine.mesh.agent_radius - 0.4065) < 0.001
		and is_equal_approx(fine.mesh.agent_height, 1.85), "cell 0.1355: the radius is 0.4065 m, the height 1.85 m", "%s %s" % [fine.mesh.agent_radius, fine.mesh.agent_height])
	_check(is_equal_approx(NavigationServer3D.map_get_cell_size(fine._map), 0.1355) and is_equal_approx(NavigationServer3D.map_get_cell_height(fine._map), 0.05),
		"the navigation map takes the bake's cell size")
	_check(fine.path_length(from, to) < 14.0, "and the 1.2 m door is open", str(fine.path_length(from, to)))

	var coarse := GSBotNav.new()
	coarse.cache_dir = dir
	coarse.cache_id = "door"
	_check(coarse.bake(root, {"radius": 0.4064, "height": 1.83, "climb": 0.4}).ok and not coarse.last_bake_cached
		and is_equal_approx(coarse.mesh.cell_size, GSBotNav.CELL), "another cell size misses the cache")
	DirAccess.remove_absolute(coarse.cache_path())
	plain.clear()
	fine.clear()
	coarse.clear()
	root.queue_free()
	_done()
