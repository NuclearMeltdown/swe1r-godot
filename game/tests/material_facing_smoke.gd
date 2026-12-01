extends Node3D
## Render regression for the two native, opposite-facing coplanar Aquilaris water layers.


func _ready() -> void:
	OrigModel.shaded = true
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color.BLACK
	add_child(env)
	var mesh := ArrayMesh.new()
	for upper in [true, false]:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var vertices := PackedVector3Array([Vector3(-2, 0, -2), Vector3(-2, 0, 2), Vector3(2, 0, 2),
				Vector3(-2, 0, -2), Vector3(2, 0, 2), Vector3(2, 0, -2)])
		if not upper:
			vertices.reverse()
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var colors := PackedColorArray()
		for v in vertices:
			colors.append(Color.BLUE if upper else Color.RED)
		arrays[Mesh.ARRAY_COLOR] = colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1,
				OrigModel.material_from({lit = false, cull = 1,
						cc = ["011f041f", "07070704", "1f1f1f00", "07070700"]}, -1, true))
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	add_child(instance)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.0
	add_child(camera)
	camera.current = true
	for upper in [true, false]:
		camera.position = Vector3(0, 5 if upper else -5, 0)
		camera.look_at(Vector3.ZERO, Vector3.BACK)
		for frame in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		if image.is_empty():
			push_error("Material facing test requires a rendering display")
			get_tree().quit(1)
			return
		var color := image.get_pixel(image.get_width() / 2, image.get_height() / 2)
		var expected := color.b > 0.8 and color.r < 0.1 if upper else color.r > 0.8 and color.b < 0.1
		if not expected:
			push_error("Native one-sided water showed wrong face from %s: %s" % ["above" if upper else "below", color])
			get_tree().quit(1)
			return
	# Pod/archive materials use the established two-sided path, irrespective of native
	# flags. The track-only convention must never make their outside faces disappear.
	var pod_mesh := ArrayMesh.new()
	pod_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(0))
	pod_mesh.surface_set_material(0, OrigModel.material_from({lit = false, cull = 1,
			cc = ["011f041f", "07070704", "1f1f1f00", "07070700"]}))
	instance.mesh = pod_mesh
	for upper in [true, false]:
		camera.position = Vector3(0, 5 if upper else -5, 0)
		camera.look_at(Vector3.ZERO, Vector3.BACK)
		for frame in 4: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var pixels := get_viewport().get_texture().get_image()
		var colour := pixels.get_pixel(pixels.get_width() / 2, pixels.get_height() / 2)
		if colour.b < 0.8:
			push_error("Archive-model material disappeared from one side")
			get_tree().quit(1)
			return
	print("PASS track water faces above/below; archive-model faces visible from both sides")
	get_tree().quit(0)
