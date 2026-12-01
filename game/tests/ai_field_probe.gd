extends Node
## Diagnostic observer around the Vengeance chute; uses the real Race's 12-pod setup.

var _race: Race
var _elapsed := 0.0
var _next := 0.0


func _ready() -> void:
	_race = load("res://scenes/race.tscn").instantiate()
	add_child(_race)


func _physics_process(dt: float) -> void:
	if _race == null or _race.player == null or _race.player.pod.cursor == null:
		return
	_elapsed += dt
	if _elapsed > 240.0:
		print("FIELD_PROBE timed stop after240simulation seconds")
		get_tree().quit(0)
		return
	if _elapsed < _next:
		return
	_next = _elapsed + 1.0
	var pod := _race.player.pod
	var ai := pod.controller as PodController.Racer
	if pod.cursor.n0 < 65 or pod.cursor.n0 > 78 or ai == null or ai._own == null:
		return
	var pos := pod.global_position / Pod.UNIT
	print("FIELD t=%.1f pos=%s spd=%.1f nose=%.1f up=%s ground=%.1f mesh=%d/%d cursor=%d>%d/%.3f own=%d>%d/%.3f limit=%.1f gap=%.1f hazard=%.1f lateral=%.1f input=%.1f/%.1f/%.2f actualThrottle=%.1f push=%s slope=%s vel=%s dead=%s zon=%s charge=%.1f accel=%.1f health=%s status=%s" % [_elapsed, pos, pod.speed_value, pod.nose, pod.up, pod.ground_dist, pod.terrain_mesh, pod.spline_mesh, pod.cursor.n0, pod.cursor.n1, pod.cursor.t, ai._own.n0, ai._own.n1, ai._own.t, ai._limit, ai._gap, ai._hazard, ai.lateral, pod.inp.throttle, pod.inp.brake, pod.inp.steer, pod.throttle, pod.wall_pushback, pod.velocity_slope, pod.velocity_dir, pod.dead, pod.zon, pod.boost_charge, pod.accel_thrust, pod.health, pod.status])
