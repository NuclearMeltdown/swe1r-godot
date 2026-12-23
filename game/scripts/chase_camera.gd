class_name ChaseCamera
extends Camera3D
## Race camera with the original modes (UpdateChaseCamera 0x452aa0, UpdateFirstPersonCamera
## 0x4528b0) plus the user-requested cockpit camera. The key cycles
## near → first person → cockpit → far; the wide first person (mode 5) is left out of the
## cycle, matching the earlier user-approved build. Free look (right stick/mouse) and
## look-back (original input bit 0x8 / flags0 0x100000) are both retained.

enum Mode { NEAR, FIRST, FIRST_WIDE, COCKPIT, FAR }
const ORDER := [Mode.NEAR, Mode.FIRST, Mode.COCKPIT, Mode.FAR]

static var chosen := Mode.NEAR

## PodVisualData (0x4c7088 + i·0x6c) +0x4c / +0x50: chase distance and height, units.
const TRAIL := [9.80, 24.20, 14.96, 12.00, 17.06, 12.54, 12.72, 17.84, 17.98, 17.16, 14.02, 11.08,
		19.16, 15.80, 10.90, 9.14, 19.08, 20.98, 14.92, 15.02, 15.90, 16.58, 12.80]
const HEIGHT := [3.30, 8.16, 3.86, 4.30, 6.10, 3.42, 4.64, 6.42, 5.56, 6.60, 5.06, 4.36,
		7.56, 5.24, 2.52, 3.60, 5.18, 7.64, 5.00, 6.00, 4.02, 3.84, 3.84]
## Pre-race sweep (swrObjcMan_UpdatePreRaceSweep 0x451ef0), keys in the pod's frame on orig
## axes, units, from PodVisualData: A = +0x00 + +0x18 (the pilot), B = +0x0c + +0x3c with x ·0.3
## (engine), C = 0.75·(0, −trail, height) (the chase pose).
const SWEEP_A := [Vector3(0, -4.7, 1.54), Vector3(0, -12.24, 4.48), Vector3(0, -8, 2), Vector3(0, -5.52, 2.84), Vector3(0, -5.76, 3.3), Vector3(0, -5.66, 1.48), Vector3(0, -4.44, 1.84), Vector3(0, -4.8, 2.2), Vector3(0, -7.8, 2.4), Vector3(0, -6.56, 3.7), Vector3(0, -7.46, 2.44), Vector3(0, -5.18, 3.1), Vector3(0, -8, 2.78), Vector3(0, -5.08, 2.28), Vector3(0, 0.82, 0.7), Vector3(0, -4.64, 2.3), Vector3(0, -9.58, 3.28), Vector3(0, -10.7, 4.66), Vector3(0, -5.24, 2.66), Vector3(0, -5.82, 3.08), Vector3(0, -8.54, 1.96), Vector3(0, -6.2, 1.6), Vector3(0, -5.18, 1.02)]
static var SWEEP_B := [Vector3(0.861, 5.36, -0.44), Vector3(1.632, 6.58, 0.02), Vector3(1.356, 6.42, 0), Vector3(1.095, 4.94, 0), Vector3(2.286, 7.5, 0.4), Vector3(1.128, 4.52, 0), Vector3(1.974, 4.34, -0.98), Vector3(1.548, 5, 0), Vector3(2.295, 7.32, 0.4), Vector3(1.068, 2.44, 0.06), Vector3(1.254, 4.54, -0.06), Vector3(1.467, 4.88, -0.08), Vector3(1.365, 9.44, 0), Vector3(1.617, 4.18, 0), Vector3(0, 0, 0), Vector3(1.071, 2.96, 0.24), Vector3(1.743, 6, 0), Vector3(1.875, 9.1, 0.14), Vector3(2.277, 6.96, 0), Vector3(1.137, 9.32, -2.22), Vector3(1.335, 4.38, 0), Vector3(1.065, 4.46, 0.48), Vector3(0.933, 6.38, 0.18),
		Vector3(1.995, 10.1, 0.4), Vector3(0.933, 7.38, -1.0)]   # secret pods 23/24: +0x0c/+0x3c patched
const SWEEP_END := 8.0
const NEAR_PLANE := 0.2
const HELMET_NECK_MAX_DEG := 7.5             # Helmet-Cam: max head horizon counter-tilt vs cockpit, deg
const HELMET_ROLL_RATE := 18.0
const COCKPIT_DYN_FWD_RATE := 16.0
const COCKPIT_DYN_ROLL_RATE := 14.0
const FREE_RANGE := Vector2(PI, 0.6)        # free look limits: yaw, pitch (rad; pitch only by mouse)
const MOUSE_TURN := Vector2(0.006, -0.006)  # free look: rad per mouse pixel (up = look up)
const SPECTATOR_MODES := [Mode.NEAR, Mode.NEAR, Mode.NEAR, Mode.NEAR, Mode.FIRST, Mode.FIRST_WIDE, Mode.FIRST]   # 0x4c3ef0

