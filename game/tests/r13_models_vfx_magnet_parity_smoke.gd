extends Node3D

var _failed := false


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		push_error("FAIL: " + msg)


func _fresh_pod() -> Pod:
	var p := Pod.new()
	p.stats = PodStats.new()
	p.stats.turn_response = 10000.0
	p.status = PackedInt32Array([0, 0, 0, 0, 0, 0])
	return p


func _ready() -> void:
	Scenery.sky_hidden = true

	# 1. All 44 newly added model IDs exist as .json + .bin in res://data/models/.
	var expected_ids := [
		71, 114, 120, 122, 155,
		177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195,
		236, 249, 250, 251, 252, 254, 279, 280, 295, 296, 297, 306, 307, 308, 309, 310, 311, 312, 317, 318
	]
	for mid in expected_ids:
		_check(FileAccess.file_exists("res://data/models/%d.json" % mid), "missing %d.json" % mid)
		_check(FileAccess.file_exists("res://data/models/%d.bin" % mid), "missing %d.bin" % mid)
	for mid in [71, 120, 155, 279, 297, 308, 312, 317, 318, 251, 296, 306, 309, 311]:
		var mdl := OrigModel.create(mid)
		_check(mdl.model_id == mid and mdl.nodes.size() > 0, "failed to load OrigModel %d" % mid)
		mdl.free()

	# 2. Hangar 3D Track Preview Holo (DrawTrackPreview 0x456c70) + Trugut Coin (0x457140).
	var h := Hangar.new()
	h.set_process(false)
	add_child(h)
	h.cam_index(37, true)
	h._draw_track_holo(0, 0.5)
	_check(h._track_holos.has(0) and is_instance_valid(h._track_holos[0]), "Track 0 holo not loaded")
	if h._track_holos.has(0):
		var n0: OrigModel = h._track_holos[0]
		_check(n0.visible, "Track 0 holo must be visible")
		var exp0: Vector3 = h.cam.position * 0.6667 + h.cam_at * 0.3333 + h._orig(Hangar.HOLO_TRACK_OFFS[0])
		_check(n0.position.distance_to(exp0) < 0.01, "Track 0 holo pos mismatch")
		var p0: Vector4 = n0._materials[0].get_shader_parameter("prim")
		_check(p0.x < 0.05 and p0.y > 0.95 and p0.z < 0.05 and p0.w >= 0.65,
				"Track 0 holo prim tint mismatch: %s" % p0)
	h._draw_track_holo(16, 0.5)
	_check(h._track_holos.has(16) and is_instance_valid(h._track_holos[16]), "Track 16 holo not loaded")
	if h._track_holos.has(0) and h._track_holos.has(16):
		_check(not h._track_holos[0].visible and h._track_holos[16].visible,
				"Track 0 holo must hide when Track 16 holo is active")
		var sx16 := (h._track_holos[16] as Node3D).transform.basis.x.length()
		_check(absf(sx16 - 0.5 * 0.0018 * 5.0) < 0.0001, "Track 16 holo scale mismatch: %.6f" % sx16)
	h._hide_holo()
	if h._track_holos.has(16):
		_check(not h._track_holos[16].visible, "_hide_holo must hide track holos")

	h._draw_coin(7.0, -7.0, 1.0)
	_check(is_instance_valid(h._coin_node) and h._coin_node.visible, "Trugut coin 120 must be visible")
	if is_instance_valid(h._coin_node):
		var b := h.cam.transform.basis
		var exp_coin := h.cam.position + (b.x * 25.0 + (-b.z) * 126.0 + b.y * -27.0) * Pod.UNIT
		_check(h._coin_node.position.distance_to(exp_coin) < 0.01, "Trugut coin camera offset mismatch")
		h._draw_coin(0.0, 0.0, 0.0)
		_check(not h._coin_node.visible, "_draw_coin scale 0 must hide Trugut coin")
	remove_child(h)
	h.free()

	# 3. Track trigger world props (208/308/310/211), Planet 4 Track 0 beach (297), and Burst FX (ModelArray2).
	var tr00 := Track.new()
	add_child(tr00)
	tr00.load_original("res://data/tracks/00")
	var found208 := false
	for i in tr00._trig.size():
		if int(tr00._trig[i].type) == 208:
			found208 = true
			var pr: OrigModel = tr00._trig_props.get(i)
			_check(pr != null and pr.model_id == 308 and pr.get_parent() == tr00._objects[int(tr00._trig[i].obj)],
					"Track 00 trig 208 must attach model 308 to locator obj")
	_check(found208, "Track 00 missing trigger 208")
	var pod00 := _fresh_pod()
	add_child(pod00)
	pod00.locked = false
	pod00.cursor = SplineCursor.new(tr00)
	var i202 := -1
	for i in tr00._trig.size():
		if int(tr00._trig[i].type) == 202:
			i202 = i
			break
	_check(i202 >= 0, "Track 00 missing trigger 202")
	if i202 >= 0:
		tr00._trigger(i202, pod00)
		var fx1: OrigModel = tr00._trig_fx_nodes.get(1)
		_check(fx1 != null and fx1.model_id == 251 and fx1.visible and fx1.animate,
				"Track 00 trig 202 must spawn FX model 251")
		if fx1 != null:
			fx1._animate(2.5)
			tr00._update_triggers(0.016)
			_check(not fx1.visible and not fx1.animate, "Track 00 FX model 251 must auto-hide when done")
	remove_child(pod00)
	pod00.free()
	remove_child(tr00)
	tr00.free()

	var tr06 := Track.new()
	add_child(tr06)
	tr06.load_original("res://data/tracks/06")
	var cnt308 := 0
	for i in tr06._trig.size():
		if int(tr06._trig[i].type) == 308:
			cnt308 += 1
			var pr: OrigModel = tr06._trig_props.get(i)
			_check(pr != null and pr.model_id == 155 and pr.get_parent() == tr06._objects[int(tr06._trig[i].obj)],
					"Track 06 trig 308 must attach model 155 to locator obj")
	_check(cnt308 == 2, "Track 06 expected 2 trigger 308 props, got %d" % cnt308)
	remove_child(tr06)
	tr06.free()

	var tr12 := Track.new()
	add_child(tr12)
	tr12.load_original("res://data/tracks/12")
	_check(tr12.get_node_or_null("BeachAnim297") != null, "Track 12 (Planet 4 Track 0) missing BeachAnim297")
	remove_child(tr12)
	tr12.free()

	var tr13 := Track.new()
	add_child(tr13)
	tr13.load_original("res://data/tracks/13")
	_check(tr13.get_node_or_null("BeachAnim297") == null, "Track 13 (Planet 4 Track 1) must not spawn BeachAnim297")
	var cnt211_p4 := 0
	for i in tr13._trig.size():
		if int(tr13._trig[i].type) == 211:
			cnt211_p4 += 1
			var pr: OrigModel = tr13._trig_props.get(i)
			_check(pr != null and pr.model_id == 317 and absf(pr.transform.basis.x.length() - 1.0) < 0.01,
					"Track 13 trig 211 must spawn model 317 at scale 1.0")
	_check(cnt211_p4 == 8, "Track 13 expected 8 trigger 211 flames, got %d" % cnt211_p4)
	remove_child(tr13)
	tr13.free()

	var tr17 := Track.new()
	add_child(tr17)
	tr17.load_original("res://data/tracks/17")
	var cnt211_p5 := 0
	var cnt310 := 0
	for i in tr17._trig.size():
		var tp := int(tr17._trig[i].type)
		if tp == 211:
			cnt211_p5 += 1
			var pr: OrigModel = tr17._trig_props.get(i)
			_check(pr != null and pr.model_id == 317 and absf(pr.transform.basis.x.length() - 2.4) < 0.01,
					"Track 17 trig 211 must spawn model 317 at scale 2.4")
		elif tp == 310:
			cnt310 += 1
			var pr: OrigModel = tr17._trig_props.get(i)
			_check(pr != null and pr.model_id == 312 and pr.get_parent() == tr17._objects[int(tr17._trig[i].obj)],
					"Track 17 trig 310 must attach model 312 to locator obj")
	_check(cnt211_p5 == 12 and cnt310 == 4, "Track 17 expected 12x 211 and 4x 310 (got %d/%d)" % [cnt211_p5, cnt310])
	remove_child(tr17)
	tr17.free()

	# 4. Engine blowout fireball 318 (swrRace_SpawnEngineFireball 0x46e950 / 0x46ebf0).
	var pm := PodModel.new()
	add_child(pm)
	pm.spawn_fireball(Vector3(1.0, 2.0, 3.0), 0.3, -1)
	_check(pm._fireball != null and pm._fireball.model_id == 318 and pm._fireball.visible and pm._fireball.animate,
			"PodModel fireball 318 must spawn visible and animating")
	if pm._fireball != null:
		_check(not pm._fireball.fx_anims_done(), "Fireball must not be done right after spawn")
		pm._fireball._animate(0.8)   # dur 2.0 / speed 3.0 = 0.667 s
		_check(pm._fireball.fx_anims_done(), "Fireball must finish after 0.8 s at speed 3.0")
		var dummy_pod := _fresh_pod()
		pm._crash_fire(dummy_pod, 0.016)
		_check(not pm._fireball.visible and not pm._fireball.animate, "Finished fireball must auto-hide")
		dummy_pod.free()
	remove_child(pm)
	pm.free()

	# 5. 3D Guide Arrow 71 (0x462a70 / 0x4535c0) + protected camera preservation.
	_check(ChaseCamera.ORDER == [ChaseCamera.Mode.NEAR, ChaseCamera.Mode.FIRST, ChaseCamera.Mode.COCKPIT, ChaseCamera.Mode.FAR],
			"Protected ChaseCamera.ORDER changed!")
	var tr01 := Track.new()
	add_child(tr01)
	tr01.load_original("res://data/tracks/01")
	var pod01 := _fresh_pod()
	add_child(pod01)
	pod01.locked = false
	pod01.track = tr01
	tr01.mesh_unk1.append(8)
	var unk8_mesh := tr01.mesh_unk1.size() - 1
	pod01.cursor = SplineCursor.new(tr01)
	var track_dir := pod01.cursor.matrix().basis.y
	track_dir.y = 0.0
	if track_dir.length_squared() < 1e-6:
		track_dir = Vector3.FORWARD
	else:
		track_dir = track_dir.normalized()
	pod01.global_basis = Basis.looking_at(track_dir, Vector3.UP)
	pod01.checkpoint_count = 0
	pod01.speed_value = 300.0
	_check(not pod01.needs_guide_arrow(), "Guide arrow must hide when moving forward on lap")
	pod01.speed_value = 40.0
	_check(not pod01.needs_guide_arrow(), "Guide arrow must hide when stopped/slow but still facing forward")
	pod01.checkpoint_count = 5
	pod01.speed_value = 300.0
	_check(pod01.needs_guide_arrow(), "Guide arrow must show when checkpoint_count > 4")
	pod01.checkpoint_count = 0
	pod01.speed_value = 40.0
	pod01.global_basis = Basis.looking_at(-track_dir, Vector3.UP)
	_check(pod01.needs_guide_arrow(), "Guide arrow must show when slow and facing wrong way")
	# Planet 1 Track 3 exclusion box check:
	tr01.planet = 1
	tr01.planet_track = 3
	pod01.global_position = Vector3(-5500.0, 0.0, 2000.0) * Pod.UNIT   # orig (-5500, -2000, 0)
	pod01.terrain_mesh = unk8_mesh
	_check(not pod01.needs_guide_arrow(), "Guide arrow must suppress inside Planet 1 Track 3 unk1&8 box")
	tr01.planet = 0
	pod01.global_position = Vector3.ZERO
	pod01.terrain_mesh = -1

	var cam := ChaseCamera.new()
	cam.target = pod01
	add_child(cam)
	cam.global_position = Vector3(0.0, 2.0, 5.0)
	cam._update_guide_arrow(0.1)
	_check(cam._guide_arrow != null and cam._guide_arrow.model_id == 71 and cam._guide_arrow.visible,
			"ChaseCamera must show model 71 guide arrow when needs_guide_arrow is true")
	pod01.global_basis = Basis.looking_at(track_dir, Vector3.UP)
	pod01.speed_value = 300.0
	pod01.checkpoint_count = 0
	cam._update_guide_arrow(0.1)
	_check(not cam._guide_arrow.visible, "ChaseCamera must hide model 71 when needs_guide_arrow becomes false")
	remove_child(cam)
	cam.free()
	remove_child(pod01)
	pod01.free()
	remove_child(tr01)
	tr01.free()

	# 6. Magnet auto_tilt application rule (0x47ad12 vs UpdateTurn):
	var pmag := _fresh_pod()
	pmag.magnet = true
	pmag.auto_tilt = 15.0
	pmag._turn(1.0 / 60.0)
	_check(absf(pmag.yaw - 15.0) < 0.001, "magnet yaw step must add auto_tilt directly, got %.6f" % pmag.yaw)
	pmag.free()
	var pnrm := _fresh_pod()
	pnrm.magnet = false
	pnrm.auto_tilt = 60.0
	pnrm._turn(1.0 / 60.0)
	_check(absf(pnrm.yaw - 1.0) < 0.001, "non-magnet yaw step must scale auto_tilt by dt, got %.6f" % pnrm.yaw)
	pnrm.free()

	# Clean up audio playback streams if any autoload played so exit is clean.
	for node in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null
	for node in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
		(node as AudioStreamPlayer3D).stop()
		(node as AudioStreamPlayer3D).stream = null
	await get_tree().process_frame

	if not _failed:
		print("PASS R13 models, track holo, Trugut coin, trigger props/FX, fireball 318, guide arrow 71, magnet parity")
	get_tree().quit(1 if _failed else 0)
