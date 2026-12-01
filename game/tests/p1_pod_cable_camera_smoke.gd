extends Node

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	var saved_pilot := GameState.pilot
	var saved_levels := GameState.levels.duplicate()
	var saved_healths := GameState.healths.duplicate()
	var saved_truguts := GameState.truguts
	var saved_junkyard := GameState.junkyard.duplicate(true)

	GameState.startup_movies_seen = true
	GameState.pilot = 0
	GameState.levels = [0, 0, 0, 0, 0, 0, 0]
	GameState.healths = [255, 255, 255, 255, 255, 255, 255]
	GameState.truguts = 50000

	var h := preload("res://scenes/menu.tscn").instantiate() as Hangar
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h._shot_frames = -1
	h.pc.clear()

	# (a) Every display_scene pod has upright engines, Anakin cockpit Z == -102/70, and uncrushed exhausts.
	for model_id in [2, 4, 6, 8, 9, 12, 14, 16, 17, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38, 40, 42, 44, 46, 299, 301]:
		var m := OrigModel.new()
		check(m.load_model(model_id), "model %d failed to load" % model_id)
		m.set_scene_pose(true)
		var p1 := m.part(1)
		var p2 := m.part(2)
		check(p1 != null and p1.transform.basis.determinant() > 0.0,
				"model %d part1 must have positive basis determinant" % model_id)
		check(p2 != null and p2.transform.basis.determinant() > 0.0,
				"model %d part2 must have positive basis determinant" % model_id)
		if model_id == 40:
			var p3 := m.part(3)
			var p4 := m.part(4)
			check(p3 != null and p3.transform.basis.determinant() > 0.0,
					"model 40 part3 must have positive basis determinant")
			check(p4 != null and p4.transform.basis.determinant() > 0.0,
					"model 40 part4 must have positive basis determinant")
		if model_id == 2:
			var p5 := m.part(5)
			check(p5 != null and absf(p5.position.z - (-102.0 / 70.0)) < 0.01,
					"model 2 part5.z must equal -102/70")
		var p43 := m.part(43)
		if p43 != null:
			check(p43.transform.basis.get_scale().y > 0.05,
					"model %d part43 Y-scale must not be crushed (got %.5f)" % [model_id, p43.transform.basis.get_scale().y])
		m.free()

	# (b) Zero 1-frame lag in DROIDS and WATTO buy dialog during live _process(dt) pans.
	h.set_state(Hangar.DROIDS, Hangar.ROOM_HANGAR)
	h.upg_fade = 0.4
	h.insp_sel = 1
	h._upgrade_camera(false)
	check(h._cam_t < 1.0, "DROIDS selection change must start camera pan")
	h._process(0.05)
	check(h._cam_t < 1.0 and not h._upgrade_parts.is_empty(),
			"DROIDS upgrade parts must exist while camera is still panning")
	var upg_node := h._upgrade_parts[0][1] as Node3D
	var upg_before := upg_node.global_position
	h._upgrade_parts_update()
	check(upg_before.distance_to(upg_node.global_position) < 0.0001,
			"DROIDS upgrade parts lagged behind camera in _process (delta=%.5f)" % upg_before.distance_to(upg_node.global_position))

	h.active_menu = 0
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	check(not h._shop.is_empty() and h._shop[h.shop_sel][0] != null,
			"WATTO shop must build selectable shop part model")
	h.shop_detail = true
	h._shop_layout(false)
	h._process(0.05)
	check(h._cam_t < 1.0, "WATTO room entry pan should still be active after 0.05s")
	var shop_node := h._shop[h.shop_sel][0] as Node3D
	var shop_before := shop_node.global_position
	h._shop_place()
	check(shop_before.distance_to(shop_node.global_position) < 0.0001,
			"WATTO buy part lagged behind camera in _process (delta=%.5f)" % shop_before.distance_to(shop_node.global_position))

	# (c) Camera transitions: Cantina -> Watto, Junkyard buy zoom, Vehicle -> Planet, Course -> Main.
	h.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	h.active_menu = 0
	h.set_state(Hangar.WATTO, Hangar.ROOM_SHOP)
	check(h._room_changed and h._cam_t < 1.0,
			"Cantina -> WATTO must mark _room_changed and pan to counter")
	check(h._cam_from.origin.distance_to(h._orig(GameState.hangar.cameras[1].eye)) < 0.001,
			"Cantina -> WATTO must cut to camera 1 on room entry before panning")

	h.set_state(Hangar.JUNKYARD, Hangar.ROOM_JUNKYARD)
	var eye0 := h._cam_to.origin
	var at0 := h._at_to
	h._junk_camera(false, true)
	check(h._cam_to.origin.distance_to(eye0.lerp(at0, 2.0 / 3.0)) < 0.001,
			"JUNKYARD buy zoom must move eye to 0.3333*eye + 0.6667*at")
	h.shop_detail = true
	h._shop_close()
	check(not h.shop_detail and h._cam_to.origin.distance_to(eye0) < 0.001,
			"JUNKYARD close must pull eye back to heap overview")

	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	var mid_eye := h._orig(Vector3(10.0, 20.0, 30.0))
	h.cam.position = mid_eye
	h.set_state(Hangar.PLANET, Hangar.ROOM_CANTINA)
	check(not h._room_changed and h._cam_t < 1.0,
			"VEHICLE -> PLANET in Cantina must keep _room_changed=false and pan smoothly")
	check(h._cam_from.origin.distance_to(mid_eye) < 0.001,
			"VEHICLE -> PLANET must pan from current camera instead of cutting back to camera 36")

	h.set_state(Hangar.COURSE, Hangar.ROOM_CANTINA)
	h.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	check(h._cam_fast_main and h._cam_t < 1.0,
			"COURSE -> MAIN in Cantina must set _cam_fast_main while panning")

	h.free()
	GameState.pilot = saved_pilot
	GameState.levels = saved_levels
	GameState.healths = saved_healths
	GameState.truguts = saved_truguts
	GameState.junkyard = saved_junkyard
	for player: AudioStreamPlayer in Sfx._players:
		player.stop()
	await get_tree().process_frame
	print("FAIL P1 pod/cable/camera smoke" if failed else "PASS P1 pod/cable/camera smoke")
	get_tree().quit(1 if failed else 0)
