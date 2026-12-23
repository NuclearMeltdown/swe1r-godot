extends Node3D
## Verifies the 8 approved v0.1.2 feedback fixes:
## 1) 30 Hz physics + SLIDE traction retention + 30 Hz interpolated race mode
## 2) AudioEffectLimiter on Master/Sfx3D + rival crowd gain scaling
## 3) Overheat 3-beep synced rumble waveform + rumble toggle/stop cleanup
## 4) AI start-grid ramming/flamejet grace (< 4.0s)
## 5) Right-stick Roll axis binding + automatic Free-Look/Shoulder Look handoff
## 6) 3-mode texture filtering (PIXELATED / SMOOTH / SHARP) & global shader uniform
## 7) Auto-exposure CameraAttributesPractical & zero AutoHeadlight spotlights
## 8) Supersonic jet-engine exhaust shader (Mach shock diamonds, cone taper)

var failed := false
var checks := 0
var failures := 0


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		failures += 1
		push_error(why)


func _has_clean_dynamics(bus_idx: int) -> bool:
	if bus_idx < 0:
		return false
	var has_amp := false
	var has_comp := false
	var has_hard := false
	var has_legacy := false
	for k in AudioServer.get_bus_effect_count(bus_idx):
		var fx := AudioServer.get_bus_effect(bus_idx, k)
		if fx is AudioEffectAmplify and (fx as AudioEffectAmplify).volume_db < 0.0:
			has_amp = true
		elif fx is AudioEffectCompressor:
			has_comp = true
		elif fx is AudioEffectHardLimiter:
			has_hard = true
		elif fx is AudioEffectLimiter:
			has_legacy = true
	return has_amp and has_comp and has_hard and not has_legacy


