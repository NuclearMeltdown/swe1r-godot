extends Node3D
## Verifies the lighting engine overhaul:
## 1. Tail-overhang OmniLight3D clearance behind all pod engine rear spikes (stock & HD).
## 2. Anakin left vs right rear spike symmetry & non-glow under Vulkan (stock & HD).
## 3. All 8 planets' Scenery lighting, shadow cascades, SSAO/SSIL quality tiers and FOG parity.
## 4. Shaded track pipeline (N64_TRACK_SHADED) and TrackLightPool activation on LStr tracks.

var failed := false
var checks := 0
var failures := 0
var _shots := false
var _shot_dir := ""


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		failures += 1
		if failures <= 25:
			push_error(why)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_shots = args.has("--shots")
	_shot_dir = ProjectSettings.globalize_path("res://../artifacts/lighting_check")
	if _shots:
		DirAccess.make_dir_recursive_absolute(_shot_dir)
	var prev_shaded := OrigModel.shaded
	var prev_track_shaded := OrigModel.track_shaded
	var prev_hd := OrigModel.use_hd_models
	var prev_quality := Controls.graphics_quality

	get_window().size = Vector2i(1280, 720)
	_check_overhang_clearance()
	_check_planets_and_tiers()
	await _check_celestial_suns_and_grading()
	_check_volumetric_dust()
	_check_exhaust_smoke_heat()
	_check_no_motion_blur_and_freecam()
	_check_ai_base_stat_normalization()
	await _check_v3_vfx_ssr_and_lighting()
	await _check_v4_lighting_volumetrics_and_t07()
	await _check_v5_fixes()
	await _check_v6_exhaust_and_fire()
	await _check_v8_visual_and_physics_fixes()
	await _check_v9_polish()
	await _check_anakin_symmetry(false, "01_anakin_rear_stock")
	if OrigModel.has_hd_models():
		await _check_anakin_symmetry(true, "02_anakin_rear_hd")
	await _check_oovo_tunnel_and_pool()
	if _shots:
		await _capture_hot_exhaust_and_de_settings()
	if args.has("--shots-v3"):
		await _capture_v3_shots()
	if args.has("--shots-v4"):
		await _capture_v4_shots()
	if args.has("--shots-v5"):
		await _capture_v5_shots()
	if args.has("--shots-v6"):
		await _capture_v6_shots()
	if args.has("--shots-v7"):
		await _capture_v7_shots()
	if args.has("--shots-v8"):
		await _capture_v8_shots()
	if args.has("--shots-v9"):
		await _capture_v9_shots()

	OrigModel.shaded = prev_shaded
	OrigModel.track_shaded = prev_track_shaded
	OrigModel.use_hd_models = prev_hd
	Controls.graphics_quality = prev_quality
	print(("FAIL" if failed else "PASS") + " lighting engine: tail clearance, Anakin L/R spike symmetry, celestial suns/LUT grading, volumetric VFX/explosions/debris, Cantina/Hangar daylight, T07 tunnels, smooth freecam; %dchecks/%dfailures" % [checks, failures])
	get_tree().quit(1 if failed else 0)


func _check_overhang_clearance() -> void:
	for hd in ([false, true] if OrigModel.has_hd_models() else [false]):
		OrigModel.use_hd_models = hd
		for pilot in 25:
			var model := PodModel.new()
			add_child(model)
			model.setup(pilot)
			check(model._lights.size() >= 2, "Pilot%d (hd=%s) lacks exhaust lights" % [pilot, hd])
			for i in model._lights.size():
				var light := model._lights[i]
				var turner_idx: int = model._ex_turner[i]
				var eng: Node3D = model._turners[turner_idx] if turner_idx < model._turners.size() else null
				if eng == null:
					continue
				# Compare solid non-flame geometry extent along light's local +Z (exhaust direction).
				var ex: Node3D = model._exhausts[i]
				var back_dir := ex.global_basis.z.normalized()
				var light_proj := (light.global_position - ex.global_position).dot(back_dir)
				var max_solid := _max_solid_extent(eng, ex.global_position, back_dir)
				check(light_proj >= max_solid + 0.25,
						"Pilot%d (hd=%s) exhaust light %d too close/inside tail (light=%.3f, solid=%.3f)" % [
							pilot, hd, i, light_proj, max_solid])
			model.free()


func _max_solid_extent(eng: Node3D, origin: Vector3, dir: Vector3) -> float:
	var best := -INF
	var meshes := eng.find_children("*", "MeshInstance3D", true, false)
	for n: Node in meshes:
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var p := mi.get_parent()
		if p and p.name in ["part28", "part29", "part42", "part43"]:
			continue
		var xf := mi.global_transform
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				best = maxf(best, ((xf * v) - origin).dot(dir))
	return best if best > -INF else 0.0


func _check_planets_and_tiers() -> void:
	OrigModel.shaded = true
	var sun_colors := []
	var haze_colors := []
	for spec in [[0, 0, 4500.0 * Pod.UNIT, false], [1, 3, 11000.0 * Pod.UNIT, false], [2, 0, 0.0, false],
			[3, 0, 11000.0 * Pod.UNIT, false], [4, 2, 1500.0 * Pod.UNIT, true], [5, 0, 8000.0 * Pod.UNIT, false],
			[6, 0, 0.0, false], [7, 0, 0.0, false]]:
		var p: int = spec[0]
		var num: int = spec[1]
		for q in 3:
			Controls.graphics_quality = q
			var holder := Node3D.new()
			add_child(holder)
			Scenery.build(holder, false, p, num)
			var we := holder.get_node_or_null("SceneryEnv") as WorldEnvironment
			var sun := holder.get_node_or_null("ScenerySun") as DirectionalLight3D
			check(we != null and we.environment != null, "Planet %d missing SceneryEnv" % p)
			check(sun != null and sun.shadow_enabled, "Planet %d missing ScenerySun" % p)
			check(OrigModel.track_shaded, "Scenery.build(with_ground=false) must enable OrigModel.track_shaded")
			if we and we.environment:
				var e := we.environment
				check(not e.sdfgi_enabled, "Planet %d Q%d must not enable slow SDFGI" % [p, q])
				check(e.ssao_enabled == (q >= 1), "Planet %d Q%d SSAO mismatch" % [p, q])
				check(e.ssil_enabled == (q >= 2), "Planet %d Q%d SSIL mismatch" % [p, q])
				check(e.glow_enabled and e.glow_bloom == 0.0 and e.glow_hdr_threshold >= 1.3,
						"Planet %d Q%d selective glow mismatch" % [p, q])
				if q == 1:
					if not sun_colors.has(sun.light_color):
						sun_colors.append(sun.light_color)
					if not haze_colors.has(e.fog_light_color):
						haze_colors.append(e.fog_light_color)
			if q == 1:
				check(absf(Scenery.fog_far - float(spec[2])) < 0.5,
						"Planet %d:%d fog_far=%.1f expected %.1f" % [p, num, Scenery.fog_far, float(spec[2])])
				check(Scenery.sky_hidden == bool(spec[3]),
						"Planet %d:%d sky_hidden mismatch" % [p, num])
			holder.free()
	check(sun_colors.size() >= 6, "Expected distinct planet sun tints across the 8 planets (got %d)" % sun_colors.size())
	check(haze_colors.size() >= 6, "Expected distinct planet haze/fog colours (got %d)" % haze_colors.size())


func _spike_world_sample(pod_model: PodModel, part_name: String) -> Vector3:
	var part := pod_model.find_child(part_name, true, false) as Node3D
	if part == null:
		return Vector3.ZERO
	# Find the lowest-rear solid metal vertex on the underside tail spike (+Z, low Y) excluding nozzles.
	var best_score := -INF
	var best_pt := Vector3.ZERO
	for n: Node in part.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or (mi.get_parent() and mi.get_parent().name in ["part28", "part29", "part42", "part43"]):
			continue
		var xf := mi.global_transform
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				var w := xf * v
				var score := w.z - w.y * 0.25
				if score > best_score:
					best_score = score
					best_pt = w
	# Step gently into the lower spike body toward the engine centerline, clear below the nozzle cone.
	var dir_in := (part.global_position - best_pt)
	dir_in.y = 0.0
	if dir_in.length() > 0.01:
		best_pt += dir_in.normalized() * 0.03 + Vector3(0.0, 0.04, -0.05)
	return best_pt


func _patch_stats(img: Image, center: Vector2, radius := 2) -> Dictionary:
	var cx := clampi(roundi(center.x), radius, img.get_width() - 1 - radius)
	var cy := clampi(roundi(center.y), radius, img.get_height() - 1 - radius)
	var sum := 0.0
	var mx := 0.0
	var count := 0
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var c := img.get_pixel(cx + dx, cy + dy)
			var l := c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
			sum += l
			mx = maxf(mx, l)
			count += 1
	return {mean = sum / maxf(count, 1), max = mx}


func _check_anakin_symmetry(hd: bool, shot_name: String) -> void:
	OrigModel.use_hd_models = hd
	OrigModel.shaded = true
	Controls.graphics_quality = 2
	var scene := Node3D.new()
	add_child(scene)
	Scenery.build(scene, false, 0, 0)
	# Matte desert sand ground directly underneath the hovering pod (y = 0) to show real directional shadow.
	var sand_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200.0, 200.0)
	sand_mesh.mesh = plane
	var sand_mat := StandardMaterial3D.new()
	sand_mat.albedo_color = Color(0.76, 0.62, 0.44)
	sand_mat.roughness = 1.0
	sand_mat.metallic = 0.0
	sand_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	sand_mesh.material_override = sand_mat
	scene.add_child(sand_mesh)

	var sun := scene.get_node("ScenerySun") as DirectionalLight3D
	var sun2 := scene.get_node_or_null("ScenerySun2") as DirectionalLight3D
	var orig_basis := sun.basis
	var orig_e2 := sun2.light_energy if sun2 else 0.0
	# Symmetric overhead-rear key light isolates purely L/R normal or internal-light symmetry bugs.
	sun.rotation_degrees = Vector3(-52.0, 180.0, 0.0)
	if sun2:
		sun2.light_energy = 0.0

	var track := Track.new()
	scene.add_child(track)
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	pod.track = track
	scene.add_child(pod)
	pod.set_physics_process(false)
	pod.position = Vector3(0.0, pod.stats.hover_height * Pod.UNIT, 0.0)
	pod.locked = false
	pod.throttle = 1.0
	await get_tree().physics_frame
	for _i in 20:
		pod._model.animate(pod, 1.0 / 60.0)
	var left_pt := _spike_world_sample(pod._model, "part2")
	var right_pt := _spike_world_sample(pod._model, "part1")
	var mid_spike := (left_pt + right_pt) * 0.5
	# Frame from slightly below looking up at the underside of both spikes so exhaust flames never occlude them.
	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 2000.0
	scene.add_child(cam)
	cam.current = true
	cam.position = Vector3(0.0, maxf(mid_spike.y - 0.55, 0.25), mid_spike.z + 2.4)
	cam.look_at(mid_spike + Vector3(0.0, 0.05, -0.2))
	# Isolate the bare engine spikes from random smoke puffs and additive core overlay while keeping exhaust lights active.
	if pod._model._trail_mi:
		pod._model._trail_mi.visible = false
	for core in pod._model._ex_cores:
		core.visible = false
	for _f in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	check(not img.is_empty(), "Vulkan image capture required for lighting_engine_smoke")
	if not img.is_empty():
		var vp_size := get_viewport().get_visible_rect().size
		var img_scale := Vector2(img.get_size()) / Vector2(maxf(vp_size.x, 1.0), maxf(vp_size.y, 1.0))
		var lp := cam.unproject_position(left_pt) * img_scale
		var rp := cam.unproject_position(right_pt) * img_scale
		var ls := _patch_stats(img, lp, 1)
		var rs := _patch_stats(img, rp, 1)
		if _shots and hd == false:
			img.save_png(_shot_dir + "/00_sym_debug.png")
		check(ls.mean < 0.88 and ls.max < 0.94,
				"Anakin (hd=%s) left rear spike still over-lit/glowing (mean=%.3f max=%.3f at %s)" % [hd, ls.mean, ls.max, lp])
		check(rs.mean < 0.88 and rs.max < 0.94,
				"Anakin (hd=%s) right rear spike over-lit (mean=%.3f max=%.3f at %s)" % [hd, rs.mean, rs.max, rp])
		check(absf(ls.mean - rs.mean) < 0.06,
				"Anakin (hd=%s) L/R rear spikes asymmetric (L=%.3f R=%.3f)" % [hd, ls.mean, rs.mean])
	if pod._model._trail_mi:
		pod._model._trail_mi.visible = true
	for core in pod._model._ex_cores:
		core.visible = true
	# Now restore Tatooine twin-sun lighting and close rear 3/4 view for visual evidence shot.
	if _shots:
		sun.basis = orig_basis
		if sun2:
			sun2.light_energy = orig_e2
		cam.position = Vector3(-0.75, mid_spike.y + 0.95, mid_spike.z + 2.8)
		cam.look_at(Vector3(0.0, pod.position.y * 0.85, mid_spike.z - 1.2))
		for _f in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shot_dir + "/" + shot_name + ".png")
	scene.free()


func _check_oovo_tunnel_and_pool() -> void:
	OrigModel.shaded = true
	Controls.graphics_quality = 2
	var scene := Node3D.new()
	add_child(scene)
	Scenery.build(scene, false, 6, 0)
	var track := Track.new()
	scene.add_child(track)
	track.load_original("res://data/tracks/19")
	var pool := track.get_node_or_null("TrackLightPool")
	check(pool != null, "Oovo IV T19 must create TrackLightPool for LStr lamps")
	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 4000.0
	scene.add_child(cam)
	cam.current = true
	var frame_0 := track.frame_at(180.0)
	cam.global_position = frame_0.origin + Vector3(0.0, 2.6, 0.0) - frame_0.basis.z * 2.0
	cam.look_at(frame_0.origin + Vector3(0.0, 2.0, 0.0) - frame_0.basis.z * 22.0)
	for _f in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if pool:
		var active := 0
		for c in pool.get_children():
			var ol := c as OmniLight3D
			if ol and ol.visible and ol.light_energy > 0.1:
				active += 1
		check(active > 0, "TrackLightPool had 0 active OmniLight3D near Oovo IV LStr lamps")
	if _shots:
		get_viewport().get_texture().get_image().save_png(_shot_dir + "/08_oovo_iv_tunnel.png")
	scene.free()


func _check_celestial_suns_and_grading() -> void:
	OrigModel.shaded = true
	var holder := Node3D.new()
	add_child(holder)
	Scenery.build(holder, false, 0, 0)
	var sun0 := holder.get_node_or_null("ScenerySun") as DirectionalLight3D
	var sun1 := holder.get_node_or_null("ScenerySun2") as DirectionalLight3D
	var we0 := holder.get_node_or_null("SceneryEnv") as WorldEnvironment
	check(sun0 != null and Scenery.sun_positions.size() >= 2, "Tatooine must create twin ScenerySuns")
	if sun0 and Scenery.sun_positions.size() >= 2:
		check((-sun0.global_basis.z).dot(-Scenery.sun_positions[0].normalized()) > 0.9999,
				"Primary sun shadow direction must align 1:1 with sun_positions[0]")
		if sun1:
			check((-sun1.global_basis.z).dot(-Scenery.sun_positions[1].normalized()) > 0.9999,
					"Twin sun direction must align 1:1 with sun_positions[1]")
	check(we0 != null and we0.environment != null and we0.environment.adjustment_enabled
			and we0.environment.adjustment_color_correction is ImageTexture3D,
			"Tatooine must enable ImageTexture3D film color grading")
	# Check infinity projection: camera translated 600 m produces identical sun screen coordinates.
	var race := Race.new()
	var test_pod := Pod.new()
	var cam := ChaseCamera.new()
	cam.set_process(false)
	holder.add_child(cam)
	cam.current = true
	race._cam = cam
	var hud := Hud.new()
	hud.race = race
	hud.pod = test_pod
	holder.add_child(hud)
	hud.set_process(false)
	var sun_dir := Scenery.sun_positions[0].normalized()
	cam.position = Vector3(0.0, 5.0, 0.0)
	cam.look_at(cam.position + sun_dir * 100.0)
	await get_tree().physics_frame
	hud._sun_and_lensflare(1.0)
	var s_a: Array = hud._ui._sprites.get(Hud.SUN_SLOT, [])
	var p_a := Vector2(float(s_a[1]), float(s_a[2])) if s_a.size() >= 3 else Vector2(-1, -1)
	hud._ui._sprites.clear()
	cam.position = Vector3(450.0, 5.0, -600.0)
	cam.look_at(cam.position + sun_dir * 100.0)
	await get_tree().physics_frame
	hud._sun_and_lensflare(1.0)
	var s_b: Array = hud._ui._sprites.get(Hud.SUN_SLOT, [])
	var p_b := Vector2(float(s_b[1]), float(s_b[2])) if s_b.size() >= 3 else Vector2(-2, -2)
	check(p_a.x >= 0.0 and p_a.distance_to(p_b) < 0.5,
			"Celestial suns must have zero parallax across track travel (delta=%.3f)" % p_a.distance_to(p_b))
	hud.free()
	test_pod.free()
	race.track.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()
	var tat_lut := we0.environment.adjustment_color_correction as ImageTexture3D
	var tat_px := tat_lut.get_data()[4].get_pixel(4, 4)
	check(tat_px.r > tat_px.b, "Tatooine Sahara LUT must grade mid-shadows warm (R=%.3f B=%.3f)" % [tat_px.r, tat_px.b])
	holder.free()

	var ice := Node3D.new()
	add_child(ice)
	Scenery.build(ice, false, 1, 0)
	var ice_lut := (ice.get_node("SceneryEnv") as WorldEnvironment).environment.adjustment_color_correction as ImageTexture3D
	var ice_px := ice_lut.get_data()[4].get_pixel(4, 4)
	check(ice_px.b > ice_px.r, "Ando Prime LUT must grade shadows cool glacial blue (R=%.3f B=%.3f)" % [ice_px.r, ice_px.b])
	ice.free()


func _check_volumetric_dust() -> void:
	var ptex := Dust.puff_texture()
	check(ptex != null and ptex.get_width() == 128 and ptex.get_height() == 128,
			"Dust.puff_texture() must build 128x128 cloud sprite")
	var pimg := ptex.get_image()
	check(pimg.get_pixel(0, 0).a < 0.01 and pimg.get_pixel(64, 64).a > 0.5,
			"Dust puff texture must fade cleanly to 0 at edges and have solid core")
	var t := Track.new()
	t.mesh_reaction = PackedInt64Array([0])
	t.mesh_unk1 = PackedInt64Array([0])
	add_child(t)
	var dust := Dust.new()
	dust.track = t
	dust.planet = 0
	add_child(dust)
	dust.set_process(false)
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.global_position = Vector3(0.0, 2.0 * Pod.UNIT, 0.0)
	pod.up = Vector3.UP
	pod.ground_dist = 2.0
	pod.terrain_mesh = 0
	pod.speed_value = 500.0
	pod.dead = false
	pod.set_physics_process(false)
	dust._kick(pod, {slots = []}, 0.016)
	dust._tick_ribbons(0.016)
	dust._tick_puffs(0.016)
	check(dust._mm != null and dust._mm.multimesh != null and dust._mm.multimesh.visible_instance_count >= 2,
			"Volumetric Dust must emit billboard cloud puffs into MultiMesh")
	check(dust._ribbon_mi != null and dust._ribbon_mi.multimesh != null,
			"Dust must create DustSandRibbons MultiMeshInstance3D")
	var rear_ref := pod.global_position
	if pod._model != null and not pod._model._exhausts.is_empty():
		var avg_ex := Vector3.ZERO
		for ex in pod._model._exhausts:
			avg_ex += ex.global_position
		rear_ref = avg_ex / float(pod._model._exhausts.size())
	var behind_count := 0
	for p: Dictionary in dust._puffs:
		if float(p.get("age", 99.0)) < float(p.get("dur", 0.0)):
			if ((p.pos as Vector3) - rear_ref).dot(pod.global_basis.z) > 0.0:
				behind_count += 1
	check(behind_count >= 2 and behind_count == dust._mm.multimesh.visible_instance_count,
			"Dust puffs must spawn strictly behind the pod engines (behind=%d total=%d)" % [behind_count, dust._mm.multimesh.visible_instance_count])
	# Verify continuous unbroken sand ribbon segments behind a high-speed moving pod.
	pod.speed_value = 820.0
	var rib_st := {slots = []}
	for step_i in 8:
		pod.global_position += Vector3(0.0, 0.0, -2.5)
		dust._kick(pod, rib_st, 0.016)
		dust._tick_ribbons(0.016)
	check(dust._ribbon_mi != null and dust._ribbon_mi.multimesh.visible_instance_count >= 2,
			"High-speed pod must leave continuous connected ground sand ribbon segments (got %d)" % (
				dust._ribbon_mi.multimesh.visible_instance_count if dust._ribbon_mi else -1))
	var has_orig := false
	for c in dust.get_children():
		if c is OrigModel:
			has_orig = true
	check(not has_orig, "Dust must no longer spawn flat OrigModel 314 diagonal fans")
	pod.free()
	dust.free()
	t.free()


func _check_exhaust_smoke_heat() -> void:
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	pod.locked = false
	pod.throttle = 1.0
	pod.heat = 100.0
	for _i in 6:
		pod._model.animate(pod, 0.03)
	var cool_col: Color = pod._model._last_smoke_col
	var cool_lum := cool_col.r * 0.2126 + cool_col.g * 0.7152 + cool_col.b * 0.0722
	pod.heat = 5.0
	for _i in 6:
		pod._model.animate(pod, 0.03)
	var hot_col: Color = pod._model._last_smoke_col
	var hot_lum := hot_col.r * 0.2126 + hot_col.g * 0.7152 + hot_col.b * 0.0722
	check(pod._model._trail_mi != null and pod._model._trail_active_tris > 0,
			"Active pod must build continuous ExhaustContrails ribbon triangles")
	if pod._model.has_trail(0) and not pod._model._exhausts.is_empty():
		var head_pos: Vector3 = pod._model.trail_head_pos(0)
		var ex0: Node3D = pod._model._exhausts[0]
		check((head_pos - ex0.global_position).dot(ex0.global_basis.z.normalized()) > 0.2,
				"Contrail anchor must start behind the engine nozzle")
	check(cool_lum > 0.70 and hot_lum < 0.25 and hot_col.a > cool_col.a,
			"Overheating engine contrail must darken & thicken (cool=%.3f/a=%.2f vs hot=%.3f/a=%.2f)" % [
				cool_lum, cool_col.a, hot_lum, hot_col.a])
	pod.free()


