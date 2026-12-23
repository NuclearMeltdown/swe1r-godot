class_name Pod
extends CharacterBody3D
## Podracer physics ported from SWEP1RCR.EXE, see docs/physik.md.
## State runs in original units (1 u = 1/3.6 m, 1 u/s = 1 km/h, angles in
## degrees, positive yaw turns left); Godot Y is the original Z.

signal exploded
signal crashed
signal respawned
signal lap_done                          # crossed the line forward (original tracks)
signal flame_attack                     # the local player's Sebulba flamejet fired
signal taunt_voice(sound_slot: int)      # mapped voice-bank slot for the remote racer

const UNIT := 1.0 / 3.6                  # m per original unit
const FRAME_RATE := 30.0                 # per-frame factors of the original match 30 Hz physics + smooth interpolation
const DEAD_TIME := 2.5                   # 'Deth' camera: 1 s pulling back from the crash, 1.5 s along the spline
const GRAVITY_SCALE := 32.0
const RAY_SKIN := 2.0                    # rays start 2 u off, walls push 2 u clear
const NO_GROUND := 100000.0
const HOVER_RADIUS := 2.0                # swrRace_Init overwrites podStats.intersectRadius with 2.0;
                                         # the stat itself only sizes the wall sphere and the roll term
const TAUNT_TAP_WINDOW := 0.45
const FLAME_ATTACK_COOLDOWN := 15.0
const FLAME_ATTACK_RADIUS := 64.0

var stats: PodStats
var track: Track
var controller: PodController
var locked := true                       # true during the countdown
var _hold_on_grid := false
var _grid_floor_found := false
var _grid_back := 0.0
var _grid_lat := 0.0
var start_window := false                # flags1 0x800: 0.05..0.3 s before 'Go', set by the race
var start_tried := false                 # flags1 0x1000: only the first press counts
var start_boost := false                 # flags1 0x2000: thrust x4 until released or 290
var _thrust_hold := 0.0                  # swrControl_thrustHoldTime
var _boost_hold := 0.0                   # swrControl_boostHoldTime
var _taunt_tap_window := 0.0
var flame_attack_cooldown := 0.0
var _flame_hit_cd := 0.0

# Read by HUD, model, race and AI.
var heat := 100.0                        # engineTemp, 100 = cool
var boost_charge := 0.0                  # 1 = boost ready
var boosting := false
var repairing := false
var damage_left := 0.0
var damage_right := 0.0
var grounded := false
var surface_immunity := false            # flags1 0x10000000: one-shot first slow-surface contact
var speed_multiplier := 1.0              # native speedMultiplier (catch-up; 1.0 outside split-screen)
var score_flag := false                  # swrScore.flag bit 8: analog throttle axis in use
var dead := false                        # flags0 0x4000: frozen while the camera shows the crash
var dead_timer := 0.0
var exploding := false                   # flags1 0x4000: an engine blew, the pod coasts on
var explode_timer := 0.0                 # deathExplodeTimer
var exploded_side := 0                   # 1 left, 2 right engine blew
var invincible := false                  # flags0 0x2000, 3 s after the respawn
var invinc_timer := 0.0                  # respawnInvincibilityTimer, also drives the light pulse
var vibration := 0.0                     # 1 on every hit, falls by 1/s
var repair_held := false                 # flags0 0x400: repair held > 0.5 s
var crash_position := Vector3.ZERO       # where the pod died, for the camera
var finished := false:                  # flags1 0x2000000; the judge also clears CAN_CHARGE_BOOST and BOOSTING
	set(v):
		finished = v
		if v:
			boosting = false
var death_cause := ""                 # why the last crash happened, for the AI and tests
var on_lava := false                     # fires can't be put out on Lava ground
var total_damage := 0.0
var inp := PodInput.new()
var _ray_q := PhysicsRayQueryParameters3D.new()
var _wall_broad_q := PhysicsShapeQueryParameters3D.new()
var _wall_broad_shape := SphereShape3D.new()

# Original state.
var accel_thrust := 0.0
var boost_value := 0.0
var velocity_dir := Vector3.ZERO
var velocity_slope := Vector3.ZERO
var velocity_collision := Vector3.ZERO   # visual wobble only, never moves the pod
var velocity_collision_op := Vector3.ZERO  # pod-pod push, folded into the frame velocity
var vehicle_bump_timer := 0.0            # rand 2..8 s after a pod-pod hit ('VhLt')
var ram_age := 99.0                      # ours: seconds since the last pod-pod hit (duel music)
var last_ram_by: WeakRef                 # credit a recent physical collision, without retaining wrecks
var last_ram_strength := 0.0             # peak recent shove magnitude (pod units/s) for bounty attribution
var flame_age := 99.0                    # seconds since last enemy flamejet ignition
var last_flame_by: WeakRef               # attacker whose Sebulba flame ignited this pod
var scrape_spray: Array = [null, null]    # this tick's SetupScrapeSpray (wall, pod), units; PodModel shows it
var scrape_audio_pending := false         # survives the visual consumer until the sound step
var wall_pushback := Vector3.ZERO
var fall_velocity := 0.0
var fall_timer := 0.0
var ground_dist := 0.0                   # ray distance from the pod down to the ground
var up := Vector3.UP                     # ground normal
var yaw := 0.0
var turn_rate := 0.0
var turn_rate_target := 0.0
var pitch_rate := 0.0
var pitch_rate_target := 0.0
var turn_modifier := 0.0                 # wall deflection, deg/s
var auto_tilt := 0.0                     # steep-slope yaw pull, deg/s
var slide2 := 1.0
var slide := 0.0                        # pod+0x1e8: rises 0.5/s while sliding above 100, else falls (0x46cb98)
var throttle := 0.0
var pitch := 0.0                         # > 0 nose down
var nose := 0.0                          # pod pitch in degrees, > 0 nose up
var speed_value := 0.0                   # horizontal speed, negative backwards
var cockpit_sag := 0.0                   # pod+0x19b4: cockpit sink at low speed, units (<= 0)
var _speed_before := 0.0                 # speed_value two frames back, for the crash test
var wall_hit_cooldown := 0.0
var _wall_scrape_dmg_cd := 0.0
var _skin_pushback := Vector3.ZERO
var _frame_skin_push := Vector3.ZERO
var _prev_speed_3d := false
var _basis_3d := Basis.IDENTITY          # swrRace Zero-G 3D orthonormal pod basis (zon / zoff)
var gravity_tube_angle := 0.0            # pod+0x1e0: Zero-G barrel-roll rate deg/s around fwd
var tube_look_ahead := 0.5               # pod aiLookAhead: Zero-G spline lookahead [0.01..2.0]
var _zoff_elapsed := 0.0
var braking := false
var sliding := false
var not_accel := false
var airborne := false
var hit_bottom := false
var throttle_settled := false
var speed_cut := false                   # flags0 0x40000, set by a hard wall hit
var was_boosting := false                # flags0 0x40000000: boosting above max speed
var respawn_pending := false             # flags0 0x1000
var ai := false                          # flags0 0x80: a computer racer (a crash is PlaceOnTrack)
var pacer := false                       # flags0 0x100: the track favourite among them
var no_respawn := false                  # hardcore: a crash takes the pod out of the race
var out := false                         # crashed with no_respawn: a dark wreck where it died
var boost_state := 0                     # 0 idle, 1 charging, 2 ready
var boost_timer := 0.0
var repair_hold := 0.0
var repair_timer := 0.0
var repair_voice := false               # emulates the native per-player sound flag 0x10000
var warning_timer := 8.0
var health := PackedFloat32Array([0, 0, 0, 0, 0, 0])      # damage per engine part, 1 = destroyed
var health_max := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var status := PackedInt32Array([0, 0, 0, 0, 0, 0])        # 1 hit, 4 repairing, 8 burning, 0x10 extinguishing
var _fire_audio_active := false

# Track contact and race progress (original tracks).
var cursor: SplineCursor                 # where on the spline graph the pod is, branch included
var position_prev := Vector3.ZERO
var collision_toggles := 0xFFFFFF00      # zone bits: which collision groups are solid for this pod
var terrain_mesh := -1                   # terrainModel: mesh the ground ray hit
var spline_mesh := -1                    # splineTrackMesh: mesh sampled under the cursor
var full_raycast := false                # flags1: ground ray skips the spline mesh
var magnet := false                      # flags1: ground ray along the surface normal
var on_fall := false
var on_soft := false
var on_swamp := false
var on_side := false
var on_offroad := false
var offroad_level := 0.0
var tilt_manual := 0.0                  # tiltManualMult: the roll buttons, -1 left .. 1 right
var zon := false                         # flags0 ZON / ZOFF
var zoff := false
var surface_speed_bonus := 0.0
var surface_speed_factor := 1.0
var surface_grip_factor := 1.0
var lap_comp := 0.0                      # lap progress 0..1
var lap_comp_max := 0.0
var lap := 0                             # finished laps (race.gd keeps it), for the trigger lap flags
var _tag_dt := 0.0
var move_tick := 0
var checkpoint_count := 0
var idle_tick := 0.0

var _vis_up := Vector3.UP
var _model: PodModel
var pilot := -1                          # index into PodStats.all(): which pod model to show


