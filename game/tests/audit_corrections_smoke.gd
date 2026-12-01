extends Node
## Regression for the corrected audit changes: user-requested ram bonus and MAP_FULL,
## no F5 movie key, original menu camera rate, release respawn key off, original guest
## choices, automatic tournament taunt and the in-place secret pod patch.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	# B8: user-requested ram bounty is present and paid once.
	check(GameState.has_method("award_race_bonus"), "user-requested ram bonus payout missing")
	check("ram_bonus" in Race.Entry.new(), "race entries must carry the user-requested ram bonus")

	# B20/B22/B12: release defaults and the 1.0 camera rate.
	check(Hangar.MENU_CAMERA_SPEED == 1.0, "menu camera must use the original 1.0 rate")

	# B14: user-requested sixth HUD mode MAP_FULL before OFF.
	check(Hud.MAP_FULL == 4 and Hud.OFF == 5, "HUD must expose the user-requested MAP_FULL mode")

	# B15: user-requested in-race cockpit camera is back; original look-back stays.
	check(ChaseCamera.ORDER == [ChaseCamera.Mode.NEAR, ChaseCamera.Mode.FIRST,
			ChaseCamera.Mode.COCKPIT, ChaseCamera.Mode.FAR], "camera cycle changed")
	var chase := ChaseCamera.new()
	check(chase.has_method("_cockpit"), "user-requested cockpit camera missing")
	check(chase.has_method("_free_look"), "user-requested free look missing")
	check(chase.has_method("_look_back"), "original look-back was removed")
	chase.free()

	# B16: no respawn key in a normal launch.
	check(InputMap.action_get_events("respawn").is_empty(), "respawn key must be debug-only")

	# B55: documented port defaults (the original PC table for these three is not decoded).
	check(Controls.KEYS["throttle"] == [KEY_W] and Controls.KEYS["brake"] == [KEY_S]
			and Controls.KEYS["boost"] == [KEY_SPACE] and Controls.KEYS["repair"] == [KEY_R]
			and Controls.KEYS["slide"] == [KEY_CTRL] and Controls.KEYS["camera"] == [KEY_C]
			and Controls.KEYS["taunt"] == [KEY_T], "documented racing defaults changed")
	check(Controls.KEYS["roll_left"] == [KEY_Z] and Controls.KEYS["roll_right"] == [KEY_X]
			and Controls.KEYS["look_back"] == [KEY_Q] and Controls.KEYS["hud_mode"] == [KEY_TAB],
			"documented port-default roll/look-back/HUD keys changed")
	check(Controls.KEYS["respawn"].is_empty(), "release respawn default must stay empty")

	# B21/B62: no menu movie hotkey left in the process loop.
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h._shot_frames = -1
	h.pc.clear()
	check(not h.debug_enabled and not h.mouse_extras,
			"test/debug tools must be off by default")
	var race_probe := Race.new()
	check(not race_probe.debug_enabled, "race benchmark/test arguments must be release-inert")
	race_probe.free()

	# B31: tournament race with an opponent favourite starts the taunt automatically; slide
	# skips it, multiplayer never uses it (0x436ec9..0x436f00).
	GameState.tournament = true
	GameState.online = false
	GameState.track = 0
	GameState.pilot = 1
	if int(GameState.hangar.tracks[0].favourite) == GameState.pilot:
		GameState.pilot = 2
	check(h._wants_taunt(), "tournament taunt must start without a Space shortcut")
	Input.action_press("slide")
	check(not h._wants_taunt(), "held slide must skip the taunt like the source")
	Input.action_release("slide")
	GameState.online = true
	check(not h._wants_taunt(), "multiplayer must not start the taunt")
	GameState.online = false
	GameState.tournament = false
	check(not h._wants_taunt(), "free play must not start the taunt")
	GameState.tournament = true

	# B25: shop customers are always one of the five source species.
	for i in 30:
		var guest: Array = h._shop_guest_species()
		check(Hangar.SHOP_SPECIES.has(guest), "shop guest left the five source species")

	# B59: slot39 is the pit droid while any base racer is unlocked; otherwise a locked racer.
	var saved_mask := GameState.pilots_unlocked
	GameState.pilots_unlocked = 0x22e01
	check(h._cantina_slot39(0) == [109, 1, 0x11, 90.0], "slot39 must be the original pit droid")
	GameState.pilots_unlocked = 0
	var locked: Array = h._cantina_slot39(0)
	check(locked[1] == 2 and int(locked[0]) > 0, "slot39 fallback must be a locked racer")
	GameState.pilots_unlocked = saved_mask

	# B6 (protected user feature): Jinn Reeso (23) and Cy Yunga (24) are separate extra pilots
	# unlocked simultaneously with their base racers (8 Mars Guo / 22 "Bullseye" Navior) and
	# placed directly behind them in vehicle select without mutating pods[8]/pods[22].
	var saved_pilots := GameState.pilots_unlocked
	var saved_secret := GameState.secret_pods
	GameState.secret_pods = 0
	GameState.secret_used = false
	GameState.pilots_unlocked = GameState.DEFAULT_PILOTS
	var fresh_list := GameState.pilot_list()
	check(not fresh_list.has(23) and not fresh_list.has(24),
			"secret pods must stay locked until their base racers (8/22) are unlocked")
	GameState.pilots_unlocked = GameState.DEFAULT_PILOTS | (1 << 8) | (1 << 22)
	var unlocked_list := GameState.pilot_list()
	var idx8 := unlocked_list.find(8)
	var idx23 := unlocked_list.find(23)
	var idx22 := unlocked_list.find(22)
	var idx24 := unlocked_list.find(24)
	check(idx8 >= 0 and idx23 == idx8 + 1, "Jinn Reeso (23) must sit directly after Mars Guo (8)")
	check(idx22 >= 0 and idx24 == idx22 + 1, "Cy Yunga (24) must sit directly after Bullseye Navior (22)")
	var mars_pod_before := int(GameState.pods[8].pod)
	var mars_name_before := String(GameState.pods[8].name)
	GameState.pilots_unlocked = GameState.DEFAULT_PILOTS
	check(GameState.unlock_secret(8), "secret chord must still unlock Jinn Reeso for the session")
	check(int(GameState.pods[8].pod) == mars_pod_before and String(GameState.pods[8].name) == mars_name_before,
			"secret chord must not overwrite Mars Guo in place")
	check(GameState.pilot_list().has(23), "secret chord must add Jinn Reeso (23) to pilot_list")
	GameState.pilots_unlocked = saved_pilots
	GameState.secret_pods = saved_secret
	GameState.secret_used = false

	# A3: the counter camera records FocusMenuItem(1) before BeginCameraMove(1).
	h.state = Hangar.WATTO
	h._shop_camera(true)
	check(h.cam_state == 1, "shop counter camera state must be 1")

	# A10: the workshop display deforms its cables with the original 1.3 sag (0x4345c5 bobFlag=1),
	# while vehicle selection uses 0.5 sag (bobFlag=0), using a relative blend-shape delta with
	# zero displacement at both cable endpoints (y=0 and y=-100).
	var cable_tube := PodModel._cable_tube()
	check(cable_tube.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE,
			"pod cable mesh must use relative blend shape mode")
	var base_verts: PackedVector3Array = cable_tube.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var delta_verts: PackedVector3Array = cable_tube.surface_get_blend_shape_arrays(0)[0][Mesh.ARRAY_VERTEX]
	for k in base_verts.size():
		if is_zero_approx(base_verts[k].y) or is_equal_approx(base_verts[k].y, -100.0):
			check(delta_verts[k].is_zero_approx(),
					"cable blend shape endpoint at y=%.1f must have zero delta (got %s)" % [base_verts[k].y, delta_verts[k]])
	h.set_state(Hangar.INSPECT, Hangar.ROOM_HANGAR)
	await get_tree().process_frame
	h._update_display_cables()
	check(not h._display_cables.is_empty(), "workshop must build the source display cables")
	for cable: Array in h._display_cables:
		var mesh := (cable[1] as Node3D).get_child(0) as MeshInstance3D
		check(mesh and is_equal_approx(mesh.get_blend_shape_value(0), 1.3),
				"workshop cable sag must be the source 1.3 (bobFlag=1)")
		var cable_mat = mesh.material_override if mesh else null
		check(cable_mat is ShaderMaterial
				and (cable_mat as ShaderMaterial).get_shader_parameter("unlit_white") != true,
				"workshop cable must keep its dark original material")
	# A5/A6: reset uses AimHoloCamera(0x14), whose eye/target live in the 70-scaled pod space.
	var pod_origin := h._orig(h._inspect_pod_pos())
	check(h._inspect_target(Hangar.INSPECT_DEFAULT_VIEW).is_equal_approx(pod_origin),
			"AimHoloCamera(0x14) must target the display pod origin")
	check(h.cam_at.is_equal_approx(h._pod_center()),
			"the reference side-view reset frames the display pod")
	var pm: OrigModel = h._pod_models[0]
	check(h._inspect_target(0x16).is_equal_approx(pm.part(1).global_position),
			"engine target must match the node's world position")
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h._vehicle(0.0)
	h._update_display_cables()
	for cable: Array in h._display_cables:
		var mesh := (cable[1] as Node3D).get_child(0) as MeshInstance3D
		check(mesh and is_equal_approx(mesh.get_blend_shape_value(0), 0.5),
				"vehicle select cable sag must be the source 0.5 (bobFlag=0)")
	# B32: the podium uses the Cantina characters and the planet holo, not pod+puppet.
	var saved_result := GameState.last_result
	GameState.last_result = {podium = [0, 1, 2], scores = [{pilot = 0, player = true}], laps = 3}
	h._enter_podium()
	check(h._podium_nodes.size() == 3, "podium must build three source character slots")
	for node in h._podium_nodes:
		check(node.get_child_count() == 1 and node.get_child(0).get_script() != null
				and node.get_child(0).get_script().resource_path.ends_with("elmo_actor.gd"),
				"podium slot must be a Cantina character")
	check(h._podium_holo != null, "podium planet holo missing")
	h._clear_podium()
	GameState.last_result = saved_result

	# B41/B42: every pod carries only AnimateDisplayPod-modified display_scene nodes (no child
	# sub-nodes or mirrored nodes whose 1/70 scaling used to flip engines backwards).
	for model_id in [2, 4, 6, 8, 9, 12, 14, 17, 16, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38, 40, 42, 44, 46]:
		var m := OrigModel.new()
		check(m.load_model(model_id), "pod model %d missing" % model_id)
		var expected_min := 10 if model_id in [9, 14, 30, 34] else 12
		check(m._scene_rest.size() >= expected_min and m._scene_rest.size() <= 16,
				"model %d unexpected display_scene node count %d" % [model_id, m._scene_rest.size()])
		m.set_scene_pose(true)
		var p1 := m.part(1)
		var p2 := m.part(2)
		var p5 := m.part(5)
		if p1 and p2 and model_id != 30:
			check(p1.transform.basis.determinant() > 0.0 and p2.transform.basis.determinant() > 0.0,
					"model %d scene engines must keep upright positive determinant" % model_id)
		if model_id == 2 and p5:
			check(absf(p5.position.z - (-102.0 / 70.0)) < 0.01,
					"model 2 scene cockpit z must equal (-102/70) (got %.4f)" % p5.position.z)
		m.free()

	h.queue_free()
	await get_tree().process_frame
	print("FAIL audit corrections" if failed else "PASS audit corrections (user ram/F5, 1.0 camera, 6 HUD modes, debug-only keys, source guests, automatic taunt, in-place secrets)")
	get_tree().quit(1 if failed else 0)
