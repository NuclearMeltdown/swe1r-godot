class_name PodController
extends RefCounted
## Base for whatever drives a pod. Player and AI override read().


func read(_pod: Pod) -> PodInput:
	return PodInput.new()


class Player extends PodController:
	func read(_pod: Pod) -> PodInput:
		var i := PodInput.new()
		i.throttle = Input.get_action_strength("throttle")
		i.analog_throttle = Controls.throttle_axis_active()
		i.brake = Input.get_action_strength("brake")
		i.steer = Input.get_axis("steer_left", "steer_right")
		i.boost = Input.is_action_pressed("boost")
		i.repair = Input.is_action_pressed("repair")
		i.taunt = Input.is_action_just_pressed("taunt")
		i.slide = Input.is_action_pressed("slide")
		i.nose_down = Input.is_action_pressed("nose_down")
		var roll_ax := Input.get_axis("roll_left", "roll_right")
		i.roll = 1 if roll_ax > 0.35 else (-1 if roll_ax < -0.35 else 0)
		# Keyboard/pad control types take the stick's Y axis unscaled; pulling back to -1
		# cuts the fall step to 10 % (glide).
		i.pitch = Input.get_action_strength("nose_down") - Input.get_action_strength("nose_up")
		return i


## Follows the track's center line. Seed for the racing AI.
class Autopilot extends PodController:
	var look_ahead := 70.0
	var look_scale := 1.0                # trained multiplier on the pure-pursuit lookahead distance
	var yaw_damp := 0.34                 # trained turn-rate prediction in the steering law
	var slip_comp := 0.55                # share of the velocity slip angle compensated in steering
	var slip_clamp := 0.45               # max slip angle compensation (rad)
	var slip_guard := 1.0                # 1: keep corrected error on the target side when high grip
	var branch := 0                      # original tracks: which link to take at forks
	var lateral := 0.0                   # units right of the center line to aim at
	var _own: SplineCursor               # follows the pod along the chosen branch
	var _last_local := Vector3.ZERO
	var _plan_left := PackedFloat32Array()   # planned corridor half-widths (Racer profile)
	var _plan_right := PackedFloat32Array()

	func read(pod: Pod) -> PodInput:
		return _steer_read(pod)

	func _steer_read(pod: Pod, cached_pts: PackedVector3Array = PackedVector3Array(), pts_offset: float = 0.0) -> PodInput:
		var i := PodInput.new()
		var target: Vector3
		var far: Vector3                 # further down the track: how sharp the line turns ahead
		var line: Transform3D            # racing line here, basis.y up
		var gf_raw := clampf(pod.stats.traction * pod.surface_grip_factor * clampf(pod.slide2, 0.35, 1.0), 0.01, 1.0)
		# Low-grip surfaces (skid/ice): the velocity direction follows the nose only at the
		# traction filter rate, so pure-pursuit on the nose understeers. Blend to a
		# velocity-heading controller that points the nose slip angle into the bend.
		var low_w := clampf((0.26 - gf_raw) / 0.10, 0.0, 1.0)
		var trac := clampf(gf_raw, 0.2, 1.0)
		var look_t := lerpf(0.46, 0.34, trac) + low_w * 0.85
		var min_ahead := 11.0 if pod.speed_value < 120.0 else 18.0
		var ahead := clampf(pod.speed_value * Pod.UNIT * look_t * look_scale, min_ahead, maxf(look_ahead, 85.0) * look_scale * (1.0 + low_w * 1.3))
		if pod.cursor:
			var p := pod.global_position / Pod.UNIT
			if _own == null or _own.point().distance_to(p) > 400.0:
				_own = pod.cursor.copy()
				_own.sel = branch
			_own.advance(p, pod.position_prev, 1.0 / Pod.FRAME_RATE)
			var m := _own.matrix()
			line = Transform3D(Basis(m.basis.x, m.basis.z, -m.basis.y), m.origin * Pod.UNIT)
			if cached_pts.size() >= 2:
				var step_m := Racer.STEP * Pod.UNIT
				var max_i := float(cached_pts.size() - 1)
				# Never aim across the inside of a sharp bend: stop the carrot where the line
				# starts turning hard so pure pursuit follows the corner instead of cutting it.
				var idx0 := mini(int(pts_offset), cached_pts.size() - 2)
				var cap_f := max_i
				var d_prev := cached_pts[idx0 + 1] - cached_pts[idx0]
				d_prev.y = 0.0
				if d_prev.length_squared() > 1e-4:
					var dir_prev := d_prev.normalized()
					var bend := 0.0
					var plan_n := _plan_left.size() == cached_pts.size()
					var idx0_narrow := plan_n and idx0 < _plan_left.size() \
							and (_plan_left[idx0] < 30.0 or _plan_right[idx0] < 30.0)
					var end_i := mini(cached_pts.size() - 2, int(pts_offset + ahead / step_m) + 2)
					for ii in range(idx0 + 1, end_i + 1):
						var d_cur := cached_pts[ii + 1] - cached_pts[ii]
						d_cur.y = 0.0
						var narrow_ahead := low_w > 0.25 and plan_n and not idx0_narrow and ii < _plan_left.size() \
								and (_plan_left[ii] < 30.0 or _plan_right[ii] < 30.0)
						if narrow_ahead:
							cap_f = float(ii) - 0.5
							break
						if d_cur.length_squared() > 1e-4:
							var dir_cur := d_cur.normalized()
							bend += absf(dir_prev.angle_to(dir_cur))
							if bend > 0.6:
								cap_f = float(ii) - 0.5
								break
							dir_prev = dir_cur
				var ft := clampf(minf(pts_offset + ahead / step_m, maxf(cap_f, pts_offset + 0.35)), 0.25, max_i)
				var ff := clampf(pts_offset + (ahead * 2.6) / step_m, ft, max_i)
				var it0 := mini(int(ft), cached_pts.size() - 2)
				var if0 := mini(int(ff), cached_pts.size() - 2)
				target = cached_pts[it0].lerp(cached_pts[it0 + 1], ft - float(it0)) * Pod.UNIT
				far = cached_pts[if0].lerp(cached_pts[if0 + 1], ff - float(if0)) * Pod.UNIT
				if lateral != 0.0:
					var vt := cached_pts[it0 + 1] - cached_pts[it0]
					vt.y = 0.0
					var rt := vt.normalized().cross(Vector3.UP) if vt.length_squared() > 1e-4 else m.basis.x
					var vf := cached_pts[if0 + 1] - cached_pts[if0]
					vf.y = 0.0
					var rf := vf.normalized().cross(Vector3.UP) if vf.length_squared() > 1e-4 else rt
					target += rt * lateral * Pod.UNIT
					far += rf * lateral * Pod.UNIT
			else:
				var c := _own.copy()
				for k in 800:
					c.t += 0.05
					c.normalize()
					var d := c.point().distance_to(p) * Pod.UNIT
					if target == Vector3.ZERO and d >= ahead:
						target = c.point() * Pod.UNIT
					if c.at_end or d >= ahead * 2.6:
						break
				far = c.point() * Pod.UNIT
				if target == Vector3.ZERO:
					target = far
				if lateral != 0.0:
					target += m.basis.x * lateral * Pod.UNIT
					far += m.basis.x * lateral * Pod.UNIT
		else:
			var here := pod.track.offset_of(pod.global_position)
			target = pod.track.frame_at(here + ahead).origin
			far = pod.track.frame_at(here + ahead * 2.6).origin
			line = pod.track.frame_at(here)
		# Steer the direction of travel onto the target with yaw-rate damping so slidey pods never oscillate.
		var local := pod.to_local(target)
		_last_local = local
		var err := atan2(local.x, -local.z)
		var slip := 0.0
		if pod.velocity_dir.length_squared() > 1.0:
			var vel_local := pod.global_transform.basis.inverse() * pod.velocity_dir
			if Vector2(vel_local.x, vel_local.z).length() > 1.0:
				slip = atan2(vel_local.x, -vel_local.z)
		else:
			var moved := pod.global_transform.basis.inverse() * (pod.global_position / Pod.UNIT - pod.position_prev)
			if Vector2(moved.x, moved.z).length() > 0.5:
				slip = atan2(moved.x, -moved.z)
		var aim_err := err - clampf(slip * slip_comp, -slip_clamp, slip_clamp)
		if absf(err) > 0.12 and aim_err * err <= 0.0 \
				and (pod.surface_grip_factor > 0.75 or slip_guard <= 0.0):
			aim_err = err * 0.35
		var cur_rate_right := -pod.turn_rate
		var rate_lag := clampf(pod.stats.max_turn_rate / maxf(pod.stats.turn_response, 80.0), 0.14, 0.48)
		var damp_fade := clampf(1.0 - maxf(absf(aim_err) - 0.50, 0.0) * 1.4, 0.25, 1.0)
		var pred_err := aim_err - deg_to_rad(cur_rate_right) * (yaw_damp * rate_lag * damp_fade)
		if absf(aim_err) > 0.15 and pred_err * aim_err < 0.0:
			pred_err = 0.0
		# Pure pursuit with damped turn-rate inversion of the pod's squared steering curve.
		var dist := maxf(local.length(), 6.0)
		var gain := 0.92 if absf(aim_err) < 0.45 else 1.08
		var rate := rad_to_deg(2.0 * maxf(pod.speed_value * Pod.UNIT, 10.0) * sin(pred_err) / dist) * gain
		var frac := clampf(rate / maxf(pod.stats.max_turn_rate * 0.8, 1.0), -1.56, 1.56)
		var steer_cmd := signf(frac) * minf(sqrt(absf(frac)) / 1.25, 1.0)
		if low_w > 0.001:
			var keep_pf := pow((1.0 - gf_raw * gf_raw) * 0.996666, 1.0)
			var c_vel := maxf((1.0 - keep_pf) * Pod.FRAME_RATE, 0.05)
			var v_w := maxf(pod.speed_value * Pod.UNIT, 10.0)
			var err_v := clampf(err - slip, -1.2, 1.2)
			var kv := 2.0 * v_w / maxf(dist, 12.0)
			var om_max := c_vel * 0.86
			var omega_v := clampf(kv * sin(err_v), -om_max, om_max)
			var slip_des := asin(clampf(-omega_v / c_vel, -0.86, 0.86))
			var rn_rad := omega_v + 3.0 * clampf(slip - slip_des, -0.6, 0.6) - deg_to_rad(cur_rate_right) * 0.18
			var rn_deg := clampf(rad_to_deg(rn_rad), -pod.stats.max_turn_rate, pod.stats.max_turn_rate)
			var f_low := clampf(rn_deg / maxf(pod.stats.max_turn_rate * 0.8, 1.0), -1.56, 1.56)
			var steer_low := signf(f_low) * minf(sqrt(absf(f_low)) / 1.25, 1.0)
			steer_cmd = lerpf(steer_cmd, steer_low, low_w)
		i.steer = steer_cmd
		i.throttle = 1.0
		# Ease off before sharp turns.
		var a := (target - pod.global_position)
		var b := (far - target)
		a.y = 0.0
		b.y = 0.0
		var turn := a.angle_to(b) if a.length() > 1.0 and b.length() > 1.0 else 0.0
		if turn > 0.6 and pod.speed_value > 450.0:
			i.throttle = 0.0
			i.brake = 1.0 if turn > 1.0 else 0.0
		i.nose_down = pod.heat > 35.0 and absf(i.steer) < 0.3
		i.boost = i.nose_down and pod.boost_charge >= 1.0
		i.repair = pod.damage_left > 0.6 or pod.damage_right > 0.6
		# swrRace_UpdateAIGlidePitch: below the racing line and high up -> nose up, glide;
		# in Oovo IV Zero-G tunnels, steer vertical 3D pitch toward the tube spline ahead.
		if pod.zon or pod.zoff:
			i.steer *= 0.45
			i.brake = 0.0
			i.throttle = 1.0
			i.nose_down = false
			i.boost = false
			if pod.zon:
				var p_err := atan2(local.y, maxf(-local.z, 1.0))
				i.pitch = clampf(-p_err * 1.4, -1.0, 1.0)
		elif (pod.global_position - line.origin).dot(line.basis.y) < 0.0 and (pod.airborne or pod.ground_dist > 400.0):
			i.pitch = -1.0
			i.nose_down = false
			i.boost = false
		return i


