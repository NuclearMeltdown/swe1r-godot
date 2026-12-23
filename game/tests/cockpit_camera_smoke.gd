extends Node3D
## User-requested in-race cockpit camera: the camera rides the animated cockpit eye node
## and only a damped roll reaches the view.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	Controls.cockpit_comfort = true
	await get_tree().process_frame
	var pod := Pod.new()
	pod.pilot = 0
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	await get_tree().process_frame

	var cam := ChaseCamera.new()
	cam.target = pod
	add_child(cam)
	cam.mode = ChaseCamera.Mode.COCKPIT
	cam._update(1.0 / 60.0)
	var eye := pod.cockpit_eye()
	check(eye != null, "cockpit eye node missing")
	if eye:
		check(cam.global_position.distance_to(eye.global_position) < 0.01,
				"cockpit camera is not on the animated cockpit eye")
		check((-cam.global_basis.z).dot(-eye.global_basis.z) > 0.9,
				"cockpit camera does not look along the cockpit")
	check(is_equal_approx(cam.fov, ChaseCamera._vfov(100.0)), "cockpit FOV is not 100")
	# User-requested free look: the right stick turns the cockpit view and letting go ends it.
	var before := cam.global_basis
	Input.action_press("free_right", 1.0)
	var turned := cam._free_look()
	Input.action_release("free_right")
	check(turned, "free look did not react to the right stick")
	check(not cam.global_basis.is_equal_approx(before), "free look did not turn the cockpit view")
	check(not cam._free_look(), "free look stayed active after release")
	cam.free()
	pod.free()

	if not failed:
		# Verify eye sits on pilot head (not pushed onto front nose), cockpit clipping hides protruding
		# canopies in COCKPIT mode, and Helmet-Cam stabilizes steep bank/cockpit pitch spikes.
		for pid in [0, 1, 2, 12, 13, 16, 22]:
			var tp := Pod.new()
			tp.pilot = pid
			tp.stats = PodStats.by_id(pid)
			add_child(tp)
			tp.set_physics_process(false)
			await get_tree().process_frame
			var tc := ChaseCamera.new()
			tc.target = tp
			add_child(tc)
			tc.mode = ChaseCamera.Mode.COCKPIT
			tc._update(1.0 / 60.0)
			if pid in [1, 12, 13, 16, 22]:
				check(not tp._model._ego_hidden_meshes.is_empty(),
						"Pilot %d must have cockpit/pilot upper geometry prepared for ego hide" % pid)
				var hidden_ok := true
				for em: MeshInstance3D in tp._model._ego_hidden_meshes:
					if em.visible:
						hidden_ok = false
				check(hidden_ok, "Pilot %d upper obstructing meshes must be hidden in Mode.COCKPIT (unshaded)" % pid)
			# Verify visible remaining cockpit vertices obey the Anakin-height upper sightline limit
			# and retain substantial forward cockpit hull (regression guard for underslung cockpits like Clegg).
			var eye_l := tp._model.rest_eye_local
			var fwd_vis_verts := 0
			for mi: MeshInstance3D in tp._model._cockpit_part.find_children("*", "MeshInstance3D", true, false):
				if not mi.visible or mi.mesh == null or tp._model._ego_hidden_meshes.has(mi):
					continue
				var rel := PodModel._rel(mi, tp._model._lean)
				var is_shown := PodModel._shown(mi, tp._model._lean)
				for s in mi.mesh.get_surface_count():
					for v: Vector3 in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
						var p := rel * v
						if is_shown and p.z < eye_l.z - 0.1 * Pod.UNIT:
							fwd_vis_verts += 1
						var dxz := Vector2(p.x - eye_l.x, p.z - eye_l.z).length()
						var y_lim := eye_l.y + minf(-0.04 * Pod.UNIT, PodModel.EGO_CLIP_SLOPE * dxz)
						check(p.y <= y_lim + 0.015,
								"Pilot %d remaining visible cockpit vertex exceeds Anakin-height clip (y=%.3f > lim=%.3f)" % [pid, p.y, y_lim])
			if pid in [0, 1, 12, 16, 22]:
				check(fwd_vis_verts >= 100,
						"Pilot %d must retain substantial visible forward cockpit hull in Mode.COCKPIT (got %d)" % [pid, fwd_vis_verts])
			tc.mode = ChaseCamera.Mode.NEAR
			tc._update(1.0 / 60.0)
			for em: MeshInstance3D in tp._model._ego_hidden_meshes:
				check(em.visible, "Pilot %d upper cockpit must restore outside Mode.COCKPIT" % pid)
			# Helmet-Cam roll cap & pitch stability vs real spring bounce, pitch whip & steep bank.
			tc.mode = ChaseCamera.Mode.COCKPIT
			tc._update(1.0 / 60.0)
			tp.rotation_degrees.z = 0.0
			tp.turn_rate = -tp.stats.max_turn_rate * 0.9 if tp.stats else -60.0
			tp.speed_value = 320.0
			tp.ground_dist = tp.stats.hover_height if tp.stats else 4.0
			tp._model.animate(tp, 1.0 / 30.0)
			tp._model._spring_vel = Vector3(1.5, 4.0, 1.0)
			var max_pitch_deg := 0.0
			for _k in 30:
				tp._model.animate(tp, 1.0 / 30.0)
				tc._update(1.0 / 30.0)
				max_pitch_deg = maxf(max_pitch_deg, absf(rad_to_deg(asin(clampf((-tc.global_basis.z).y, -1.0, 1.0)))))
			var head_eye := tp.cockpit_eye()
			check(head_eye != null and tc.global_position.distance_to(head_eye.global_position) < 0.001,
					"Pilot %d Helmet-Cam must stay glued 1:1 to helmet eye during bounce/bank (d=%.4f)" % [pid, tc.global_position.distance_to(head_eye.global_position)])
			check(head_eye != null and (-tc.global_basis.z).dot(-head_eye.global_basis.z.normalized()) > 0.999,
					"Pilot %d Helmet-Cam heading must stay locked 1:1 to helmet eye forward" % pid)
			check(tc.near <= 0.02, "Cockpit near plane must clear hull rims cleanly (got %.3f)" % tc.near)
			var cam_roll_deg := absf(rad_to_deg(asin(clampf(tc.global_basis.x.y, -1.0, 1.0))))
			var cam_pitch_deg := absf(rad_to_deg(asin(clampf((-tc.global_basis.z).y, -1.0, 1.0))))
			check(cam_roll_deg <= 12.5,
					"Helmet-Cam roll must stay calm <= 12.5° under turn bank (got %.2f°)" % cam_roll_deg)
			if head_eye != null:
				var fwd_w := (-tc.global_basis.z).normalized()
				var cam_u := (tc.global_basis.y - fwd_w * tc.global_basis.y.dot(fwd_w)).normalized()
				var eye_u := (head_eye.global_basis.y - fwd_w * head_eye.global_basis.y.dot(fwd_w)).normalized()
				var rel_roll_deg := rad_to_deg(acos(clampf(cam_u.dot(eye_u), -1.0, 1.0)))
				check(rel_roll_deg <= ChaseCamera.HELMET_NECK_MAX_DEG + 2.0,
						"Pilot %d Helmet-Cam relative neck roll must stay <= %.1f° (got %.2f°)" % [pid, ChaseCamera.HELMET_NECK_MAX_DEG + 2.0, rel_roll_deg])
			check(max_pitch_deg <= 5.5 and cam_pitch_deg < 4.0,
					"Helmet-Cam heading must stay calm without 40° cockpit spring pitch whip (max=%.2f°, end=%.2f°)" % [max_pitch_deg, cam_pitch_deg])
			if pid in [0, 1, 2, 12] and tp._model._turners.size() > 2:
				var cam_inv := tc.global_transform.affine_inverse()
				var tan_half := tan(deg_to_rad(tc.fov * 0.5))
				var max_ndc_y := -INF
				for cn: Node in tp._model._turners[2].find_children("*", "MeshInstance3D", true, false):
					var cmi := cn as MeshInstance3D
					if cmi and cmi.mesh and cmi.visible and cmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
						var cxf := cam_inv * cmi.global_transform
						for si in cmi.mesh.get_surface_count():
							for cv: Vector3 in cmi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
								var cp := cxf * cv
								if cp.z < -0.05:
									max_ndc_y = maxf(max_ndc_y, cp.y / (-cp.z * tan_half))
				check(max_ndc_y <= 0.0,
						"Pilot %d cockpit must stay strictly below screen center during bank/bounce (max_ndc_y=%.3f)" % [pid, max_ndc_y])
			tc.free()
			tp.free()

	if not failed:
		# Verify dynamic cockpit (cockpit_comfort = false): authentic cockpit swing with damped
		# roll, travel-direction tracking, 1:1 eye anchor, and clean sightline without clipping.
		Controls.cockpit_comfort = false
		for pid in [0, 12]:
			var dp := Pod.new()
			dp.pilot = pid
			dp.stats = PodStats.by_id(pid)
			add_child(dp)
			dp.set_physics_process(false)
			await get_tree().process_frame
			var dc := ChaseCamera.new()
			dc.target = dp
			add_child(dc)
			dc.mode = ChaseCamera.Mode.COCKPIT
			dc._update(1.0 / 60.0)
			dp.turn_rate = -dp.stats.max_turn_rate * 0.9 if dp.stats else -60.0
			dp.speed_value = 320.0
			dp.velocity_dir = (-dp.global_basis.z + dp.global_basis.x * 0.22).normalized() * 320.0
			dp.ground_dist = dp.stats.hover_height if dp.stats else 4.0
			dp._model._spring_vel = Vector3(1.5, 4.0, 1.0)
			for _k in 24:
				dp._model.animate(dp, 1.0 / 30.0)
				dc._update(1.0 / 30.0)
			var dyn_eye := dp.cockpit_eye()
			check(dyn_eye != null and dc.global_position.distance_to(dyn_eye.global_position) < 0.001,
					"Pilot %d dynamic cockpit must stay glued 1:1 to eye" % pid)
			var dyn_roll := absf(rad_to_deg(asin(clampf(dc.global_basis.x.y, -1.0, 1.0))))
			check(dyn_roll <= 14.0, "Pilot %d dynamic cockpit roll must be damped <= 14° (got %.2f°)" % [pid, dyn_roll])
			# Compare swung hull basis vs travel look direction to verify dynamic swing exists
			var eye_fwd := -dyn_eye.global_basis.z.normalized()
			var cam_fwd := -dc.global_basis.z.normalized()
			var swing_deg := rad_to_deg(acos(clampf(eye_fwd.dot(cam_fwd), -1.0, 1.0)))
			check(swing_deg > 1.0, "Pilot %d dynamic cockpit hull should swing noticeably vs travel direction (got %.2f°)" % [pid, swing_deg])
			if dp._model._turners.size() > 2:
				var cam_inv := dc.global_transform.affine_inverse()
				var tan_half := tan(deg_to_rad(dc.fov * 0.5))
				var max_center_ndc_y := -INF
				var max_in_frustum_y := -INF
				var aspect := 16.0 / 9.0
				for cn: Node in dp._model._turners[2].find_children("*", "MeshInstance3D", true, false):
					var cmi := cn as MeshInstance3D
					if cmi and cmi.mesh and cmi.visible and cmi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
						var cxf := cam_inv * cmi.global_transform
						for si in cmi.mesh.get_surface_count():
							for cv: Vector3 in cmi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
								var cp := cxf * cv
								if cp.z < -0.05:
									var ny := cp.y / (-cp.z * tan_half)
									var nx := cp.x / (-cp.z * tan_half * aspect)
									if absf(nx) < 0.35:
										max_center_ndc_y = maxf(max_center_ndc_y, ny)
									if absf(nx) <= 1.0:
										max_in_frustum_y = maxf(max_in_frustum_y, ny)
				check(max_center_ndc_y <= 0.05,
						"Pilot %d dynamic cockpit center sightline must stay clear (max_center_ndc_y=%.3f)" % [pid, max_center_ndc_y])
				check(max_in_frustum_y <= 0.20,
						"Pilot %d dynamic cockpit side cowls must not block upper frustum corners (max_in_frustum_y=%.3f)" % [pid, max_in_frustum_y])
			dc.free()
			dp.free()

	Controls.cockpit_comfort = false
	if not failed:
		print("PASS in-race cockpit camera Helmet-Cam stabilization, eye reset, and ego geometry clipping")
	get_tree().quit(1 if failed else 0)