var target: Pod
var mode := Mode.NEAR
var manual_spectating := false
var _rot := Quaternion.IDENTITY
var _cockpit_active := false
var _cockpit_snapped := false
var _cockpit_roll := 0.0                     # horizon-stabilized roll (rad)
var _cockpit_roll_prev := 0.0
var _cockpit_fwd := Vector3.FORWARD          # Dynamic cockpit travel-aligned look direction
var _cockpit_fwd_prev := Vector3.FORWARD
var _blur_effect: MotionBlurEffect
var _blur_comp: Compositor
var _blur_mode := -1
var _blur_skip_frames := 2
var _blur_dt := 1.0 / 60.0
var _trail := 0.0                          # cman+0x148, smoothed
var _height := 0.0                         # cman+0x14c
var _held := false                         # the 'Deth' camera ran last frame
var _deth_t := 0.0                         # since the 'Deth' event (cman+0x70 runs 1 → 0, then 1.5 → 0)
var _deth_from := Vector3.ZERO             # cman+0x168: where the camera was at the crash
var _deth_cur: SplineCursor                # cman+0x1b4: copy of the pod's cursor, rides the track
var _looking := false                      # looking back last frame (flags0 0x100000)
var _chase_pos := Vector3.ZERO             # the chase pose while looking back (cman+0x224…)
var _mouse := Vector2.ZERO                 # free look from the mouse: yaw, pitch (rad)
var _free_ang := Vector2.ZERO              # smoothed free-look yaw, pitch (rad)
var _free_ang_prev := Vector2.ZERO
var _stick_active := false                 # deadzone hysteresis for right stick free look
var _freeing := false                      # free look turned the view last frame
var sweep_t := -1.0                        # cman+0x70 while the pre-race sweep runs, else −1
var demo_mode := false
var _spec_t := 0.0
var _spec_idx := 0
var _guide_arrow: OrigModel                # someRootNodeChildNodes[0xd]: model 71 (0x4535c0)
var _guide_pulse := 0.0                    # 0x50c8a8: 0..1 calm forward glide cycle (~1.05 s)

# Earthquake shake ('Shak' event 0x45482f to every cMan, run in F3 0x4542e0): a triangle wave
# between ±amp at speed units/s raises the look target by off and the camera by off/2.
static var _quake := Vector2.ZERO          # amp (+0x3a4), speed (+0x3a0), original units
static var _quake_gen := 0
var _shake_gen := 0
var _shake_amp := 0.0
var _shake_speed := 0.0
var _shake_off := 0.0                      # +0x39c


static func quake(amp: float, speed: float) -> void:
	_quake = Vector2(amp, speed)
	_quake_gen += 1


func _ready() -> void:
	process_physics_priority = 10
	mode = chosen
	_quake = Vector2.ZERO
	_shake_gen = _quake_gen
	near = NEAR_PLANE * (0.05 if mode == Mode.COCKPIT else 1.0)
	far = 30000.0                          # the whole track and its backdrop
	fov = _vfov(100.0)
	_sync_motion_blur()


## The original's horizontal FOV at 4:3 as Godot's vertical one; wider screens see more.
static func _vfov(h: float) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(h) * 0.5) * 0.75))


func next_mode() -> void:
	mode = ORDER[(ORDER.find(mode) + 1) % ORDER.size()]
	chosen = mode
	near = NEAR_PLANE * (0.05 if mode == Mode.COCKPIT else 1.0)
	snap()


func set_target(new_pod: Pod) -> void:
	if target == new_pod:
		return
	if is_instance_valid(target) and _cockpit_active:
		target.set_cockpit_view(false)
	target = new_pod
	_held = false
	_deth_cur = null
	if is_instance_valid(target) and _cockpit_active:
		target.set_cockpit_view(true)
	if is_instance_valid(target):
		snap()


func snap() -> void:
	_rot = target.global_basis.get_rotation_quaternion()
	_trail = 0.0
	_free_ang = Vector2.ZERO
	_free_ang_prev = Vector2.ZERO
	_stick_active = false
	_cockpit_snapped = true
	_blur_skip_frames = 2
	_update(1.0 / Pod.FRAME_RATE)
	reset_physics_interpolation()          # a cut, not a swoop


func _exit_tree() -> void:
	_set_cockpit_active(false)
	compositor = null
	_blur_comp = null
	_blur_effect = null


func _sync_motion_blur() -> void:
	_blur_mode = Controls.motion_blur
	if DisplayServer.get_name() == "headless" or _blur_mode <= 0:
		if _blur_effect != null:
			_blur_effect.shutter_scale = 0.0
			_blur_effect.enabled = false
		compositor = null
		return
	if _blur_effect == null:
		_blur_effect = MotionBlurEffect.new()
		_blur_comp = Compositor.new()
		_blur_comp.compositor_effects = [_blur_effect]
	_blur_effect.enabled = true
	if compositor != _blur_comp:
		compositor = _blur_comp
		_blur_skip_frames = 2