func _ready() -> void:
	collision_layer = 1 << 30            # track groups use the low layers
	collision_mask = 0
	add_to_group("pods")
	_basis_3d = global_basis.orthonormalized()
	_model = PodModel.new()
	_model.setup(pilot if pilot >= 0 else (PodStats.all().find(stats) if stats else -1))
	add_child(_model)
	# the model's bounds; pod-pod hits go through swrRace_ClosestApproach2D in _pod_collision
	var bounds := PodModel._box(_model, _model)
	var box := BoxShape3D.new()
	box.size = bounds.size if bounds.size != Vector3.ZERO else Vector3(2.0, 0.5, 4.0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = bounds.get_center()
	add_child(shape)


## Cockpit camera position, null without a model.
func cockpit_eye() -> Node3D:
	return _model.eye if _model else null


func cockpit_rest_eye_world() -> Vector3:
	if _model == null or _model.eye == null:
		return global_position
	if _model.rest_eye_local != Vector3.ZERO and _model._lean != null:
		return _model._lean.global_transform * _model.rest_eye_local
	return _model.eye.global_position


func set_cockpit_view(active: bool) -> void:
	if _model != null:
		_model.set_cockpit_ego_hidden(active)


func speed_kmh() -> float:
	return speed_value


func is_dead() -> bool:
	return dead


func _physics_process(delta: float) -> void:
	var dt := clampf(delta, 0.002, 0.1)
	_taunt_tap_window = maxf(_taunt_tap_window - dt, 0.0)
	flame_attack_cooldown = maxf(flame_attack_cooldown - dt, 0.0)
	_flame_hit_cd = maxf(_flame_hit_cd - dt, 0.0)
	_wall_scrape_dmg_cd = maxf(_wall_scrape_dmg_cd - dt, 0.0)
	if invinc_timer > 0.0:
		invinc_timer -= dt
	if invincible and invinc_timer <= 0.0:
		invincible = false
	vibration = maxf(vibration - dt, 0.0)
	ram_age += dt
	flame_age += dt
	if vibration <= 0.0:
		for i in 6:
			if not status[i] & 8:
				status[i] &= ~1
	if dead:
		dead_timer -= dt
		if dead_timer <= 0.0:
			dead = false
			invincible = true
			invinc_timer = 3.0
			respawned.emit()
		_race_progress(global_position / UNIT, dt)
		_model.animate(self, dt)
		return
	var raw := controller.read(self) if controller else PodInput.new()
	_start_boost(raw, dt)
	inp = raw if not locked else PodInput.new()
	_handle_taunt()

	if speed_cut:
		speed_cut = false
		if accel_thrust > 0.0:
			var s := minf(speed_value, stats.max_speed * 0.999)
			accel_thrust = minf(accel_thrust, stats.acceleration * s / (stats.max_speed - s))
	was_boosting = boosting and speed_value > stats.max_speed
	_control(dt)
	_heat(dt)
	_turn(dt)

	var old := global_position / UNIT
	if locked and _hold_on_grid:
		# Snap to the actual floor once, then hold the starting position while the
		# player can still rev for a start boost. Repeated hover corrections at
		# zero speed otherwise make the entire starting grid bounce visibly.
		if not _grid_floor_found:
			var hit := _ground_ray(old, Vector3.DOWN)
			var on_void := hit.is_empty() or (float(hit.dist) - RAY_SKIN) >= 1000.0
			if on_void and _grid_back > 0.0 and track != null and track.length > 10.0:
				var tf := track.frame_at(fposmod(-_grid_back * UNIT, track.length))
				for lat_try: float in [_grid_lat, _grid_lat * 0.5, 0.0, -_grid_lat * 0.5]:
					var cand := tf.origin / UNIT + tf.basis.x * lat_try
					var ch := _ground_ray(cand, Vector3.DOWN)
					if not ch.is_empty() and (float(ch.dist) - RAY_SKIN) < 1000.0:
						var cm := terrain_mesh
						if cm < 0 or (track.mesh_reaction[cm] & 0x4000) == 0:
							old = cand
							hit = ch
							var f3 := -tf.basis.z
							yaw = rad_to_deg(atan2(-f3.x, -f3.z))
							nose = rad_to_deg(asin(clampf(f3.y, -1.0, 1.0)))
							_basis_3d = tf.basis.orthonormalized()
							position_prev = old
							on_void = false
							break
			if not on_void:
				ground_dist = float(hit.dist) - RAY_SKIN
				var normal: Vector3 = hit.normal
				up = -normal if normal.dot(Vector3.DOWN) > 0.0 else normal
				old.y += stats.hover_height - ground_dist
				ground_dist = stats.hover_height
				_grid_floor_found = true
		position_prev = old
		fall_velocity = 0.0
		speed_value = 0.0
		_set_pose(old, dt)
		_model.animate(self, dt)
		return
	_hold_on_grid = false
	position_prev = old
	var fwd := _forward()
	var pos := _integrate(old, fwd, dt)
	pos = _pod_collision(old, pos, dt)
	pos = _ground_contact(pos, dt)
	_surface_tag(pos, dt)
	if zon or zoff:
		_update_spline_orientation(pos, dt)
	else:
		_align_nose(dt)

	var prev_speed := speed_value
	var moved := pos - old
	var speed_3d := zon or zoff or magnet
	var speed_raw := moved.length() / dt if speed_3d else Vector2(moved.x, moved.z).length() / dt
	speed_value = speed_raw
	if moved.dot(fwd) < 0.0:
		speed_value = -speed_value
	_set_pose(pos, dt)
	if not zon and zoff and (ground_dist < 12.0 or _zoff_elapsed > 8.0):
		zoff = false
		_zoff_elapsed = 0.0
		gravity_tube_angle = 0.0
	_race_progress(pos, dt)
	damage_left = maxf(health[0], maxf(health[1], health[2]))
	damage_right = maxf(health[3], maxf(health[4], health[5]))
	boost_charge = 1.0 if boost_state == 2 or boosting else (boost_timer if boost_state == 1 else 0.0)
	_model.animate(self, dt)

	grounded = ground_dist < 15.0
	# A push out of a wall can move the pod sideways in one frame and fake a speed spike; the
	# drop back from it is no crash, so the drop counts from the lower of the last two frames.
	# Exclude artificial RAY_SKIN standoff pushbacks and single-tick 3D/2D speed metric switches.
	var death_speed_val := speed_value
	if _frame_skin_push != Vector3.ZERO:
		var moved_phys := moved - _frame_skin_push
		var phys_spd := moved_phys.length() / dt if speed_3d else Vector2(moved_phys.x, moved_phys.z).length() / dt
		if moved_phys.dot(fwd) < 0.0:
			phys_spd = -phys_spd
		death_speed_val = maxf(speed_value, phys_spd)
		_frame_skin_push = Vector3.ZERO
	var base := minf(prev_speed, _speed_before)
	_speed_before = prev_speed
	var metric_switched := speed_3d != _prev_speed_3d
	_prev_speed_3d = speed_3d
	if not metric_switched and (not zon or (not ai and speed_value < 120.0)):
		_death_speed(base - death_speed_val, base)
	# UpdatePhysicsContact: an exploding pod respawns once it slows below 200 or after 2-3 s.
	if exploding:
		explode_timer -= dt
		if speed_value < 200.0 or explode_timer < 0.0:
			respawn_pending = true
	if fall_timer > 3.0 and not respawn_pending:
		respawn_pending = true
		death_cause = "fall"
	if respawn_pending:
		_respawn()


## swrRace_UpdatePlayerControl: two taunt taps inside the retail 0.45 s window trigger a line;
## Sebulba (pilot 2) also fires the type-8 flamejet, once per 15 s.
func _handle_taunt() -> void:
	var allow_ai_flame := controller is PodController.Racer and pilot >= 0 and GameState.base_pilot(pilot) == 2
	if not inp.taunt or (not controller is PodController.Player and not allow_ai_flame):
		return
	if _taunt_tap_window <= 0.0:
		_taunt_tap_window = TAUNT_TAP_WINDOW
		return
	_taunt_tap_window = 0.0
	if dead or out or exploding or respawn_pending or finished or locked or pilot < 0:
		return
	var speaker := GameState.base_pilot(pilot)
	var candidates := [0x15, 0x16, 0x17, 0x18, 0x19]
	if randf() < 0.5:
		candidates = [3, 0x11, 0x12, 0x13, 0x14]
		if speaker == 0xe:
			candidates = [3, 0x12, 0x12, 0x13, 0x14]
	var voice_pos: Variant = null if (controller is PodController.Player and not get_meta("remote_audio", false)) else global_position
	var sound_slot := Sfx.voice_random(1, speaker, candidates, voice_pos)
	if sound_slot >= 0:
		taunt_voice.emit(sound_slot)
	if speaker != 2 or GameState.online or flame_attack_cooldown > 0.0:
		return
	start_flame_attack()
	flame_attack.emit()


func start_flame_attack() -> void:
	flame_attack_cooldown = FLAME_ATTACK_COOLDOWN
	Sfx.play_spatial_range(0x87, 6, global_position, 0.23 + 0.04 * randf(), 1.0, 50.0, 500.0)
	Sfx.play_spatial_range(0x88, 7, global_position, 0.23 + 0.04 * randf(), 1.0, 50.0, 500.0)
	_model.start_flame_attack(self)


func flame_attack_origin() -> Vector3:
	return _model.flame_origin(self) if _model else global_position


func is_flame_attack_active() -> bool:
	return not GameState.online and not dead and not out and not exploding and not invincible and _model != null and _model.is_flame_firing()


func flame_jet_points() -> Array[Vector3]:
	if _model != null:
		return _model.flame_jet_points(self)
	var b := global_basis
	var p0 := global_position + (-b.z + 5.0 * b.x) * UNIT
	return [p0, p0 + b.x.normalized() * 4.5, p0 + b.x.normalized() * 5.2 + b.z.normalized() * 2.2]


## Continuous volumetric flamejet hitbox: ignites live rivals inside the active right-flank stream.
func apply_flame_jet_contact(pts: Array[Vector3], attacker: Pod = null, hit_radius := 3.8) -> bool:
	if GameState.online or self == attacker or dead or out or invincible or finished or exploding or pts.size() < 2 or _flame_hit_cd > 0.0:
		return false
	var right_n := global_basis.x.normalized()
	var probes: Array[Vector3] = [
		global_position,
		global_position + right_n * 1.4,
		global_position - right_n * 1.4,
	]
	var min_d2 := INF
	var best_pt := pts[0]
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		for pr: Vector3 in probes:
			var cp := Geometry3D.get_closest_point_to_segment(pr, a, b)
			var d2 := pr.distance_squared_to(cp)
			if d2 < min_d2:
				min_d2 = d2
				best_pt = cp
	if min_d2 > hit_radius * hit_radius:
		return false
	_flame_hit_cd = 0.40
	var source_side := global_basis.inverse() * (best_pt - global_position)
	var first := 0 if source_side.x < 0.0 else 3
	var unlit: Array[int] = []
	for k in 3:
		if (status[first + k] & 8) == 0:
			unlit.append(first + k)
	var part: int = unlit[randi() % unlit.size()] if not unlit.is_empty() else (first + randi_range(0, 2))
	status[part] |= 8
	if attacker != null:
		last_flame_by = weakref(attacker)
		flame_age = 0.0
	_take_damage(part, 0.08)
	repair_hold = 0.0
	repair_timer = 0.0
	_update_fire_audio()
	return true


## swrRace_SpawnFlameAttack: nearby live pods catch fire on one engine in the attacked side.
func apply_flame_attack(origin: Vector3, attacker: Pod = null) -> bool:
	if GameState.online or self == attacker or dead or out or invincible or finished or exploding:
		return false
	if global_position.distance_to(origin) > FLAME_ATTACK_RADIUS * UNIT:
		return false
	var source_side := global_basis.inverse() * (origin - global_position)
	var first := 0 if source_side.x < 0.0 else 3
	status[first + randi_range(0, 2)] |= 8
	if attacker != null:
		last_flame_by = weakref(attacker)
		flame_age = 0.0
	_update_fire_audio()
	return true


## Boost start (UpdatePlayerControl): the first fresh press of thrust (or boost with throttle
## over 0.6) decides; inside the window it gives thrust x4 until thrust is let go or 290.
## The press is read during the countdown too, while the pod is still locked.
func _start_boost(raw: PodInput, dt: float) -> void:
	var thrust := raw.throttle > 0.5
	_thrust_hold = _thrust_hold + dt if thrust else 0.0
	_boost_hold = _boost_hold + dt if raw.boost else 0.0
	if (thrust and _thrust_hold < 0.2) or (raw.throttle > 0.6 and raw.boost and _boost_hold < 0.2):
		if not start_tried:
			start_tried = true
			start_boost = start_window
			# swrRace_UpdatePlayerControl: the first successful boost-start plays pilot voice 2.
			if start_boost and controller is PodController.Player and pilot >= 0:
				Sfx.voice(1, GameState.base_pilot(pilot), 2)
	if start_boost and (not thrust or speed_value > 290.0):
		start_boost = false


# stdMath_Decelerator 0x480650 computes 1 - (33.3333*dt) / (d + 33.3333*dt);
# the constant is the exact 0x42055556 float. Keep the native operation order.
const DECEL_RATE := 33.333335876464844

static func _decel(d: float, dt: float) -> float:
	var k := DECEL_RATE * dt
	return 1.0 - k / (d + k)


func _forward() -> Vector3:
	if zon or zoff:
		return -_basis_3d.z.normalized()
	var a := deg_to_rad(yaw)
	var p := deg_to_rad(nose)
	return Vector3(-sin(a) * cos(p), sin(p), -cos(a) * cos(p))


## swrRace_UpdateSplineOrientation 0x47a610..0x47a92e: authentic 3D Zero-G tube steering,
## spline lookahead alignment, barrel roll (gravity_tube_angle) and ZOFF upright unroll.
func _update_spline_orientation(pos: Vector3, dt: float) -> void:
	var fwd := -_basis_3d.z.normalized()
	tube_look_ahead = clampf(tube_look_ahead, 0.01, 2.0)
	if cursor != null:
		var p0 := cursor.at_offset(0.0).origin
		var p1 := cursor.at_offset(tube_look_ahead).origin
		var d2 := p0.distance_squared_to(p1)
		if d2 < 18000.0:
			tube_look_ahead = minf(tube_look_ahead + 0.01, 2.0)
		elif d2 > 90000.0:
			tube_look_ahead = maxf(tube_look_ahead - 0.01, 0.01)
		var to_t := p1 - pos
		if to_t.length_squared() > 1.0:
			var blend := 1.0 - pow(0.8, dt * FRAME_RATE)
			fwd = fwd.lerp(to_t.normalized(), blend).normalized()
	var cur_up := _basis_3d.y.normalized()
	var right := fwd.cross(cur_up)
	if right.length_squared() < 1e-6:
		right = _basis_3d.x.normalized()
	right = right.normalized()
	cur_up = right.cross(fwd).normalized()
	_basis_3d = Basis(right, cur_up, -fwd)
	if zon:
		gravity_tube_angle -= 2.0 * dt * turn_rate_target
		gravity_tube_angle += 1000.0 * dt * tilt_manual
		gravity_tube_angle = clampf(gravity_tube_angle, -180.0, 180.0)
		gravity_tube_angle *= pow(0.98, dt * FRAME_RATE)
	else:
		# ZOFF exit unroll: smooth roll toward surface normal (or world up while airborne) before touchdown.
		var tgt_up := up.normalized() if ground_dist < NO_GROUND else Vector3.UP
		var proj := tgt_up - fwd * tgt_up.dot(fwd)
		var roll_err_deg := 0.0
		if proj.length_squared() > 1e-4:
			proj = proj.normalized()
			roll_err_deg = rad_to_deg(atan2(proj.dot(_basis_3d.x), proj.dot(_basis_3d.y)))
		gravity_tube_angle = roll_err_deg * 10.0
	var dyaw := deg_to_rad(dt * turn_rate * 1.5)
	var dpitch := deg_to_rad(dt * pitch_rate * 1.5) if zon else 0.0
	var droll := deg_to_rad(dt * gravity_tube_angle)
	_basis_3d = (_basis_3d
			* Basis(Vector3.UP, dyaw)
			* Basis(Vector3.RIGHT, dpitch)
			* Basis(Vector3.FORWARD, droll)).orthonormalized()
	var f := -_basis_3d.z
	if f.x * f.x + f.z * f.z > 1e-4:
		yaw = rad_to_deg(atan2(-f.x, -f.z))
	nose = rad_to_deg(asin(clampf(f.y, -1.0, 1.0)))
	if zon:
		up = _basis_3d.y
	_vis_up = _basis_3d.y


## The pod keeps its own pitch and only eases it towards the ground's slope near
## the ground; in the air the nose sinks at 22 deg/s (swrRace_AlignToSurface).
func _align_nose(dt: float) -> void:
	if zon or zoff:
		return
	var a := deg_to_rad(yaw)
	var flat := Vector3(-sin(a), 0.0, -cos(a))
	var surf := flat - up * flat.dot(up)
	var target := rad_to_deg(asin(clampf(surf.normalized().y, -1.0, 1.0))) if surf.length_squared() > 1e-6 else nose
	var d := (target - nose) * (1.0 / 3.0 if target < nose else 0.5)
	var hi := stats.hover_height * 1.5
	var lo := (2.0 * HOVER_RADIUS + stats.hover_height) / 3.0
	var blend := (hi - ground_dist) / (hi - lo)
	if blend <= 0.0:
		d = -22.0 * dt if nose > -37.0 else 0.0
		if pitch < 0.0 and nose < -10.0:
			d -= dt * pitch * 20.0
	elif blend < 1.0:
		d *= blend
	nose += d


func _damaged_sides() -> int:
	var sides := 0
	for i in 6:
		if status[i] & 0x14:
			sides |= 1 if i < 3 else 2
	return sides


# UpdatePlayerControl + CalcTargetTurnRate.
func _control(dt: float) -> void:
	var damaged := _damaged_sides()
	var thrust := inp.throttle > 0.5
	# 0x46bec0: bit 8 is set by a deflected analog throttle axis and cleared by digital
	# brake. The port's keyboard throttle never sets it, matching the digital native path.
	score_flag = inp.analog_throttle and inp.brake <= 0.5
	braking = inp.brake > 0.5
	pitch = inp.pitch if inp.pitch != 0.0 else (0.8 if inp.nose_down else 0.0)
	var boost_go := _boost_charge(dt)
	if damaged:
		boost_go = false
		boosting = false

	var steer := inp.steer
	if throttle_settled and not braking:
		var left_pull := 0.0
		var right_pull := 0.0
		for i in 6:
			var w := 0.0
			if health[i] > 0.20:
				w += pow((health[i] - 0.20) / 0.80, 1.35) * 0.28
			if status[i] & 8:
				w += 0.14
			if status[i] & 0x14:
				w += 0.22
			if i < 3:
				left_pull += w
			else:
				right_pull += w
		var pen := clampf(right_pull - left_pull, -1.0, 1.0)
		steer += pen * 0.72

	_engine_fire(dt)
	_repair(dt)

	if braking and speed_value < 70.0:
		throttle_settled = false
	if not thrust:
		throttle = 0.1 if pitch >= -0.5 or speed_value >= 20.0 else pitch * 0.4
	else:
		throttle = 0.5 if damaged else 1.0
	if wall_hit_cooldown <= 0.0 and throttle > 0.3:
		throttle_settled = true
	_tilt(dt, damaged)
	sliding = airborne or inp.slide
	slide = clampf(slide + (0.5 if sliding and speed_value > 100.0 else -0.5) * dt, 0.0, 1.0)
	not_accel = not thrust
	if boost_go:
		boosting = true
	if boosting and not thrust:
		boosting = false

	turn_rate_target = 0.0
	if absf(steer) >= 0.05:
		var sq := steer * 1.25
		turn_rate_target = -stats.max_turn_rate * sq * absf(sq) * 0.8
	pitch_rate_target = 0.0
	if zon:
		if absf(pitch) >= 0.05:
			var psq := pitch * 1.25
			pitch_rate_target = clampf(-stats.max_turn_rate * psq * absf(psq) * 0.8 * 0.5,
					-stats.max_turn_rate * 0.5, stats.max_turn_rate * 0.5)
		pitch = 0.0
	elif pitch > 0.1 or pitch < -0.1:
		turn_rate_target *= 1.0 - pitch * 0.4
		if throttle > 0.5 and (pitch > 0.1 or not airborne):
			throttle += pitch * 0.4

	wall_hit_cooldown -= dt
	if wall_hit_cooldown > 0.0:
		throttle = 0.0
	turn_rate_target = clampf(turn_rate_target, -stats.max_turn_rate, stats.max_turn_rate)


# swrRace_BoostCharge 0x46bd20: 0 idle, 1 charging, 2 ready. State 0/1 need boost or
# throttle > 0.6 and pitch > 0.7 (strict); state 2 allows exactly 0.7 and fires on boost.
func _boost_charge(dt: float) -> bool:
	if speed_value <= stats.max_speed * 0.75 or exploding or invincible or respawn_pending or finished or boosting:
		boost_state = 0
		return false
	var boost_held := inp.boost or inp.throttle > 0.6
	var charging := pitch > 0.7
	match boost_state:
		0:
			if boost_held and charging:
				boost_state = 1
				boost_timer = 0.0
		1:
			if boost_held and charging:
				boost_timer += dt
				if boost_timer > 1.0:
					boost_state = 2
		2:
			if pitch < 0.7:
				boost_state = 0
			elif inp.boost:
				boost_state = 0
				return true
	return false


## swrRace_UpdateHeat 0x4788c0: on lava heat falls 20/s, otherwise boosting cools at heatRate
## and idling warms at coolRate. Heat clamps to 0..100; an overheat (< 0) ignites one part,
## restricted to the left three when tiltManual < -0.5.
func _heat(dt: float) -> void:
	# swrRace_UpdateHeat 0x4788c0: on lava only the tilted-down side can ignite
	# (tilt < -0.5 -> parts 0..2, tilt > +0.5 -> parts 3..5); exactly 0 also overheats.
	var side := 0
	if on_lava:
		heat -= 20.0 * dt
		if tilt_manual < -0.5:
			side = -1
		elif tilt_manual > 0.5:
			side = 1
	elif boosting:
		heat -= stats.heat_rate * dt
	else:
		heat += stats.cool_rate * dt
	heat = minf(heat, 100.0)
	if heat <= 0.0:
		heat = 0.0
		var part := randi() % 3 if side < 0 else (3 + randi() % 3 if side > 0 else randi() % 6)
		status[part] |= 8
		boosting = false


func _engine_fire(dt: float) -> void:
	for i in 6:
		if status[i] & 8:
			_take_damage(i, (randf() * 0.1 + 0.1) * dt)


func _take_damage(part: int, amount: float) -> void:
	# swrRace_TakeDamage 0x474cd0: immunity-scaled health, status bit, peak health, total.
	if invincible or dead or finished:
		return
	boosting = false
	health[part] = minf(health[part] + stats.damage_immunity * amount, 1.0)
	status[part] |= 1
	health_max[part] = maxf(health_max[part], health[part])
	total_damage += amount


# swrRace_Repair: one part at a time, the worst one over 0.5, until it is down to half of
# the worst it has been. Burning parts go out with 3 % per frame (not on Lava).
func _repair(dt: float) -> void:
	repair_hold = repair_hold + dt if inp.repair else 0.0
	repair_held = repair_hold > 0.5
	repair_timer -= dt
	if repair_held:
		repair_timer = 0.1
	var part := -1
	for i in 6:
		status[i] &= ~0x10
		if status[i] & 4:
			part = i
			status[i] &= ~4
	if repair_timer > 0.0:
		if part < 0:
			var worst := 0.5
			for i in 6:
				if health[i] > worst:
					worst = health[i]
					part = i
		if part >= 0 and health[part] > health_max[part] * 0.5:
			status[part] |= 4
		if not on_lava:
			for i in 6:
				if status[i] & 8:
					status[i] |= 0x10
	repairing = false
	for i in 6:
		if status[i] & 4:
			repairing = true
			health[i] -= dt * 0.25 * health_max[i] * stats.repair_rate
		if status[i] & 0x10 and randf() < 0.03:
			status[i] &= ~8
	# 0x46acdc: while repairing, a 15 % roll starts voice line 10 once (sound flag 0x10000);
	# ending the repair always plays line 11 once. Not a transition-only one-shot.
	if controller is PodController.Player and pilot >= 0:
		var speaker := GameState.base_pilot(pilot)
		var voice_pos: Variant = global_position if get_meta("remote_audio", false) else null
		if repairing:
			if not repair_voice and randf() < 0.15:
				Sfx.voice(1, speaker, 10, voice_pos)
				repair_voice = true
		elif repair_voice:
			Sfx.voice(1, speaker, 11, voice_pos)
			repair_voice = false
	_update_fire_audio()

	var left := health[0] >= 1.0 or health[1] >= 1.0 or health[2] >= 1.0
	var right := health[3] >= 1.0 or health[4] >= 1.0 or health[5] >= 1.0
	if not (left or right):
		warning_timer = randf() * 4.0 + 6.0
	else:
		warning_timer -= dt
		if was_boosting:
			warning_timer = 0.0
		if warning_timer <= 0.0:
			if left and right:
				_explode(1 if randf() < 0.5 else 2, "parts")
			else:
				_explode(1 if left else 2, "parts")


# swrRace_Tilt 0x46b5a0: the roll buttons (AI: 1 on side surfaces), none with a damaged engine
# side or below 200; eases at 3.2/s and halves once it is back under 0.1. The player also keeps
# sound 0x4b (pitch 0.5) looping while a roll button is held on a magnet surface (swrRace.c 3170).
func _tilt(dt: float, damaged: int) -> void:
	var b := float(inp.roll) if inp.roll != 0 else (0.0 if controller is PodController.Player else (1.0 if on_side else 0.0))
	if controller is PodController.Player and inp.roll != 0 and magnet:
		Sfx.keep(0x4b, 7, 0.5, 1.0)
	if damaged or speed_value < 200.0:
		b = 0.0
	tilt_manual = move_toward(tilt_manual, b, 3.2 * dt)
	if b == 0.0 and absf(tilt_manual) < 0.1:
		tilt_manual *= 0.5


func _turn(dt: float) -> void:
	# swrRace_UpdateTurn 0x44ae40: ease turnRate toward its target, apply yaw and decay the kick.
	var target := turn_rate_target
	if _damaged_sides():
		target *= 0.8
	elif boosting:
		target *= 0.5
	elif not zon:
		target *= 1.0 - absf(tilt_manual) * 0.5
	if magnet:
		target *= 0.5
	var resp := stats.turn_response
	if turn_rate <= target:
		if turn_rate < 0.0:
			resp *= 5.0
		turn_rate = minf(turn_rate + resp * dt, target)
	else:
		if turn_rate > 0.0:
			resp *= 5.0
		turn_rate = maxf(turn_rate - resp * dt, target)
	if (turn_modifier > 0.0 and turn_rate < 0.0) or (turn_modifier < 0.0 and turn_rate > 0.0):
		turn_rate = 0.0
	# 0x47acca..0x47ad4b: on magnet surfaces, UpdateTurn receives 0 and auto_tilt is added
	# directly to yaw (not scaled by dt); off magnet, auto_tilt is a deg/s rate inside UpdateTurn.
	if not zon and not zoff:
		var yaw_step := (turn_rate + turn_modifier) * dt + auto_tilt if magnet \
				else (turn_rate + auto_tilt + turn_modifier) * dt
		yaw = _wrap_heading(yaw + yaw_step)
	turn_modifier *= _decel(1.5, dt)
	if absf(turn_modifier) < 0.5:
		turn_modifier = 0.0
	if zon:
		pitch_rate = move_toward(pitch_rate, pitch_rate_target, stats.turn_response * dt)
	else:
		pitch_rate = move_toward(pitch_rate, 0.0, stats.turn_response * dt)


## swrRace_UpdateTurn 0x44ae40 keeps +180 as +180 (only one subtraction/addition).
static func _wrap_heading(a: float) -> float:
	if a > 180.0:
		a -= 360.0
	if a < -180.0:
		a += 360.0
	return a


func _update_speed(dt: float) -> float:
	# swrRace_UpdateSpeed 0x4783e0: throttle/brake integration, then the speed curve.
	var k := 4.0 if boosting or start_boost else 1.5
	if throttle <= 0.1:
		if throttle >= -0.1:
			# 0x4783e0: score flag 8 keeps the slow deceleration interval; otherwise a
			# small residual thrust decays fast (10.0).
			accel_thrust *= _decel(stats.deceleration if score_flag or accel_thrust >= 0.2 else 10.0, dt)
		else:
			accel_thrust += dt * k * throttle
			if throttle > -0.6 and accel_thrust < throttle * 0.5:
				accel_thrust *= _decel(20.0, dt)
	else:
		accel_thrust += dt * k * throttle
		var ceiling := throttle / (1.0 - throttle) if throttle < 0.99 else 10000.0
		if accel_thrust > ceiling:
			accel_thrust *= _decel(stats.deceleration, dt)
	if braking:
		accel_thrust *= _decel(stats.air_brake, dt)
	var a := accel_thrust
	var speed := a * stats.max_speed / (stats.acceleration + a)
	if a <= 0.0:
		speed = -(-a * stats.max_speed) / (stats.acceleration - a)
	speed *= speed_multiplier
	# flags1 GROUNDED/IMMUNITY: the first contact with a slow surface arms one crash immunity.
	if ground_dist >= 15.0:
		grounded = false
	else:
		if not grounded:
			grounded = true
			if surface_speed_factor < 1.0:
				surface_immunity = true
		speed *= surface_speed_factor     # terrain drag only near the ground
	speed += surface_speed_bonus
	if zoff and speed < 75.0:
		speed = 75.0
	return speed


func _apply_boost(dt: float) -> float:
	# swrRace_ApplyBoost 0x4787f0: boostValue reaches 1.5/s while boosting, Decel(5) otherwise.
	if boosting:
		boost_value += 1.5 * dt
	else:
		if boost_value > 0.0:
			boost_value *= _decel(5.0, dt)
		if boost_value < 0.001:
			boost_value = 0.0
	if braking:
		boosting = false
	if boost_value > 0.0:
		return boost_value * stats.boost_thrust / (boost_value + 0.33)
	return 0.0


func _traction(b: float, c: Vector3, dt: float) -> Vector3:
	# swrRace_ApplyTraction 0x478a70: slide2/grip pull velocityDir toward the heading.
	var dir := c if b > 0.0 else -c
	var dot := dir.dot(velocity_dir)
	if dot < 0.0:
		velocity_dir += dir * -dot
	var grip := stats.traction * surface_grip_factor * slide2
	var keep := pow((1.0 - grip * grip) * 0.996666, dt * FRAME_RATE)
	velocity_dir = c * b * (1.0 - keep) + velocity_dir * keep
	var target := 0.8 if not_accel else 1.0
	if sliding:
		target *= 0.45
	slide2 = move_toward(slide2, target, 2.0 * dt)
	return velocity_dir.normalized() * absf(b)


func _integrate(old: Vector3, fwd: Vector3, dt: float) -> Vector3:
	var speed := _update_speed(dt) + _apply_boost(dt)
	var vel := _traction(speed, fwd, dt)
	if not magnet and not zon and not zoff and vel.y > 0.0:
		var horiz := vel.x * vel.x + vel.z * vel.z
		if horiz * 0.1369 < vel.y * vel.y:
			vel.y = sqrt(horiz) * 0.2
	vel += velocity_collision_op
	velocity_collision *= _decel(4.0, dt)
	velocity_collision_op *= _decel(4.0, dt)

	var dot := vel.dot(velocity_slope)
	var slope_len := velocity_slope.length()
	if dot < 0.0 or slope_len <= 1.0:
		vel += velocity_slope
	else:
		if speed > 1.0:
			var ratio := dot / (speed * 60.0)
			if ratio > 0.0:
				accel_thrust += 2.0 * dt * ratio
		vel += velocity_slope * maxf(dot / slope_len * 0.01, 1.0)

	var pos := old + vel * dt
	var saved := pos
	_skin_pushback = Vector3.ZERO
	var space := get_world_3d().direct_space_state
	var mask := track.collision_mask_for(collision_toggles)
	_ray_q.collision_mask = mask
	for i in 7:
		var seg := pos - old
		if seg.length() <= 0.001:
			break
		_ray_q.from = old * UNIT
		_ray_q.to = pos * UNIT
		var hit := space.intersect_ray(_ray_q)
		if hit.is_empty():
			break
		var n: Vector3 = hit.normal
		var pen := n.dot(hit.position / UNIT) - n.dot(pos)
		pos += n * (pen + RAY_SKIN)
		_skin_pushback += n * maxf(0.0, RAY_SKIN - maxf(-pen, 0.0))
	wall_pushback = pos - saved
	_frame_skin_push = _skin_pushback
	return pos


## swrRace_DetectWallScrape: the pod is a sphere of intersect_radius (min 1.5), pushed out
## of the walls in two passes. Probed with horizontal rays (or full 3D rays inside Zero-G tubes)
## so normal road floor below never counts except during Zero-G containment.
func _wall_sphere(pos: Vector3) -> Vector3:
	var r := maxf(stats.intersect_radius * (1.0 - 0.75 * absf(tilt_manual)), 1.5)
	var space := get_world_3d().direct_space_state
	var mask := track.collision_mask_for(collision_toggles)
	if not zon and ground_dist > r + 0.5:
		_wall_broad_shape.radius = r * UNIT
		_wall_broad_q.shape = _wall_broad_shape
		_wall_broad_q.transform = Transform3D(Basis.IDENTITY, pos * UNIT)
		_wall_broad_q.collision_mask = mask
		if space.intersect_shape(_wall_broad_q, 1).is_empty():
			return pos
	_ray_q.collision_mask = mask
	var fwd := _forward()
	var rx := _basis_3d.x.normalized()
	var ry := _basis_3d.y.normalized()
	var ray_n := 14 if zon else 16
	for pass_i in 2:
		var push := Vector3.ZERO
		var deepest := 0.0
		for k in ray_n:
			var dir: Vector3
			if not zon:
				var a := k * TAU / 16.0
				dir = Vector3(cos(a), 0.0, sin(a))
			elif k < 8:
				var a := k * TAU / 8.0
				dir = rx * cos(a) + ry * sin(a)
			elif k == 8:
				dir = fwd
			elif k == 9:
				dir = -fwd
			else:
				var a := (k - 10) * TAU / 4.0
				dir = (rx * cos(a) + ry * sin(a)) * 0.7071 + fwd * 0.7071
			_ray_q.from = pos * UNIT
			_ray_q.to = (pos + dir * r) * UNIT
			var hit := space.intersect_ray(_ray_q)
			if hit.is_empty():
				continue
			var n: Vector3 = hit.normal
			if not zon and absf(n.y) >= 0.7:
				continue
			var depth := r - pos.distance_to(hit.position / UNIT)
			var h := n.normalized() if zon else Vector3(n.x, 0.0, n.z).normalized()
			if depth > 0.0 and push.dot(h) < depth:
				push += h * (depth - push.dot(h))
			if pass_i == 0 and depth > deepest and (not zon or absf(n.dot(fwd)) > 0.25):
				deepest = depth
				if speed_value > 50.0 and absf(global_basis.y.normalized().dot(n)) < 0.5:
					_queue_scrape(0, {s = speed_value * 0.002, len = 0.3, pos = hit.position / UNIT, dir = n})
		if push == Vector3.ZERO:
			break
		pos += push
	return pos


# swrRace_RaycastGround: straight down, or against the surface normal on Magnet ground.
# Handles Zero-G (`zon` free tube flight) and `zoff` smooth landing settle per SWEP1RCR.EXE.
func _ground_contact(pos: Vector3, dt: float) -> Vector3:
	if zon:
		# UpdateControlAndMove 0x47ae65 + UpdateWallContact 0x47a200:
		# no ground raycast in Zero-G; terrainModel uses spline_mesh, surface factors stay nominal.
		terrain_mesh = spline_mesh
		surface_speed_factor = 1.0
		surface_grip_factor = 1.0
		ground_dist = NO_GROUND
		up = _basis_3d.y.normalized()
		velocity_slope *= _decel(6.0, dt)
		auto_tilt = 0.0
		fall_velocity = 0.0
		fall_timer = 0.0
		airborne = false
		hit_bottom = false
		var zbefore := pos
		pos = _wall_sphere(pos)
		_wall_collision(wall_pushback + pos - zbefore, dt)
		return pos
	# swrRace_UpdateGroundContact 0x479e10: raycast, slope, gravity and wall in one step.
	var down := -up if magnet else Vector3.DOWN
	var hit := _ground_ray(pos, down)
	if hit.is_empty() and magnet:
		down = Vector3.DOWN
		hit = _ground_ray(pos, down)
	if hit.is_empty():
		ground_dist = NO_GROUND
		up = Vector3.UP
	else:
		ground_dist = hit.dist - RAY_SKIN
		var n: Vector3 = hit.normal
		up = -n if n.dot(down) > 0.0 else n
		if magnet and up.y < 0.05:
			up.y = 0.05
			up = up.normalized()
	_slope_steering(up, ground_dist, dt)
	if zoff:
		_zoff_elapsed += dt
		fall_timer = 0.0
		airborne = false
		hit_bottom = false
		fall_velocity = 0.0
	else:
		pos = _apply_gravity(pos, ground_dist, dt)
	var before := pos
	pos = _wall_sphere(pos)
	_wall_collision(wall_pushback + pos - before, dt)
	return pos


# The spline mesh is a search-length hint, not necessarily the floor below the pod. At stacked
# forks (Abyss), the cursor can still follow the lower route until the upper floor rebinds it.
# Resolve the nearest active surface inside that bound; retry the full ray if the hint's zone
# is no longer solid. Sets terrain_mesh; returns {dist, normal} or {}.
func _ground_ray(pos: Vector3, down: Vector3) -> Dictionary:
	var from := pos - down * RAY_SKIN
	var reach := 10000.0
	if spline_mesh >= 0 and not full_raycast and not zon:
		var h := track.ray_mesh(spline_mesh, from, down)
		if not h.is_empty():
			# Extend past the cached hit slightly so float rounding cannot exclude the floor itself.
			reach = minf(reach, from.distance_to(h.position) + RAY_SKIN)
	_ray_q.from = from * UNIT
	_ray_q.to = (from + down * reach) * UNIT
	_ray_q.collision_mask = track.collision_mask_for(collision_toggles)
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(_ray_q)
	if hit.is_empty() and reach < 10000.0:
		_ray_q.to = (from + down * 10000.0) * UNIT
		hit = space.intersect_ray(_ray_q)
	if hit.is_empty():
		terrain_mesh = -1
		return {}
	terrain_mesh = track.mesh_of(hit)
	return {dist = from.distance_to(hit.position / UNIT), normal = hit.normal}


# swrRace_UpdateSurfaceTag: the ground's behaviour (track.json "b") sets the collision
# toggles, the ray mode and the terrain effects; speed and grip ease toward them.
func _surface_tag(pos: Vector3, dt: float) -> void:
	var ice := 75.0 - speed_value if zon and speed_value < 75.0 else 0.0
	var traction := 1.0
	var skid := 1.0
	full_raycast = false
	magnet = false
	on_lava = false
	on_fall = false
	on_soft = false
	on_swamp = false
	on_side = false
	on_offroad = false
	offroad_level = 0.0
	_tag_dt = dt
	var m := spline_mesh if zon else terrain_mesh
	if zon:
		terrain_mesh = m
	if m >= 0 and track.mesh_unk1[m] >= 0:
		var u := track.mesh_unk1[m]
		var r := track.mesh_reaction[m]
		collision_toggles = (track.mesh_zone_on[m] | (collision_toggles & ~track.mesh_zone_off[m])) & 0xFFFFFF00
		full_raycast = u & 0x10 != 0
		magnet = u & 0x20 != 0
		on_lava = r & 0x2000 != 0
		on_fall = r & 0x4000 != 0
		on_soft = r & 0x8000 != 0
		on_swamp = r & 0x400 != 0
		if r & 0x10:
			on_offroad = true
			offroad_level = 1.0
		elif r & 0x8:
			on_offroad = true
			offroad_level = 0.85 if on_swamp else 0.65
		on_side = r & 0x20000000 != 0
		if track.mesh_trig[m] >= 0:
			track.activate_triggers(self, track.mesh_trig[m], pos, lap)
		if r & 1:
			if not zon:
				_basis_3d = global_basis.orthonormalized()
				gravity_tube_angle = 0.0
				tube_look_ahead = 0.5
				zon = true
				zoff = false
				_zoff_elapsed = 0.0
				fall_velocity = 0.0
				velocity_slope = Vector3.ZERO
		elif (r & 2) and zon:
			var v_exit := (pos - position_prev) / maxf(dt, 0.001)
			if v_exit.length_squared() > 0.01:
				velocity_dir = v_exit
			velocity_slope = Vector3.ZERO
			zon = false
			zoff = true
			_zoff_elapsed = 0.0
			fall_velocity = 0.0
		if r & 4:
			ice = 200.0
		if r & 8:
			traction = 0.75
			if zon:
				boosting = false
		if r & 0x10:
			traction = 0.1
			boosting = false
		if r & 0x20:
			skid = 0.2
	if track.special_trig >= 0:
		track.activate_triggers(self, track.special_trig, pos, lap)
	if finished:
		skid = 1.0
	surface_speed_bonus = move_toward(surface_speed_bonus, ice, 25.0 * dt)
	surface_speed_factor = 1.0 if (zon and traction >= 1.0) else move_toward(surface_speed_factor, traction, 0.5 * dt)
	surface_grip_factor = 1.0 if (zon and skid >= 1.0) else move_toward(surface_grip_factor, skid, 0.5 * dt)
	if on_fall and not airborne and not respawn_pending:
		respawn_pending = true
		death_cause = "pit"


# swrRace_UpdateRaceProgress: moves the cursor along with the pod, rebinds it to the branch
# the ground belongs to and counts the lap.
func _race_progress(pos: Vector3, dt: float) -> void:
	if cursor == null:
		return
	var r := cursor.advance(pos, position_prev, dt)
	spline_mesh = cursor.mesh()
	var binding := _spline_binding(pos, dt)
	if _lap_completion(r[1] or binding == 1, dt):
		lap_done.emit()
	if r[2]:
		checkpoint_count += 1
		move_tick = 0
	if r[1]:
		checkpoint_count = 0
		if not r[2] and move_tick < 200:
			move_tick += 1


## swrObjJdge_IsRacerRacing (0x462a70): true when the 3D wrong-way / low-speed guide arrow
## should be shown (UpdatePlayerHUD 0x462b20).
func needs_guide_arrow() -> bool:
	if finished or dead or out or locked or cursor == null:
		return false
	# 0x462a79..0x462ae5: Planet 1 Track 3 exclusion box on unk1 & 8
	if track != null and track.planet == 1 and track.planet_track == 3:
		var o := track._orig(global_position / UNIT)
		if o.x > -6081.0 and o.x < -5086.0 and o.y > -2801.0 and o.y < -1182.0:
			if terrain_mesh >= 0 and terrain_mesh < track.mesh_unk1.size() \
					and (track.mesh_unk1[terrain_mesh] & 8) != 0:
				return false
	if checkpoint_count > 4:
		return true
	var fwd := -global_basis.z
	fwd.y = 0.0
	var track_fwd := cursor.matrix().basis.y
	track_fwd.y = 0.0
	if fwd.length_squared() > 1e-6 and track_fwd.length_squared() > 1e-6:
		var align := fwd.normalized().dot(track_fwd.normalized())
		if align < -0.35:
			return true
		if speed_value < 60.0 and align < 0.35:
			return true
	return false


# swrRace_UpdateSplineBinding: ground that isn't the mesh under the cursor names its own
# spot on the spline (mesh_sample); the cursor jumps there, onto that mesh's branch.
func _spline_binding(pos: Vector3, dt: float) -> int:
	var m := terrain_mesh
	if spline_mesh == m or spline_mesh < 0 or m < 0 or on_side:
		return 0
	if track.mesh_unk1[m] >= 0 and track.mesh_unk1[m] & 8:
		return -1
	if track.mesh_sample[m] != 0:
		cursor.seek_to_progress(track.mesh_sample[m])
		cursor.advance(pos, position_prev, dt)
		spline_mesh = cursor.mesh()
	return 1


# swrRace_LapCompletion: true when the pod crosses the line forward (open tracks: reaches
# the end). Going back over the line and forward again doesn't count twice.
func _lap_completion(check: bool, dt: float) -> bool:
	if dead:
		check = true
	var prev := lap_comp
	lap_comp = cursor.lap_progress()
	idle_tick = idle_tick + dt if move_tick < 9 else 0.0
	if not check or (lap_comp > 0.8 and prev < 0.1):
		return false
	var max_c := lap_comp_max
	if lap_comp < 0.1:
		if max_c > 0.8:
			max_c -= 1.0
		if prev > 0.8:
			prev -= 1.0
	if not track.closed:
		lap_comp_max = lap_comp
		return lap_comp >= 1.0
	if max_c < lap_comp and prev - 0.01 <= max_c:
		idle_tick = 0.0
		lap_comp_max = lap_comp
		return max_c < 0.0
	return false


# swrRace_UpdateSplineCursor, mode 1: from where the pod died, forward to the first spot whose
# ground is solid, not Fall/Lava/NRSp and with no other pod within 30 u. Probes the ground
# with a ray every 0.04; on a miss it checks the segment's samples in tenths instead.
func _find_respawn_spot() -> void:
	var ray := true
	var first := true
	var space := get_world_3d().direct_space_state
	for guard in 2000:
		var m := cursor.matrix()
		var mesh := -1
		if ray:
			var q := PhysicsRayQueryParameters3D.create(m.origin * UNIT, (m.origin + Vector3.DOWN * 5000.0) * UNIT,
					track.collision_mask_for(collision_toggles))
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				mesh = track.mesh_of(hit)
		else:
			mesh = cursor.mesh()
		var bad := mesh < 0 or track.mesh_reaction[mesh] & 0x16000 != 0 or _pod_near(m.origin, 30.0)
		if zon and mesh >= 0 and (track.mesh_reaction[mesh] & 2) != 0:
			zon = false
		if bad:
			if ray and first:
				ray = false
				cursor.t = ceilf(cursor.t * 10.0) / 10.0
			else:
				cursor.t += 0.04 if ray else 0.1
			first = false
		elif not ray:
			cursor.t -= 0.09
			ray = true
			first = false
		else:
			return


func _pod_near(p: Vector3, r: float) -> bool:
	for other in get_tree().get_nodes_in_group("pods"):
		if other != self and (other as Node3D).global_position.distance_to(p * UNIT) < r * UNIT:
			return true
	return false


# swrRace_ResetToSpline: on the spline at the cursor (+ offset), facing along it.
func _reset_to_spline(off: float) -> void:
	var m := cursor.at_offset(off)
	var f := m.basis.y
	yaw = rad_to_deg(atan2(-f.x, -f.z))
	nose = rad_to_deg(asin(clampf(f.y, -1.0, 1.0)))
	up = m.basis.z
	_vis_up = up
	_basis_3d = Basis(m.basis.x, m.basis.z, -m.basis.y).orthonormalized()
	zoff = false
	_zoff_elapsed = 0.0
	pitch_rate = 0.0
	pitch_rate_target = 0.0
	spline_mesh = cursor.mesh() if zon else -1
	checkpoint_count = 0
	idle_tick = 0.0
	move_tick = 0
	if off < 0.0:
		lap_comp_max = lap_comp
	_reset_motion()
	_set_pose(m.origin, 1.0)
	position_prev = m.origin


func _slope_steering(n: Vector3, b: float, dt: float) -> void:
	# swrRace_ApplySlopeSteering 0x4791d0 (magnet: 0x479550): slope force along the surface,
	# auto-tilt from it; the magnet branch uses the speed-dependent steer magnitude.
	var g := Vector3.DOWN
	if absf(n.dot(g)) >= 0.995:
		velocity_slope *= 0.9
		auto_tilt = 0.0
		return
	var out1 := n.cross(n.cross(g)).normalized()   # uphill along the surface
	var slope_sin := out1.dot(g)
	var m := (1.0 - b * 0.02) * slope_sin if b <= 50.0 else 0.0
	var downhill := Vector3.ZERO
	if magnet:
		downhill = n.cross(g).normalized()
		out1 = n.cross(downhill).normalized()
		slope_sin = out1.dot(g)
		var slope_angle := rad_to_deg(asin(clampf(slope_sin, -1.0, 1.0)))
		var steer_mag := slope_angle * -1.1111112
		var v := speed_value
		if v >= 200.0:
			if v >= 250.0:
				if v >= 300.0:
					steer_mag = (steer_mag - 80.0) * 5.0 if v >= 350.0 \
							else (steer_mag - 60.0) * 2.5
				else:
					steer_mag = (steer_mag - 40.0) * 1.6666666
			else:
				steer_mag = (steer_mag - 25.0) * 1.3333334
		if steer_mag < 0.0:
			steer_mag = 0.0
		if slope_angle > 87.0:
			steer_mag *= 2.0
		m = steer_mag
	var force := m if magnet else m * m * 400.0
	var v2 := velocity_slope + out1 * (-force * 2.0 * dt)
	if v2.length() > absf(force):
		v2 = v2.normalized() * absf(force)
	velocity_slope = v2

	var surf := Vector3(out1.x, 0.0, out1.z)
	if surf.length() < 0.01:
		surf = -n
	else:
		surf = surf.normalized()
	var fwd := _forward()
	var flat := Vector3(fwd.x, 0.0, fwd.z).normalized()
	if magnet:
		# ApplySlopeSteeringMagnet 0x479550: tilt from the downhill side, horizontal Godot (x, 0, z).
		var surf3 := Vector3(out1.x, 0.0, out1.z)
		var vb := Vector3(fwd.x, 0.0, fwd.z)
		if surf3.length() < 0.01:
			surf3 = -n
		else:
			surf3 = surf3.normalized()
		if vb.length() > 0.0001:
			vb = vb.normalized()
		var align3 := surf3.dot(vb)
		if align3 >= 0.0:
			var a := rad_to_deg(asin(clampf(align3, -1.0, 1.0)))
			var side := vb.dot(downhill)
			auto_tilt = -(a * slope_sin) if side <= 0.0 else a * slope_sin
		else:
			auto_tilt = 0.0
		return
	var align := surf.dot(flat)
	var tilt := 0.0
	if align >= 0.0:
		if align > 0.707:
			align = (1.0 - align) * 2.5445292 * 0.707
		tilt = surf.dot(out1) * align
		tilt *= -2.0 if surf.cross(flat).y <= 0.0 else 2.0
	if m + 0.15 < 0.0:
		var t := (m + 0.15) * 1.1764705
		auto_tilt = t * t * tilt * 600.0
	else:
		auto_tilt = 0.0


func _apply_gravity(pos: Vector3, b: float, dt: float) -> Vector3:
	# swrRace_ApplyGravity 0x4774f0: magnet ground pulls along -up, else along world gravity.
	var down := -up if magnet else Vector3.DOWN
	var g := b - HOVER_RADIUS
	var hd := stats.hover_height - HOVER_RADIUS
	# Restored pre-clearance behaviour: visual engine bounds never feed back into physics.
	var roll := stats.intersect_radius * absf(global_transform.basis.x.normalized().y)
	if roll > 3.0:
		g -= roll - 3.0
	fall_timer = 0.0 if b <= 99999.0 else fall_timer + dt
	airborne = b > 30.0
	if g <= 12.0:
		fall_velocity += (1.0 - (12.0 - g) / (12.0 - hd)) * dt
		if g > hd and fall_velocity < 0.0:
			fall_velocity *= _decel(4.0, dt)
	elif speed_value < 0.0:
		fall_velocity += 2.0 * dt
	else:
		fall_velocity += dt
	var step := dt * GRAVITY_SCALE * fall_velocity * 30.0
	if pitch < 0.0 and speed_value >= 0.0 and step > 0.0:
		step *= 1.0 + 0.9 * pitch
	if step <= g:
		hit_bottom = false
	else:
		var impact := step
		var bounce := fall_velocity * 8.0
		step = g
		if fall_velocity > 0.0:
			fall_velocity *= -0.2
		if bounce > 4.0 and not hit_bottom:
			_hit("Botm", impact / dt * 0.5)
		hit_bottom = true
	return pos + down * step


func _wall_collision(delta: Vector3, dt: float) -> void:
	# swrRace_ApplyWallCollision 0x479920: impact split, collision velocity, steering kick, damage.
	var skin := _skin_pushback
	_skin_pushback = Vector3.ZERO
	var dl := delta.length()
	var f := 0.0
	if dl >= 0.1:
		f = maxf(0.0, 0.7 - up.dot(delta) / dl) / 0.7
	var h := delta - up * up.dot(delta)
	var l := h.length()
	if l < 0.01:
		return
	var n := h / l
	var fwd := _forward()
	var fwd_dot := n.dot(fwd)
	var n3 := delta / dl if dl > 1e-6 else n
	var fwd_dot_3d := n3.dot(fwd)
	var grav := -up if zon else Vector3.DOWN
	var side_vec := grav.cross(fwd)
	var side_dot := side_vec.normalized().dot(n) if side_vec.length_squared() > 1e-12 else 0.0
	var impact := minf(f, 1.0) * fwd_dot_3d * fwd_dot_3d if zon else f * fwd_dot * fwd_dot
	var head_on := (impact > 0.7 and fwd_dot_3d < -0.5) if zon else (impact > 0.7)
	if head_on:
		throttle_settled = false
		# 0x479b19: only arm the 0.1 s cooldown when RESPAWN/DEAD/RESPAWN_PENDING
		# (flags0 0x7000) are clear.
		if not (invincible or dead or respawn_pending):
			wall_hit_cooldown = 0.1
	velocity_collision += n * impact * speed_value * 1.5

	# 0x479b72: magnet surfaces skip the steering kick entirely.
	var tm := 0.0
	if not magnet and fwd_dot < 0.0:
		if side_dot < 0.0:
			tm = minf((side_dot + fwd_dot + 1.0) * 2.5, 0.0)
		else:
			tm = maxf((side_dot - fwd_dot - 1.0) * 2.5, 0.0)
		tm *= f * -150.0
	turn_modifier = tm

	if impact > 0.0 and speed_value > 100.0 and (not zon or (impact > 0.35 and fwd_dot_3d < -0.5)):
		accel_thrust *= _decel(50.0, dt)
		if impact > 0.05:
			speed_cut = true
		# side_dot is the push away from the wall: a wall on the left pushes right (> 0).
		var kind: String
		if head_on:
			kind = "KPow"
		elif absf(fwd_dot) > absf(side_dot):
			kind = "RtFt" if side_dot < 0.0 else "LtFt"
		else:
			kind = "RtSd" if side_dot < 0.0 else "LtSd"
		if head_on:
			_wall_scrape_dmg_cd = 0.08
			_hit(kind, l / dt)
		elif _wall_scrape_dmg_cd <= 0.0:
			var adj_delta := delta - skin
			var real_l := (adj_delta - up * up.dot(adj_delta)).length()
			if skin == Vector3.ZERO or real_l > 0.05:
				_wall_scrape_dmg_cd = 0.12
				var eff_l := minf(real_l, l) if skin != Vector3.ZERO else l
				_hit(kind, (eff_l / dt) * 0.55)


func _collidable() -> bool:
	return not (invincible or dead or finished)


## swrRace_ResolvePodCollision (47b0c0), in the ground plane (x/z here, x/y there). The nearest
## pod within 50: if the two paths come within 10 of each other this frame, both go to the
## mass-weighted centre, 5 to either side. The push becomes a 'VhLt' hit, a possible crash
## (DeathSpeed) and half of it carries on as velocity_collision_op.
func _pod_collision(old: Vector3, pos: Vector3, dt: float) -> Vector3:
	if not _collidable():
		return pos
	var b: Pod = null
	var best := 2500.0
	for o in get_tree().get_nodes_in_group("pods"):
		if o == self:
			continue
		var d: float = (o.global_position / UNIT - pos).length_squared()
		if d < best:
			best = d
			b = o
	if b == null or not b._collidable():
		return pos
	var b_pos := b.global_position / UNIT
	var a0 := Vector2(old.x, old.z)
	var da := Vector2(pos.x, pos.z) - a0
	var b0 := Vector2(b.position_prev.x, b.position_prev.z)
	var db := Vector2(b_pos.x, b_pos.z) - b0
	# swrRace_ClosestApproach2D
	var w := da - db
	var ww := w.length_squared()
	if ww < 0.001:
		return pos
	var t := clampf(-(a0 - b0).dot(w) / ww, 0.0, 1.0)
	var pa := a0 + da * t
	var pb := b0 + db * t
	if (pa - pb).length_squared() >= 100.0 or t < 0.01:
		return pos
	var ma := stats.bump_mass
	var mb: float = b.stats.bump_mass
	var centre := (pa + pb) * 0.5 + (da * ma + db * mb) * ((1.0 - t) / (ma + mb))
	var n := ((a0 + da * (t - 0.05)) - (b0 + db * (t - 0.05))).normalized()
	var push_a := centre + n * 5.0 - Vector2(pos.x, pos.z)
	var push_b := centre - n * 5.0 - Vector2(b_pos.x, b_pos.z)
	var max_speed := maxf(speed_value, b.speed_value)
	pos += Vector3(push_a.x, 0.0, push_a.y)
	b.global_position += Vector3(push_b.x, 0.0, push_b.y) * UNIT
	var loss_a := push_a.length() / dt
	var loss_b := push_b.length() / dt
	# swrRace_HandleWallScrapeHit 0x479d40: sparks 6 units towards the other pod (bumpDirection)
	var nb := Vector3(n.x, 0.0, n.y)
	if ram_age > 1.5 or loss_a >= last_ram_strength or last_ram_by == null or last_ram_by.get_ref() != b:
		last_ram_strength = loss_a
	if b.ram_age > 1.5 or loss_b >= b.last_ram_strength or b.last_ram_by == null or b.last_ram_by.get_ref() != self:
		b.last_ram_strength = loss_b
	last_ram_by = weakref(b)
	b.last_ram_by = weakref(self)
	_queue_scrape(1, {s = 0.2, len = 0.0, pos = pos - nb * 6.0, dir = nb})
	b._queue_scrape(1, {s = 0.2, len = 0.0, pos = b.global_position / UNIT + nb * 6.0, dir = -nb})
	_hit("VhLt", loss_a)
	_death_speed(loss_a, max_speed, "pod")
	b._hit("VhLt", loss_b)
	b._death_speed(loss_b, max_speed, "pod")
	velocity_collision_op += Vector3(push_a.x, 0.0, push_a.y) * 0.5
	b.velocity_collision_op += Vector3(push_b.x, 0.0, push_b.y) * 0.5
	return pos


func _queue_scrape(side: int, spray: Dictionary) -> void:
	scrape_spray[side] = spray
	if float(spray.get("s", 0.0)) > 0.0:
		scrape_audio_pending = true


# 'Hitt' event (swrObjTest_F4): spreads the damage over fixed engine parts.
func _hit(kind: String, magnitude: float) -> void:
	var amount := magnitude * 0.0005
	if was_boosting:
		amount *= 4.0   # boosting above max speed: hits count four times
	vibration = 1.0
	# swrObjTest_F4: 0x37 only plays for Botm (0x474fa7), KPow (0x4751a0), and T201
	# (0x475318); side/glancing wall scrapes and pod bumps (0x47537d..0x4756e7) use 0x3c via EngineAudio._scrapes.
	if kind in ["Botm", "KPow", "T201"]:
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam and global_position.distance_to(cam.global_position) < 500.0 * UNIT:
			var hit_vol := minf(speed_value * 0.002 + 0.75, 1.0)
			Sfx.play_spatial_range(0x37, 6, global_position, randf() * 0.3 + 0.1, hit_vol, 10.0, 200.0)
	# swrObjTest_F4: a 15% hit-sound chance, with [1, 6, 5, 6, 5] for pod-to-pod hits.
	if pilot >= 0 and randf() < 0.15:
		Sfx.voice_random(1, GameState.base_pilot(pilot),
				[1, 6, 5, 6, 5] if kind == "VhLt" else [5, 6, 5, 6, 7],
				global_position if ai or get_meta("remote_audio", false) else null)
	if kind == "Botm":
		var k := clampi(int(amount), 1, 6)
		for j in k:
			_take_damage(randi() % 6, amount / k)
		return
	if kind == "T201":   # track trigger (0x47cb60): three random parts
		for j in 3:
			_take_damage(randi() % 6, amount / 3.0)
		return
	var parts: Array[int] = []
	match kind:
		"VhLt":   # pod-pod: four random parts
			parts = [randi() % 6, randi() % 6, randi() % 6, randi() % 6]
			vehicle_bump_timer = randf() * 6.0 + 2.0
			ram_age = 0.0
		"KPow":   # head-on
			parts = [3]
			if randf() < 0.5: parts.append(0)
			if randf() < 0.25: parts.append(4)
			if randf() < 0.25: parts.append(1)
		"RtFt":
			parts = [3]
			if randf() < 0.5: parts.append(0)
			if randf() < 0.25: parts.append(4)
		"LtFt":
			parts = [0]
			if randf() < 0.5: parts.append(3)
			if randf() < 0.25: parts.append(1)
		"RtSd":
			parts = [3]
			if randf() < 0.5: parts.append(4)
			if randf() < 0.25: parts.append(5)
		"LtSd":
			parts = [0]
			if randf() < 0.5: parts.append(1)
			if randf() < 0.25: parts.append(2)
	for p in parts:
		_take_damage(p, amount / parts.size())


## ApplyEngineDamage (0x46aa30) plays category 1, line 12 once while the player's engines burn.
func _update_fire_audio() -> void:
	var burning := false
	for s in status:
		if s & 8:
			burning = true
			break
	if burning and not _fire_audio_active and controller is PodController.Player and pilot >= 0:
		Sfx.voice(1, GameState.base_pilot(pilot), 12,
				global_position if get_meta("remote_audio", false) else null)
	_fire_audio_active = burning


func _set_pose(pos: Vector3, dt: float) -> void:
	# swrRace_UpdateTurn2 0x477c30 / Zero-G 0x47a610: direct 3D basis in Zero-G, else rebuild from yaw/nose/up.
	if zon or zoff:
		_vis_up = _basis_3d.y
		global_transform = Transform3D(_basis_3d, pos * UNIT)
		return
	_vis_up = _vis_up.lerp(up, 1.0 - exp(-14.0 * dt)).normalized()
	var fwd := _forward()
	var right := fwd.cross(_vis_up)
	if right.length_squared() < 1e-6:
		right = fwd.cross(Vector3.UP)
	right = right.normalized()
	_basis_3d = Basis(right, right.cross(fwd), -fwd)
	global_transform = Transform3D(_basis_3d, pos * UNIT)


# swrRace_ResetToSpline.
func _reset_motion() -> void:
	accel_thrust = 0.0
	boost_value = 0.0
	surface_immunity = false
	speed_multiplier = 1.0
	score_flag = false
	velocity_dir = Vector3.ZERO
	velocity_slope = Vector3.ZERO
	velocity_collision = Vector3.ZERO
	velocity_collision_op = Vector3.ZERO
	wall_pushback = Vector3.ZERO
	_skin_pushback = Vector3.ZERO
	_frame_skin_push = Vector3.ZERO
	_prev_speed_3d = false
	_wall_scrape_dmg_cd = 0.0
	_zoff_elapsed = 0.0
	gravity_tube_angle = 0.0
	tube_look_ahead = 0.5
	pitch_rate = 0.0
	pitch_rate_target = 0.0
	fall_velocity = 0.0
	fall_timer = 0.0
	turn_rate = 0.0
	turn_rate_target = 0.0
	turn_modifier = 0.0
	auto_tilt = 0.0
	speed_value = 0.0
	throttle = 0.0
	wall_hit_cooldown = 0.0
	throttle_settled = false
	braking = false
	boosting = false
	boost_state = 0
	speed_cut = false
	heat = 100.0


## Respawn key (debug 'Snap' in the original): asks for a respawn right away.
func request_respawn() -> void:
	if not dead:
		respawn_pending = true


# swrRace_DeathSpeed: losing more than 140 in one frame from over 325 is a crash.
# Still fast (>= 200): an engine blows and the pod coasts on, boosting, otherwise straight to respawn.
func _death_speed(drop: float, prev_speed: float, cause := "wall") -> void:
	if invincible or dead or respawn_pending or finished:
		return
	if surface_immunity:
		surface_immunity = false          # swrRace_DeathSpeed 0x47b000 consumes it once
		return
	if drop > 140.0 and prev_speed > 325.0:
		if speed_value >= 200.0:
			_explode(1 if turn_modifier < 0.0 else 2, cause)
			throttle = 5.0                 # swrRace_DeathSpeed 0x47b000
			boosting = true
		else:
			respawn_pending = true
			death_cause = cause


# swrRace_Explode: side 1 = left engine, 2 = right engine.
## Crash-hit trigger (HandleCrashHitTrigger 0x47cb60): brakes the thrust, damages if magnitude > 0.
func trigger_hit(decel: float, magnitude: float) -> void:
	accel_thrust *= _decel(decel, _tag_dt)
	_hit("T201", magnitude)


## Trigger 104 (Executioner energy pillar): swrRace_Explode 0x4741de skips AI pods
## (requires local player flags0 & 0x20 or remote flags1 & 0x04000000).
func trigger_explode() -> void:
	if ai:
		return
	_explode(1 if randf() < 0.5 else 2, "trigger")


## Trigger 203's flame at a world spot; this pod's model draws it like its crash flames.
func spawn_flame(at: Vector3, life: float, s: float) -> void:
	_model._spawn_crash(at, life, s)


func _explode(side: int, cause: String) -> void:
	if exploding or invincible or dead or respawn_pending:
		return
	death_cause = cause
	boosting = false
	boost_state = 0
	exploding = true
	explode_timer = randf() + 2.0
	exploded_side = side
	exploded.emit()


# RESPAWN handler + swrRace_HandleDeathExplosion: the pod is put back on the racing line
# where it is, frozen for the death camera, then 3 s invincible. Computer racers: PlaceOnTrack.
func _respawn() -> void:
	respawn_pending = false
	exploding = false
	exploded_side = 0
	if dead:
		return
	crash_position = global_position
	dead = true
	if no_respawn:
		out = true
		dead_timer = INF                     # the camera keeps looking at the wreck
		invinc_timer = 0.0                   # the light sawtooth stays on black
		remove_from_group("pods")            # no collisions, no target for the others
		crashed.emit()
		return
	crashed.emit()
	# swrRace_HandleRespawnFlag 0x46d100: a local player's pilot says line 0xe on respawn
	# (five identical candidates) at the pre-teleport position.
	if not ai and not GameState.online and pilot >= 0:
		Sfx.voice_random(1, GameState.base_pilot(pilot), [0xe, 0xe, 0xe, 0xe, 0xe], crash_position)
	dead_timer = DEAD_TIME
	invinc_timer = 10.0
	if ai and cursor:
		# swrRace_PlaceOnTrack 0x4746b0: straight onto the line just ahead, no spot search, no
		# camera. 0x47b948: dead until the timer runs out (5 s, the favourite 1 s), then 3 s safe.
		dead_timer = 1.0 if pacer else 5.0
		invinc_timer = dead_timer
		cursor.t += 0.005
		_reset_to_spline(0.0)
	elif cursor:
		_find_respawn_spot()
		_reset_to_spline(0.0)
	else:
		place_at(track.offset_of(global_position))
	reset_physics_interpolation()            # teleport, no interpolated flight to the spot
	# Fires go out and every part is set back to at most 10 %.
	for i in 6:
		health[i] = minf(health[i], 0.1)
		status[i] &= ~0x18


## Test start on an original track: on the spline at node n.
func place_at_node(n: int) -> void:
	zon = false
	zoff = false
	place_at(0.0)
	cursor.seek(n)
	cursor.t = 0.0
	cursor.bf = 0
	_reset_to_spline(0.0)
	lap_comp = cursor.lap_progress()
	lap_comp_max = lap_comp


func place_at(offset: float) -> void:
	_place(track.frame_at(offset))


## swrObjJdge_GetSpawnTransform (465840) / SetupStartingGrid 0x465d50: rows of 4 and 3
## alternating, the first 100 behind the start line, 30 between rows, 20 between pods; the
## last row is centered on the pods it holds.
func place_at_grid(slot: int, count: int) -> void:
	var size := 4
	var row := 0
	var over := size - count             # filled past the field's size
	while slot >= size:
		slot -= size
		row += 1
		size = 7 - size
		over += size
	if over > 0:
		size -= over
	var t := track.frame_at(0.0)
	_grid_back = 100.0 + 30.0 * row
	_grid_lat = 20.0 * slot - 10.0 * (size - 1)
	t.origin += (t.basis.z * _grid_back + t.basis.x * _grid_lat) * UNIT
	_place(t)
	# The grid lies behind the line: the cursor starts on node 0, so the first pass isn't a lap.
	if cursor:
		cursor.seek(0)
		cursor.t = 0.0
		cursor.bf = 0
		lap_comp = cursor.lap_progress()
		lap_comp_max = lap_comp


func _place(t: Transform3D) -> void:
	zon = false
	zoff = false
	var fwd := -t.basis.z
	yaw = rad_to_deg(atan2(-fwd.x, -fwd.z))
	up = t.basis.y
	_vis_up = up
	nose = rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0)))
	_reset_motion()
	_basis_3d = t.basis.orthonormalized()
	_set_pose(t.origin / UNIT + up * stats.hover_height, 1.0)
	position_prev = global_position / UNIT
	if track.original and cursor == null:
		cursor = SplineCursor.new(track)
		cursor.advance(position_prev, position_prev, 1.0 / FRAME_RATE)
		lap_comp = cursor.lap_progress()
		lap_comp_max = lap_comp
