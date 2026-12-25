extends CanvasLayer
## Original world-space light stars: Data/LStr (0x465480), sprites127/128 and projection
## (0x42c800). Occlusion uses the actual collision world instead of PC Z-buffer sampling.

const MAX_LIGHTS := 10
const GLOW_SLOT := 151
const STREAK_SLOT := 141
const POOL_MAX := 16
const POOL_REACH := 160.0
const POOL_FADE_START := 115.0
static var _ray_q: PhysicsRayQueryParameters3D

var track
var _ui := Ui320.new()
var _pool: Array[OmniLight3D] = []
var _pool_root: Node3D
var _pool_base_energy := 2.4
var _pool_base_color := Color.WHITE
var _pool_base_range := 28.0
var _pool_tick := 0
var _pool_last_cam := Vector3(1e9, 1e9, 1e9)
var _pool_d2 := PackedFloat32Array()
var _pool_pos := PackedVector3Array()
var _pool_col := PackedColorArray()
var _pool_rng := PackedFloat32Array()
var _pool_eng := PackedFloat32Array()
var _occ_frame := -1
var _occ_cache := {}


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
	_pool_d2.resize(POOL_MAX)
	_pool_pos.resize(POOL_MAX)
	_pool_col.resize(POOL_MAX)
	_pool_rng.resize(POOL_MAX)
	_pool_eng.resize(POOL_MAX)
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


func _insert_pool_cand(used: int, cap: int, d2: float, p: Vector3, col: Color, rng: float, eng: float) -> int:
	if used == cap and d2 >= _pool_d2[used - 1]:
		return used
	var ins := used if used < cap else cap - 1
	while ins > 0 and _pool_d2[ins - 1] > d2:
		ins -= 1
	var end_i := mini(used, cap - 1)
	for k in range(end_i, ins, -1):
		_pool_d2[k] = _pool_d2[k - 1]
		_pool_pos[k] = _pool_pos[k - 1]
		_pool_col[k] = _pool_col[k - 1]
		_pool_rng[k] = _pool_rng[k - 1]
		_pool_eng[k] = _pool_eng[k - 1]
	_pool_d2[ins] = d2
	_pool_pos[ins] = p
	_pool_col[ins] = col
	_pool_rng[ins] = rng
	_pool_eng[ins] = eng
	return mini(used + 1, cap)


func _update_pool(camera: Camera3D) -> void:
	if _pool.is_empty():
		return
	_pool_tick += 1
	var cam_pos := camera.global_position
	if _pool_tick < 3 and cam_pos.distance_squared_to(_pool_last_cam) <= 1.0:
		return
	_pool_tick = 0
	_pool_last_cam = cam_pos
	var active_max := 5 if Controls.graphics_quality == 0 else POOL_MAX
	var reach2 := POOL_REACH * POOL_REACH
	var used := 0
	for p: Vector3 in track.light_streaks:
		var d2 := cam_pos.distance_squared_to(p)
		if d2 <= reach2:
			used = _insert_pool_cand(used, active_max, d2, p, _pool_base_color, _pool_base_range, _pool_base_energy)
	for em: Dictionary in track.emissive_lights:
		var ep: Vector3 = em.pos
		var d2 := cam_pos.distance_squared_to(ep)
		if d2 <= reach2:
			used = _insert_pool_cand(used, active_max, d2, ep, em.color, float(em.range), float(em.energy))
	var paused := get_tree().paused
	for i in _pool.size():
		var light := _pool[i]
		if i < used:
			var dist := sqrt(_pool_d2[i])
			var fade := 1.0 if dist <= POOL_FADE_START else clampf(1.0 - (dist - POOL_FADE_START) / (POOL_REACH - POOL_FADE_START), 0.0, 1.0)
			light.global_position = _pool_pos[i]
			light.light_color = _pool_col[i]
			light.omni_range = _pool_rng[i]
			light.light_energy = _pool_eng[i] * fade * (0.75 if paused else 1.0)
			light.visible = light.light_energy > 0.01
		else:
			light.light_energy = 0.0
			light.visible = false


func _process(_dt: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if track == null or camera == null:
		return
	_update_pool(camera)
	var pf := Engine.get_physics_frames()
	if pf != _occ_frame:
		_occ_frame = pf
		_occ_cache.clear()
	var candidates := project_lights(camera, get_viewport().get_visible_rect().size,
			track.light_streaks, track.collision_mask_for(track.visual_toggles), track.light_streak_distance, _occ_cache)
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
		mask: int, reach := 1500.0, occ_cache: Variant = null) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var k := viewport.y / Ui320.H
	if k <= 0.0:
		return result
	var width := viewport.x / k
	var space := camera.get_world_3d().direct_space_state
	var cam_pos := camera.global_position
	var reach_m := reach * Pod.UNIT
	var reach_m2 := reach_m * reach_m
	if _ray_q == null:
		_ray_q = PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO)
	_ray_q.from = cam_pos
	_ray_q.collision_mask = mask
	for i in mini(points.size(), 40):
		var point := points[i]
		var delta := point - cam_pos
		var d2 := delta.length_squared()
		if d2 >= reach_m2 or camera.is_position_behind(point):
			continue
		var pixel := camera.unproject_position(point)
		var p := pixel / k
		if p.x <= 0.0 or p.x >= width or p.y <= 0.0 or p.y >= Ui320.H:
			continue
		# Stop just before the light so its own lamp geometry cannot hide the sprite.
		if occ_cache is Dictionary and (occ_cache as Dictionary).has(i):
			if bool((occ_cache as Dictionary)[i]):
				continue
		else:
			var d_len := sqrt(d2)
			_ray_q.to = point - (delta / maxf(d_len, 1e-5)) * 0.25 * Pod.UNIT
			var blocked := not space.intersect_ray(_ray_q).is_empty()
			if occ_cache is Dictionary:
				(occ_cache as Dictionary)[i] = blocked
			if blocked:
				continue
		var depth := -(camera.global_transform.affine_inverse() * point).z / Pod.UNIT
		var scale := minf(2.0, 100.0 / depth) if depth > 0.1 else 2.0
		result.append({pos = p, scale = scale, rotation = (width * 0.5 - p.x) / 3.0, source = i})
		if result.size() == MAX_LIGHTS:
			break
	return result