func _ready() -> void:
	var snap := Controls.snapshot()

	# 1. 30 Hz physics tick rate & authentic 30 Hz SLIDE traction curve.
	check(int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 0)) == 30,
			"physics_ticks_per_second must be 30 Hz")
	check(is_equal_approx(Pod.FRAME_RATE, 30.0),
			"Pod.FRAME_RATE must be 30.0 (got %.1f)" % Pod.FRAME_RATE)
	var sp := Pod.new()
	sp.pilot = 0
	sp.stats = PodStats.by_id(0).duplicate()
	sp.stats.traction = 0.5
	sp.surface_grip_factor = 1.0
	sp.sliding = true
	sp.slide2 = 0.45
	sp.velocity_dir = Vector3(400.0, 0.0, 0.0)
	var fwd := Vector3(0.0, 0.0, -1.0)
	var dt := 1.0 / Pod.FRAME_RATE
	for _i in 30:
		sp.slide2 = 0.45
		sp._traction(400.0, fwd, dt)
	var lat_keep := sp.velocity_dir.x / 400.0
	check(lat_keep > 0.14 and lat_keep < 0.25,
			"30 Hz SLIDE traction over 1.0 s at grip=0.225 must retain ~0.19 lateral velocity (got %.4f)" % lat_keep)
	sp.free()

	# 2. Clean audio dynamics on Master & Sfx3D + rival/spatial voice caps + offroad rumble.
	var sfx3d_bus := AudioServer.get_bus_index("Sfx3D")
	check(_has_clean_dynamics(0), "Master bus (0) must use Amplify + Compressor + AudioEffectHardLimiter without legacy AudioEffectLimiter")
	check(_has_clean_dynamics(sfx3d_bus), "Sfx3D bus must use Amplify + Compressor + AudioEffectHardLimiter without legacy AudioEffectLimiter")
	check(EngineAudio.OTHER_GAIN <= 1.05,
			"EngineAudio.OTHER_GAIN must be reduced below original 1.25 (got %.2f)" % EngineAudio.OTHER_GAIN)
	check(is_equal_approx(EngineAudio.crowd_scale(1.0), 1.0) and EngineAudio.crowd_scale(11.0) < 0.35,
			"EngineAudio.crowd_scale must stay 1.0 solo and attenuate 11-pod pack below 0.35 (got %.3f)" % EngineAudio.crowd_scale(11.0))

	# 2b. 11-pod start grid: hard cap to MAX_RIVAL_ENGINES, distinct pitches, no Frame-0 crowd spike, spatial SFX cap & dedup.
	var audio_probe := Node3D.new()
	add_child(audio_probe)
	var cam_probe := Camera3D.new()
	audio_probe.add_child(cam_probe)
	cam_probe.make_current()
	var rival_eas: Array[EngineAudio] = []
	for k in 11:
		var rp := Pod.new()
		rp.pilot = k
		rp.stats = PodStats.by_id(k).duplicate()
		rp.ai = true
		rp.speed_value = 300.0
		rp.position = Vector3(float(k - 5) * 4.0 * Pod.UNIT, 0.0, -float(k) * 3.0 * Pod.UNIT)
		var rea := EngineAudio.new()
		rp.add_child(rea)
		audio_probe.add_child(rp)
		rp.set_physics_process(false)
		rea.set_process(false)
		rival_eas.append(rea)
	for rea in rival_eas:
		rea._other(0.05)
	var playing_rivals := 0
	var pitch_set := {}
	for rea in rival_eas:
		if rea._far.playing:
			playing_rivals += 1
			pitch_set[snappedf(rea._far.pitch_scale, 0.0001)] = true
	check(playing_rivals == EngineAudio.MAX_RIVAL_ENGINES,
			"Start-grid rival engines must cap at MAX_RIVAL_ENGINES=%d (got %d)" % [EngineAudio.MAX_RIVAL_ENGINES, playing_rivals])
	check(pitch_set.size() >= 3,
			"Active rival engines must spread pitch/phase cleanly instead of stacking identical tones (unique=%d)" % pitch_set.size())
	check(EngineAudio._crowd_count > 3.0,
			"Start-grid crowd_count must reflect nearby pack on frame 0 without delayed spike (got %.2f)" % EngineAudio._crowd_count)

	for p3d in Sfx._spatial_players:
		p3d.stop()
		p3d.stream = null
	Sfx._spatial_ids.fill(-1)
	Sfx._spatial_started.fill(-10.0)
	for _burst in 6:
		Sfx.play_spatial_range(0x37, 6, Vector3(0.0, 0.0, -20.0 * Pod.UNIT), 0.25, 1.0, 10.0, 200.0)
	var dup_0x37 := 0
	for i in Sfx.VOICES:
		if Sfx._spatial_players[i].playing and Sfx._spatial_ids[i] == 0x37:
			dup_0x37 += 1
	check(dup_0x37 == 1, "Same-tick spatial burst of slot 0x37 must deduplicate to 1 voice (got %d)" % dup_0x37)
	for slot_id in [0x34, 0x35, 0x36, 0x39, 0x3c, 0x87, 0x88]:
		if Sfx.stream_of(slot_id) != null:
			Sfx.play_spatial_range(slot_id, 6, Vector3(0.0, 0.0, -25.0 * Pod.UNIT), 0.25, 1.0, 10.0, 200.0)
	var total_spatial := 0
	for p3d in Sfx._spatial_players:
		if p3d.playing:
			total_spatial += 1
		p3d.stop()
		p3d.stream = null
	Sfx._spatial_ids.fill(-1)
	Sfx._spatial_started.fill(-10.0)
	check(total_spatial > 0 and total_spatial <= Sfx.SPATIAL_CAP,
			"Simultaneous 3D SFX bursts must stay capped at SPATIAL_CAP=%d (got %d)" % [Sfx.SPATIAL_CAP, total_spatial])

	# 2c. Offroad controller vibration curve & grounded/airborne gating.
	check(EngineAudio.offroad_rumble_for(0.0, 320.0, 0.8) == Vector2.ZERO \
			and EngineAudio.offroad_rumble_for(1.0, 15.0, 0.8) == Vector2.ZERO,
			"Offroad rumble must stay zero when offroad_level=0 or speed<=25")
	var off_rv := EngineAudio.offroad_rumble_for(0.85, 340.0, 1.2)
	check(off_rv.x > 0.05 and off_rv.y > 0.05,
			"Offroad rumble must produce non-zero weak/strong motor output at race speed (got %s)" % str(off_rv))
	var local_rp := Pod.new()
	local_rp.pilot = 0
	local_rp.stats = PodStats.by_id(0).duplicate()
	local_rp.locked = false
	local_rp.grounded = true
	local_rp.on_offroad = true
	local_rp.offroad_level = 0.65
	local_rp.speed_value = 320.0
	local_rp.heat = 100.0
	var local_ea := EngineAudio.new()
	local_rp.add_child(local_ea)
	audio_probe.add_child(local_rp)
	local_rp.set_physics_process(false)
	local_ea.set_process(false)
	local_ea._local(0.05)
	check(Controls._rumble_cont.has(&"offroad"),
			"Local EngineAudio must activate 'offroad' rumble channel on grounded offroad terrain")
	local_rp.grounded = false
	local_ea._local(0.05)
	check(not Controls._rumble_cont.has(&"offroad"),
			"Going airborne must immediately clear 'offroad' rumble channel")
	local_rp.grounded = true
	local_rp.on_offroad = false
	local_ea._local(0.05)
	check(not Controls._rumble_cont.has(&"offroad"),
			"Returning to normal track must keep 'offroad' rumble channel cleared")
	Controls.stop_rumble()
	audio_probe.free()

	# 3. Overheat 3-beep waveform & Controls rumble API.
	check(EngineAudio.overheat_beep_active(0.08) and not EngineAudio.overheat_beep_active(0.22) \
			and EngineAudio.overheat_beep_active(0.38) and not EngineAudio.overheat_beep_active(0.54) \
			and EngineAudio.overheat_beep_active(0.70) and not EngineAudio.overheat_beep_active(0.90),
			"Overheat rumble cadence must match the 3 beeps & gaps of 130.wav")
	check(Sfx.playback_phase(0x83) < 0.0, "Idle Sfx.playback_phase(0x83) must return negative when not playing")
	check(Controls.rumble == true, "Controls.rumble must default to true")
	Controls.set_rumble_channel(&"test_rumble", 0.5, 0.5)
	check(Controls._rumble_cont.has(&"test_rumble"), "Controls.set_rumble_channel must register active channel")
	Controls.stop_rumble()
	check(Controls._rumble_cont.is_empty() and Controls._rumble_pulses.is_empty(),
			"Controls.stop_rumble must clear all channels and pulses")

	# 4. 3-mode texture filtering & global shader uniform.
	check(Controls.TEX_FILTERS == ["PIXELATED", "SMOOTH", "SHARP"],
			"Controls.TEX_FILTERS must expose PIXELATED, SMOOTH, SHARP")
	var sg: Variant = ProjectSettings.get_setting("shader_globals/n64_tex_filter", {})
	check(sg is Dictionary and int(sg.get("value", -1)) == 2,
			"project.godot shader_globals/n64_tex_filter must default to 2 (SHARP)")
	for mode_idx in 3:
		Controls.texture_filter = mode_idx
		Controls.apply_video()
		var rs_val: Variant = RenderingServer.global_shader_parameter_get("n64_tex_filter")
		if DisplayServer.get_name() != "headless" or rs_val != null:
			check(rs_val != null and int(rs_val) == mode_idx,
					"Controls.apply_video must push n64_tex_filter=%d (got %s)" % [mode_idx, str(rs_val)])
	check(FileAccess.get_file_as_string("res://shaders/n64_combiner.gdshaderinc").contains("sample_n64_tex"),
			"n64_combiner.gdshaderinc must implement sample_n64_tex 3-mode filter")
	var ui_sh := FileAccess.get_file_as_string("res://shaders/ui_upscale.gdshader")
	check(ui_sh.contains("n64_tex_filter") and ui_sh.contains("texelFetch"),
			"ui_upscale.gdshader must apply n64_tex_filter (PIXELATED/SMOOTH/SHARP) to HUD/UI sprites")
	check(Controls.BLOOM_LEVELS.has(0) and Controls.BLOOM_LEVELS.has(100) and Controls.bloom == 100,
			"Controls.bloom must default to 100 and expose adjustable BLOOM_LEVELS")
	check(Controls.MOUSE_HIDE_DELAY > 0.0, "Controls.MOUSE_HIDE_DELAY must be > 0")
	Controls._mouse_idle = 10.0
	var me := InputEventMouseMotion.new()
	me.relative = Vector2(12.0, 0.0)
	Controls._input(me)
	check(Controls._mouse_idle == 0.0 and not Controls._mouse_hidden,
			"Mouse motion must reset _mouse_idle timer and keep cursor visible")

	# 5. Right-stick Roll axis binding + Free-Look / Shoulder Look handoff + AI start grace.
	Controls.default_bindings(true)
	check(not Controls.right_stick_bound_to_gameplay(),
			"Factory pad defaults must keep right stick free for Free-Look")
	check(not Controls.shoulders_free_for_look(),
			"Factory pad defaults map LB/RB to roll so shoulders are not free for look")
	Controls.set_binding("roll_left", Controls.BUTTON, -1, null)
	Controls.set_binding("roll_right", Controls.BUTTON, -1, null)
	Controls.set_binding("roll_left", Controls.AXIS, -1, Controls.pad_axis(JOY_AXIS_RIGHT_X, -1.0))
	Controls.set_binding("roll_right", Controls.AXIS, -1, Controls.pad_axis(JOY_AXIS_RIGHT_X, 1.0))
	check(Controls.right_stick_bound_to_gameplay() and Controls.shoulders_free_for_look(),
			"Binding roll to Right Stick X and clearing LB/RB must free shoulders for Look Left/Right and disable RS Free-Look")
	check(SettingsPages.AXIS_ROWS.has(60) and SettingsPages.AXIS_ROWS[60] == ["roll_right", "roll_left"],
			"SettingsPages.AXIS_ROWS must expose row 60 for Roll Left/Right")

	# 5b. Controller presets (FREE LOOK vs ROLL STICK + Custom detection) & vector controller map hook.
	Controls.apply_pad_preset(0)
	check(Controls.pad_preset() == 0 and not Controls.right_stick_bound_to_gameplay() and not Controls.shoulders_free_for_look(),
			"Preset 0 (FREE LOOK) must keep LB/RB Roll and Right Stick Free-Look")
	Controls.apply_pad_preset(1)
	check(Controls.pad_preset() == 1 and Controls.right_stick_bound_to_gameplay() and Controls.shoulders_free_for_look(),
			"Preset 1 (ROLL STICK) must assign Roll to Right Stick X and free LB/RB for Look Left/Right")
	Controls.set_binding("boost", Controls.BUTTON, -1, Controls.pad_button(JOY_BUTTON_B))
	check(Controls.pad_preset() == -1, "Modifying pad bindings must switch pad_preset() to -1 (Custom)")

	var pc_test := PcUi.new()
	add_child(pc_test)
	var sp_test := SettingsPages.new(pc_test)
	pc_test.push_page(SettingsPages.P_VIDEO)
	check(pc_test.dropdown_ids.has(SettingsPages.V_BLOOM) and pc_test.dropdown_ids.has(SettingsPages.V_TEX_FILTER),
			"P_VIDEO must expose V_BLOOM and V_TEX_FILTER dropdowns")
	pc_test.pop_page()
	pc_test.push_page(SettingsPages.P_PAD)
	check(pc_test.on_ids.has(SettingsPages.PAD_PRESET) and pc_test.custom_draw.is_valid(),
			"P_PAD must expose PAD_PRESET dropdown and custom controller outline map drawer")
	pc_test.pop_page()
	pc_test.free()
	sp_test.free()

	# 6 & 7. Calmer Scenery Auto-Exposure, adjustable bloom, zero pod headlights, and zero artificial Aquilaris tunnel lights.
	var sc := Node3D.new()
	add_child(sc)
	Scenery.build(sc, false, 0, 0)
	var we_bloom := sc.get_node_or_null("SceneryEnv") as WorldEnvironment
	check(we_bloom != null and we_bloom.environment != null and is_equal_approx(we_bloom.environment.glow_intensity, 0.44),
			"Default bloom=100% must set calmer SceneryEnv glow_intensity=0.44")
	Controls.bloom = 0
	Scenery.apply_bloom(sc)
	check(we_bloom != null and not we_bloom.environment.glow_enabled,
			"bloom=0 must disable glow cleanly")
	Controls.bloom = 50
	Scenery.apply_bloom(sc)
	check(we_bloom != null and we_bloom.environment.glow_enabled and is_equal_approx(we_bloom.environment.glow_intensity, 0.22),
			"bloom=50% must scale glow_intensity to 0.22")
	Controls.bloom = 100
	Scenery.apply_bloom(sc)
	var tr := Track.new()
	tr.planet = 0
	tr.planet_track = 1
	sc.add_child(tr)
	tr.load_original("res://data/tracks/01")

	var tr7 := Track.new()
	tr7.planet = 2
	tr7.planet_track = 1
	sc.add_child(tr7)
	tr7.load_original("res://data/tracks/07")
	check(tr7.get_node_or_null("TunnelLightFixtures") == null,
			"Aquilaris Sunken City T07 must not spawn injected TunnelLightFixtures")

	var we := sc.get_node_or_null("SceneryEnv") as WorldEnvironment
	var ca := we.camera_attributes as CameraAttributesPractical if we != null else null
	check(ca != null and ca.auto_exposure_enabled \
			and ca.auto_exposure_min_sensitivity >= 70.0 and ca.auto_exposure_max_sensitivity <= 195.0 \
			and ca.auto_exposure_speed <= 1.5,
			"Race Scenery must enable calm CameraAttributesPractical auto_exposure")

	var p1 := Pod.new()
	p1.pilot = 2
	p1.stats = PodStats.by_id(2).duplicate()
	p1.stats.bump_mass = 80.0
	p1.track = tr
	p1.ai = true
	var racer := PodController.Racer.new(0.8, 2, false)
	racer.aggression = 1.0
	racer.caution = 0.05
	p1.controller = racer
	sc.add_child(p1)
	p1.set_physics_process(false)

	var p2 := Pod.new()
	p2.pilot = 0
	p2.stats = PodStats.by_id(0).duplicate()
	p2.stats.bump_mass = 40.0
	p2.track = tr
	sc.add_child(p2)
	p2.set_physics_process(false)

	await get_tree().physics_frame
	check(p1.find_children("AutoHeadlight*", "SpotLight3D", true, false).is_empty() \
			and p2.find_children("AutoHeadlight*", "SpotLight3D", true, false).is_empty(),
			"Pods must have zero AutoHeadlight SpotLight3D children")

	# Check supersonic jet shader details + HDR bloom + noise fade + idle internal glow + Gasgano proportional scaling.
	check(PodModel.VOLUMETRIC_EXHAUST_SHADER.contains("shock_diamond") \
			and PodModel.VOLUMETRIC_EXHAUST_SHADER.contains("cone_t") \
			and PodModel.VOLUMETRIC_EXHAUST_SHADER.contains("idle_glow") \
			and PodModel.VOLUMETRIC_EXHAUST_SHADER.contains("plume_amt") \
			and PodModel.VOLUMETRIC_EXHAUST_SHADER.contains("fade_end") \
			and not PodModel.VOLUMETRIC_EXHAUST_SHADER.contains("out_col * 0.52"),
			"PodModel volumetric exhaust shader must implement HDR bloom, noise fade, and idle nozzle throat glow")
	p2.locked = false; p2.throttle = 0.0; p2.boosting = false; p2.heat = 100.0
	for _k in 10: p2._model.animate(p2, 0.03)
	var idle_mat: ShaderMaterial = p2._model._ex_core_entries[0].mat
	var idle_core := p2._model._ex_core_entries[0].core as MeshInstance3D
	check(idle_core.visible and float(idle_mat.get_shader_parameter("idle_glow")) > 0.80 \
			and float(idle_mat.get_shader_parameter("plume_amt")) < 0.15,
			"Off-throttle engines must keep glowing internally inside nozzle with retracted plume")
	p2.throttle = 1.0; p2.boosting = false; p2.heat = 100.0
	for _k in 10: p2._model.animate(p2, 0.03)
	var ana_cruise_len := idle_core.scale.z
	var em_cruise := float(idle_mat.get_shader_parameter("emission"))
	p2.boosting = true; p2.heat = 100.0
	for _k in 8: p2._model.animate(p2, 0.03)
	var bm: ShaderMaterial = p2._model._ex_core_entries[0].mat
	var bo: Color = bm.get_shader_parameter("outer_col")
	var bc: Color = bm.get_shader_parameter("core_col")
	check(bo.r > bo.b * 2.5 and bc.r >= bc.b * 1.05 and float(bm.get_shader_parameter("emission")) > em_cruise,
			"Boost exhaust must be hotter/brighter warm amber-white with zero cyan (outer=%s core=%s)" % [str(bo), str(bc)])

	var p_gas := Pod.new()
	p_gas.pilot = 11
	p_gas.stats = PodStats.by_id(11).duplicate()
	p_gas.track = tr
	sc.add_child(p_gas)
	p_gas.set_physics_process(false)
	p_gas.locked = false; p_gas.throttle = 1.0; p_gas.boosting = false; p_gas.heat = 100.0
	for _k in 10: p_gas._model.animate(p_gas, 0.03)
	var gas_len := (p_gas._model._ex_core_entries[0].core as MeshInstance3D).scale.z
	var gas_op := float((p_gas._model._ex_parts[0][6][0] as ShaderMaterial).get_shader_parameter("opacity"))
	check(gas_len > ana_cruise_len * 1.35 and absf(gas_op) <= 0.001,
			"Gasgano exhaust length must scale proportionally with radius and hide 2D halo sprite (gas=%.2f ana=%.2f op=%.3f)" % [gas_len, ana_cruise_len, gas_op])
	p_gas.free()

	# Heading-aware guide arrow + 30 Hz interpolation state checks.
	p2.place_at_node(0)
	p2.speed_value = 0.0
	p2.checkpoint_count = 0
	var dir_ok := p2.cursor.matrix().basis.y
	dir_ok.y = 0.0
	p2.global_basis = Basis.looking_at(dir_ok.normalized(), Vector3.UP)
	check(not p2.needs_guide_arrow(), "Stationary forward-facing pod must NOT trigger guide arrow")
	p2.global_basis = Basis.looking_at(-dir_ok.normalized(), Vector3.UP)
	check(p2.needs_guide_arrow(), "Slow pod facing wrong way must trigger guide arrow")
	check("prev_pos" in PodModel.ContrailTrack.new() and "prev_pos" in PodModel.FirePlumeSim.new(),
			"ContrailTrack and FirePlumeSim must retain prev_pos for 30 Hz smooth interpolation")

	# AI start-grid ramming grace check (< 4.0s vs >= 4.0s).
	p1.place_at(200.0)
	p2.place_at(200.0)
	p2.global_position += p1.global_basis.x * (19.5 * Pod.UNIT) - p1.global_basis.z * (4.0 * Pod.UNIT)
	p1.locked = false
	p2.locked = false
	p1.speed_value = 160.0
	p2.speed_value = 160.0
	p1.ground_dist = p1.stats.hover_height
	p2.ground_dist = p2.stats.hover_height
	racer._frame = 5
	racer.read(p1)
	var rams_before := PodController.Racer.rams
	for _k in 18:
		racer._ram_roll = 0.0
		racer._race_t = 0.5
		racer._frame = 5
		racer.read(p1)
	check(PodController.Racer.rams == rams_before and racer._ram == null,
			"AI must not initiate rams during 4.0 s start grace window (rams=%d->%d)" % [rams_before, PodController.Racer.rams])

	var rammed_after := false
	for _k in 24:
		racer.lateral = 0.0
		racer._dodge[1] = 0.0
		racer._ram_roll = 0.0
		racer._ram = null
		racer._ram_t = 0.0
		racer._race_t = 4.5
		racer._frame = 5
		racer.read(p1)
		if PodController.Racer.rams > rams_before:
			rammed_after = true
			break
	check(rammed_after, "AI must be allowed to initiate rams once _race_t >= 4.0 s (limit=%.1f)" % racer._limit)

	# 10. Volumetric 3D Finish Gate 310 & countdown light colors.
	var tr0 := Track.new()
	tr0.planet = 0
	sc.add_child(tr0)
	tr0.load_original("res://data/tracks/00")
	check(tr0.finish_gate != null and tr0.finish_gate.name == "FinishGate310",
			"Track 0 must spawn FinishGate310 at start/finish")
	if tr0.finish_gate != null and tr0.finish_gate.nodes.size() > 2:
		var bnode := tr0.finish_gate.nodes[2]
		var orig_visible := 0
		var has_vol := false
		for ch in bnode.get_children():
			if ch.name == "FinishBeamVol" and ch is MeshInstance3D:
				has_vol = (ch as MeshInstance3D).material_override is ShaderMaterial and ch.visible
			elif ch is MeshInstance3D and ch.visible:
				orig_visible += 1
		check(has_vol, "FinishGate310 must attach visible volumetric FinishBeamVol mesh")
		check(orig_visible == 0, "Original 2D quad mesh on FinishGate310 nodes[2] must be hidden")
		check(tr0._finish_gate_lights.size() == 2, "FinishGate310 must create 2 OmniLight3D nodes")
		var red_c := Color(1.0, 0.08, 0.05, 1.0)
		var green_c := Color(0.08, 1.0, 0.22, 0.90)
		tr0.set_finish_gate_color(red_c)
		var beam_col: Variant = tr0._finish_beam_mat.get_shader_parameter("beam_color")
		check(beam_col is Vector4 and (beam_col as Vector4).x > 0.9 and (beam_col as Vector4).y < 0.2,
				"set_finish_gate_color must tint volumetric FinishBeamVol red for countdown")
		check(tr0._finish_gate_lights[0].light_color.r > 0.9 and tr0._finish_gate_lights[0].light_color.g < 0.2,
				"FinishGateLight must match countdown red color")
		tr0.set_finish_gate_color(green_c)
		beam_col = tr0._finish_beam_mat.get_shader_parameter("beam_color")
		check(beam_col is Vector4 and (beam_col as Vector4).y > 0.9 and (beam_col as Vector4).x < 0.2,
				"set_finish_gate_color must tint volumetric FinishBeamVol green on GO")

	# 11. Predictive Aquilaris floodgate fork selection & Abyss upper-path priority.
	var tr06 := Track.new()
	tr06.planet = 2
	sc.add_child(tr06)
	tr06.load_original("res://data/tracks/06")
	check(tr06.floodgate_open_branch(26, tr06.node_pos[26], 450.0) == 1,
			"T06 N26 floodgate must pick initially-open branch 1 before first trigger activation")
	tr06._trig_obj[1] = 1
	tr06._trig_t[1] = 4.0
	check(tr06.floodgate_open_branch(26, tr06.node_pos[26], 450.0) == 1,
			"T06 N26 floodgate at 450 u/s must not steer into branch 0 while entry door is still ~79% closed")
	check(tr06.floodgate_caution_dist(26, tr06.node_pos[26], 450.0) < 500.0,
			"T06 N26 floodgate at 450 u/s must report mid-slide caution distance when armed trigger flips doors")
	check(tr06.floodgate_open_branch(26, tr06.node_pos[26], 150.0) == 0,
			"T06 N26 floodgate at 150 u/s must predictively pick branch 0 when door opens past halfway by arrival")
	var tun0 := tr06.floodgate_tunnel_status(27, 28, tr06.node_pos[27], 450.0, true)
	check(tun0.x < 600.0 and tun0.y < 600.0,
			"T06 branch 0 tunnel status must report finite exit and caution distance when exit door is closed")

	var tr08 := Track.new()
	tr08.planet = 2
	sc.add_child(tr08)
	tr08.load_original("res://data/tracks/08")
	check(tr08.floodgate_open_branch(51, tr08.node_pos[51], 450.0) == 0,
			"T08 N51 floodgate must pick initially-open branch 0")

	var tr24 := Track.new()
	tr24.planet = 7
	sc.add_child(tr24)
	tr24.load_original("res://data/tracks/24")
	PodController.Racer._ensure_forks(tr24)
	var f14: Dictionary = PodController.Racer._fork_info.get(14, {})
	check(int(f14.get("short", -1)) == 1 and int(f14.get("high", -1)) == 1,
			"T24 Abyss N14 must identify branch 1 as both shorter and higher upper path (got %s)" % str(f14))

	var race_probe := Race.new()
	check(not race_probe.has_method("_track_grip") and not race_probe.has_method("_track_skill_offset"),
			"AI must not use per-track grip or skill offsets")
	race_probe.track.free()
	race_probe.pause_menu.ui.free()
	race_probe.pause_menu.free()
	race_probe.free()

	# 12. Native DualSense / PlayStation controller detection and button/axis labels.
	check(Controls.pad_style_for("DualSense Wireless Controller", {"vendor_id": 0x054c, "product_id": 0x0ce6}) == "ds5",
			"DualSense USB/BT VID/PID must resolve to ds5")
	check(Controls.pad_style_for("DualSense Edge Wireless Controller", {"vendor_id": "054c", "product_id": "0df2"}) == "ds5",
			"DualSense Edge hex VID/PID must resolve to ds5")
	check(Controls.pad_style_for("PS4 Controller", {"vendor_id": 0x054c, "product_id": 0x09cc}) == "ps4",
			"DualShock 4 VID/PID must resolve to ps4")
	check(Controls.pad_style_for("XInput Gamepad", {"vendor_id": 0x045e, "product_id": 0x02ea}) == "xbox",
			"Xbox gamepad must resolve to xbox")
	check(Controls.event_name(Controls.pad_button(JOY_BUTTON_A), "ds5") == "CROSS"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_B), "ds5") == "CIRCLE"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_X), "ds5") == "SQUARE"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_Y), "ds5") == "TRIANGLE"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_LEFT_SHOULDER), "ds5") == "L1"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_RIGHT_SHOULDER), "ds5") == "R1"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_BACK), "ds5") == "CREATE"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_BACK), "ps4") == "SHARE"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_START), "ds5") == "OPTIONS"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_TOUCHPAD), "ds5") == "TOUCHPAD"
			and Controls.event_name(Controls.pad_axis(JOY_AXIS_TRIGGER_LEFT, 1.0), "ds5") == "L2"
			and Controls.event_name(Controls.pad_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0), "ds5") == "R2"
			and Controls.event_name(Controls.pad_button(JOY_BUTTON_A), "xbox") == "A"
			and Controls.event_name(Controls.pad_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0), "xbox") == "RT",
			"PlayStation vs Xbox button/axis names must match controller style")

	# 13. AI speed tier labels resolve cleanly across all 4 tiers in all 5 languages (incl. Master fallback without T683 in texts.json).
	for lang: String in ["en", "de", "fr", "es", "it"]:
		Ui320.set_language(lang)
		for idx_ai in 4:
			var k := GameState.ai_speed_key(idx_ai)
			var txt := Ui320.t(k)
			check(k.begins_with("T") and not txt.is_empty(),
					"AI speed key %d (%s) must resolve to non-empty text in %s" % [idx_ai, k, lang])
			if lang == "en" and idx_ai == 3:
				check(txt.contains("Master"), "EN Master label must resolve via PORT_TEXTS_EN fallback (got '%s')" % txt)
	Ui320.set_language("en")

	sc.free()
	Controls.restore(snap)
	print(("FAIL" if failed else "PASS") + " feedback v0.1.2 smoke: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failed else 0)