func _update_motion_blur(dt: float) -> void:
	if _blur_mode != Controls.motion_blur:
		_sync_motion_blur()
	if _blur_effect == null or compositor == null or Controls.motion_blur <= 0:
		return
	var active := target != null and is_instance_valid(target) and sweep_t < 0.0 \
			and not target.dead and not _held and not get_tree().paused
	if not active:
		_blur_effect.shutter_scale = 0.0
		_blur_skip_frames = maxi(_blur_skip_frames, 1)
		return
	if _blur_skip_frames > 0:
		_blur_skip_frames -= 1
		_blur_effect.shutter_scale = 0.0
		return
	var strength := 0.85
	var taps := 10
	var max_uv := 0.045
	match Controls.motion_blur:
		2:
			strength = 1.45
			taps = 14
			max_uv = 0.075
		3:
			strength = 2.15
			taps = 18
			max_uv = 0.110
	_blur_effect.tap_count = taps
	_blur_effect.max_uv = max_uv
	_blur_dt = lerpf(_blur_dt, clampf(dt, 0.002, 0.05), 0.25)
	_blur_effect.shutter_scale = clampf(strength * (1.0 / 60.0) / maxf(_blur_dt, 0.002), 0.15, 10.0)


func _set_cockpit_active(on: bool) -> void:
	if _cockpit_active == on:
		return
	_cockpit_active = on
	near = NEAR_PLANE * (0.05 if on else 1.0)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF if on else Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	if not on and is_inside_tree():
		reset_physics_interpolation()
	if is_instance_valid(target):
		target.set_cockpit_view(on)


func _physics_process(dt: float) -> void:
	if target == null:
		return
	if Input.is_action_just_pressed("camera"):
		next_mode()
	_update(dt)
	_shake(dt)
	_update_guide_arrow(dt)


func _shake(dt: float) -> void:
	if _shake_gen != _quake_gen:
		_shake_gen = _quake_gen
		_shake_amp = _quake.x
		_shake_speed = _quake.y
		_shake_off = 0.0
	if _shake_amp <= 0.0:
		return
	Sfx.keep(7, 7, 0.25, 1.0)                # swrObjcMan_F3 0x454392: sfx_amb_earthquake_loop
	_shake_off += _shake_speed * dt
	if absf(_shake_off) > _shake_amp:
		_shake_speed = -_shake_speed
		_shake_off = _shake_amp if _shake_off > 0.0 else -_shake_amp
	var up := _shake_off * Pod.UNIT
	global_position.y += up * 0.5
	# the look target (the pod) rises by the other half relative to the camera
	var d := maxf(global_position.distance_to(target.global_position), 1.0)
	global_basis = Basis(global_basis.x, atan2(up * 0.5, d)) * global_basis


func _update(dt: float) -> void:
	if sweep_t >= 0.0:
		_set_cockpit_active(false)
		_blur_skip_frames = 2
		_sweep(dt)
		return
	if target.dead:
		_set_cockpit_active(false)
		_blur_skip_frames = 2
		_death(dt)
		return
	if demo_mode:
		_set_cockpit_active(false)
		_first_person_mode(Mode.FIRST)
		return
	if _held:                              # RestoreMode: back behind the pod
		_rot = target.global_basis.get_rotation_quaternion()
		_deth_cur = null
	var spectating := target.finished and not manual_spectating
	var back := false
	var active_mode: Mode = mode
	if spectating:
		_set_cockpit_active(false)
		_spec_t -= dt
		if _spec_t <= 0.0:
			_spec_t = 3.0 + randf() * 7.0
			_spec_idx = (_spec_idx + randi_range(0, 6)) % 7
			_rot = target.global_basis.get_rotation_quaternion()
			_held = true
		active_mode = SPECTATOR_MODES[_spec_idx]
		if _spec_idx < 4:
			_chase(dt, _spec_idx)
		else:
			_first_person_mode(active_mode)
			if _spec_idx == 6:
				var g := global_basis
				global_basis = Basis(-g.x, g.y, -g.z)
	else:
		match mode:
			Mode.FIRST, Mode.FIRST_WIDE:
				_set_cockpit_active(false)
				_first_person()
			Mode.COCKPIT:
				_cockpit(dt)
			_:
				_set_cockpit_active(false)
				_chase(dt)
		back = Input.is_action_pressed("look_back")
		if back:
			_chase_pos = global_position
			_look_back()
	var free := _free_look(active_mode == Mode.NEAR or active_mode == Mode.FAR, dt)
	if _held or back != _looking:            # cuts only on respawn or look-back toggle; free look glides
		_held = false
		_looking = back
		_blur_skip_frames = 2
		reset_physics_interpolation()
	_freeing = free


