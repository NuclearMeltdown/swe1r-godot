extends Node3D
## Exercises the real physics query with stacked floors and a deliberately stale spline hint.

class HintTrack extends Track:
	var hint_height := 0.0
	var hint_calls := 0

	func ray_mesh(_mesh: int, from: Vector3, dir: Vector3) -> Dictionary:
		hint_calls += 1
		if absf(dir.y) < 0.0001:
			return {}
		var distance := (hint_height - from.y) / dir.y
		if distance < 0.0:
			return {}
		return {position = from + dir * distance, normal = Vector3.UP}

	func collision_mask_for(toggles: int) -> int:
		return toggles

	func mesh_of(hit: Dictionary) -> int:
		return int(hit.collider.get_meta("test_mesh", -1))


const UPPER := 10
const LOWER := 20
const UPPER_MASK := 1
const LOWER_MASK := 2

var _track := HintTrack.new()
var _pod := Pod.new()
var _failures: Array[String] = []


func _ready() -> void:
	add_child(_track)
	_add_floor(64.0, UPPER_MASK, UPPER)
	_add_floor(0.0, LOWER_MASK, LOWER)
	_pod.stats = PodStats.by_id(0)
	_pod.track = _track
	add_child(_pod)
	_pod.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame

	_expect_ground("upper floor above a stale lower hint", Vector3(0, 70, 0),
			UPPER_MASK | LOWER_MASK, 0.0, LOWER, UPPER, 8.0)
	_expect_ground("lower floor while below the upper deck", Vector3(0, 6, 0),
			UPPER_MASK | LOWER_MASK, 64.0, UPPER, LOWER, 8.0)
	_expect_ground("inactive near hint does not hide active lower floor", Vector3(0, 70, 0),
			LOWER_MASK, 64.0, UPPER, LOWER, 72.0)

	_track.hint_height = 64.0
	_pod.spline_mesh = UPPER
	_pod.collision_toggles = 4 # Neither real floor is active.
	_pod.full_raycast = false
	_pod.terrain_mesh = 99
	var miss := _pod._ground_ray(Vector3(0, 70, 0), Vector3.DOWN)
	if not miss.is_empty() or _pod.terrain_mesh != -1:
		_failures.append("no active floor must miss even when a spline hint intersects")

	var calls_before := _track.hint_calls
	_expect_ground("FULL_RAYCAST ignores the stale hint", Vector3(0, 70, 0),
			UPPER_MASK | LOWER_MASK, 0.0, LOWER, UPPER, 8.0, true)
	if _track.hint_calls != calls_before:
		_failures.append("FULL_RAYCAST incorrectly consulted the cached spline mesh")

	_pod.free()
	_track.free()
	if not _failures.is_empty():
		for message in _failures:
			push_error(message)
		get_tree().quit(1)
		return
	print("PASS stacked ground floors, stale spline hints, collision masks and FULL_RAYCAST")
	get_tree().quit(0)


func _add_floor(height: float, layer: int, mesh: int) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.set_meta("test_mesh", mesh)
	var shape := BoxShape3D.new()
	shape.size = Vector3(200.0, 1.0, 200.0) * Pod.UNIT
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	body.position = Vector3(0, height - 0.5, 0) * Pod.UNIT
	_track.add_child(body)


func _expect_ground(label: String, pos: Vector3, mask: int, hint_height: float,
		hint_mesh: int, expected_mesh: int, expected_dist: float, full := false) -> void:
	_track.hint_height = hint_height
	_pod.spline_mesh = hint_mesh
	_pod.collision_toggles = mask
	_pod.full_raycast = full
	_pod.terrain_mesh = 99
	var hit := _pod._ground_ray(pos, Vector3.DOWN)
	if hit.is_empty():
		_failures.append(label + ": ground ray missed")
		return
	if _pod.terrain_mesh != expected_mesh or absf(float(hit.dist) - expected_dist) > 0.02 \
			or (hit.normal as Vector3).dot(Vector3.UP) < 0.99:
		_failures.append("%s: got mesh %d / distance %.3f, expected mesh %d / distance %.3f" % [
				label, _pod.terrain_mesh, float(hit.dist), expected_mesh, expected_dist])
