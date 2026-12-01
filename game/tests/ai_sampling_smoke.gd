extends Node
## Planner distances/curvatures are expressed in STEP units, including long sparse splines.

func _ready() -> void:
	var tr := Track.new()
	tr.node_count = 3
	tr.node_pos = PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -10000), Vector3(0, 0, -11000)])
	tr.node_h1 = PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -6666.6667), Vector3(0, 0, -10666.6667)])
	tr.node_h2 = PackedVector3Array([Vector3(0, 0, -3333.3333), Vector3(0, 0, -10333.3333), Vector3(0, 0, -11000)])
	tr.node_next = PackedInt32Array([1, 1, -1, 1, 2, -1, 0, -1, -1])
	tr.node_prev = PackedInt32Array([0, -1, -1, 1, 0, -1, 1, 1, -1])
	for n in 3:
		tr.node_set.append_array(PackedInt32Array([n, -1, -1, -1, -1, -1, -1, -1]))
	var pod := Pod.new()
	var ai := PodController.Racer.new()
	ai._own = SplineCursor.new(tr)
	var points := ai._sample(pod, 500.0)
	if points.size() < 63:
		_fail("500-unit horizon has only %d samples; planner assumes 8-unit spacing" % points.size())
		return
	for i in range(1, points.size()):
		var spacing := points[i].distance_to(points[i - 1])
		if absf(spacing - PodController.Racer.STEP) > 0.05:
			_fail("sample %d spacing %.3f differs from STEP" % [i, spacing])
			return
	pod.free()
	tr.free()
	# Compare every original branch against the uncached fine-polyline sampler. New
	# Track instances also exercise cache invalidation between races and mirrored graphs.
	var max_error := 0.0
	for scenario in [[19, false], [20, false], [19, true]]:
		var track_id: int = scenario[0]
		tr = Track.new()
		tr.mirrored = scenario[1]
		tr._load_graph(JSON.parse_string(FileAccess.get_file_as_string("res://data/tracks/%d/track.json" % track_id)))
		pod = Pod.new()
		for node in tr.node_count:
			for branch in tr.next_count(node):
				for at in [0.07, 0.37, 0.91]:
					ai._own = SplineCursor.new(tr)
					ai._own.seek(node)
					ai._own.n1 = tr.next_of(node, branch)
					ai._own.sel = branch
					ai._own.t = at
					var expected := _uncached(ai._own, 500.0)
					points = ai._sample(pod, 500.0)
					if points.size() != expected.size():
						_fail("track %d node %d branch %d sample count changed" % [track_id, node, branch])
						return
					for index in points.size():
						max_error = maxf(max_error, points[index].distance_to(expected[index]))
		pod.free()
		tr.free()
	if max_error > 0.5:
		_fail("cached branch samples differ by %.3f units" % max_error)
		return
	print("PASS AI planner spacing, original branches and cache lifetime; max cache error %.4f units" % max_error)
	get_tree().quit(0)


func _uncached(cursor: SplineCursor, horizon: float) -> PackedVector3Array:
	var c := cursor.copy()
	var last := c.point()
	var points := PackedVector3Array([last])
	var run := 0.0
	var carry := 0.0
	for subdivision in 8000:
		var derivative := c._tangent(c.t).length()
		c.t += clampf(PodController.Racer.STEP * 0.5 / maxf(derivative, 1.0), 0.00001, 0.05)
		c.normalize()
		var point := c.point()
		var segment := last.distance_to(point)
		while carry + segment >= PodController.Racer.STEP and segment > 0.00001:
			var need := PodController.Racer.STEP - carry
			last = last.lerp(point, need / segment)
			points.append(last)
			run += PodController.Racer.STEP
			if run >= horizon:
				return points
			segment = last.distance_to(point)
			carry = 0.0
		carry += segment
		last = point
		if c.at_end:
			break
	return points


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