## 'Deth' camera (event 0x4544cf, UpdateDeathCamera 0x452600, mode 8). The pod is already on
## its respawn spot. Stage 0, 1 s: from the crash point back toward where the camera was,
## 30 u·t, looking at the crash. Stage 2, 1.5 s: on the track spline, starting 0.85 segments
## behind the pod's cursor and moving 0.5333 segments/s, looking at the pod. Every stage
## change is a cut.
func _death(dt: float) -> void:
	var p0 := target.crash_position
	if not _held:
		_held = true
		_deth_t = 0.0
		_deth_from = global_position
		_deth_cur = null
	else:
		_deth_t += dt
	if _deth_t < 1.0 or target.out or target.cursor == null:
		var d := (_deth_from - p0).normalized()
		global_position = p0 + d * 30.0 * Pod.UNIT * minf(_deth_t + dt, 1.0)
		if not global_position.is_equal_approx(p0):
			look_at(p0)
		if _deth_t == 0.0:
			reset_physics_interpolation()
		return
	if _deth_cur == null:
		_deth_cur = target.cursor.copy()
		_deth_cur.t -= 0.85
		reset_physics_interpolation()
	else:
		_deth_cur.t += 0.5333334 * dt
	global_position = _deth_cur.matrix().origin * Pod.UNIT
	if not global_position.is_equal_approx(target.global_position):
		look_at(target.global_position)


## Look back (input bit 0x8 → flags0 0x100000): the camera turns 180° about its up. The chase
## camera (0x453299) also moves onto the pod: 2·r ahead and 0.2·r up along the pod's axes
## (r = raw intersect radius), the pod's full tilt; first person (0x452a30) keeps the eye.
func _look_back() -> void:
	if mode == Mode.NEAR or mode == Mode.FAR:
		var b := target.global_basis.orthonormalized()
		var r := (target.stats.intersect_radius if target.stats else 5.0) * Pod.UNIT
		global_transform = Transform3D(Basis(-b.x, b.y, -b.z),
				target.global_position - b.z * 2.0 * r + b.y * 0.2 * r)
	else:
		var g := global_basis
		global_basis = Basis(-g.x, g.y, -g.z)


## User-requested free look: the right stick's direction is the view's (forward none,
## sideways 90°, back 180°, only around the pod's up); the mouse turns while the right
## button is held; letting go glides smoothly back forward. The chase cameras orbit the pod,
## the others turn in place. When dt < 0 (direct test call), responds synchronously.
func _free_look(chase_orbit: bool = (mode == Mode.NEAR or mode == Mode.FAR), dt: float = -1.0) -> bool:
	_free_ang_prev = _free_ang
	var rmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	if not rmb:
		_mouse = Vector2.ZERO
	var stick_bound := Controls.right_stick_bound_to_gameplay()
	var s := Vector2.ZERO if stick_bound else Input.get_vector("free_left", "free_right", "free_down", "free_up")
	var shoulder_look := false
	if stick_bound and Controls.shoulders_free_for_look():
		var lb := false
		var rb := false
		for dev in Input.get_connected_joypads():
			lb = lb or Input.is_joy_button_pressed(dev, JOY_BUTTON_LEFT_SHOULDER)
			rb = rb or Input.is_joy_button_pressed(dev, JOY_BUTTON_RIGHT_SHOULDER)
		if lb and rb:
			s = Vector2(0.0, -1.0)
			shoulder_look = true
		elif lb:
			s = Vector2(-1.0, 0.0)
			shoulder_look = true
		elif rb:
			s = Vector2(1.0, 0.0)
			shoulder_look = true
	var target_ang := _mouse
	var has_input := rmb
	if dt < 0.0:
		if shoulder_look or s.length() > 0.5:
			target_ang.x += atan2(s.x, s.y)
			has_input = true
		target_ang.y = clampf(target_ang.y, -FREE_RANGE.y, FREE_RANGE.y)
		if target_ang == Vector2.ZERO:
			_free_ang = Vector2.ZERO
			_stick_active = false
			return false
		_free_ang = target_ang
	else:
		_stick_active = shoulder_look or s.length() > (0.20 if _stick_active else 0.32)
		if _stick_active:
			target_ang.x += atan2(s.x, s.y)
			has_input = true
		target_ang.y = clampf(target_ang.y, -FREE_RANGE.y, FREE_RANGE.y)
		if has_input:
			var rate := 18.0 if (rmb and not _stick_active) else 10.5
			var alpha := 1.0 - exp(-rate * dt)
			_free_ang.x = lerp_angle(_free_ang.x, target_ang.x, alpha)
			_free_ang.y = lerpf(_free_ang.y, target_ang.y, alpha)
		else:
			var ret := 1.0 - exp(-10.0 * dt)
			_free_ang.x = lerp_angle(_free_ang.x, 0.0, ret)
			_free_ang.y = lerpf(_free_ang.y, 0.0, ret)
			if absf(angle_difference(_free_ang.x, 0.0)) < 0.002 and absf(_free_ang.y) < 0.002:
				_free_ang = Vector2.ZERO
				return false
	if chase_orbit:
		var q := Basis(Vector3.UP, -_free_ang.x) * Basis(global_basis.x, _free_ang.y)
		var p := target.global_position
		global_transform = Transform3D(q * global_basis, p + q * (global_position - p))
	else:
		global_basis = global_basis * Basis(Vector3.UP, -_free_ang.x) * Basis(Vector3.RIGHT, _free_ang.y)
	return true