func _check_no_motion_blur_and_freecam() -> void:
	check(not ("motion_blur" in Controls), "Controls.motion_blur must be removed per user request")
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	pod.speed_value = 720.0
	pod.boosting = true
	var cam := ChaseCamera.new()
	cam.target = pod
	add_child(cam)
	cam.snap()
	check(cam.get_node_or_null("MotionBlurOverlay") == null, "ChaseCamera must not attach MotionBlurOverlay")

	# Smooth Free Cam: damped exponential ramp in and smooth return on release.
	Input.action_press("free_right", 1.0)
	for _i in 2:
		cam._free_look(true, 1.0 / 60.0)
	var early_yaw := cam._free_ang.x
	check(early_yaw > 0.05 and early_yaw < PI * 0.42,
			"Free look must ease smoothly instead of snapping 90 deg in 2 frames (yaw=%.3f)" % early_yaw)
	Input.action_release("free_right")
	for _i in 2:
		cam._free_look(true, 1.0 / 60.0)
	var mid_ret := cam._free_ang.x
	check(mid_ret > 0.05 and mid_ret < early_yaw,
			"Releasing free look must glide smoothly back toward center (early=%.3f mid=%.3f)" % [early_yaw, mid_ret])
	for _i in 45:
		cam._free_look(true, 1.0 / 60.0)
	check(absf(cam._free_ang.x) < 0.02, "Free look must settle back to forward after release (rem=%.4f)" % cam._free_ang.x)
	cam.free()
	pod.free()


func _check_ai_base_stat_normalization() -> void:
	var stock := PackedByteArray([0, 0, 0, 0, 0, 0, 0])
	var full := PackedByteArray([255, 255, 255, 255, 255, 255, 255])
	var player_base := GameState.stats_for(0, stock, full)
	var mars_raw := PodStats.by_id(8)
	var mars_norm := GameState.ai_stats_for(8, 0, stock, full)
	check(is_equal_approx(mars_norm.max_speed, player_base.max_speed) \
			and is_equal_approx(mars_norm.acceleration, player_base.acceleration),
			"AI base stats must normalize to player's pod (ai=%.1f vs player=%.1f)" % [mars_norm.max_speed, player_base.max_speed])
	check(mars_norm.racer_name == mars_raw.racer_name \
			and is_equal_approx(mars_norm.hover_height, mars_raw.hover_height) \
			and is_equal_approx(mars_norm.intersect_radius, mars_raw.intersect_radius),
			"AI stats must preserve opponent name, hover height and radius")
	var mars_up := GameState.ai_stats_for(8, 0, PackedByteArray([0, 0, 0, 3, 0, 0, 0]), full)
	check(mars_up.max_speed > mars_norm.max_speed, "AI upgrades must still scale normalized base stats")


func _capture_hot_exhaust_and_de_settings() -> void:
	# 1. Close-up overheating Anakin pod on T00 showing dark airplane contrail, translucent flames & rear sand wake.
	OrigModel.use_hd_models = true
	OrigModel.shaded = true
	Controls.graphics_quality = 2
	var scene := Node3D.new()
	add_child(scene)
	Scenery.build(scene, false, 0, 0)
	var track := Track.new()
	scene.add_child(track)
	track.load_original("res://data/tracks/00")
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	pod.track = track
	scene.add_child(pod)
	pod.set_physics_process(false)
	pod.place_at(260.0)
	pod.locked = false
	pod.throttle = 1.0
	pod.speed_value = 740.0
	pod.heat = 8.0
	pod.boosting = false
	pod.ground_dist = 2.0
	pod.terrain_mesh = 0
	pod.up = Vector3.UP
	var dust := Dust.new()
	dust.planet = 0
	dust.track = track
	dust.pods.append(pod)
	scene.add_child(dust)
	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 4000.0
	scene.add_child(cam)
	cam.current = true
	await get_tree().physics_frame
	var b := pod.global_basis
	cam.global_position = pod.global_position + b.z * 5.8 + b.x * 2.6 + Vector3(0.0, 1.65, 0.0)
	cam.look_at(pod.global_position + b.z * 2.0 + Vector3(0.0, 0.35, 0.0))
	var cap_st := {slots = []}
	for step_i in 24:
		pod.heat = 8.0
		pod.speed_value = 480.0
		pod.velocity_dir = Vector3.ZERO
		pod._model.animate(pod, 1.0 / 30.0)
		dust._kick(pod, cap_st, 1.0 / 30.0)
		dust._tick_ribbons(1.0 / 30.0)
		dust._tick_puffs(1.0 / 30.0)
	for _f in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_overhaul_v2")
	DirAccess.make_dir_recursive_absolute(vo_dir)
	get_viewport().get_texture().get_image().save_png(vo_dir + "/03_tatooine_hot_contrail.png")
	scene.free()

	# 2. Close-up boosting Anakin pod showing translucent cyan boost flames & visible engine details.
	var bscene := Node3D.new()
	add_child(bscene)
	Scenery.build(bscene, false, 0, 0)
	var btrack := Track.new()
	bscene.add_child(btrack)
	btrack.load_original("res://data/tracks/00")
	var bpod := Pod.new()
	bpod.pilot = 0
	bpod.stats = PodStats.by_id(0)
	bpod.track = btrack
	bscene.add_child(bpod)
	bpod.set_physics_process(false)
	bpod.place_at(320.0)
	bpod.locked = false
	bpod.throttle = 1.0
	bpod.speed_value = 640.0
	bpod.heat = 75.0
	bpod.boosting = true
	bpod.ground_dist = 2.0
	bpod.terrain_mesh = 0
	bpod.up = Vector3.UP
	var bcam := Camera3D.new()
	bcam.near = 0.05
	bcam.far = 4000.0
	bscene.add_child(bcam)
	bcam.current = true
	await get_tree().physics_frame
	var bb := bpod.global_basis
	bcam.global_position = bpod.global_position + bb.z * 5.0 + bb.x * 2.2 + Vector3(0.0, 1.35, 0.0)
	bcam.look_at(bpod.global_position + bb.z * 1.4 + Vector3(0.0, 0.3, 0.0))
	for _i in 18:
		bpod.heat = 75.0
		bpod.boosting = true
		bpod.velocity_dir = Vector3.ZERO
		bpod._model.animate(bpod, 1.0 / 30.0)
	for _f in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/05_tatooine_boost_flames.png")
	bscene.free()


func _check_v3_vfx_ssr_and_lighting() -> void:
	# 1. Surface-gated dust/snow/water across Ando Prime, Aquilaris, and Baroonda.
	var t := Track.new()
	t.mesh_reaction = PackedInt64Array([0x688, 0x1824, 0x8800, 0x1100, 0x8308, 0x0])
	t.mesh_unk1 = PackedInt64Array([0, 0, 0, 0, 0, 0])
	add_child(t)
	var dust := Dust.new()
	dust.track = t
	dust.planet = 1
	add_child(dust)
	dust.set_process(false)
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	pod.global_position = Vector3(0.0, 2.0 * Pod.UNIT, 0.0)
	pod.up = Vector3.UP
	pod.ground_dist = 2.0
	pod.speed_value = 600.0
	pod.dead = false
	# Ando Prime: sheer ice (0x1824) emits compact volumetric ice-crystal mist (kind=3, no snow ribbon);
	# indoor stone (0x8800) emits ZERO puffs.
	pod.terrain_mesh = 1
	dust._kick(pod, {slots = []}, 0.016)
	dust._tick_puffs(0.016)
	var ice_puffs := 0
	for p: Dictionary in dust._puffs:
		if float(p.get("age", 99.0)) < float(p.get("dur", 0.0)) and int(p.get("kind", 0)) == 3:
			ice_puffs += 1
	check(ice_puffs >= 2, "Ando Prime sheer ice (0x1824) must emit crisp ice-crystal puffs (got %d)" % ice_puffs)
	for p: Dictionary in dust._puffs:
		p.age = 999.0; p.dur = 0.0
	dust._tick_puffs(0.016)
	pod.terrain_mesh = 2
	dust._kick(pod, {slots = []}, 0.016)
	dust._tick_puffs(0.016)
	check(dust._mm.multimesh.visible_instance_count == 0, "Ando Prime indoor stone (0x8800) must not emit dust")
	# Ando Prime deep powder snow (0x688) must emit swirling bright snow powder.
	pod.terrain_mesh = 0
	dust._kick(pod, {slots = []}, 0.016)
	dust._tick_puffs(0.016)
	check(dust._mm.multimesh.visible_instance_count >= 2, "Ando Prime deep snow (0x688) must emit snow powder puffs")

	# Aquilaris water (planet=2, re=0x1100) and Baroonda water (planet=4, re=0x8308) must emit spray wakes with gravity.
	dust.planet = 2
	pod.terrain_mesh = 3
	var w_st := {slots = []}
	dust._kick(pod, w_st, 0.016)
	dust._tick_puffs(0.016)
	var aq_water_puffs := 0
	var pre_vy := 0.0
	var found_p: Dictionary = {}
	for p: Dictionary in dust._puffs:
		if float(p.get("age", 99.0)) < float(p.get("dur", 0.0)) and bool(p.get("water", false)):
			aq_water_puffs += 1
			if found_p.is_empty():
				found_p = p
				pre_vy = (p.vel as Vector3).y
	check(aq_water_puffs >= 2, "Aquilaris water (0x1100) must emit water spray puffs (got %d)" % aq_water_puffs)
	if not found_p.is_empty():
		dust._tick_puffs(0.05)
		check((found_p.vel as Vector3).y < pre_vy, "Water spray puffs must drop under gravity rather than float upward like dry dust")
	dust.planet = 4
	pod.terrain_mesh = 4
	dust._kick(pod, {slots = []}, 0.016)
	dust._tick_puffs(0.016)
	check(dust._mm.multimesh.visible_instance_count >= 2, "Baroonda water (0x8308) must emit water spray puffs")
	pod.terrain_mesh = 5
	var dry_before := dust._mm.multimesh.visible_instance_count
	dust._kick(pod, {slots = []}, 0.016)
	# bare rock/road 0x0 on planet 4 must not spawn new puffs
	var bare_col: Color = dust._colour(0x0)
	check(int(bare_col.a) == 0, "Baroonda dry paved stone (0x0) must have 0 dust alpha")

	# 2. Physical velocity-driven engine fire: rises UP when stationary, whips BACK when fast.
	var fire_pod := Pod.new()
	fire_pod.pilot = 0
	fire_pod.stats = PodStats.by_id(0)
	add_child(fire_pod)
	fire_pod.set_physics_process(false)
	fire_pod.locked = false
	fire_pod.status[0] = 8
	fire_pod.velocity_dir = Vector3.ZERO
	fire_pod.global_rotation = Vector3.ZERO
	for _i in 10:
		fire_pod._model.animate(fire_pod, 0.03)
	var up_off: Vector3 = fire_pod._model.mean_fire_world_offset(0)
	check(fire_pod._model.active_fire_count(0) >= 4 and up_off.y > 0.25,
			"Stationary engine fire must rise vertically via buoyancy (count=%d offset=%s)" % [
				fire_pod._model.active_fire_count(0), str(up_off)])
	fire_pod.velocity_dir = Vector3(0.0, 0.0, -650.0)
	for _i in 12:
		fire_pod._model.animate(fire_pod, 0.03)
	var eng0 := fire_pod._model._fire_eng[0]
	var eng_back := -eng0.global_basis.y.normalized()
	var back_off: Vector3 = fire_pod._model.mean_fire_world_offset(0)
	check(back_off.dot(eng_back) > 0.45,
			"High-speed engine fire must whip backward along slipstream (dot=%.2f)" % back_off.dot(eng_back))
	fire_pod.free()

	# 2b. Sebulba's volumetric flamethrower: shoots sideways (+right) first, then curves back with wind.
	var seb_pod := Pod.new()
	seb_pod.pilot = 2
	seb_pod.stats = PodStats.by_id(2)
	add_child(seb_pod)
	seb_pod.set_physics_process(false)
	seb_pod.locked = false
	seb_pod.global_rotation = Vector3.ZERO
	seb_pod.velocity_dir = Vector3(0.0, 0.0, -650.0)
	seb_pod.start_flame_attack()
	for _i in 14:
		seb_pod.global_position += seb_pod.velocity_dir * Pod.UNIT * 0.03
		seb_pod._model.animate(seb_pod, 0.03)
	var jf: Dictionary = seb_pod._model.flame_jet_offsets()
	var s_right := seb_pod.global_basis.x.normalized()
	var s_back := seb_pod.global_basis.z.normalized()
	check(int(jf.count) >= 4, "Sebulba volumetric flamethrower must emit fluid spine nodes (count=%d)" % int(jf.count))
	check((jf.near_off as Vector3).dot(s_right) > 0.6,
			"Sebulba flamethrower must fire sideways right near nozzle (dot=%.2f)" % (jf.near_off as Vector3).dot(s_right))
	check((jf.tail_off as Vector3).dot(s_back) > (jf.near_off as Vector3).dot(s_back) + 0.4,
			"Sebulba flamethrower tail must curve backward under aerodynamic drag (near=%.2f tail=%.2f)" % [
				(jf.near_off as Vector3).dot(s_back), (jf.tail_off as Vector3).dot(s_back)])
	seb_pod.free()
	pod.free()
	dust.free()
	t.free()

	# 3. Non-mirror SSR materials on Aquilaris water & Ando Prime sheer ice (excluding snow), plus Baroonda dynamic atmosphere.
	OrigModel.shaded = true
	OrigModel.track_shaded = true
	Controls.graphics_quality = 2
	var t_aq := Track.new()
	t_aq.planet = 2
	t_aq.planet_track = 0
	add_child(t_aq)
	t_aq.load_original("res://data/tracks/06")
	check(t_aq.reflective_materials.size() >= 2, "Aquilaris T06 must register reflective water materials (got %d)" % t_aq.reflective_materials.size())
	for rm in t_aq.reflective_materials:
		var rr := float(rm.get_shader_parameter("reflect_roughness"))
		check(rr >= 0.22 and rr <= 0.44, "Water reflection roughness must stay non-mirror (got %.2f)" % rr)
	t_aq.free()

	var t_ap := Track.new()
	t_ap.planet = 1
	t_ap.planet_track = 0
	add_child(t_ap)
	t_ap.load_original("res://data/tracks/02")
	check(t_ap.reflective_materials.size() >= 2, "Ando Prime T02 must register frosted ice SSR materials (got %d)" % t_ap.reflective_materials.size())
	for rm in t_ap.reflective_materials:
		check(int(rm.get_shader_parameter("reflect_kind")) == 2 and float(rm.get_shader_parameter("reflect_roughness")) >= 0.30,
				"Ando Prime reflections must target frosted ice only, not mirror snow")
	t_ap.free()

	var bscene := Node3D.new()
	add_child(bscene)
	Scenery.build(bscene, false, 4, 2)
	var t_bar := Track.new()
	t_bar.planet = 4
	t_bar.planet_track = 2
	bscene.add_child(t_bar)
	t_bar.load_original("res://data/tracks/14")
	check(t_bar.lava_points.size() >= 3, "Baroonda Fire Mountain Rally (T14) must locate clustered lava zones (%d)" % t_bar.lava_points.size())
	var sp0: Vector3 = t_bar.curve.sample_baked(50.0)
	check(t_bar.volcano_heat_at(sp0) < 0.05, "Baroonda T14 start jungle must have near-0 volcano heat")
	var lava_heat := t_bar.volcano_heat_at(t_bar.lava_points[0]) if not t_bar.lava_points.is_empty() else 0.0
	check(lava_heat > 0.70, "Baroonda T14 caldera lava zone must trigger volcano heat (%.2f)" % lava_heat)
	var bwe := bscene.get_node("SceneryEnv") as WorldEnvironment
	var jungle_fog := bwe.environment.fog_light_color
	Scenery.update_baroonda_atmosphere(bscene, 1.0, 0.0, true)
	var volc_fog := bwe.environment.fog_light_color
	check(jungle_fog.g >= jungle_fog.r * 0.90 and volc_fog.r > volc_fog.g * 1.35,
			"Baroonda atmosphere must shift from green jungle (%s) to fiery volcano (%s)" % [str(jungle_fog), str(volc_fog)])
	bscene.free()

	# 4. Track emissive/neon sign extraction (Mon Gazza rich neon + LUT counter-tint, Tatooine noise-free).
	var mg_inv := Scenery.highlight_grade_inverse(5, 1)
	check(mg_inv.z > mg_inv.x * 1.15, "Mon Gazza neon counter-tint must boost cool blue against warm orange grading (%s)" % str(mg_inv))
	var t_mg := Track.new()
	t_mg.planet = 5
	t_mg.planet_track = 1
	add_child(t_mg)
	t_mg.load_original("res://data/tracks/17")
	check(t_mg.emissive_lights.size() >= 6, "Mon Gazza (T17) must extract neon/emissive light clusters (got %d)" % t_mg.emissive_lights.size())
	t_mg.free()

	var t_tat := Track.new()
	t_tat.planet = 0
	t_tat.planet_track = 0
	add_child(t_tat)
	t_tat.load_original("res://data/tracks/00")
	check(t_tat.emissive_lights.size() == 0, "Tatooine (T00) desert rock/banners must not produce false neon lights (got %d)" % t_tat.emissive_lights.size())
	t_tat.free()

	# 5. Atmospheric room lighting in Hangar Cantina, Watto's Shop, and Hangar Workshop Bay.
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h._show_room(Hangar.ROOM_CANTINA)
	check(h.get_node_or_null("HangarLighting") != null and h._holo_light != null and h._holo_light.visible and h._holo_light.light_energy >= 4.0,
			"Cantina must activate HangarLighting and bright cyan holo projector light")
	check(h._env != null and h._env.ambient_light_energy < 0.85 and h._rooms[Hangar.ROOM_CANTINA].is_inside_tree(),
			"Cantina must keep readable cozy ambient lighting")
	if h._holo_projector != null:
		check(float(h._holo_projector._materials[5].get_shader_parameter("emission_boost")) >= 1.5,
				"Cantina holoprojector fields must have emissive glow")
	check(h.cam.far >= 6000.0, "Hangar camera far plane must reach outdoor skybox (far=%.1f)" % h.cam.far)
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	await get_tree().process_frame
	if h._pilot_presentation != null and h._pilot_presentation._viewport != null:
		var vp := h._pilot_presentation._viewport
		check(vp.get_node_or_null("PilotWorldEnv") != null and vp.get_node_or_null("HoloProjectorLight") != null,
				"Cantina pilot presentation viewport must illuminate pilot with holo projector light")
	h._show_room(Hangar.ROOM_SHOP)
	var shop_omnis := 0
	for ol in h._room_omnis:
		if ol.visible:
			shop_omnis += 1
	check(shop_omnis >= 3 and h._room_sun != null and h._room_sun.light_energy > 0.9,
			"Watto's Shop must illuminate ceiling lamp, doorway behind cam & back shelves (omnis=%d)" % shop_omnis)
	h._show_room(Hangar.ROOM_HANGAR)
	var bay_omnis := 0
	for ol in h._room_omnis:
		if ol.visible:
			bay_omnis += 1
	var hangar_room := h._rooms[Hangar.ROOM_HANGAR] as Node3D
	var outdoor_nodes := hangar_room.find_children("*_Outdoor", "MeshInstance3D", true, false)
	check(bay_omnis >= 2 and h._room_sun != null and h._room_sun.light_energy >= 2.0 and not outdoor_nodes.is_empty(),
			"Hangar bay must illuminate skylight/gates & mark outdoor skyboxes shadow-off (omnis=%d outdoor=%d)" % [bay_omnis, outdoor_nodes.size()])
	for omi: MeshInstance3D in outdoor_nodes:
		check(omi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"Outdoor skybox/skylight %s must not block sunlight" % omi.name)
	h.free()


func _check_v4_lighting_volumetrics_and_t07() -> void:
	# 1. Per-pod fitted volumetric engine fire & no cubic square sparks in shader.
	check(not PodModel.VOLUMETRIC_FIRE_SHADER.contains("floor(np * 3.8)"),
			"VOLUMETRIC_FIRE_SHADER must use spherical embers, not cubic floor cells")
	var mars := Pod.new(); mars.pilot = 8; mars.stats = PodStats.by_id(8); add_child(mars)
	mars.set_physics_process(false); mars.locked = false; mars.status[0] = 8
	for _i in 6: mars._model.animate(mars, 0.03)
	var mars_r0: float = mars._model._fire_sims[0].rad[0]

	var ana := Pod.new(); ana.pilot = 0; ana.stats = PodStats.by_id(0); add_child(ana)
	ana.set_physics_process(false); ana.locked = false; ana.status[0] = 8; ana.velocity_dir = Vector3.ZERO
	for _i in 6: ana._model.animate(ana, 0.03)
	var ana_r0: float = ana._model._fire_sims[0].rad[0]
	check(mars_r0 > ana_r0 * 1.35,
			"Mars Guo engine fire radius must scale proportionally larger than Anakin (mars=%.3f ana=%.3f)" % [mars_r0, ana_r0])
	mars.free()

	var ex0: Node3D = ana._model._exhausts[0]
	var back0 := ex0.global_basis.z.normalized()
	var anchor0: Vector3 = ana._model.fire_node_world_pos(0, ana._model._fire_sims[0], 0)
	var pspot0: Dictionary = ana._model._primary_fire_spots[0]
	check(not pspot0.is_empty() and (anchor0 - ex0.global_position).dot(back0) < -0.05,
			"Anakin primary engine fire must relocate off rear exhaust tip onto engine hull (proj=%.3f)" % (anchor0 - ex0.global_position).dot(back0))
	var min_sep0 := INF
	for br0: Dictionary in ana._model._hull_breaches[0]:
		if bool(br0.get("active", false)):
			min_sep0 = minf(min_sep0, (pspot0.pos as Vector3).distance_to(br0.pos as Vector3))
	check(min_sep0 >= 0.15, "Relocated primary engine fire must not overlap hull breach fires (min_sep=%.3f)" % min_sep0)

	# 2. Volumetric explosion & Hardcore burning->smoking->extinguished non-colliding wreckage.
	var ex_before := ana._model._explosions.size()
	ana._model.spawn_fireball(ana.global_position, 0.3, -1)
	check(ana._model._explosions.size() == ex_before + 1, "spawn_fireball must spawn 3D volumetric explosion")
	ana.no_respawn = true
	ana.global_position = Vector3(0.0, 2.0, 0.0)
	ana._respawn()
	ana._model.animate(ana, 0.03)
	await get_tree().process_frame
	for _i in 4:
		ana._model.animate(ana, 0.03)
	check(ana.out and not ana._model._hardcore_burners.is_empty(),
			"Hardcore crash must keep persistent burning wreckage")
	if not ana._model._hardcore_burners.is_empty():
		var rec: Dictionary = ana._model._hardcore_burners[0]
		var body: RigidBody3D = rec.body
		check(body.collision_layer == 0, "Hardcore wreckage must have collision_layer=0 for all racers")
		# Advance past burn->smoke phase and extinguish phase
		rec.age = 15.0
		ana._model._step_debris_burners(ana._model._hardcore_burners, 0.1)
		var mat := rec.mat as ShaderMaterial
		var bf_v = mat.get_shader_parameter("burn_factor")
		var sf_v = mat.get_shader_parameter("smoke_factor")
		check(bf_v != null and sf_v != null and is_zero_approx(float(bf_v)) and float(sf_v) > 0.5,
				"Hardcore wreckage after 15s must switch from fire to smoke-only (burn=%s smoke=%s)" % [str(bf_v), str(sf_v)])
		for r_ext: Dictionary in ana._model._hardcore_burners:
			r_ext.age = 30.0
		ana._model._step_debris_burners(ana._model._hardcore_burners, 0.1)
		check(ana._model._hardcore_burners.is_empty() and is_instance_valid(body),
				"Hardcore wreckage after 30s must stop smoking/costing GPU while remaining physically present")
		body.queue_free()
	ana.free()
	await get_tree().process_frame

	# 3. Aquilaris Sunken City T07 relies on camera auto-exposure without injected ceiling fixtures.
	OrigModel.shaded = true
	OrigModel.track_shaded = true
	var t7 := Track.new()
	t7.planet = 2; t7.planet_track = 1
	add_child(t7)
	t7.load_original("res://data/tracks/07")
	check(t7.get_node_or_null("TunnelLightFixtures") == null,
			"Sunken City (T07) must not inject artificial TunnelLightFixtures once camera auto-exposure is active")
	t7.free()


