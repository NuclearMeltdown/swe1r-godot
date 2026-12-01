class_name Weather
extends MultiMeshInstance3D
## swrWeather: snow and rain sprites round the camera (swrWeather_RenderParticles 0x42cca0),
## set up per track by swrPlayerHUD_SetupTrackOverlay (0x464010) and thickened lap by lap on
## the snow planet by the judge. The cMan switches it off every frame its pod stands on ground
## whose vehicle reaction has 0x800 (0x451a80 sets fog_flag 8, 0x453ff9 reads it).
##
## Spawning, falling, sizes and colours follow the original. Drawn prettier (effects may
## deviate): three sprites per original slot, soft streaks along the motion seen by the
## camera (the PC port's streak draw was an empty stub), a fade where the original popped.

const SLOTS := 80
const DENSITY := 3
const NO_WEATHER := 0x800                 # vehicle reaction bit of the ground under the pod
static var sun_alpha := -1                # SetSunSpriteAlpha_Maybe (0x42c2d0) for the W8 sun

var camera: Camera3D
var pod: Pod
var planet := -1
var number := 0
var cap := 0                              # swrWeather_particleCap, slots in use
var velocity := Vector2(20.0, 50.0)      # swrWeather_velocityX/Y, units/s (statics 20, 50)
var stretch := 1.0                        # swrWeather_stretchFactor
var tint := Color.WHITE                   # swrWeather_particleColor

var _pos := PackedVector3Array()
var _alive := PackedByteArray()
var _age := PackedFloat32Array()
var _fade := 0.0
var _probe := 0
var _cam_prev := Vector3.ZERO
var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()


## swrPlayerHUD_SetupTrackOverlay: snow on planet 1, rain on planet 4, not on number 3.
func setup(planet_: int, number_: int) -> void:
	planet = planet_
	number = number_
	sun_alpha = -1
	cap = 0
	stretch = 1.0
	if planet == 1 and number != 3:
		tint = Color8(0xe6, 0xe6, 0xff, 0xc8)
		match number:
			1:
				velocity = Vector2(25.0, 45.0)
				cap = 20
			2:
				velocity = Vector2(20.0, 60.0)
				cap = 40
				sun_alpha = 0x80
	elif planet == 4 and number != 3:
		tint = Color8(255, 255, 255, 0x28)
		stretch = 7.0
		if number == 0:
			cap = 20
			velocity = Vector2(10.0, 300.0)
		else:
			velocity = Vector2(50.0, 1000.0)
			cap = 60


## The judge when the local pod crosses the line on the snow planet; lap = laps done before.
func on_lap(lap: int) -> void:
	if planet != 1:
		return
	match number:
		0:
			if lap == 0:
				velocity = Vector2(25.0, 45.0)
				cap = 20
			else:
				cap = 60
				velocity = Vector2(20.0, 60.0)
				sun_alpha = 0x80
		1:
			if lap == 0:
				cap = 60
				velocity = Vector2(20.0, 60.0)
				sun_alpha = 0x80
			else:
				_storm()
		2:
			if lap == 0:
				cap = 80
				velocity = Vector2(10.0, 60.0)
				sun_alpha = 0x40
			else:
				_storm()


func _storm() -> void:
	cap = 80
	velocity = Vector2(10.0, 90.0)
	stretch = 1.0
	sun_alpha = 0x14


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	var n := SLOTS * DENSITY
	_pos.resize(n)
	_alive.resize(n)
	_age.resize(n)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = n
	mm.visible_instance_count = 0
	multimesh = mm
	var sh := Shader.new()
	sh.code = SHADER.replace("BLEND", "blend_add" if velocity.y > 100.0 else "blend_mix")
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	var tex: Texture2D = load("res://data/sprites/109.png") if ResourceLoader.exists("res://data/sprites/109.png") else null
	_mat.set_shader_parameter("sprite", tex)
	material_override = _mat
	if camera:
		_cam_prev = camera.global_position


func _ground_says_off() -> bool:
	if pod == null or pod.track == null:
		return false
	var m := pod.terrain_mesh
	return m >= 0 and m < pod.track.mesh_reaction.size() and pod.track.mesh_reaction[m] & NO_WEATHER != 0