func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_mouse += e.relative * MOUSE_TURN
		_mouse.y = clampf(_mouse.y, -FREE_RANGE.y, FREE_RANGE.y)


func start_sweep() -> void:
	sweep_t = 0.0
	_blur_skip_frames = 2
	_sweep(0.0)
	reset_physics_interpolation()


## Skipped by key: the chase pose at once ('Swee' 0, EndPreRaceSweep 0x4525d0).
func end_sweep() -> void:
	if sweep_t >= 0.0:
		sweep_t = -1.0
		_blur_skip_frames = 2
		snap()


## Three stages of 3, 3 and 2 s, eased by a half sine. Stage s swings the camera from key D[s]
## to D[s+1] around the focus, which moves from E[s] to E[s+1]: heading, pitch and distance seen
## from the focus are interpolated on the original's world axes, without a wrap at ±180° like
## the original. At 8 s the chase camera takes over from the same spot (CommitStagedCamera 1).
func _sweep(dt: float) -> void:
	sweep_t += dt
	var t := sweep_t
	var s := 0 if t < 3.0 else (1 if t < 6.0 else 2)
	var f := t / 3.0 if s == 0 else ((t - 3.0) / 3.0 if s == 1 else (t - 6.0) * 0.5)
	if t >= SWEEP_END:
		f = 1.0
	var w := sin(deg_to_rad(clampf(f, 0.0, 1.0) * 180.0 - 90.0)) * 0.5 + 0.5
	var i := clampi(GameState.base_pilot(target.pilot), 0, SWEEP_A.size() - 1)
	var a: Vector3 = SWEEP_A[i]
	var b: Vector3 = SWEEP_B[clampi(target.pilot, 0, SWEEP_B.size() - 1)]
	var c := Vector3(0.0, -TRAIL[i], HEIGHT[i]) * 0.75
	var d0 := a + Vector3(2, -2, -1)
	var d1 := a + Vector3(-0.5, 2.5, -1)
	if i == 14:
		d0 += Vector3(2, -2, 4)
		d1 += Vector3(0, 2, 4)
	var keys := [d0, d1, b + Vector3(0, 5, 0.5), c]
	var focus := [a - Vector3(0, 0, 2), a - Vector3(0, 0, 2), a, Vector3(0, 0, c.z)]
	var p: Vector3 = _orig_world(focus[s]).lerp(_orig_world(focus[s + 1]), w)
	var v0: Vector3 = _orig_world(keys[s]) - p
	var v1: Vector3 = _orig_world(keys[s + 1]) - p
	var l0 := v0.length()
	var l1 := v1.length()
	v0 /= l0
	v1 /= l1
	var yaw := lerpf(atan2(-v0.x, v0.y), atan2(-v1.x, v1.y), w)
	var pitch := lerpf(asin(clampf(v0.z, -1, 1)), asin(clampf(v1.z, -1, 1)), w)
	var o := p + Vector3(-sin(yaw) * cos(pitch), cos(yaw) * cos(pitch), sin(pitch)) * lerpf(l0, l1, w)
	fov = _vfov(100.0)
	global_position = Vector3(o.x, o.z, -o.y) * Pod.UNIT
	look_at(Vector3(p.x, p.z, -p.y) * Pod.UNIT)
	if t >= SWEEP_END:
		sweep_t = -1.0
		_rot = target.global_basis.get_rotation_quaternion()
		_trail = 0.0


## A point in the pod's frame (orig axes, units) on the original's world axes, units.
func _orig_world(v: Vector3) -> Vector3:
	var g := target.global_transform.orthonormalized() * (Vector3(v.x, v.z, -v.y) * Pod.UNIT)
	return Vector3(g.x, -g.z, g.y) / Pod.UNIT