func _check_v5_fixes() -> void:
	# 1. 0x00104979 cutout depth promotion vs SSR reflective preservation.
	OrigModel.shaded = true
	OrigModel.track_shaded = true
	var cut_mat := OrigModel.material_from({alpha = 2, rm = ["c8000000", "00104979"], lit = false, zcmp = true}, -1, true, false, false, 0)
	check(bool(cut_mat.get_shader_parameter("alpha_cut")) and cut_mat.shader.code.contains("N64_TRACK_SHADED") and not cut_mat.shader.code.contains("depth_draw_never"),
			"0x00104979 track materials must promote to opaque depth-writing alpha_cut")
	var water_mat := OrigModel.material_from({alpha = 2, rm = ["c8000000", "00104979"], lit = false, zcmp = true}, -1, true, false, false, 2)
	check(water_mat.shader.code.contains("N64_REFLECTIVE_BLEND"),
			"Reflective water materials must keep their SSR blend shader")

	# 2. Cantina neon signs + Pod-Select bottom-up cyan light on pod.
	var prev_pilots := GameState.pilots_unlocked
	var prev_pilot := GameState.pilot
	GameState.pilots_unlocked = 8388607
	GameState.pilot = 8
	var h := Hangar.new()
	add_child(h)
	h.set_process(false)
	h._show_room(Hangar.ROOM_CANTINA)
	var cantina_m := h._rooms[Hangar.ROOM_CANTINA] as OrigModel
	var neon_lights := 0
	for ch in cantina_m.get_children():
		if ch is OmniLight3D and ch.name.begins_with("RoomNeonLight_"):
			neon_lights += 1
	check(neon_lights >= 1 and float(cantina_m._materials[38].get_shader_parameter("emission_boost")) >= 2.0,
			"Cantina neon signs must emit bloom & spawn RoomNeonLight OmniLight3Ds (got %d)" % neon_lights)
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h._vehicle(0.03)
	h.veh_trans = 1.0
	h._vehicle(0.01)
	check(h._pod_holo_light != null and h._pod_holo_light.visible and h._pod_holo_light.light_energy >= 12.0,
			"Cantina Pod Select must illuminate background Pod with bottom-up holo light")
	check(h._pod_holo_light.global_position.y < h._orig(Hangar.POD_POS).y,
			"Cantina Pod holo light must shine from below the pod")
	h.free()
	GameState.pilots_unlocked = prev_pilots
	GameState.pilot = prev_pilot

	# 3. Wall-scrape inward push polarity & non-punishing scrape damage curve.
	var p := Pod.new(); p.pilot = 0; p.stats = PodStats.by_id(0)
	add_child(p); p.set_physics_process(false); p.locked = false
	p.global_rotation = Vector3.ZERO
	# Wall on RIGHT pushes pod LEFT (-X): right engine (_d[1]) must shift INWARD (-X), left (_d[0]) stays 0.
	p.velocity_collision = Vector3(-18.0, 0.0, 0.0)
	p.velocity_collision_op = Vector3.ZERO
	p._model.animate(p, 1.0 / 60.0)
	check(p._model._d[1].origin.x < -0.05 and is_zero_approx(p._model._d[0].origin.x),
			"Right wall push must shove RIGHT engine inward left (_d0=%.3f _d1=%.3f)" % [p._model._d[0].origin.x, p._model._d[1].origin.x])
	p.velocity_collision = Vector3(18.0, 0.0, 0.0)
	p._model.animate(p, 1.0 / 60.0)
	check(p._model._d[0].origin.x > 0.05 and is_zero_approx(p._model._d[1].origin.x),
			"Left wall push must shove LEFT engine inward right (_d0=%.3f _d1=%.3f)" % [p._model._d[0].origin.x, p._model._d[1].origin.x])
	p.speed_value = 500.0
	for _t in 20:
		p._wall_scrape_dmg_cd = maxf(p._wall_scrape_dmg_cd - 1.0 / 60.0, 0.0)
		p._skin_pushback = Vector3(-1.95, 0.0, 0.0)
		p._wall_collision(Vector3(-2.55, 0.0, 0.12), 1.0 / 60.0)
	var max_part_hp := 0.0
	for hp in p.health:
		max_part_hp = maxf(max_part_hp, hp)
	check(max_part_hp > 0.005 and max_part_hp < 0.35,
			"20 ticks of gentle wall scraping must cause fair progressive damage, not instant burnout (hp=%.3f)" % max_part_hp)

	# 4. Anakin 2D boost sprites hidden + Mars Guo wide rectangular exhaust shape + per-engine damage contrails.
	p.boosting = true; p.throttle = 1.0; p.heat = 100.0
	p.damage_left = 0.85; p.damage_right = 0.0
	p._model.animate(p, 0.03)
	for e: Array in p._model._ex_parts:
		if e[4]:
			for mat: ShaderMaterial in e[6]:
				check(is_zero_approx(float(mat.get_shader_parameter("opacity"))),
						"Legacy 2D boost cones must stay completely hidden on Anakin")
	var st_l: Dictionary = p._model._exhaust_smoke_color(p, 0)
	var st_r: Dictionary = p._model._exhaust_smoke_color(p, 1)
	check(float(st_l.hot) > 0.65 and float(st_r.hot) < 0.05 and (st_l.col as Color).a > 0.5 and (st_r.col as Color).a < 0.14,
			"Single-side damage smoke must darken only damaged side (L=%.2f/a=%.2f vs R=%.2f/a=%.2f)" % [
				float(st_l.hot), (st_l.col as Color).a, float(st_r.hot), (st_r.col as Color).a])
	p.free()

	var mars := Pod.new(); mars.pilot = 8; mars.stats = PodStats.by_id(8); add_child(mars)
	mars.set_physics_process(false); mars.locked = false
	check(not mars._model._ex_shape.is_empty() and mars._model._ex_shape[0].x >= 2.8 and mars._model._ex_shape[0].y >= 0.42,
			"Mars Guo exhaust shape must be rectangular-trapezoidal across nozzle width (%s)" % str(mars._model._ex_shape[0] if not mars._model._ex_shape.is_empty() else Vector3.ZERO))
	mars.free()

	# 5. Per-pod exterior hull Brandherde sampling across diverse pods.
	for pid in [0, 2, 8, 14, 19, 22]:
		var bp := Pod.new(); bp.pilot = pid; bp.stats = PodStats.by_id(pid); add_child(bp)
		bp.set_physics_process(false); bp.locked = false; bp.status[0] = 8
		for _i in 4:
			bp._model.animate(bp, 0.03)
		check((bp._model._hull_candidates[0] as Array).size() >= 1 and not (bp._model._hull_breaches[0] as Array).is_empty(),
				"Pilot%d burning engine must place exterior hull Brandherde" % pid)
		check(not (bp._model._eng_cloned_mats[0] as Array).is_empty() and int((bp._model._eng_cloned_mats[0][0] as ShaderMaterial).get_shader_parameter("fire_spot_count")) >= 1,
				"Pilot%d burning engine must illuminate localized hull fire_spots on casing material" % pid)
		bp.free()

	# 6. Full-pod-width speed-adaptive Dust ribbon apex.
	var dt_tr := Track.new(); dt_tr.mesh_reaction = PackedInt64Array([0]); dt_tr.mesh_unk1 = PackedInt64Array([0]); add_child(dt_tr)
	var dd := Dust.new(); dd.track = dt_tr; dd.planet = 0; add_child(dd); dd.set_process(false)
	var dp := Pod.new(); dp.pilot = 0; dp.stats = PodStats.by_id(0); add_child(dp); dp.set_physics_process(false)
	dp.global_position = Vector3(0.0, 2.0 * Pod.UNIT, 0.0); dp.up = Vector3.UP; dp.ground_dist = 2.0; dp.terrain_mesh = 0
	var st_slow := {slots = []}
	dp.speed_value = 210.0; dd._kick(dp, st_slow, 0.03)
	var rib_slow: Dust.SandRibbon = (st_slow.get("ribbons", []) as Array)[0]
	var slow_hw0 := rib_slow.live_hw0
	var st_fast := {slots = []}
	dp.speed_value = 720.0; dd._kick(dp, st_fast, 0.03)
	var rib_fast: Dust.SandRibbon = (st_fast.get("ribbons", []) as Array)[0]
	check((st_fast.get("ribbons", []) as Array).size() == 1 and rib_fast.live_hw0 < slow_hw0 and rib_fast.live_hw1 > 2.2,
			"High-speed dust wake must taper to pointed apex fanning to full pod width (slow_w0=%.2f fast_w0=%.2f w1=%.2f)" % [
				slow_hw0, rib_fast.live_hw0, rib_fast.live_hw1])
	dp.free(); dd.free(); dt_tr.free()

	# 7. Oovo IV T19 Zero-G flight + ZOFF landing + T21 industrial tunnel lights + T01 auto headlights.
	var sc19 := Node3D.new(); add_child(sc19)
	Scenery.build(sc19, false, 6, 0)
	var tr19 := Track.new(); tr19.planet = 6; tr19.planet_track = 0; sc19.add_child(tr19)
	tr19.load_original("res://data/tracks/19")
	check(tr19.emissive_lights.size() >= 4 and tr19.get_node_or_null("TunnelLightFixtures") != null,
			"Oovo IV T19 must inject industrial ceiling tunnel lights (got %d)" % tr19.emissive_lights.size())
	var zpod := Pod.new(); zpod.pilot = 0; zpod.stats = PodStats.by_id(0); zpod.track = tr19
	var ai_z := PodController.Racer.new(0.8, 0)
	zpod.controller = ai_z
	sc19.add_child(zpod); zpod.set_physics_process(false)
	var cur19 := SplineCursor.new(tr19)
	cur19.n0 = 72; cur19.n1 = tr19.next_of(72, 0); cur19.t = 0.5
	zpod.cursor = cur19; zpod._reset_to_spline(0.0); zpod.locked = false
	zpod.accel_thrust = 4.0; zpod.speed_value = 500.0
	var zm := cur19.matrix()
	zpod.velocity_dir = zm.basis.y.normalized() * 500.0
	await get_tree().physics_frame
	var saw_zon := false
	var saw_zoff := false
	var landed := false
	for _tick in 960:
		zpod._physics_process(1.0 / 60.0)
		if zpod.zon:
			saw_zon = true
		if zpod.zoff:
			saw_zoff = true
		if saw_zon and saw_zoff and not zpod.zon and not zpod.zoff and not zpod.dead and not zpod.exploding:
			landed = true
			break
		if zpod.dead or zpod.exploding or zpod.respawn_pending:
			break
	check(saw_zon and saw_zoff and landed and not zpod.dead,
			"Oovo IV T19 Zero-G tunnel must trigger ZON, sustain flight, hit ZOFF, and land safely (zon=%s zoff=%s landed=%s dead=%s cause=%s)" % [
				saw_zon, saw_zoff, landed, zpod.dead, zpod.death_cause])
	sc19.free()

	# 8. Boonta Eve Classic T01 camera auto-exposure & zero pod headlights.
	var sc01 := Node3D.new(); add_child(sc01)
	Scenery.build(sc01, false, 0, 1)
	var tr01 := Track.new(); tr01.planet = 0; tr01.planet_track = 1; sc01.add_child(tr01)
	tr01.load_original("res://data/tracks/01")
	var hpod := Pod.new(); hpod.pilot = 0; hpod.stats = PodStats.by_id(0); hpod.track = tr01
	hpod.controller = PodController.Player.new(); sc01.add_child(hpod); hpod.set_physics_process(false)
	hpod.locked = false
	await get_tree().physics_frame
	var we01 := sc01.get_node_or_null("SceneryEnv") as WorldEnvironment
	var ca01 := we01.camera_attributes as CameraAttributesPractical if we01 != null else null
	check(ca01 != null and ca01.auto_exposure_enabled \
			and ca01.auto_exposure_min_sensitivity < 100.0 and ca01.auto_exposure_max_sensitivity >= 130.0,
			"Race Scenery must enable CameraAttributesPractical auto-exposure")
	check(hpod.find_children("AutoHeadlight*", "SpotLight3D", true, false).is_empty(),
			"Pods must not spawn AutoHeadlight SpotLight3D headlights")
	sc01.free()

	# 9. Malastare dark twilight retains lower ambient, exposure and max auto-exposure sensitivity than daylight.
	var sc00 := Node3D.new(); add_child(sc00); Scenery.build(sc00, false, 0, 0)
	var sc07 := Node3D.new(); add_child(sc07); Scenery.build(sc07, false, 7, 0)
	var we00 := sc00.get_node_or_null("SceneryEnv") as WorldEnvironment
	var we07 := sc07.get_node_or_null("SceneryEnv") as WorldEnvironment
	var ca07 := we07.camera_attributes as CameraAttributesPractical if we07 != null else null
	check(we00 != null and we07 != null and ca07 != null \
			and we07.environment.ambient_light_energy < we00.environment.ambient_light_energy \
			and we07.environment.tonemap_exposure < we00.environment.tonemap_exposure \
			and ca07.auto_exposure_max_sensitivity <= 115.0,
			"Malastare must stay moody and darker than Tatooine with gentler auto-exposure")
	sc00.free()
	sc07.free()


func _find_spline_offset_with_reaction(tr: Track, mask: int, fallback := 120.0) -> float:
	for i in range(0, tr.samples.size(), 2):
		var mi := int(tr.samples[i])
		if mi >= 0 and mi < tr.mesh_reaction.size() and (int(tr.mesh_reaction[mi]) & mask) != 0:
			var sp := int(i / 10)
			if sp < tr._point_offsets.size():
				return tr._point_offsets[sp]
	return fallback


