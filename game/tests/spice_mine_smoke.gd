extends Node
## U80 acceptance: Spice Mine Run (track 17). Rotating blue lights, moving diggers and the
## flat ship with collision that follows its visible hull on the racing line.

var failed := false
var checks := 0


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		push_error(why)


func reset(t: Track) -> void:
	for anims: Array in t._obj_anims:
		for a: Dictionary in anims:
			a.time = 0.0
			a.key = 0
			a.reset = true
	t._animate(0.0)


func step(t: Track, seconds: float) -> void:
	for s in int(seconds * 60.0):
		t._animate(1.0 / 60.0)


func visual_box(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for c in n.get_children():
		if c is MeshInstance3D and c.mesh != null:
			var b: AABB = c.global_transform * c.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
	return box


func body_box(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for c in n.get_children():
		if c is StaticBody3D:
			for cs in c.get_children():
				if cs is CollisionShape3D and cs.shape is ConcavePolygonShape3D:
					for p in cs.shape.get_faces():
						var w: Vector3 = cs.global_transform * p
						if first:
							box = AABB(w, Vector3.ZERO)
							first = false
						else:
							box = box.expand(w)
	return box


func _ready() -> void:
	var t := Track.new()
	add_child(t)
	var name := t.load_original("res://data/tracks/17")
	print("track: %s" % name)
	reset(t)
	# 1. Rotating blue lights (objects 15..20): one quarter turn in 3.3 s.
	var before: Array[Quaternion] = []
	for i in range(15, 21):
		before.append(t._objects[i].global_transform.basis.get_rotation_quaternion())
	step(t, 3.3)
	for i in range(15, 21):
		var now: Quaternion = t._objects[i].global_transform.basis.get_rotation_quaternion()
		var deg := rad_to_deg(before[i - 15].angle_to(now))
		check(deg > 80.0, "light object %d did not rotate (%.1f deg)" % [i, deg])
	# 2. Diggers translate along their source animation (objects 3/4, 11..14).
	for o: int in [3, 4, 11, 12, 13, 14]:
		reset(t)
		var dur: float = float(t._obj_anims[o][0].dur)
		var origin: Vector3 = t._objects[o].global_transform.origin
		var furthest := 0.0
		for s in int(dur * 2.0):
			t._animate(0.5)
			furthest = maxf(furthest, origin.distance_to(t._objects[o].global_transform.origin))
		check(furthest > 20.0, "digger object %d does not move (%.1f m)" % [o, furthest])
	# 3. Flat ship: visible hull 11 with collision carrier 1 and its collision child 2;
	#    the gantry hull 9 with carrier 0. Both must stay together on the racing line.
	check_ship(t, 11, 1, 2, 12.0)
	check_ship(t, 9, 0, 0, 6.0)
	# 4. The ship completes its loop and returns to the start.
	reset(t)
	var first := t._objects[9].global_transform.origin
	step(t, 166.6)
	check(first.distance_to(t._objects[9].global_transform.origin) < 20.0,
			"ship does not return to its loop start")
	print(("PASS" if not failed else "FAIL") + " U80 Spice Mine Run: %d checks" % checks)
	get_tree().quit(1 if failed else 0)


func check_ship(t: Track, hull: int, carrier: int, collision: int, limit: float) -> void:
	var layer := 0
	var parent_ok := false
	for c in t._objects[collision].get_children():
		if c is StaticBody3D:
			layer = c.collision_layer
			parent_ok = c.get_parent() == t._objects[collision]
	reset(t)
	for at: float in [0.0, 15.0, 30.0, 60.0, 90.0]:
		step(t, at - t._obj_anims[carrier][0].time)
		var trip: Transform3D = t._objects[hull].global_transform
		var coll: Transform3D = t._objects[carrier].global_transform
		var visual := visual_box(t._objects[hull])
		var body := body_box(t._objects[collision])
		check(visual.size != Vector3.ZERO, "hull %d has no visible geometry at %.0fs" % [hull, at])
		check(body.size != Vector3.ZERO, "hull %d collision missing at %.0fs" % [hull, at])
		check(trip.origin.distance_to(coll.origin) < 0.05,
				"hull %d visual and collision carriers diverge at %.0fs" % [hull, at])
		var delta := visual.get_center().distance_to(body.get_center())
		check(delta < limit, "hull %d collision is %.1f m off the hull at %.0fs" % [hull, delta, at])
		check(visual.intersects(body), "hull %d collision does not overlap the hull at %.0fs" % [hull, at])
		var near := t.curve.get_closest_point(visual.get_center())
		var flat := Vector2(visual.get_center().x - near.x, visual.get_center().z - near.z).length()
		check(flat < 35.0, "hull %d is %.1f m beside the road at %.0fs" % [hull, flat, at])
		check(absf(visual.get_center().y - near.y) < 20.0,
				"hull %d is %.1f m above/below the road at %.0fs" % [
						hull, visual.get_center().y - near.y, at])
	check(layer != 0, "hull %d collision body has no physics layer" % hull)
	check(t.collision_mask_for(0xFFFFFF00) & layer != 0, "pod collision mask excludes hull %d" % hull)
	check(parent_ok, "hull %d collision body is not attached to its animated node" % hull)