func _chase(dt: float, spec_idx: int = -1) -> void:
	fov = _vfov(100.0)
	var i := GameState.base_pilot(target.pilot)
	var trail: float = TRAIL[i] if i >= 0 and i < TRAIL.size() else 15.0
	var height: float = HEIGHT[i] if i >= 0 and i < HEIGHT.size() else 5.0
	height += 0.75 * target.cockpit_sag          # 0x452b53: the camera sinks with the cockpit
	if spec_idx < 0 and mode == Mode.FAR:
		trail = minf(trail * 2.0, 30.0)
		height = minf(height * 2.0, 15.0)
	var s := clampf((absf(target.speed_value) - 200.0) / 380.0, 0.0, 1.0) * 0.3 + 0.75
	trail *= s
	height *= s
	# Swung out to the side, the camera falls back further.
	var fwd := -target.global_basis.z
	var to_pod := (target.global_position - (_chase_pos if _looking else global_position)).normalized()
	trail *= (1.0 - fwd.dot(to_pod)) * 0.5 + 1.0
	if _trail == 0.0:
		_trail = trail
		_height = height
	var k := 1.0 - pow(0.5, dt * Pod.FRAME_RATE)  # halved toward the new value each frame
	_trail += (trail - _trail) * k
	_height += (height - _height) * k
	# Follow the pod in 3D during Zero-G (swrObjcMan_UpdateChaseCamera 0x452b0b / 0x453055);
	# otherwise keep the heading lagged and level the horizon against world UP.
	var zero_g := target.zon or target.zoff
	var tgt_b := target.global_basis.orthonormalized()
	_rot = _rot.slerp(tgt_b.get_rotation_quaternion(), 1.0 - exp(-7.0 * dt))
	var b := Basis(_rot)
	var pod_up := tgt_b.y
	if zero_g:
		if spec_idx >= 0:
			var right_3d := fwd.cross(pod_up)
			right_3d = right_3d.normalized() if right_3d.length_squared() > 1e-6 else tgt_b.x
			var horiz3 := Vector3.ZERO
			match spec_idx:
				0: horiz3 = -0.9 * _trail * right_3d
				1: horiz3 = -0.8 * _trail * fwd
				2: horiz3 = 0.6 * _trail * right_3d
				_: horiz3 = 0.7 * _trail * fwd
			global_position = target.global_position + horiz3 * Pod.UNIT + pod_up * _height * Pod.UNIT
		else:
			var prev_back := (global_position - target.global_position)
			prev_back -= pod_up * prev_back.dot(pod_up)
			var back_3d := b.z if prev_back.length_squared() < 1e-4 else prev_back.normalized().lerp(tgt_b.z, 1.0 - exp(-7.0 * dt)).normalized()
			global_position = target.global_position + back_3d * _trail * Pod.UNIT + pod_up * _height * Pod.UNIT
		var aim_3d := target.global_position + pod_up * _height * Pod.UNIT * 0.3 + fwd * target.slide * 20.0 * Pod.UNIT
		if not global_position.is_equal_approx(aim_3d):
			var d3 := (aim_3d - global_position).normalized()
			var up3 := pod_up if absf(d3.dot(pod_up)) < 0.99 else tgt_b.x
			look_at(aim_3d, up3)
		return
	if spec_idx >= 0:
		# swrObjcMan_UpdateCamera 0x452deb..0x452e4e: 4 fixed spectator chase angles around the pod.
		var fwd_flat := Vector3(fwd.x, 0.0, fwd.z)
		if fwd_flat.length_squared() < 1e-6:
			fwd_flat = -Vector3(b.z.x, 0.0, b.z.z)
		fwd_flat = fwd_flat.normalized()
		var right_flat := fwd_flat.cross(Vector3.UP).normalized()
		var horiz := Vector3.ZERO
		match spec_idx:
			0: horiz = -0.9 * _trail * right_flat
			1: horiz = -0.8 * _trail * fwd_flat
			2: horiz = 0.6 * _trail * right_flat
			_: horiz = 0.7 * _trail * fwd_flat
		global_position = target.global_position + horiz * Pod.UNIT + Vector3.UP * _height * Pod.UNIT
	else:
		var back := Vector3(b.z.x, 0.0, b.z.z).normalized() if absf(b.z.y) < 0.99 else b.z
		global_position = target.global_position + back * _trail * Pod.UNIT + Vector3.UP * _height * Pod.UNIT
	if fwd.y < 0.0:
		# swrObjcMan_UpdateChaseCamera 0x452fdf..0x45302c: downhill pitch lift.
		global_position.y += minf(30.0 * fwd.y * fwd.y, 20.0) * Pod.UNIT
	# Roll follows the pod's bank, cubic damped: (r / 180)^3 * 180 degrees (0x453045..0x453065).
	var r := rad_to_deg(asin(clampf(target.global_basis.x.y, -1.0, 1.0)))
	var rn := r / 180.0
	var roll := deg_to_rad(rn * rn * rn * 180.0)
	var aim := target.global_position + Vector3.UP * _height * Pod.UNIT * 0.3
	# 0x452ec2: sliding moves the look point slide·20 along the pod's nose
	aim += fwd * target.slide * 20.0 * Pod.UNIT
	var dir := (aim - global_position).normalized()
	look_at(aim, Vector3.UP.rotated(dir, -roll))


func _first_person() -> void:
	_first_person_mode(mode)


