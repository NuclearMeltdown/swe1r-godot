class_name ModelPresentation
extends CanvasLayer
## Isolated depth buffer for a menu model, composited above the room and below its UI.
## Normal material/depth rendering inside the viewport preserves the model's own surfaces.

var _source_camera: Camera3D
var _viewport: SubViewport
var _camera: Camera3D
var _holo_light: OmniLight3D
var _fill_light: DirectionalLight3D
var _anchor := Vector3.ZERO
var _has_anchor := false

func configure(source_camera: Camera3D) -> void:
	_source_camera = source_camera
	layer = 0
	if not _viewport:
		_viewport = SubViewport.new()
		_viewport.own_world_3d = true
		_viewport.transparent_bg = true
		_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
		add_child(_viewport)
		_camera = Camera3D.new()
		_viewport.add_child(_camera)
		_camera.current = true
		var we := WorldEnvironment.new()
		we.name = "PilotWorldEnv"
		var env := Environment.new()
		env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.88, 0.74, 0.58)
		env.ambient_light_energy = 0.42
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = 1.15
		we.environment = env
		_viewport.add_child(we)
		_holo_light = OmniLight3D.new()
		_holo_light.name = "HoloProjectorLight"
		_holo_light.light_color = Color(0.26, 0.96, 1.0)
		_holo_light.light_energy = 28.0
		_holo_light.omni_range = 42.0
		_holo_light.omni_attenuation = 0.72
		_holo_light.shadow_enabled = false
		_viewport.add_child(_holo_light)
		_fill_light = DirectionalLight3D.new()
		_fill_light.name = "CantinaFillLight"
		_fill_light.light_color = Color(1.0, 0.80, 0.56)
		_fill_light.light_energy = 0.72
		_fill_light.rotation_degrees = Vector3(-32.0, -38.0, 0.0)
		_fill_light.shadow_enabled = false
		_viewport.add_child(_fill_light)
		var display := TextureRect.new()
		display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		display.stretch_mode = TextureRect.STRETCH_SCALE
		display.mouse_filter = Control.MOUSE_FILTER_IGNORE
		display.texture = _viewport.get_texture()
		add_child(display)
	sync_camera()

func add_model(model: Node3D) -> void:
	var pose := model.global_transform if model.is_inside_tree() else model.transform
	if model.get_parent():
		model.reparent(_viewport,false)
	else:
		_viewport.add_child(model)
	model.global_transform = pose
	_anchor = pose.origin
	_has_anchor = true
	_position_holo_light()

func set_projector_light(energy: float, color := Color(0.26, 0.96, 1.0), world_pos := Vector3.INF) -> void:
	if _holo_light == null:
		return
	if world_pos != Vector3.INF:
		_anchor = world_pos
		_has_anchor = true
	_holo_light.light_color = color
	_holo_light.light_energy = energy
	_holo_light.visible = energy > 0.01
	_position_holo_light()

func _position_holo_light() -> void:
	if _holo_light == null or not _has_anchor:
		return
	var to_cam := Vector3(0.0, 0.0, -1.0)
	if is_instance_valid(_source_camera):
		var d := _source_camera.global_position - _anchor
		d.y = 0.0
		if d.length_squared() > 1e-4:
			to_cam = d.normalized()
	# Emitter sits slightly below and camera-side of the pilot's feet so the front torso/face catch bright cyan glow.
	_holo_light.global_position = _anchor + Vector3(0.0, -2.0, 0.0) + to_cam * 5.2

func _process(_dt: float) -> void:
	sync_camera()
	_position_holo_light()

func sync_camera() -> void:
	if not _viewport or not is_instance_valid(_source_camera):
		return
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	if not visible:
		return
	var source := _source_camera.get_viewport()
	var dimensions := Vector2i(source.get_visible_rect().size)
	if _viewport.size != dimensions:
		_viewport.size = dimensions
	_viewport.msaa_3d = source.msaa_3d
	_viewport.screen_space_aa = source.screen_space_aa
	_viewport.scaling_3d_scale = source.scaling_3d_scale
	_viewport.scaling_3d_mode = source.scaling_3d_mode
	_camera.keep_aspect = _source_camera.keep_aspect
	_camera.projection = _source_camera.projection
	_camera.fov = _source_camera.fov
	_camera.size = _source_camera.size
	_camera.near = _source_camera.near
	_camera.far = _source_camera.far
	_camera.frustum_offset = _source_camera.frustum_offset
	_camera.h_offset = _source_camera.h_offset
	_camera.v_offset = _source_camera.v_offset
	_camera.global_transform = _source_camera.global_transform
