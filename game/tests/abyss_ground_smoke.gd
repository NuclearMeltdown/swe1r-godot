extends Node
## Actual Abyss geometry: the two routes share X/Z and are about 60 native units apart.
## A cached spline mesh from the other route must not hide the floor immediately below a pod.

const DT := 1.0 / 60.0


func _ready() -> void:
	if not FileAccess.file_exists("res://data/tracks/11/track.json"):
		_fail("Abyss track 11 fixture is missing")
		return
	if not (await _check_track(false)):
		return
	if not (await _check_track(true)):
		return
	print("PASS Abyss upper/lower ground selection, branch binding, stable hover and mirrored route")
	get_tree().quit(0)


func _check_track(mirrored: bool) -> bool:
	var track := Track.new()
	track.mirrored = mirrored
	add_child(track)
	track.load_original("res://data/tracks/11")
	var pod := Pod.new()
	pod.track = track
	pod.stats = PodStats.by_id(0)
	add_child(pod)
	pod.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var label := "mirrored" if mirrored else "normal"

	# The fork's upper surface is shared by both spline traces. Its ambiguous flag prevents
	# branch binding here; the physical ground must still win over cached lower mesh 103.
	var upper_fork := _cursor(track, 5, 1, 0.5)
	var lower_fork := _cursor(track, 5, 0, 0.5)
	_set_cursor(pod, lower_fork.copy())
	var pos := upper_fork.point()
	if not _ground_is(pod, pos, 135, label + " upper fork with lower cache"):
		return false
	pod._surface_tag(pos, DT)
	if not _check(track.mesh_unk1[135] & 8 != 0, "Abyss fork fixture lost its ambiguous flag"):
		return false
	if not _check(pod._spline_binding(pos, DT) == -1 and pod.cursor.cp() == 5,
			label + " ambiguous fork prematurely rebound the route"):
		return false

	# Once the pod reaches the first unambiguous upper segment, its physical floor selects
	# the upper branch even if the cursor still follows the lower segment directly underneath.
	var upper := _cursor(track, 77, 0, 0.5)
	var lower := _cursor(track, 6, 0, 0.5)
	pos = upper.point()
	_set_cursor(pod, lower.copy())
	if not _ground_is(pod, pos, 152, label + " upper route with lower cache"):
		return false
	pod.position_prev = pos
	pod._surface_tag(pos, DT)
	if not _check(pod._spline_binding(pos, DT) == 1 and pod.cursor.n0 == 77
			and pod.cursor.n1 == 78 and pod.cursor.cp() == 77,
			label + " upper floor did not bind the upper spline branch"):
		return false

	# A pod below the upper deck must stay on the lower deck; a downward query must not
	# snap it upward to the overlapping floor above it.
	pos = lower.point()
	_set_cursor(pod, lower.copy())
	if not _ground_is(pod, pos, 107, label + " lower route"):
		return false
	pod.position_prev = pos
	pod._surface_tag(pos, DT)
	if not _check(pod._spline_binding(pos, DT) == 0 and pod.cursor.cp() == 6,
			label + " lower floor changed the lower spline branch"):
		return false

	# Falling from the upper deck onto the lower one leaves a stale upper cache. It must
	# find lower mesh 107 and then bind the lower route, rather than retaining upper progress.
	_set_cursor(pod, upper.copy())
	if not _ground_is(pod, pos, 107, label + " drop from upper to lower"):
		return false
	pod.position_prev = pos
	pod._surface_tag(pos, DT)
	if not _check(pod._spline_binding(pos, DT) == 1 and pod.cursor.n0 == 6
			and pod.cursor.n1 == 7 and pod.cursor.cp() == 6,
			label + " lower landing did not rebind the lower spline branch"):
		return false
	# Run the complete pod physics for two seconds on each deck. The upper fork keeps its
	# ambiguous/lower cursor during this pause, so a cache regression makes the pod fall through.
	if not _hover_is_stable(pod, upper_fork, lower_fork, label + " upper hover"):
		return false
	if not _hover_is_stable(pod, lower, lower, label + " lower hover"):
		return false
	pod.free()
	track.free()
	return true


func _hover_is_stable(pod: Pod, physical: SplineCursor, stale: SplineCursor,
		label: String) -> bool:
	var initial_height := physical.point().y
	_set_cursor(pod, physical.copy())
	pod._reset_to_spline(0.0)
	_set_cursor(pod, stale.copy())
	pod.locked = true
	for tick in 120:
		pod._physics_process(DT)
		var height_error := absf(pod.global_position.y / Pod.UNIT - initial_height)
		if not _check(not pod.dead and pod.terrain_mesh >= 0 and pod.ground_dist < 12.0
				and height_error < 15.0,
				"%s tick %d: mesh %d, ground distance %.2f, dead %s" % [
						label, tick, pod.terrain_mesh, pod.ground_dist, pod.dead]):
			return false
	return true


func _cursor(track: Track, node: int, branch: int, at: float) -> SplineCursor:
	var cursor := SplineCursor.new(track)
	cursor.n0 = node
	cursor.n1 = track.next_of(node, branch)
	cursor.bf = branch
	cursor.t = at
	return cursor


func _set_cursor(pod: Pod, cursor: SplineCursor) -> void:
	pod.cursor = cursor
	pod.spline_mesh = cursor.mesh()
	pod.full_raycast = false
	pod.on_side = false


func _ground_is(pod: Pod, pos: Vector3, mesh: int, label: String) -> bool:
	var hit := pod._ground_ray(pos, Vector3.DOWN)
	if not _check(not hit.is_empty(), label + ": no ground"):
		return false
	if not _check(pod.terrain_mesh == mesh,
			"%s: expected mesh %d, got %d at distance %.2f" % [label, mesh, pod.terrain_mesh, hit.dist]):
		return false
	# The spline is just above the real deck. The competing lower surface is over 60 units
	# away; keep an absolute distance assertion so a far-away cached hit cannot pass silently.
	return _check(hit.dist > 4.0 and hit.dist < 16.0,
			"%s: expected nearby floor, got distance %.2f" % [label, hit.dist])


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_fail(message)
	return condition


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