## Own racing AI (docs/ki.md): the player's inputs and physics, the skill only in how it drives.
## Plans speed from the line's curvature ahead, uses Star Wars lore-based pilot traits,
## dynamic shortcut selection, player-like start boosts, aero/boost management, fire/damage repair
## and self-preserving ramming duels.
class Racer extends Autopilot:
	const STEP := 8.0                    # sample spacing along the line, units
	# The graph is static during a race. Share its fine arc-length polylines and fork analysis
	# across all racers, instead of recomputing them every physics tick.
	static var _sample_track: WeakRef
	static var _sample_segments: Dictionary = {}
	static var _fork_track: WeakRef
	static var _fork_info: Dictionary = {}
	static var _fork_surface_scanned := false
	static var _gap_track: WeakRef
	static var _gap_cache: Dictionary = {}
	const PROF_STEP := 32.0              # static corridor scan spacing along each spline segment, units
	static var _profile_track: WeakRef
	static var _profile_mirrored := false
	static var _seg_profiles: Dictionary = {}   # Vector3i(n0, n1, mask) -> [dists, left_c, right_c, cliff, gap, grip, trac]
	static var _seg_8u: Dictionary = {}         # Vector2i(n0, n1) -> [pts_8, sd_8, seg_len]
	static var _seg_prof_8u: Dictionary = {}    # Vector3i(n0, n1, mask) -> [l8, r8, cl8, g8, gr8, tr8, has_gap]
	const CURV_STRIDE := 1
	static var _pods_cache_frame := -1
	static var _pods_cache: Array = []
	static var _ray_q := PhysicsRayQueryParameters3D.new()
	static var _stagger := 0

	static func get_pods_cached(tree: SceneTree) -> Array:
		var pf := Engine.get_physics_frames()
		if pf != _pods_cache_frame:
			_pods_cache_frame = pf
			_pods_cache = tree.get_nodes_in_group("pods")
		return _pods_cache

	static func prewarm_track(track: Track) -> void:
		if track == null or not track.original or track.node_count <= 0 \
				or not track.is_inside_tree() or track.get_world_3d() == null:
			return
		var space := track.get_world_3d().direct_space_state
		var all_mask := track.collision_mask_for(-1)
		var space_live := false
		_ray_q.collision_mask = all_mask
		for pi in mini(track.node_count, 5):
			var pp := track.node_pos[pi]
			_ray_q.from = (pp + Vector3.UP * 12.0) * Pod.UNIT
			_ray_q.to = (pp - Vector3.UP * 220.0) * Pod.UNIT
			if not space.intersect_ray(_ray_q).is_empty():
				space_live = true
				break
		if not space_live:
			return
		_ensure_forks(track, space, all_mask)
		var base_toggles := 0xFFFFFF00
		var masks: Array[int] = [track.collision_mask_for(base_toggles)]
		if track._group_zones.size() > 1:
			var queue: Array[int] = [base_toggles]
			var seen_t := {base_toggles: true}
			var q_idx := 0
			var z_on := track.mesh_zone_on
			var z_off := track.mesh_zone_off
			while q_idx < queue.size() and masks.size() < 16 and seen_t.size() < 128:
				var cur_t := queue[q_idx]
				q_idx += 1
				for m_i in z_on.size():
					if z_on[m_i] == 0 and z_off[m_i] == 0:
						continue
					var t_m := (int(z_on[m_i]) | (cur_t & ~int(z_off[m_i]))) & 0xFFFFFF00
					if not seen_t.has(t_m):
						seen_t[t_m] = true
						queue.append(t_m)
						var cm := track.collision_mask_for(t_m)
						if not masks.has(cm):
							masks.append(cm)
							if masks.size() >= 16:
								break
		for n in track.node_count:
			var nc := track.next_count(n)
			for bi in nc:
				var nxt := track.next_of(n, bi)
				for m in masks:
					_segment_profile_8u(n, nxt, track, space, m)
	const DEFAULT_GRIP := 2.0
	static var grip := DEFAULT_GRIP      # corner speed over the turn-rate estimate (pods slide and cut)
	static var avoid := true             # test switch: rays and lateral offsets
	# Global driving-style knobs (trained offline against the 25-track audit suite).
	# No rubber-banding and no per-track values: every pilot uses the same physics-based model.
	static var TUNE := {
		grip_scale = 1.0,        # scales the track's cornering grip
		brake_wait = 0.0,        # fraction of driver reaction added before the brake check
		lift_scale = 1.0,        # scales driver reaction in the lift check
		sustained_grip = 1.18,   # yaw authority allowed on long sustained bends
		sustained_kappa = 0.0055,# curvature above which the sustained cap applies
		sustained_win = 12.0,    # half-window in samples (8 units each)
		width_base = 0.72,       # corner speed factor on narrow corridors
		width_hi = 1.08,         # corner speed factor on wide corridors
		cliff_grip = 1.0,        # yaw authority on cliff/bank edges
		hazard_speed = 240.0,    # max speed past an obstructed path
		low_grip_cap = 0.50,     # share of the traction path-convergence rate allowed on skid/ice
		look_scale = 0.84,        # pure-pursuit lookahead multiplier
		yaw_damp = 0.34,         # turn-rate prediction in the steering law
		slip_comp = 0.55,        # share of the velocity slip angle compensated in steering
		slip_clamp = 0.45,       # max slip angle compensation (rad)
		slip_guard = 1.0,        # 0..1: keep corrected error on the target side when high grip
		aggression_scale = 1.0,  # global multiplier on ram/contact appetite
		fast_margin = 0.0,       # top-tier corner-margin offset
		fast_reaction = 0.0,     # top-tier extra reaction time
		fast_aggr = 0.75,        # top-tier aggression multiplier
		fast_heat = 6.0,         # top-tier extra boost heat
		fast_look = 1.0,         # top-tier lookahead multiplier
		fast_space = 1.0,        # top-tier extra traffic spacing multiplier
		fast_sus = 0.85,         # top-tier yaw-cap margin on sustained bends
		fast_yaw = 1.0,          # top-tier yaw-authority multiplier on sustained bends
		fast_commit = 1.0,       # top-tier lateral commitment multiplier
		master_margin = 0.0,     # master-tier corner-margin offset
		master_reaction = 0.0,   # master-tier extra reaction time
		master_aggr = 0.35,      # master-tier aggression multiplier
		master_heat = 0.0,       # master-tier extra boost heat
		master_look = 0.88,      # master-tier lookahead multiplier
		master_space = 1.0,      # master-tier traffic spacing multiplier
		master_sus = 0.98,       # master-tier yaw-cap margin on sustained bends
		master_yaw = 1.0,        # master-tier yaw-authority multiplier on sustained bends
		master_commit = 1.0,     # master-tier lateral commitment multiplier
	}

	# Explicit tier driving-style profiles. The tier dictates discipline, boost/heat use,
	# lane safety and corner margins independently of the pilot's skill scalar.
	const TIER_ORDER := ["slow", "average", "fast", "master"]
	const TIER_BASE_SKILL := [0.15, 0.50, 0.72, 0.90]
	const TIER_STYLES := {
		"slow": {
			margin = 0.58, reaction = 0.30, aggr = 0.45, heat = 72.0, burst = 0.56,
			burst_nr = 0.42, fire_pad = 18.0, cruise = 0.80, aero_lim = 0.28, apex = 2.0,
			slide = false, carve_pitch = 0.0, space = 1.05, commit = 0.85, sus = 0.60, yaw = 1.00,
		},
		"average": {
			margin = 0.72, reaction = 0.16, aggr = 0.90, heat = 48.0, burst = 0.42,
			burst_nr = 0.34, fire_pad = 12.0, cruise = 0.92, aero_lim = 0.40, apex = 4.0,
			slide = false, carve_pitch = -0.50, space = 1.05, commit = 1.00, sus = 0.72, yaw = 1.00,
		},
		"fast": {
			margin = 0.85, reaction = 0.06, aggr = 0.85, heat = 28.0, burst = 0.30,
			burst_nr = 0.26, fire_pad = 6.0, cruise = 0.98, aero_lim = 0.56, apex = 6.5,
			slide = false, carve_pitch = -0.80, space = 1.08, commit = 1.18, sus = 0.84, yaw = 1.00,
		},
		"master": {
			margin = 0.98, reaction = 0.02, aggr = 0.60, heat = 2.5, burst = 0.12,
			burst_nr = 0.24, fire_pad = 1.5, cruise = 1.00, aero_lim = 0.74, apex = 11.0,
			slide = false, carve_pitch = -1.00, space = 1.05, commit = 1.35, sus = 0.98, yaw = 1.00,
		},
	}

	static func tier_name(idx: int) -> String:
		return TIER_ORDER[clampi(idx, 0, TIER_ORDER.size() - 1)]

	static func base_skill(tier: String) -> float:
		return float(TIER_BASE_SKILL[clampi(TIER_ORDER.find(tier), 0, TIER_BASE_SKILL.size() - 1)])

	static func tier_for_skill(s: float) -> String:
		if s < 0.33:
			return "slow"
		if s < 0.62:
			return "average"
		if s < 0.86:
			return "fast"
		return "master"

	static func apply_tune(text: String) -> void:
		for part in text.split(",", false):
			var kv := part.split("=", true, 1)
			if kv.size() == 2 and TUNE.has(kv[0]):
				TUNE[kv[0]] = kv[1].to_float()

	# Star Wars / Wookieepedia lore-based per-pilot traits (indices 0..22):
	# [skill_bias, aggression, caution, shortcut_pref]
	const PILOT_TRAITS := {
		0:  [0.12, 0.15, 0.65, 0.85],    # Anakin Skywalker: Force prodigy, clean & instinctive shortcut taker
		1:  [-0.04, 0.20, 0.72, 0.40],   # Teemto Pagalies: steady, cautious mid-field Veknoid racer
		2:  [0.15, 0.95, 0.55, 0.90],    # Sebulba: ruthless Dug champion, dirty rammer & track master
		3:  [0.02, 0.45, 0.25, 0.82],    # Ratts Tyerell: fearless Aleena daredevil, pushes hard in caves
		4:  [0.06, 0.88, 0.58, 0.85],    # Aldar Beedo: hired Glymphid assassin, calculating & aggressive
		5:  [0.08, 0.50, 0.60, 0.72],    # Mawhonic: fast Gran veteran & rival of Sebulba
		6:  [-0.02, 0.92, 0.28, 0.65],   # Ark "Bumpy" Roose: hot-headed Nuknog bruiser & saboteur
		7:  [0.00, 0.75, 0.32, 0.75],    # Wan Sandage: obsessive Sebulba rival, aggressive risk-taker
		8:  [0.04, 0.62, 0.35, 0.68],    # Mars Guo: loudmouthed Phuii speed demon, bold & brash
		9:  [0.03, 0.12, 0.88, 0.55],    # Ebe Endocott: calm, methodical Triffian defensive technician
		10: [0.05, 0.96, 0.48, 0.70],    # Dud Bolt: Sebulba's hired Vulptereen enforcer & rammer
		11: [0.14, 0.14, 0.85, 0.92],    # Gasgano: 6-armed Xexto elite, precision lines & shortcuts
		12: [-0.06, 0.10, 0.82, 0.38],   # Clegg Holdfast: Podracing Quarterly journalist, clean & defensive
		13: [0.05, 0.72, 0.52, 0.84],    # Elan Mak (Kam Nale): disguised Fluggrian hunter, sneaky routes
		14: [0.06, 0.18, 0.68, 0.96],    # Neva Kee: trailblazing Xamster explorer of secret shortcuts
		15: [-0.02, 0.30, 0.76, 0.62],   # Bozzie Baranta: patient mechanic-racer on tight technical lines
		16: [0.07, 0.42, 0.48, 0.60],    # Boles Roor: flamboyant Sneevel pop star & past champion
		17: [-0.03, 0.58, 0.42, 0.55],   # Ody Mandrell: brash, impatient young Er'Kit crowd-pleaser
		18: [-0.04, 0.65, 0.46, 0.88],   # Fud Sang: Oovo IV convict who memorized every shortcut
		19: [-0.14, 0.10, 0.78, 0.20],   # Ben Quadinaros: anxious, inexperienced Toong underdog
		20: [0.13, 0.16, 0.84, 0.88],    # Slide Paramita: elite Invitational Ciasi technical specialist
		21: [0.04, 0.35, 0.66, 0.78],    # Toy Dampner: agile Oovo IV Executioner fan favorite
		22: [0.11, 0.08, 0.86, 0.90],    # "Bullseye" Navior: honest precision ace in narrow Dart
		23: [0.06, 0.48, 0.50, 0.76],    # Jinn Reeso: elusive secret racer, fast & opportunistic
		24: [0.09, 0.22, 0.78, 0.86],    # Cy Yunga: veteran secret technician, clean & calculated
	}

	var pilot_id := -1                   # base pilot id (0..22), -1 generic
	var tier := "average"                # explicit driving-style tier: slow/average/fast/master
	var skill := 0.5                     # 0 careful .. 1 aggressive
	var margin := 0.0                    # share of the turn-rate limit it dares in corners
	var reaction := 0.0                  # s of full throttle it assumes before it brakes
	var boost_heat := 0.0                # boosts while heat (100 = cool) stays above this
	var repair_at := 0.0                 # repairs once a repairable part (> 0.5) exceeds this
	var aggression := 0.0                # chance per look to go for a pod alongside
	var caution := 0.6                   # 0 reckless .. 1 disciplined self-preservation
	var shortcut_pref := 0.55            # appetite & knowledge for shorter alternate branches
	var _style_cruise := 0.92
	var _style_burst := 0.42
	var _style_burst_nr := 0.34
	var _style_fire_pad := 10.0
	var _style_aero_lim := 0.50
	var _style_apex := 5.0
	var _style_slide := false
	var _style_carve := 0.0
	var _style_space := 1.0
	var _style_commit := 1.0
	var _style_sus := 0.80
	var _style_yaw := 1.0
	var branch_locked := false           # explicit --branch=N test override
	var _limit := 0.0                    # last planned corner limit, for tests
	var _dodge := PackedFloat32Array([0.0, 0.0])   # distance and bend of the step to the chosen offset
	var _frame := 0
	var _gap := INF                      # distance along the line to the next gap under it
	var _gap_len := 0.0                  # continuous length of that detected gap
	var _climb := INF                    # distance to a steep ascent that needs entry momentum
	var _hazard := INF                   # distance to the first face on the line itself
	var _fg_hazard := INF                # distance to a mid-slide Trigger 307 floodgate ahead
	var _fg_dist := INF                  # distance to next Trigger 307 floodgate fork ahead
	var _traffic_ahead := INF            # distance to closest slower pod directly in our current lane
	var _boxed_in := false               # true when closing >35 u/s on a pod <70 u ahead with no free dodge
	var _boxed_brake := false            # true when closing fast on a pod straight ahead without enough margin
	var _ram: Pod                        # pod it is trying to bump, while _ram_t runs
	var _ram_t := 0.0
	var _ram_roll := 0.0                 # s until it weighs up a bump again
	var _start_mode := 0                 # 1 timed start-boost, 0 normal GO launch, -1 anxious early press
	var _start_delay := 0.06             # s inside start_window before pressing throttle
	var _start_win_t := 0.0              # elapsed s since start_window opened
	var _start_held := false             # keeps throttle pressed from start_window through GO
	var _grid_lat_init := false          # initializes lateral once from the starting grid lane
	var _race_t := 0.0                   # elapsed s since launch (guards start-grid aggression)
	var _flame_taps := 0                 # queued double-tap taunt ticks for Sebulba AI flamejet
	var _flame_gap := 0                  # tick gap between taunt taps
	var _fork_choices: Dictionary = {}   # fork node -> chosen branch for current lap
	var _last_lap_comp := 0.0
	var _stuck_t := 0.0                  # continuous low-progress live timer for stuck recovery
	var _stuck_pos := Vector3.ZERO       # position sample for net displacement check
	var _stuck_sample_t := 0.0
	var _prog_t := 0.0                   # track-progress watchdog window
	var _prog_ref := 0.0                 # lap_comp at window start
	var _no_prog := 0.0                  # seconds without net track progress (traps/oscillation)
	var _offroad_t := 0.0                # seconds spent far below the racing line (fallen off track)
	var _unwedge_t := 0.0                # active reverse/turn-out timer when wedged against a wall
	var _unwedge_steer := 0.0            # steering direction during reverse recovery
	var _unwedge_cd := 0.0               # cooldown between reverse attempts so forward push gets a fair try
	var _fork_dist := INF                # distance to upcoming spline fork ahead
	var _fork_bias_lat := 0.0            # preferred entry lateral side when approaching chosen fork
	var _on_cliff := false               # centerline has floor ahead while flanks drop off
	var _corr_mid := 0.0                 # signed safe corridor midpoint for asymmetric wall-hugging splines
	var _plan_pts := PackedVector3Array()
	var _plan_n0 := PackedInt32Array()
	var _plan_n1 := PackedInt32Array()
	var _plan_sd := PackedFloat32Array()
	var _plan_cliff := PackedFloat32Array()
	var _plan_gap := PackedFloat32Array()
	var _plan_grip := PackedFloat32Array()   # target surface grip factor (skid) per plan sample
	var _plan_trac := PackedFloat32Array()   # target surface speed factor per plan sample
	var _prof_gap := INF                 # nearest pre-scanned drop > 40 u along the planned horizon
	var _prof_gap_len := 0.0             # length of that drop section along the line (short = jump, long = bridge/tube)
	var _prof_gap_drop := 0.0            # vertical drop (units) across that gap section
	var _plan_age := 0
	var _plan_start_err := 0.0
	var _sus_run := PackedInt32Array()
	var _curv_dist := PackedFloat32Array()
	var _curv_lim := PackedFloat32Array()
	var _kap := PackedFloat32Array()
	var _kap_wide := PackedFloat32Array()
	var _ang_arr := PackedFloat32Array()
	var _grip_arr := PackedFloat32Array()
	var _gap_near := PackedByteArray()
	var _cand_order := PackedFloat32Array()
	var _ck_floor: Array[bool] = []
	var _plan_brake := false
	var _plan_brake_hold := 0
	var _plan_lift := false
	var _plan_corner_before_gap := false
	var _plan_can_fire_ok := false
	var _plan_keep_boost_ok := false
	var _zg_yield := false
	var _zg_brake := false
	var _reflex_hit := false
	var _reflex_brake := false
	var _reflex_steer_delta := 0.0
	static var rams := 0                 # bumps started, for tests
	const OFFSETS := [0.0, -6.0, 6.0, -12.0, 12.0, -18.0, 18.0, -24.0, 24.0, -30.0, 30.0]
	const GRID_OFFSETS := [0.0, -10.0, 10.0, -20.0, 20.0, -30.0, 30.0]
	const HAZARD_SPEED := 240.0          # past faces on the line: safely under the 325 crash threshold
	const CLEAR := 4.5                   # minimum half-width kept free beside an offset, units
	const TOP := 2.0                     # height of the upper path ray over the pod's middle

	static func traits_for(pilot: int) -> Array:
		if pilot < 0:
			return [0.0, 0.35, 0.60, 0.55]
		if PILOT_TRAITS.has(pilot):
			return PILOT_TRAITS[pilot]
		return PILOT_TRAITS.get(GameState.base_pilot(pilot), [0.0, 0.35, 0.60, 0.55])

	func _init(s: float = 0.5, pilot: int = -1, favorite: bool = false, tier_style: String = "") -> void:
		tier = tier_style if TIER_STYLES.has(tier_style) else tier_for_skill(s)
		var st: Dictionary = TIER_STYLES[tier]
		pilot_id = pilot if PILOT_TRAITS.has(pilot) else (GameState.base_pilot(pilot) if pilot >= 0 else -1)
		# Home favorites get a stronger edge in the faster tiers, where the field is tighter.
		var fav_bonus := 0.14 + maxf(s - 0.55, 0.0) * 0.20
		if pilot_id >= 0:
			var tr := traits_for(pilot_id)
			skill = clampf(s + float(tr[0]) + (fav_bonus if favorite else 0.0), 0.0, 1.0)
			aggression = clampf(float(tr[1]) * lerpf(0.78, 1.0, skill), 0.05, 0.95)
			caution = clampf(float(tr[2]), 0.15, 0.95)
			var base_short := maxf(float(tr[3]) + 0.18, 0.90) if favorite else float(tr[3])
			shortcut_pref = clampf(base_short, 0.10, 0.98)
		else:
			skill = clampf(s + (fav_bonus if favorite else 0.0), 0.0, 1.0)
			aggression = lerpf(0.16, 0.55, skill)
			caution = lerpf(0.75, 0.45, skill)
			shortcut_pref = lerpf(0.25, 0.85, skill)
		# Explicit tier style (decoupled from skill), then global tuner offsets for fast/master.
		aggression = clampf(aggression * float(st.aggr) * float(TUNE.aggression_scale), 0.05, 0.95)
		margin = float(st.margin)
		reaction = float(st.reaction)
		boost_heat = float(st.heat)
		_style_cruise = float(st.cruise)
		_style_burst = float(st.burst)
		_style_burst_nr = float(st.burst_nr)
		_style_fire_pad = float(st.fire_pad)
		_style_aero_lim = float(st.aero_lim)
		_style_apex = float(st.apex)
		_style_slide = bool(st.slide)
		_style_carve = float(st.carve_pitch)
		_style_space = float(st.space)
		_style_commit = float(st.commit)
		_style_sus = float(st.sus)
		_style_yaw = float(st.yaw)
		if tier == "fast":
			margin += float(TUNE.fast_margin)
			reaction += float(TUNE.fast_reaction)
			aggression = clampf(aggression * float(TUNE.fast_aggr), 0.05, 0.95)
			boost_heat += float(TUNE.fast_heat)
			look_scale = float(TUNE.look_scale) * float(TUNE.fast_look)
			_style_space *= float(TUNE.fast_space)
			_style_sus = float(TUNE.fast_sus)
			_style_yaw = float(TUNE.fast_yaw)
			_style_commit *= float(TUNE.fast_commit)
		elif tier == "master":
			margin += float(TUNE.master_margin)
			reaction += float(TUNE.master_reaction)
			aggression = clampf(aggression * float(TUNE.master_aggr), 0.05, 0.95)
			boost_heat += float(TUNE.master_heat)
			look_scale = float(TUNE.look_scale) * float(TUNE.master_look)
			_style_space *= float(TUNE.master_space)
			_style_sus = float(TUNE.master_sus)
			_style_yaw = float(TUNE.master_yaw)
			_style_commit *= float(TUNE.master_commit)
		else:
			look_scale = float(TUNE.look_scale)
		# Home favorites drive closer to the limit and manage heat better.
		if favorite:
			margin = minf(margin + 0.045, 1.04)
			reaction = maxf(reaction - 0.025, 0.0)
			boost_heat = maxf(boost_heat - 8.0, 2.0 if tier == "master" else 6.0)
			_style_sus = minf(_style_sus + 0.04, 1.04)
			_style_apex += 2.0
			_style_aero_lim = minf(_style_aero_lim + 0.03, 0.78)
			_style_commit *= 1.08
		yaw_damp = float(TUNE.yaw_damp)
		slip_comp = float(TUNE.slip_comp)
		slip_clamp = float(TUNE.slip_clamp)
		slip_guard = float(TUNE.slip_guard)
		var heat_floor := 2.0 if tier == "master" else (6.0 if favorite else 10.0)
		var caut_heat := 1.5 if tier == "master" else 4.0
		boost_heat = clampf(boost_heat if favorite else boost_heat + caution * caut_heat, heat_floor, 82.0)
		repair_at = clampf(lerpf(0.51, 0.68, 1.0 - caution), 0.51, 0.70)
		# Start-boost timing: skilled pilots & home favorites reliably nail the start window; Ben Quadinaros often chokes.
		var tier_start := 0.55 if tier == "slow" else (0.78 if tier == "average" else (0.94 if tier == "fast" else 0.99))
		var start_chance := 0.99 if favorite else clampf(tier_start + skill * 0.10 - (0.42 if pilot_id == 19 else 0.0), 0.15, 0.98)
		if randf() < start_chance:
			_start_mode = 1
			_start_delay = randf_range(0.0, 0.03 if (favorite or tier == "master") else 0.12)
		elif pilot_id == 19 and randf() < 0.45:
			_start_mode = -1
		else:
			_start_mode = 0
		_frame = _stagger
		_stagger = (_stagger + 1) % 60

	func _init_grid_lane(pod: Pod) -> void:
		if _grid_lat_init or pod.cursor == null:
			return
		var p := pod.global_position / Pod.UNIT
		if _own == null:
			_own = pod.cursor.copy()
			_own.sel = branch
		var m := _own.matrix()
		lateral = clampf((p - m.origin).dot(m.basis.x), -30.0, 30.0)
		_grid_lat_init = true

	func read(pod: Pod) -> PodInput:
		# Grid countdown: wait for the real start_window to nail player-like start boosts.
		if pod.locked or pod.dead or pod.out or pod.finished:
			if pod.locked:
				_race_t = 0.0
			_stuck_t = 0.0
			_stuck_sample_t = 0.0
			_stuck_pos = pod.global_position
			_unwedge_t = 0.0
			_unwedge_cd = 0.0
		if pod.locked:
			_init_grid_lane(pod)
			var start_inp := PodInput.new()
			if not pod.start_window and not pod.start_tried:
				_start_held = false
				_start_win_t = 0.0
			if _start_held:
				start_inp.throttle = 1.0
			elif pod.start_window:
				_start_win_t += 1.0 / Pod.FRAME_RATE
				if _start_mode == 1 and _start_win_t >= _start_delay:
					_start_held = true
					start_inp.throttle = 1.0
			elif _start_mode == -1 and not pod.start_tried and randf() < 0.05:
				start_inp.throttle = 1.0
			return start_inp
		if not _grid_lat_init and _race_t < 0.25 and pod.speed_value < 40.0:
			_init_grid_lane(pod)
		_race_t += 1.0 / Pod.FRAME_RATE
		if not pod.dead and not pod.out and not pod.finished and _race_t > 3.5:
			_stuck_sample_t += 1.0 / Pod.FRAME_RATE
			if _stuck_sample_t >= 0.5:
				var moved := pod.global_position.distance_to(_stuck_pos) / Pod.UNIT
				_stuck_sample_t = 0.0
				if moved < 22.0:
					_stuck_t = minf(_stuck_t + 0.5, 8.0)
				else:
					_stuck_pos = pod.global_position
					_stuck_t = maxf(0.0, _stuck_t - 1.5)
			_prog_t += 1.0 / Pod.FRAME_RATE
			if _prog_t >= 2.0:
				_prog_t = 0.0
				var lc := pod.lap_comp
				if lc - _prog_ref < 0.0006:
					_no_prog = minf(_no_prog + 2.0, 14.0)
				else:
					_no_prog = 0.0
				_prog_ref = lc
		else:
			_stuck_t = 0.0
			_stuck_sample_t = 0.0
			_stuck_pos = pod.global_position
			_prog_t = 0.0
			_prog_ref = pod.lap_comp
			_no_prog = 0.0
			_offroad_t = 0.0
		var worst := 0.0
		var burning := false
		var active_repair := false
		var repairable_worst := 0.0
		for idx_p in 6:
			var hp := pod.health[idx_p]
			worst = maxf(worst, hp)
			if pod.status[idx_p] & 8:
				burning = true
			if pod.status[idx_p] & 0x14:
				active_repair = true
			if hp > 0.5 and hp > pod.health_max[idx_p] * 0.5 + 0.02:
				repairable_worst = maxf(repairable_worst, hp)
		if pod.cursor != null:
			var p := pod.global_position / Pod.UNIT
			var own_d := _own.point().distance_to(p) if _own != null else INF
			var cur_d := pod.cursor.point().distance_to(p)
			var cur_on_alt := _own != null and pod.cursor.n0 == _own.n0 and pod.cursor.n1 != _own.n1 \
					and pod.track.next_count(pod.cursor.n0) > 1 and pod.cursor.n1 != pod.track.next_of(pod.cursor.n0, 0)
			var branch_diverged := _own != null and pod.cursor.n0 != _own.n0 and pod.cursor.n1 != _own.n1 \
					and pod.cursor.n0 != _own.n1 and pod.cursor.n1 != _own.n0 \
					and cur_d + 25.0 < own_d
			var fork_committed := _own != null and pod.cursor.n0 == _own.n0 and pod.cursor.n1 != _own.n1 \
					and pod.cursor.t > 0.25 and cur_d + 25.0 < own_d
			if _own == null or own_d > 400.0 or cur_on_alt or branch_diverged or fork_committed:
				_own = pod.cursor.copy()
				_own.sel = branch
				_plan_pts = PackedVector3Array()
			if pod.lap_comp < 0.2 and _last_lap_comp > 0.8:
				_fork_choices.clear()
			_last_lap_comp = pod.lap_comp
			if not branch_locked:
				_update_fork_choice(pod, worst, burning)
		var v := pod.speed_value
		_frame += 1
		var cam: Camera3D = pod.get_viewport().get_camera_3d() if (pod.ai and pod.is_inside_tree()) else null
		var far_ai := pod.ai and cam != null and cam.global_position.distance_squared_to(pod.global_position) > 140.0 * 140.0
		var replan_int := 4 if far_ai else 2
		var replan := pod.cursor != null and _own != null and (_plan_pts.is_empty() or _frame % replan_int == 0)
		if replan:
			var horizon := clampf(maxf(v * 4.2, _brake_dist_to(pod, 200.0) * 2.2), 300.0, 4800.0)
			_sample_and_profile(pod, horizon)
			_climb = INF if (pod.zon or pod.zoff) else _find_climb(_plan_pts)
			_plan_age = 0
		else:
			_plan_age += 1
		var launching := _race_t < 4.5
		var lat_interval := 2 if (pod.no_respawn or launching) else (4 if far_ai else (2 if v > 520.0 else 3))
		var gap_interval := 4 if far_ai else 2
		if pod.zon or pod.zoff:
			_update_zerog_traffic(pod)
			_hazard = INF
			_gap = INF
			_gap_len = 0.0
			_prof_gap = INF
			_climb = INF
			_on_cliff = false
			_traffic_ahead = INF
			_boxed_in = false
			_boxed_brake = false
		else:
			_zg_yield = false
			_zg_brake = false
			if avoid and _plan_pts.size() > 4 and _frame % lat_interval == (1 if lat_interval > 1 else 0):
				_choose_lateral(pod, _plan_pts, worst, burning, float(lat_interval) / Pod.FRAME_RATE)
			if _plan_pts.size() > 4 and _frame % gap_interval == (2 if gap_interval > 2 else 1):
				_gap = _find_gap(pod, _plan_pts, maxf(v * 3.8, 1100.0))
		if pod.airborne and pod.ground_dist > 200.0:
			lateral = 0.0
		var pts_off := maxf(_plan_start_err + float(_plan_age) * v / (Pod.FRAME_RATE * STEP), 0.0)
		var i := _steer_read(pod, _plan_pts, pts_off)
		var steer_base := absf(i.steer)
		if pod.cursor == null or _own == null:
			return i
		var over_line_y := pod.global_position.y / Pod.UNIT - _line_point().y
		# Far below the line only counts as offroad once the pod also stops advancing along it:
		# real canyon floors can sit 100+ below a floating spline while the pod races forward.
		if not pod.airborne and not pod.zon and not pod.zoff and _race_t > 3.5 and over_line_y < -70.0 and _no_prog > 0.0:
			_offroad_t += 1.0 / Pod.FRAME_RATE
		else:
			_offroad_t = 0.0
		var high_wall := not pod.airborne and not pod.zon and not pod.zoff and over_line_y > 14.0
		var eff_gap := minf(_gap, _prof_gap)
		var eff_gap_len := _prof_gap_len if (_prof_gap <= _gap + 32.0 and _prof_gap < INF) else _gap_len
		var big_gap := eff_gap < INF and eff_gap_len >= 64.0
		var drop_gap := _prof_gap <= _gap + 32.0 and _prof_gap < INF and _prof_gap_drop > 45.0
		var min_safe_heat := pod.stats.heat_rate * (2.5 / Pod.FRAME_RATE) + 1.0
		var base_heat := boost_heat
		if pod.no_respawn:
			if tier == "master":
				base_heat = maxf(base_heat, 6.0 if pod.pacer else (8.0 + caution * 4.0))
			elif tier == "fast":
				base_heat = maxf(base_heat, 24.0 + float(TUNE.fast_heat))
		var eff_boost_heat := maxf(maxf(base_heat, min_safe_heat),
				clampf((4.5 - pod.stats.cool_rate) * 6.0, 0.0, 12.0 if (tier == "master" and not pod.no_respawn) else 18.0))
		var eff_fire_pad := (3.0 if tier == "master" else (6.0 if tier == "fast" else _style_fire_pad)) if pod.no_respawn else _style_fire_pad
		if replan:
			var pts := _plan_pts
			var omega_base := deg_to_rad(pod.stats.max_turn_rate) * margin * grip * float(TUNE.grip_scale)
			# Upgraded high-speed pods carry much higher cornering inertia (v^2) and slide wider
			# with lower traction; scale corner speed limit with physics, damage and Hardcore safety.
			# The pod's surface tag eases at 0.5/s, so planning must use the surface the pod is
			# heading onto (skid patches ahead), not only the still-high transient grip.
			var traction_base := lerpf(0.76, 1.06, clampf(pod.stats.traction, 0.2, 1.0))
			var raw_speed_scale := sqrt(clampf(520.0 / maxf(pod.stats.max_speed, 520.0), 0.62, 1.0))
			var speed_scale := lerpf(raw_speed_scale, 1.0, clampf((pod.stats.traction - 0.55) / 0.45, 0.0, 0.65))
			var mode_scale := lerpf(0.56, 0.50, caution) if pod.no_respawn else 1.00
			var dmg_scale := lerpf(1.0, 0.70, worst)
			if burning:
				dmg_scale *= 0.75
			if _on_cliff:
				dmg_scale *= 0.82
			var omega_mul := speed_scale * mode_scale * dmg_scale * (0.65 if high_wall else 1.0)
			var over_scale := 0.6 if (not pod.airborne and over_line_y < -30.0) else 1.0
			var omega := omega_base * traction_base * omega_mul * over_scale
			# Low-grip surfaces (skid/ice): the velocity direction lags the nose by the traction filter.
			# Scale the allowed velocity-vector bend share by tier/mode while keeping Hardcore conservative.
			var low_cap := float(TUNE.low_grip_cap) if pod.no_respawn else (0.88 if tier == "master" else (0.78 if tier == "fast" else (0.64 if tier == "average" else 0.54)))
			var gf_now := clampf(pod.stats.traction * pod.surface_grip_factor, 0.01, 1.0)
			omega = minf(omega, (1.0 - (1.0 - gf_now * gf_now) * 0.996666) * Pod.FRAME_RATE * low_cap)
			# Corner limits along the line ahead, combining smooth racing-line curvature and tight
			# local kinks so sharp corners never get averaged away by a wide sampling window.
			var w := clampi(int(v * 0.16 / STEP), 2, 9)
			var w_tight := mini(w, 3)
			var pts_sz := _plan_pts.size()
			var n_curv := maxi((pts_sz - 2 * w + CURV_STRIDE - 1) / CURV_STRIDE, 0)
			_curv_dist.resize(n_curv)
			_curv_lim.resize(n_curv)
			_kap.resize(n_curv)
			_kap_wide.resize(n_curv)
			_ang_arr.resize(n_curv)
			_grip_arr.resize(n_curv)
			var omega_k_base := omega_base * traction_base * omega_mul * over_scale
			var low_cap_t := float(TUNE.low_grip_cap)
			var traction_stat := pod.stats.traction
			var surf_grip := pod.surface_grip_factor
			var p_grip_sz := _plan_grip.size()
			var inv_span_w := 1.0 / (STEP * w)
			var inv_span_wt := 1.0 / (STEP * w_tight)
			for j_c in n_curv:
				var k := j_c * CURV_STRIDE + w
				var pk := _plan_pts[k]
				var pkm := _plan_pts[k - w]
				var pkp := _plan_pts[k + w]
				var ax := pk.x - pkm.x
				var az := pk.z - pkm.z
				var bx := pkp.x - pk.x
				var bz := pkp.z - pk.z
				var ang := atan2(ax * bz - az * bx, ax * bx + az * bz)
				_ang_arr[j_c] = ang
				var kappa_wide := absf(ang) * inv_span_w
				var kappa := kappa_wide
				if w_tight < w:
					var pktm := _plan_pts[k - w_tight]
					var pktp := _plan_pts[k + w_tight]
					var atx := pk.x - pktm.x
					var atz := pk.z - pktm.z
					var btx := pktp.x - pk.x
					var btz := pktp.z - pk.z
					var ang_t := atan2(atx * btz - atz * btx, atx * btx + atz * btz)
					var kappa_t := absf(ang_t) * inv_span_wt
					kappa = maxf(kappa_wide, kappa_t * 0.86)
				_kap[j_c] = kappa
				_kap_wide[j_c] = kappa_wide
				_curv_dist[j_c] = STEP * k
				var grip_k := surf_grip
				if k < p_grip_sz:
					var pg_k := _plan_grip[k]
					if pg_k < grip_k:
						grip_k = pg_k
				_grip_arr[j_c] = grip_k
				if kappa > 0.00001:
					var lim_k := omega_k_base / kappa
					var gf_k := clampf(traction_stat * grip_k, 0.01, 1.0)
					var c_vel_k := (1.0 - (1.0 - gf_k * gf_k) * 0.996666) * Pod.FRAME_RATE
					if grip_k < 0.50 or gf_k < 0.35:
						# Velocity-vector inertia filters out 24-u local kinks on low-grip ice/skid.
						lim_k = minf(lim_k, (c_vel_k * low_cap) / maxf(kappa_wide, 0.00001))
					else:
						lim_k = minf(lim_k, (c_vel_k * low_cap_t) / maxf(kappa, 0.00001))
					_curv_lim[j_c] = lim_k
				else:
					_curv_lim[j_c] = 1e9
			# Apply corridor-width scaling and chord-sagitta racing-line expansion BEFORE the physical
			# sustained-bend cap so smooth narrow tunnels are never penalized twice.
			var half_chord := STEP * float(w)
			var p_left_sz := _plan_left.size()
			var p_gap_sz := _plan_gap.size()
			_gap_near.resize(p_gap_sz)
			var gap_rem := 0
			for kg in range(p_gap_sz - 1, -1, -1):
				if _plan_gap[kg] > 0.5:
					gap_rem = 50 # ~400 u approach before any gap/jump on low-grip ice: stay squared up
				elif gap_rem > 0:
					gap_rem -= 1
				_gap_near[kg] = 1 if gap_rem > 0 else 0
			var w_base := float(TUNE.width_base)
			var max_wm := 1.00 if pod.no_respawn else float(TUNE.width_hi)
			var min_wm := minf(w_base, 0.68)
			var cut_share := 0.0 if tier == "slow" else (0.15 if tier == "average" else (0.42 if tier == "fast" else 0.64))
			var edge_yaw := deg_to_rad(pod.stats.max_turn_rate) * margin * float(TUNE.cliff_grip)
			var no_fg := _fg_dist == INF
			for j_c in n_curv:
				var k2 := j_c * CURV_STRIDE + w
				if _curv_lim[j_c] >= 1e8 or k2 >= p_left_sz:
					continue
				var pl_k := _plan_left[k2]
				var pr_k := _plan_right[k2]
				var min_side := minf(pl_k, pr_k)
				var eff_min_side := min_side
				if no_fg:
					var min_side_exit := min_side
					var ke := k2 + 4
					if ke < p_left_sz and (ke >= p_gap_sz or _plan_gap[ke] <= 0.5):
						min_side_exit = minf(min_side_exit, minf(_plan_left[ke], _plan_right[ke]))
					ke = k2 + 8
					if ke < p_left_sz and (ke >= p_gap_sz or _plan_gap[ke] <= 0.5):
						min_side_exit = minf(min_side_exit, minf(_plan_left[ke], _plan_right[ke]))
					ke = k2 + 12
					if ke < p_left_sz and (ke >= p_gap_sz or _plan_gap[ke] <= 0.5):
						min_side_exit = minf(min_side_exit, minf(_plan_left[ke], _plan_right[ke]))
					ke = k2 + 16
					if ke < p_left_sz and (ke >= p_gap_sz or _plan_gap[ke] <= 0.5):
						min_side_exit = minf(min_side_exit, minf(_plan_left[ke], _plan_right[ke]))
					if min_side_exit < 20.0:
						eff_min_side = minf(min_side, min_side_exit)
				var corr_w := clampf(pl_k + pr_k, 14.0, 116.0)
				var width_mult := clampf(lerpf(w_base, max_wm, (corr_w - 18.0) / 76.0), min_wm, max_wm)
				width_mult *= clampf(lerpf(0.66, 1.0, (eff_min_side - 6.0) / 26.0), 0.66, 1.0)
				var kap_j := _kap[j_c]
				if kap_j > 0.011:
					width_mult *= 0.92
				var cl_bits := int(roundf(_plan_cliff[k2]))
				var ang_j := _ang_arr[j_c]
				var outside_cliff := (ang_j < -0.005 and (cl_bits & 2) != 0) or (ang_j > 0.005 and (cl_bits & 1) != 0)
				var side_out := pr_k if ang_j < 0.0 else pl_k
				var cliff_risk := cl_bits != 0 and (pod.no_respawn or min_side < 26.0 or (outside_cliff and side_out < 52.0))
				if cliff_risk:
					# On a cliff/bank edge (or outside open drop) a wide slide ends off the road:
					# keep the corner within real yaw authority instead of slide-optimistic grip.
					_curv_lim[j_c] = minf(_curv_lim[j_c], edge_yaw / kap_j)
					width_mult *= (0.86 if pod.no_respawn else (0.88 if outside_cliff else 0.91))
				elif not pod.no_respawn and cut_share > 0.0:
					# Wide corridor racing-line expansion (cliff-free or safe walled/inside-cliff corridors).
					# Suppress on low-grip ice within ~400 u before a gap/drop so pods align straight before takeoff.
					var is_ice := _grip_arr[j_c] < 0.50
					var ice_gap_block := is_ice and k2 < p_gap_sz and _gap_near[k2] != 0
					if not ice_gap_block:
						var usable_w := clampf(eff_min_side - 12.0, 0.0, 34.0)
						if usable_w > 0.0:
							var k_use := _kap_wide[j_c] if is_ice else kap_j
							var s0 := 0.5 * k_use * half_chord * half_chord
							if s0 > 0.25:
								var min_r: float
								if is_ice and cl_bits == 0 and min_side > 20.0:
									min_r = lerpf(0.38, 0.56, clampf((_kap_wide[j_c] - 0.0045) / 0.0045, 0.0, 1.0))
								else:
									min_r = lerpf(0.66, 0.90, clampf((kap_j - 0.0075) / 0.0055, 0.0, 1.0))
								var r_sag := clampf(1.0 - (usable_w * cut_share) / s0, min_r, 1.0)
								width_mult /= r_sag
				_curv_lim[j_c] *= width_mult
			# A long hairpin is a physical yaw limit, not a skill bonus: apply it once after
			# corridor scaling (mild 0.90 margin only for tight walls or cliff edges).
			var sus_w := maxi(int(TUNE.sustained_win) / CURV_STRIDE, 1)
			var sus_k := float(TUNE.sustained_kappa)
			var phys_yaw := deg_to_rad(pod.stats.max_turn_rate) * _style_sus * _style_yaw * float(TUNE.sustained_grip) * (0.88 if pod.no_respawn else 1.0)
			_sus_run.resize(n_curv)
			var s_run := 0
			for j_r in n_curv:
				s_run = (s_run + 1) if _kap[j_r] > sus_k else 0
				_sus_run[j_r] = s_run
			for j_c in n_curv:
				var j_lo := maxi(j_c - sus_w, 0)
				var j_hi := mini(j_c + sus_w, n_curv - 1)
				if _sus_run[j_hi] < (j_hi - j_lo + 1):
					continue
				var k_min := 1e9
				for jj in range(j_lo, j_hi + 1):
					k_min = minf(k_min, _kap[jj])
				var k2_s := j_c * CURV_STRIDE + w
				var tight_edge := k2_s < p_left_sz and (minf(_plan_left[k2_s], _plan_right[k2_s]) < 12.0 or _plan_cliff[k2_s] > 0.5)
				_curv_lim[j_c] = minf(_curv_lim[j_c], (phys_yaw * (0.90 if tight_edge else 1.0)) / k_min)
			# Evaluate real curvature corners before a chasm BEFORE applying lateral dodge limits,
			# so aligning onto the ramp centerline never cancels the gap run-up or boost.
			_plan_corner_before_gap = false
			if eff_gap < INF and eff_gap > 40.0:
				var cbg_lim := minf(v * 0.92, 410.0) if big_gap else minf(v * 0.92, 360.0)
				for k_g in n_curv:
					if _curv_dist[k_g] >= eff_gap - 90.0:
						break
					if _curv_lim[k_g] < cbg_lim:
						_plan_corner_before_gap = true
						break
			# Stepping sideways round an obstacle is a bend the line does not show (skip during launch/start boost/chasm run-up).
			if not launching and not pod.start_boost and _dodge[1] > 0.00001 \
					and not (big_gap and eff_gap < maxf(v * 3.0, 900.0)):
				var dodge_lim := maxf(omega / _dodge[1], float(TUNE.hazard_speed))
				for k in n_curv:
					if _curv_dist[k] > _dodge[0]:
						break
					_curv_lim[k] = minf(_curv_lim[k], dodge_lim)
			# Past a face on the line under the speed at which a hit blows an engine (325). The ray
			# distance is straight-line, so it is matched against the points' own distance.
			# A ramp lip right in front of a gap triggers _hazard on the upward take-off face; ignore it so gaps stay flat out.
			var gap_ramp_haz := eff_gap < INF and _hazard < INF and _hazard >= eff_gap - 260.0 and _hazard <= eff_gap + 140.0
			var eff_track_haz := INF if gap_ramp_haz else _hazard
			var eff_hazard := minf(eff_track_haz, _fg_hazard)
			if eff_hazard < INF:
				for k in n_curv:
					var real := _plan_pts[k * CURV_STRIDE + w].distance_to(_plan_pts[0])
					if real > eff_hazard + 150.0:
						break
					if real > eff_hazard - 30.0:
						_curv_lim[k] = minf(_curv_lim[k], float(TUNE.hazard_speed))
			_limit = 1e9
			for k in n_curv:
				if _curv_lim[k] < _limit:
					_limit = _curv_lim[k]
			var bv := pod.boost_value
			var brake_want := _violates(pod, _curv_dist, _curv_lim, reaction * 0.5 * float(TUNE.brake_wait), bv)
			# Only latch a fresh request on the ground: a gap-jump profile can flag a limit while the
			# pod is flying over the pit, and holding that brake through the landing kills the run-up
			# for the next jump. Two replans are enough to stop brake flicker.
			if brake_want and not pod.airborne:
				_plan_brake_hold = 2
			_plan_brake = brake_want or _plan_brake_hold > 0
			if _plan_brake_hold > 0:
				_plan_brake_hold -= 1
			var lift_wait := reaction * float(TUNE.lift_scale)
			_plan_lift = _plan_brake or _violates(pod, _curv_dist, _curv_lim, lift_wait, bv)
			var burst_t := _style_burst_nr if pod.no_respawn else _style_burst
			_plan_can_fire_ok = not _plan_lift and not pod.boosting and pod.boost_charge >= 0.75 \
					and not _violates(pod, _curv_dist, _curv_lim, burst_t, bv, true)
			_plan_keep_boost_ok = not _plan_brake \
					and (not pod.boosting or not _violates(pod, _curv_dist, _curv_lim, reaction * 0.55, bv, true))
		var brake_now := _plan_brake
		var lift := _plan_lift
		# A real gap is jumped flat out right before takeoff or while already airborne.
		var short_jump := eff_gap < maxf(v * 0.38, 110.0)
		var jumping := pod.airborne or short_jump or _climb < maxf(v * 0.65, 140.0)
		if jumping:
			brake_now = false
			lift = false
		if _boxed_brake and not jumping and v > (240.0 if launching else 300.0):
			brake_now = true
			lift = true
		# Real chasms (contiguous gaplen >= 64 u) need an early full-power run-up so the 1.0 s boost finishes before takeoff.
		var gap_reach := maxf(v * 3.8, 1100.0) if big_gap else maxf(v * 2.6, 520.0)
		var gap_approach := eff_gap < gap_reach and eff_gap > 0.0 and not _plan_corner_before_gap and not drop_gap
		var leap := (gap_approach and (big_gap or eff_gap < maxf(v * 1.8, 420.0))) or _climb < v * 3.0
		var near_drop := (pod.airborne and (pod.ground_dist > 22.0 or (over_line_y < -12.0 and pod.ground_dist > 16.0) or pod.no_respawn)) or eff_gap < maxf(v * 0.55, 160.0)
		var lava_ok := not pod.on_lava or (not burning and pod.heat > maxf(eff_boost_heat + 12.0, 20.0))
		var lava_fire_ok := not pod.on_lava or pod.heat > 26.0
		var lava_keep_ok := not pod.on_lava or pod.heat > maxf(eff_boost_heat, 14.0)
		var offroad_dist := INF
		if not _plan_trac.is_empty():
			var max_k_off := mini(int(maxf(v * 1.35, 650.0) / STEP), _plan_trac.size() - 1)
			for k_off in range(0, max_k_off + 1):
				if _plan_trac[k_off] > 0.50 and _plan_trac[k_off] < 0.90:
					offroad_dist = float(k_off) * STEP
					break
		var offroad_opt := not pod.no_respawn and (tier == "master" or tier == "fast" or pod.pacer)
		var offroad_soon := offroad_opt and (offroad_dist < maxf(v * 1.25, 600.0) or (pod.surface_speed_factor < 0.96 and not pod.on_swamp and (_plan_trac.is_empty() or _plan_trac[0] > 0.50)))
		var offroad_boost_win := offroad_opt and (offroad_dist < maxf(v * 0.48, 240.0) or (pod.surface_speed_factor < 0.96 and not pod.on_swamp))
		var leap_boost_ok := leap and not pod.airborne and not burning and lava_ok and not high_wall \
				and not _boxed_brake and pod.heat > 12.0 and steer_base < (0.60 if big_gap else 0.38)
		var leap_fire := leap_boost_ok and lava_fire_ok and ((big_gap and eff_gap < maxf(v * 2.5, 780.0)) \
				or (not big_gap and eff_gap < maxf(v * 1.5, 380.0) and steer_base < 0.38) \
				or _climb < v * 2.2)
		if ((big_gap and not drop_gap and eff_gap < maxf(v * 2.8, 880.0)) or leap_fire) and not _plan_corner_before_gap:
			brake_now = false
			lift = false
		var cruise_thr := _style_cruise
		i.brake = 1.0 if brake_now else 0.0
		i.throttle = 0.0 if lift else (1.0 if (launching or pod.start_boost or jumping or leap or pod.boosting) else cruise_thr)
		if _boxed_in and (pod.no_respawn or _boxed_brake) and not pod.start_boost and not jumping and not leap_boost_ok and v > 320.0:
			i.throttle = 0.0
		# Proactive fire extinguishing & damage repair (respects native >0.5 repair floor).
		var eff_repair_at := minf(repair_at, lerpf(0.51, 0.58, 1.0 - caution)) if pod.no_respawn else repair_at
		var want_repair := (burning or active_repair or repairable_worst > eff_repair_at) \
				and (not leap or burning or worst > 0.88)
		i.repair = want_repair
		# Player-like aero & boost planner: pre-charge nose-down on exits/straights (+32% thrust),
		# ignite whenever a real burst fits before the braking zone, and sustain to the heat/brake cutoff.
		var gap_ramp_now := eff_gap < INF and _hazard < INF and _hazard >= eff_gap - 260.0 and _hazard <= eff_gap + 140.0
		var eff_haz_now := INF if gap_ramp_now else _hazard
		var pro_boost := (tier == "fast" or tier == "master") and not pod.no_respawn
		var health_ok := worst < (0.50 if pod.no_respawn else 0.78)
		var haz_clear_d := maxf(_brake_dist_to(pod, float(TUNE.hazard_speed)) * 1.15, v * 0.55) if pro_boost \
				else maxf(v * 1.15, _brake_dist_to(pod, float(TUNE.hazard_speed)) * 1.25)
		var safe_haz_lim := haz_clear_d if pro_boost else maxf(haz_clear_d, v * v / 900.0)
		var safe_trf_lim := maxf(v * 0.22, 95.0) if pro_boost else (maxf(v * 0.85, 220.0) if pod.no_respawn else maxf(v * 0.35, 110.0))
		var safe_boost_base := not want_repair and not burning and not high_wall and health_ok \
				and minf(eff_haz_now, _fg_hazard) > safe_haz_lim \
				and _fg_dist > maxf(v * 2.4, 950.0) \
				and not (drop_gap and eff_gap < maxf(v * 1.4, 420.0)) \
				and _traffic_ahead > safe_trf_lim and not _boxed_in
		var safe_boost := safe_boost_base and lava_ok
		var ice_now := pod.surface_grip_factor <= 0.55
		var ice_boost_ok := not ice_now or (not pod.no_respawn and steer_base < 0.50)
		var ice_keep_ok := not ice_now or (not pod.no_respawn and steer_base < 0.62)
		var fire_steer_ok := (steer_base < (0.58 if v > 450.0 else 0.76)) if pro_boost else true
		var fire_pad_now := eff_fire_pad * 0.4 if offroad_boost_win else eff_fire_pad
		var can_fire := safe_boost and lava_fire_ok and not lift and not pod.boosting and pod.boost_charge >= 0.95 \
				and fire_steer_ok and ice_boost_ok \
				and pod.heat > eff_boost_heat + fire_pad_now and _plan_can_fire_ok
		var keep_boost := pod.boosting and safe_boost_base and lava_keep_ok and not brake_now \
				and (not pod.no_respawn or steer_base < 0.38 or (big_gap and gap_approach)) \
				and (not pro_boost or steer_base < 0.94 or v < 520.0 or (big_gap and gap_approach)) \
				and ice_keep_ok \
				and pod.heat > (minf(10.0, eff_boost_heat + 2.0) if leap else eff_boost_heat) \
				and (_plan_keep_boost_ok or (big_gap and gap_approach))
		var aero_steer_lim := (0.62 if big_gap else 0.44) if leap else (minf(_style_aero_lim, 0.36) if pod.no_respawn else (minf(_style_aero_lim, 0.54) if pod.magnet else _style_aero_lim))
		if pro_boost and not leap and not pod.magnet and pod.boost_state >= 1:
			aero_steer_lim = minf(aero_steer_lim + 0.08, 0.84 if tier == "master" else 0.64)
		var aero_heat_ok := pod.start_boost or v < pod.stats.max_speed * 0.96 \
				or (offroad_soon and pod.heat > eff_boost_heat + 4.0) \
				or ((pod.heat + pod.stats.cool_rate * (1.0 - pod.boost_charge) > eff_boost_heat) if pro_boost else (pod.heat > eff_boost_heat))
		var grip_aero_ok := pod.surface_grip_factor > 0.55 or (pro_boost and not pod.no_respawn and not brake_now and not lift and steer_base < 0.68)
		var want_aero := (((not lift or (not pod.no_respawn and pod.boost_state >= 1)) and not brake_now and not want_repair and not burning and lava_ok \
				and not high_wall and not near_drop and grip_aero_ok \
				and minf(eff_haz_now, _fg_hazard) >= haz_clear_d \
				and steer_base < aero_steer_lim \
				and aero_heat_ok) \
			or (leap and not _plan_corner_before_gap and not brake_now and not want_repair and not burning \
				and lava_ok and not high_wall and not pod.airborne and steer_base < aero_steer_lim \
				and (eff_gap > maxf(v * 0.25, 65.0) or (leap_fire and pod.boost_charge >= 1.0))))
		var hold_ready := pro_boost and pod.boost_state == 2 and not brake_now and not want_repair and not burning \
				and lava_ok and not high_wall and not near_drop and steer_base < (0.52 if pod.magnet else (0.80 if tier == "master" else 0.64))
		var heading_err := atan2(_last_local.x, -_last_local.z)
		if pod.boosting:
			# Already boosting does not require nose_down (pod.gd:668); releasing nose_down
			# restores 0.50x turn rate (vs 0.34x). Never set pitch < -0.1 while boosting or
			# accelerating: pod.gd:871 drops throttle < 0.99 and caps accel_thrust at ~1.5!
			var bst_p1 := (0.46 if (tier == "master" and not pod.no_respawn and not pod.magnet) else (0.30 if (pro_boost and not pod.magnet) else 0.24))
			if steer_base < bst_p1 and want_aero:
				i.nose_down = true
				i.pitch = 1.0
			elif tier == "master" and not pod.no_respawn and not pod.magnet and steer_base < 0.54 and want_aero:
				i.nose_down = true
				i.pitch = 0.65
			else:
				i.nose_down = false
				i.pitch = 0.0
		else:
			if want_aero:
				i.nose_down = true
				if pro_boost:
					var aero_p1 := 0.30 if pod.magnet else (0.66 if tier == "master" else 0.42)
					i.pitch = 1.0 if (not pod.airborne and steer_base < aero_p1) else 0.74
				elif not pod.airborne:
					i.pitch = 1.0 if steer_base < 0.18 else 0.0
			elif hold_ready:
				i.nose_down = true
				i.pitch = 0.74
			else:
				i.nose_down = false
			i.boost = (i.nose_down or i.pitch >= 0.7) and pod.boost_charge >= 1.0 and (can_fire or leap_fire)
		var heat_critical := pod.heat <= min_safe_heat
		if pod.boosting and (heat_critical or not (keep_boost or jumping or leap_boost_ok)):
			i.throttle = 0.0             # letting go of thrust is the only way out of a boost
		# Sharp hairpin carving via pitch-up ONLY while actively braking (pod.gd:655 gives +40%
		# turn rate, but pod.gd:871 caps accel_thrust when pitch < -0.1, so never use on throttle!).
		if not pod.airborne and not pod.boosting and not i.nose_down and not leap and _style_carve < -0.05:
			if steer_base > 0.68 and brake_now:
				i.pitch = _style_carve
		# Human-like forward wall-collision reflex (active down to 85 u/s so slow canyon scrapes steer clear).
		# _wall_reflex computes corrections without mutating i, so read() applies them exactly once.
		if not pod.airborne and not pod.zon and not pod.zoff and v > 85.0 and pod.velocity_dir.length_squared() > 1.0:
			if not far_ai or pod.no_respawn or _frame % 2 == 0 or v < 260.0:
				_wall_reflex(pod, i.steer, v)
			if _reflex_hit:
				i.nose_down = false
				i.boost = false
				if pod.boosting:
					i.throttle = 0.0
				if _reflex_brake and not jumping:
					i.brake = 1.0
					i.throttle = 0.0
					i.pitch = -0.65
				elif i.pitch > 0.0:
					i.pitch = 0.0
				if _reflex_steer_delta != 0.0:
					i.steer = clampf(i.steer + _reflex_steer_delta, -1.0, 1.0)
		else:
			_reflex_hit = false
		# Embankment-climb recovery: pull back to the track center before vaulting over the outer lip.
		if high_wall:
			lateral = 0.0
			i.nose_down = false
			i.boost = false
			i.pitch = 0.0
			if absf(heading_err) > 0.70:
				i.throttle = 0.0
				if v > 80.0:
					i.brake = 0.5
		# Active player-input stuck & wrong-way recovery (brief reverse via pitch < -0.5, then drive forward).
		_unwedge_cd = maxf(0.0, _unwedge_cd - 1.0 / Pod.FRAME_RATE)
		if _unwedge_t > 0.0:
			_unwedge_t -= 1.0 / Pod.FRAME_RATE
			i.throttle = 0.0
			i.brake = 0.0
			i.nose_down = false
			i.boost = false
			i.slide = false
			i.pitch = -1.0               # Pod._control: pitch < -0.5 with throttle=0 engages player reverse below 20 u/s
			i.steer = _unwedge_steer
		elif not pod.zon and not pod.zoff and _race_t > 2.5:
			var stalled := _no_prog >= 4.0 or _offroad_t >= 3.0
			if (_stuck_t >= 1.5 and v < 50.0 or (stalled and v < 75.0)) and _unwedge_cd <= 0.0:
				_unwedge_steer = _pick_unwedge_steer(pod)
				_unwedge_t = 0.65
				_unwedge_cd = 3.0
				lateral = _corr_mid
				i.throttle = 0.0
				i.brake = 0.0
				i.nose_down = false
				i.boost = false
				i.pitch = -1.0
				i.steer = _unwedge_steer
			elif absf(heading_err) > 1.15 and v < 140.0:
				lateral = _corr_mid
				i.throttle = 0.65 if v < 55.0 else 0.0
				i.brake = 0.85 if v > 65.0 else 0.0
				i.pitch = -0.45
				i.nose_down = false
				i.boost = false
				i.slide = false
				i.steer = signf(heading_err) if absf(heading_err) > 0.05 else 1.0
			elif not pod.no_respawn and (_stuck_t >= 5.5 or _no_prog >= 9.0 or _offroad_t >= 4.0):
				pod.request_respawn()
				_stuck_t = 0.0
				_no_prog = 0.0
				_offroad_t = 0.0
		# Zero-g zones disable the reverse/turn-out recovery above. A pod that stops making track
		# progress there would otherwise float in place forever; fall back to a respawn on the line.
		if not pod.no_respawn and (pod.zon or pod.zoff) and _race_t > 3.5 \
				and ((_stuck_t >= 1.0 and v < 55.0) or _stuck_t >= 2.5 or _no_prog >= 5.0) and v < 120.0:
			pod.request_respawn()
			_stuck_t = 0.0
			_no_prog = 0.0
			_offroad_t = 0.0
		# Sebulba AI double-tap flame vent when right beside a rival.
		if _flame_taps > 0:
			if _flame_gap > 0:
				_flame_gap -= 1
			else:
				i.taunt = true
				_flame_taps -= 1
				_flame_gap = 3
		if pod.zon or pod.zoff:
			i.nose_down = false
			i.boost = false
			i.brake = 1.0 if _zg_brake else 0.0
			i.throttle = 0.0 if _zg_yield else 1.0
			i.slide = false
			if pod.zon:
				if v < 90.0:
					i.steer = clampf(i.steer * 2.2, -1.0, 1.0)
				var err_y := atan2(_last_local.y, maxf(-_last_local.z, 1.0))
				i.pitch = clampf(-err_y * 1.6 + deg_to_rad(pod.pitch_rate) * 0.22, -1.0, 1.0)
				var zg_safe := not _zg_brake and not _zg_yield and (not pod.on_lava or pod.heat > 20.0) \
						and pod.damage_left < 0.7 and pod.damage_right < 0.7 and not burning
				var zg_heat_min := maxf(18.0, 45.0 - pod.stats.cool_rate * 2.5)
				if pod.boosting:
					if not zg_safe or absf(i.steer) > 0.65 or pod.heat < zg_heat_min:
						i.throttle = 0.0
				elif zg_safe and absf(err_y) < 0.18 and absf(i.steer) < 0.35 and v > pod.stats.max_speed * 0.78:
					if pod.boost_state == 2 and pod.heat > maxf(35.0, zg_heat_min + 12.0):
						i.pitch = 0.72
						i.nose_down = true
						i.boost = true
					elif pod.heat > maxf(50.0, zg_heat_min + 22.0) and err_y <= (0.03 if pod.boost_state == 1 else 0.0):
						i.pitch = 0.72
						i.nose_down = true
			elif pod.boosting and pod.heat < 18.0:
				i.throttle = 0.0
		elif (pod.airborne and (eff_gap < 160.0 or (pod.ground_dist > 55.0 and not drop_gap)) and over_line_y < 6.0) \
				or (over_line_y < -4.0 and (pod.ground_dist > 55.0 or eff_gap < 160.0)) \
				or (eff_gap > 0.0 and not drop_gap and eff_gap < maxf(v * 0.16, 40.0) and not i.boost):
			i.pitch = -1.0
			i.nose_down = false
			i.boost = false
		elif pod.airborne and pod.ground_dist > 38.0 and pod.velocity_dir.y < -10.0:
			i.pitch = -0.45
			i.nose_down = false
			i.boost = false
		if pro_boost and not pod.zon and not pod.zoff and not _reflex_brake and _unwedge_t <= 0.0 and absf(i.steer) > 0.05:
			var will_boost := (pod.boosting and i.throttle > 0.5 and i.brake <= 0.5) or (i.boost and pod.boost_state == 2)
			var eff_pitch := i.pitch if i.pitch != 0.0 else (0.8 if i.nose_down else 0.0)
			var turn_eff := (0.5 if will_boost else 1.0) * ((1.0 - eff_pitch * 0.4) if eff_pitch > 0.1 else 1.0)
			if turn_eff < 0.99:
				i.steer = clampf(i.steer / sqrt(maxf(turn_eff, 0.25)), -1.0, 1.0)
		return i

	## Precomputes surface-speed-weighted branch lengths, bends, and elevation for every spline fork on track (cached statically).
	static func _ensure_forks(track: Track, space: PhysicsDirectSpaceState3D = null, mask: int = 0) -> void:
		if track == null or track.node_count <= 0:
			return
		if _fork_track != null and _fork_track.get_ref() == track and (_fork_surface_scanned or space == null):
			return
		if _fork_track == null or _fork_track.get_ref() != track:
			_fork_track = weakref(track)
			_fork_info.clear()
			_fork_surface_scanned = false
		_fork_surface_scanned = space != null
		var fork_raw := {}
		var bad_edges := {}
		for f in track.node_count:
			if track.next_count(f) <= 1:
				continue
			var n_a := track.next_of(f, 0)
			var n_b := track.next_of(f, 1)
			var tr0 := _trace_branch(track, f, n_a)
			var tr1 := _trace_branch(track, f, n_b)
			var s0: PackedInt32Array = tr0[0]
			var l0: PackedFloat32Array = tr0[1]
			var b0: PackedFloat32Array = tr0[2]
			var y0: PackedFloat32Array = tr0[3]
			var s1: PackedInt32Array = tr1[0]
			var l1: PackedFloat32Array = tr1[1]
			var b1: PackedFloat32Array = tr1[2]
			var y1: PackedFloat32Array = tr1[3]
			var len0 := l0[-1]
			var len1 := l1[-1]
			var avg_y0 := y0[-1] / float(maxi(s0.size(), 1))
			var avg_y1 := y1[-1] / float(maxi(s1.size(), 1))
			var idx0 := -1
			var idx1 := -1
			for j0 in s0.size():
				var j1 := s1.find(s0[j0])
				if j1 >= 0:
					idx0 = j0
					idx1 = j1
					len0 = l0[j0]
					avg_y0 = y0[j0] / float(j0 + 1)
					len1 = l1[j1]
					avg_y1 = y1[j1] / float(j1 + 1)
					break
			var ent_n0 := mini(3, (idx0 + 1) if idx0 >= 0 else s0.size())
			var ent_n1 := mini(3, (idx1 + 1) if idx1 >= 0 else s1.size())
			var ent_y0 := y0[ent_n0 - 1] / float(maxi(ent_n0, 1)) if ent_n0 > 0 else 0.0
			var ent_y1 := y1[ent_n1 - 1] / float(maxi(ent_n1, 1)) if ent_n1 > 0 else 0.0
			var eff0 := len0
			var eff1 := len1
			if space != null:
				eff0 = _branch_effective_len(track, f, s0, idx0 if idx0 >= 0 else s0.size() - 1, space, mask)
				eff1 = _branch_effective_len(track, f, s1, idx1 if idx1 >= 0 else s1.size() - 1, space, mask)
			# A very short alternate branch that kinks across a hairpin in one node step is not
			# drivable (e.g. the copied narrow chute on tracks 13/14); fall back to the main road.
			var bad1 := false
			if len1 < 1600.0 and len1 < len0 * 0.35 and idx1 > 1:
				var max_step_bend := 0.0
				for jb in range(1, idx1 + 1):
					max_step_bend = maxf(max_step_bend, b1[jb] - b1[jb - 1])
				if max_step_bend > 0.95:
					bad1 = true
					bad_edges[Vector2i(f, n_b)] = true
			var high := 1 if (avg_y1 > avg_y0 + 35.0 or ent_y1 > ent_y0 + 40.0) else (0 if (avg_y0 > avg_y1 + 35.0 or ent_y0 > ent_y1 + 40.0) else -1)
			fork_raw[f] = {eff0 = eff0, eff1 = eff1, high = high, bad1 = bad1, n_a = n_a, n_b = n_b}
		# Pass 2: surface-weighted shortest paths across nested forks (excluding bad1 edges).
		var edge_cost: Array = []
		edge_cost.resize(track.node_count)
		for u in track.node_count:
			var nc := track.next_count(u)
			var costs := PackedFloat32Array()
			costs.resize(nc)
			for bi in nc:
				var v_n := track.next_of(u, bi)
				costs[bi] = _edge_effective_len(track, u, v_n, space, mask)
			edge_cost[u] = costs
		for f: int in fork_raw:
			var fr: Dictionary = fork_raw[f]
			var eff0: float = fr.eff0
			var eff1: float = fr.eff1
			var bad1: bool = fr.bad1
			if not bad1:
				var n_a: int = fr.n_a
				var n_b: int = fr.n_b
				var c0 := (edge_cost[f] as PackedFloat32Array)[0]
				var c1 := (edge_cost[f] as PackedFloat32Array)[1]
				var d0 := _bounded_dijkstra(track, edge_cost, bad_edges, f, n_a, c0)
				var d1 := _bounded_dijkstra(track, edge_cost, bad_edges, f, n_b, c1)
				var imm_diff1 := eff0 - eff1
				var imm_diff0 := eff1 - eff0
				var best_save1 := imm_diff1
				var best_u1 := -1
				var best_save0 := imm_diff0
				var best_u0 := -1
				for u: int in d0:
					if not d1.has(u):
						continue
					var du0: float = d0[u]
					var du1: float = d1[u]
					if du0 >= 22000.0 or du1 >= 22000.0:
						continue
					var save1 := du0 - du1
					if save1 > imm_diff1 + 400.0 and du1 < du0 * 0.95 and save1 > best_save1:
						best_save1 = save1
						best_u1 = u
					var save0 := du1 - du0
					if save0 > imm_diff0 + 400.0 and du0 < du1 * 0.95 and save0 > best_save0:
						best_save0 = save0
						best_u0 = u
				if best_u1 >= 0 and best_save1 >= best_save0:
					eff0 = float(d0[best_u1])
					eff1 = float(d1[best_u1])
				elif best_u0 >= 0:
					eff0 = float(d0[best_u0])
					eff1 = float(d1[best_u0])
			# Branch 0 is always the original game's main safe road; branch 1 is an alternate/shortcut.
			var short_b := 1 if eff1 < eff0 * 0.985 else 0
			var safe_b := 0
			var long_len := maxf(eff0, eff1)
			var gain := (long_len - minf(eff0, eff1)) / maxf(long_len, 1.0)
			_fork_info[f] = {short = short_b, safe = safe_b, gain = gain, high = int(fr.high), bad1 = bad1}

	static func _edge_effective_len(track: Track, prev: int, cur: int,
			space: PhysicsDirectSpaceState3D, mask: int) -> float:
		var p0 := track.node_pos[prev]
		var p1 := track.node_pos[cur]
		var seg_l := p0.distance_to(p1)
		if space == null:
			return seg_l
		var spd_mul := 0.0
		_ray_q.collision_mask = mask
		for s: float in [0.25, 0.50, 0.75]:
			var p := p0.lerp(p1, s)
			_ray_q.from = (p + Vector3.UP * 14.0) * Pod.UNIT
			_ray_q.to = (p - Vector3.UP * 180.0) * Pod.UNIT
			var h := space.intersect_ray(_ray_q)
			var fmul := 1.0
			if not h.is_empty():
				var mi := track.mesh_of(h)
				if mi >= 0 and mi < track.mesh_reaction.size():
					var r := int(track.mesh_reaction[mi])
					if r & 0x10:
						fmul = 0.25
					elif r & 0x08:
						fmul = 0.94
					elif r & 0x04:
						fmul = 1.25
			spd_mul += fmul
		return seg_l / (spd_mul / 3.0)

	static func _bounded_dijkstra(track: Track, edge_cost: Array, bad_edges: Dictionary,
			skip_node: int, start_node: int, start_cost: float) -> Dictionary:
		var dist := {start_node: start_cost}
		var open: Array[int] = [start_node]
		var visited := {}
		for _iter in 200:
			if open.is_empty():
				break
			var best_i := 0
			var best_u := open[0]
			var best_d := float(dist[best_u])
			for oi in range(1, open.size()):
				var ou := open[oi]
				var od := float(dist[ou])
				if od < best_d:
					best_d = od
					best_u = ou
					best_i = oi
			open.remove_at(best_i)
			if visited.has(best_u) or best_d > 24000.0:
				continue
			visited[best_u] = true
			var nc := track.next_count(best_u)
			var costs: PackedFloat32Array = edge_cost[best_u]
			for bi in nc:
				var nxt := track.next_of(best_u, bi)
				if nxt == skip_node or bad_edges.has(Vector2i(best_u, nxt)):
					continue
				var nd := best_d + costs[bi]
				if nd > 24000.0:
					continue
				if not dist.has(nxt) or nd < float(dist[nxt]):
					dist[nxt] = nd
					if not open.has(nxt):
						open.append(nxt)
		return dist

	static func _branch_effective_len(track: Track, fork_node: int, seq: PackedInt32Array, end_j: int,
			space: PhysicsDirectSpaceState3D, mask: int) -> float:
		var eff := 0.0
		var prev := fork_node
		for j in range(0, end_j + 1):
			var cur := seq[j]
			eff += _edge_effective_len(track, prev, cur, space, mask)
			prev = cur
		return eff

	static func _trace_branch(track: Track, fork_node: int, start_node: int) -> Array:
		var seq := PackedInt32Array([start_node])
		var lens := PackedFloat32Array([track.node_pos[fork_node].distance_to(track.node_pos[start_node])])
		var bends := PackedFloat32Array([0.0])
		var ys := PackedFloat32Array([track.node_pos[start_node].y])
		var prev_node := fork_node
		var cur := start_node
		var seen := {fork_node: true, start_node: true}
		for _step in 60:
			if track.next_count(cur) <= 0:
				break
			var nxt := track.next_of(cur, 0)
			if seen.has(nxt):
				break
			seen[nxt] = true
			var v0 := track.node_pos[cur] - track.node_pos[prev_node]
			var v1 := track.node_pos[nxt] - track.node_pos[cur]
			var ang := absf(Vector2(v0.x, v0.z).angle_to(Vector2(v1.x, v1.z)))
			lens.append(lens[-1] + v1.length())
			bends.append(bends[-1] + ang)
			ys.append(ys[-1] + track.node_pos[nxt].y)
			seq.append(nxt)
			prev_node = cur
			cur = nxt
		return [seq, lens, bends, ys]

	func _update_fork_choice(pod: Pod, worst: float, burning: bool) -> void:
		_fg_hazard = INF
		_fg_dist = INF
		_fork_dist = INF
		_fork_bias_lat = 0.0
		var track := pod.track
		if pod.is_inside_tree() and pod.get_world_3d() != null:
			_ensure_forks(track, pod.get_world_3d().direct_space_state, track.collision_mask_for(-1))
		else:
			_ensure_forks(track)
		if _fork_info.is_empty():
			return
		var pos_u := pod.global_position / Pod.UNIT
		var fg_tun := track.floodgate_tunnel_status(_own.n0, _own.n1, pos_u, pod.speed_value, pod.no_respawn)
		if fg_tun.x < INF:
			_fg_dist = minf(_fg_dist, fg_tun.x)
		if fg_tun.y < INF:
			_fg_hazard = minf(_fg_hazard, fg_tun.y)
		var cur := _own.n1
		var fork_node := -1
		for _step in 8:
			if track.next_count(cur) > 1:
				fork_node = cur
				break
			if track.next_count(cur) <= 0:
				break
			cur = track.next_of(cur, 0)
		if fork_node < 0:
			return
		_fork_dist = pos_u.distance_to(track.node_pos[fork_node])
		_fg_dist = minf(_fg_dist, track.floodgate_dist(fork_node, pos_u))
		_fg_hazard = minf(_fg_hazard, track.floodgate_caution_dist(fork_node, pos_u, pod.speed_value, branch, pod.no_respawn))
		var chosen := pick_fork(pod, fork_node, worst, burning)
		if chosen != branch:
			branch = chosen
			_own.sel = chosen
			_plan_pts = PackedVector3Array()
		var fork_look := clampf(pod.speed_value * 0.68, 260.0, 560.0)
		if _fork_dist < fork_look and track.next_count(fork_node) >= 2:
			var nf := track.node_pos[fork_node]
			var v0 := track.node_pos[track.next_of(fork_node, 0)] - nf
			var v1 := track.node_pos[track.next_of(fork_node, 1)] - nf
			var fwd_f := Vector3(v0.x + v1.x, 0.0, v0.z + v1.z)
			if fwd_f.length_squared() > 1.0:
				var right_f := fwd_f.normalized().cross(Vector3.UP)
				var vc := track.node_pos[track.next_of(fork_node, chosen)] - nf
				var vo := track.node_pos[track.next_of(fork_node, 1 - chosen)] - nf
				var dc := vc.dot(right_f)
				var do_lat := vo.dot(right_f)
				if absf(dc - do_lat) > 18.0:
					_fork_bias_lat = clampf((dc - do_lat) * 0.22, -18.0, 18.0)

	func pick_fork(pod: Pod, fork_node: int, worst: float = 0.0, burning: bool = false) -> int:
		if pod != null and pod.track != null:
			var fg_branch := pod.track.floodgate_open_branch(fork_node, pod.global_position / Pod.UNIT, pod.speed_value, branch)
			if fg_branch >= 0:
				return fg_branch
		_ensure_forks(pod.track)
		var info: Variant = _fork_info.get(fork_node)
		if info == null:
			return 0
		if bool(info.get("bad1", false)):
			_fork_choices[fork_node] = 0
			return 0
		var short_b: int = info.short
		var safe_b: int = info.safe
		var prefer_high := short_b == int(info.get("high", -1))
		var gain_f := float(info.gain)
		# Damaged or burning pods prioritize survival over risky shortcuts (less restrictive for favorite / high roads).
		var dmg_limit := 0.85 if (pod.pacer or prefer_high) else (0.45 if pod.no_respawn else 0.65)
		if burning or worst > dmg_limit:
			_fork_choices[fork_node] = safe_b
			return safe_b
		if pod.track.next_count(fork_node) >= 2 and (_race_t < 3.5 or (not pod.pacer and gain_f < 0.04 and int(info.get("high", -1)) < 0)):
			if not _fork_choices.has(fork_node):
				var nf := pod.track.node_pos[fork_node]
				var v0 := pod.track.node_pos[pod.track.next_of(fork_node, 0)] - nf
				var v1 := pod.track.node_pos[pod.track.next_of(fork_node, 1)] - nf
				var fwd_f := Vector3(v0.x + v1.x, 0.0, v0.z + v1.z)
				if fwd_f.length_squared() > 1.0:
					var right_f := fwd_f.normalized().cross(Vector3.UP)
					var pod_lat := (pod.global_position / Pod.UNIT - nf).dot(right_f)
					var b0_lat := v0.dot(right_f)
					var b1_lat := v1.dot(right_f)
					if (b0_lat - b1_lat) * (b0_lat - b1_lat) > 400.0:
						_fork_choices[fork_node] = 0 if absf(pod_lat - b0_lat) <= absf(pod_lat - b1_lat) else 1
			if _fork_choices.has(fork_node):
				return int(_fork_choices[fork_node])
		if short_b == safe_b:
			return short_b
		if pod.pacer:
			_fork_choices[fork_node] = short_b
			return short_b
		if not _fork_choices.has(fork_node):
			var desire: float
			if prefer_high or gain_f >= 0.22:
				var hi_base := 0.98 if tier == "master" else (0.92 if tier == "fast" else (0.78 if tier == "average" else 0.55))
				desire = clampf(hi_base + (skill - 0.5) * 0.06 - caution * 0.03, 0.45, 0.99)
			else:
				desire = clampf(shortcut_pref * 0.65 + skill * 0.35 + minf(gain_f * 1.2, 0.25) - caution * 0.15, 0.05, 0.96)
				if tier == "master":
					desire = maxf(desire, 0.85)
			_fork_choices[fork_node] = short_b if randf() < desire else safe_b
		return int(_fork_choices[fork_node])

	func _pick_unwedge_steer(pod: Pod) -> float:
		var space := pod.get_world_3d().direct_space_state
		var mask := pod.track.collision_mask_for(pod.collision_toggles)
		var origin := pod.global_position
		var fwd := -pod.global_basis.z
		var right := pod.global_basis.x
		var probe_d := 45.0 * Pod.UNIT
		_ray_q.collision_mask = mask
		_ray_q.from = origin
		_ray_q.to = origin + (fwd - right * 0.7).normalized() * probe_d
		var hl := space.intersect_ray(_ray_q)
		var dl := origin.distance_to(hl.position) if not hl.is_empty() else probe_d
		_ray_q.to = origin + (fwd + right * 0.7).normalized() * probe_d
		var hr := space.intersect_ray(_ray_q)
		var dr := origin.distance_to(hr.position) if not hr.is_empty() else probe_d
		# When reversing (throttle < 0), steering toward the blocked side swings the nose toward the open side.
		if absf(dl - dr) > 1.0:
			return -1.0 if dr > dl else 1.0
		return 1.0 if _last_local.x < 0.0 else -1.0

	## Zero-G tube/exit traffic separation: keeps fast pods from piling up on the exact same
	## 3D centerline in tubes (e.g. T19) without disabling tube flight steering.
	func _update_zerog_traffic(pod: Pod) -> void:
		_zg_yield = false
		_zg_brake = false
		if pod.cursor == null or _own == null:
			lateral = 0.0
			return
		var p := pod.global_position / Pod.UNIT
		var m := _own.matrix()
		var fwd := m.basis.y.normalized()
		var right := m.basis.x.normalized()
		if fwd.length_squared() < 1e-4 or right.length_squared() < 1e-4:
			lateral = 0.0
			return
		var cur_lat := (p - m.origin).dot(right)
		var target_lat := 0.0
		var need_dodge := false
		var block_left := false
		var block_right := false
		for o: Pod in get_pods_cached(pod.get_tree()):
			if o == pod or o.dead or o.out or o.finished:
				continue
			var op := o.global_position / Pod.UNIT
			var rel := op - p
			var ahead := rel.dot(fwd)
			if ahead < -35.0 or ahead > 650.0:
				continue
			var side_o := (op - m.origin).dot(right)
			var close_v := pod.speed_value - o.speed_value
			if ahead > 0.0 and absf(side_o - cur_lat) < 12.0:
				if ahead < 220.0:
					need_dodge = true
					if side_o <= cur_lat:
						block_left = true
					else:
						block_right = true
				var zg_brake_d := maxf(_brake_dist_to(pod, maxf(o.speed_value, 180.0)), maxf(close_v * close_v / 300.0 + close_v * 0.35, 95.0))
				if ahead < zg_brake_d + 90.0 and close_v > 40.0 and absf(side_o - cur_lat) < 11.5:
					_zg_yield = true
					if ahead < zg_brake_d and close_v > 55.0:
						_zg_brake = true
			elif absf(ahead) <= 35.0 and absf(side_o - cur_lat) < 12.0:
				if side_o <= cur_lat:
					block_left = true
				else:
					block_right = true
		var lat_lim := 4.5 if pod.zon else 8.0
		if need_dodge:
			if block_left and not block_right:
				target_lat = lat_lim
			elif block_right and not block_left:
				target_lat = -lat_lim
			else:
				target_lat = lat_lim if (maxi(pilot_id, 0) % 2 == 0) else -lat_lim
		lateral = move_toward(lateral, clampf(target_lat, -lat_lim, lat_lim), 2.5)

	## Physics-exact air-brake stopping distance from current thrust accumulator down to target_v.
	static func _brake_dist_to(pod: Pod, target_v: float) -> float:
		var v := pod.speed_value
		if v <= target_v:
			return 0.0
		var st := pod.stats
		var a_tgt := st.acceleration * target_v / maxf(st.max_speed - target_v, 10.0)
		var r := st.air_brake / (st.air_brake + 33.333336 / Pod.FRAME_RATE)
		var n_ticks := maxf(log(maxf(a_tgt, 0.1) / maxf(pod.accel_thrust, 0.1)) / minf(log(r), -0.001), 0.0)
		var boost_extra := ((pod.boost_value / (pod.boost_value + 0.33)) * st.boost_thrust * 0.35) if pod.boost_value > 0.1 else 0.0
		return (n_ticks / Pod.FRAME_RATE) * 0.5 * (v + target_v) + boost_extra

	## Forward velocity-ray collision reflex: spots an imminent steep wall hit along the pod's
	## actual trajectory and computes brake/steer deltas without mutating input (applied once in read()).
	func _wall_reflex(pod: Pod, i_steer_pp: float, v: float) -> void:
		_reflex_hit = false
		_reflex_brake = false
		_reflex_steer_delta = 0.0
		var space := pod.get_world_3d().direct_space_state
		var mask := pod.track.collision_mask_for(pod.collision_toggles)
		var origin := pod.global_position
		var vel_dir := pod.velocity_dir.normalized()
		var stop_d := _brake_dist_to(pod, 275.0)
		var look_u := clampf(maxf((v - 190.0) * (0.62 if pod.no_respawn else 0.50), stop_d * (0.85 if pod.no_respawn else 0.72)),
				24.0, 520.0 if pod.no_respawn else 440.0) if v > 190.0 else clampf(v * 0.22, 16.0, 28.0)
		var right := pod.global_basis.x
		var ray_base := origin + pod.up * (1.2 * Pod.UNIT)
		var half_w := maxf(pod.stats.intersect_radius, CLEAR) * 0.85 * Pod.UNIT
		var hit := {}
		var best_d := INF
		_ray_q.collision_mask = mask
		for lat_off: float in [0.0, -half_w, half_w]:
			var start := ray_base + right * lat_off
			_ray_q.from = start
			_ray_q.to = start + vel_dir * (look_u * Pod.UNIT)
			var h := space.intersect_ray(_ray_q)
			if h.is_empty():
				continue
			var n: Vector3 = h.normal
			if absf(n.dot(pod.up)) >= 0.72 or n.y >= 0.72:
				continue
			var d := start.distance_to(h.position) / Pod.UNIT
			if d < best_d:
				best_d = d
				hit = h
		if hit.is_empty():
			return
		var wall_n: Vector3 = hit.normal
		var head_on := -vel_dir.dot(wall_n)
		if head_on < 0.30:
			return
		var away := wall_n.dot(right)
		var opposing_corner := absf(i_steer_pp) > 0.25 and away * i_steer_pp < 0.0
		var turning_away := absf(i_steer_pp) > 0.20 and away * i_steer_pp > 0.0
		if not pod.no_respawn and turning_away and best_d > 75.0 and head_on < 0.58:
			return
		if opposing_corner and best_d > 90.0 and head_on < 0.55:
			return
		if best_d > 165.0 and (head_on < 0.55 or opposing_corner):
			return
		var skip_reflex_brake := false
		if not pod.no_respawn and (tier == "fast" or tier == "master") and not opposing_corner and not _plan_brake and head_on < 0.78:
			var grip_f := clampf(pod.stats.traction * pod.surface_grip_factor * 1.4, 0.45, 1.0)
			var head_k := head_on / (1.0 + sqrt(maxf(1.0 - head_on * head_on, 0.0)))
			var react_pad := 0.0 if turning_away else v * 0.12
			var pad_w := maxf(pod.stats.intersect_radius, CLEAR) * 2.5 + 16.0 + react_pad
			var omega_unb := deg_to_rad(pod.stats.max_turn_rate) * 0.88 * grip_f
			var clear_unb := (v / maxf(omega_unb, 0.35)) * head_k + pad_w
			var omega_bst := deg_to_rad(pod.stats.max_turn_rate) * 0.50 * grip_f
			var clear_bst := (v / maxf(omega_bst, 0.25)) * head_k + pad_w
			if best_d > (clear_bst if pod.boosting else clear_unb):
				return
			if turning_away and best_d > clear_unb:
				skip_reflex_brake = true
		_reflex_hit = true
		var brake_d := maxf(stop_d * (0.82 if (pod.no_respawn or head_on > 0.55) else 0.55), maxf(v * v / 1800.0, 55.0))
		if not skip_reflex_brake and v > 290.0 and best_d < brake_d and (pod.no_respawn or not turning_away or best_d < 52.0 or head_on >= 0.65):
			_reflex_brake = true
		var steer_gain := 1.0 if v >= 240.0 else 0.55
		if absf(away) > 0.10:
			var raw_delta := signf(away) * clampf(head_on * 0.85 * steer_gain, 0.20, 0.65)
			if opposing_corner and best_d > 48.0:
				_reflex_steer_delta = clampf(raw_delta, -absf(i_steer_pp) * 0.55, absf(i_steer_pp) * 0.55)
			else:
				_reflex_steer_delta = raw_delta
				if opposing_corner and v > 350.0:
					_reflex_steer_delta = clampf(raw_delta, -absf(i_steer_pp) * 0.85, absf(i_steer_pp) * 0.85)
		elif absf(_last_local.x) > 0.5:
			_reflex_steer_delta = signf(_last_local.x) * 0.40 * steer_gain

	## A steep ascent consumes horizontal speed before the pod can charge a boost on the slope.
	## Plan the boost on the run-up, using the same physical inputs as the player.
	static func _find_climb(pts: PackedVector3Array) -> float:
		var distance := 0.0
		var n := pts.size()
		for k in range(1, n):
			var seg := pts[k] - pts[k - 1]
			var horiz_sq := seg.x * seg.x + seg.z * seg.z
			var horizontal := sqrt(horiz_sq)
			if seg.y > maxf(horizontal * 0.5, 1.0):
				return distance
			distance += sqrt(horiz_sq + seg.y * seg.y)
		return INF

	## Distance along the line to the first point with no ground within 40 below it, up to reach.
	## Static track ground drop is cached across racers once per grid cell to avoid 1500+ raycasts/tick.
	func _find_gap(pod: Pod, pts: PackedVector3Array, reach: float) -> float:
		if _gap_track == null or _gap_track.get_ref() != pod.track:
			_gap_track = weakref(pod.track)
			_gap_cache.clear()
		_gap_len = 0.0
		var space := pod.get_world_3d().direct_space_state
		var mask := pod.track.collision_mask_for(pod.collision_toggles)
		var depth := 40.0 + maxf(pts[0].y - pod.global_position.y / Pod.UNIT, 0.0)
		var run := 0.0
		var found_at := INF
		var run_gap := 0.0
		var have_prev_ry := false
		var prev_ry := 0.0
		var in_trench := false
		var trench_y := 0.0
		for k in range(0, pts.size(), 2):
			var seg_step := pts[k].distance_to(pts[k - 2]) if k > 0 else 0.0
			if k > 0:
				run += seg_step
			if found_at == INF and run > reach:
				break
			var q := pts[k]
			var key := Vector4i(mask, roundi(q.x * 0.125), roundi(q.y * 0.125), roundi(q.z * 0.125))
			var cv_v: Variant = _gap_cache.get(key)
			var cv: Vector3
			if cv_v != null:
				cv = cv_v
			else:
				_ray_q.collision_mask = mask
				_ray_q.from = (q + Vector3.UP * 12.0) * Pod.UNIT
				_ray_q.to = (q - Vector3.UP * 220.0) * Pod.UNIT
				var hit := space.intersect_ray(_ray_q)
				if hit.is_empty():
					cv = Vector3(INF, 0.0, 1.0)
				else:
					var h_mesh := pod.track.mesh_of(hit)
					var h_react := int(pod.track.mesh_reaction[h_mesh]) if (h_mesh >= 0 and h_mesh < pod.track.mesh_reaction.size()) else 0
					cv = Vector3(q.y - (hit.position as Vector3).y / Pod.UNIT, (hit.normal as Vector3).y, 1.0 if (h_react & 0x4000) != 0 else 0.0)
				_gap_cache[key] = cv
			var drop := INF
			if cv.z <= 0.5 and cv.x < INF:
				var h_drop := cv.x
				var h_ny := cv.y
				var ry := q.y - h_drop
				if not in_trench and have_prev_ry and (prev_ry - ry) > 28.0 and h_drop > depth:
					in_trench = true
					trench_y = prev_ry
				elif in_trench and (h_drop <= depth * 0.75 or ry >= trench_y - 22.0):
					in_trench = false
				if not in_trench:
					# Match _segment_profile: solid drivable road under a floating downhill spline is NOT a gap.
					drop = 0.0 if (h_ny > 0.65 and h_drop < 160.0) else h_drop
					prev_ry = ry
					have_prev_ry = true
			if drop > depth:
				if found_at == INF:
					found_at = run
					run_gap = STEP * 2.0
				else:
					run_gap += seg_step
			elif found_at < INF:
				break
		if found_at < INF:
			_gap_len = run_gap
		return found_at

	## Looks down the line with rays at pod height: keeps its lateral offset while the way is
	## clear, else takes the nearest offset whose path (and the step out from the center) is free.
	## Balances lore-driven ramming duels against wall-pinch & mass-ratio self-preservation.
	func _choose_lateral(pod: Pod, pts: PackedVector3Array, worst: float = 0.0, burning: bool = false, step_dt: float = 3.0 / Pod.FRAME_RATE) -> void:
		var space := pod.get_world_3d().direct_space_state
		var mask := pod.track.collision_mask_for(pod.collision_toggles)
		var here := pod.global_position / Pod.UNIT
		# The pod's own height over the line: the line can run far above the ground, and rays at
		# a fixed height above it would fly over low obstacles.
		var h := here.y - pts[0].y
		var stop_d := _brake_dist_to(pod, float(TUNE.hazard_speed))
		var pro_lat := (tier == "fast" or tier == "master") and not pod.no_respawn
		var reach := clampf(maxf(pod.speed_value * 0.68, stop_d * 1.05), 80.0, 520.0) if pro_lat \
				else clampf(maxf(pod.speed_value * 0.95, stop_d * 1.15), 80.0, 820.0)
		var half_w := maxf(pod.stats.intersect_radius, CLEAR)
		var idx: Array[int] = []
		var near_d := clampf(reach * 0.16, 24.0, 48.0)
		if pro_lat:
			var n_seg := clampi(int(ceilf((reach - near_d) / 80.0)), 3, 6)
			idx.append(mini(int(near_d / STEP), pts.size() - 2))
			for s_i in range(1, n_seg + 1):
				var d := lerpf(near_d, reach, float(s_i) / float(n_seg))
				idx.append(mini(int(d / STEP), pts.size() - 2))
		else:
			for d in [near_d, reach * 0.28, reach * 0.52, reach * 0.76, reach]:
				idx.append(mini(int(d / STEP), pts.size() - 2))
		var launching := _race_t < 2.5
		var src_offs: Array = GRID_OFFSETS if launching else OFFSETS
		var lane_space := _style_space
		var off_n := src_offs.size()
		var extra_n := 4 if _stuck_t > 1.2 else 0
		_cand_order.resize(off_n + extra_n)
		for k_o in off_n:
			_cand_order[k_o] = float(src_offs[k_o])
		var cornering := _limit < pod.speed_value * 1.55
		if extra_n > 0:
			_cand_order[off_n + 0] = -32.0
			_cand_order[off_n + 1] = 32.0
			_cand_order[off_n + 2] = -40.0
			_cand_order[off_n + 3] = 40.0
		# Slower or side-by-side non-target pods block the offsets they sit on (two-tier near vs overtaking).
		var fwd := pts[idx[1]] - pts[0]
		fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
		var right := fwd.cross(Vector3.UP)
		var cur_lat := (here - pts[0]).dot(right)
		var ck_pts := PackedVector3Array()
		ck_pts.resize(idx.size())
		for m_i in idx.size():
			ck_pts[m_i] = _ray_point(space, mask, pts[idx[m_i]], h, pod.ground_dist)
		var center_floor := _has_floor(space, mask, ck_pts[0], pod.up)
		var left_floor := _has_floor(space, mask, ck_pts[0] - right * 14.0, pod.up)
		var right_floor := _has_floor(space, mask, ck_pts[0] + right * 14.0, pod.up)
		# A bridge, tube or arch with void below the line has no center floor either: keep to
		# the line there instead of letting traffic avoidance step off into the drop.
		var narrow_cliff := (center_floor and (not left_floor or not right_floor)) or not center_floor
		var two_sided_cliff := (center_floor and not left_floor and not right_floor) or not center_floor
		_on_cliff = narrow_cliff
		var lo_lat := -24.0
		var hi_lat := 24.0
		var min_l := 64.0
		var min_r := 64.0
		var cliff_mask_ahead := 0
		var left_cliff_tight := false
		var right_cliff_tight := false
		if _plan_left.size() > 0:
			var end_k := mini(idx[-1], _plan_left.size() - 1)
			var wall_floor := half_w + 3.0
			for k in range(0, end_k + 1):
				if k < _plan_gap.size() and _plan_gap[k] > 0.5:
					continue
				var lk := _plan_left[k]
				var rk := _plan_right[k]
				if k < _plan_cliff.size():
					var cl_k := int(roundf(_plan_cliff[k]))
					cliff_mask_ahead |= cl_k
					if cl_k != 0:
						lk = maxf(lk, wall_floor)
						rk = maxf(rk, wall_floor)
				min_l = minf(min_l, lk)
				min_r = minf(min_r, rk)
			left_cliff_tight = cliff_mask_ahead == 1 and min_l < 44.0 and min_r > 40.0
			right_cliff_tight = cliff_mask_ahead == 2 and min_r < 44.0 and min_l > 40.0
			var l_pad := half_w + (13.0 if left_cliff_tight else 3.0)
			var r_pad := half_w + (13.0 if right_cliff_tight else 3.0)
			var raw_lo := -(min_l - l_pad)
			var raw_hi := min_r - r_pad
			if raw_lo <= raw_hi:
				lo_lat = clampf(raw_lo, -22.0, 18.0)
				hi_lat = clampf(raw_hi, -18.0, 22.0)
			else:
				var mid_tight := clampf(0.5 * (min_r - min_l), -18.0, 18.0)
				lo_lat = mid_tight
				hi_lat = mid_tight
		var one_sided_pinch := not narrow_cliff and minf(min_l, min_r) < 20.0 and maxf(min_l, min_r) > 36.0
		var asym_mid := clampf(0.5 * (lo_lat + hi_lat), -16.0, 16.0) if (lo_lat > 0.0 or hi_lat < 0.0) \
				else (clampf(0.5 * (lo_lat + hi_lat), -14.0, 14.0) if one_sided_pinch \
				else (clampf((hi_lat + lo_lat) * 0.25, -8.0, 8.0) if (absf(hi_lat + lo_lat) > 10.0 and not narrow_cliff) else 0.0))
		var road_mid := clampf(12.0 if left_cliff_tight else -12.0, lo_lat, hi_lat) if (left_cliff_tight or right_cliff_tight) else asym_mid
		_corr_mid = road_mid
		var safe_lat := clampf(lateral, minf(maxf(lo_lat, -24.0), hi_lat), maxf(minf(hi_lat, 24.0), lo_lat))
		if not launching and pod.surface_speed_factor < 0.95 and not _plan_trac.is_empty() and _plan_trac[0] >= 0.99:
			safe_lat = clampf(safe_lat, minf(maxf(lo_lat, -10.0), hi_lat), maxf(minf(hi_lat, 10.0), lo_lat))
		if launching:
			safe_lat = clampf(lateral, lo_lat, hi_lat)
		var fork_look := clampf(pod.speed_value * 0.68, 260.0, 560.0)
		var fork_aligning := _fork_dist < fork_look and _fork_bias_lat != 0.0 and not narrow_cliff
		if fork_aligning:
			safe_lat = clampf(_fork_bias_lat, minf(maxf(lo_lat, -20.0), hi_lat), maxf(minf(hi_lat, 20.0), lo_lat))
		var eff_gap_lat := minf(_gap, _prof_gap)
		var eff_gap_len_lat := _prof_gap_len if (_prof_gap <= _gap + 32.0 and _prof_gap < INF) else _gap_len
		var big_gap_lat := eff_gap_lat < INF and eff_gap_len_lat >= 64.0
		if (big_gap_lat and eff_gap_lat < maxf(pod.speed_value * 2.4, 700.0)) or eff_gap_lat < 260.0 or narrow_cliff:
			var gap_cap := 6.0 if (big_gap_lat and eff_gap_lat < maxf(pod.speed_value * 2.0, 560.0)) else 10.0
			var cap_lo := minf(maxf(lo_lat, -gap_cap), hi_lat)
			var cap_hi := maxf(minf(hi_lat, gap_cap), lo_lat)
			var pull_base := lerpf(_corr_mid, safe_lat, 0.25) if eff_gap_lat < maxf(pod.speed_value * 2.4, 700.0) else _corr_mid
			safe_lat = clampf(pull_base, cap_lo, cap_hi)
		var apex_blend := clampf((_race_t - 3.5) / 3.5, 0.0, 1.0)
		var apex_pref := road_mid
		var turn_right := 0.0
		var k_mid := clampi(int(pod.speed_value * 0.14 / STEP), 6, 16) if pro_lat else 6
		var k_far := mini(clampi(int(pod.speed_value * 0.32 / STEP), 14, 34), pts.size() - 1) if pro_lat else 14
		if not launching and not narrow_cliff and pts.size() > k_far and k_far > k_mid:
			var v0 := Vector3(pts[k_mid].x - pts[0].x, 0.0, pts[k_mid].z - pts[0].z)
			var v1 := Vector3(pts[k_far].x - pts[k_mid].x, 0.0, pts[k_far].z - pts[k_mid].z)
			if v0.length_squared() > 1.0 and v1.length_squared() > 1.0:
				var r0 := v0.normalized().cross(Vector3.UP)
				turn_right = v1.normalized().dot(r0)
				if absf(turn_right) > 0.10:
					if turn_right < -0.10:
						hi_lat = minf(hi_lat, maxf(12.0, lo_lat))
					elif turn_right > 0.10:
						lo_lat = maxf(lo_lat, minf(-12.0, hi_lat))
					if safe_lat * turn_right < 0.0:
						safe_lat = clampf(safe_lat, minf(maxf(lo_lat, -8.0), hi_lat), maxf(minf(hi_lat, 8.0), lo_lat))
		_traffic_ahead = INF
		_boxed_in = false
		_boxed_brake = false
		var near_traffic: Array[float] = []
		var far_traffic: Array[float] = []
		var barrier_traffic: Array[float] = []
		var close_ahead: Array[Vector4] = []
		var lane_pods: Array[Vector3] = []
		var behind_lim := -16.0
		var near_ahead := maxf(pod.speed_value * 0.45, 80.0)
		var dt := step_dt
		_ram_t -= dt
		_ram_roll -= dt
		# Self-preserving ram gates: sound pod, not burning/boosting/airborne/on cliff, clear straight, not just hit.
		var health_cap := lerpf(0.45, 0.25, caution) * (0.75 if pod.no_respawn else 1.0)
		var can_ram := _race_t >= 4.0 and not narrow_cliff and lo_lat < -16.0 and hi_lat > 16.0 \
				and worst < health_cap and not burning \
				and not pod.boosting and not pod.airborne and _limit > pod.speed_value * 1.55 \
				and _hazard > pod.speed_value * 1.3 and pod.vibration < 0.20
		var pods := get_pods_cached(pod.get_tree())
		if can_ram:
			var pack_near := 0
			for o: Pod in pods:
				if o == pod or o.dead or o.out or o.finished:
					continue
				var rel_p := o.global_position / Pod.UNIT - pts[0]
				if absf(rel_p.dot(fwd)) < 38.0 and absf(rel_p.dot(right) - lateral) < 30.0:
					pack_near += 1
					if pack_near > 1:
						can_ram = false
						break
		if not can_ram:
			_ram_t = 0.0
		var ram_at := INF
		var ram_side_dir := 0.0
		var ram_rel_v := 55.0 if tier == "master" else (65.0 if pod.no_respawn else 110.0)
		var max_k := pts.size() - 2
		for o: Pod in pods:
			if o == pod or o.dead or o.out or o.finished:
				continue
			var op := o.global_position / Pod.UNIT
			var rel := op - pts[0]
			var ahead := rel.dot(fwd)
			var side := rel.dot(right)
			if ahead > 15.0 and max_k >= 2 and rel.length_squared() < (reach + 40.0) * (reach + 40.0):
				var k_o := clampi(int(roundf(rel.length() / STEP)), 1, max_k)
				var s_fwd := pts[k_o + 1] - pts[k_o]
				s_fwd.y = 0.0
				if s_fwd.length_squared() > 0.01:
					s_fwd = s_fwd.normalized()
					var s_right := s_fwd.cross(Vector3.UP)
					var loc := op - pts[k_o]
					ahead = float(k_o) * STEP + loc.dot(s_fwd)
					side = loc.dot(s_right)
			var rel_v := absf(pod.speed_value - o.speed_value)
			# Sebulba AI uses his iconic flame vent when neck-and-neck on the right flank (single-player only).
			if pilot_id == 2 and not GameState.online and _race_t >= 4.0 and _flame_taps == 0 and pod.flame_attack_cooldown <= 0.0 \
					and absf(ahead) < 18.0 and absf(side) < 28.0 and rel_v < 140.0 and randf() < 0.30:
				_flame_taps = 2
				_flame_gap = 0
			if can_ram and _ram_roll <= 0.0 and _ram_t <= 0.0 and absf(ahead) < 15.0 \
					and absf(side) < 22.0 and rel_v < ram_rel_v:
				_ram_roll = 1.8
				var mass_ratio := pod.stats.bump_mass / maxf(o.stats.bump_mass, 1.0)
				# Heavy bruisers happily bully lighter pods; light pods respect heavier tanks.
				var chance := aggression * clampf(mass_ratio, 0.25, 1.35) * (0.45 if pod.no_respawn else 1.0)
				if randf() < chance:
					_ram = o
					_ram_t = 1.3
					rams += 1
			if o == _ram and _ram_t > 0.0 and can_ram and absf(ahead) < 20.0 and rel_v < (ram_rel_v + 10.0):
				ram_at = side
				ram_side_dir = signf(side - lateral)
				continue
			if ahead > 0.0 and ahead < reach:
				lane_pods.append(Vector3(side, ahead, pod.speed_value - o.speed_value))
			var close_v := pod.speed_value - o.speed_value
			var trf_stop := _brake_dist_to(pod, maxf(o.speed_value, 180.0))
			var close_reach := maxf(trf_stop * 1.1, maxf(close_v * close_v / 360.0 + close_v * 0.35, 85.0))
			if ahead > 0.0 and ahead < close_reach and close_v > 35.0:
				close_ahead.append(Vector4(side, ahead, close_v, o.speed_value))
			# Near pods hard-block their lane; distant slower pods only bias overtaking onto free lanes.
			var bar_ahead := maxf(pod.speed_value * 0.35, 90.0) if launching else maxf(pod.speed_value * 0.22, 65.0)
			if ahead > (-20.0 if launching else -18.0) and ahead < bar_ahead and absf(cur_lat - side) > 4.5:
				barrier_traffic.append(side)
			if ahead > behind_lim and ahead < near_ahead and (ahead < 28.0 or o.speed_value < pod.speed_value + 55.0):
				near_traffic.append(side)
			elif _race_t >= 1.2 and ahead >= near_ahead and ahead < reach and o.speed_value < pod.speed_value + 40.0:
				far_traffic.append(side)
		if ram_at != INF:
			# Controlled lateral nudge toward rival rather than a suicidal full-width whip.
			var off := clampf(clampf(ram_at, lateral - 4.5, lateral + 4.5), OFFSETS[-2], OFFSETS[-1])
			var third_blocked := false
			for x in near_traffic:
				if absf(x - off) < 13.0:
					third_blocked = true
					break
			var c := ck_pts[0]
			var past := off + (ram_side_dir if ram_side_dir != 0.0 else signf(off)) * (half_w + 4.5)
			if not third_blocked and not _blocked(space, mask, c, c + right * past, pod.up) \
					and not _blocked(space, mask, here, c + right * off, pod.up):
				lateral = off
				_dodge[1] = 0.0
				return
			_ram_t = 0.0
		var clear_road := near_traffic.is_empty() and far_traffic.is_empty()
		if not launching and not narrow_cliff and pts.size() > k_far and k_far > k_mid and absf(turn_right) > 0.10:
			if pro_lat and pod.surface_speed_factor >= 0.98 and (hi_lat - lo_lat) > 18.0 and _style_apex > 0.5 and absf(turn_right) > 0.12:
				var road_paved := _plan_trac.size() <= k_mid or _plan_trac[k_mid] >= 0.99
				var max_cut := 12.0 if road_paved else 6.0
				var inside_edge := minf(hi_lat - 6.0, max_cut) if turn_right > 0.0 else maxf(lo_lat + 6.0, -max_cut)
				if left_cliff_tight:
					inside_edge = maxf(inside_edge, 0.0)
				elif right_cliff_tight:
					inside_edge = minf(inside_edge, 0.0)
				var cut_w := clampf(absf(turn_right) * 1.6, 0.0, 1.0) * clampf(_style_apex / 11.0, 0.45, 1.0) * apex_blend * (1.0 if clear_road else 0.40)
				apex_pref = lerpf(road_mid, inside_edge, cut_w)
			elif not pod.no_respawn and lo_lat < -16.0 and hi_lat > 16.0 and _style_apex > 0.5 and absf(turn_right) > 0.14:
				var a_lo := 0.0 if left_cliff_tight else maxf(lo_lat + 6.0, -14.0)
				var a_hi := 0.0 if right_cliff_tight else minf(hi_lat - 6.0, 14.0)
				apex_pref = clampf(road_mid + turn_right * _style_apex * apex_blend, minf(a_lo, a_hi), maxf(a_lo, a_hi))
		var pref_lat := safe_lat
		if not launching and not narrow_cliff and not fork_aligning and eff_gap_lat >= 260.0:
			if absf(turn_right) > 0.10:
				pref_lat = lerpf(safe_lat * (0.5 if clear_road else 0.85), apex_pref, apex_blend if clear_road else apex_blend * 0.45)
			elif clear_road:
				pref_lat = lerpf(safe_lat, road_mid, 0.35)
		# Insertion sort by distance to preferred lane without lambda/array allocations.
		for k_i in range(1, off_n):
			var val := _cand_order[k_i]
			var d_val := absf(val - pref_lat)
			var j_s := k_i - 1
			while j_s >= 0 and absf(_cand_order[j_s] - pref_lat) > d_val:
				_cand_order[j_s + 1] = _cand_order[j_s]
				j_s -= 1
			_cand_order[j_s + 1] = val
		var best := lateral
		var best_free := -1.0
		var own_free := INF
		var found := false
		var center := -1.0
		var wide_pad := maxf(half_w - 5.0, 0.0)
		var clear_dist := 9.3 if launching else lerpf(11.5, 16.0 if pod.no_respawn else 14.5, clampf((_race_t - 4.5) / 5.0, 0.0, 1.0))
		clear_dist = clear_dist * lane_space + wide_pad
		_ck_floor.resize(ck_pts.size())
		if ck_pts.size() > 0:
			_ck_floor[0] = center_floor
			for m_f in range(1, ck_pts.size()):
				_ck_floor[m_f] = _has_floor(space, mask, ck_pts[m_f], pod.up)
		var soft_best := lateral
		var soft_score := 999
		var soft_found := false
		for off: float in _cand_order:
			if _race_t > 7.5 and cornering and absf(off) > 12.0 and (found or soft_found):
				break
			# Never pick a lane outside the scanned corridor ahead (walls, canyon edges, gaps).
			if off > hi_lat + 0.5 or off < lo_lat - 0.5:
				continue
			var clear := true
			var lane_clear := (8.8 if absf(off - cur_lat) < 3.5 else 11.5) if launching else clear_dist
			for x in near_traffic:
				if absf(x - off) < lane_clear:
					clear = false
					break
			if clear:
				for bx in barrier_traffic:
					if (off - bx) * (cur_lat - bx) < -1.0:
						clear = false
						break
			if not clear:
				continue
			var free := _path_free_cached(space, mask, pts, idx, ck_pts, here, off, pod.up, half_w, _ck_floor)
			if off == 0.0:
				center = free
			clear = free == INF
			if clear:
				var far_hits := 0
				var far_clear := clear_dist if launching else (clear_dist + 1.5)
				for fx in far_traffic:
					if absf(fx - off) < far_clear:
						far_hits += 1
				if far_hits == 0:
					best = off
					found = true
					break
				if not soft_found or far_hits < soft_score:
					soft_best = off
					soft_score = far_hits
					soft_found = true
				continue
			if own_free == INF:
				own_free = free
			if free > best_free:
				best_free = free
				best = off
		if not found and soft_found:
			best = soft_best
			found = true
		if not found and narrow_cliff:
			var mid_free := center if absf(_corr_mid) <= 0.1 else -1.0
			if mid_free < 0.0:
				mid_free = _path_free_cached(space, mask, pts, idx, ck_pts, here, _corr_mid, pod.up, half_w, _ck_floor)
			if mid_free == INF:
				best = _corr_mid
				found = true
		# Blocked on every offset and none much further free than its own: a face across the whole
		# way (a step, a crest under the pod after a jump) that no sidestep gets round.
		if not found and best_free < own_free + 20.0:
			best = lateral
		if (big_gap_lat and eff_gap_lat < maxf(pod.speed_value * 2.0, 560.0)):
			best = clampf(best, minf(maxf(lo_lat, -6.0), hi_lat), maxf(minf(hi_lat, 6.0), lo_lat))
		elif eff_gap_lat < 260.0:
			best = clampf(best, minf(maxf(lo_lat, -10.0), hi_lat), maxf(minf(hi_lat, 10.0), lo_lat))
		elif two_sided_cliff:
			best = clampf(best, minf(maxf(lo_lat, -6.0), hi_lat), maxf(minf(hi_lat, 6.0), lo_lat))
		best = clampf(best, lo_lat, hi_lat)
		var own_traffic_blocked := false
		for x in near_traffic:
			if absf(x - lateral) < clear_dist:
				own_traffic_blocked = true
				break
		var lat_step := (12.0 if own_free < INF else (7.5 if own_traffic_blocked else 4.5)) if launching \
				else (16.0 if own_free < INF else (13.0 if own_traffic_blocked else 6.5))
		lat_step *= _style_commit
		lateral = move_toward(lateral, best, lat_step)
		for lp: Vector3 in lane_pods:
			var blocks_best := absf(lp.x - best) < (13.5 if pod.no_respawn else 10.5)
			var blocks_now := absf(lp.x - cur_lat) < 10.5 and lp.y < (140.0 if pod.no_respawn else 55.0)
			var slow_enough := lp.z > (-25.0 if pod.no_respawn else (35.0 if (tier == "fast" or tier == "master") else 10.0)) or (not pod.no_respawn and lp.y < 75.0 and lp.z > 10.0)
			if (blocks_best or blocks_now) and slow_enough:
				_traffic_ahead = minf(_traffic_ahead, lp.y)
		var box_lat := (8.8 if launching else (11.5 if pod.no_respawn else 9.5)) + wide_pad
		for ca: Vector4 in close_ahead:
			var eff_box_lat := box_lat + (4.0 if ca.w < pod.speed_value * 0.55 else 0.0)
			var chosen_blocked := absf(ca.x - lateral) < eff_box_lat
			var best_blocked := absf(ca.x - best) < eff_box_lat
			var cur_blocked := absf(ca.x - cur_lat) < eff_box_lat
			if pod.no_respawn:
				if chosen_blocked or cur_blocked:
					_boxed_in = true
					var trf_bd_nr := _brake_dist_to(pod, maxf(ca.w, 180.0)) * 0.85
					var brake_d_nr := maxf(trf_bd_nr, maxf(ca.z * ca.z / 460.0 + ca.z * 0.22, 48.0))
					if ca.z > 65.0 and ca.y < brake_d_nr:
						_boxed_brake = true
			else:
				var no_bypass := (not found) or best_blocked
				if no_bypass and (chosen_blocked or cur_blocked):
					_boxed_in = true
					var brake_v := 110.0 if tier == "master" else (105.0 if tier == "fast" else 100.0)
					var trf_bd := _brake_dist_to(pod, maxf(ca.w, 180.0)) * 0.80
					var brake_d := maxf(trf_bd, maxf(ca.z * ca.z / 480.0 + ca.z * 0.22, 46.0))
					if ca.z > brake_v and ca.y < brake_d:
						_boxed_brake = true
				elif cur_blocked and ca.y < 52.0 and ca.z > 105.0:
					_boxed_in = true
					_boxed_brake = true
		# Only cap speed at HAZARD_SPEED when the chosen path itself is obstructed or we have not
		# yet settled onto a clear bypass lane; never brake on a clear overtake line just because off=0 is blocked.
		if found:
			var lane_haz_lim := minf(maxf(pod.speed_value * 0.38, 120.0), 260.0) if pro_lat else INF
			if absf(cur_lat - best) > 4.5:
				var cur_free := _path_free_cached(space, mask, pts, idx, ck_pts, here, clampf(cur_lat, -24.0, 24.0), pod.up, half_w, _ck_floor)
				if cur_free < lane_haz_lim:
					_hazard = cur_free
				else:
					_hazard = INF
			else:
				_hazard = INF
		else:
			if best_free >= 0.0 and best_free < INF:
				_hazard = best_free
			else:
				if absf(_corr_mid) > 0.1:
					_hazard = _path_free_cached(space, mask, pts, idx, ck_pts, here, _corr_mid, pod.up, half_w, _ck_floor)
				else:
					if center < 0.0:
						center = _path_free_cached(space, mask, pts, idx, ck_pts, here, 0.0, pod.up, half_w, _ck_floor)
					_hazard = center
		# An S-step of the sideways gap over the way to the first checkpoint bends by about 4Δ/d².
		# Only apply dodge curvature when actively dodging an obstacle or near traffic, never for
		# ordinary lateral re-centering on a clear runway.
		var idx_step := idx[1] if idx.size() > 1 else idx[0]
		var d := maxf(here.distance_to(pts[idx_step]), 105.0)
		_dodge[0] = d
		if own_free < INF or (own_traffic_blocked and absf(lateral - cur_lat) > 8.0):
			_dodge[1] = 4.0 * absf(lateral - cur_lat) / (d * d)
		else:
			_dodge[1] = 0.0

	static func _has_floor(space: PhysicsDirectSpaceState3D, mask: int, p: Vector3, up: Vector3) -> bool:
		_ray_q.collision_mask = mask
		_ray_q.from = (p + up * 14.0) * Pod.UNIT
		_ray_q.to = (p - up * 28.0) * Pod.UNIT
		var hit := space.intersect_ray(_ray_q)
		return not hit.is_empty() and (hit.normal as Vector3).dot(up) > 0.35

	static func _path_free_cached(space: PhysicsDirectSpaceState3D, mask: int, pts: PackedVector3Array,
			idx: Array[int], ck_pts: PackedVector3Array, here: Vector3, off: float,
			up := Vector3.UP, half_w := CLEAR, ck_floor: Array[bool] = []) -> float:
		var free := 0.0
		var from := here
		for m_i in idx.size():
			var k := idx[m_i]
			var c := ck_pts[m_i]
			var r := (pts[k + 1] - pts[k]).cross(Vector3.UP).normalized()
			var p := c + r * off
			var has_c := ck_floor[m_i] if m_i < ck_floor.size() else _has_floor(space, mask, c, up)
			if absf(off) > 0.5 and has_c and not _has_floor(space, mask, p, up):
				return free
			if _blocked(space, mask, c, p + r * signf(off) * half_w, up) or _blocked(space, mask, from, p, up) \
					or _blocked(space, mask, from + up * TOP, p + up * TOP, up) \
					or _blocked(space, mask, from + r * half_w, p + r * half_w, up) \
					or _blocked(space, mask, from - r * half_w, p - r * half_w, up):
				return free
			free += from.distance_to(p)
			from = p
		return INF

	## Way along the path at lateral offset off that is free of faces, INF if all of it is.
	static func _path_free(space: PhysicsDirectSpaceState3D, mask: int, pts: PackedVector3Array,
			idx: Array[int], here: Vector3, h: float, clearance: float, off: float,
			up := Vector3.UP, half_w := CLEAR) -> float:
		var free := 0.0
		var from := here
		for k in idx:
			var c := _ray_point(space, mask, pts[k], h, clearance)
			var r := (pts[k + 1] - pts[k]).cross(Vector3.UP).normalized()
			var p := c + r * off
			# The pod is wider than a ray: the path is checked along both its flanks too.
			# A second ray over the pod's middle catches low hanging edges the hover bobs into.
			if _blocked(space, mask, c, p + r * signf(off) * half_w, up) or _blocked(space, mask, from, p, up) \
					or _blocked(space, mask, from + up * TOP, p + up * TOP, up) \
					or _blocked(space, mask, from + r * half_w, p + r * half_w, up) \
					or _blocked(space, mask, from - r * half_w, p - r * half_w, up):
				return free
			free += from.distance_to(p)
			from = p
		return INF

	## Where a ray towards line point q aims: at the pod's height over the line, or, with the pod
	## well below a line that flies over the ground, at its own clearance over the ground under q;
	## else the rays climb with the line into the slope the pod drives up.
	## Probes the real road surface under line point q so rays neither fly over deep valleys
	## nor dip underground where the spline approaches the road ahead.
	static func _ray_point(space: PhysicsDirectSpaceState3D, mask: int, q: Vector3, h: float,
			clearance: float) -> Vector3:
		if h > 10.0 or clearance > 35.0:
			return q + Vector3.UP * h
		_ray_q.collision_mask = mask
		_ray_q.from = (q + Vector3.UP * clampf(h + 8.0, 2.0, 14.0)) * Pod.UNIT
		_ray_q.to = (q + Vector3.UP * minf(h - 70.0, -90.0)) * Pod.UNIT
		var hit := space.intersect_ray(_ray_q)
		if hit.is_empty() or (hit.normal as Vector3).y <= 0.35:
			return q + Vector3.UP * h
		return hit.position / Pod.UNIT + Vector3.UP * clampf(clearance, 4.0, 9.0)

	static func _blocked(space: PhysicsDirectSpaceState3D, mask: int, a: Vector3, b: Vector3,
			up := Vector3.UP) -> bool:
		if a.distance_squared_to(b) < 1.0:
			return false
		_ray_q.collision_mask = mask
		_ray_q.from = a * Pod.UNIT
		_ray_q.to = b * Pod.UNIT
		var hit := space.intersect_ray(_ray_q)
		# Judge the face relative to the current road. A steep chute or magnet road can itself
		# have a low world-Y normal; treating it as a wall makes every lane appear blocked.
		# 0.72 matches the corridor scanner and wall reflex: a drivable ramp face is not a wall.
		if hit.is_empty():
			return false
		var n: Vector3 = hit.normal
		return absf(n.dot(up)) < 0.72 and n.y < 0.72

	func _line_point() -> Vector3:
		return _own.point()

	## The line ahead from the pod's own cursor, a point every STEP units.
	func _sample(_pod: Pod, horizon: float) -> PackedVector3Array:
		var est := int(horizon / STEP) + 8
		if _plan_pts.size() < est:
			_plan_pts.resize(est)
			_plan_n0.resize(est)
			_plan_n1.resize(est)
			_plan_sd.resize(est)
		var c := _own.copy()
		c.normalize()
		var out_n := 0
		_plan_pts[0] = c.point()
		_plan_n0[0] = c.n0
		_plan_n1[0] = c.n1
		_plan_sd[0] = 0.0
		out_n = 1
		var first_sd_set := false
		var run := 0.0
		var next_distance := STEP
		for segment_index in 8000:
			var cached := _sample_segment(c)
			var times: PackedFloat32Array = cached[0]
			var line: PackedVector3Array = cached[1]
			var distances: PackedFloat32Array = cached[2]
			var index := 0
			var start_distance := 0.0
			if segment_index == 0:
				index = mini(times.bsearch(c.t, false), times.size() - 1)
				# Start at the actual cursor, including the fractional first polyline edge.
				start_distance = distances[index] - c.point().distance_to(line[index])
			if not first_sd_set:
				_plan_sd[0] = maxf(start_distance, 0.0)
				first_sd_set = true
			next_distance += start_distance
			var length := distances[-1]
			var d_sz := distances.size()
			var sn0 := c.n0
			var sn1 := c.n1
			while next_distance <= length:
				while index + 1 < d_sz and distances[index] < next_distance:
					index += 1
				var before := maxi(index - 1, 0)
				var d_idx := distances[index]
				var d_bef := distances[before]
				var edge := d_idx - d_bef
				var fraction := clampf((next_distance - d_bef) / edge, 0.0, 1.0) if edge > 0.00001 else 0.0
				if out_n >= _plan_pts.size():
					var grow := _plan_pts.size() + 64
					_plan_pts.resize(grow)
					_plan_n0.resize(grow)
					_plan_n1.resize(grow)
					_plan_sd.resize(grow)
				_plan_pts[out_n] = line[before].lerp(line[index], fraction)
				_plan_n0[out_n] = sn0
				_plan_n1[out_n] = sn1
				_plan_sd[out_n] = next_distance
				out_n += 1
				run += STEP
				if run >= horizon:
					_plan_pts.resize(out_n)
					_plan_n0.resize(out_n)
					_plan_n1.resize(out_n)
					_plan_sd.resize(out_n)
					return _plan_pts
				next_distance += STEP
			next_distance -= length
			c.t = 1.0
			c.normalize()
			if c.at_end:
				break
		_plan_pts.resize(out_n)
		_plan_n0.resize(out_n)
		_plan_n1.resize(out_n)
		_plan_sd.resize(out_n)
		return _plan_pts

	static func _ensure_seg_cache(track: Track) -> void:
		if _profile_track == null or _profile_track.get_ref() != track or _profile_mirrored != track.mirrored:
			_profile_track = weakref(track)
			_profile_mirrored = track.mirrored
			_seg_profiles.clear()
			_seg_8u.clear()
			_seg_prof_8u.clear()

	static func _sample_segment_8u(n0: int, n1: int, track: Track) -> Array:
		_ensure_seg_cache(track)
		var key := Vector2i(n0, n1)
		var existing: Variant = _seg_8u.get(key)
		if existing != null:
			return existing
		var tmp := SplineCursor.new(track)
		tmp.n0 = n0
		tmp.n1 = n1
		var cached := _sample_segment(tmp)
		var line: PackedVector3Array = cached[1]
		var distances: PackedFloat32Array = cached[2]
		var seg_len := distances[-1] if not distances.is_empty() else 0.0
		var d_sz := distances.size()
		var pts_8 := PackedVector3Array()
		var sd_8 := PackedFloat32Array()
		var est := int(seg_len / STEP) + 2
		pts_8.resize(est)
		sd_8.resize(est)
		var out_n := 0
		var idx := 0
		var d_at := 0.0
		while d_at <= seg_len + 0.001:
			while idx + 1 < d_sz and distances[idx] < d_at:
				idx += 1
			var before := maxi(idx - 1, 0)
			var d_idx := distances[idx]
			var d_bef := distances[before]
			var edge := d_idx - d_bef
			var frac := clampf((d_at - d_bef) / edge, 0.0, 1.0) if edge > 0.00001 else 0.0
			if out_n >= pts_8.size():
				pts_8.resize(out_n + 8)
				sd_8.resize(out_n + 8)
			pts_8[out_n] = line[before].lerp(line[idx], frac)
			sd_8[out_n] = d_at
			out_n += 1
			d_at += STEP
		pts_8.resize(out_n)
		sd_8.resize(out_n)
		var res := [pts_8, sd_8, seg_len]
		_seg_8u[key] = res
		return res

	static func _segment_profile_8u(n0: int, n1: int, track: Track, space: PhysicsDirectSpaceState3D, mask: int) -> Array:
		_ensure_seg_cache(track)
		var key := Vector3i(n0, n1, mask)
		var existing: Variant = _seg_prof_8u.get(key)
		if existing != null:
			return existing
		var s8 := _sample_segment_8u(n0, n1, track)
		var sd_8: PackedFloat32Array = s8[1]
		var n := sd_8.size()
		var prof := _segment_profile(n0, n1, track, space, mask)
		var dists: PackedFloat32Array = prof[0]
		var p_l: PackedFloat32Array = prof[1]
		var p_r: PackedFloat32Array = prof[2]
		var p_cl: PackedFloat32Array = prof[3]
		var p_g: PackedFloat32Array = prof[4]
		var p_gr: PackedFloat32Array = prof[5]
		var p_tr: PackedFloat32Array = prof[6]
		var prof_len := dists.size() - 1
		var pg_last := p_gr.size() - 1
		var l8 := PackedFloat32Array(); l8.resize(n)
		var r8 := PackedFloat32Array(); r8.resize(n)
		var cl8 := PackedFloat32Array(); cl8.resize(n)
		var g8 := PackedFloat32Array(); g8.resize(n)
		var gr8 := PackedFloat32Array(); gr8.resize(n)
		var tr8 := PackedFloat32Array(); tr8.resize(n)
		var has_gap := false
		var idx := 0
		for k in n:
			var sd_k := sd_8[k]
			while idx < prof_len and dists[idx + 1] > dists[idx] and dists[idx + 1] + dists[idx] < sd_k * 2.0:
				idx += 1
			var gv := p_g[idx]
			if gv > 0.5:
				has_gap = true
			l8[k] = p_l[idx]
			r8[k] = p_r[idx]
			cl8[k] = p_cl[idx]
			g8[k] = gv
			var pidx := idx if idx <= pg_last else pg_last
			gr8[k] = p_gr[pidx]
			tr8[k] = p_tr[pidx]
		var res := [l8, r8, cl8, g8, gr8, tr8, has_gap]
		_seg_prof_8u[key] = res
		return res

	func _sample_and_profile(pod: Pod, horizon: float) -> void:
		_prof_gap = INF
		_prof_gap_len = 0.0
		_prof_gap_drop = 0.0
		_plan_start_err = 0.0
		_plan_pts.clear()
		var use_prof := not (pod.zon or pod.zoff) and pod.is_inside_tree() and pod.get_world_3d() != null \
				and pod.track != null and pod.track.node_count > 0
		if use_prof:
			_plan_left.clear()
			_plan_right.clear()
			_plan_cliff.clear()
			_plan_gap.clear()
			_plan_grip.clear()
			_plan_trac.clear()
		else:
			_plan_left.resize(0)
			_plan_right.resize(0)
			_plan_cliff.resize(0)
			_plan_gap.resize(0)
			_plan_grip.resize(0)
			_plan_trac.resize(0)
		var space: PhysicsDirectSpaceState3D = pod.get_world_3d().direct_space_state if use_prof else null
		var mask := pod.track.collision_mask_for(pod.collision_toggles) if use_prof else 0
		var max_n := int(horizon / STEP) + 2
		var c := _own.copy()
		c.normalize()
		var any_gap := false
		for segment_index in 8000:
			var sn0 := c.n0
			var sn1 := c.n1
			var s8 := _sample_segment_8u(sn0, sn1, pod.track)
			var pts_8: PackedVector3Array = s8[0]
			var seg_n := pts_8.size()
			var i0 := 0
			if segment_index == 0:
				var cached := _sample_segment(c)
				var times: PackedFloat32Array = cached[0]
				var line: PackedVector3Array = cached[1]
				var distances: PackedFloat32Array = cached[2]
				var index := mini(times.bsearch(c.t, false), times.size() - 1)
				var start_d := maxf(distances[index] - c.point().distance_to(line[index]), 0.0)
				i0 = clampi(int(roundf(start_d / STEP)), 0, seg_n - 1)
				_plan_start_err = (start_d - float(i0) * STEP) / STEP
			elif seg_n > 0 and _plan_pts.size() > 0 and _plan_pts[-1].distance_squared_to(pts_8[0]) < 16.0:
				i0 = 1
			var take := mini(seg_n - i0, max_n - _plan_pts.size())
			if take > 0:
				var full := (i0 == 0 and take == seg_n)
				var i1 := i0 + take
				_plan_pts.append_array(pts_8 if full else pts_8.slice(i0, i1))
				if use_prof:
					var p8 := _segment_profile_8u(sn0, sn1, pod.track, space, mask)
					if bool(p8[6]):
						any_gap = true
					_plan_left.append_array((p8[0] as PackedFloat32Array) if full else (p8[0] as PackedFloat32Array).slice(i0, i1))
					_plan_right.append_array((p8[1] as PackedFloat32Array) if full else (p8[1] as PackedFloat32Array).slice(i0, i1))
					_plan_cliff.append_array((p8[2] as PackedFloat32Array) if full else (p8[2] as PackedFloat32Array).slice(i0, i1))
					_plan_gap.append_array((p8[3] as PackedFloat32Array) if full else (p8[3] as PackedFloat32Array).slice(i0, i1))
					_plan_grip.append_array((p8[4] as PackedFloat32Array) if full else (p8[4] as PackedFloat32Array).slice(i0, i1))
					_plan_trac.append_array((p8[5] as PackedFloat32Array) if full else (p8[5] as PackedFloat32Array).slice(i0, i1))
			if _plan_pts.size() >= max_n:
				break
			c.t = 1.0
			c.normalize()
			if c.at_end:
				break
		if any_gap:
			var n := _plan_gap.size()
			var prof_gap_done := false
			var gap_start_y := 0.0
			for k in n:
				var g := _plan_gap[k]
				if g > 0.5:
					if k > 0 and _prof_gap == INF:
						_prof_gap = float(k) * STEP
						gap_start_y = _plan_pts[k - 1].y
					if _prof_gap != INF:
						_prof_gap_len += STEP
				elif _prof_gap != INF:
					_prof_gap_drop = gap_start_y - _plan_pts[k].y
					prof_gap_done = true
					break
			if _prof_gap != INF and not prof_gap_done and n > 0:
				_prof_gap_drop = gap_start_y - _plan_pts[n - 1].y
			if _prof_gap == INF and n > 0 and _plan_gap[0] > 0.5:
				_prof_gap = 0.0
				var end_k := 0
				for k_g in n:
					if _plan_gap[k_g] > 0.5:
						_prof_gap_len += STEP
						end_k = k_g + 1
					else:
						end_k = k_g
						break
				_prof_gap_drop = _plan_pts[0].y - _plan_pts[mini(end_k, n - 1)].y

	## Lazy per-segment geometric corridor scanner shared across all racers for the active track.
	static func _segment_profile(c_n0: int, c_n1: int, track: Track, space: PhysicsDirectSpaceState3D, mask: int) -> Array:
		_ensure_seg_cache(track)
		var key := Vector3i(c_n0, c_n1, mask)
		if _seg_profiles.has(key):
			return _seg_profiles[key]
		var tmp := SplineCursor.new(track)
		tmp.n0 = c_n0
		tmp.n1 = c_n1
		var cached := _sample_segment(tmp)
		var line: PackedVector3Array = cached[1]
		var distances: PackedFloat32Array = cached[2]
		var seg_len := distances[-1] if not distances.is_empty() else 0.0
		var dists := PackedFloat32Array()
		var left_c := PackedFloat32Array()
		var right_c := PackedFloat32Array()
		var cliff := PackedFloat32Array()
		var gap := PackedFloat32Array()
		var p_grip := PackedFloat32Array()
		var p_trac := PackedFloat32Array()
		var all_mask := track.collision_mask_for(-1)
		var d_at := 0.0
		var have_prev_road := false
		var prev_road_y := 0.0
		var in_trench := false
		var trench_entry_y := 0.0
		for _s in 2000:
			var sd := minf(d_at, seg_len)
			var idx := distances.bsearch(sd)
			var before := maxi(idx - 1, 0)
			var edge := distances[idx] - distances[before] if idx < distances.size() else 0.0
			var frac := (sd - distances[before]) / edge if edge > 0.00001 else 0.0
			var p := line[before].lerp(line[idx], clampf(frac, 0.0, 1.0)) if idx < line.size() else track.node_pos[c_n0]
			var i1 := clampi(idx, 1, maxi(line.size() - 1, 1))
			var seg_v := (line[i1] - line[i1 - 1]) if line.size() >= 2 else (track.node_pos[c_n1] - track.node_pos[c_n0])
			seg_v.y = 0.0
			var fwd := seg_v.normalized() if seg_v.length_squared() > 1e-4 else Vector3.FORWARD
			var right := fwd.cross(Vector3.UP)
			_ray_q.collision_mask = mask
			_ray_q.from = (p + Vector3.UP * 12.0) * Pod.UNIT
			_ray_q.to = (p - Vector3.UP * 220.0) * Pod.UNIT
			var fl := space.intersect_ray(_ray_q)
			if fl.is_empty() and all_mask != mask:
				# Future un-toggled zone stretches ahead still have real road geometry; retry with all layers.
				_ray_q.collision_mask = all_mask
				fl = space.intersect_ray(_ray_q)
			# A ray straight down from the line can hit the side face of an overhead ramp,
			# bridge or arch before reaching the drivable road below. Skip those non-floor
			# faces unless they are marked as a fall/pit surface.
			var skip_hits := 0
			while not fl.is_empty() and skip_hits < 6:
				var hit_mesh := track.mesh_of(fl)
				var hit_react := 0
				if hit_mesh >= 0 and hit_mesh < track.mesh_reaction.size():
					hit_react = int(track.mesh_reaction[hit_mesh])
				var hit_ny := (fl.normal as Vector3).y
				if hit_ny > 0.35 or (hit_react & 0x4000) != 0:
					break
				var hit_down := (fl.position as Vector3) / Pod.UNIT
				var bottom := p.y - 220.0
				if hit_down.y <= bottom + 0.5:
					fl = {}
					break
				_ray_q.from = Vector3(p.x, hit_down.y - 0.5, p.z) * Pod.UNIT
				fl = space.intersect_ray(_ray_q)
				skip_hits += 1
			var fl_mesh := track.mesh_of(fl) if not fl.is_empty() else -1
			var fl_react := 0
			if fl_mesh >= 0 and fl_mesh < track.mesh_reaction.size():
				fl_react = int(track.mesh_reaction[fl_mesh])
			var fl_normal_y := (fl.normal as Vector3).y if not fl.is_empty() else 0.0
			var fl_drop := p.y - (fl.position as Vector3).y / Pod.UNIT if not fl.is_empty() else INF
			var fl_road_y := (fl.position as Vector3).y / Pod.UNIT if not fl.is_empty() else 0.0
			if not fl.is_empty() and (fl_react & 0x4000) == 0:
				if not in_trench and have_prev_road and (prev_road_y - fl_road_y) > 28.0 and fl_drop > 35.0:
					in_trench = true
					trench_entry_y = prev_road_y
				elif in_trench and (fl_drop <= 30.0 or fl_road_y >= trench_entry_y - 22.0):
					in_trench = false
			# A real gap has no floor at all, a fall/pit floor, or a steep face far below the
			# line, or an abrupt trench drop. A flat road under a spline that floats smoothly
			# above it (canyon chutes, elevated guide lines) is still drivable ground, not a jump.
			var floorless := fl.is_empty() or (fl_react & 0x4000) != 0 \
					or (fl_drop > 55.0 and fl_normal_y <= 0.72) or in_trench
			if floorless:
				dists.append(sd)
				left_c.append(16.0)
				right_c.append(16.0)
				cliff.append(0.0)
				gap.append(1.0)
				p_grip.append(1.0)
				p_trac.append(1.0)
			else:
				var ground_mesh := track.mesh_of(fl)
				var g_skid := 1.0
				var g_trac := 1.0
				if ground_mesh >= 0 and ground_mesh < track.mesh_reaction.size():
					var gr := int(track.mesh_reaction[ground_mesh])
					if gr & 0x20:
						g_skid = 0.2
					if gr & 0x10:
						g_trac = 0.1
					elif gr & 0x8:
						g_trac = 0.75
				var road_y := (fl.position as Vector3).y / Pod.UNIT
				prev_road_y = road_y
				have_prev_road = true
				var o := Vector3(p.x, road_y + 6.0, p.z)
				var w_l := 64.0
				_ray_q.from = o * Pod.UNIT
				_ray_q.to = (o - right * 64.0) * Pod.UNIT
				var hl := space.intersect_ray(_ray_q)
				if not hl.is_empty() and absf((hl.normal as Vector3).y) < 0.72:
					w_l = o.distance_to((hl.position as Vector3) / Pod.UNIT)
				var w_r := 64.0
				_ray_q.from = o * Pod.UNIT
				_ray_q.to = (o + right * 64.0) * Pod.UNIT
				var hr := space.intersect_ray(_ray_q)
				if not hr.is_empty() and absf((hr.normal as Vector3).y) < 0.72:
					w_r = o.distance_to((hr.position as Vector3) / Pod.UNIT)
				# Ignore momentarily closed animated gates so dynamic doors do not lock the static corridor width.
				var is_fg_seg := track.is_floodgate_node(c_n0) or track.is_floodgate_node(c_n1)
				if (w_l < 4.5 and w_r < 4.5) or (is_fg_seg and (w_l < 14.0 or w_r < 14.0)):
					w_l = maxf(w_l, 22.0)
					w_r = maxf(w_r, 22.0)
				var cliff_bits := 0
				# A wall-less side can still be a bank/drop-off edge: scan the shoulder and cap
				# the corridor where the ground falls clearly below the road surface.
				if not is_fg_seg:
					for side: float in [-1.0, 1.0]:
						if (side < 0.0 and w_l < 63.0) or (side > 0.0 and w_r < 63.0):
							continue
						for off: float in [22.0, 34.0, 48.0, 60.0]:
							var sp := o + right * side * off
							_ray_q.from = (sp + Vector3.UP * 6.0) * Pod.UNIT
							_ray_q.to = (sp - Vector3.UP * 38.0) * Pod.UNIT
							var eh := space.intersect_ray(_ray_q)
							var drop_bad := eh.is_empty() or (eh.normal as Vector3).y <= 0.35
							if not drop_bad:
								drop_bad = road_y - (eh.position as Vector3).y / Pod.UNIT > 12.0
							if drop_bad:
								if side < 0.0:
									w_l = minf(w_l, off)
									cliff_bits |= 1
								else:
									w_r = minf(w_r, off)
									cliff_bits |= 2
								break
					var probe_l := minf(w_l * 0.85, 18.0)
					_ray_q.from = (o - right * probe_l + Vector3.UP * 6.0) * Pod.UNIT
					_ray_q.to = (o - right * probe_l - Vector3.UP * 38.0) * Pod.UNIT
					var cfl := space.intersect_ray(_ray_q)
					if cfl.is_empty() or (cfl.normal as Vector3).y <= 0.35:
						cliff_bits |= 1
						w_l = minf(w_l, 8.0)
						_ray_q.from = (o - right * 10.0 + Vector3.UP * 6.0) * Pod.UNIT
						_ray_q.to = (o - right * 10.0 - Vector3.UP * 38.0) * Pod.UNIT
						var cfl2 := space.intersect_ray(_ray_q)
						if cfl2.is_empty() or (cfl2.normal as Vector3).y <= 0.35:
							w_l = minf(w_l, 4.0)
					var probe_r := minf(w_r * 0.85, 18.0)
					_ray_q.from = (o + right * probe_r + Vector3.UP * 6.0) * Pod.UNIT
					_ray_q.to = (o + right * probe_r - Vector3.UP * 38.0) * Pod.UNIT
					var cfr := space.intersect_ray(_ray_q)
					if cfr.is_empty() or (cfr.normal as Vector3).y <= 0.35:
						cliff_bits |= 2
						w_r = minf(w_r, 8.0)
						_ray_q.from = (o + right * 10.0 + Vector3.UP * 6.0) * Pod.UNIT
						_ray_q.to = (o + right * 10.0 - Vector3.UP * 38.0) * Pod.UNIT
						var cfr2 := space.intersect_ray(_ray_q)
						if cfr2.is_empty() or (cfr2.normal as Vector3).y <= 0.35:
							w_r = minf(w_r, 4.0)
				dists.append(sd)
				left_c.append(w_l)
				right_c.append(w_r)
				cliff.append(float(cliff_bits))
				gap.append(0.0)
				p_grip.append(g_skid)
				p_trac.append(g_trac)
			if d_at >= seg_len:
				break
			d_at += PROF_STEP
		var prof := [dists, left_c, right_c, cliff, gap, p_grip, p_trac]
		_seg_profiles[key] = prof
		return prof

	func _fill_plan_profile(pod: Pod) -> void:
		_prof_gap = INF
		_prof_gap_len = 0.0
		_prof_gap_drop = 0.0
		var n := _plan_pts.size()
		if n <= 0 or _plan_n0.size() != n or not pod.is_inside_tree() or pod.get_world_3d() == null \
				or pod.track == null or pod.track.node_count <= 0 or pod.zon or pod.zoff:
			_plan_left.resize(0)
			_plan_right.resize(0)
			_plan_cliff.resize(0)
			_plan_gap.resize(0)
			_plan_grip.resize(0)
			_plan_trac.resize(0)
			return
		var space := pod.get_world_3d().direct_space_state
		var mask := pod.track.collision_mask_for(pod.collision_toggles)
		_plan_left.resize(n)
		_plan_right.resize(n)
		_plan_cliff.resize(n)
		_plan_gap.resize(n)
		_plan_grip.resize(n)
		_plan_trac.resize(n)
		var last_n0 := -1
		var last_n1 := -1
		var dists := PackedFloat32Array()
		var p_l := PackedFloat32Array()
		var p_r := PackedFloat32Array()
		var p_cl := PackedFloat32Array()
		var p_g := PackedFloat32Array()
		var p_gr := PackedFloat32Array()
		var p_tr := PackedFloat32Array()
		var prof_len := 0
		var pg_last := 0
		var idx := 0
		var prof_gap_done := false
		var gap_start_y := 0.0
		var inv_step := 1.0 / PROF_STEP
		for k in n:
			var sn0 := _plan_n0[k]
			var sn1 := _plan_n1[k]
			var sd_k := _plan_sd[k]
			if sn0 != last_n0 or sn1 != last_n1:
				last_n0 = sn0
				last_n1 = sn1
				var prof := _segment_profile(sn0, sn1, pod.track, space, mask)
				dists = prof[0]
				p_l = prof[1]
				p_r = prof[2]
				p_cl = prof[3]
				p_g = prof[4]
				p_gr = prof[5]
				p_tr = prof[6]
				prof_len = dists.size() - 1
				pg_last = p_gr.size() - 1
				idx = clampi(int(roundf(sd_k * inv_step)), 0, prof_len)
				while idx > 0 and dists[idx] + dists[idx - 1] > sd_k * 2.0:
					idx -= 1
			while idx < prof_len and dists[idx + 1] > dists[idx] and dists[idx + 1] + dists[idx] < sd_k * 2.0:
				idx += 1
			var g := p_g[idx]
			_plan_left[k] = p_l[idx]
			_plan_right[k] = p_r[idx]
			_plan_cliff[k] = p_cl[idx]
			_plan_gap[k] = g
			var pidx := idx if idx <= pg_last else pg_last
			_plan_grip[k] = p_gr[pidx]
			_plan_trac[k] = p_tr[pidx]
			if not prof_gap_done:
				if g > 0.5:
					if k > 0 and _prof_gap == INF:
						_prof_gap = float(k) * STEP
						gap_start_y = _plan_pts[k - 1].y
					if _prof_gap != INF:
						_prof_gap_len += STEP
				elif _prof_gap != INF:
					_prof_gap_drop = gap_start_y - _plan_pts[k].y
					prof_gap_done = true
		if _prof_gap != INF and not prof_gap_done and n > 0:
			_prof_gap_drop = gap_start_y - _plan_pts[n - 1].y
		# A profile that starts inside a floor-less stretch still needs its run length.
		if _prof_gap == INF and n > 0 and _plan_gap.size() > 0 and _plan_gap[0] > 0.5:
			_prof_gap = 0.0
			var end_k := 0
			for k_g in n:
				if _plan_gap[k_g] > 0.5:
					_prof_gap_len += STEP
					end_k = k_g + 1
				else:
					end_k = k_g
					break
			_prof_gap_drop = _plan_pts[0].y - _plan_pts[mini(end_k, n - 1)].y

	static func _sample_segment(c: SplineCursor) -> Array:
		if _sample_track == null or _sample_track.get_ref() != c.track:
			_sample_track = weakref(c.track)
			_sample_segments.clear()
		var key := Vector2i(c.n0, c.n1)
		if _sample_segments.has(key):
			return _sample_segments[key]
		var times := PackedFloat32Array([0.0])
		var line := PackedVector3Array([c.track.node_pos[c.n0]])
		var distances := PackedFloat32Array([0.0])
		var at := 0.0
		var length := 0.0
		for subdivision in 100000:
			var derivative := c._tangent(at).length()
			at = minf(at + clampf(STEP * 0.125 / maxf(derivative, 1.0), 0.00001, 0.05), 1.0)
			var point := c.track.node_pos[c.n0].bezier_interpolate(c.track.node_h2[c.n0],
					c.track.node_h1[c.n1], c.track.node_pos[c.n1], at)
			length += line[-1].distance_to(point)
			times.append(at)
			line.append(point)
			distances.append(length)
			if at >= 1.0:
				break
		var result := [times, line, distances]
		_sample_segments[key] = result
		return result

	## True if full throttle (or active boost when `boosting_wait` is true) for `wait` s, then the
	## air brake, overshoots any corner limit. Speed from the pod's thrust model:
	## v = a * max / (accel + a), the boost part decaying.
	func _violates(pod: Pod, dist: PackedFloat32Array, lim: PackedFloat32Array, wait: float, bv: float,
			boosting_wait := false) -> bool:
		# The thrust accumulator can stay high while a hill or wall has stopped the pod.
		# Braking that stalled accumulator keeps the racer sliding backward indefinitely.
		if pod.speed_value < 80.0:
			return false
		var st := pod.stats
		var max_spd := st.max_speed
		var accel_s := st.acceleration
		var air_brk := st.air_brake
		var bst_thr := st.boost_thrust
		var is_gnd := pod.ground_dist < 15.0
		var sf := pod.surface_speed_factor if is_gnd else 1.0
		var sb := pod.surface_speed_bonus
		var a := pod.accel_thrust
		var v0_flat := (a * max_spd / (accel_s + a)) * sf + sb + (bv * bst_thr / (bv + 0.33) if bv > 0.001 else 0.0)
		var slope_extra := clampf(pod.speed_value - v0_flat, 0.0, 260.0)
		var tm_boost := (0.48 if pod.no_respawn else (0.74 if tier == "master" else (0.70 if tier == "fast" else (0.58 if tier == "average" else 0.54)))) if boosting_wait else 1.0
		var v_cap := (max_spd + (bst_thr if (boosting_wait or bv > 0.001) else 0.0)) * sf + sb + slope_extra
		if _limit * tm_boost >= v_cap:
			return false
		var thr_rate := 1.5 * 1.32 if pod.pitch > 0.2 else 1.5
		var s := 0.0
		var t := 0.0
		var k := 0
		var lim_sz := lim.size()
		var dt1 := 1.0 / 30.0
		var r_a1 := air_brk / (air_brk + 33.333336 * dt1)
		var r_b1 := 5.0 / (5.0 + 33.333336 * dt1)
		var dt2 := 1.0 / 12.0
		var r_a2 := pow(r_a1, 2.5)
		var r_b2 := pow(r_b1, 2.5)
		var r_sl2 := pow(0.82, 2.5)
		while k < lim_sz and t < 8.0:
			var step_dt := dt1 if t < 1.2 else dt2
			var in_boost := boosting_wait and t < wait
			if t < wait:
				if in_boost:
					a += step_dt * 4.0
					bv += 1.5 * step_dt
				else:
					a += step_dt * thr_rate
			elif t < 1.2:
				a *= r_a1
				bv *= r_b1
				slope_extra *= 0.82
			else:
				a *= r_a2
				bv *= r_b2
				slope_extra *= r_sl2
			var v := (a * max_spd / (accel_s + a)) * sf + sb + (bv * bst_thr / (bv + 0.33) if bv > 0.001 else 0.0) + slope_extra
			s += v * step_dt
			t += step_dt
			var turn_mult := tm_boost if in_boost else 1.0
			while k < lim_sz and dist[k] <= s:
				if v > lim[k] * turn_mult:
					return true
				k += 1
			if v < 100.0:
				break
		return false
