extends Node3D
## GPU regression: a presentation world draws over a main-world opaque occluder,
## while ordinary archive materials and the actor's own triangles retain depth.

const Presentation = preload("res://scripts/model_presentation.gd")


func _ready() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128, 64)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color.BLACK
	viewport.add_child(environment)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	camera.position = Vector3(0, 0, 5)
	viewport.add_child(camera)
	camera.current = true
	var opaque := StandardMaterial3D.new()
	opaque.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	opaque.cull_mode = BaseMaterial3D.CULL_DISABLED
	opaque.albedo_color = Color.BLUE
	for x in [-1.0, 1.0]:
		var occluder := _triangle(Color.WHITE, opaque)
		occluder.position = Vector3(x, 0, 1)
		viewport.add_child(occluder)
	var fixture := {lit = false, cull = 1,
			cc = ["011f041f", "07070704", "1f1f1f00", "07070700"]}
	var overlay_material := OrigModel.material_from(fixture)
	var ordinary_material := OrigModel.material_from(fixture)
	var model := Node3D.new()
	model.position.x = -1.0
	model.add_child(_actor(overlay_material))
	viewport.add_child(model)
	var ordinary := _triangle(Color.RED, ordinary_material)
	ordinary.position.x = 1.0
	viewport.add_child(ordinary)
	var before := await _pixels(viewport)
	if not _expect(before, 32, Color.BLUE, "presentation model before overlay"):
		return
	if not _expect(before, 96, Color.BLUE, "ordinary material before overlay"):
		return
	var placement := model.transform
	var presentation := Presentation.new()
	viewport.add_child(presentation)
	presentation.configure(camera)
	presentation.add_model(model)
	presentation.sync_camera()
	if model.transform != placement:
		_fail("Presentation overlay changed the model's world placement")
		return
	var after := await _pixels(viewport)
	if not _expect(after, 32, Color.RED, "presentation model after overlay"):
		return
	if not _expect(after, 96, Color.BLUE, "ordinary material after overlay"):
		return
	print("PASS presentation overlay pixels: blue occlusion before, red actor behind blue after; actor self-depth and ordinary archive depth retained; placement unchanged")
	get_tree().quit(0)


func _actor(material: Material) -> MeshInstance3D:
	# The green triangle follows the red one in the same draw, one unit farther
	# away. It must remain hidden by red when the presentation world is rendered.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(-0.75, -0.75, 0), Vector3(0, 0.75, 0), Vector3(0.75, -0.75, 0),
			Vector3(-0.75, -0.75, -1), Vector3(0, 0.75, -1), Vector3(0.75, -0.75, -1)])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([
			Color.RED, Color.RED, Color.RED, Color.GREEN, Color.GREEN, Color.GREEN])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance


func _triangle(color: Color, material: Material) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(-0.75, -0.75, 0), Vector3(0, 0.75, 0), Vector3(0.75, -0.75, 0)])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([color, color, color])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance


func _pixels(viewport: SubViewport) -> Image:
	for frame in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _expect(pixels: Image, x: int, expected: Color, context: String) -> bool:
	if pixels.is_empty():
		_fail("Presentation overlay test requires a rendering display")
		return false
	var actual := pixels.get_pixel(x, 32)
	if absf(actual.r - expected.r) > 0.15 or absf(actual.g - expected.g) > 0.15 \
			or absf(actual.b - expected.b) > 0.15:
		_fail("%s: expected %s, got %s" % [context, expected, actual])
		return false
	return true


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