func _first_person_mode(cam_mode: Mode) -> void:
	fov = _vfov(120.0 if cam_mode == Mode.FIRST_WIDE else 100.0)
	var b := target.global_basis.orthonormalized()
	var id := GameState.base_pilot(target.pilot)
	var h := ((target.stats.intersect_radius if target.stats else 5.0) - 3.0) * 0.5
	if cam_mode == Mode.FIRST:
		h *= 1.9
		if id == 14:
			h *= 0.3
	var p := target.global_position
	if not (target.zon or target.zoff):
		if id == 14:
			p += b.y * h * Pod.UNIT
		else:
			p.y += b.y.y * h * Pod.UNIT
	elif id == 14:
		p += b.y * h * Pod.UNIT
	if id == 10:
		p -= b.z * 3.0 * Pod.UNIT
	global_transform = Transform3D(b, p)


## Cockpit view: eye anchored 1:1 to the animated eye node (zero clipping). When
## Controls.cockpit_comfort is true (motion-sickness mode), uses calmed Helmet-Cam damping;
## when false, cockpit hull swings authentically while view follows travel direction with damped roll.
func _cockpit(dt: float) -> void:
	fov = _vfov(100.0)
	var e := target.cockpit_eye()
	if e == null:
		_set_cockpit_active(false)
		_first_person()
		return
	var first := not _cockpit_active or _cockpit_snapped
	_set_cockpit_active(true)
	_cockpit_snapped = false
	var t := e.global_transform.orthonormalized()
	if target.zon or target.zoff:
		_cockpit_roll_prev = 0.0
		_cockpit_roll = 0.0
		_cockpit_fwd = -t.basis.z.normalized()
		_cockpit_fwd_prev = _cockpit_fwd
		global_transform = t
		return
	var cam_pos := t.origin
	var eye_fwd := -t.basis.z.normalized()
	var ref_up := target.up.normalized() if (target.zon or target.magnet) else Vector3.UP
	var r_deg := rad_to_deg(asin(clampf(t.basis.x.dot(ref_up), -1.0, 1.0)))
	if Controls.cockpit_comfort:
		var neck_deg := clampf(r_deg * 0.45, -HELMET_NECK_MAX_DEG, HELMET_NECK_MAX_DEG)
		var tgt_roll := deg_to_rad(r_deg - neck_deg)
		if first or dt <= 0.0:
			_cockpit_roll_prev = tgt_roll
			_cockpit_roll = tgt_roll
		else:
			_cockpit_roll_prev = _cockpit_roll
			_cockpit_roll = lerpf(_cockpit_roll, tgt_roll, 1.0 - exp(-HELMET_ROLL_RATE * dt))
			var max_dev := deg_to_rad(HELMET_NECK_MAX_DEG + 1.5)
			var r_rad := deg_to_rad(r_deg)
			_cockpit_roll = clampf(_cockpit_roll, r_rad - max_dev, r_rad + max_dev)
		_cockpit_fwd = eye_fwd
		_cockpit_fwd_prev = eye_fwd
		if absf(eye_fwd.dot(ref_up)) > 0.99:
			global_transform = Transform3D(t.basis, cam_pos)
			return
		global_transform = Transform3D(Basis.looking_at(eye_fwd, ref_up.rotated(eye_fwd, -_cockpit_roll)), cam_pos)
		return

	var pod_fwd := -target.global_basis.z.normalized()
	var travel_fwd := pod_fwd
	var spd_sq := target.velocity_dir.length_squared()
	if spd_sq > 1600.0:
		var vdir := target.velocity_dir / sqrt(spd_sq)
		if vdir.dot(pod_fwd) > 0.2:
			var w_vel := clampf((sqrt(spd_sq) - 40.0) / 160.0, 0.0, 0.40)
			travel_fwd = pod_fwd.lerp(vdir, w_vel).normalized()
	var loc := (t.basis.inverse() * travel_fwd).normalized()
	var loc_yaw := clampf(atan2(-loc.x, -loc.z), deg_to_rad(-28.0), deg_to_rad(28.0))
	var loc_pitch := clampf(asin(clampf(loc.y, -1.0, 1.0)), deg_to_rad(-10.0), deg_to_rad(14.0))
	var tgt_fwd := (t.basis * Vector3(-sin(loc_yaw) * cos(loc_pitch), sin(loc_pitch), -cos(loc_yaw) * cos(loc_pitch))).normalized()
	var abs_r := absf(r_deg)
	var tgt_roll := deg_to_rad(signf(r_deg) * (minf(abs_r, 40.0) * 0.35 + maxf(abs_r - 40.0, 0.0) * 0.80))
	if first or dt <= 0.0:
		_cockpit_fwd_prev = tgt_fwd
		_cockpit_fwd = tgt_fwd
		_cockpit_roll_prev = tgt_roll
		_cockpit_roll = tgt_roll
	else:
		_cockpit_fwd_prev = _cockpit_fwd
		_cockpit_fwd = _cockpit_fwd.slerp(tgt_fwd, 1.0 - exp(-COCKPIT_DYN_FWD_RATE * dt)).normalized()
		_cockpit_roll_prev = _cockpit_roll
		_cockpit_roll = lerpf(_cockpit_roll, tgt_roll, 1.0 - exp(-COCKPIT_DYN_ROLL_RATE * dt))
	if absf(_cockpit_fwd.dot(ref_up)) > 0.99:
		global_transform = Transform3D(t.basis, cam_pos)
		return
	global_transform = Transform3D(Basis.looking_at(_cockpit_fwd, ref_up.rotated(_cockpit_fwd, -_cockpit_roll)), cam_pos)


