extends Node3D
## Actual projector materials on the GPU: an opaque figure must occlude all three
## fields. The native no-Z-compare material is the negative control.

var failed := false

func _ready() -> void:
	var h := Hangar.new()
	h._projector_build()
	var materials: Array[ShaderMaterial] = []
	for index in [5,10,11]:
		materials.append(h._holo_projector._materials[index])
	h.free()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(128,64)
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
	camera.position = Vector3(0,0,5)
	viewport.add_child(camera)
	camera.current = true
	var opaque := StandardMaterial3D.new()
	opaque.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	opaque.cull_mode = BaseMaterial3D.CULL_DISABLED
	opaque.albedo_color = Color.BLUE
	var blocker := _triangle(opaque,Vector2.ZERO)
	blocker.position = Vector3(-1,0,1)
	viewport.add_child(blocker)
	var texture: Texture2D = materials[0].get_shader_parameter("tex")
	var texels := texture.get_image()
	var uv := Vector2.ZERO
	var highest := -1.0
	for y in texels.get_height():
		for x in texels.get_width():
			if texels.get_pixel(x,y).a > highest:
				highest = texels.get_pixel(x,y).a
				uv = (Vector2(x,y)+Vector2(0.5,0.5))/Vector2(texels.get_size())
	var left := _triangle(materials[0],uv)
	left.position.x = -1.0
	viewport.add_child(left)
	var right := _triangle(materials[0],uv)
	right.position.x = 1.0
	viewport.add_child(right)
	for index in materials.size():
		left.mesh.surface_set_material(0,materials[index])
		right.mesh.surface_set_material(0,materials[index])
		var pixels := await _pixels(viewport)
		check(not pixels.is_empty(),"Hologram depth test requires a rendering display")
		if pixels.is_empty():
			break
		var hidden := pixels.get_pixel(32,32)
		var visible := pixels.get_pixel(96,32)
		check(hidden.g < 0.01 and hidden.b > 0.95,"Projector field %d shines through opaque figure: %s" % [index,hidden])
		check(visible.g > 0.03,"Projector field %d vanished when unoccluded: %s" % [index,visible])
	var native := materials[0].duplicate() as ShaderMaterial
	native.shader = OrigModel._shader(true,false)
	left.mesh.surface_set_material(0,native)
	var native_pixels := await _pixels(viewport)
	if not native_pixels.is_empty():
		check(native_pixels.get_pixel(32,32).g > 0.03,"Negative control failed to reproduce native through-figure beam")
	print("FAIL hologram field depth" if failed else "PASS all three actual projector fields: opaque figure occludes beam, unoccluded beam visible; native no-depth negative control reproduces bleed")
	get_tree().quit(1 if failed else 0)

func _triangle(material: Material, uv: Vector2) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.75,-0.75,0),Vector3(0,0.75,0),Vector3(0.75,-0.75,0)])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE,Color.WHITE,Color.WHITE])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([uv,uv,uv])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,material)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance

func _pixels(viewport: SubViewport) -> Image:
	for frame in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)
