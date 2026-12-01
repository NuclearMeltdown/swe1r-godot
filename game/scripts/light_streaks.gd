extends CanvasLayer
## Original world-space light stars: Data/LStr (0x465480), sprites127/128 and projection
## (0x42c800). Occlusion uses the actual collision world instead of PC Z-buffer sampling.

const MAX_LIGHTS := 10
const GLOW_SLOT := 151
const STREAK_SLOT := 141
const POOL_MAX := 16
const POOL_REACH := 160.0
const POOL_FADE_START := 115.0
var track
var _ui := Ui320.new()
var _pool: Array[OmniLight3D] = []
var _pool_root: Node3D
var _pool_base_energy := 2.4
var _pool_base_color := Color.WHITE
var _pool_base_range := 28.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ui.wide_layout = true
	for i in MAX_LIGHTS:
		_ui.tga_slots[GLOW_SLOT + i] = Ui320.texture(127)
		_ui.tga_slots[STREAK_SLOT + i] = Ui320.texture(128)
		_ui.screen_space_slots[GLOW_SLOT + i] = true
		_ui.screen_space_slots[STREAK_SLOT + i] = true
	add_child(_ui)
	_setup_pool()


func _setup_pool() -> void:
	if track == null:
		return
	var style := Scenery.lamp_style(int(track.planet), int(track.planet_track))
	_pool_base_energy = float(style.energy)
	_pool_base_color = Color(style.color)
	_pool_base_range = float(style.range)
	_pool_root = Node3D.new()
	_pool_root.name = "TrackLightPool"
	track.add_child(_pool_root)
	for i in POOL_MAX:
		var light := OmniLight3D.new()
		light.light_color = _pool_base_color
		light.omni_range = _pool_base_range
		light.omni_attenuation = 1.4
		light.shadow_enabled = false
		light.light_energy = 0.0
		light.visible = false
		_pool_root.add_child(light)
		_pool.append(light)


func _update_pool(camera: Camera3D) -> void:
	if _pool.is_empty():
		return
	var active_max := 5 if Controls.graphics_quality == 0 else POOL_MAX
	var cam_pos := camera.global_position
	var reach2 := POOL_REACH * POOL_REACH
	var best: Array[Array] = []
	for p: Vector3 in track.light_streaks:
		var d2 := cam_pos.distance_squared_to(p)
		if d2 <= reach2:
			best.append([d2, p, _pool_base_color, _pool_base_range, _pool_base_energy])
	for em: Dictionary in track.emissive_lights:
		var ep: Vector3 = em.pos
		var d2 := cam_pos.distance_squared_to(ep)
		if d2 <= reach2:
			best.append([d2, ep, em.color, float(em.range), float(em.energy)])
	if best.size() > 1:
		best.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var paused := get_tree().paused
	var used := mini(best.size(), active_max)
	for i in _pool.size():
		var light := _pool[i]
		if i < used:
			var dist := sqrt(float(best[i][0]))
			var fade := 1.0 if dist <= POOL_FADE_START else clampf(1.0 - (dist - POOL_FADE_START) / (POOL_REACH - POOL_FADE_START), 0.0, 1.0)
			light.global_position = best[i][1]
			light.light_color = best[i][2]
			light.omni_range = float(best[i][3])
			light.light_energy = float(best[i][4]) * fade * (0.75 if paused else 1.0)
			light.visible = light.light_energy > 0.01
		else:
			light.light_energy = 0.0
			light.visible = false


func _process(_dt: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if track == null or camera == null:
		return
	_update_pool(camera)
	var candidates := project_lights(camera, get_viewport().get_visible_rect().size,
			track.light_streaks, track.collision_mask_for(track.visual_toggles), track.light_streak_distance)
	var tint := Color(1, 1, 1, 128.0 / 255.0 if get_tree().paused else 1.0)
	for i in candidates.size():
		var light: Dictionary = candidates[i]
		_ui.sprite(STREAK_SLOT + i, light.pos.x, light.pos.y, 1.0, 1.0,
				tint, Ui320.CENTRED | Ui320.ROTATE, light.rotation)
		_ui.sprite(GLOW_SLOT + i, light.pos.x, light.pos.y, light.scale, light.scale,
				tint, Ui320.CENTRED | Ui320.ROTATE, light.rotation)


## At most ten visible source points, in archive order, as the original forty-entry pool.
## Coordinates/sizes remain in 320x240 design space at every display resolution.
static func project_lights(camera: Camera3D, viewport: Vector2, points: PackedVector3Array,
		mask: int, reach := 1500.0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var k := viewport.y / Ui320.H
	if k <= 0.0:
		return result
	var width := viewport.x / k
	var space := camera.get_world_3d().direct_space_state
	for i in mini(points.size(), 40):
		var point := points[i]
		var delta := point - camera.global_position
		if delta.length() >= reach * Pod.UNIT or camera.is_position_behind(point):
			continue
		var pixel := camera.unproject_position(point)
		var p := pixel / k
		if p.x <= 0.0 or p.x >= width or p.y <= 0.0 or p.y >= Ui320.H:
			continue
		# Stop just before the light so its own lamp geometry cannot hide the sprite.
		var end := point - delta.normalized() * 0.25 * Pod.UNIT
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(camera.global_position, end, mask)).is_empty():
			continue
		var depth := -(camera.global_transform.affine_inverse() * point).z / Pod.UNIT
		var scale := minf(2.0, 100.0 / depth) if depth > 0.1 else 2.0
		result.append({pos = p, scale = scale, rotation = (width * 0.5 - p.x) / 3.0, source = i})
		if result.size() == MAX_LIGHTS:
			break
	return result