func _process(dt: float) -> void:
	_update_motion_blur(dt)
	if not _cockpit_active or mode != Mode.COCKPIT or target == null or not is_instance_valid(target):
		return
	if sweep_t >= 0.0 or target.dead or (target.finished and not manual_spectating) or demo_mode:
		return
	if not get_tree().physics_interpolation or get_tree().paused:
		return
	var e := target.cockpit_eye()
	if e == null or not e.is_inside_tree():
		return
	var f := Engine.get_physics_interpolation_fraction()
	var e_xf := e.get_global_transform_interpolated().orthonormalized()
	var pod_xf := target.get_global_transform_interpolated().orthonormalized()
	var cam_pos := e_xf.origin
	var fwd := -e_xf.basis.z.normalized()
	if not Controls.cockpit_comfort:
		var cand := _cockpit_fwd_prev.slerp(_cockpit_fwd, f)
		if cand.length_squared() > 1e-6:
			fwd = cand.normalized()
	var b: Basis
	if target.zon or target.zoff:
		b = e_xf.basis
	else:
		var ref_up := target.up.normalized() if target.magnet else Vector3.UP
		var roll := lerpf(_cockpit_roll_prev, _cockpit_roll, f)
		b = e_xf.basis if absf(fwd.dot(ref_up)) > 0.99 else Basis.looking_at(fwd, ref_up.rotated(fwd, -roll))
	if _looking:
		b = Basis(-b.x, b.y, -b.z)
	if _freeing:
		var fx := lerp_angle(_free_ang_prev.x, _free_ang.x, f)
		var fy := lerpf(_free_ang_prev.y, _free_ang.y, f)
		b = b * Basis(Vector3.UP, -fx) * Basis(Vector3.RIGHT, fy)
	if _shake_amp > 0.0:
		var up_s := _shake_off * Pod.UNIT
		cam_pos.y += up_s * 0.5
		var d := maxf(cam_pos.distance_to(pod_xf.origin), 1.0)
		b = Basis(b.x, atan2(up_s * 0.5, d)) * b
	global_transform = Transform3D(b, cam_pos)


## swrObjcMan_UpdateSplineGuideMarker (0x4535c0): floating green 3D arrow (model 71) rushing
## ahead of the camera toward splineCursor.at_offset(0.5) when IsRacerRacing (0x462a70) is true.
func _update_guide_arrow(dt: float) -> void:
	var show := not demo_mode and sweep_t < 0.0 and target != null and target.needs_guide_arrow()
	if not show:
		_guide_pulse = 0.0
		if _guide_arrow != null:
			_guide_arrow.visible = false
		return
	var wrapped := false
	_guide_pulse += 0.95 * dt
	if _guide_pulse >= 1.0:
		_guide_pulse = fposmod(_guide_pulse, 1.0)
		wrapped = true
	var was_visible := _guide_arrow != null and _guide_arrow.visible
	if _guide_arrow == null:
		if not FileAccess.file_exists(DataPaths.path("models/71.json")):
			return
		_guide_arrow = OrigModel.create(71)
		_guide_arrow.name = "GuideArrow71"
		_guide_arrow.top_level = true
		add_child(_guide_arrow)
	var tgt_pos := target.cursor.at_offset(0.5).origin * Pod.UNIT
	var to_tgt := tgt_pos - target.global_position
	to_tgt.y = 0.0
	if to_tgt.length_squared() < 1e-6:
		to_tgt = -global_basis.z
		to_tgt.y = 0.0
	if to_tgt.length_squared() < 1e-6:
		to_tgt = Vector3.FORWARD
	else:
		to_tgt = to_tgt.normalized()
	var right_g := to_tgt.cross(Vector3.UP)
	if right_g.length_squared() < 1e-6:
		right_g = Vector3.RIGHT
	else:
		right_g = right_g.normalized()
	var cam_fwd := -global_basis.z
	var cam_up := global_basis.y
	var pos := global_position + (cam_fwd * 14.0 + cam_up * 3.5 + to_tgt * lerpf(0.0, 52.0, _guide_pulse)) * Pod.UNIT
	_guide_arrow.global_transform = Transform3D(
			Basis(right_g * -0.015, Vector3.UP * -0.0075, -to_tgt * 0.015), pos)
	if not was_visible or wrapped:
		_guide_arrow.reset_physics_interpolation()
	var a := sin(_guide_pulse * PI)
	_guide_arrow.set_prim(Color(89.0 / 255.0, 140.0 / 255.0, 54.0 / 255.0, a))
	_guide_arrow.visible = true
