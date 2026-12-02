extends Node3D
## User-requested in-race cockpit camera: the camera rides the animated cockpit eye node
## and only a damped roll reaches the view.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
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
		for pid in [0, 1, 12, 13, 16, 22]:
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
			# Helmet-Cam roll cap & pitch stability vs steep bank & cockpit spring whip.
			tc.mode = ChaseCamera.Mode.COCKPIT
			tc._update(1.0 / 60.0)
			tp.rotation_degrees.z = -60.0
			if tp._model._turners.size() > 2:
				tp._model._turners[2].rotation_degrees.x = 40.0
			for _k in 30:
				tc._update(1.0 / 30.0)
			var cam_roll_deg := absf(rad_to_deg(asin(clampf(tc.global_basis.x.y, -1.0, 1.0))))
			var cam_pitch_deg := absf(rad_to_deg(asin(clampf((-tc.global_basis.z).y, -1.0, 1.0))))
			check(cam_roll_deg <= ChaseCamera.HELMET_ROLL_MAX_DEG + 0.5,
					"Helmet-Cam roll must stay horizon-stabilized <= %.1f° under 60° bank (got %.2f°)" % [ChaseCamera.HELMET_ROLL_MAX_DEG, cam_roll_deg])
			check(cam_pitch_deg < 4.0,
					"Helmet-Cam heading must ignore 40° cockpit spring pitch whip (got %.2f°)" % cam_pitch_deg)
			tc.free()
			tp.free()

	if not failed:
		print("PASS in-race cockpit camera Helmet-Cam stabilization, eye reset, and ego geometry clipping")
	get_tree().quit(1 if failed else 0)