func _process(dt: float) -> void:
	if camera == null:
		return
	var paused := get_tree().paused
	if paused:
		dt = 0.0
	var on := cap > 0 and not _ground_says_off()
	_fade = move_toward(_fade, 1.0 if on else 0.0, dt * 2.0)
	var mm := multimesh
	if _fade <= 0.0 and not on:
		_alive.fill(0)
		mm.visible_instance_count = 0
		_cam_prev = camera.global_position
		return
	var u := Pod.UNIT
	var cb := camera.global_basis
	var cp := camera.global_position
	var right := cb.x
	var fwd := -cb.z
	var up := cb.y
	var cam_vel := (cp - _cam_prev) / dt if dt > 0.0 else Vector3.ZERO
	_cam_prev = cp
	var mir := -1.0 if pod and pod.track and pod.track.mirrored else 1.0
	# orig z falls by velocityY, orig x drifts by -velocityX (0x42d2ea)
	var fall := Vector3(-velocity.x * mir, -velocity.y, 0.0) * u
	var rain := velocity.y > 100.0
	var rect := camera.get_viewport().get_visible_rect()
	var f240 := 120.0 / tan(deg_to_rad(camera.fov) * 0.5)
	var p_spawn := 1.0 - pow(0.7, dt * 60.0)     # 30 % a frame at 60 Hz
	var space := get_world_3d().direct_space_state
	var n := mini(cap, SLOTS) * DENSITY
	var shown := 0
	for i in n:
		if not _alive[i]:
			if not on or _rng.randf() >= p_spawn:
				continue
			# camera position plus random offsets along the camera basis, per component
			var p := cp
			p += Vector3(right.x * _r(800.0, -400.0), right.y * _r(800.0, -400.0), right.z * _r(800.0, -400.0)) * u
			p += fwd * _r(340.0, 10.0) * u
			p += Vector3(up.x * _r(190.0, 10.0), up.y * _r(190.0, 10.0), up.z * _r(190.0, 10.0)) * u
			_pos[i] = p
			_alive[i] = 1
			_age[i] = 0.0
		var p := _pos[i]
		if camera.is_position_behind(p):
			_alive[i] = 0
			continue
		var sp := camera.unproject_position(p)
		if not rect.has_point(sp):
			_alive[i] = 0
			continue
		var z := (p - cp).dot(fwd) / u                     # depth in original units
		# swrSprite_SetDim: 100/z * 0.15 of the 32-px sprite, at most 0.15 (snow) or 0.04 (rain)
		var size := 32.0 * minf(15.0, (0.04 if rain else 0.15) * z) / f240 * u
		var to_cam := (cp - p).normalized()
		var tail := -(fall - cam_vel) * stretch / 60.0
		tail -= to_cam * tail.dot(to_cam)
		var tl := tail.length()
		var ax := tail / tl if tl > size * 0.05 else right
		if tl <= size * 0.05:
			tl = 0.0
		var ay := to_cam.cross(ax).normalized()
		var t := Transform3D(Basis(ax * (size + tl), ay * size, to_cam * size), p + ax * tl * 0.5)
		mm.set_instance_transform(shown, t)
		_age[i] += dt
		mm.set_instance_custom_data(shown, Color((size + tl) / size, minf(_age[i] * 5.0, 1.0), 0.0, 0.0))
		shown += 1
		_pos[i] = p + fall * dt
	# the original drops a sprite the frame after the z-buffer hides it; here a few rays a frame
	for k in 4:
		if n == 0:
			break
		_probe = (_probe + 1) % n
		if _alive[_probe]:
			var q := PhysicsRayQueryParameters3D.create(cp, _pos[_probe])
			if not space.intersect_ray(q).is_empty():
				_alive[_probe] = 0
	mm.visible_instance_count = shown
	var c := tint
	c.a *= _fade * (0.5 if paused else 1.0)
	_mat.set_shader_parameter("tint", c)


func _r(span: float, low: float) -> float:
	return _rng.randf() * span + low


const SHADER := """
shader_type spatial;
render_mode unshaded, BLEND, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D sprite : source_color, filter_linear, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
varying float ratio;
varying float age;
void vertex() {
	ratio = max(INSTANCE_CUSTOM.x, 1.0);
	age = INSTANCE_CUSTOM.y;
}
void fragment() {
	// x along the streak in sprite widths: the head's sprite at 0, smeared toward the tail
	float x = UV.x * ratio;
	float cx = clamp(x, 0.5, ratio - 0.5);
	vec4 s = texture(sprite, vec2(x - cx, UV.y - 0.5) + 0.5);
	float t = ratio > 1.01 ? clamp((x - 0.5) / (ratio - 1.0), 0.0, 1.0) : 0.0;
	ALBEDO = tint.rgb * s.rgb;
	ALPHA = tint.a * s.a * mix(1.0, 0.15, t) * age;
}
"""
