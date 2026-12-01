class_name SplineCursor
extends RefCounted
## swrSplineCursor for flat Bezier splines (every original track): the segment n0 -> n1,
## t in 0..1 along it and the branch bits that name the segment's control point id.
## Positions are in pod units on Godot axes.

var track: Track
var n0 := 0
var n1 := 0
var t := 0.0
var bf := 0                              # branchFlags: bit 0 = segment leaves n0 by next[1]
var sel := 0                             # branchSelector: which next/prev link a step takes
var at_end := false
var at_start := false


func _init(tr: Track) -> void:
	track = tr
	seek(0)


func copy() -> SplineCursor:
	var c := SplineCursor.new(track)
	c.n0 = n0
	c.n1 = n1
	c.t = t
	c.bf = bf
	c.sel = sel
	c.at_end = at_end
	c.at_start = at_start
	return c


# swrSpline_CursorSeek.
func seek(node: int) -> void:
	n0 = node
	n1 = node
	if track.next_count(node) > 0:
		n1 = track.next_of(node, 0)


# swrSpline_getControlPoint: the id whose samples and progress belong to the segment.
func cp(level: int = 0) -> int:
	var n := n0 if level == 0 else n1
	if bf == 0:
		return n
	return track.node_set[n * 8 + (bf >> level)]


# swrSpline_CursorStep, direction 1.
func step_forward() -> void:
	at_start = false
	if at_end:
		return
	var nc := track.next_count(n1)
	if nc == 0:
		at_end = true
		t = 1.0
		return
	var branch := sel if sel < nc else sel % nc
	bf = (bf >> 1) | branch
	n0 = n1
	n1 = track.next_of(n0, branch)


# swrSpline_CursorStep, direction 2.
func step_backward() -> void:
	at_end = false
	if at_start:
		return
	var pc := track.prev_count(n0)
	if pc == 0:
		at_start = true
		t = 0.0
		return
	var dir := track.prev_of(n0, sel if sel < pc else sel % pc)
	bf = 0
	if n0 != track.next_of(dir, 0):
		bf |= 1
	n1 = n0
	n0 = dir


# The stepping half of swrSpline_CursorEvaluate (the cursor never has a velocity here).
func normalize() -> void:
	while t >= 1.0 and not at_end:
		t -= 1.0
		step_forward()
	while t < 0.0 and not at_start:
		t += 1.0
		step_backward()
	t = clampf(t, 0.0, 1.0)


func point() -> Vector3:
	return track.node_pos[n0].bezier_interpolate(track.node_h2[n0], track.node_h1[n1], track.node_pos[n1], t)


func _tangent(at: float) -> Vector3:
	return track.node_pos[n0].bezier_derivative(track.node_h2[n0], track.node_h1[n1], track.node_pos[n1], at)


# swrSpline_EvaluateToMatrix: x right, y along the track, z up (the original's columns),
# origin on the spline. The flat spline's up is always world up.
func matrix() -> Transform3D:
	normalize()
	var tan := _tangent(t)
	if tan.length() < 0.0001:
		tan = _tangent(0.999 if t >= 0.5 else 0.001)
	var right := tan.cross(Vector3.UP)
	var up_axis := right.cross(tan)
	return Transform3D(Basis(right.normalized(), tan.normalized(), up_axis.normalized()), point())


# swrSpline_EvaluateAtOffset.
func at_offset(off: float) -> Transform3D:
	var c := copy()
	c.t += off
	return c.matrix()


# swrSpline_CursorSeekToProgress: progress = control point id * 10 + tenth of the segment.
func seek_to_progress(p: int) -> void:
	var band := p / 10
	if band < track.node_count:
		n0 = band
		n1 = track.next_of(band, 0)
		bf = 0
	else:
		for node in track.node_count:
			var slot := -1
			for s in 8:
				if track.node_set[node * 8 + s] == band:
					slot = s
					break
			if slot < 0:
				continue
			n0 = node
			bf = slot
			n1 = track.next_of(node, slot & 1)
			break
	t = (p - band * 10) * 0.1


# GetTrackMeshAtCursor: the mesh sampled under this tenth of the segment, -1 for none.
func mesh() -> int:
	return track.samples[cp(0) * 10 + mini(int(t * 10.0), 9)]


# swrRace_LapProgress: 0..1 around the lap.
func lap_progress() -> float:
	var pr := track.progress[cp(0)]
	var p := t * pr.y + pr.x
	if track.closed:
		return 0.9999 if p >= 1.0 else p
	return minf(p, 1.0)


# swrRace_AdvanceSplineCursor (0x47f8e0): moves t in steps of 0.01 until the pod's position
# projects onto the cursor's normal plane. Returns [crossed_at, moved_forward, moved_back];
# crossed_at is the fraction of dt at which the pod passed node 0 (or the end), -1 if not.
func advance(pos: Vector3, prev: Vector3, dt: float) -> Array:
	var cross := -1.0
	var fwd := false
	var back := false
	var m := matrix()
	var a := m.basis.y.dot(pos)
	var b := m.basis.y.dot(prev)
	var d := m.basis.y.dot(m.origin)
	while a > d:
		if at_end:
			cross = 0.0 if a - b < 0.01 else (d - b) * dt / (a - b)
			fwd = true
			break
		var old := n0
		t += 0.01
		m = matrix()
		a = m.basis.y.dot(pos)
		b = m.basis.y.dot(prev)
		d = m.basis.y.dot(m.origin)
		if n0 != old and n0 == 0:
			cross = 0.0 if a - b < 0.01 else (d - b) * dt / (a - b)
		fwd = true
	if not fwd and not at_start:
		t -= 0.01
		m = matrix()
		a = m.basis.y.dot(pos)
		d = m.basis.y.dot(m.origin)
		while d > a:
			back = true
			if at_start:
				break
			t -= 0.01
			m = matrix()
			a = m.basis.y.dot(pos)
			d = m.basis.y.dot(m.origin)
		if not at_start:
			t += 0.01
			matrix()
	return [cross, fwd, back]