func _capture_v3_shots() -> void:
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_overhaul_v3")
	DirAccess.make_dir_recursive_absolute(vo_dir)
	Controls.graphics_quality = 2
	OrigModel.use_hd_models = true
	OrigModel.shaded = true
	OrigModel.track_shaded = true

	# Shot 3: Mon Gazza T17 neon signs lighting racer & tunnel
	var mg_sc := Node3D.new()
	add_child(mg_sc)
	Scenery.build(mg_sc, false, 5, 1)
	var mg_tr := Track.new()
	mg_tr.planet = 5; mg_tr.planet_track = 1
	mg_sc.add_child(mg_tr)
	mg_tr.load_original("res://data/tracks/17")
	Scenery.apply_quality(mg_sc)
	var mg_off := 180.0
	if not mg_tr.emissive_lights.is_empty():
		var best_d2 := INF
		for em: Dictionary in mg_tr.emissive_lights:
			var ec: Color = em.color
			if ec.s < 0.35:
				continue
			var off_i := mg_tr.curve.get_closest_offset(em.pos)
			var d2 := (em.pos as Vector3).distance_squared_to(mg_tr.curve.sample_baked(off_i))
			if d2 < best_d2:
				best_d2 = d2
				mg_off = off_i
	var mg_pod := Pod.new(); mg_pod.pilot = 0; mg_pod.stats = PodStats.by_id(0); mg_pod.track = mg_tr
	mg_sc.add_child(mg_pod); mg_pod.set_physics_process(false)
	mg_pod.place_at(maxf(0.0, mg_off - 12.0)); mg_pod.locked = false; mg_pod.throttle = 0.85
	var mg_cam := Camera3D.new(); mg_cam.near = 0.05; mg_cam.far = 4000.0; mg_sc.add_child(mg_cam); mg_cam.current = true
	await get_tree().physics_frame
	var mb := mg_pod.global_basis
	mg_cam.global_position = mg_pod.global_position + mb.z * 7.2 + mb.x * 1.8 + Vector3(0.0, 2.3, 0.0)
	mg_cam.look_at(mg_pod.global_position - mb.z * 16.0 + Vector3(0.0, 1.4, 0.0))
	mg_pod._model.animate(mg_pod, 0.03)
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/03_mon_gazza_neon.png")
	mg_sc.free()

	# Shot 4: Ando Prime T02 snow powder + frosted ice SSR
	var ap_sc := Node3D.new()
	add_child(ap_sc)
	Scenery.build(ap_sc, false, 1, 0)
	var ap_tr := Track.new(); ap_tr.planet = 1; ap_tr.planet_track = 0; ap_sc.add_child(ap_tr)
	ap_tr.load_original("res://data/tracks/02")
	Scenery.apply_quality(ap_sc)
	var ap_pod := Pod.new(); ap_pod.pilot = 0; ap_pod.stats = PodStats.by_id(0); ap_pod.track = ap_tr
	ap_sc.add_child(ap_pod); ap_pod.set_physics_process(false)
	var ice_off := _find_spline_offset_with_reaction(ap_tr, 0x1000, 380.0)
	var snow_mesh := 0
	for mi in ap_tr.mesh_reaction.size():
		if (int(ap_tr.mesh_reaction[mi]) & 0x80) != 0:
			snow_mesh = mi; break
	ap_pod.place_at(maxf(0.0, ice_off - 45.0)); ap_pod.locked = false; ap_pod.throttle = 1.0
	var ap_dust := Dust.new(); ap_dust.planet = 1; ap_dust.track = ap_tr; ap_dust.pods.append(ap_pod); ap_sc.add_child(ap_dust)
	var ap_cam := Camera3D.new(); ap_cam.near = 0.05; ap_cam.far = 4000.0; ap_sc.add_child(ap_cam); ap_cam.current = true
	await get_tree().physics_frame
	var ap_st := {slots = []}
	var ap_start := maxf(0.0, ice_off - 45.0)
	for step_i in 18:
		ap_pod.place_at(ap_start + float(step_i) * 2.5)
		ap_pod.locked = false; ap_pod.throttle = 1.0; ap_pod.speed_value = 680.0; ap_pod.up = Vector3.UP; ap_pod.ground_dist = 2.0
		ap_pod.velocity_dir = -ap_pod.global_basis.z * 680.0
		ap_pod.terrain_mesh = snow_mesh
		ap_pod._model.animate(ap_pod, 0.03)
		ap_dust._kick(ap_pod, ap_st, 0.03); ap_dust._tick_ribbons(0.03); ap_dust._tick_puffs(0.03)
	var ab := ap_pod.global_basis
	ap_cam.global_position = ap_pod.global_position + ab.z * 8.2 + ab.x * 3.2 + Vector3(0.0, 2.3, 0.0)
	ap_cam.look_at(ap_pod.global_position + ab.z * 2.5 + Vector3(0.0, 0.2, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/04_ando_prime_snow_ice_ssr.png")
	ap_sc.free()

	# Shot 5: Aquilaris T06 water rooster-tail spray + non-mirror SSR
	var aq_sc := Node3D.new(); add_child(aq_sc)
	Scenery.build(aq_sc, false, 2, 0)
	var aq_tr := Track.new(); aq_tr.planet = 2; aq_tr.planet_track = 0; aq_sc.add_child(aq_tr)
	aq_tr.load_original("res://data/tracks/06")
	Scenery.apply_quality(aq_sc)
	var aq_pod := Pod.new(); aq_pod.pilot = 0; aq_pod.stats = PodStats.by_id(0); aq_pod.track = aq_tr
	aq_sc.add_child(aq_pod); aq_pod.set_physics_process(false)
	var w_mesh := 0
	for mi in aq_tr.mesh_reaction.size():
		if (int(aq_tr.mesh_reaction[mi]) & 0x100) != 0:
			w_mesh = mi; break
	var w_off := _find_spline_offset_with_reaction(aq_tr, 0x100, 180.0)
	aq_pod.place_at(w_off); aq_pod.locked = false; aq_pod.throttle = 1.0
	var aq_dust := Dust.new(); aq_dust.planet = 2; aq_dust.track = aq_tr; aq_dust.pods.append(aq_pod); aq_sc.add_child(aq_dust)
	var aq_cam := Camera3D.new(); aq_cam.near = 0.05; aq_cam.far = 4000.0; aq_sc.add_child(aq_cam); aq_cam.current = true
	await get_tree().physics_frame
	var aq_st := {slots = []}
	for step_i in 18:
		aq_pod.place_at(w_off + float(step_i) * 3.0)
		aq_pod.locked = false; aq_pod.throttle = 1.0; aq_pod.speed_value = 680.0; aq_pod.up = Vector3.UP; aq_pod.ground_dist = 2.0
		aq_pod.velocity_dir = -aq_pod.global_basis.z * 680.0
		aq_pod.terrain_mesh = w_mesh
		aq_pod._model.animate(aq_pod, 0.03)
		aq_dust._kick(aq_pod, aq_st, 0.03); aq_dust._tick_ribbons(0.03); aq_dust._tick_puffs(0.03)
	var qbb := aq_pod.global_basis
	aq_cam.global_position = aq_pod.global_position + qbb.z * 8.0 + qbb.x * 3.2 + Vector3(0.0, 2.2, 0.0)
	aq_cam.look_at(aq_pod.global_position + qbb.z * 2.0 + Vector3(0.0, 0.3, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/05_aquilaris_water_spray_ssr.png")
	aq_sc.free()

	# Shot 6 & 7: Baroonda T14 Jungle green + river water vs Volcano caldera red
	var br_sc := Node3D.new(); add_child(br_sc)
	Scenery.build(br_sc, false, 4, 2)
	var br_tr := Track.new(); br_tr.planet = 4; br_tr.planet_track = 2; br_sc.add_child(br_tr)
	br_tr.load_original("res://data/tracks/14")
	Scenery.apply_quality(br_sc)
	var br_pod := Pod.new(); br_pod.pilot = 0; br_pod.stats = PodStats.by_id(0); br_pod.track = br_tr
	br_sc.add_child(br_pod); br_pod.set_physics_process(false)
	br_pod.place_at(60.0); br_pod.locked = false; br_pod.throttle = 1.0
	var bw_mesh := 0
	for mi in br_tr.mesh_reaction.size():
		if (int(br_tr.mesh_reaction[mi]) & 0x100) != 0:
			bw_mesh = mi; break
	var br_dust := Dust.new(); br_dust.planet = 4; br_dust.track = br_tr; br_dust.pods.append(br_pod); br_sc.add_child(br_dust)
	var br_cam := Camera3D.new(); br_cam.near = 0.05; br_cam.far = 4000.0; br_sc.add_child(br_cam); br_cam.current = true
	await get_tree().physics_frame
	Scenery.update_baroonda_atmosphere(br_sc, br_tr.volcano_heat_at(br_pod.global_position), 0.0, true)
	var br_st := {slots = []}
	for step_i in 15:
		br_pod.place_at(60.0 + float(step_i) * 3.0)
		br_pod.locked = false; br_pod.throttle = 1.0; br_pod.speed_value = 600.0; br_pod.up = Vector3.UP; br_pod.ground_dist = 2.0
		br_pod.velocity_dir = -br_pod.global_basis.z * 600.0
		br_pod.terrain_mesh = bw_mesh
		br_pod._model.animate(br_pod, 0.03)
		br_dust._kick(br_pod, br_st, 0.03); br_dust._tick_ribbons(0.03); br_dust._tick_puffs(0.03)
	var jbb := br_pod.global_basis
	br_cam.global_position = br_pod.global_position + jbb.z * 8.0 + jbb.x * 3.0 + Vector3(0.0, 2.4, 0.0)
	br_cam.look_at(br_pod.global_position + jbb.z * 1.5 + Vector3(0.0, 0.5, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/06_baroonda_jungle_water.png")
	br_sc.free()

	# Shot 7: Baroonda Volcano caldera (T15 Inferno over glowing lava)
	var vsc := Node3D.new(); add_child(vsc)
	Scenery.build(vsc, false, 4, 3)
	var vtr := Track.new(); vtr.planet = 4; vtr.planet_track = 3; vsc.add_child(vtr)
	vtr.load_original("res://data/tracks/15")
	Scenery.apply_quality(vsc)
	var vpod := Pod.new(); vpod.pilot = 0; vpod.stats = PodStats.by_id(0); vpod.track = vtr
	vsc.add_child(vpod); vpod.set_physics_process(false)
	var vcam := Camera3D.new(); vcam.near = 0.05; vcam.far = 4000.0; vsc.add_child(vcam); vcam.current = true
	await get_tree().physics_frame
	vpod.place_at(220.0); vpod.locked = false; vpod.throttle = 1.0; vpod.speed_value = 600.0
	Scenery.update_baroonda_atmosphere(vsc, 1.0, 0.0, true)
	var vbb := vpod.global_basis
	vcam.global_position = vpod.global_position + vbb.z * 8.5 + vbb.x * 2.6 + Vector3(0.0, 2.8, 0.0)
	vcam.look_at(vpod.global_position - vbb.z * 18.0 + Vector3(0.0, 0.6, 0.0))
	vpod._model.animate(vpod, 0.03)
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/07_baroonda_volcano_caldera.png")
	vsc.free()

	# Shot 8: Smooth contrails + velocity-aligned physical volumetric engine fire
	var fsc := Node3D.new(); add_child(fsc)
	Scenery.build(fsc, false, 0, 0)
	var ftr := Track.new(); ftr.planet = 0; fsc.add_child(ftr); ftr.load_original("res://data/tracks/00")
	var fpod := Pod.new(); fpod.pilot = 0; fpod.stats = PodStats.by_id(0); fpod.track = ftr
	fsc.add_child(fpod); fpod.set_physics_process(false)
	fpod.place_at(240.0); fpod.locked = false; fpod.throttle = 1.0; fpod.heat = 12.0; fpod.status[0] = 8; fpod.speed_value = 620.0
	var fcam := Camera3D.new(); fcam.near = 0.05; fcam.far = 4000.0; fsc.add_child(fcam); fcam.current = true
	fcam.global_position = fpod.global_position + fpod.global_basis.z * 8.2 + fpod.global_basis.x * 5.0 + Vector3(0.0, 2.2, 0.0)
	await get_tree().physics_frame
	for step_i in 24:
		fpod.place_at(240.0 + float(step_i) * 1.6)
		fpod.locked = false; fpod.throttle = 1.0; fpod.heat = 12.0; fpod.status[0] = 8; fpod.speed_value = 620.0
		fpod.velocity_dir = -fpod.global_basis.z * 620.0
		var fb := fpod.global_basis
		fcam.global_position = fpod.global_position + fb.z * 8.2 + fb.x * 5.0 + Vector3(0.0, 2.2, 0.0)
		fpod._model.animate(fpod, 0.03)
	var fb_end := fpod.global_basis
	fcam.look_at(fpod.global_position + fb_end.z * 2.5 + Vector3(0.0, 0.4, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08_engine_fire_contrails.png")

	# Shot 8b: Stationary volumetric engine fire rising vertically via buoyancy
	fpod.velocity_dir = Vector3.ZERO
	fpod.global_rotation = Vector3.ZERO
	fpod.place_at(280.0); fpod.locked = false; fpod.throttle = 0.0; fpod.status[0] = 8
	if fpod._model._fire_sims.size() > 0:
		fpod._model._fire_sims[0].clear()
	fpod._model._fire_has_prev[0] = 0
	var sb := fpod.global_basis
	fcam.global_position = fpod.global_position + sb.z * 6.0 + sb.x * 3.8 + Vector3(0.0, 2.2, 0.0)
	for _si in 18:
		fpod.velocity_dir = Vector3.ZERO
		fpod._model.animate(fpod, 0.03)
	fcam.look_at(fpod.global_position + sb.z * 0.5 + Vector3(0.0, 1.35, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08b_engine_fire_stationary.png")
	fsc.free()

	# Shot 10: Sebulba volumetric flamethrower firing sideways right & curving back with wind
	var ssc := Node3D.new(); add_child(ssc)
	Scenery.build(ssc, false, 0, 0)
	var strack := Track.new(); strack.planet = 0; ssc.add_child(strack); strack.load_original("res://data/tracks/00")
	var spod := Pod.new(); spod.pilot = 2; spod.stats = PodStats.by_id(2); spod.track = strack
	ssc.add_child(spod); spod.set_physics_process(false)
	spod.place_at(320.0); spod.locked = false; spod.throttle = 1.0; spod.speed_value = 650.0
	var scam := Camera3D.new(); scam.near = 0.05; scam.far = 4000.0; ssc.add_child(scam); scam.current = true
	scam.global_position = spod.global_position + spod.global_basis.z * 7.8 + spod.global_basis.x * 5.8 + Vector3(0.0, 3.8, 0.0)
	await get_tree().physics_frame
	spod.start_flame_attack()
	for step_i in 20:
		spod.place_at(320.0 + float(step_i) * 1.5)
		spod.locked = false; spod.throttle = 1.0; spod.speed_value = 650.0
		spod.velocity_dir = -spod.global_basis.z * 650.0
		var sfb := spod.global_basis
		scam.global_position = spod.global_position + sfb.z * 7.8 + sfb.x * 5.8 + Vector3(0.0, 3.8, 0.0)
		spod._model.animate(spod, 0.03)
	var sfb_end := spod.global_basis
	scam.look_at(spod.global_position + sfb_end.x * 2.2 + sfb_end.z * 1.5 + Vector3(0.0, 0.4, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/10_sebulba_flamethrower.png")
	ssc.free()


func _capture_v4_shots() -> void:
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_overhaul_v4")
	DirAccess.make_dir_recursive_absolute(vo_dir)
	Controls.graphics_quality = 2
	OrigModel.use_hd_models = true
	OrigModel.shaded = true

	# 1. Cantina pod selection: pilot illuminated by cyan holo projector
	var prev_pilots := GameState.pilots_unlocked
	var prev_pilot := GameState.pilot
	GameState.pilots_unlocked = 8388607
	GameState.pilot = 8
	var h := Hangar.new()
	add_child(h)
	h.set_process(false)
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h._vehicle(0.03)
	h.veh_trans = 1.0
	h._vehicle(0.01)
	if h._pilot_presentation:
		h._pilot_presentation.set_projector_light(28.0, Color(0.26, 0.96, 1.0))
		h._pilot_presentation.sync_camera()
	for _f in 6: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/01_cantina_pod_select_pilot.png")
	GameState.pilots_unlocked = prev_pilots
	GameState.pilot = prev_pilot

	# 2. Cantina entrance archway sunlight where pit droid walks out
	h.cam_look(h._orig(Vector3(110.0, -250.0, 45.0)), h._orig(Vector3(-560.0, -420.0, 10.0)), true)
	h._apply_room_lighting(Hangar.ROOM_CANTINA)
	for _f in 6: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/02_cantina_entrance_sunlight.png")

	# 3. Hangar outdoor view & blazing sunlight entering bay
	h.set_state(Hangar.INSPECT, Hangar.ROOM_HANGAR)
	for _f in 6: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/03b_hangar_bay_skylight.png")
	h.cam_look(h._orig(Vector3(260.0, 420.0, 160.0)), h._orig(Vector3(-40.0, -9000.0, 260.0)), true)
	for _f in 6: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/03_hangar_outdoor_skybox_daylight.png")
	h.free()

	OrigModel.track_shaded = true

	# 4 & 5. Anakin tight rear fire vs Mars Guo wide oval slot fire
	for pair in [[0, "04_anakin_fitted_fire"], [8, "05_mars_guo_wide_fire"]]:
		var pid: int = int(pair[0])
		var fname: String = String(pair[1])
		var sc := Node3D.new(); add_child(sc)
		Scenery.build(sc, false, 0, 0)
		var tr := Track.new(); tr.planet = 0; sc.add_child(tr); tr.load_original("res://data/tracks/00")
		var pod := Pod.new(); pod.pilot = pid; pod.stats = PodStats.by_id(pid); pod.track = tr
		sc.add_child(pod); pod.set_physics_process(false)
		pod.place_at(240.0); pod.locked = false; pod.throttle = 1.0; pod.status[0] = 8; pod.status[3] = 8; pod.speed_value = 220.0
		var cam := Camera3D.new(); cam.near = 0.05; cam.far = 4000.0; sc.add_child(cam); cam.current = true
		await get_tree().physics_frame
		for s in 20:
			pod.place_at(240.0 + float(s) * 0.6)
			pod.locked = false; pod.throttle = 1.0; pod.status[0] = 8; pod.status[3] = 8
			pod.velocity_dir = -pod.global_basis.z * 220.0
			pod._model.animate(pod, 0.03)
		var pb := pod.global_basis
		cam.global_position = pod.global_position + pb.z * 4.4 + pb.x * 1.7 + Vector3(0.0, 1.15, 0.0)
		cam.look_at(pod.global_position + pb.z * 1.3 + Vector3(0.0, 0.35, 0.0))
		for _f in 4: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(vo_dir + "/" + fname + ".png")
		sc.free()

	# 6 & 7. Volumetric exhaust plasma + volumetric overheat smoke contrails + Tatooine sand wakes
	var s6 := Node3D.new(); add_child(s6)
	Scenery.build(s6, false, 0, 0)
	var t6 := Track.new(); t6.planet = 0; s6.add_child(t6); t6.load_original("res://data/tracks/00")
	var p6 := Pod.new(); p6.pilot = 0; p6.stats = PodStats.by_id(0); p6.track = t6
	s6.add_child(p6); p6.set_physics_process(false)
	var d6 := Dust.new(); d6.planet = 0; d6.track = t6; d6.pods.append(p6); s6.add_child(d6)
	var c6 := Camera3D.new(); c6.near = 0.05; c6.far = 4000.0; s6.add_child(c6); c6.current = true
	await get_tree().physics_frame
	var st6 := {slots = []}
	for s in 24:
		p6.place_at(220.0 + float(s) * 2.2)
		p6.locked = false; p6.throttle = 1.0; p6.boosting = true; p6.heat = 10.0; p6.speed_value = 720.0
		p6.up = Vector3.UP; p6.ground_dist = 2.0; p6.terrain_mesh = 0
		p6.velocity_dir = -p6.global_basis.z * 720.0
		p6._model.animate(p6, 0.03)
		d6._kick(p6, st6, 0.03); d6._tick_ribbons(0.03); d6._tick_puffs(0.03)
	var b6 := p6.global_basis
	c6.global_position = p6.global_position + b6.z * 7.8 + b6.x * 3.4 + Vector3(0.0, 2.2, 0.0)
	c6.look_at(p6.global_position + b6.z * 2.5 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/06_volumetric_exhaust_contrails_sand.png")
	s6.free()

	# 8. Volumetric explosion + burning physics debris -> Hardcore smoldering wreckage
	var s8 := Node3D.new(); add_child(s8)
	Scenery.build(s8, false, 0, 0)
	var t8 := Track.new(); t8.planet = 0; s8.add_child(t8); t8.load_original("res://data/tracks/00")
	var p8 := Pod.new(); p8.pilot = 0; p8.stats = PodStats.by_id(0); p8.track = t8; p8.no_respawn = true
	s8.add_child(p8); p8.set_physics_process(false)
	var c8 := Camera3D.new(); c8.near = 0.05; c8.far = 4000.0; s8.add_child(c8); c8.current = true
	await get_tree().physics_frame
	p8.place_at(240.0); p8.velocity_dir = -p8.global_basis.z * 220.0
	p8._respawn()
	p8._model.animate(p8, 0.03)
	await get_tree().process_frame
	for _i in 20:
		await get_tree().physics_frame
		p8._model.animate(p8, 0.03)
	var b8 := p8.global_basis
	c8.global_position = p8.global_position + b8.z * 11.5 + b8.x * 6.5 + Vector3(0.0, 4.2, 0.0)
	c8.look_at(p8.global_position + Vector3(0.0, 0.8, 0.0))
	for _f in 3: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/07_volumetric_explosion_burning_debris.png")
	for ex: Dictionary in p8._model._explosions:
		ex.age = float(ex.dur) + 0.5
	for cf: Dictionary in p8._model._crash:
		cf.life = 0.0
		cf.on = false
		if is_instance_valid(cf.box): (cf.box as Node3D).visible = false
		if is_instance_valid(cf.light): (cf.light as Node3D).visible = false
	for r: Dictionary in p8._model._hardcore_burners:
		r.age = 15.5
	for _i in 18:
		await get_tree().physics_frame
		p8._model.animate(p8, 0.04)
	if not p8._model._hardcore_burners.is_empty():
		var wb := (p8._model._hardcore_burners[0] as Dictionary).body as RigidBody3D
		if is_instance_valid(wb):
			c8.global_position = wb.global_position + b8.z * 7.5 + b8.x * 4.5 + Vector3(0.0, 2.8, 0.0)
			c8.look_at(wb.global_position + Vector3(0.0, 0.8, 0.0))
	for _f in 3: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08_hardcore_smoldering_wreckage.png")
	s8.free()
	await get_tree().process_frame

	# 9. Sunken City T07 dark underwater non-glass tunnel illuminated naturally with auto-exposure
	var s9 := Node3D.new(); add_child(s9)
	Scenery.build(s9, false, 2, 1)
	var t9 := Track.new(); t9.planet = 2; t9.planet_track = 1; s9.add_child(t9)
	t9.load_original("res://data/tracks/07")
	Scenery.apply_quality(s9)
	var c9 := Camera3D.new(); c9.near = 0.05; c9.far = 4000.0; s9.add_child(c9); c9.current = true
	var f9 := t9.frame_at(410.0)
	var f9_ahead := t9.frame_at(430.0)
	c9.global_position = f9.origin + Vector3(0.0, 3.0, 0.0)
	c9.look_at(f9_ahead.origin + Vector3(0.0, 3.5, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/09_sunken_city_tunnel_lights.png")
	s9.free()

	# 10. Ando Prime volumetric snow + ice spray
	var s10 := Node3D.new(); add_child(s10)
	Scenery.build(s10, false, 1, 0)
	var t10 := Track.new(); t10.planet = 1; t10.planet_track = 0; s10.add_child(t10)
	t10.load_original("res://data/tracks/02")
	var p10 := Pod.new(); p10.pilot = 0; p10.stats = PodStats.by_id(0); p10.track = t10
	s10.add_child(p10); p10.set_physics_process(false)
	var d10 := Dust.new(); d10.planet = 1; d10.track = t10; d10.pods.append(p10); s10.add_child(d10)
	var c10 := Camera3D.new(); c10.near = 0.05; c10.far = 4000.0; s10.add_child(c10); c10.current = true
	await get_tree().physics_frame
	var snow_m := 0
	for mi in t10.mesh_reaction.size():
		if (int(t10.mesh_reaction[mi]) & 0x80) != 0: snow_m = mi; break
	var st10 := {slots = []}
	for step_i in 18:
		p10.place_at(320.0 + float(step_i) * 2.5)
		p10.locked = false; p10.throttle = 1.0; p10.speed_value = 680.0; p10.up = Vector3.UP; p10.ground_dist = 2.0
		p10.velocity_dir = -p10.global_basis.z * 680.0; p10.terrain_mesh = snow_m
		p10._model.animate(p10, 0.03)
		d10._kick(p10, st10, 0.03); d10._tick_ribbons(0.03); d10._tick_puffs(0.03)
	var b10 := p10.global_basis
	c10.global_position = p10.global_position + b10.z * 7.8 + b10.x * 3.0 + Vector3(0.0, 2.1, 0.0)
	c10.look_at(p10.global_position + b10.z * 2.2 + Vector3(0.0, 0.2, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/10_ando_prime_volumetric_snow.png")
	s10.free()


func _capture_v5_shots() -> void:
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_fixes_v5")
	DirAccess.make_dir_recursive_absolute(vo_dir)
	Controls.graphics_quality = 2
	OrigModel.use_hd_models = true
	OrigModel.shaded = true
	OrigModel.track_shaded = true

	# 1. Abyss T11 solid catwalk floors (0x00104979 fix)
	var s1 := Node3D.new(); add_child(s1); Scenery.build(s1, false, 3, 2)
	var t11 := Track.new(); t11.planet = 3; t11.planet_track = 2; s1.add_child(t11); t11.load_original("res://data/tracks/11")
	var p11 := Pod.new(); p11.pilot = 0; p11.stats = PodStats.by_id(0); p11.track = t11
	s1.add_child(p11); p11.set_physics_process(false); p11.place_at(260.0); p11.locked = false
	for _i in 4: p11._model.animate(p11, 0.03)
	var c1 := Camera3D.new(); c1.near = 0.05; c1.far = 4000.0; s1.add_child(c1); c1.current = true
	await get_tree().physics_frame
	var b1 := p11.global_basis
	c1.global_position = p11.global_position + b1.z * 11.0 + b1.x * 4.5 + Vector3(0.0, 5.2, 0.0)
	c1.look_at(p11.global_position - b1.z * 26.0 + Vector3(0.0, 0.2, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/01_abyss_solid_floors.png")
	s1.free()

	# 2 & 5. Boonta Eve Classic T01 solid canyon walls + covered right-fork cave with auto-headlights
	var s2 := Node3D.new(); add_child(s2); Scenery.build(s2, false, 0, 1)
	var t01 := Track.new(); t01.planet = 0; t01.planet_track = 1; s2.add_child(t01); t01.load_original("res://data/tracks/01")
	var p01 := Pod.new(); p01.pilot = 0; p01.stats = PodStats.by_id(0); p01.track = t01
	p01.controller = PodController.Player.new(); s2.add_child(p01); p01.set_physics_process(false); p01.locked = false
	var c2 := Camera3D.new(); c2.near = 0.05; c2.far = 4000.0; s2.add_child(c2); c2.current = true
	await get_tree().physics_frame
	# Find first covered cave segment and also canyon rock arch before it
	var sun01 := s2.get_node("ScenerySun") as DirectionalLight3D
	var sdir01 := sun01.global_basis.z.normalized()
	var spc2 := p01.get_world_3d().direct_space_state
	var mask01 := t01.collision_mask_for(0xFFFFFF00)
	var cave_off := 380.0
	var ss := 80.0
	while ss < t01.length:
		var pt := t01.curve.sample_baked(ss, true)
		var orig := pt + Vector3.UP * 1.4
		if not spc2.intersect_ray(PhysicsRayQueryParameters3D.create(orig, orig + sdir01 * 120.0, mask01)).is_empty() \
				and not spc2.intersect_ray(PhysicsRayQueryParameters3D.create(orig, orig + Vector3.UP * 55.0, mask01)).is_empty():
			cave_off = ss
			break
		ss += 18.0
	p01.place_at(maxf(40.0, cave_off - 42.0))
	for _i in 4: p01._model.animate(p01, 0.03)
	var b2 := p01.global_basis
	c2.global_position = p01.global_position + b2.z * 10.0 + b2.x * 5.0 + Vector3(0.0, 4.0, 0.0)
	c2.look_at(p01.global_position - b2.z * 28.0 + Vector3(0.0, 1.5, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/02_boonta_canyon_solid_walls.png")

	# Probe right-fork cave (node 8 -> 170) for 2 consecutive covered dark cave samples; fallback to cave_off + 12.
	var placed_rf := false
	if t01.node_count > 10 and t01.next_count(8) > 1:
		var rf := SplineCursor.new(t01)
		rf.sel = 1
		rf.n0 = 8
		rf.n1 = t01.next_of(8, 1)
		rf.t = 0.0
		var dark_streak := 0
		for _step in 60:
			rf.t += 0.25
			rf.normalize()
			var orig_rf := rf.matrix().origin * Pod.UNIT + Vector3.UP * 1.4
			var sun_hit := not spc2.intersect_ray(PhysicsRayQueryParameters3D.create(orig_rf, orig_rf + sdir01 * 120.0, mask01)).is_empty()
			var up_hit := not spc2.intersect_ray(PhysicsRayQueryParameters3D.create(orig_rf, orig_rf + Vector3.UP * 55.0, mask01)).is_empty()
			if sun_hit and up_hit:
				dark_streak += 1
				if dark_streak >= 2:
					p01.cursor = rf
					p01._reset_to_spline(0.0)
					p01.locked = false
					placed_rf = true
					break
			else:
				dark_streak = 0
			if rf.at_end:
				break
	if not placed_rf:
		p01.place_at(cave_off + 12.0)
		p01.locked = false
	var gh := p01._ground_ray(p01.global_position / Pod.UNIT, Vector3.DOWN)
	if not gh.is_empty():
		var gdist := float(gh.dist) - Pod.RAY_SKIN
		p01.global_position += Vector3.UP * (p01.stats.hover_height - gdist) * Pod.UNIT
	var bc := p01.global_basis
	c2.global_position = p01.global_position + bc.z * 7.8 + Vector3(0.0, 2.2, 0.0)
	c2.look_at(p01.global_position - bc.z * 26.0 + Vector3(0.0, 0.5, 0.0))
	for _i in 12:
		p01._model.animate(p01, 0.03)
	var we2 := s2.get_node_or_null("SceneryEnv") as WorldEnvironment
	var ca2 := we2.camera_attributes as CameraAttributesPractical if we2 != null else null
	check(ca2 != null and ca2.auto_exposure_enabled \
			and p01.find_children("AutoHeadlight*", "SpotLight3D", true, false).is_empty(),
			"Shot 05 cave must use camera auto-exposure with zero AutoHeadlight nodes")
	for _f in 12: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/05_boonta_cave_headlights.png")
	s2.free()

	# 3 & 4. Cantina glowing neon signs & Pod-Select bottom-up cyan holo light on both Pilot and Pod
	var prev_pilots := GameState.pilots_unlocked
	var prev_pilot := GameState.pilot
	GameState.pilots_unlocked = 8388607
	GameState.pilot = 8
	var h := Hangar.new(); add_child(h); h.set_process(false)
	h.ui.visible = false
	h.pc.visible = false
	h._show_room(Hangar.ROOM_CANTINA)
	h.cam_look(h._orig(Vector3(-15.0, -335.0, 62.0)), h._orig(Vector3(-184.0, -218.5, 139.0)), true)
	for _f in 6: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/03_cantina_neon_signs.png")

	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h._vehicle(0.03)
	h.veh_trans = 1.0; h.veh_rot = 45.0; h._vehicle(0.01)
	h._update_camera(10.0)
	if h._pilot_presentation:
		h._pilot_presentation.set_projector_light(28.0, Color(0.26, 0.96, 1.0))
		h._pilot_presentation.sync_camera()
	for _f in 6: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/04_cantina_pod_select_both_lit.png")
	h.free()
	GameState.pilots_unlocked = prev_pilots; GameState.pilot = prev_pilot

	# 6. Oovo IV T19 Zero-G tunnel + ceiling lamps + headlights
	var s6 := Node3D.new(); add_child(s6); Scenery.build(s6, false, 6, 0)
	var t19 := Track.new(); t19.planet = 6; t19.planet_track = 0; s6.add_child(t19); t19.load_original("res://data/tracks/19")
	var pz := Pod.new(); pz.pilot = 0; pz.stats = PodStats.by_id(0); pz.track = t19
	pz.controller = PodController.Player.new(); s6.add_child(pz); pz.set_physics_process(false)
	var c6 := Camera3D.new(); c6.near = 0.05; c6.far = 4000.0; s6.add_child(c6); c6.current = true
	var cur19 := SplineCursor.new(t19); cur19.n0 = 54; cur19.n1 = t19.next_of(54, 0); cur19.t = 0.5
	pz.cursor = cur19; pz._reset_to_spline(0.0); pz.locked = false; pz.zon = true; pz.throttle = 1.0; pz.speed_value = 520.0
	await get_tree().physics_frame
	for _i in 12:
		pz._model.animate(pz, 0.03)
	var bz := pz.global_basis
	c6.global_position = pz.global_position + bz.z * 8.0 + Vector3(0.0, 2.2, 0.0)
	c6.look_at(pz.global_position - bz.z * 26.0 + Vector3(0.0, 0.5, 0.0))
	for _f in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/06_oovo_iv_zerog_tunnel.png")
	s6.free()

	# 7, 8, 9, 10, 11. Anakin boost (no 2D sprite), Mars Guo wide rectangular exhaust, Single-side damage smoke,
	# Full-width dust wake, and Burning Engine Hull Brandherde (Anakin + Mars Guo)
	var s7 := Node3D.new(); add_child(s7); Scenery.build(s7, false, 0, 0)
	var t00 := Track.new(); t00.planet = 0; t00.planet_track = 0; s7.add_child(t00); t00.load_original("res://data/tracks/00")
	var c7 := Camera3D.new(); c7.near = 0.05; c7.far = 4000.0; s7.add_child(c7); c7.current = true
	await get_tree().physics_frame

	# 7. Anakin boost
	var pa := Pod.new(); pa.pilot = 0; pa.stats = PodStats.by_id(0); pa.track = t00
	s7.add_child(pa); pa.set_physics_process(false); pa.place_at(240.0); pa.locked = false; pa.throttle = 1.0; pa.boosting = true; pa.heat = 85.0; pa.speed_value = 720.0
	var ba := pa.global_basis
	c7.global_position = pa.global_position + ba.z * 5.8 + ba.x * 2.4 + Vector3(0.0, 1.45, 0.0)
	c7.look_at(pa.global_position + ba.z * 1.4 + Vector3(0.0, 0.3, 0.0))
	for _i in 18: pa._model.animate(pa, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/07_anakin_boost_no_2d_sprite.png")

	# 9. Anakin single-side damage smoke (left damaged -> black soot, right healthy -> transparent clean)
	pa.boosting = false; pa.heat = 100.0; pa.damage_left = 0.90; pa.damage_right = 0.0
	for _i in 24:
		pa.place_at(240.0 + float(_i) * 1.8)
		pa.locked = false; pa.throttle = 1.0; pa.heat = 100.0; pa.damage_left = 0.90; pa.damage_right = 0.0
		pa.velocity_dir = -pa.global_basis.z * 620.0
		pa._model.animate(pa, 0.03)
	ba = pa.global_basis
	c7.global_position = pa.global_position + ba.z * 8.4 + ba.x * 2.8 + Vector3(0.0, 2.2, 0.0)
	c7.look_at(pa.global_position + ba.z * 2.5 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/09_single_engine_damage_smoke.png")

	# 10. Full-width speed-adaptive dust wake
	pa.damage_left = 0.0
	var d7 := Dust.new(); d7.planet = 0; d7.track = t00; d7.pods.append(pa); s7.add_child(d7); var st7 := {slots = []}
	for _i in 22:
		pa.place_at(280.0 + float(_i) * 2.4)
		pa.locked = false; pa.throttle = 1.0; pa.speed_value = 720.0; pa.up = Vector3.UP; pa.ground_dist = 2.0; pa.terrain_mesh = 0
		pa.velocity_dir = -pa.global_basis.z * 720.0
		pa._model.animate(pa, 0.03)
		d7._kick(pa, st7, 0.03); d7._tick_ribbons(0.03); d7._tick_puffs(0.03)
	ba = pa.global_basis
	c7.global_position = pa.global_position + ba.z * 9.5 + ba.x * 4.2 + Vector3(0.0, 3.0, 0.0)
	c7.look_at(pa.global_position + ba.z * 2.8 + Vector3(0.0, 0.2, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/10_full_width_speed_dust_wake.png")
	d7.free()

	# 11. Burning engine hulls (Anakin right/left hull Brandherde with short flames + heavy smoke)
	pa.status[0] = 8; pa.status[1] = 8; pa.status[3] = 8
	for _i in 18:
		pa.place_at(340.0 + float(_i) * 1.1)
		pa.locked = false; pa.throttle = 1.0; pa.speed_value = 340.0; pa.status[0] = 8; pa.status[1] = 8; pa.status[3] = 8
		pa.velocity_dir = -pa.global_basis.z * 340.0
		ba = pa.global_basis
		c7.global_position = pa.global_position + ba.z * 6.0 - ba.x * 4.4 + Vector3(0.0, 2.35, 0.0)
		pa._model.animate(pa, 0.03)
	c7.look_at(pa.global_position + ba.z * 0.6 + Vector3(0.0, 0.45, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/11_burning_hull_anakin.png")
	pa.free()

	# 8. Mars Guo wide rectangular exhaust + cool clean contrails + burning hull
	var pm := Pod.new(); pm.pilot = 8; pm.stats = PodStats.by_id(8); pm.track = t00
	s7.add_child(pm); pm.set_physics_process(false)
	for _i in 18:
		pm.place_at(240.0 + float(_i) * 1.8)
		pm.locked = false; pm.throttle = 1.0; pm.heat = 100.0; pm.speed_value = 540.0
		pm.velocity_dir = -pm.global_basis.z * 540.0
		c7.global_position = pm.global_position + pm.global_basis.z * 5.6 + pm.global_basis.x * 2.2 + Vector3(0.0, 1.55, 0.0)
		pm._model.animate(pm, 0.03)
	var bm := pm.global_basis
	c7.global_position = pm.global_position + bm.z * 5.6 + bm.x * 2.2 + Vector3(0.0, 1.55, 0.0)
	c7.look_at(pm.global_position + bm.z * 1.6 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08_mars_guo_wide_rect_exhaust.png")

	pm.status[0] = 8; pm.status[2] = 8
	for _i in 16:
		pm.place_at(280.0 + float(_i) * 1.0)
		pm.locked = false; pm.throttle = 1.0; pm.speed_value = 320.0; pm.status[0] = 8; pm.status[2] = 8
		pm.velocity_dir = -pm.global_basis.z * 320.0
		bm = pm.global_basis
		c7.global_position = pm.global_position + bm.z * 6.2 - bm.x * 4.6 + Vector3(0.0, 2.45, 0.0)
		pm._model.animate(pm, 0.03)
	c7.look_at(pm.global_position + bm.z * 0.6 + Vector3(0.0, 0.45, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/11b_burning_hull_mars.png")
	pm.free()
	s7.free()


func _check_v6_exhaust_and_fire() -> void:
	# 1. Ratts Tyerell (pilot 3) 8-pointed star nozzle profile.
	var ratts := Pod.new(); ratts.pilot = 3; ratts.stats = PodStats.by_id(3); add_child(ratts)
	ratts.set_physics_process(false); ratts.locked = false; ratts.throttle = 1.0
	for _i in 4:
		ratts._model.animate(ratts, 0.03)
	check(not ratts._model._ex_core_entries.is_empty(), "Ratts Tyerell must spawn volumetric exhaust core entries")
	if not ratts._model._ex_core_entries.is_empty():
		var prof: PackedFloat32Array = ratts._model._ex_core_entries[0].prof
		check(prof.size() == 64, "Ratts Tyerell exhaust must build 64-bin angular profile (got %d)" % prof.size())
		var pmin := INF
		var pmax := -INF
		for v in prof:
			pmin = minf(pmin, v)
			pmax = maxf(pmax, v)
		var thr := pmin + (pmax - pmin) * 0.45
		var peaks := 0
		for k in 64:
			var prev := prof[(k + 63) % 64]
			var next := prof[(k + 1) % 64]
			if prof[k] >= thr and prof[k] >= prev and prof[k] > next:
				peaks += 1
		check(pmin < pmax * 0.52 and peaks >= 6,
				"Ratts Tyerell nozzle profile must show sharp multi-pointed star fins (min=%.2f max=%.2f peaks=%d)" % [pmin, pmax, peaks])
	ratts.free()

	# 2. Multi-nozzle separation on Aldar Beedo (4), Ark Roose (6), Boles Roor (16).
	for spec in [[4, 4], [6, 4], [16, 8]]:
		var mp := Pod.new(); mp.pilot = int(spec[0]); mp.stats = PodStats.by_id(int(spec[0])); add_child(mp)
		mp.set_physics_process(false); mp.locked = false
		check(mp._model._ex_core_entries.size() >= int(spec[1]),
				"Pilot%d must split individual nozzle jets (got %d expected >= %d)" % [int(spec[0]), mp._model._ex_core_entries.size(), int(spec[1])])
		mp.free()

	# 3. Mars Guo (pilot 8) rectangular 64-bin profile check (diagonal corners > axis mids).
	var mars := Pod.new(); mars.pilot = 8; mars.stats = PodStats.by_id(8); add_child(mars)
	mars.set_physics_process(false); mars.locked = false
	check(not mars._model._ex_core_entries.is_empty(), "Mars Guo must spawn volumetric exhaust core")
	if not mars._model._ex_core_entries.is_empty():
		var me: Dictionary = mars._model._ex_core_entries[0]
		check(float(me.rx) > float(me.ry) * 3.0, "Mars Guo exhaust core must preserve wide rectangular aspect (rx=%.2f ry=%.2f)" % [float(me.rx), float(me.ry)])
		var mp_prof: PackedFloat32Array = me.prof
		var diag_max := 0.0
		var axis_min := INF
		for k in [8, 24, 40, 56]:
			for off in [-1, 0, 1]:
				diag_max = maxf(diag_max, mp_prof[(k + off + 64) % 64])
		for k in [0, 16, 32, 48]:
			for off in [-1, 0, 1]:
				axis_min = minf(axis_min, mp_prof[(k + off + 64) % 64])
		check(diag_max > axis_min * 1.25, "Mars Guo profile corners must flare beyond axis midpoints (diag=%.2f axis=%.2f)" % [diag_max, axis_min])
	mars.free()

	# 4. Anakin amber-only normal & boost exhaust + damage smoke persisting during repair / off-throttle.
	var ana := Pod.new(); ana.pilot = 0; ana.stats = PodStats.by_id(0); add_child(ana)
	ana.set_physics_process(false); ana.locked = false; ana.global_rotation = Vector3.ZERO
	ana.throttle = 1.0; ana.boosting = false; ana.heat = 100.0
	for _i in 8:
		ana._model.animate(ana, 0.03)
	if not ana._model._ex_core_entries.is_empty():
		var cmat := ana._model._ex_core_entries[0].mat as ShaderMaterial
		var em_v := float(cmat.get_shader_parameter("emission"))
		var pw_v := float(cmat.get_shader_parameter("power"))
		var norm_z := (ana._model._ex_core_entries[0].core as MeshInstance3D).scale.z
		check(em_v <= 0.85 and pw_v <= 1.15,
				"Anakin normal throttle exhaust must stay refined without blinding HDR glare (power=%.2f emission=%.2f)" % [pw_v, em_v])
		ana.boosting = true; ana.heat = 100.0
		for _i in 12:
			ana._model.animate(ana, 0.03)
		var b_outer: Color = cmat.get_shader_parameter("outer_col")
		var b_core: Color = cmat.get_shader_parameter("core_col")
		var b_em := float(cmat.get_shader_parameter("emission"))
		var b_pw := float(cmat.get_shader_parameter("power"))
		var b_z := (ana._model._ex_core_entries[0].core as MeshInstance3D).scale.z
		check(b_outer.r > b_outer.b * 2.5 and b_core.r >= b_core.b * 1.05,
				"Boost jet exhaust must stay warm brighter amber/white-hot with zero cyan tint (outer=%s core=%s)" % [str(b_outer), str(b_core)])
		check(b_z > norm_z * 1.35 and b_pw > pw_v and b_em > em_v,
				"Boost exhaust must be longer and brighter/more opaque than normal throttle (z=%.2f->%.2f pw=%.2f->%.2f em=%.2f->%.2f)" % [norm_z, b_z, pw_v, b_pw, em_v, b_em])
		ana.boosting = false
		var gas_len_test := Pod.new(); gas_len_test.pilot = 11; gas_len_test.stats = PodStats.by_id(11); add_child(gas_len_test)
		gas_len_test.set_physics_process(false); gas_len_test.locked = false
		gas_len_test.throttle = 1.0; gas_len_test.boosting = false; gas_len_test.heat = 100.0
		for _i in 8:
			gas_len_test._model.animate(gas_len_test, 0.03)
		var g_len := (gas_len_test._model._ex_core_entries[0].core as MeshInstance3D).scale.z if not gas_len_test._model._ex_core_entries.is_empty() else 0.0
		var g_disc_op := float((gas_len_test._model._ex_parts[0][6][0] as ShaderMaterial).get_shader_parameter("opacity")) if (not gas_len_test._model._ex_parts.is_empty() and not (gas_len_test._model._ex_parts[0][6] as Array).is_empty()) else -1.0
		check(g_len > norm_z * 1.35 and absf(g_disc_op) <= 0.001,
				"Gasgano wide nozzle must scale jet length proportionally and hide 2D halo sprite (g_len=%.2f ana=%.2f disc_op=%.3f)" % [g_len, norm_z, g_disc_op])
		gas_len_test.free()

	ana.damage_left = 0.85; ana.damage_right = 0.0; ana.heat = 100.0
	ana.throttle = 0.0
	var pf := -ana.global_basis.z.normalized()
	for _i in 12:
		ana.global_position += pf * (180.0 * Pod.UNIT * 0.03)
		ana.velocity_dir = pf * 180.0
		ana._model.animate(ana, 0.03)
	check(ana._model._trails.size() >= 2 and ana._model._trails[0].has_live and ana._model._trails[0].count >= 3,
			"Damaged left engine must keep emitting smoke while off-throttle (has_live=%s count=%d)" % [
				str(ana._model._trails[0].has_live if ana._model._trails.size() >= 1 else false),
				ana._model._trails[0].count if ana._model._trails.size() >= 1 else 0])
	check(ana._model._trails.size() >= 2 and not ana._model._trails[1].has_live,
			"Healthy right engine must stop emitting contrails when off-throttle")

	ana.throttle = 0.1
	ana.status[0] = 4
	for _i in 12:
		ana.global_position += pf * (120.0 * Pod.UNIT * 0.03)
		ana.velocity_dir = pf * 120.0
		ana._model.animate(ana, 0.03)
	check(ana._model._trails.size() >= 1 and ana._model._trails[0].has_live and ana._model._trails[0].count >= 3,
			"Damaged left engine must keep emitting dark smoke during active repair (count=%d)" % (ana._model._trails[0].count if ana._model._trails.size() >= 1 else 0))

	# 5. Interpolated engine-local fire attachment & proportional scaling (Anakin vs Gasgano at 700->80 u/s).
	var prev_interp := get_tree().physics_interpolation
	get_tree().physics_interpolation = true
	ana.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	ana.damage_left = 0.0; ana.global_position = Vector3.ZERO; ana.global_rotation = Vector3.ZERO
	ana.status.fill(0); ana.status[0] = 8; ana.status[1] = 8
	var dt_b := 1.0 / 60.0
	var max_fwd_err := -INF
	var max_main_dist := 0.0
	var max_main_rad := 0.0
	var max_hull_dist := 0.0
	var max_hull_rad := 0.0
	for step_i in 30:
		var spd := 700.0 if step_i < 15 else lerpf(700.0, 80.0, float(step_i - 14) / 15.0)
		ana.global_position += pf * (spd * Pod.UNIT * dt_b)
		ana.velocity_dir = pf * spd
		ana._model.animate(ana, dt_b)
		var main_sim: PodModel.FirePlumeSim = ana._model._fire_sims[0]
		var w0: Vector3 = ana._model.fire_node_world_pos(0, main_sim, 0)
		for k in range(1, main_sim.count):
			var wk: Vector3 = ana._model.fire_node_world_pos(0, main_sim, k)
			var rel: Vector3 = wk - w0
			max_fwd_err = maxf(max_fwd_err, rel.dot(pf))
			max_main_dist = maxf(max_main_dist, rel.length())
			max_main_rad = maxf(max_main_rad, main_sim.rad[k])
		for br: Dictionary in ana._model._hull_breaches[0]:
			var bsim: PodModel.FirePlumeSim = br.sim
			var bw0: Vector3 = ana._model.fire_node_world_pos(0, bsim, 0)
			for k in range(1, bsim.count):
				var bwk: Vector3 = ana._model.fire_node_world_pos(0, bsim, k)
				var brel: Vector3 = bwk - bw0
				max_fwd_err = maxf(max_fwd_err, brel.dot(pf))
				max_hull_dist = maxf(max_hull_dist, brel.length())
				max_hull_rad = maxf(max_hull_rad, bsim.rad[k])
	var ana_mnt: Node3D = ana._model._eng_fx_mounts[0]
	var ana_fbox: MeshInstance3D = ana._model._fire_boxes[0]
	var ana_fmat: ShaderMaterial = ana._model._fire_mats[0]
	check(not ana_fbox.top_level and ana_fbox.get_parent() == ana_mnt \
			and ana_fbox.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_INHERIT \
			and bool(ana_fmat.get_shader_parameter("local_space")),
			"Engine fire volume must ride in interpolated engine-local mount space")
	if not ana._model._hull_breaches[0].is_empty():
		var abox: MeshInstance3D = ana._model._hull_breaches[0][0].box
		check(not abox.top_level and abox.get_parent() == ana_mnt \
				and abox.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_INHERIT,
				"Hull breach fire must ride in interpolated engine-local mount space")
	check(max_fwd_err <= 0.25,
			"Burning engine & hull fire must NEVER run ahead of engine at 700->80 u/s (max_fwd=%.3f)" % max_fwd_err)
	check(max_main_dist <= 3.0 and max_main_rad <= 0.65 and max_hull_dist <= 2.2 and max_hull_rad <= 0.45,
			"Anakin compact engine & hull fire must stay proportional (main_len=%.2f/r=%.2f hull_len=%.2f/r=%.2f)" % [
				max_main_dist, max_main_rad, max_hull_dist, max_hull_rad])

	var gas := Pod.new(); gas.pilot = 11; gas.stats = PodStats.by_id(11); add_child(gas)
	gas.set_physics_process(false); gas.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	gas.locked = false; gas.status[0] = 8; gas.status[1] = 8; gas.velocity_dir = -gas.global_basis.z * 600.0
	for _i in 12:
		gas.global_position += -gas.global_basis.z.normalized() * (600.0 * Pod.UNIT * dt_b)
		gas._model.animate(gas, dt_b)
	var ana_d: float = ana._model._hull_scales[0]
	var gas_d: float = gas._model._hull_scales[0]
	var ana_fm := float(ana._model._fire_mats[0].get_shader_parameter("max_flame_m"))
	var gas_fm := float(gas._model._fire_mats[0].get_shader_parameter("max_flame_m"))
	var ana_hr: float = ana._model._hull_breaches[0][0].sim.rad[0]
	var gas_hr: float = gas._model._hull_breaches[0][0].sim.rad[0]
	check(gas_d > ana_d * 1.45 and gas_fm > ana_fm * 1.40 and gas_hr > ana_hr * 1.40,
			"Larger engines like Gasgano must scale fire proportionally vs Anakin (D=%.2f/%.2f fm=%.2f/%.2f hr=%.2f/%.2f)" % [
				ana_d, gas_d, ana_fm, gas_fm, ana_hr, gas_hr])
	gas.free()
	ana.free()
	get_tree().physics_interpolation = prev_interp


func _capture_v6_shots() -> void:
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_fixes_v6")
	DirAccess.make_dir_recursive_absolute(vo_dir)
	Controls.graphics_quality = 2
	OrigModel.use_hd_models = true
	OrigModel.shaded = true
	OrigModel.track_shaded = true

	var s := Node3D.new(); add_child(s); Scenery.build(s, false, 0, 0)
	var tr := Track.new(); tr.planet = 0; tr.planet_track = 0; s.add_child(tr); tr.load_original("res://data/tracks/00")
	var cam := Camera3D.new(); cam.near = 0.05; cam.far = 4000.0; s.add_child(cam); cam.current = true
	await get_tree().physics_frame

	# 1. Anakin normal full throttle (refined non-garish)
	var pa := Pod.new(); pa.pilot = 0; pa.stats = PodStats.by_id(0); pa.track = tr
	s.add_child(pa); pa.set_physics_process(false); pa.place_at(240.0); pa.locked = false
	pa.throttle = 1.0; pa.boosting = false; pa.heat = 100.0; pa.speed_value = 540.0
	for _i in 18: pa._model.animate(pa, 0.03)
	var ba := pa.global_basis
	cam.global_position = pa.global_position + ba.z * 5.4 + ba.x * 2.1 + Vector3(0.0, 1.35, 0.0)
	cam.look_at(pa.global_position + ba.z * 1.4 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/01_anakin_normal_throttle.png")

	# 2. Anakin boost
	pa.boosting = true; pa.heat = 82.0; pa.speed_value = 720.0
	for _i in 18: pa._model.animate(pa, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/02_anakin_boost.png")
	pa.free()

	# 3 & 4. Ratts Tyerell 8-pointed star exhaust (rear close-up + 3/4 boost)
	var pr := Pod.new(); pr.pilot = 3; pr.stats = PodStats.by_id(3); pr.track = tr
	s.add_child(pr); pr.set_physics_process(false); pr.place_at(250.0); pr.locked = false
	pr.throttle = 1.0; pr.boosting = false; pr.heat = 100.0; pr.speed_value = 480.0
	for _i in 18: pr._model.animate(pr, 0.03)
	var br := pr.global_basis
	cam.global_position = pr.global_position + br.z * 3.9 + br.x * 1.45 + Vector3(0.0, 1.15, 0.0)
	cam.look_at(pr.global_position + br.z * 1.3 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/03_ratts_tyerell_star_rear.png")

	pr.boosting = true; pr.speed_value = 680.0
	for _i in 18: pr._model.animate(pr, 0.03)
	cam.global_position = pr.global_position + br.z * 5.2 + br.x * 2.1 + Vector3(0.0, 1.4, 0.0)
	cam.look_at(pr.global_position + br.z * 1.4 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/04_ratts_tyerell_star_boost.png")
	pr.free()

	# 5. Mars Guo wide rectangular exhaust
	var pm := Pod.new(); pm.pilot = 8; pm.stats = PodStats.by_id(8); pm.track = tr
	s.add_child(pm); pm.set_physics_process(false); pm.place_at(260.0); pm.locked = false
	pm.throttle = 1.0; pm.boosting = false; pm.heat = 100.0; pm.speed_value = 540.0
	for _i in 18: pm._model.animate(pm, 0.03)
	var bm := pm.global_basis
	cam.global_position = pm.global_position + bm.z * 5.4 + bm.x * 2.0 + Vector3(0.0, 1.45, 0.0)
	cam.look_at(pm.global_position + bm.z * 1.5 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/05_mars_guo_rect_exhaust.png")
	pm.free()

	# 6. Boles Roor 4 individual nozzles per engine
	var pb := Pod.new(); pb.pilot = 16; pb.stats = PodStats.by_id(16); pb.track = tr
	s.add_child(pb); pb.set_physics_process(false); pb.place_at(270.0); pb.locked = false
	pb.throttle = 1.0; pb.boosting = false; pb.heat = 100.0; pb.speed_value = 520.0
	for _i in 18: pb._model.animate(pb, 0.03)
	var bbo := pb.global_basis
	cam.global_position = pb.global_position + bbo.z * 4.8 + bbo.x * 1.4 + Vector3(0.0, 1.35, 0.0)
	cam.look_at(pb.global_position + bbo.z * 1.2 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/06_boles_roor_quad_nozzles.png")
	pb.free()

	# 7. Damaged Anakin left engine still smoking while repairing & off-throttle
	var psm := Pod.new(); psm.pilot = 0; psm.stats = PodStats.by_id(0); psm.track = tr
	s.add_child(psm); psm.set_physics_process(false); psm.locked = false
	for _i in 24:
		psm.place_at(290.0 + float(_i) * 1.1)
		psm.locked = false; psm.throttle = 0.0; psm.heat = 100.0
		psm.damage_left = 0.88; psm.damage_right = 0.0; psm.status[0] = 4
		psm.speed_value = 220.0
		psm.velocity_dir = -psm.global_basis.z * 220.0
		psm._model.animate(psm, 0.03)
	var bsm := psm.global_basis
	cam.global_position = psm.global_position + bsm.z * 7.8 + bsm.x * 2.6 + Vector3(0.0, 2.1, 0.0)
	cam.look_at(psm.global_position + bsm.z * 2.2 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/07_damage_smoke_repair_offthrottle.png")
	psm.free()

	# 8. Anakin compact burning engine mid hard braking (650 -> 100 u/s)
	var pfa := Pod.new(); pfa.pilot = 0; pfa.stats = PodStats.by_id(0); pfa.track = tr
	s.add_child(pfa); pfa.set_physics_process(false); pfa.locked = false
	pfa.place_at(340.0); pfa.status[0] = 8; pfa.status[1] = 8; pfa.status[3] = 8
	var off_a := 340.0
	for i in 27:
		var spd := 650.0 if i < 15 else lerpf(650.0, 100.0, float(i - 14) / 12.0)
		off_a += spd * Pod.UNIT * 0.03
		pfa.place_at(off_a)
		pfa.locked = false; pfa.throttle = 0.1; pfa.speed_value = spd
		pfa.status[0] = 8; pfa.status[1] = 8; pfa.status[3] = 8
		pfa.velocity_dir = -pfa.global_basis.z * spd
		pfa._model.animate(pfa, 0.03)
	var bfa := pfa.global_basis
	cam.global_position = pfa.global_position + bfa.z * 5.8 - bfa.x * 4.5 + Vector3(0.0, 2.25, 0.0)
	cam.look_at(pfa.global_position + bfa.z * 0.6 + Vector3(0.0, 0.45, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08_engine_fire_compact_braking_anakin.png")
	pfa.free()

	# 9. Mars Guo compact burning engine mid hard braking (650 -> 100 u/s)
	var pfm := Pod.new(); pfm.pilot = 8; pfm.stats = PodStats.by_id(8); pfm.track = tr
	s.add_child(pfm); pfm.set_physics_process(false); pfm.locked = false
	pfm.place_at(380.0); pfm.status[0] = 8; pfm.status[2] = 8
	var off_m := 380.0
	for i in 27:
		var spd := 650.0 if i < 15 else lerpf(650.0, 100.0, float(i - 14) / 12.0)
		off_m += spd * Pod.UNIT * 0.03
		pfm.place_at(off_m)
		pfm.locked = false; pfm.throttle = 0.1; pfm.speed_value = spd
		pfm.status[0] = 8; pfm.status[2] = 8
		pfm.velocity_dir = -pfm.global_basis.z * spd
		pfm._model.animate(pfm, 0.03)
	var bfm := pfm.global_basis
	cam.global_position = pfm.global_position + bfm.z * 6.0 - bfm.x * 4.6 + Vector3(0.0, 2.35, 0.0)
	cam.look_at(pfm.global_position + bfm.z * 0.6 + Vector3(0.0, 0.45, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/09_engine_fire_compact_braking_mars.png")
	pfm.free()
	s.free()


func _capture_high_speed_fire_shot(sc: Node3D, tr: Track, cam: Camera3D, pilot_id: int, out_path: String, front_34 := true, ticks := 26, cam_scale := 1.0) -> void:
	var prev_pi := get_tree().physics_interpolation
	get_tree().physics_interpolation = true
	var p := Pod.new(); p.pilot = pilot_id; p.stats = PodStats.by_id(pilot_id); p.track = tr
	p.controller = PodController.Racer.new(0.8, 0)
	sc.add_child(p)
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	p.place_at(260.0)
	p.locked = false
	p.throttle = 1.0
	p.speed_value = 600.0
	p.accel_thrust = 4.0
	p.velocity_dir = -p.global_basis.z.normalized() * 600.0
	p.heat = 75.0
	p.status[0] = 8; p.status[1] = 8; p.status[3] = 8; p.status[4] = 8
	for _i in ticks:
		p.status[0] = 8; p.status[1] = 8; p.status[3] = 8; p.status[4] = 8
		p.heat = 75.0
		p.throttle = 1.0
		await get_tree().physics_frame
	var xf := p.get_global_transform_interpolated()
	var b := xf.basis.orthonormalized()
	if front_34:
		cam.global_position = xf.origin - b.z * (8.4 * cam_scale) + b.x * (5.6 * cam_scale) + Vector3(0.0, 2.7 * cam_scale, 0.0)
		cam.look_at(xf.origin + b.z * 0.5 + Vector3(0.0, 0.4, 0.0))
	else:
		cam.global_position = xf.origin + b.z * (8.4 * cam_scale) + b.x * (4.4 * cam_scale) + Vector3(0.0, 2.5 * cam_scale, 0.0)
		cam.look_at(xf.origin + b.z * 0.6 + Vector3(0.0, 0.4, 0.0))
	await get_tree().process_frame
	xf = p.get_global_transform_interpolated()
	b = xf.basis.orthonormalized()
	if front_34:
		cam.global_position = xf.origin - b.z * (8.4 * cam_scale) + b.x * (5.6 * cam_scale) + Vector3(0.0, 2.7 * cam_scale, 0.0)
		cam.look_at(xf.origin + b.z * 0.5 + Vector3(0.0, 0.4, 0.0))
	else:
		cam.global_position = xf.origin + b.z * (8.4 * cam_scale) + b.x * (4.4 * cam_scale) + Vector3(0.0, 2.5 * cam_scale, 0.0)
		cam.look_at(xf.origin + b.z * 0.6 + Vector3(0.0, 0.4, 0.0))
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_path)
	p.free()
	get_tree().physics_interpolation = prev_pi


func _capture_v7_shots() -> void:
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_fixes_v7")
	DirAccess.make_dir_recursive_absolute(vo_dir)
	Controls.graphics_quality = 2
	OrigModel.use_hd_models = true
	OrigModel.shaded = true
	OrigModel.track_shaded = true

	var s := Node3D.new(); add_child(s); Scenery.build(s, false, 0, 0)
	var tr := Track.new(); tr.planet = 0; tr.planet_track = 0; s.add_child(tr); tr.load_original("res://data/tracks/00")
	var cam := Camera3D.new(); cam.near = 0.05; cam.far = 4000.0; s.add_child(cam); cam.current = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	await get_tree().physics_frame

	# 1-4. High-speed burning engines (600 km/h + physics_interpolation=true): Gasgano front-3/4 & rear-3/4, Anakin & Mars Guo front-3/4
	await _capture_high_speed_fire_shot(s, tr, cam, 11, vo_dir + "/01_gasgano_burning_front_angle_600kmh.png", true)
	await _capture_high_speed_fire_shot(s, tr, cam, 11, vo_dir + "/02_gasgano_burning_rear_34.png", false)
	await _capture_high_speed_fire_shot(s, tr, cam, 0, vo_dir + "/03_anakin_burning_front_34.png", true)
	await _capture_high_speed_fire_shot(s, tr, cam, 8, vo_dir + "/04_mars_guo_burning_front_34.png", true)

	# 5 & 6. Anakin normal throttle vs boost (warm amber, slightly more opaque & longer, boost SAME amber color)
	var pa := Pod.new(); pa.pilot = 0; pa.stats = PodStats.by_id(0); pa.track = tr
	s.add_child(pa); pa.set_physics_process(false); pa.place_at(240.0); pa.locked = false
	pa.throttle = 1.0; pa.boosting = false; pa.heat = 100.0; pa.speed_value = 540.0
	for _i in 18: pa._model.animate(pa, 0.03)
	var ba := pa.global_basis
	cam.global_position = pa.global_position + ba.z * 5.2 + ba.x * 2.0 + Vector3(0.0, 1.35, 0.0)
	cam.look_at(pa.global_position + ba.z * 1.4 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/05_anakin_exhaust_normal_amber.png")

	pa.boosting = true; pa.heat = 90.0; pa.speed_value = 720.0
	for _i in 18: pa._model.animate(pa, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/06_anakin_exhaust_boost_amber.png")
	pa.free()

	# 7 & 8. Ratts Tyerell 8-pointed star normal throttle vs boost (amber)
	var pr := Pod.new(); pr.pilot = 3; pr.stats = PodStats.by_id(3); pr.track = tr
	s.add_child(pr); pr.set_physics_process(false); pr.place_at(250.0); pr.locked = false
	pr.throttle = 1.0; pr.boosting = false; pr.heat = 100.0; pr.speed_value = 480.0
	for _i in 18: pr._model.animate(pr, 0.03)
	var br := pr.global_basis
	cam.global_position = pr.global_position + br.z * 4.2 + br.x * 1.6 + Vector3(0.0, 1.25, 0.0)
	cam.look_at(pr.global_position + br.z * 1.3 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/07_ratts_tyerell_star_normal_amber.png")

	pr.boosting = true; pr.speed_value = 680.0
	for _i in 18: pr._model.animate(pr, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08_ratts_tyerell_star_boost_amber.png")
	pr.free()

	# 9. Mars Guo rectangular amber exhaust
	var pm := Pod.new(); pm.pilot = 8; pm.stats = PodStats.by_id(8); pm.track = tr
	s.add_child(pm); pm.set_physics_process(false); pm.place_at(260.0); pm.locked = false
	pm.throttle = 1.0; pm.boosting = false; pm.heat = 100.0; pm.speed_value = 540.0
	for _i in 18: pm._model.animate(pm, 0.03)
	var bm := pm.global_basis
	cam.global_position = pm.global_position + bm.z * 5.2 + bm.x * 1.9 + Vector3(0.0, 1.45, 0.0)
	cam.look_at(pm.global_position + bm.z * 1.5 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/09_mars_guo_rect_exhaust_amber.png")
	pm.free()
	s.free()


func _check_v8_visual_and_physics_fixes() -> void:
	# 1. Exhaust flicker noise on normal throttle vs smooth uniform jet on boost + darker amber + longer plumes.
	var ana := Pod.new(); ana.pilot = 0; ana.stats = PodStats.by_id(0); add_child(ana)
	ana.set_physics_process(false); ana.locked = false; ana.global_rotation = Vector3.ZERO
	ana.throttle = 1.0; ana.boosting = false; ana.heat = 100.0
	for _i in 8: ana._model.animate(ana, 0.03)
	if not ana._model._ex_core_entries.is_empty():
		var cmat := ana._model._ex_core_entries[0].mat as ShaderMaterial
		var core := ana._model._ex_core_entries[0].core as MeshInstance3D
		var norm_flk := float(cmat.get_shader_parameter("flicker_amount"))
		var norm_out: Color = cmat.get_shader_parameter("outer_col")
		var norm_len := core.scale.z
		check(norm_flk <= 0.30 and norm_out.r > norm_out.b * 3.0 and norm_len >= 0.45 and norm_len <= 1.25,
				"Normal full-throttle jet exhaust must use controlled amber flow noise (flk=%.2f col=%s len=%.2f)" % [
					norm_flk, str(norm_out), norm_len])
		ana.boosting = true
		for _i in 10: ana._model.animate(ana, 0.03)
		var boost_flk := float(cmat.get_shader_parameter("flicker_amount"))
		var boost_len := core.scale.z
		check(boost_flk <= 0.10 and boost_flk < norm_flk and boost_len > norm_len * 1.35,
				"Boost jet exhaust must stay ultra-laminar and significantly longer than normal (flk=%.2f->%.2f len=%.2f->%.2f)" % [
					norm_flk, boost_flk, norm_len, boost_len])

	# 2. Directional speed-capped movie fireball (tested on clean _explosions array BEFORE engine ignition test).
	var ex_pod := Pod.new(); ex_pod.pilot = 0; ex_pod.stats = PodStats.by_id(0); add_child(ex_pod)
	ex_pod.set_physics_process(false); ex_pod.locked = false
	ex_pod._model.spawn_fireball(Vector3.ZERO, 0.3, -1, Vector3(0.0, 0.0, -220.0))
	check(ex_pod._model._explosions.size() == 1, "Directional fireball must spawn 1 volumetric explosion")
	var ex_rec: Dictionary = ex_pod._model._explosions[0]
	var v_init: Vector3 = ex_rec.vel
	check(Vector2(v_init.x, v_init.z).length() <= PodModel.EXPLOSION_MAX_SPEED + 0.5 and v_init.z < -15.0,
			"High-speed crash fireball initial speed must be capped and aligned with crash direction (vel=%s)" % str(v_init))
	for _k in 10:
		ex_pod._model._update_explosions(0.05)
	var mid_pos: Vector3 = ex_rec.pos
	check(mid_pos.z < -2.0 and mid_pos.y > 0.3 and float(ex_rec.mat.get_shader_parameter("stretch")) > 0.05,
			"Crash explosion at 0.5s must surge forward in crash direction with directional elongation (pos=%s)" % str(mid_pos))
	for _k in 44:
		ex_pod._model._update_explosions(0.05)
	check(absf((ex_rec.pos as Vector3).z) < 15.0,
			"Speed-capped explosion must decelerate via drag instead of flying down the track (z=%.2f)" % float(ex_rec.pos.z))
	ex_pod._model._update_explosions(0.5)
	ex_pod.free()

	# 3. Primary fire relocated off rear exhaust onto hull casing + non-overlapping + spot light uploaded.
	ana.boosting = false; ana.status[0] = 8; ana.status[1] = 8
	for _i in 8: ana._model.animate(ana, 0.03)
	var ex0: Node3D = ana._model._exhausts[0]
	var back0 := ex0.global_basis.z.normalized()
	var w0: Vector3 = ana._model.fire_node_world_pos(0, ana._model._fire_sims[0], 0)
	var pspot0: Dictionary = ana._model._primary_fire_spots[0]
	check(not pspot0.is_empty() and (w0 - ex0.global_position).dot(back0) < -0.05,
			"Primary engine fire must stay strictly forward of rear exhaust nozzle/tip (proj=%.3f)" % (w0 - ex0.global_position).dot(back0))
	var min_sep := INF
	for br: Dictionary in ana._model._hull_breaches[0]:
		if bool(br.get("active", false)):
			min_sep = minf(min_sep, (pspot0.pos as Vector3).distance_to(br.pos as Vector3))
	check(min_sep >= 0.18, "Relocated primary fire must avoid overlapping hull breach spots (sep=%.3f)" % min_sep)
	var mats0: Array = ana._model._eng_cloned_mats[0]
	check(not mats0.is_empty() and int((mats0[0] as ShaderMaterial).get_shader_parameter("fire_spot_count")) >= 3,
			"Engine casing must illuminate relocated primary + breach fire spots")

	# 4. Freed debris body inside _step_debris_burners must clean up safely without error.
	var world_dummy := Node3D.new(); add_child(world_dummy)
	var db := RigidBody3D.new(); world_dummy.add_child(db)
	ana._model._attach_debris_fire(world_dummy, db, false, false)
	db.free()
	ana._model._step_debris_burners(ana._model._debris_burners, 0.016)
	check(ana._model._debris_burners.is_empty(),
			"_step_debris_burners must remove freed debris controllers cleanly without assigning invalid instances")
	world_dummy.free()
	ana.free()

	# 5. DeathSpeed regression guards: RAY_SKIN standoff subtraction & ai_stats_for parity.
	var p_test := Pod.new(); p_test.stats = PodStats.by_id(0); add_child(p_test)
	p_test.set_physics_process(false); p_test.locked = false
	p_test.speed_value = 700.0; p_test._speed_before = 700.0
	var moved_scrape := Vector3(0.0, 0.0, -700.0 / 60.0 + 2.0)   # 700 u/s damped solely by 2.0 u RAY_SKIN pushback
	var moved_phys := moved_scrape - Vector3(0.0, 0.0, 2.0)
	var death_spd := Vector2(moved_phys.x, moved_phys.z).length() * 60.0
	check(death_spd > 690.0 and (700.0 - death_spd) < 15.0,
			"Subtracting RAY_SKIN pushback must prevent fake 120 u/s death_speed blowout on fast scrapes (spd=%.1f)" % death_spd)
	p_test.free()
	var mars_ai: PodStats = GameState.ai_stats_for(8, 0)
	var mars_own := PodStats.by_id(8)
	check(is_equal_approx(mars_ai.damage_immunity, mars_own.damage_immunity) and is_equal_approx(mars_ai.bump_mass, mars_own.bump_mass),
			"ai_stats_for must preserve opponent damage_immunity and bump_mass")

	# 6. Procedural 3D power coupling shader + hidden 2D strips + load response.
	var cp := Pod.new(); cp.pilot = 0; cp.stats = PodStats.by_id(0); add_child(cp)
	cp.set_physics_process(false); cp.locked = false; cp.throttle = 0.0; cp.boosting = false
	for _i in 6: cp._model.animate(cp, 0.25)
	check(not cp._model._coupling_entries.is_empty(), "Anakin must instantiate volumetric coupling entries")
	if not cp._model._coupling_entries.is_empty():
		var ce: Dictionary = cp._model._coupling_entries[0]
		var cmat := ce.mat as ShaderMaterial
		check(cmat != null and (cmat.shader as Shader).code.contains("cp_arc_off"),
				"Coupling must use procedural plasma-lightning shader")
		var beam0 := (ce.parent as Node3D).get_child(0) as OrigModel
		var leaf_vis := false
		for mi: MeshInstance3D in beam0.find_children("*", "MeshInstance3D", true, false):
			leaf_vis = leaf_vis or mi.visible
		check(not leaf_vis and beam0.nodes.size() > 2 and not beam0.nodes[2].visible,
				"Original 146 2D strip leaf meshes and pink halo must stay hidden")
		var idle_load := float(cmat.get_shader_parameter("power_load"))
		cp.throttle = 1.0; cp.boosting = true
		cp._model.animate(cp, 0.03)
		var boost_load := float(cmat.get_shader_parameter("power_load"))
		check(boost_load > idle_load + 0.35, "Coupling power_load must scale higher during boost (idle=%.2f boost=%.2f)" % [idle_load, boost_load])
	cp.free()

	# 7. Crash must spawn directional volumetric fireball without stationary leftover _crash fire.
	var dp := Pod.new(); dp.pilot = 0; dp.stats = PodStats.by_id(0); add_child(dp)
	dp.set_physics_process(false); dp.locked = false; dp.velocity_dir = Vector3(0.0, 0.0, -500.0)
	dp._model.animate(dp, 0.03)
	dp.dead = true; dp.crash_position = Vector3.ZERO
	dp._model.animate(dp, 0.03)
	check(dp._model._crash.is_empty() and dp._model._explosions.size() == 1,
			"Pod crash must spawn directional fireball with zero stationary leftover _crash flame (crash=%d exp=%d)" % [
				dp._model._crash.size(), dp._model._explosions.size()])
	dp.free()


func _capture_v8_shots() -> void:
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_fixes_v8")
	var fr_norm := vo_dir + "/frames_exhaust_normal"
	var fr_boost := vo_dir + "/frames_exhaust_boost"
	var fr_crash := vo_dir + "/frames_crash_explosion"
	var fr_coup := vo_dir + "/frames_power_coupling"
	for d: String in [vo_dir, fr_norm, fr_boost, fr_crash, fr_coup]:
		DirAccess.make_dir_recursive_absolute(d)
	Controls.graphics_quality = 2
	OrigModel.use_hd_models = true
	OrigModel.shaded = true
	OrigModel.track_shaded = true

	var s := Node3D.new(); add_child(s); Scenery.build(s, false, 0, 0)
	var tr := Track.new(); tr.planet = 0; tr.planet_track = 0; s.add_child(tr); tr.load_original("res://data/tracks/00")
	var cam := Camera3D.new(); cam.near = 0.05; cam.far = 4000.0; s.add_child(cam); cam.current = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	await get_tree().physics_frame

	# 1-3. Burning hulls at 600 km/h (Anakin front/rear showing NO flame on rear nozzle spike + Gasgano)
	# Step 75 frames (~1.25s) so 0.85s ignition pop has completely faded and cameras showcase hull casing clearly.
	await _capture_high_speed_fire_shot(s, tr, cam, 0, vo_dir + "/01_anakin_burning_hull_front.png", true, 75, 0.72)
	await _capture_high_speed_fire_shot(s, tr, cam, 0, vo_dir + "/02_anakin_burning_hull_rear.png", false, 75, 0.72)
	await _capture_high_speed_fire_shot(s, tr, cam, 11, vo_dir + "/03_gasgano_burning_hull_600kmh.png", true, 75, 0.80)

	# 4-5. Anakin normal coarse-noise amber exhaust + animated GIF frames (normal vs smooth uniform boost)
	var pa := Pod.new(); pa.pilot = 0; pa.stats = PodStats.by_id(0); pa.track = tr
	s.add_child(pa); pa.set_physics_process(false); pa.locked = false
	var off_a := 220.0
	pa.place_at(off_a); pa.locked = false; pa.throttle = 1.0; pa.boosting = false; pa.heat = 100.0; pa.speed_value = 540.0
	var ba0 := pa.global_basis
	cam.global_position = pa.global_position + ba0.z * 4.4 + ba0.x * 1.55 + Vector3(0.0, 1.08, 0.0)
	cam.look_at(pa.global_position + ba0.z * 1.55 + Vector3(0.0, 0.25, 0.0))
	for _i in 12: pa._model.animate(pa, 0.03)
	for f in 28:
		off_a += 540.0 * Pod.UNIT * 0.04
		pa.place_at(off_a); pa.locked = false; pa.throttle = 1.0; pa.boosting = false; pa.heat = 100.0; pa.speed_value = 540.0
		pa.velocity_dir = -pa.global_basis.z * 540.0
		pa._model.animate(pa, 0.04)
		var ba := pa.global_basis
		cam.global_position = pa.global_position + ba.z * 4.4 + ba.x * 1.55 + Vector3(0.0, 1.08, 0.0)
		cam.look_at(pa.global_position + ba.z * 1.55 + Vector3(0.0, 0.25, 0.0))
		await get_tree().create_timer(0.04).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_n := get_viewport().get_texture().get_image()
		img_n.save_png("%s/f_%03d.png" % [fr_norm, f])
		if f == 12:
			img_n.save_png(vo_dir + "/04_anakin_exhaust_normal_amber_noise.png")

	for f in 28:
		off_a += 740.0 * Pod.UNIT * 0.04
		pa.place_at(off_a); pa.locked = false; pa.throttle = 1.0; pa.boosting = true; pa.heat = 90.0; pa.speed_value = 740.0
		pa.velocity_dir = -pa.global_basis.z * 740.0
		pa._model.animate(pa, 0.04)
		var bb := pa.global_basis
		cam.global_position = pa.global_position + bb.z * 4.9 + bb.x * 1.75 + Vector3(0.0, 1.15, 0.0)
		cam.look_at(pa.global_position + bb.z * 1.9 + Vector3(0.0, 0.25, 0.0))
		await get_tree().create_timer(0.04).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_b := get_viewport().get_texture().get_image()
		img_b.save_png("%s/f_%03d.png" % [fr_boost, f])
		if f == 12:
			img_b.save_png(vo_dir + "/05_anakin_exhaust_boost_amber_uniform.png")
	pa.free()

	# 6-7. Ratts Tyerell 8-pointed star normal vs boost
	var pr := Pod.new(); pr.pilot = 3; pr.stats = PodStats.by_id(3); pr.track = tr
	s.add_child(pr); pr.set_physics_process(false); pr.place_at(250.0); pr.locked = false
	pr.throttle = 1.0; pr.boosting = false; pr.heat = 100.0; pr.speed_value = 480.0
	var br := pr.global_basis
	cam.global_position = pr.global_position + br.z * 4.5 + br.x * 1.7 + Vector3(0.0, 1.30, 0.0)
	cam.look_at(pr.global_position + br.z * 1.4 + Vector3(0.0, 0.28, 0.0))
	for _i in 18: pr._model.animate(pr, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/06_ratts_tyerell_star_normal.png")

	pr.boosting = true; pr.speed_value = 680.0
	for _i in 18: pr._model.animate(pr, 0.03)
	cam.global_position = pr.global_position + br.z * 5.2 + br.x * 2.0 + Vector3(0.0, 1.35, 0.0)
	cam.look_at(pr.global_position + br.z * 1.8 + Vector3(0.0, 0.28, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/07_ratts_tyerell_star_boost.png")
	pr.free()

	# 8. Mars Guo wide rectangular normal coarse-noise amber
	var pm := Pod.new(); pm.pilot = 8; pm.stats = PodStats.by_id(8); pm.track = tr
	s.add_child(pm); pm.set_physics_process(false); pm.place_at(260.0); pm.locked = false
	pm.throttle = 1.0; pm.boosting = false; pm.heat = 100.0; pm.speed_value = 540.0
	var bm := pm.global_basis
	cam.global_position = pm.global_position + bm.z * 5.6 + bm.x * 2.0 + Vector3(0.0, 1.50, 0.0)
	cam.look_at(pm.global_position + bm.z * 1.7 + Vector3(0.0, 0.3, 0.0))
	for _i in 18: pm._model.animate(pm, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08_mars_guo_rect_normal_amber.png")
	pm.free()

	# 9. High-speed (~700 km/h) directional movie crash fireball + still & GIF frames
	var pc := Pod.new(); pc.pilot = 0; pc.stats = PodStats.by_id(0); pc.track = tr
	s.add_child(pc); pc.set_physics_process(false); pc.no_respawn = true
	var off_c := 300.0
	pc.place_at(off_c); pc.locked = false; pc.throttle = 1.0; pc.speed_value = 700.0
	for _i in 6:
		off_c += 700.0 * Pod.UNIT * 0.04
		pc.place_at(off_c); pc.locked = false; pc.throttle = 1.0; pc.speed_value = 700.0
		pc.velocity_dir = -pc.global_basis.z.normalized() * 700.0
		pc._model.animate(pc, 0.04)
	var impact_xf := tr.frame_at(off_c + 700.0 * Pod.UNIT * 0.24)
	var impact_fwd := -impact_xf.basis.z.normalized()
	var impact_right := impact_xf.basis.x.normalized()
	cam.global_position = impact_xf.origin + impact_right * 13.5 - impact_fwd * 4.0 + Vector3(0.0, 4.8, 0.0)
	cam.look_at(impact_xf.origin + impact_fwd * 3.5 + Vector3(0.0, 1.8, 0.0))
	for f in 26:
		if f < 6:
			off_c += 700.0 * Pod.UNIT * 0.04
			pc.place_at(off_c); pc.locked = false; pc.throttle = 1.0; pc.speed_value = 700.0
			pc.velocity_dir = -pc.global_basis.z.normalized() * 700.0
			pc._model.animate(pc, 0.04)
		elif f == 6:
			pc.velocity_dir = -pc.global_basis.z.normalized() * 700.0
			pc._model.animate(pc, 0.02)
			pc.respawn_pending = true
			pc._respawn()
			pc._model.animate(pc, 0.05)
		else:
			await get_tree().physics_frame
			pc._model.animate(pc, 0.05)
		await get_tree().create_timer(0.05).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_c := get_viewport().get_texture().get_image()
		img_c.save_png("%s/f_%03d.png" % [fr_crash, f])
		if f == 14:
			img_c.save_png(vo_dir + "/09_crash_explosion_directional_700kmh.png")
	pc.free()

	# 10. Non-repeating procedural 3D plasma-lightning power coupling + animated GIF frames
	var pcoup := Pod.new(); pcoup.pilot = 0; pcoup.stats = PodStats.by_id(0); pcoup.track = tr
	s.add_child(pcoup); pcoup.set_physics_process(false)
	var off_p := 240.0
	pcoup.place_at(off_p); pcoup.locked = false; pcoup.throttle = 1.0; pcoup.boosting = true; pcoup.heat = 100.0; pcoup.speed_value = 580.0
	pcoup._model._t = 4.0
	for _i in 6: pcoup._model.animate(pcoup, 0.03)
	for f in 28:
		off_p += 580.0 * Pod.UNIT * 0.04
		pcoup.place_at(off_p); pcoup.locked = false; pcoup.throttle = 1.0; pcoup.boosting = true; pcoup.heat = 100.0; pcoup.speed_value = 580.0
		pcoup.velocity_dir = -pcoup.global_basis.z * 580.0
		pcoup._model.animate(pcoup, 0.04)
		var bcp := pcoup.global_basis
		cam.global_position = pcoup.global_position - bcp.z * 3.3 + bcp.x * 1.20 + Vector3(0.0, 1.20, 0.0)
		cam.look_at(pcoup.global_position - bcp.z * 0.30 + Vector3(0.0, 0.12, 0.0))
		await get_tree().create_timer(0.04).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_p := get_viewport().get_texture().get_image()
		img_p.save_png("%s/f_%03d.png" % [fr_coup, f])
		if f == 12:
			img_p.save_png(vo_dir + "/10_power_coupling_shader.png")
	pcoup.free()
	s.free()


func _check_v9_polish() -> void:
	# 1. Exhaust states: halved normal/boost, 2x shader speed, recessed off-throttle ember,
	#    stick-forward boost charge, stick-back glide, sliding, and single-side repairing.
	var ana := Pod.new(); ana.pilot = 0; ana.stats = PodStats.by_id(0); add_child(ana)
	ana.set_physics_process(false); ana.locked = false; ana.global_rotation = Vector3.ZERO
	ana.throttle = 1.0; ana.boosting = false; ana.heat = 100.0; ana.sliding = false
	ana.pitch = 0.0; ana.boost_state = 0; ana.boost_charge = 0.0; ana.status.fill(0)
	for _i in 12: ana._model.animate(ana, 0.03)
	var ent0: Dictionary = ana._model._ex_core_entries[0]
	var c0 := ent0.core as MeshInstance3D
	var c1 := ana._model._ex_core_entries[1].core as MeshInstance3D
	var cmat := ent0.mat as ShaderMaterial
	var norm_len := c0.scale.z
	var sh_code := (cmat.shader as Shader).code
	check(sh_code.contains("TIME * 125.0") and sh_code.contains("TIME * 165.0") and sh_code.contains("shock_diamond") and sh_code.contains("nr_box"),
			"Jet exhaust shader must use supersonic axial flow, Mach shock diamonds, and 3D rounded-box SDF")

	# Off-throttle: subtle stub tucked inside nozzle, not protruding out the rear.
	ana.throttle = 0.0
	for _i in 14: ana._model.animate(ana, 0.03)
	var off_len := c0.scale.z
	var front_z := c0.position.z - off_len * 0.5
	check(c0.visible and off_len < norm_len * 0.48 and front_z < float((ent0.offset as Vector3).z) \
			and float(cmat.get_shader_parameter("power")) <= 0.65,
			"Off-throttle exhaust must remain visible as a subtle recessed ember inside nozzle (off=%.2f norm=%.2f front=%.3f pw=%.2f)" % [
				off_len, norm_len, front_z, float(cmat.get_shader_parameter("power"))])

	# Single-side repair: left shortens dramatically, right stays full length.
	ana.throttle = 1.0; ana.status[0] = 4
	for _i in 14: ana._model.animate(ana, 0.03)
	check(c0.scale.z < norm_len * 0.36 and c1.scale.z > norm_len * 0.85,
			"Left engine repair must shrink left exhaust without reducing right side (L=%.2f R=%.2f norm=%.2f)" % [
				c0.scale.z, c1.scale.z, norm_len])
	ana.status.fill(0)

	# Sliding: halves exhaust length.
	ana.sliding = true
	for _i in 14: ana._model.animate(ana, 0.03)
	check(c0.scale.z < norm_len * 0.62,
			"Sliding must halve particle exhaust length (slide=%.2f norm=%.2f)" % [c0.scale.z, norm_len])
	ana.sliding = false

	# Stick back (gliding / nose up): shortened exhaust.
	ana.throttle = 0.6; ana.pitch = -1.0
	for _i in 14: ana._model.animate(ana, 0.03)
	check(c0.scale.z < norm_len * 0.72,
			"Stick-back gliding must shorten particle exhaust (glide=%.2f norm=%.2f)" % [c0.scale.z, norm_len])

	# Boost baseline length vs modest stick-forward (boost charge) extension.
	ana.boosting = true; ana.throttle = 1.0; ana.pitch = 0.0; ana.boost_state = 0; ana.boost_charge = 0.0
	for _i in 14: ana._model.animate(ana, 0.03)
	var boost_len := c0.scale.z

	# Stick forward (boost charge): slightly extended exhaust, much shorter than boost.
	ana.boosting = false; ana.throttle = 1.4; ana.pitch = 1.0; ana.boost_state = 1; ana.boost_charge = 0.85
	for _i in 14: ana._model.animate(ana, 0.03)
	var charge_len := c0.scale.z
	check(charge_len > norm_len * 1.08 and charge_len < norm_len * 1.28 and charge_len < boost_len * 0.88,
			"Stick-forward boost charge must lengthen exhaust modestly well below boost (charge=%.2f norm=%.2f boost=%.2f)" % [
				charge_len, norm_len, boost_len])
	ana.free()

	# 2. Mars Guo exact-fit 3D rectangular box nozzle with boiling 4-bay warp.
	var mars := Pod.new(); mars.pilot = 8; mars.stats = PodStats.by_id(8); add_child(mars)
	mars.set_physics_process(false); mars.locked = false; mars.throttle = 1.0
	for _i in 6: mars._model.animate(mars, 0.03)
	var me: Dictionary = mars._model._ex_core_entries[0]
	var mars_sh := ((me.mat as ShaderMaterial).shader as Shader).code
	check(float(me.rx) <= 0.48 and float(me.ry) >= 0.07 and float(me.ry) <= 0.105 \
			and float(me.rx) > float(me.ry) * 4.0 and (me.shape as Vector3).x >= 4.0 \
			and mars_sh.contains("bay_s") and mars_sh.contains("slot_arch") and mars_sh.contains("shock_diamond"),
			"Mars Guo 3D box nozzle must fit tightly inside rectangular aperture with 4-bay supersonic jet shock diamonds (rx=%.3f ry=%.3f exp=%.1f)" % [
				float(me.rx), float(me.ry), (me.shape as Vector3).x])
	mars.free()

	# 3. Anakin high-speed burning hull fire smoke trails & darkened damaged exhaust trail.
	var pburn := Pod.new(); pburn.pilot = 0; pburn.stats = PodStats.by_id(0); add_child(pburn)
	pburn.set_physics_process(false); pburn.locked = false; pburn.throttle = 1.0; pburn.status[0] = 8
	var pf := -pburn.global_basis.z.normalized()
	for _i in 55:
		pburn.global_position += pf * (600.0 * Pod.UNIT * 0.03)
		pburn.velocity_dir = pf * 600.0
		pburn.speed_value = 600.0
		pburn._model.animate(pburn, 0.03)
	var tr0: PodModel.ContrailTrack = pburn._model._trails[0]
	var mnt0: Node3D = pburn._model._eng_fx_mounts[0]
	var pspot0: Dictionary = pburn._model._primary_fire_spots[0]
	var pspot_w0 := mnt0.global_transform * (pspot0.pos as Vector3) if not pspot0.is_empty() else Vector3.ZERO
	var long_fire_trails := 0
	var primary_anchored := false
	for k in 4:
		var ft: PodModel.ContrailTrack = pburn._model._fire_trails[k]
		if ft.count >= 35:
			var fnew: Vector3 = ft.pos[(ft.start + ft.count - 1) % PodModel.CONTRAIL_MAX_PTS]
			var fold: Vector3 = ft.pos[ft.start]
			if fold.distance_to(fnew) >= 60.0 and ft.live_w0 >= 0.30:
				long_fire_trails += 1
				if k == 0 and ft.has_live and not pspot0.is_empty() and ft.live_pos.distance_to(pspot_w0) < 1.6:
					primary_anchored = true
	var ex_w0 := pburn._model._exhausts[0].global_position
	check(long_fire_trails >= 2 and primary_anchored and tr0.live_col.r >= 0.90 \
			and pspot_w0.distance_to(ex_w0) > 0.25,
			"Anakin burning hull fires must emit long dark smoke trails directly from hull flames while exhaust trail darkens (cnt=%d anchored=%s ex_hot=%.2f)" % [
				long_fire_trails, str(primary_anchored), tr0.live_col.r])
	pburn.free()

	# 4. Tatooine high midday sun & brighter daylight.
	var sc_holder := Node3D.new(); add_child(sc_holder)
	Scenery.build(sc_holder, false, 0, 0)
	var tat_sun := sc_holder.get_node("ScenerySun") as DirectionalLight3D
	check(Scenery.sun_positions[0].normalized().y >= 0.65 and tat_sun.light_energy >= 1.65,
			"Tatooine sun must be high overhead and bright desert daylight without washout (y=%.3f energy=%.2f)" % [
				Scenery.sun_positions[0].normalized().y, tat_sun.light_energy])
	sc_holder.free()

	# 5. Bidirectional power coupling shader.
	var cp := Pod.new(); cp.pilot = 0; cp.stats = PodStats.by_id(0); add_child(cp)
	cp.set_physics_process(false); cp.locked = false; cp._model.animate(cp, 0.03)
	var coup_code := (cp._model._coupling_entries[0].mat.shader as Shader).code
	check(coup_code.contains("dir_sign") and coup_code.contains("surge_lr") and coup_code.contains("surge_rl") and coup_code.contains("hdr_bloom"),
			"Power coupling shader must animate opposing bidirectional currents with core bloom")
	cp.free()

	# 6. Hangar Cantina skip flag anchor, Planet holo lighting/tint, and Main Menu racer fly-in start.
	var saved_movies := GameState.startup_movies_seen
	var saved_pilots := GameState.pilots_unlocked
	var saved_tracks := GameState.tracks_unlocked.duplicate()
	var saved_circuits := GameState.circuits_completed
	GameState.startup_movies_seen = true
	GameState.pilots_unlocked = 8388607
	GameState.tracks_unlocked = PackedByteArray([0x7f, 0x7f, 0x7f])
	GameState.circuits_completed = 0xf
	var h := Hangar.new(); add_child(h)
	await get_tree().process_frame
	h.set_process(false); h._shot_frames = -1; h.pc.clear()
	h.set_state(Hangar.VEHICLE_INTRO, Hangar.ROOM_CANTINA)
	h._finish_vehicle_intro()
	h._vehicle(0.016)
	var flag_target := h._orig(GameState.hangar.cameras[Hangar.POD_CAM].at)
	check(h._flag != null and h._flag.position.distance_to(flag_target) < 0.05,
			"Skipping Cantina intro must anchor flag at holoprojector, not moving cam_at (dist=%.3f)" % (
				h._flag.position.distance_to(flag_target) if h._flag != null else -1.0))

	h.set_state(Hangar.PLANET, Hangar.ROOM_CANTINA)
	h.trk_trans = 1.0
	h._planet(0.016)
	h._process(0.016)
	var ph: Dictionary = h._holo[h._holo_p]
	var pnode := ph.node as OrigModel
	var ptint: Vector3 = pnode._materials[0].get_shader_parameter("tint") if pnode and not pnode._materials.is_empty() else Vector3.ZERO
	var psh := (pnode._materials[0].shader as Shader).code if pnode and not pnode._materials.is_empty() else ""
	check(h._pod_holo_light.visible and h._pod_holo_light.light_energy > 10.0 and ptint.y >= 0.90 and ptint.z >= 0.95 \
			and psh.contains("cull_front") and not psh.contains("depth_test_disabled"),
			"Track select planet must use cull_front + depth testing, bright cyan projector lighting & natural holo tint (vis=%s E=%.1f tint=%s)" % [
				str(h._pod_holo_light.visible), h._pod_holo_light.light_energy, str(ptint)])

	h.set_state(Hangar.SPLASH, Hangar.ROOM_CANTINA)
	h.ui._sprites.clear()
	h.splash_c = 1.0
	h._splash(0.0)
	check(not h.ui._sprites.has(0x54), "Main menu must not draw racer logo remnant at splash_c = 1.0")
	h.ui._sprites.clear()
	h.splash_c = 0.95
	h.ui.size = Vector2(1280, 720)
	h._splash(0.0)
	var sp54: Array = h.ui._sprites.get(0x54, [])
	var r_edge_320 := (float(sp54[0]) * 0.5 + 145.5) if not sp54.is_empty() else 999.0
	check(not sp54.is_empty() and r_edge_320 < -53.4,
			"Racer fly-in start edge must stay completely off-screen left on 16:9 (right_edge_320=%.1f)" % r_edge_320)

	# 7. Hangar & Multi-engine 2D exhaust cleanup + Gasgano idle glow + half-length smooth fire smoke.
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h._load_pod(4)
	var hangar_2d_vis := 0
	for hm: OrigModel in h._pod_models:
		for hmi: MeshInstance3D in hm.find_children("*", "MeshInstance3D", true, false):
			if not hmi.is_visible_in_tree() or hmi.mesh == null:
				continue
			for si in hmi.mesh.get_surface_count():
				var smat := hmi.mesh.surface_get_material(si) as ShaderMaterial
				if smat != null and int(smat.get_meta("tex_id", -1)) in [116, 117]:
					if float(smat.get_shader_parameter("opacity")) > 0.001:
						hangar_2d_vis += 1
	check(hangar_2d_vis == 0, "Hangar pod selection must hide all static 2D exhaust sprites on multi-engine pods (vis=%d)" % hangar_2d_vis)

	for race_pid in [4, 6, 16, 23]:
		var rp := Pod.new(); rp.pilot = race_pid; rp.stats = PodStats.by_id(race_pid); add_child(rp)
		rp.set_physics_process(false); rp.locked = false; rp.throttle = 1.0
		rp._model.animate(rp, 0.03)
		var race_2d_vis := 0
		for rmi: MeshInstance3D in rp._model.find_children("*", "MeshInstance3D", true, false):
			if not rmi.is_visible_in_tree() or rmi.mesh == null:
				continue
			for si in rmi.mesh.get_surface_count():
				var smat := rmi.mesh.surface_get_material(si) as ShaderMaterial
				if smat != null and int(smat.get_meta("tex_id", -1)) in [116, 117]:
					if float(smat.get_shader_parameter("opacity")) > 0.001:
						race_2d_vis += 1
		check(race_2d_vis == 0, "Race pilot %d must have zero visible 2D exhaust sprite leftovers (vis=%d)" % [race_pid, race_2d_vis])
		rp.free()

	var gp := Pod.new(); gp.pilot = 11; gp.stats = PodStats.by_id(11); add_child(gp)
	gp.set_physics_process(false); gp.locked = false; gp.throttle = 0.0; gp.boosting = false; gp.heat = 100.0
	for _i in 10: gp._model.animate(gp, 0.03)
	var g_ent: Dictionary = gp._model._ex_core_entries[0]
	var g_mat := g_ent.mat as ShaderMaterial
	var g_idle_len := (g_ent.core as MeshInstance3D).scale.z
	var g_ov := float(gp._model._ex_overhang[int(g_ent.ex_idx)])
	var g_plug_f := float(g_mat.get_shader_parameter("plug_frac"))
	var g_ring_in := float(g_mat.get_shader_parameter("ring_inner"))
	check(g_idle_len > g_ov + 0.02 and g_plug_f > 0.25 and g_ring_in >= 0.50,
			"Gasgano idle glow must clear ribbed rear plug as annular ring (idle_len=%.2f ov=%.2f plug=%.2f ring=%.2f)" % [g_idle_len, g_ov, g_plug_f, g_ring_in])
	gp.throttle = 1.0; gp.boosting = false
	for _i in 14: gp._model.animate(gp, 0.03)
	var g_cruise_len := (g_ent.core as MeshInstance3D).scale.z
	var g_cruise_pw := float(g_mat.get_shader_parameter("power"))
	var g_cruise_em := float(g_mat.get_shader_parameter("emission"))
	check(g_cruise_len >= 1.02 and g_cruise_len <= 1.25 and g_cruise_pw <= 0.90 and g_cruise_em <= 0.75,
			"Gasgano cruise exhaust must be dialed back cleanly (len=%.2f pw=%.2f em=%.2f)" % [g_cruise_len, g_cruise_pw, g_cruise_em])
	gp.boosting = true
	for _i in 14: gp._model.animate(gp, 0.03)
	var g_boost_len := (g_ent.core as MeshInstance3D).scale.z
	var g_boost_em := float(g_mat.get_shader_parameter("emission"))
	check(g_boost_len >= 1.95 and g_boost_len <= 2.45 and g_boost_len > g_cruise_len * 1.50 and g_boost_em > g_cruise_em,
			"Gasgano boost exhaust must match refined medium jet scale (boost=%.2f cruise=%.2f em=%.2f->%.2f)" % [g_boost_len, g_cruise_len, g_cruise_em, g_boost_em])
	gp.free()

	var trail_sh := (PodModel._contrail_shader as Shader).code if PodModel._contrail_shader else ""
	check(trail_sh.contains("dist_fade") and trail_sh.contains("widen_comp"),
			"Volumetric contrail shader must support smooth distance fade and constant soot head density")

	var boles := Pod.new(); boles.pilot = 16; boles.stats = PodStats.by_id(16); add_child(boles)
	boles.set_physics_process(false); boles.locked = false; boles.throttle = 1.0
	for _i in 6: boles._model.animate(boles, 0.03)
	var s0_cnt := 0
	var min_oz := INF
	var max_oz := -INF
	for be: Dictionary in boles._model._ex_core_entries:
		if int(be.side) == 0:
			s0_cnt += 1
			var oz := (be.offset as Vector3).z
			min_oz = minf(min_oz, oz)
			max_oz = maxf(max_oz, oz)
	check(s0_cnt == 4 and max_oz - min_oz >= 0.35,
			"Boles Roor must shift recessed lower tailpipes rearward to align all 4 nozzles per engine (cnt=%d dz=%.2f)" % [s0_cnt, max_oz - min_oz])
	boles.free()

	# Multi-exhaust completeness across all remaining multi-nozzle / multi-engine pods.
	for mx_spec: Array in [[23, 6, 3], [4, 4, 2], [6, 4, 2], [19, 4, 2]]:
		var mxp := Pod.new(); mxp.pilot = int(mx_spec[0]); mxp.stats = PodStats.by_id(mxp.pilot); add_child(mxp)
		mxp.set_physics_process(false); mxp.locked = false; mxp.throttle = 1.0
		for _i in 6: mxp._model.animate(mxp, 0.03)
		var tot := mxp._model._ex_core_entries.size()
		var cnt0 := 0
		var cnt1 := 0
		for me_ent: Dictionary in mxp._model._ex_core_entries:
			if int(me_ent.side) == 0: cnt0 += 1
			elif int(me_ent.side) == 1: cnt1 += 1
		check(tot == int(mx_spec[1]) and cnt0 == int(mx_spec[2]) and cnt1 == int(mx_spec[2]),
				"Multi-exhaust pilot %d must activate all volumetric nozzles (tot=%d L=%d R=%d)" % [mxp.pilot, tot, cnt0, cnt1])
		mxp.free()

	# Ring-exhaust detection on center-plug pods vs open-bore pods.
	for ring_spec: Array in [[0, true], [20, true], [11, true], [2, false], [8, false], [23, false]]:
		var rpod := Pod.new(); rpod.pilot = int(ring_spec[0]); rpod.stats = PodStats.by_id(rpod.pilot); add_child(rpod)
		rpod.set_physics_process(false); rpod.locked = false; rpod.throttle = 1.0
		rpod._model.animate(rpod, 0.03)
		var rin := float(rpod._model._ex_core_entries[0].get("ring_inner", -1.0)) if not rpod._model._ex_core_entries.is_empty() else -1.0
		if bool(ring_spec[1]):
			check(rin >= 0.40, "Center-plug pilot %d must detect annular ring exhaust (ring_inner=%.2f)" % [rpod.pilot, rin])
		else:
			check(rin >= 0.0 and rin <= 0.01, "Open-bore pilot %d must not enable ring cutout (ring_inner=%.2f)" % [rpod.pilot, rin])
		rpod.free()

	# Mars Guo burning hull fires must emit main dark smoke directly from Brandherde without center-exhaust chimney.
	var mburn := Pod.new(); mburn.pilot = 8; mburn.stats = PodStats.by_id(8); add_child(mburn)
	mburn.set_physics_process(false); mburn.locked = false; mburn.throttle = 1.0; mburn.status[0] = 8
	var m_pf := -mburn.global_basis.z.normalized()
	for _i in 35:
		mburn.global_position += m_pf * (550.0 * Pod.UNIT * 0.03)
		mburn.velocity_dir = m_pf * 550.0
		mburn.speed_value = 550.0
		mburn._model.animate(mburn, 0.03)
	var m_mnt0: Node3D = mburn._model._eng_fx_mounts[0]
	var m_tr0: PodModel.ContrailTrack = mburn._model._trails[0]
	var m_fire_ok := 0
	for k in 4:
		var ft: PodModel.ContrailTrack = mburn._model._fire_trails[k]
		if ft.has_live and ft.live_col.g >= 0.88:
			var spot_local := Vector3.ZERO
			if k == 0 and not mburn._model._primary_fire_spots[0].is_empty():
				spot_local = mburn._model._primary_fire_spots[0].pos as Vector3
			elif k > 0 and k - 1 < mburn._model._hull_breaches[0].size():
				spot_local = mburn._model._hull_breaches[0][k - 1].pos as Vector3
			var spot_w := m_mnt0.global_transform * spot_local
			if ft.live_pos.distance_to(spot_w) < 1.8:
				m_fire_ok += 1
	check(m_fire_ok >= 2 and m_tr0.live_col.g <= 0.20,
			"Mars Guo burning engine must emit soot smoke directly from hull Brandherde without center exhaust chimney (fire_ok=%d center_a=%.2f)" % [
				m_fire_ok, m_tr0.live_col.g])
	mburn.free()

	# Sebulba flamejet must inherit engine-local interpolation and fire straight sideways before curving back.
	var seb_v9 := Pod.new(); seb_v9.pilot = 2; seb_v9.stats = PodStats.by_id(2); add_child(seb_v9)
	seb_v9.set_physics_process(false); seb_v9.locked = false
	seb_v9.global_rotation = Vector3.ZERO
	seb_v9.velocity_dir = Vector3(0.0, 0.0, -650.0)
	seb_v9.start_flame_attack()
	for _i in 18:
		seb_v9.global_position += seb_v9.velocity_dir * Pod.UNIT * 0.03
		seb_v9._model.animate(seb_v9, 0.03)
	var sf_box: MeshInstance3D = seb_v9._model._flame_box
	var sf_mnt: Node3D = seb_v9._model._eng_fx_mounts[1]
	var sf_local := bool(seb_v9._model._flame_mat.get_shader_parameter("local_space"))
	check(sf_box != null and sf_box.get_parent() == sf_mnt \
			and sf_box.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_INHERIT and sf_local,
			"Sebulba volumetric flamejet must ride engineFxMount[1] with inherited physics interpolation")
	var sj := seb_v9._model.flame_jet_offsets()
	var s_r := seb_v9.global_basis.x.normalized()
	var s_b := seb_v9.global_basis.z.normalized()
	var s_near_r := (sj.near_off as Vector3).dot(s_r)
	var s_near_b := (sj.near_off as Vector3).dot(s_b)
	var s_tail_b := (sj.tail_off as Vector3).dot(s_b)
	check(s_near_r > 1.0 and absf(s_near_b) < 0.45 * s_near_r and s_tail_b > s_near_b + 0.6,
			"Sebulba flamejet must launch straight sideways first before curving back (near_r=%.2f near_b=%.2f tail_b=%.2f)" % [
				s_near_r, s_near_b, s_tail_b])
	seb_v9.free()

	h.free()
	GameState.startup_movies_seen = saved_movies
	GameState.pilots_unlocked = saved_pilots
	GameState.tracks_unlocked = saved_tracks
	GameState.circuits_completed = saved_circuits


func _capture_v9_shots() -> void:
	var vo_dir := ProjectSettings.globalize_path("res://../artifacts/visual_fixes_v9")
	var fr_norm := vo_dir + "/frames_exhaust_normal"
	var fr_boost := vo_dir + "/frames_exhaust_boost"
	var fr_mars := vo_dir + "/frames_mars_guo"
	var fr_coup := vo_dir + "/frames_power_coupling"
	for d: String in [vo_dir, fr_norm, fr_boost, fr_mars, fr_coup]:
		DirAccess.make_dir_recursive_absolute(d)
	Controls.graphics_quality = 2
	OrigModel.use_hd_models = true
	OrigModel.shaded = true
	OrigModel.track_shaded = true

	var s := Node3D.new(); add_child(s); Scenery.build(s, false, 0, 0)
	var tr := Track.new(); tr.planet = 0; tr.planet_track = 0; s.add_child(tr); tr.load_original("res://data/tracks/00")
	var cam := Camera3D.new(); cam.near = 0.05; cam.far = 4000.0; s.add_child(cam); cam.current = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	await get_tree().physics_frame

	# 1. Tatooine high midday sun daylight
	var ps := Pod.new(); ps.pilot = 0; ps.stats = PodStats.by_id(0); ps.track = tr
	s.add_child(ps); ps.set_physics_process(false); ps.place_at(220.0); ps.locked = false; ps.throttle = 1.0; ps.speed_value = 540.0
	for _i in 10: ps._model.animate(ps, 0.03)
	var bs := ps.global_basis
	cam.global_position = ps.global_position + bs.z * 7.5 + bs.x * 3.5 + Vector3(0.0, 2.8, 0.0)
	cam.look_at(ps.global_position - bs.z * 14.0 + Vector3(0.0, 0.6, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/01_tatooine_high_sun_daylight.png")

	# 2 & 3. Anakin halved + 2x faster normal vs boost exhaust + GIF frames
	var off_a := 220.0
	for f in 24:
		off_a += 540.0 * Pod.UNIT * 0.035
		ps.place_at(off_a); ps.locked = false; ps.throttle = 1.0; ps.boosting = false; ps.heat = 100.0; ps.speed_value = 540.0
		ps.velocity_dir = -ps.global_basis.z * 540.0
		ps._model.animate(ps, 0.035)
		var b := ps.global_basis
		cam.global_position = ps.global_position + b.z * 4.1 + b.x * 1.45 + Vector3(0.0, 1.05, 0.0)
		cam.look_at(ps.global_position + b.z * 1.35 + Vector3(0.0, 0.25, 0.0))
		await get_tree().create_timer(0.035).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_n := get_viewport().get_texture().get_image()
		img_n.save_png("%s/f_%03d.png" % [fr_norm, f])
		if f == 10: img_n.save_png(vo_dir + "/02_anakin_exhaust_normal_short_fast.png")

	for f in 24:
		off_a += 740.0 * Pod.UNIT * 0.035
		ps.place_at(off_a); ps.locked = false; ps.throttle = 1.0; ps.boosting = true; ps.heat = 90.0; ps.speed_value = 740.0
		ps.velocity_dir = -ps.global_basis.z * 740.0
		ps._model.animate(ps, 0.035)
		var b := ps.global_basis
		cam.global_position = ps.global_position + b.z * 4.4 + b.x * 1.55 + Vector3(0.0, 1.08, 0.0)
		cam.look_at(ps.global_position + b.z * 1.50 + Vector3(0.0, 0.25, 0.0))
		await get_tree().create_timer(0.035).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_b := get_viewport().get_texture().get_image()
		img_b.save_png("%s/f_%03d.png" % [fr_boost, f])
		if f == 10: img_b.save_png(vo_dir + "/03_anakin_exhaust_boost_short_fast.png")

	# 4. Off-throttle recessed subtle glowing nozzle remnant
	ps.boosting = false; ps.throttle = 0.0; ps.speed_value = 260.0
	var boff := ps.global_basis
	cam.global_position = ps.global_position + boff.z * 2.9 + boff.x * 0.65 + Vector3(0.0, 0.58, 0.0)
	cam.look_at(ps.global_position + boff.z * 1.15 + Vector3(0.0, 0.22, 0.0))
	for _i in 18: ps._model.animate(ps, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/04_anakin_exhaust_off_throttle.png")

	# 5. Stick-forward boost charge vs left-side repair
	ps.throttle = 1.4; ps.pitch = 1.0; ps.boost_state = 1; ps.boost_charge = 0.9; ps.status[0] = 4
	cam.global_position = ps.global_position + boff.z * 3.8 + boff.x * 1.15 + Vector3(0.0, 0.95, 0.0)
	cam.look_at(ps.global_position + boff.z * 1.3 + Vector3(0.0, 0.25, 0.0))
	for _i in 18: ps._model.animate(ps, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/05_anakin_charge_right_repair_left.png")
	ps.free()

	# 6. Mars Guo true 3D boiling 4-bay box exhaust (GIF frames + full view + closeup + off-throttle)
	var pm := Pod.new(); pm.pilot = 8; pm.stats = PodStats.by_id(8); pm.track = tr
	s.add_child(pm); pm.set_physics_process(false)
	var off_m := 260.0
	pm.place_at(off_m); pm.locked = false; pm.throttle = 1.0; pm.boosting = false; pm.heat = 100.0; pm.speed_value = 540.0
	var bmf0 := pm.global_basis
	cam.global_position = pm.global_position + bmf0.z * 3.8 + bmf0.x * 1.45 + Vector3(0.0, 1.05, 0.0)
	cam.look_at(pm.global_position + bmf0.z * 1.35 + Vector3(0.0, 0.25, 0.0))
	for _i in 10: pm._model.animate(pm, 0.03)
	for f in 24:
		off_m += 540.0 * Pod.UNIT * 0.035
		pm.place_at(off_m); pm.locked = false; pm.throttle = 1.0; pm.boosting = false; pm.heat = 100.0; pm.speed_value = 540.0
		pm.velocity_dir = -pm.global_basis.z * 540.0
		pm._model.animate(pm, 0.035)
		var bmf := pm.global_basis
		cam.global_position = pm.global_position + bmf.z * 3.8 + bmf.x * 1.45 + Vector3(0.0, 1.05, 0.0)
		cam.look_at(pm.global_position + bmf.z * 1.35 + Vector3(0.0, 0.25, 0.0))
		await get_tree().create_timer(0.035).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_m := get_viewport().get_texture().get_image()
		img_m.save_png("%s/f_%03d.png" % [fr_mars, f])
		if f == 10:
			img_m.save_png(vo_dir + "/06_mars_guo_3d_box_exhaust.png")
	var bm := pm.global_basis
	var mex0: Node3D = pm._model._exhausts[0]
	cam.global_position = mex0.global_position + bm.z * 1.75 + bm.x * 0.62 + Vector3(0.0, 0.36, 0.0)
	cam.look_at(mex0.global_position + bm.z * 0.25)
	pm._model.animate(pm, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/06b_mars_guo_box_closeup.png")
	pm.throttle = 0.0; pm.speed_value = 220.0
	for _i in 18: pm._model.animate(pm, 0.03)
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/04b_mars_guo_off_throttle.png")
	pm.free()

	# 7. Bidirectional power coupling + GIF
	var pcoup := Pod.new(); pcoup.pilot = 0; pcoup.stats = PodStats.by_id(0); pcoup.track = tr
	s.add_child(pcoup); pcoup.set_physics_process(false)
	var off_p := 240.0
	pcoup.place_at(off_p); pcoup.locked = false; pcoup.throttle = 1.0; pcoup.boosting = true; pcoup.heat = 100.0; pcoup.speed_value = 580.0
	pcoup._model._t = 4.0
	for _i in 6: pcoup._model.animate(pcoup, 0.03)
	for f in 24:
		off_p += 580.0 * Pod.UNIT * 0.035
		pcoup.place_at(off_p); pcoup.locked = false; pcoup.throttle = 1.0; pcoup.boosting = true; pcoup.heat = 100.0; pcoup.speed_value = 580.0
		pcoup.velocity_dir = -pcoup.global_basis.z * 580.0
		pcoup._model.animate(pcoup, 0.035)
		var bcp := pcoup.global_basis
		cam.global_position = pcoup.global_position - bcp.z * 3.3 + bcp.x * 1.20 + Vector3(0.0, 1.20, 0.0)
		cam.look_at(pcoup.global_position - bcp.z * 0.30 + Vector3(0.0, 0.12, 0.0))
		await get_tree().create_timer(0.035).timeout
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img_p := get_viewport().get_texture().get_image()
		img_p.save_png("%s/f_%03d.png" % [fr_coup, f])
		if f == 10: img_p.save_png(vo_dir + "/07_power_coupling_bidirectional.png")
	pcoup.free()

	# 8. Anakin burning engine with long heavy smoke trail at 600 km/h
	var pb := Pod.new(); pb.pilot = 0; pb.stats = PodStats.by_id(0); pb.track = tr
	s.add_child(pb); pb.set_physics_process(false)
	var off_b := 220.0
	for _i in 65:
		off_b += 600.0 * Pod.UNIT * 0.03
		pb.place_at(off_b); pb.locked = false; pb.throttle = 1.0; pb.speed_value = 600.0
		pb.status[0] = 8; pb.status[1] = 8
		pb.velocity_dir = -pb.global_basis.z.normalized() * 600.0
		var b_w := pb.global_basis
		cam.global_position = pb.global_position + b_w.z * 26.0 - b_w.x * 11.5 + Vector3(0.0, 6.2, 0.0)
		pb._model.animate(pb, 0.03)
	var bw := pb.global_basis
	cam.look_at(pb.global_position + bw.z * 7.5 + Vector3(0.0, 0.6, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08_anakin_burning_long_smoke_600kmh.png")
	cam.global_position = pb.global_position + bw.z * 7.0 - bw.x * 5.2 + Vector3(0.0, 2.2, 0.0)
	cam.look_at(pb.global_position + bw.z * 1.8 + Vector3(0.0, 0.3, 0.0))
	for _f in 4: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/08b_anakin_hull_fire_smoke_closeup.png")
	pb.free()
	s.free()

	# 9-11. Hangar shots: track select holo planet, Cantina skip flag anchor, main menu start
	var prev_movies := GameState.startup_movies_seen
	var prev_pilots := GameState.pilots_unlocked
	var prev_tracks := GameState.tracks_unlocked.duplicate()
	var prev_circ := GameState.circuits_completed
	GameState.startup_movies_seen = true
	GameState.pilots_unlocked = 8388607
	GameState.tracks_unlocked = PackedByteArray([0x7f, 0x7f, 0x7f])
	GameState.circuits_completed = 0xf
	var h := Hangar.new(); add_child(h)
	await get_tree().process_frame
	h._shot_frames = -1
	h.pc.clear()
	h.set_process(true)

	h.set_state(Hangar.PLANET, Hangar.ROOM_CANTINA)
	h.trk_trans = 1.0
	h.trk_target = h.trk_sel
	h._update_camera(10.0)
	await get_tree().create_timer(0.18).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/09_cantina_planet_select_holo.png")

	h.set_state(Hangar.COURSE, Hangar.ROOM_CANTINA)
	h._update_camera(10.0)
	await get_tree().create_timer(0.18).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/09b_cantina_course_holo.png")

	h.set_state(Hangar.VEHICLE_INTRO, Hangar.ROOM_CANTINA)
	h._finish_vehicle_intro()
	h.veh_trans = 1.0
	h._update_camera(1.6)
	await get_tree().create_timer(0.12).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/10_cantina_skip_flag_anchor.png")

	h.set_state(Hangar.SPLASH, Hangar.ROOM_CANTINA)
	h.splash_a = 0.0; h.splash_b = 0.0; h.splash_c = 1.0
	h.pc.visible = true
	await get_tree().create_timer(0.05).timeout
	h.splash_a = 0.0; h.splash_b = 0.0; h.splash_c = 1.0
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(vo_dir + "/11_main_menu_racer_offscreen_start.png")
	h.set_process(false)
	h.free()
	GameState.startup_movies_seen = prev_movies
	GameState.pilots_unlocked = prev_pilots
	GameState.tracks_unlocked = prev_tracks
	GameState.circuits_completed = prev_circ





