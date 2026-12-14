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
	var branch := 0                      # original tracks: which link to take at forks
	var lateral := 0.0                   # units right of the center line to aim at
	var _own: SplineCursor               # follows the pod along the chosen branch
	var _last_local := Vector3.ZERO

	func read(pod: Pod) -> PodInput:
		return _steer_read(pod)

	func _steer_read(pod: Pod, cached_pts: PackedVector3Array = PackedVector3Array(), pts_offset: int = 0) -> PodInput:
		var i := PodInput.new()
		var target: Vector3
		var far: Vector3                 # twice as far: how sharp the line turns ahead
		var line: Transform3D            # racing line here, basis.y up
		# Look ahead about 0.3 s, so the pod holds the line through narrow gaps.
		var ahead := clampf(pod.speed_value / 3.6 * 0.3, 20.0, look_ahead)
		if pod.cursor:
			var p := pod.global_position / Pod.UNIT
			if _own == null or _own.point().distance_to(p) > 400.0:
				_own = pod.cursor.copy()
				_own.sel = branch
			_own.advance(p, pod.position_prev, 1.0 / Pod.FRAME_RATE)
			if cached_pts.size() >= 2:
				var step_m := Racer.STEP * Pod.UNIT
				var idx_t := clampi(pts_offset + int(ahead / step_m), 1, cached_pts.size() - 1)
				var idx_f := clampi(pts_offset + int((ahead * 3.0) / step_m), idx_t, cached_pts.size() - 1)
				target = cached_pts[idx_t] * Pod.UNIT
				far = cached_pts[idx_f] * Pod.UNIT
			else:
				var c := _own.copy()
				for k in 800:
					c.t += 0.05
					c.normalize()
					var d := c.point().distance_to(p) * Pod.UNIT
					if target == Vector3.ZERO and d >= ahead:
						target = c.point() * Pod.UNIT
					if c.at_end or d >= ahead * 3.0:
						break
				far = c.point() * Pod.UNIT
				if target == Vector3.ZERO:
					target = far
			var m := _own.matrix()
			line = Transform3D(Basis(m.basis.x, m.basis.z, -m.basis.y), m.origin * Pod.UNIT)
			if lateral != 0.0:
				target += m.basis.x * lateral * Pod.UNIT
				far += m.basis.x * lateral * Pod.UNIT
		else:
			var here := pod.track.offset_of(pod.global_position)
			target = pod.track.frame_at(here + ahead).origin
			far = pod.track.frame_at(here + ahead * 3.0).origin
			line = pod.track.frame_at(here)
		# Steer the direction of travel, not the nose, onto the target: the pod slides.
		var local := pod.to_local(target)
		_last_local = local
		var err := atan2(local.x, -local.z)
		var moved := pod.global_transform.basis.inverse() * (pod.global_position / Pod.UNIT - pod.position_prev)
		if Vector2(moved.x, moved.z).length() > 0.5:
			err -= clampf(atan2(moved.x, -moved.z), -0.6, 0.6)
		# Pure pursuit: the turn rate that arcs onto the target, then undo the pod's squared
		# steering curve (rate ~ (1.25·steer)²), so small errors still get a firm correction.
		var dist := maxf(local.length(), 5.0)
		var rate := rad_to_deg(2.0 * maxf(pod.speed_value * Pod.UNIT, 10.0) * sin(err) / dist) * 1.3
		var frac := rate / (pod.stats.max_turn_rate * 0.8)
		i.steer = signf(frac) * minf(sqrt(absf(frac)) / 1.25, 1.0)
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
	static var _gap_track: WeakRef
	static var _gap_cache: Dictionary = {}
	static var _ray_q := PhysicsRayQueryParameters3D.new()
	static var _stagger := 0
	static var grip := 3.0               # corner speed over the turn-rate estimate (pods slide and cut)
	static var avoid := true             # test switch: rays and lateral offsets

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
	var skill := 0.5                     # 0 careful .. 1 aggressive
	var margin := 0.0                    # share of the turn-rate limit it dares in corners
	var reaction := 0.0                  # s of full throttle it assumes before it brakes
	var boost_heat := 0.0                # boosts while heat (100 = cool) stays above this
	var repair_at := 0.0                 # repairs once a repairable part (> 0.5) exceeds this
	var aggression := 0.0                # chance per look to go for a pod alongside
	var caution := 0.6                   # 0 reckless .. 1 disciplined self-preservation
	var shortcut_pref := 0.55            # appetite & knowledge for shorter alternate branches
	var branch_locked := false           # explicit --branch=N test override
	var _limit := 0.0                    # last planned corner limit, for tests
	var _dodge := PackedFloat32Array([0.0, 0.0])   # distance and bend of the step to the chosen offset
	var _frame := 0
	var _gap := INF                      # distance along the line to the next gap under it
	var _climb := INF                    # distance to a steep ascent that needs entry momentum
	var _hazard := INF                   # distance to the first face on the line itself
	var _ram: Pod                        # pod it is trying to bump, while _ram_t runs
	var _ram_t := 0.0
	var _ram_roll := 0.0                 # s until it weighs up a bump again
	var _start_mode := 0                 # 1 timed start-boost, 0 normal GO launch, -1 anxious early press
	var _start_delay := 0.06             # s inside start_window before pressing throttle
	var _start_win_t := 0.0              # elapsed s since start_window opened
	var _race_t := 0.0                   # elapsed s since launch (guards start-grid aggression)
	var _flame_taps := 0                 # queued double-tap taunt ticks for Sebulba AI flamejet
	var _flame_gap := 0                  # tick gap between taunt taps
	var _fork_choices: Dictionary = {}   # fork node -> chosen branch for current lap
	var _last_lap_comp := 0.0
	var _stuck_t := 0.0                  # continuous low-progress live timer for stuck recovery
	var _stuck_pos := Vector3.ZERO       # position sample for net displacement check
	var _stuck_sample_t := 0.0
	var _on_cliff := false               # centerline has floor ahead while flanks drop off
	var _plan_pts := PackedVector3Array()
	var _plan_age := 0
	var _curv_dist := PackedFloat32Array()
	var _curv_lim := PackedFloat32Array()
	var _cand_order := PackedFloat32Array()
	var _ck_floor: Array[bool] = []
	var _plan_brake := false
	var _plan_lift := false
	var _plan_corner_soon := false
	var _plan_can_fire_ok := false
	var _plan_keep_boost_ok := false
	var _reflex_hit := false
	var _reflex_brake := false
	var _reflex_steer_delta := 0.0
	static var rams := 0                 # bumps started, for tests
	const OFFSETS := [0.0, -6.0, 6.0, -12.0, 12.0, -18.0, 18.0, -24.0, 24.0]
	const HAZARD_SPEED := 240.0          # past faces on the line: safely under the 325 crash threshold
	const CLEAR := 4.5                   # minimum half-width kept free beside an offset, units
	const TOP := 2.0                     # height of the upper path ray over the pod's middle

	static func traits_for(pilot: int) -> Array:
		if pilot < 0:
			return [0.0, 0.35, 0.60, 0.55]
		if PILOT_TRAITS.has(pilot):
			return PILOT_TRAITS[pilot]
		return PILOT_TRAITS.get(GameState.base_pilot(pilot), [0.0, 0.35, 0.60, 0.55])

	func _init(s: float = 0.5, pilot: int = -1, favorite: bool = false) -> void:
		pilot_id = pilot if PILOT_TRAITS.has(pilot) else (GameState.base_pilot(pilot) if pilot >= 0 else -1)
		if pilot_id >= 0:
			var tr := traits_for(pilot_id)
			skill = clampf(s + float(tr[0]) + (0.08 if favorite else 0.0), 0.0, 1.0)
			aggression = clampf(float(tr[1]) * lerpf(0.55, 1.15, skill), 0.05, 0.95)
			caution = clampf(float(tr[2]), 0.15, 0.95)
			shortcut_pref = clampf(float(tr[3]) + (0.10 if favorite else 0.0), 0.10, 0.98)
		else:
			skill = clampf(s, 0.0, 1.0)
			aggression = lerpf(0.08, 0.55, skill)
			caution = lerpf(0.75, 0.45, skill)
			shortcut_pref = lerpf(0.25, 0.85, skill)
		margin = lerpf(0.68, 0.94, skill)
		reaction = lerpf(0.36, 0.08, skill)
		boost_heat = clampf(lerpf(24.0, 6.0, skill) + caution * 6.0, 6.0, 34.0)
		repair_at = clampf(lerpf(0.51, 0.68, 1.0 - caution), 0.51, 0.70)
		# Start-boost timing: skilled pilots usually nail the start window; Ben Quadinaros often chokes.
		var start_chance := clampf(0.25 + skill * 0.70 - (0.40 if pilot_id == 19 else 0.0), 0.05, 0.95)
		if randf() < start_chance:
			_start_mode = 1
			_start_delay = randf_range(0.02, 0.14)
		elif pilot_id == 19 and randf() < 0.45:
			_start_mode = -1
		else:
			_start_mode = 0
		_frame = _stagger
		_stagger = (_stagger + 1) % 60

	func read(pod: Pod) -> PodInput:
		# Grid countdown: wait for the real start_window to nail player-like start boosts.
		if pod.locked or pod.dead or pod.out or pod.finished:
			if pod.locked:
				_race_t = 0.0
			_stuck_t = 0.0
			_stuck_sample_t = 0.0
			_stuck_pos = pod.global_position
		if pod.locked:
			var start_inp := PodInput.new()
			if pod.start_window:
				_start_win_t += 1.0 / Pod.FRAME_RATE
				if _start_mode == 1 and _start_win_t >= _start_delay:
					start_inp.throttle = 1.0
			elif _start_mode == -1 and not pod.start_tried and randf() < 0.05:
				start_inp.throttle = 1.0
			return start_inp
		_race_t += 1.0 / Pod.FRAME_RATE
		if not pod.dead and not pod.out and not pod.finished and _race_t > 3.5:
			_stuck_sample_t += 1.0 / Pod.FRAME_RATE
			if _stuck_sample_t >= 0.5:
				var moved := pod.global_position.distance_to(_stuck_pos) / Pod.UNIT
				_stuck_pos = pod.global_position
				_stuck_sample_t = 0.0
				if moved < 25.0:
					_stuck_t = minf(_stuck_t + 0.5, 4.0)
				else:
					_stuck_t = maxf(0.0, _stuck_t - 1.0)
		else:
			_stuck_t = 0.0
			_stuck_sample_t = 0.0
			_stuck_pos = pod.global_position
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
			if _own == null or _own.point().distance_to(p) > 400.0:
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
			var horizon := clampf(v * 4.0, 300.0, 3000.0)
			_plan_pts = _sample(pod, horizon)
			_plan_age = 0
		else:
			_plan_age += 1
		var lat_interval := 6 if far_ai else (2 if v > 520.0 else 3)
		var gap_interval := 6 if far_ai else 3
		if pod.zon or pod.zoff:
			lateral = 0.0
			_hazard = INF
			_gap = INF
			_climb = INF
			_on_cliff = false
		else:
			if avoid and _plan_pts.size() > 4 and _frame % lat_interval == 0:
				_choose_lateral(pod, _plan_pts, worst, burning, float(lat_interval) / Pod.FRAME_RATE)
			if _plan_pts.size() > 4 and _frame % gap_interval == 1:
				_gap = _find_gap(pod, _plan_pts, v * 3.0)
				_climb = _find_climb(_plan_pts)
		var pts_off := int(roundf(float(_plan_age) * v / (Pod.FRAME_RATE * STEP)))
		var i := _steer_read(pod, _plan_pts, pts_off)
		if pod.cursor == null or _own == null:
			return i
		if replan:
			var pts := _plan_pts
			var omega := deg_to_rad(pod.stats.max_turn_rate) * margin * grip
			# Upgraded high-speed pods carry much higher cornering inertia (v^2) and slide wider
			# with lower traction; scale corner speed limit with physics, damage and Hardcore safety.
			var traction_scale := lerpf(0.76, 1.04, clampf(pod.stats.traction, 0.2, 1.0))
			var speed_scale := sqrt(clampf(490.0 / maxf(pod.stats.max_speed, 490.0), 0.72, 1.0))
			var mode_scale := lerpf(0.87, 0.79, caution) if pod.no_respawn else 0.98
			var dmg_scale := lerpf(1.0, 0.70, worst)
			if burning:
				dmg_scale *= 0.75
			if _on_cliff:
				dmg_scale *= 0.86
			omega *= traction_scale * speed_scale * mode_scale * dmg_scale
			# Far below a line that flies over the ground the pod drives its own way, whose bends the
			# line does not show.
			if not pod.airborne and pod.global_position.y / Pod.UNIT - _line_point().y < -30.0:
				omega *= 0.6
			# Corner limits along the line ahead, far enough to stop from the boosted speed.
			var w := clampi(int(v * 0.2 / STEP), 2, 8)
			var n_curv := maxi(pts.size() - 2 * w, 0)
			_curv_dist.resize(n_curv)
			_curv_lim.resize(n_curv)
			var dist := _curv_dist
			var lim := _curv_lim
			# The bend over the stretch the pod covers in about 0.2 s: at speed it smooths out small
			# wiggles of the center line with the width of the track, as a player's line does.
			for j_c in n_curv:
				var k := j_c + w
				var a := pts[k] - pts[k - w]
				var b := pts[k + w] - pts[k]
				var ang := Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))
				var kappa := absf(ang) / (STEP * w)
				dist[j_c] = STEP * k
				lim[j_c] = omega / kappa if kappa > 0.00001 else 1e9
			# Stepping sideways round an obstacle is a bend the line does not show.
			var dodge_lim := omega / maxf(_dodge[1], 0.00001)
			for k in n_curv:
				if dist[k] > _dodge[0]:
					break
				lim[k] = minf(lim[k], dodge_lim)
			# Past a face on the line under the speed at which a hit blows an engine (325). The ray
			# distance is straight-line, so it is matched against the points' own distance.
			if _hazard < INF:
				for k in n_curv:
					var real := pts[k + w].distance_to(pts[0])
					if real > _hazard + 150.0:
						break
					if real > _hazard - 30.0:
						lim[k] = minf(lim[k], HAZARD_SPEED)
			_limit = 1e9
			for k in n_curv:
				_limit = minf(_limit, lim[k])
			var bv := pod.boost_value
			_plan_brake = _violates(pod, dist, lim, 0.0, bv)
			_plan_lift = _plan_brake or _violates(pod, dist, lim, reaction, bv)
			_plan_corner_soon = _plan_lift or _violates(pod, dist, lim, reaction + 0.35, bv)
			var burst_t := lerpf(0.28, 0.55, skill)
			_plan_can_fire_ok = not _plan_lift and pod.heat > boost_heat + 4.0 and pod.boost_charge >= 0.70 \
					and not _violates(pod, dist, lim, burst_t, bv, true)
			_plan_keep_boost_ok = not _plan_brake \
					and (not pod.boosting or not _violates(pod, dist, lim, reaction * 0.55, bv, true))
		var brake_now := _plan_brake
		var lift := _plan_lift
		# A gap is jumped flat out: lifting or braking on the take-off drops the pod short.
		var jumping := pod.airborne or _gap < v * 1.2 or _climb < v * 1.2
		if jumping:
			brake_now = false
			lift = false
		i.brake = 1.0 if brake_now else 0.0
		i.throttle = 0.0 if lift else 1.0
		# A gap within 3 s: every skill charges the boost for it down to the hot limit.
		var leap := _gap < v * 3.0 or _climb < v * 4.0
		# Proactive fire extinguishing & damage repair (respects native >0.5 repair floor).
		var eff_repair_at := minf(repair_at, lerpf(0.51, 0.58, 1.0 - caution)) if pod.no_respawn else repair_at
		var want_repair := (burning or active_repair or repairable_worst > eff_repair_at) \
				and (not leap or burning or worst > 0.85)
		i.repair = want_repair
		# Player-like aero & boost planner: pre-charge nose-down on exits/straights (+32% thrust),
		# ignite whenever a real burst fits before the braking zone, and sustain to the heat/brake cutoff.
		var health_ok := worst < (0.58 if pod.no_respawn else 0.78)
		var safe_boost := not want_repair and not burning and not pod.on_lava and health_ok \
				and _hazard > v * 1.15
		var can_fire := safe_boost and not lift and not pod.boosting and pod.boost_charge >= 0.95 \
				and pod.heat > boost_heat + 4.0 and _plan_can_fire_ok
		var keep_boost := pod.boosting and safe_boost and not brake_now \
				and pod.heat > (10.0 if leap else boost_heat) and _plan_keep_boost_ok
		var corner_soon := lift or _plan_corner_soon
		var want_aero := (not corner_soon or (leap and _climb < v * 3.0)) and not want_repair \
				and not burning and not pod.on_lava and absf(i.steer) < (0.52 if leap else 0.40) \
				and (leap or pod.heat > boost_heat or v < pod.stats.max_speed * 0.95)
		i.nose_down = want_aero
		i.boost = i.nose_down and pod.boost_charge >= 1.0 \
				and (can_fire or (leap and not burning and pod.heat > 15.0))
		if pod.boosting and not (keep_boost or jumping):
			i.throttle = 0.0             # letting go of thrust is the only way out of a boost
		# Sharp corner carving: pull nose back slightly for extra turn authority (pod.gd:448).
		if not pod.airborne and not pod.boosting and not i.nose_down and not leap \
				and absf(i.steer) > 0.72 and (brake_now or lift):
			i.pitch = -0.65
		# Human-like forward wall-collision reflex (30 Hz active near camera, 15 Hz when far).
		if not pod.airborne and not pod.zon and not pod.zoff and not jumping and v > 260.0 and pod.velocity_dir.length_squared() > 1.0:
			if not far_ai or _frame % 2 == 0:
				_wall_reflex(pod, i, v)
			if _reflex_hit:
				i.nose_down = false
				i.boost = false
				if pod.boosting:
					i.throttle = 0.0
				if _reflex_brake:
					i.brake = 1.0
					i.throttle = 0.0
					i.pitch = -0.65
				if _reflex_steer_delta != 0.0:
					i.steer = clampf(i.steer + _reflex_steer_delta, -1.0, 1.0)
		else:
			_reflex_hit = false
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
			i.brake = 0.0
			i.throttle = 1.0
			if pod.zon:
				var err_y := atan2(_last_local.y, maxf(-_last_local.z, 1.0))
				i.pitch = clampf(-err_y * 1.4, -1.0, 1.0)
		elif (pod.global_position / Pod.UNIT - _line_point()).y < 0.0 and (pod.airborne or pod.ground_dist > 400.0):
			i.pitch = -1.0
			i.nose_down = false
			i.boost = false
		return i

	## Precomputes branch lengths, bends, and elevation for every spline fork on track (cached statically).
	static func _ensure_forks(track: Track) -> void:
		if track == null or track.node_count <= 0:
			return
		if _fork_track != null and _fork_track.get_ref() == track:
			return
		_fork_track = weakref(track)
		_fork_info.clear()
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
			var bend0 := b0[-1]
			var bend1 := b1[-1]
			var avg_y0 := y0[-1] / float(maxi(s0.size(), 1))
			var avg_y1 := y1[-1] / float(maxi(s1.size(), 1))
			for idx0 in s0.size():
				var idx1 := s1.find(s0[idx0])
				if idx1 >= 0:
					len0 = l0[idx0]
					bend0 = b0[idx0]
					avg_y0 = y0[idx0] / float(idx0 + 1)
					len1 = l1[idx1]
					bend1 = b1[idx1]
					avg_y1 = y1[idx1] / float(idx1 + 1)
					break
			# Branch 0 is always the original game's main safe road; branch 1 is an alternate/shortcut.
			var short_b := 1 if len1 < len0 * 0.985 else 0
			var safe_b := 0
			var high := 1 if avg_y1 > avg_y0 + 35.0 else (0 if avg_y0 > avg_y1 + 35.0 else -1)
			var long_len := maxf(len0, len1)
			var gain := (long_len - minf(len0, len1)) / maxf(long_len, 1.0)
			_fork_info[f] = {short = short_b, safe = safe_b, gain = gain, high = high}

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
		var track := pod.track
		_ensure_forks(track)
		if _fork_info.is_empty():
			return
		var cur := _own.n1
		var fork_node := -1
		for _step in 6:
			if track.next_count(cur) > 1:
				fork_node = cur
				break
			if track.next_count(cur) <= 0:
				break
			cur = track.next_of(cur, 0)
		if fork_node < 0:
			return
		var chosen := pick_fork(pod, fork_node, worst, burning)
		branch = chosen
		_own.sel = chosen

	func pick_fork(pod: Pod, fork_node: int, worst: float = 0.0, burning: bool = false) -> int:
		if pod != null and pod.track != null:
			var fg_branch := pod.track.floodgate_open_branch(fork_node, pod.global_position / Pod.UNIT, pod.speed_value)
			if fg_branch >= 0:
				return fg_branch
		_ensure_forks(pod.track)
		var info: Variant = _fork_info.get(fork_node)
		if info == null:
			return 0
		var short_b: int = info.short
		var safe_b: int = info.safe
		if short_b == safe_b:
			return short_b
		var prefer_high := short_b == int(info.get("high", -1))
		# Damaged or burning pods prioritize survival over risky shortcuts (less restrictive for faster high roads).
		var dmg_limit := 0.85 if prefer_high else (0.45 if pod.no_respawn else 0.65)
		if burning or worst > dmg_limit:
			return safe_b
		if not _fork_choices.has(fork_node):
			var desire := clampf(0.84 + skill * 0.14 - caution * 0.04, 0.80, 0.98) if prefer_high \
					else clampf(shortcut_pref * 0.65 + skill * 0.35 + minf(float(info.gain) * 1.2, 0.25) - caution * 0.15, 0.05, 0.96)
			_fork_choices[fork_node] = short_b if randf() < desire else safe_b
		return int(_fork_choices[fork_node])

	## Forward velocity-ray collision reflex: spots an imminent steep wall hit along the pod's
	## actual trajectory (e.g. drifting wide in a fast canyon turn), cancels boost, air-brakes
	## safely below the 325 instant-crash threshold and steers away from the wall normal.
	func _wall_reflex(pod: Pod, i: PodInput, v: float) -> void:
		_reflex_hit = false
		_reflex_brake = false
		_reflex_steer_delta = 0.0
		var space := pod.get_world_3d().direct_space_state
		var mask := pod.track.collision_mask_for(pod.collision_toggles)
		var origin := pod.global_position
		var vel_dir := pod.velocity_dir.normalized()
		var look_u := clampf((v - 200.0) * 0.55, 24.0, 230.0)
		var right := pod.global_basis.x
		var half_w := maxf(pod.stats.intersect_radius, CLEAR) * 0.85 * Pod.UNIT
		var hit := {}
		var best_d := INF
		_ray_q.collision_mask = mask
		for lat_off: float in [0.0, -half_w, half_w]:
			var start := origin + right * lat_off
			_ray_q.from = start
			_ray_q.to = start + vel_dir * (look_u * Pod.UNIT)
			var h := space.intersect_ray(_ray_q)
			if h.is_empty():
				continue
			var n: Vector3 = h.normal
			if absf(n.dot(pod.up)) >= 0.72:
				continue
			var d := start.distance_to(h.position) / Pod.UNIT
			if d < best_d:
				best_d = d
				hit = h
		if hit.is_empty():
			return
		var wall_n: Vector3 = hit.normal
		var head_on := -vel_dir.dot(wall_n)
		if head_on < 0.28:
			return
		_reflex_hit = true
		# Imminent steep wall hit along current velocity: cancel boost immediately.
		i.nose_down = false
		i.boost = false
		if pod.boosting:
			i.throttle = 0.0
		if v > 290.0 and best_d < look_u * (0.85 if head_on > 0.5 else 0.65):
			_reflex_brake = true
			i.brake = 1.0
			i.throttle = 0.0
			i.pitch = -0.65
		var away := wall_n.dot(right)
		if absf(away) > 0.05:
			_reflex_steer_delta = signf(away) * clampf(head_on * 1.1, 0.35, 0.9)
			i.steer = clampf(i.steer + _reflex_steer_delta, -1.0, 1.0)

	## A steep ascent consumes horizontal speed before the pod can charge a boost on the slope.
	## Plan the boost on the run-up, using the same physical inputs as the player.
	static func _find_climb(pts: PackedVector3Array) -> float:
		var distance := 0.0
		for k in range(1, pts.size()):
			var segment := pts[k] - pts[k - 1]
			var horizontal := Vector2(segment.x, segment.z).length()
			if segment.y > maxf(horizontal * 0.5, 1.0):
				return distance
			distance += segment.length()
		return INF

	## Distance along the line to the first point with no ground within 40 below it, up to reach.
	## Static track ground drop is cached across racers once per grid cell to avoid 1500+ raycasts/tick.
	func _find_gap(pod: Pod, pts: PackedVector3Array, reach: float) -> float:
		if _gap_track == null or _gap_track.get_ref() != pod.track:
			_gap_track = weakref(pod.track)
			_gap_cache.clear()
		var space := pod.get_world_3d().direct_space_state
		var mask := pod.track.collision_mask_for(pod.collision_toggles)
		var depth := 40.0 + maxf(pts[0].y - pod.global_position.y / Pod.UNIT, 0.0)
		var run := 0.0
		for k in range(0, pts.size(), 4):
			if k > 0:
				run += pts[k].distance_to(pts[k - 4])
			if run > reach:
				break
			var q := pts[k]
			var key := Vector4i(mask, roundi(q.x * 0.125), roundi(q.y * 0.125), roundi(q.z * 0.125))
			var drop := float(_gap_cache.get(key, -1.0))
			if drop < 0.0:
				_ray_q.collision_mask = mask
				_ray_q.from = (q + Vector3.UP * 2.0) * Pod.UNIT
				_ray_q.to = (q - Vector3.UP * 220.0) * Pod.UNIT
				var hit := space.intersect_ray(_ray_q)
				drop = INF if hit.is_empty() else (q.y - (hit.position as Vector3).y / Pod.UNIT)
				_gap_cache[key] = drop
			if drop > depth:
				return run
		return INF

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
		var reach := clampf(pod.speed_value * 0.7, 60.0, 400.0)
		var half_w := maxf(pod.stats.intersect_radius, CLEAR)
		var idx: Array[int] = []
		for d in [reach * 0.35, reach * 0.7, reach]:
			idx.append(mini(int(d / STEP), pts.size() - 2))
		var off_n := OFFSETS.size()
		var extra_n := 4 if _stuck_t > 1.2 else 0
		_cand_order.resize(off_n + extra_n)
		for k_o in off_n:
			_cand_order[k_o] = OFFSETS[k_o]
		var cornering := _limit < pod.speed_value * 1.55
		if not cornering:
			# Insertion sort by distance to current lateral without lambda/array allocations.
			for k_i in range(1, off_n):
				var val := _cand_order[k_i]
				var d_val := absf(val - lateral)
				var j_s := k_i - 1
				while j_s >= 0 and absf(_cand_order[j_s] - lateral) > d_val:
					_cand_order[j_s + 1] = _cand_order[j_s]
					j_s -= 1
				_cand_order[j_s + 1] = val
		if extra_n > 0:
			_cand_order[off_n + 0] = -32.0
			_cand_order[off_n + 1] = 32.0
			_cand_order[off_n + 2] = -40.0
			_cand_order[off_n + 3] = 40.0
		# Slower or side-by-side non-target pods block the offsets they sit on (bump radius 10).
		var fwd := pts[idx[0]] - pts[0]
		fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
		var right := fwd.cross(Vector3.UP)
		var ck_pts := PackedVector3Array()
		ck_pts.resize(idx.size())
		for m_i in idx.size():
			ck_pts[m_i] = _ray_point(space, mask, pts[idx[m_i]], h, pod.ground_dist)
		var center_floor := _has_floor(space, mask, ck_pts[0], pod.up)
		var left_floor := _has_floor(space, mask, ck_pts[0] - right * 14.0, pod.up)
		var right_floor := _has_floor(space, mask, ck_pts[0] + right * 14.0, pod.up)
		var narrow_cliff := center_floor and (not left_floor or not right_floor)
		var two_sided_cliff := center_floor and not left_floor and not right_floor
		_on_cliff = narrow_cliff
		var traffic: Array[float] = []
		var dt := step_dt
		_ram_t -= dt
		_ram_roll -= dt
		# Self-preserving ram gates: sound pod, not burning/boosting/airborne/on cliff, clear straight, not just hit.
		var health_cap := lerpf(0.45, 0.25, caution) * (0.75 if pod.no_respawn else 1.0)
		var can_ram := _race_t >= 4.0 and not narrow_cliff and worst < health_cap and not burning \
				and not pod.boosting and not pod.airborne and _limit > pod.speed_value * 1.55 \
				and _hazard > pod.speed_value * 1.3 and pod.vibration < 0.20
		if not can_ram:
			_ram_t = 0.0
		var ram_at := INF
		var ram_side_dir := 0.0
		for o: Pod in pod.get_tree().get_nodes_in_group("pods"):
			if o == pod or o.dead or o.out or o.finished:
				continue
			var rel := o.global_position / Pod.UNIT - pts[0]
			var ahead := rel.dot(fwd)
			var side := rel.dot(right)
			var rel_v := absf(pod.speed_value - o.speed_value)
			# Sebulba AI uses his iconic flame vent when neck-and-neck on the right flank (single-player only).
			if pilot_id == 2 and not GameState.online and _race_t >= 4.0 and _flame_taps == 0 and pod.flame_attack_cooldown <= 0.0 \
					and absf(ahead) < 18.0 and absf(side) < 28.0 and rel_v < 140.0 and randf() < 0.30:
				_flame_taps = 2
				_flame_gap = 0
			if can_ram and _ram_roll <= 0.0 and _ram_t <= 0.0 and absf(ahead) < 15.0 \
					and absf(side) < 22.0 and rel_v < 110.0:
				_ram_roll = 1.8
				var mass_ratio := pod.stats.bump_mass / maxf(o.stats.bump_mass, 1.0)
				# Heavy bruisers happily bully lighter pods; light pods respect heavier tanks.
				var chance := aggression * clampf(mass_ratio, 0.25, 1.35) * (0.70 if pod.no_respawn else 1.0)
				if randf() < chance:
					_ram = o
					_ram_t = 1.3
					rams += 1
			if o == _ram and _ram_t > 0.0 and can_ram and absf(ahead) < 20.0 and rel_v < 120.0:
				ram_at = side
				ram_side_dir = signf(side - lateral)
				continue
			# Keep clear of side-by-side (-14..30) and slower pods ahead so racers don't collide accidentally.
			if ahead > -14.0 and ahead < reach and (ahead < 30.0 or o.speed_value < pod.speed_value + 55.0):
				traffic.append(side)
		if ram_at != INF:
			# Controlled lateral nudge toward rival rather than a suicidal full-width whip.
			var off := clampf(clampf(ram_at, lateral - 7.0, lateral + 7.0), OFFSETS[-2], OFFSETS[-1])
			var c := ck_pts[0]
			var past := off + (ram_side_dir if ram_side_dir != 0.0 else signf(off)) * (half_w + 4.5)
			if not _blocked(space, mask, c, c + right * past, pod.up) \
					and not _blocked(space, mask, here, c + right * off, pod.up):
				lateral = off
				_dodge[1] = 0.0
				return
			_ram_t = 0.0
		var best := lateral
		var best_free := -1.0
		var own_free := INF
		var found := false
		var center := -1.0
		var launch_grace := _race_t < 2.5
		var clear_dist := 18.5 if launch_grace else 14.5
		_ck_floor.resize(ck_pts.size())
		if ck_pts.size() > 0:
			_ck_floor[0] = center_floor
			for m_f in range(1, ck_pts.size()):
				_ck_floor[m_f] = _has_floor(space, mask, ck_pts[m_f], pod.up)
		for off: float in _cand_order:
			if cornering and absf(off) > 12.0 and found:
				break
			var clear := true
			for x in traffic:
				if absf(x - off) < clear_dist:
					clear = false
			if not clear:
				continue
			var free := _path_free_cached(space, mask, pts, idx, ck_pts, here, off, pod.up, half_w, _ck_floor)
			if off == 0.0:
				center = free
			clear = free == INF
			if clear:
				best = off
				found = true
				break
			if own_free == INF:
				own_free = free
			if free > best_free:
				best_free = free
				best = off
		if not found and narrow_cliff:
			if center < 0.0:
				center = _path_free_cached(space, mask, pts, idx, ck_pts, here, 0.0, pod.up, half_w, _ck_floor)
			if center == INF:
				best = 0.0
				found = true
		# Blocked on every offset and none much further free than its own: a face across the whole
		# way (a step, a crest under the pod after a jump) that no sidestep gets round.
		if not found and best_free < own_free + 20.0:
			best = lateral
		if two_sided_cliff:
			best = clampf(best, -6.0, 6.0)
		lateral = move_toward(lateral, best, 9.0) if own_free == INF else best
		# A face on the line itself (a narrow ramp, a rock): the sidestep round it can cut close,
		# so the pod passes it slow enough that a graze does not blow an engine.
		if center < 0.0:
			center = _path_free_cached(space, mask, pts, idx, ck_pts, here, 0.0, pod.up, half_w, _ck_floor)
		_hazard = center
		# An S-step of the sideways gap over the way to the first checkpoint bends by about 4Δ/d².
		var d := maxf(here.distance_to(pts[idx[0]]), 20.0)
		_dodge[0] = d
		_dodge[1] = 4.0 * absf(lateral - (here - pts[0]).dot(right)) / (d * d)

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
	static func _ray_point(space: PhysicsDirectSpaceState3D, mask: int, q: Vector3, h: float,
			clearance: float) -> Vector3:
		if h > -20.0:
			return q + Vector3.UP * h
		_ray_q.collision_mask = mask
		_ray_q.from = (q + Vector3.UP * 2.0) * Pod.UNIT
		_ray_q.to = (q + Vector3.UP * (h - 60.0)) * Pod.UNIT
		var hit := space.intersect_ray(_ray_q)
		if hit.is_empty():
			return q + Vector3.UP * h
		return hit.position / Pod.UNIT + Vector3.UP * clampf(clearance, 2.0, 10.0)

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
		return not hit.is_empty() and absf((hit.normal as Vector3).dot(up)) < 0.85

	func _line_point() -> Vector3:
		return _own.point()

	## The line ahead from the pod's own cursor, a point every STEP units.
	func _sample(_pod: Pod, horizon: float) -> PackedVector3Array:
		var pts := PackedVector3Array()
		var c := _own.copy()
		c.normalize()
		pts.append(c.point())
		var run := 0.0
		var next_distance := STEP
		for segment_index in 8000:
			var cached := _sample_segment(c)
			var times: PackedFloat32Array = cached[0]
			var line: PackedVector3Array = cached[1]
			var distances: PackedFloat32Array = cached[2]
			var index := mini(times.bsearch(c.t, false), times.size() - 1)
			# Start at the actual cursor, including the fractional first polyline edge.
			var start_distance := distances[index] - c.point().distance_to(line[index])
			next_distance += start_distance
			var length := distances[-1]
			while next_distance <= length:
				index = distances.bsearch(next_distance)
				var before := maxi(index - 1, 0)
				var edge := distances[index] - distances[before]
				var fraction := (next_distance - distances[before]) / edge if edge > 0.00001 else 0.0
				pts.append(line[before].lerp(line[index], clampf(fraction, 0.0, 1.0)))
				run += STEP
				if run >= horizon:
					return pts
				next_distance += STEP
			next_distance -= length
			c.t = 1.0
			c.normalize()
			if c.at_end:
				break
		return pts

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
		var a := pod.accel_thrust
		var s := 0.0
		var t := 0.0
		var k := 0
		var dt := 1.0 / 30.0
		while k < lim.size() and t < 8.0:
			var in_boost := boosting_wait and t < wait
			if t < wait:
				if in_boost:
					a += dt * 4.0
					bv += 1.5 * dt
				else:
					a += dt * (1.5 * 1.32 if pod.pitch > 0.2 else 1.5)
			else:
				a *= st.air_brake / (st.air_brake + 33.333336 * dt)
				bv *= 5.0 / (5.0 + 33.333336 * dt)
			var v := a * st.max_speed / (st.acceleration + a)
			if pod.ground_dist < 15.0:
				v *= pod.surface_speed_factor
			v += pod.surface_speed_bonus
			v += bv * st.boost_thrust / (bv + 0.33) if bv > 0.001 else 0.0
			s += v * dt
			t += dt
			var turn_mult := 0.55 if in_boost else 1.0
			while k < lim.size() and dist[k] <= s:
				if v > lim[k] * turn_mult:
					return true
				k += 1
			if v < 100.0:
				break
		return false
