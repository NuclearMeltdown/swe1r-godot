extends Node
## Original workshop actors and effects from UpdateLookAtVehicle 0x437f70.

const Actor := preload("res://scripts/elmo_actor.gd")

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	GameState.pit_droids = 4
	seed(7)
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h._shot_frames = -1
	h.pc.clear()
	h.set_state(Hangar.INSPECT, Hangar.ROOM_HANGAR)
	h._inspect(0.0)

	check(h._inspect_droids.size() == 4, "Four purchased droids must create four Elmos")
	var roles := h._inspect_roles.duplicate()
	roles.sort()
	check(roles == [0,1,2,3], "Workshop roles must be a permutation of 0..3")
	check(h._inspect_background_actors.size() == 2, "Both additional workshop Elmos must exist")
	if h._inspect_background_actors.size() == 2:
		check(h._inspect_background_actors[0].actor_type == 5 and h._inspect_background_actors[1].actor_type == 4,
				"Background Elmos must use types 5 and 4")
		check(is_equal_approx(Actor.scale_for(5,0x29),0.4) and is_equal_approx(Actor.scale_for(4,0x28),2.5),
				"Background Elmos must use source scales")
	var cockpit := h._first_mesh_bounds(h._pod_models[0].part(5))
	check(h._inspect_walk_target.is_equal_approx(Vector3(cockpit.end.x+100.0,cockpit.get_center().y,-157.0)),
			"Pilot walk target must come from the cockpit AABB")
	var display: OrigModel = h._pod_models[0]
	check(display._scene_pose, "Workshop must use the display (scene) pose, not the selection pose")
	check(absf(display.part(5).position.z - (-102.0 / 70.0)) < 0.01,
			"Cockpit must sit at the source display height -102/70 relative to pos.z=70 (got %.6f)" % display.part(5).position.z)
	check(absf(h._orig_inv(display.part(5).global_position).z - (-32.0)) < 0.5,
			"Cockpit world Z must equal source 10*H-52 = -32 (got %.2f)" % h._orig_inv(display.part(5).global_position).z)

	var role0: Actor
	var welder: Actor
	var contacts: Array[Vector3] = []
	for i in h._inspect_droids.size():
		var droid: Actor = h._inspect_droids[i]
		var role := int(droid.get_meta("workshop_role"))
		contacts.append(droid.get_meta("weld_contact"))
		if role == 0:
			role0 = droid
		else:
			if welder == null:
				welder = droid
		if i < 3:
			var speed: float = droid._anims[0].state.speed
			check(speed >= 0.8 and speed <= 1.2, "Droids 0..2 must use random speed 0.8..1.2")
		else:
			check(is_equal_approx(float(droid._anims[0].state.speed),1.0), "Droid 3 must retain speed 1")
	check(role0 != null and welder != null, "The permutation must include role 0 and a welding role")

	# Contacts are retransformed with the animated pod and offsets are reapplied from P.
	h._inspect(0.5)
	var moved := false
	for i in h._inspect_droids.size():
		var droid: Actor = h._inspect_droids[i]
		var contact: Vector3 = droid.get_meta("weld_contact")
		moved = moved or contact.distance_to(contacts[i]) > 0.0001
		var role := int(droid.get_meta("workshop_role"))
		var expected_z := contact.z-(90.0 if role == 0 else 20.0)
		check(is_equal_approx(droid.original_position.z,expected_z), "Role height must follow its live contact")
		if role != 0:
			check(absf(droid.original_position.x-contact.x) >= 29.9, "Welding offset must remain outside the surface")
	check(moved, "At least one stored contact must move with display_bob")

	if welder:
		var index := h._inspect_droids.find(welder)
		var d := welder.original_position
		var spark: OrigModel = h._inspect_sparks[index]
		check(spark != null and spark.visible, "Model49 must be visible in the welding time window")
		if spark:
			var expected := Vector3(d.x+(30.0 if d.x < 0.0 else -30.0),d.y,d.z+13.0)
			check(h._orig_inv(spark.position).distance_to(expected) < 0.01, "Spark position must follow the source formula")
			var prim: Vector4 = spark._materials[0].get_shader_parameter("prim")
			check(prim.z > prim.x+0.1 and prim.x > 0.7, "Spark must carry the blue primitive colour")
		check(h._orig_inv(h._inspect_effect70[index].position).distance_to(d-Vector3(0,0,30)) < 0.01,
				"Model70 must sit 30 units below the droid")
		check(is_equal_approx(h._orig_inv(h._inspect_effect321[index].position).z,-157.0),
				"Model321 must stay on the workshop floor")

		# Original 8 -> 9 -> 7 -> 8 cycle, with the random end test driven to completion.
		welder._anims[0].state.time = 825.0*0.0666-0.05
		for attempt in 40:
			if welder.command == 9:
				break
			welder._step_actor(0.0)
		check(welder.command == 9, "Welding state 8 must randomly enter state 9 near the clip end")
		welder._anims[0].state.time = welder._anims[0].state.hi
		welder._step_actor(0.0)
		check(welder.command == 7, "State 9 must finish into state 7")
		welder._anims[0].state.time = welder._anims[0].state.hi
		welder._step_actor(0.0)
		check(welder.command == 8, "State 7 must restart welding state 8")
	if role0:
		check(not h._inspect_sparks[h._inspect_droids.find(role0)].visible,
				"Role 0 must not show welding sparks")
		role0.role_timer = -1.0
		role0._anims[0].state.time = 242.0*0.0666-0.05
		role0._step_actor(0.0)
		check(role0.command == 0x0f, "Role 0 must enter 0x0f after its delay and clip threshold")
		role0._anims[0].state.time = role0._anims[0].state.hi
		role0._step_actor(0.0)
		check(role0.command == 0x0d, "Role 0 state 0x0f must finish into 0x0d")

	# Idle workshop: no input, so the camera must not drift and the pod must stay inside
	# the display-bob envelope.  This catches the earlier feedback loop in the root transform.
	h.set_state(Hangar.INSPECT, Hangar.ROOM_HANGAR)
	h._inspect(0.0)
	var eye0 := h.cam.position
	var at0 := h.cam_at
	var engine0: Vector3 = h._pod_models[0].part(1).global_position
	check(h.cam.position.distance_to(eye0) < 0.001, "Idle workshop camera must not drift")
	check(h.cam_at.distance_to(at0) < 0.001, "Idle workshop focus must not drift")
	var holder := h._pod_holder.global_transform
	var pod: OrigModel = h._pod_models[0]
	var local0: Vector3 = pod.part(1).position
	var max_local := 0.0
	var max_engine := 0.0
	for i in 240:
		h._inspect(1.0/60.0)
		max_local = maxf(max_local,pod.part(1).position.distance_to(local0))
		max_engine = maxf(max_engine,pod.part(1).global_position.distance_to(engine0))
	check(h._pod_holder.global_transform.is_equal_approx(holder),
			"Display holder must not move during the idle bob")
	check(max_local < 1.2, "Engine node must stay in a bounded bob envelope (%.3f units)" % max_local)
	print("Workshop idle: holder fixed, engine local %.3f, world %.3f m" % [max_local, max_engine])

	if OS.get_cmdline_user_args().has("--shot"):
		get_window().size = Vector2i(1280,720)
		h.set_process(true)
		await get_tree().create_timer(0.4).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(
				ProjectSettings.globalize_path("res://../artifacts/effects/workshop-idle.png"))
		h._inspect_camera(true, 0x16)
		h._inspect(0.0)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(
				ProjectSettings.globalize_path("res://../artifacts/effects/workshop-engine1.png"))
		h.set_process(false)

	h.queue_free()
	await get_tree().process_frame
	print("FAIL workshop actors" if failed else "PASS workshop roles, live contacts, effects, cycles and idle stability")
	get_tree().quit(1 if failed else 0)

