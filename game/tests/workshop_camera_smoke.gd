extends Node
## Original workshop camera state (UpdateInspectCamera 0x438d20).

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	GameState.pit_droids = 4
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h._shot_frames = -1
	h.pc.clear()
	h.set_state(Hangar.INSPECT, Hangar.ROOM_HANGAR)
	check(h._inspect_startup, "Workshop entry must arm the original startup input state")
	var startup_radius := h._inspect_orbit.z
	Input.action_press("throttle")
	h._inspect(0.25)
	Input.action_release("throttle")
	check(not h._inspect_startup and h._inspect_orbit.z == startup_radius,
			"The first zoom input after a reset must only clear startupFlag")

	# A low orbit is clamped above the floor without destroying the requested
	# orbit.  Rotating back up must restore the original 400-unit camera distance.
	h._inspect_orbit = Vector3(0.0, 0.0, 400.0)
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	var initial_distance := h.cam.position.distance_to(h.cam_at) / Pod.UNIT
	h._inspect_orbit.y = -80.0
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	var clamped_distance := h.cam.position.distance_to(h.cam_at) / Pod.UNIT
	var holo_floor := h._orig(h._inspect_pod_pos()+Vector3(0,0,-147))
	check(h.cam.position.y >= holo_floor.y - 0.001,
			"Low workshop camera must stay above the display floor")
	check(clamped_distance < initial_distance - 1.0, "Test must exercise a real floor clamp")
	h._inspect_orbit.y = 0.0
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	var restored_distance := h.cam.position.distance_to(h.cam_at) / Pod.UNIT
	check(absf(restored_distance - initial_distance) < 0.01,
			"Rotating back after a floor clamp must restore distance (initial %.6f, clamped %.6f, restored %.6f)" %
			[initial_distance, clamped_distance, restored_distance])
	print("Workshop floor recovery: %.6f -> %.6f -> %.6f original units" %
			[initial_distance, clamped_distance, restored_distance])

	# The source changes radius linearly by 800 units/s, not exponentially.
	h._inspect_orbit = Vector3(0.0, 20.0, 600.0)
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	Input.action_press("throttle")
	h._inspect(0.25)
	Input.action_release("throttle")
	check(absf(h._inspect_orbit.z - 400.0) < 0.01,
			"Zoom-in must subtract 800*dt from radius (got %.6f)" % h._inspect_orbit.z)
	h._inspect_orbit = Vector3(0.0, 20.0, 400.0)
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	Input.action_press("brake")
	h._inspect(0.25)
	Input.action_release("brake")
	check(absf(h._inspect_orbit.z - 600.0) < 0.01,
			"Zoom-out must add 800*dt to radius (got %.6f)" % h._inspect_orbit.z)

	# A real zoom in the clamped frame adopts the shortened distance; pure orbit does not.
	h._inspect_orbit = Vector3(0.0, -80.0, 400.0)
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	Input.action_press("throttle")
	h._inspect(0.25)
	Input.action_release("throttle")
	check(h._inspect_orbit.z < 400.0, "Zoom during a floor clamp must adopt the actual distance")

	# Ceiling uses the same independent ray correction and requested-radius recovery.
	h._inspect_orbit = Vector3(0.0, 80.0, 1336.0)
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	var holo_ceiling := h._orig(h._inspect_pod_pos()+Vector3(0,0,1066))
	check(h.cam.position.y <= holo_ceiling.y + 0.001,
			"High workshop camera must stay below the display ceiling")
	h._inspect_orbit.y = 0.0
	h._inspect_zoom_dirty = true
	h._inspect(0.0)
	check(absf(h._inspect_orbit.z - 1336.0) < 0.01,
			"Pure orbit must retain the requested radius during a ceiling clamp")

	# Original forward ring for a two-engine pod with four purchased droids.
	h.inspect_view = Hangar.INSPECT_DEFAULT_VIEW
	var expected := [0x15,0x16,0x17,0x1a,0x1b,0x1c,0x1d,0x1e,0x14]
	for id: int in expected:
		h._inspect_camera_mode = 0
		h._inspect_step_view(1)
		check(h.inspect_view == id, "Forward camera ring must reach 0x%x (got 0x%x)" % [id,h.inspect_view])
	var pod_pos := h._inspect_pod_pos()
	check(h._inspect_target(0x14).is_equal_approx(h._orig(pod_pos)), "Default camera must target the display pod")
	var pod: OrigModel = h._pod_models[0]
	check(h._inspect_target(0x15).is_equal_approx(h._inspect_holo(pod.part(5).position)), "Cockpit target must be the scaled local part5")
	check(h._inspect_target(0x16).is_equal_approx(h._inspect_holo(pod.part(1).position)), "Engine 1 target must be the scaled local part1")
	check(h._inspect_target(0x17).is_equal_approx(h._inspect_holo(pod.part(2).position)), "Engine 2 target must be the scaled local part2")
	check(h._inspect_droids.size() == 4, "All four original workshop droids must exist")
	for i in 4:
		check(not h._inspect_target(0x1a+i).is_zero_approx(), "PT%d must have a live target" % (i+1))
	h.inspect_view = 0x1e
	check(h._inspect_view_title() == "~c~s"+GameState.pilot_name(0), "The last view must title the pilot")

	# Pod model 30 skips engine views; pod model 40 includes engines 3 and 4.
	GameState.pilot = 14
	h.inspect_view = 0x15
	h._inspect_step_view(1)
	check(h.inspect_view == 0x1a, "Alt model 30 must skip from cockpit to PT01")
	GameState.pilot = 19
	h.inspect_view = 0x17
	h._inspect_step_view(1)
	check(h.inspect_view == 0x18, "Alt model 40 must include engine 3")
	h._inspect_step_view(1)
	check(h.inspect_view == 0x19, "Alt model 40 must include engine 4")
	GameState.pilot = 0
	GameState.pit_droids = 0
	h.inspect_view = 0x1e
	h._inspect_step_view(-1)
	check(h.inspect_view == 0x19, "Original zero-droid backwards ring must land on 0x19")
	GameState.pit_droids = 4

	# Normal selection uses a 0.5-second focus interpolation and locks next/previous.
	h.inspect_view = Hangar.INSPECT_DEFAULT_VIEW
	h._inspect_camera_mode = 0
	h._inspect_startup = false
	h._inspect(0.0)
	Input.action_press("ui_right")
	h._inspect(0.0)
	Input.action_release("ui_right")
	check(h.inspect_view == 0x15 and h._inspect_camera_mode == 3,
			"Next view must start a mode-3 cockpit transition")
	Input.action_press("ui_right")
	h._inspect(0.1)
	Input.action_release("ui_right")
	check(h.inspect_view == 0x15, "Next/previous must be locked during mode 3")
	h._inspect(0.4)
	check(h._inspect_camera_mode == 0 and h.cam_at.is_equal_approx(h._inspect_focus_to),
			"Mode 3 must finish at its aimed cockpit target after 0.5 seconds")

	# Enter/OK requests a camera reset but does not leave the workshop.
	Input.action_press("ui_accept")
	h._inspect(0.0)
	Input.action_release("ui_accept")
	check(h.state == Hangar.INSPECT and h._inspect_reset_requested,
			"OK must request a camera reset without leaving inspection")
	h._inspect(0.0)
	check(h.inspect_view == Hangar.INSPECT_DEFAULT_VIEW and h._inspect_startup,
			"OK reset must restore the default view and startup state")

	h.queue_free()
	await get_tree().process_frame
	print("FAIL workshop camera" if failed else "PASS workshop camera floor recovery")
	get_tree().quit(1 if failed else 0)
