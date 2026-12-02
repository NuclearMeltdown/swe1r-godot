extends Node3D

const DEBRIS := preload("res://scripts/pod_debris.gd")
var _failures: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	var model := PodModel.new()
	add_child(model)
	model.setup(0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var source: Node3D = model._turners[0]
	var source_triangles := 0
	for mi: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not DEBRIS._shown(mi, source):
			continue
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var count: int = arrays[Mesh.ARRAY_INDEX].size() if arrays[Mesh.ARRAY_INDEX] != null else 0
			source_triangles += (count if count > 0 else arrays[Mesh.ARRAY_VERTEX].size()) / 3
	var pieces := DEBRIS.build(source, Vector3.FORWARD * 20.0, 512, rng)
	_check(pieces.size() >= 3 and pieces.size() <= DEBRIS.PIECES,
			"Original engine was not split into several bounded pieces")
	var triangles := 0
	for body: RigidBody3D in pieces:
		_check(body.collision_layer == 0 and body.collision_mask == 512,
				"Debris becomes a ground surface or ignores active track layers")
		_check(body.linear_velocity.length() > 10.0, "Debris lost pod momentum")
		var visual := body.get_child(0) as MeshInstance3D
		for s in visual.mesh.get_surface_count():
			triangles += visual.mesh.surface_get_array_len(s) / 3
			var mat := visual.mesh.surface_get_material(s) as ShaderMaterial
			_check(mat != null and float(mat.get_shader_parameter("fade")) == 1.0,
					"Debris inherited the wreck's blinking material")
		add_child(body)
	_check(source_triangles > 0 and triangles == source_triangles, "Original engine geometry was lost")
	model._origs[0].set_fade(0.0)
	for body: RigidBody3D in pieces:
		var visual := body.get_child(0) as MeshInstance3D
		_check(float((visual.mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter("fade")) == 1.0,
				"Wreck fade still mutates detached pieces")
	model._debris_bodies.assign(pieces)
	model._debris_entries.clear()
	for body: RigidBody3D in pieces:
		model._debris_entries.append({
			body = body,
			age = 0.0,
			life = DEBRIS.LIFE,
			permanent = false,
			settled = false,
			blend_swapped = false,
		})
	model._debris_was_dead = true
	var pod := Pod.new()
	model._spin_out(pod, 0, 0.016)
	pod.free()
	_check(model._debris_bodies.size() == pieces.size(), "Non-hardcore respawn must keep debris on track instead of clearing immediately")
	for body: RigidBody3D in pieces:
		_check(not body.is_queued_for_deletion(),
				"Non-hardcore debris must remain active immediately after respawn")
	# Advance to settle freeze (~5 s) and smooth fade window (26..30 s).
	for _s in 6:
		model._step_debris_pieces(1.0)
	_check(pieces[0].freeze and pieces[0].collision_mask == 0, "Settled non-hardcore debris must freeze physics")
	for _s in 22:
		model._step_debris_pieces(1.0)
	var vis0 := pieces[0].get_child(0) as MeshInstance3D
	var mid_mat := vis0.mesh.surface_get_material(0) as ShaderMaterial
	var mid_op := float(mid_mat.get_shader_parameter("opacity"))
	_check(mid_op > 0.05 and mid_op < 0.85,
			"Non-hardcore debris must fade out smoothly during the last 4 s before 30 s cleanup (op=%.2f)" % mid_op)
	for _s in 4:
		model._step_debris_pieces(1.0)
	_check(model._debris_bodies.is_empty(), "Non-hardcore debris must be removed once 30 s lifetime expires")
	for body: RigidBody3D in pieces:
		_check(body.is_queued_for_deletion(), "Expired non-hardcore debris body must be freed")
	_check(not model._binder_lights.is_empty(), "Coupling has no real light")
	for link: Array in model._binders:
		var beam := link[0].get_child(0) as OrigModel
		_check(beam != null and not beam.nodes[2].visible, "Coupling still draws its broad pink halo")
		_check(beam._anims.size() == 3 and beam._anims[0].frames.size() == 17
				and beam._anims[1].frames.size() == 17, "Coupling lost original animated strips")
		var before: Texture2D = beam._materials[0].get_shader_parameter("tex")
		beam._animate(0.12)
		_check(beam._materials[0].get_shader_parameter("tex") != before, "Coupling texture does not animate")
	for light: OmniLight3D in model._binder_lights:
		_check(light.light_energy > 0.0 and light.omni_range > 0.0 and not light.shadow_enabled,
				"Coupling light is disabled or adds per-pod shadow maps")
	# Regression: a respawn and then scene teardown happen cleanly without freed-capture SCRIPT ERROR.
	var respawned := Pod.new()
	model._spawn_debris(0, respawned)
	respawned.free()
	await get_tree().process_frame
	_check(not model._debris_bodies.is_empty(), "Real debris spawn did not attach pieces")
	# Verify Hardcore permanence past 30 s.
	var hc_pod := Pod.new()
	hc_pod.no_respawn = true
	model._debris_emitted.fill(0)
	model._spawn_debris(1, hc_pod)
	hc_pod.free()
	await get_tree().process_frame
	_check(not model._hardcore_bodies.is_empty(), "Hardcore debris did not attach")
	for _s in 34:
		model._step_debris_pieces(1.0)
	_check(model._debris_bodies.is_empty() and not model._hardcore_bodies.is_empty(),
			"Non-hardcore debris must vanish after 30 s while Hardcore wreckage remains permanent")
	model._clear_debris()
	model.queue_free()
	await get_tree().process_frame
	if _failures.is_empty():
		print("PASS original engine fragments, 30s non-hardcore persistence & fade, hardcore permanence, and cleanup")
	else:
		for failure: String in _failures:
			push_error(failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
