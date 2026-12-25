class_name Track
extends Node3D
## Builds a closed track from control points: road ribbon with banking,
## side walls and a trimesh collider. Also answers "where on the track am I".

const STEP := 3.0
const LIGHT_STREAK_OVERLAY := preload("res://scripts/light_streaks.gd")
const SLALOM_FLAG := preload("res://scripts/slalom_flag.gd")
const FINISH_GATE_MODEL := 310
const FINISH_BEAM_SHADER := preload("res://shaders/finish_gate_beam.gdshader")

var curve := Curve3D.new()
var width := 36.0
var wall_height := 4.0
var length := 0.0
var lowest := 0.0
var _point_offsets := PackedFloat32Array()   # original tracks: curve offset of each spline point
var _point_ups: Array[Vector3] = []
var light_streaks := PackedVector3Array() # original Data/LStr positions, world metres
var light_streak_distance := 1500.0      # native units; the credits demo raises this to 10000
var emissive_lights: Array[Dictionary] = []  # extracted neon signs / lamps: {pos, color, range, energy}
var reflective_materials: Array[ShaderMaterial] = []
var lava_points := PackedVector3Array()  # Baroonda clustered lava world positions (for dynamic jungle/volcano blend)
var visual_toggles := 0xFFFFFF00        # viewport zones of the followed/local pod
var _visual_groups: Array = []          # [MeshInstance3D, zone masks, sky]
var _shown_visual_toggles := -1

# Original tracks: the spline graph for SplineCursor, in pod units on Godot axes.
var original := false
var mirrored := false                    # mirror mode: the whole track flipped along Godot X
const MIR := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
var closed := true
var node_count := 0
var node_pos := PackedVector3Array()
var node_h1 := PackedVector3Array()
var node_h2 := PackedVector3Array()
var node_next := PackedInt32Array()      # 3 per node: count, link 0, link 1
var node_prev := PackedInt32Array()
var node_set := PackedInt32Array()       # 8 per node: control point id per branch slot
var progress := PackedVector2Array()     # per control point id: lap progress at t = 0, per segment
var samples := PackedInt32Array()        # per id * 10 + tenth: mesh under the spline, -1 none

# Per mesh: its swrModel_Behavior (unk1 -1 = none) and its spline sample index.
var mesh_unk1 := PackedInt64Array()
var mesh_reaction := PackedInt64Array()
var mesh_zone_off := PackedInt64Array()  # unk20: collision toggles cleared on contact
var mesh_zone_on := PackedInt64Array()   # unk21: collision toggles set on contact
var mesh_sample := PackedInt32Array()

# Collision: one body per collision group; groups with the same zone masks share a physics
# layer (bit = layer index).
var _group_zones: Array[PackedInt64Array] = []   # per layer
var _mask_cache := {}
var _tri_mesh := PackedInt32Array()      # mesh index per collision triangle
var _coll := PackedFloat32Array()        # 9 floats per triangle, metres (object frame for objects)
var _mesh_tris: Array = []               # per mesh: its triangle indices
var _mesh_shape := {}                    # mesh -> TriangleMesh in pod units, built on first use
var _mesh_obj := PackedInt32Array()      # per mesh: animated object of its collision, -1 static

# Animated objects (track.json "objects"): matrices in original coordinates, Transform3D
# with the rows rvec, lvec, uvec as basis columns and pos as origin.
const AXES := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))   # original -> Godot
var _objects: Array[Node3D] = []
var _obj_base: Array[Transform3D] = []   # static transform above the node, in the parent's frame
var _obj_local: Array[Transform3D] = []  # the node's own transform; animations replace parts
var _obj_anims: Array = []               # per object: Array of animation Dictionaries
var _obj_hidden := PackedByteArray()     # 1: a trigger took it away (not drawn, no collision)
var _flags := {}                         # SpawnFlag trigger index -> original flag instance

# Trigger descriptions (swrModel_TriggerDescription, track.json "triggers") and the swrObjTrig
# each one has while it runs (FindOrCreate 0x47c7d0, F0 0x47c390, TriggerHandler 0x47ce60).
const TR_ACTIVE := 1
const TR_FIRED := 2
const TRIG_PROP_MODELS := {
	208: [0, 308],                  # Planet 0 balloon (0x47e400)
	308: [2, 155],                  # Planet 2 giant fish (0x47df6e)
	310: [5, 312],                  # Planet 5 dozer (0x47e1d0)
}
const TRIG_FX_MODELS := {
	0: {0: 252, 1: 251},
	1: {0: 254, 1: 251},            # slot 2 = 196 handled by slalom_flag.gd
	2: {1: 306},
	4: {0: 296, 1: 295, 3: 306, 5: 311},
	6: {0: 307},
	7: {0: 309},
}
var planet := 0
var planet_track := 0
var mesh_trig := PackedInt32Array()      # per mesh: first trigger of its list, -1 none
var special_trig := -1                   # tested every frame: the 104, or the 202 on planet 1
var _trig: Array = []                    # per trigger: its track.json entry
var _trig_flags := PackedInt32Array()    # desc +38: 1 used up, 2 fast only, 4/8/0x10 not on lap 1/2/3, 0x20 players only
var _trig_obj := PackedInt32Array()      # swrObjTrig flags, -1 none
var _trig_t := PackedFloat32Array()      # swrObjTrig +0x10: seconds while active
var _trig_fx := PackedByteArray()        # swrObjTrig FX_SPAWNED (quakes)
var _trig_c := PackedVector3Array()      # desc +0: centre, original coordinates
var _trig_dir := PackedVector3Array()    # desc +12: direction
var _trig_props := {}                    # trigger index -> attached world prop OrigModel
var _trig_fx_nodes := {}                 # FX slot index -> OrigModel (ModelArray2 0x47ddc0)
# Trigger 203's flames (FireTimer/FireLocation on the planet struct): 8 slots, fuse in seconds
# (<= 0 idle, -1 after the race start reset 0x45e5c4), world spot and the pod that drew them.
var _fire_t := PackedFloat32Array([-1, -1, -1, -1, -1, -1, -1, -1])
var _fire_at: Array[Vector3] = [Vector3(), Vector3(), Vector3(), Vector3(), Vector3(), Vector3(), Vector3(), Vector3()]
var _fire_pod: Array = [null, null, null, null, null, null, null, null]
var finish_gate: OrigModel = null
var _finish_beam_mat: ShaderMaterial = null
var _finish_gate_lights: Array[OmniLight3D] = []
var _floodgate_forks: Dictionary = {}      # fork_node -> {trig, open_at_0, pos, anim_obj}
var _floodgate_branch_nodes: Dictionary = {} # branch/exit node -> {fork, branch, exit_node, merge_node, exit_pos}


## points: Array of [Vector3 position, float bank_degrees]
func build(points: Array, road_mat: Material, wall_mat: Material) -> void:
	curve.up_vector_enabled = true
	curve.bake_interval = 1.0
	var n := points.size()
	for i in n + 1:
		var p: Vector3 = points[i % n][0]
		var prev: Vector3 = points[(i - 1 + n) % n][0]
		var next: Vector3 = points[(i + 1) % n][0]
		var t := (next - prev) / 6.0          # Catmull-Rom as Bezier handles
		curve.add_point(p, -t, t)
		curve.set_point_tilt(i, deg_to_rad(points[i % n][1]))
	length = curve.get_baked_length()

	var road := SurfaceTool.new()
	var walls := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := int(length / STEP)
	var prev_f := frame_at(0.0)
	lowest = prev_f.origin.y
	for s in range(1, steps + 1):
		var f := frame_at(length * s / steps)
		lowest = minf(lowest, f.origin.y)
		var v0 := (s - 1) * STEP / 12.0
		var v1 := s * STEP / 12.0
		_strip(road, prev_f, f, -width * 0.5, width * 0.5, 0.0, 0.0, v0, v1)
		_wall(walls, prev_f, f, -1.0, v0, v1)
		_wall(walls, prev_f, f, 1.0, v0, v1)
		prev_f = f

	var mesh := road.commit()
	mesh.surface_set_material(0, road_mat)
	walls.commit(mesh)
	mesh.surface_set_material(1, wall_mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	cs.shape = shape
	body.add_child(cs)
	add_child(body)

	_start_line()


## Loads a track converted by tools/import_track.py from the original game.
func load_original(dir: String) -> String:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/track.json"))
	var pts: Array = info.spline_points
	for i in pts.size() + 1:
		var p: Dictionary = pts[i % pts.size()]
		var pos := _pt(p.pos)
		curve.add_point(pos, _pt(p.h1) - pos, _pt(p.h2) - pos)
	curve.bake_interval = 1.0
	length = curve.get_baked_length()
	for i in pts.size():
		_point_offsets.append(curve.get_closest_offset(_pt(pts[i].pos)) if i > 0 else 0.0)
		_point_ups.append(_pt(pts[i].up).normalized())
	_point_offsets.append(length)
	_point_ups.append(_point_ups[0])
	_load_graph(info)
	_load_objects(info)

	_coll = FileAccess.get_file_as_bytes(dir + "/collision.bin").to_float32_array()
	if mirrored:
		for t in _coll.size() / 9:
			var o := t * 9
			for k in 3:
				_coll[o + k * 3] = -_coll[o + k * 3]
			for k in 3:
				var a := _coll[o + 3 + k]
				_coll[o + 3 + k] = _coll[o + 6 + k]
				_coll[o + 6 + k] = a
	var cm := FileAccess.get_file_as_bytes(dir + "/collmesh.bin")
	_tri_mesh.resize(cm.size() / 2)
	_mesh_tris.resize(mesh_sample.size())
	for m in _mesh_tris.size():
		_mesh_tris[m] = []
	for i in _tri_mesh.size():
		_tri_mesh[i] = cm.decode_u16(i * 2)
		_mesh_tris[_tri_mesh[i]].append(i)
	lowest = INF
	var layers := {}
	for g: Dictionary in info.coll_groups:
		var start := int(g.start)
		var obj := int(g.get("obj", -1))
		var faces := PackedVector3Array()
		faces.resize(int(g.count) * 3)
		for k in faces.size():
			var o := start * 9 + k * 3
			faces[k] = Vector3(_coll[o], _coll[o + 1], _coll[o + 2])
			if obj < 0:
				lowest = minf(lowest, faces[k].y)
		var key := str(g.zone)
		if not layers.has(key):
			layers[key] = _group_zones.size()
			var zones := PackedInt64Array()
			for z in g.zone:
				zones.append(int(z))
			_group_zones.append(zones)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var body := StaticBody3D.new()
		body.collision_layer = 1 << int(layers[key])
		body.collision_mask = 0
		body.set_meta("start", start)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		(self if obj < 0 else _objects[obj]).add_child(body)

	var vis := FileAccess.get_file_as_bytes(dir + "/visual.bin")
	var ranges := {}     # (object, zone condition) -> material -> vertex ranges
	for g: Dictionary in info.groups:
		var obj := -2 if g.has("sky") else int(g.get("obj", -1))
		var zones: Array = g.get("zone", [])
		var key := str([obj, zones])
		if not ranges.has(key):
			ranges[key] = {obj = obj, zones = zones, materials = {}, sky = {}}
		var group: Dictionary = ranges[key]
		if obj == -2:
			group.sky[int(g.material)] = int(g.sky)
		group.materials.get_or_add(int(g.material), []).append(Vector2i(int(g.start), int(g.count)))
	reflective_materials.clear()
	lava_points.clear()
	if planet == 4:
		var lava_cells := {}
		const LAVA_CELL := 24.0
		for ti in _tri_mesh.size():
			var mi := int(_tri_mesh[ti])
			if mi < 0 or mi >= mesh_reaction.size() or (int(mesh_reaction[mi]) & 0x2000) == 0:
				continue
			var o := ti * 9
			var lp := Vector3(
				(_coll[o] + _coll[o + 3] + _coll[o + 6]) * (Pod.UNIT / 3.0),
				(_coll[o + 1] + _coll[o + 4] + _coll[o + 7]) * (Pod.UNIT / 3.0),
				(_coll[o + 2] + _coll[o + 5] + _coll[o + 8]) * (Pod.UNIT / 3.0)
			)
			var key := "%d:%d:%d" % [int(floor(lp.x / LAVA_CELL)), int(floor(lp.y / LAVA_CELL)), int(floor(lp.z / LAVA_CELL))]
			var lc: Dictionary = lava_cells.get_or_add(key, {sum = Vector3.ZERO, n = 0})
			lc.sum = (lc.sum as Vector3) + lp
			lc.n = int(lc.n) + 1
		for lk in lava_cells:
			var lc: Dictionary = lava_cells[lk]
			lava_points.append((lc.sum as Vector3) / float(lc.n))
	var mats: Array = info.get("mats", [])
	var grade_inv := Scenery.highlight_grade_inverse(planet, planet_track)
	var reflective_info := _scan_reflective_materials(mats, planet)
	var emissive_info := _scan_emissive_materials(mats, planet, reflective_info, grade_inv)
	var emissive_clusters := {}
	for key: String in ranges:
		var group: Dictionary = ranges[key]
		var obj: int = group.obj
		var mi := MeshInstance3D.new()
		var built := _visual_mesh(vis, group.materials, mats, mirrored, group.sky, emissive_info, reflective_info, reflective_materials, grade_inv)
		mi.mesh = built
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if obj == -2:    # the shader centres it on the camera: never culled, no shadow or GI
			mi.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			# Single-sheet N64 tunnel roofs and canyons need double-sided casting so sunlight cannot leak inside.
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
			_collect_emissive_lights(vis, group.materials, mats, obj, emissive_info, emissive_clusters)
		(self if obj < 0 else _objects[obj]).add_child(mi)
		_visual_groups.append([mi, group.zones, obj == -2])
	_finalize_emissive_lights(emissive_clusters)
	_inject_tunnel_lights(vis, info, mats)
	set_visual_toggles(visual_toggles)
	for p: Array in info.get("light_streaks", []):
		light_streaks.append(_pt(p))
	if not light_streaks.is_empty() or not emissive_lights.is_empty():
		var lights := LIGHT_STREAK_OVERLAY.new()
		lights.track = self
		add_child(lights)
	# swrRace_LoadTrackScene 0x4655f4..0x46563a: Planet 4 Track 0 extra wave animation (model 297).
	if planet == 4 and planet_track == 0 and FileAccess.file_exists(DataPaths.path("models/297.json")):
		var beach := OrigModel.create(297)
		beach.name = "BeachAnim297"
		if mirrored:
			beach.scale.x = -1.0
		add_child(beach)
	_index_floodgate_forks()
	_spawn_finish_gate()
	return info.name


## Maps each Trigger 307 floodgate cluster (Aquilaris) to its fork node and which branch starts
## open at a.time == 0 vs a.time == dur, matching mirrored geometry when track.mirrored is set.
func _index_floodgate_forks() -> void:
	_floodgate_forks.clear()
	_floodgate_branch_nodes.clear()
	for ti in _trig.size():
		var d: Dictionary = _trig[ti]
		if int(d.type) != 307:
			continue
		var anim_objs: Array = d.get("anim", [])
		if anim_objs.is_empty():
			continue
		var tc := AXES * _trig_c[ti]
		if mirrored:
			tc = MIR * tc
		var best_f := -1
		var best_d := 300.0
		for f in node_count:
			if next_count(f) != 2:
				continue
			var dist := tc.distance_to(node_pos[f])
			if dist < best_d:
				best_d = dist
				best_f = f
		if best_f < 0:
			continue
		var b0 := next_of(best_f, 0)
		var b1 := next_of(best_f, 1)
		var n0 := node_pos[b0]
		var n1 := node_pos[b1]
		var e0_n := next_of(b0, 0) if next_count(b0) > 0 else b0
		var e1_n := next_of(b1, 0) if next_count(b1) > 0 else b1
		var m0_n := next_of(e0_n, 0) if next_count(e0_n) > 0 else e0_n
		var m1_n := next_of(e1_n, 0) if next_count(e1_n) > 0 else e1_n
		var e0 := node_pos[e0_n]
		var e1 := node_pos[e1_n]
		var d0_t0 := INF
		var d0_td := INF
		var d1_t0 := INF
		var d1_td := INF
		var ed0_t0 := INF
		var ed0_td := INF
		var ed1_t0 := INF
		var ed1_td := INF
		var primary_obj := -1
		for raw_oi in anim_objs:
			var oi := int(raw_oi)
			if oi < 0 or oi >= _obj_anims.size():
				continue
			for a: Dictionary in _obj_anims[oi]:
				if int(a.type) != 9:
					continue
				var v: PackedFloat32Array = a.values
				if v.size() < 6:
					continue
				if primary_obj < 0:
					primary_obj = oi
				var p0 := AXES * (_obj_base[oi] * Vector3(v[0], v[1], v[2]))
				var pd := AXES * (_obj_base[oi] * Vector3(v[v.size() - 3], v[v.size() - 2], v[v.size() - 1]))
				if mirrored:
					p0 = MIR * p0
					pd = MIR * pd
				d0_t0 = minf(d0_t0, p0.distance_to(n0))
				d0_td = minf(d0_td, pd.distance_to(n0))
				d1_t0 = minf(d1_t0, p0.distance_to(n1))
				d1_td = minf(d1_td, pd.distance_to(n1))
				ed0_t0 = minf(ed0_t0, p0.distance_to(e0))
				ed0_td = minf(ed0_td, pd.distance_to(e0))
				ed1_t0 = minf(ed1_t0, p0.distance_to(e1))
				ed1_td = minf(ed1_td, pd.distance_to(e1))
				break
		if primary_obj < 0:
			continue
		var open_at_0 := 1 if (d0_t0 < d0_td and d1_t0 > d1_td) else (0 if (d1_t0 < d1_td and d0_t0 > d0_td) else -1)
		var exit_open_at_0 := 1 if (ed0_t0 < ed0_td and ed1_t0 > ed1_td) else (0 if (ed1_t0 < ed1_td and ed0_t0 > ed0_td) else open_at_0)
		if open_at_0 >= 0:
			_floodgate_forks[best_f] = {
				trig = ti,
				open_at_0 = open_at_0,
				exit_open_at_0 = exit_open_at_0,
				pos = tc,
				door_pos = (n0 + n1) * 0.5,
				exit_pos = (e0 + e1) * 0.5,
				anim_obj = primary_obj,
			}
			var info0 := {fork = best_f, branch = 0, exit_node = e0_n, merge_node = m0_n, exit_pos = e0}
			var info1 := {fork = best_f, branch = 1, exit_node = e1_n, merge_node = m1_n, exit_pos = e1}
			_floodgate_branch_nodes[b0] = info0
			_floodgate_branch_nodes[e0_n] = info0
			_floodgate_branch_nodes[b1] = info1
			_floodgate_branch_nodes[e1_n] = info1


func _floodgate_pred_frac(fg: Dictionary, pod_pos_u: Vector3, pod_speed: float, target_pos: Vector3) -> float:
	var ti := int(fg.trig)
	var dur := 1.0
	var t_now := 0.0
	var spd := 0.0
	for a: Dictionary in _obj_anims[int(fg.anim_obj)]:
		if int(a.type) in [8, 9]:
			dur = maxf(float(a.dur), 0.001)
			t_now = clampf(float(a.time), 0.0, dur)
			spd = float(a.speed)
			break
	var v_u := maxf(pod_speed, 120.0)
	var eta_trig := clampf(pod_pos_u.distance_to(fg.pos) / v_u, 0.0, 2.5)
	var eta_door := clampf(pod_pos_u.distance_to(target_pos) / v_u, eta_trig, 4.0)
	var pred_time := 0.0
	if _trig_obj[ti] >= 0 and (_trig_t[ti] + eta_trig) > 3.0:
		var t_at_trig := clampf(t_now + spd * eta_trig, 0.0, dur)
		pred_time = clampf(t_at_trig - spd * maxf(eta_door - eta_trig, 0.0), 0.0, dur)
	else:
		pred_time = clampf(t_now + spd * eta_door, 0.0, dur)
	return pred_time / dur


func _floodgate_eval(fg: Dictionary, pod_pos_u: Vector3, pod_speed: float, cur_branch: int = -1) -> Vector2:
	var open_in := int(fg.open_at_0)
	var open_out := int(fg.exit_open_at_0)
	var f_in := _floodgate_pred_frac(fg, pod_pos_u, pod_speed, fg.door_pos)
	var f_out := _floodgate_pred_frac(fg, pod_pos_u, pod_speed, fg.exit_pos)
	var clear_in_0 := (1.0 - f_in) if open_in == 0 else f_in
	var clear_out_0 := (1.0 - f_out) if open_out == 0 else f_out
	var clear_in_1 := 1.0 - clear_in_0
	var clear_out_1 := 1.0 - clear_out_0
	var open0 := minf(clear_in_0, clear_out_0)
	var open1 := minf(clear_in_1, clear_out_1)
	var closing0 := clear_out_0 < clear_in_0 - 0.02
	var closing1 := clear_out_1 < clear_in_1 - 0.02
	var bad0 := closing0 and clear_out_0 < 0.72 and clear_in_1 > 0.35
	var bad1 := closing1 and clear_out_1 < 0.72 and clear_in_0 > 0.35
	var eff0 := open0 * 0.25 if bad0 else open0
	var eff1 := open1 * 0.25 if bad1 else open1
	if cur_branch in [0, 1] and pod_pos_u.distance_to(fg.door_pos) < 360.0:
		var score0 := eff0 + (0.14 if (cur_branch == 0 and not bad0) else 0.0)
		var score1 := eff1 + (0.14 if (cur_branch == 1 and not bad1) else 0.0)
		var best_b := 0 if score0 >= score1 else 1
		return Vector2(float(best_b), open0 if best_b == 0 else open1)
	var best_b := 0 if eff0 >= eff1 else 1
	return Vector2(float(best_b), open0 if best_b == 0 else open1)


## Returns which branch of fork_node will be open once the approaching pod crosses its Trigger 307,
## or -1 if fork_node is not controlled by a Trigger 307 floodgate.
func floodgate_open_branch(fork_node: int, pod_pos_u: Vector3, pod_speed: float = 400.0, cur_branch: int = -1) -> int:
	if not _floodgate_forks.has(fork_node):
		return -1
	return int(_floodgate_eval(_floodgate_forks[fork_node], pod_pos_u, pod_speed, cur_branch).x)


## Distance to the floodgate doorway when it is predicted to be mid-slide on arrival, else INF.
func floodgate_caution_dist(fork_node: int, pod_pos_u: Vector3, pod_speed: float = 400.0, cur_branch: int = -1, hardcore: bool = false) -> float:
	if not _floodgate_forks.has(fork_node):
		return INF
	var fg: Dictionary = _floodgate_forks[fork_node]
	var door_d := pod_pos_u.distance_to(fg.door_pos)
	var thresh := 0.84 if hardcore else 0.78
	var ti := int(fg.trig)
	var flip_soon := hardcore and door_d < 520.0 and _trig_obj[ti] >= 0 and _trig_t[ti] > 2.3
	if _floodgate_eval(fg, pod_pos_u, pod_speed, cur_branch).y < thresh or flip_soon:
		return door_d
	return INF


## Distance to the floodgate doorway for fork_node, or INF if fork_node is not a Trigger 307 floodgate.
func floodgate_dist(fork_node: int, pod_pos_u: Vector3) -> float:
	if not _floodgate_forks.has(fork_node):
		return INF
	return pod_pos_u.distance_to(_floodgate_forks[fork_node].door_pos)


func is_floodgate_node(node: int) -> bool:
	return _floodgate_branch_nodes.has(node)


## Returns Vector2(exit_dist, caution_dist) while a pod is inside a Trigger 307 floodgate tunnel
## upstream of its branch exit door, else Vector2(INF, INF). Accounts for active exit-door motion
## and the worst-case flip if a trailing pod re-triggers Trigger 307 while the pod is still inside.
func floodgate_tunnel_status(n0: int, n1: int, pod_pos_u: Vector3, pod_speed: float, hardcore: bool = false) -> Vector2:
	var bn: Variant = _floodgate_branch_nodes.get(n1)
	if bn == null:
		bn = _floodgate_branch_nodes.get(n0)
	if bn == null:
		return Vector2(INF, INF)
	var exit_node := int(bn.exit_node)
	var merge_node := int(bn.merge_node)
	var exit_pos: Vector3 = bn.exit_pos
	if n0 == exit_node and n1 == merge_node:
		var fwd := node_pos[merge_node] - exit_pos
		if fwd.length_squared() > 1.0 and (exit_pos - pod_pos_u).dot(fwd.normalized()) < -95.0:
			return Vector2(INF, INF)
	var dist_exit := maxf(pod_pos_u.distance_to(exit_pos), 0.0)
	var fg: Dictionary = _floodgate_forks[int(bn.fork)]
	var ti := int(fg.trig)
	var dur := 1.0
	var t_now := 0.0
	var spd := 0.0
	for a: Dictionary in _obj_anims[int(fg.anim_obj)]:
		if int(a.type) in [8, 9]:
			dur = maxf(float(a.dur), 0.001)
			t_now = clampf(float(a.time), 0.0, dur)
			spd = float(a.speed)
			break
	var eta := clampf(dist_exit / maxf(pod_speed, 120.0), 0.0, 4.0)
	var f_now := t_now / dur
	var f_eta := clampf(t_now + spd * eta, 0.0, dur) / dur
	var open_out := int(fg.exit_open_at_0)
	var my_branch := int(bn.branch)
	var open_now := (1.0 - f_now) if open_out == 0 else f_now
	var open_eta := (1.0 - f_eta) if open_out == 0 else f_eta
	if my_branch == 1:
		open_now = 1.0 - open_now
		open_eta = 1.0 - open_eta
	var open_worst := minf(open_now, open_eta)
	var flip_in := maxf(3.0 - _trig_t[ti], 0.0) if _trig_obj[ti] >= 0 else 0.0
	if flip_in < eta and (hardcore or dist_exit > 120.0):
		var t_at_flip := clampf(t_now + spd * flip_in, 0.0, dur)
		var f_flip := clampf(t_at_flip - spd * (eta - flip_in), 0.0, dur) / dur
		var open_flip := (1.0 - f_flip) if open_out == 0 else f_flip
		if my_branch == 1:
			open_flip = 1.0 - open_flip
		open_worst = minf(open_worst, open_flip)
	var closing := open_eta < open_now - 0.02
	var safe_thresh := 0.88 if hardcore else 0.78
	var need_caution := (open_eta < 0.38) if closing else (open_worst < safe_thresh)
	var caution_d := dist_exit if need_caution else INF
	return Vector2(dist_exit, caution_d)


## swrObjJdge_SetupStartingGrid (0x46568f / 0x465d50..0x466364): places gate01_part (model 310)
## at the start/finish spline matrix lifted +22 units (+6.11 m) and rotated 180° around up.
## Replaces the flat 2D energy quad on nodes[2] with a physical 3D volumetric plasma beam.
func _spawn_finish_gate() -> void:
	if not FileAccess.file_exists(DataPaths.path("models/%d.json" % FINISH_GATE_MODEL)):
		return
	var f := frame_at(0.0 if closed else length)
	var gate := OrigModel.create(FINISH_GATE_MODEL)
	gate.name = "FinishGate310"
	gate.animate = true
	var gate_basis := f.basis * Basis(Vector3.UP, PI)
	gate.transform = Transform3D(gate_basis, f.origin + f.basis.y * (22.0 * Pod.UNIT))
	add_child(gate)
	finish_gate = gate
	_finish_gate_lights.clear()
	if gate.nodes.size() > 2:
		var beam_node := gate.nodes[2]
		for ch in beam_node.get_children():
			if ch is MeshInstance3D:
				(ch as MeshInstance3D).visible = false
		var mat := ShaderMaterial.new()
		mat.shader = FINISH_BEAM_SHADER
		mat.render_priority = 4
		_finish_beam_mat = mat
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		var beam := MeshInstance3D.new()
		beam.name = "FinishBeamVol"
		beam.mesh = box
		beam.material_override = mat
		beam.position = Vector3(-1.0, 0.0, 0.0)
		beam.scale = Vector3(45.5, 6.5, 8.6)
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam.extra_cull_margin = 16384.0
		beam_node.add_child(beam)
		for lx: float in [-11.0, 9.0]:
			var gl := OmniLight3D.new()
			gl.name = "FinishGateLight"
			gl.position = Vector3(lx, 0.0, 0.0)
			gl.omni_range = 16.0
			gl.omni_attenuation = 1.25
			gl.shadow_enabled = false
			gl.distance_fade_enabled = true
			gl.distance_fade_begin = 45.0
			gl.distance_fade_length = 20.0
			beam_node.add_child(gl)
			_finish_gate_lights.append(gl)
	set_finish_gate_color(Color(0.08, 1.0, 0.22, 0.90))


## Tints the finish-gate 3D volumetric energy beam & local lights (countdown R/O/Y -> racing green).
func set_finish_gate_color(c: Color) -> void:
	if _finish_beam_mat != null:
		_finish_beam_mat.set_shader_parameter("beam_color", Vector4(c.r, c.g, c.b, c.a))
	for gl: OmniLight3D in _finish_gate_lights:
		if is_instance_valid(gl):
			gl.light_color = Color(c.r, c.g, c.b)
			gl.light_energy = 1.65 * clampf(c.a, 0.0, 1.0)
			gl.visible = c.a > 0.05


## Original viewport flags: every zone condition on a node's path must share a bit with the
## followed pod. Keep these groups separate so changing floors cannot leave both sets visible.
func set_visual_toggles(toggles: int) -> void:
	visual_toggles = toggles
	if _shown_visual_toggles == toggles:
		return
	_shown_visual_toggles = toggles
	for entry: Array in _visual_groups:
		var visible_group: bool = not (bool(entry[2]) and Scenery.sky_hidden)
		for zone in entry[1]:
			if int(zone) & toggles == 0:
				visible_group = false
				break
		(entry[0] as MeshInstance3D).visible = visible_group


const VIS_VERTEX := 28   # float pos[3], u8 rgba[4], float uv[2], s8 normal[3] + pad


## One surface per original material. Vertices of lit materials carry the original normal; the
## others (baked vertex colours) get their face normal so the sun and GI can light them too.
## sky: material -> layer order for the sky materials.
static func _visual_mesh(vis: PackedByteArray, ranges: Dictionary, mats: Array, flip := false,
		sky := {}, emissive_info := {}, reflective_info := {}, out_refl: Array[ShaderMaterial] = [],
		grade_inv := Vector3.ONE) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for m: int in ranges:
		var n := 0
		for r: Vector2i in ranges[m]:
			n += r.y
		var verts := PackedVector3Array()
		var nrms := PackedVector3Array()
		var cols := PackedColorArray()
		var uvs := PackedVector2Array()
		verts.resize(n)
		nrms.resize(n)
		cols.resize(n)
		uvs.resize(n)
		var i := 0
		for r: Vector2i in ranges[m]:
			for v in range(r.x, r.x + r.y):
				var o := v * VIS_VERTEX
				verts[i] = Vector3(vis.decode_float(o), vis.decode_float(o + 4), vis.decode_float(o + 8))
				nrms[i] = Vector3(vis.decode_s8(o + 24), vis.decode_s8(o + 25), vis.decode_s8(o + 26))
				if flip:
					verts[i].x = -verts[i].x
					nrms[i].x = -nrms[i].x
				cols[i] = Color8(vis[o + 12], vis[o + 13], vis[o + 14], vis[o + 15])
				uvs[i] = Vector2(vis.decode_float(o + 16), vis.decode_float(o + 20))
				i += 1
		for t in range(0, n - 2, 3):
			if flip:
				# A reflection reverses face winding. Swap complete vertices so native culling
				# still selects the same physical side (notably Aquilaris top/underwater faces).
				var v := verts[t + 1]
				verts[t + 1] = verts[t + 2]
				verts[t + 2] = v
				var nrm := nrms[t + 1]
				nrms[t + 1] = nrms[t + 2]
				nrms[t + 2] = nrm
				var col := cols[t + 1]
				cols[t + 1] = cols[t + 2]
				cols[t + 2] = col
				var uv := uvs[t + 1]
				uvs[t + 1] = uvs[t + 2]
				uvs[t + 2] = uv
			var fn := (verts[t + 1] - verts[t]).cross(verts[t + 2] - verts[t])
			for k in 3:
				nrms[t + k] = nrms[t + k].normalized() if nrms[t + k] != Vector3.ZERO else fn.normalized()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = nrms
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var refl: Dictionary = reflective_info.get(m, {}) if sky.get(m, -1) < 0 else {}
		var refl_mode := int(refl.get("mode", 0))
		var shmat := OrigModel.material_from(mats[m] if m >= 0 and m < mats.size() else {}, sky.get(m, -1), true, false, false, refl_mode)
		if refl_mode > 0:
			var ssr_scale := 0.0 if Controls.graphics_quality == 0 else (0.72 if Controls.graphics_quality == 1 else 1.0)
			shmat.set_shader_parameter("reflect_roughness", float(refl.roughness))
			shmat.set_shader_parameter("reflect_kind", int(refl.kind))
			shmat.set_shader_parameter("ssr_strength", float(refl.ssr) * ssr_scale)
			shmat.set_meta("base_ssr", float(refl.ssr))
			out_refl.append(shmat)
		if sky.get(m, -1) < 0 and emissive_info.has(m):
			var em: Dictionary = emissive_info[m]
			shmat.set_shader_parameter("emission_boost", float(em.boost))
			shmat.set_shader_parameter("emissive_grade_inv", grade_inv)
		mesh.surface_set_material(mesh.get_surface_count() - 1, shmat)
	return mesh


## Selective non-mirror reflections on water and sheer ice only (never on loose snow).
static func _scan_reflective_materials(mats: Array, track_planet: int) -> Dictionary:
	var result := {}
	for m in mats.size():
		var mi: Dictionary = mats[m]
		if not bool(mi.get("zcmp", true)):
			continue
		var tex_id := int(mi.get("tex", -1))
		var alpha := int(mi.get("alpha", 0))
		if track_planet == 1 and alpha == 2 and tex_id in [934, 936]:
			# Frosted sheer ice patches & ice-cave glare (never opaque snow 894/896/897/898/900/922)
			result[m] = {mode = 3, kind = 2, roughness = 0.34, ssr = 0.72}
		elif track_planet == 2:
			if alpha == 0 and tex_id in [1189, 1194]:
				result[m] = {mode = 1, kind = 1, roughness = 0.28, ssr = 1.0}
			elif alpha == 2 and tex_id == 1237:
				result[m] = {mode = 2, kind = 1, roughness = 0.26, ssr = 0.85}
		elif track_planet == 4:
			if alpha == 0 and tex_id in [1301, 1322]:
				result[m] = {mode = 1, kind = 1, roughness = 0.30, ssr = 1.0}
			elif alpha == 2 and tex_id in [1303, 1336]:
				result[m] = {mode = 2, kind = 1, roughness = 0.30, ssr = 0.78}
		elif track_planet == 7 and alpha == 2 and tex_id == 1237:
			result[m] = {mode = 2, kind = 1, roughness = 0.28, ssr = 0.75}
	return result


static func _sample_neon_texture(tex_id: int, tex_cache: Dictionary) -> Dictionary:
	if tex_cache.has(tex_id):
		return tex_cache[tex_id]
	var out := {emissive = false, color = Color(1.0, 0.85, 0.65), boost = 0.0, sat_emissive = false, bright_cutout = false}
	var img_tex := OrigModel._texture(tex_id)
	if img_tex == null:
		tex_cache[tex_id] = out
		return out
	var img := img_tex.get_image()
	if img == null or img.is_empty():
		tex_cache[tex_id] = out
		return out
	var w := img.get_width()
	var h := img.get_height()
	var sat_sum := Vector3.ZERO
	var white_sum := Vector3.ZERO
	var op_sum := Vector3.ZERO
	var bright_sat := 0
	var bright_white := 0
	var dark_or_cut := 0
	var opaque_px := 0
	var steps := 12
	for iy in steps:
		var py := clampi(int((float(iy) + 0.5) / float(steps) * float(h)), 0, h - 1)
		for ix in steps:
			var px := clampi(int((float(ix) + 0.5) / float(steps) * float(w)), 0, w - 1)
			var c := img.get_pixel(px, py)
			var mx := maxf(c.r, maxf(c.g, c.b))
			var mn := minf(c.r, minf(c.g, c.b))
			var sat := (mx - mn) / mx if mx > 0.01 else 0.0
			if c.a <= 0.16 or mx < 0.28:
				dark_or_cut += 1
			if c.a > 0.16:
				opaque_px += 1
				op_sum += Vector3(c.r, c.g, c.b)
				if mx >= 0.78 and sat >= 0.55:
					sat_sum += Vector3(c.r, c.g, c.b)
					bright_sat += 1
				elif mx >= 0.90 and mn >= 0.55:
					white_sum += Vector3(c.r, c.g, c.b)
					bright_white += 1
	var sat_ok := bright_sat >= 4 and dark_or_cut >= 6
	var avg_op := op_sum / float(maxi(opaque_px, 1))
	var avg_op_mx := maxf(avg_op.x, maxf(avg_op.y, avg_op.z))
	var cutout_white_ok := dark_or_cut >= 18 and bright_white >= 14 and (bright_sat >= 2 or avg_op_mx >= 0.76)
	if sat_ok:
		var avg := (sat_sum / float(bright_sat)).clamp(Vector3(0.08, 0.08, 0.08), Vector3.ONE)
		out.emissive = true
		out.sat_emissive = true
		out.color = Color(avg.x, avg.y, avg.z)
		out.boost = 1.65
	elif cutout_white_ok:
		var avg_w := ((sat_sum + white_sum) / float(bright_sat + bright_white)).clamp(Vector3(0.25, 0.25, 0.25), Vector3.ONE)
		out.emissive = true
		out.bright_cutout = true
		out.color = Color(avg_w.x, avg_w.y, avg_w.z)
		out.boost = 1.50
	tex_cache[tex_id] = out
	return out


static func _scan_emissive_materials(mats: Array, track_planet: int, reflective_info := {}, grade_inv := Vector3.ONE) -> Dictionary:
	const LAMP_TEX_ALLOW := [103, 340, 939, 1077, 1134, 1229, 1236, 1373, 1374, 1375, 1391, 1392, 1393, 1394, 1402, 1470]
	var light_inv := Vector3(pow(grade_inv.x, 0.45), pow(grade_inv.y, 0.45), pow(grade_inv.z, 0.45))
	var inv_max := maxf(1.0, maxf(light_inv.x, maxf(light_inv.y, light_inv.z)))
	light_inv /= inv_max
	var result := {}
	var tex_cache := {}
	for m in mats.size():
		if reflective_info.has(m):
			continue
		var mi: Dictionary = mats[m]
		if not bool(mi.get("zcmp", true)):
			continue
		var alpha := int(mi.get("alpha", 0))
		var tex_id := int(mi.get("tex", -1))
		var is_lit := bool(mi.get("lit", false))
		var p: Array = mi.get("prim", [0, 0, 0, 0])
		var p_sum := int(p[0]) + int(p[1]) + int(p[2]) + int(p[3])
		var prim_c := Color(1.0, 1.0, 1.0) if p_sum == 0 else Color(float(p[0]) / 255.0, float(p[1]) / 255.0, float(p[2]) / 255.0)
		var tex_info := _sample_neon_texture(tex_id, tex_cache) if tex_id >= 0 else {emissive = false, sat_emissive = false, bright_cutout = false, color = prim_c, boost = 0.0}
		if (alpha == 1 or alpha == 2) and (bool(tex_info.emissive) or tex_id in LAMP_TEX_ALLOW):
			var c: Color = tex_info.color if bool(tex_info.emissive) else prim_c
			var mx := maxf(c.r, maxf(c.g, c.b))
			if mx > 0.20:
				c = c.lerp(Color.WHITE, 0.12)
				c = Color(clampf(c.r * light_inv.x, 0.0, 1.0), clampf(c.g * light_inv.y, 0.0, 1.0), clampf(c.b * light_inv.z, 0.0, 1.0))
				result[m] = {
					color = c,
					boost = 1.95 if track_planet == 5 else 1.55,
					range = 38.0 if track_planet == 5 else 30.0,
					energy = 2.6 if track_planet == 5 else 1.9,
				}
		elif not is_lit and bool(tex_info.sat_emissive):
			var c: Color = tex_info.color
			if p_sum > 0 and p_sum < 1020:
				c = Color(c.r * prim_c.r, c.g * prim_c.g, c.b * prim_c.b)
			c = Color(clampf(c.r * light_inv.x, 0.0, 1.0), clampf(c.g * light_inv.y, 0.0, 1.0), clampf(c.b * light_inv.z, 0.0, 1.0))
			result[m] = {
				color = c,
				boost = 1.85 if track_planet == 5 else 1.35,
				range = 40.0 if track_planet == 5 else 28.0,
				energy = 2.5 if track_planet == 5 else 1.5,
			}
	return result


## Returns smooth 0..1 volcanic caldera heat factor at world_pos on Baroonda (0 jungle, 1 volcano).
func volcano_heat_at(world_pos: Vector3) -> float:
	if planet != 4 or lava_points.is_empty():
		return 0.0
	var min_d2 := INF
	for lp: Vector3 in lava_points:
		var d2 := world_pos.distance_squared_to(lp)
		if d2 < min_d2:
			min_d2 = d2
	var d := sqrt(min_d2)
	var t := clampf((175.0 - d) / (175.0 - 65.0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _collect_emissive_lights(vis: PackedByteArray, ranges: Dictionary, mats: Array,
		obj: int, emissive_info: Dictionary, clusters: Dictionary) -> void:
	if emissive_info.is_empty():
		return
	var obj_xf := Transform3D.IDENTITY
	if obj >= 0 and obj < _objects.size():
		var cur := obj
		var chain := Transform3D.IDENTITY
		while cur >= 0:
			chain = (_obj_base[cur] * _obj_local[cur]) * chain
			cur = -1 if _objects[cur].get_parent() == self else _objects.find(_objects[cur].get_parent())
		obj_xf = chain
	const CELL := 18.0
	for m: int in ranges:
		if not emissive_info.has(m):
			continue
		var em: Dictionary = emissive_info[m]
		var cull := int(mats[m].get("cull", 0)) if m >= 0 and m < mats.size() else 0
		var n_sign := -1.0 if cull == 1 else 1.0
		for r: Vector2i in ranges[m]:
			var count := r.y
			for t in range(0, count - 2, 3):
				var o0 := (r.x + t) * VIS_VERTEX
				var o1 := (r.x + t + 1) * VIS_VERTEX
				var o2 := (r.x + t + 2) * VIS_VERTEX
				var p0 := Vector3(vis.decode_float(o0), vis.decode_float(o0 + 4), vis.decode_float(o0 + 8))
				var p1 := Vector3(vis.decode_float(o1), vis.decode_float(o1 + 4), vis.decode_float(o1 + 8))
				var p2 := Vector3(vis.decode_float(o2), vis.decode_float(o2 + 4), vis.decode_float(o2 + 8))
				if mirrored:
					p0.x = -p0.x; p1.x = -p1.x; p2.x = -p2.x
					var tmp := p1; p1 = p2; p2 = tmp
				var center := (p0 + p1 + p2) * (1.0 / 3.0)
				var fn := (p1 - p0).cross(p2 - p0)
				var fl := fn.length()
				if fl < 1e-4:
					continue
				var out_n := (fn / fl) * n_sign
				var world_pos := (obj_xf * (center + out_n * 1.45)) * Pod.UNIT
				var col: Color = em.color
				var cell_key := "%d:%d:%d:%d" % [m, int(floor(world_pos.x / CELL)), int(floor(world_pos.y / CELL)), int(floor(world_pos.z / CELL))]
				var cl: Dictionary = clusters.get_or_add(cell_key, {
					sum_pos = Vector3.ZERO, wt = 0.0, color = col, range = float(em.range), energy = float(em.energy)
				})
				cl.sum_pos = (cl.sum_pos as Vector3) + world_pos * fl
				cl.wt = float(cl.wt) + fl


func _finalize_emissive_lights(clusters: Dictionary) -> void:
	emissive_lights.clear()
	for k in clusters:
		var cl: Dictionary = clusters[k]
		var wt := float(cl.wt)
		if wt <= 0.0:
			continue
		emissive_lights.append({
			pos = (cl.sum_pos as Vector3) / wt,
			color = cl.color,
			range = float(cl.range),
			energy = float(cl.energy),
		})


## Adds soft overhead light spots + visible ceiling fixtures to enclosed non-glass tunnels
## (Oovo IV prison corridors where sunlight is blocked; Aquilaris relies on camera auto-exposure).
func _inject_tunnel_lights(vis: PackedByteArray, info: Dictionary, mats: Array) -> void:
	if planet != 6 or length <= 10.0:
		return
	var grid := {}
	const CELL_XZ := 32.0
	for g: Dictionary in info.get("groups", []):
		if g.has("sky") or int(g.get("obj", -1)) >= 0:
			continue
		var mat_idx := int(g.get("material", -1))
		var is_glass := false
		if mat_idx >= 0 and mat_idx < mats.size():
			var m_info: Dictionary = mats[mat_idx]
			if int(m_info.get("alpha", 0)) == 2 and not OrigModel._rm_is_zupd_cutout(m_info):
				is_glass = true
		var st := int(g.get("start", 0))
		var cnt := int(g.get("count", 0))
		for t in range(st, st + cnt - 2, 3):
			var o0 := t * VIS_VERTEX
			var o1 := (t + 1) * VIS_VERTEX
			var o2 := (t + 2) * VIS_VERTEX
			var p0 := Vector3(vis.decode_float(o0), vis.decode_float(o0 + 4), vis.decode_float(o0 + 8))
			var p1 := Vector3(vis.decode_float(o1), vis.decode_float(o1 + 4), vis.decode_float(o1 + 8))
			var p2 := Vector3(vis.decode_float(o2), vis.decode_float(o2 + 4), vis.decode_float(o2 + 8))
			if mirrored:
				p0.x = -p0.x; p1.x = -p1.x; p2.x = -p2.x
			var mnx := minf(p0.x, minf(p1.x, p2.x))
			var mxx := maxf(p0.x, maxf(p1.x, p2.x))
			var mnz := minf(p0.z, minf(p1.z, p2.z))
			var mxz := maxf(p0.z, maxf(p1.z, p2.z))
			var mxy := maxf(p0.y, maxf(p1.y, p2.y))
			var tri := [p0, p1, p2, mnx, mxx, mnz, mxz, mxy, is_glass]
			var cx0 := int(floor(mnx / CELL_XZ))
			var cx1 := int(floor(mxx / CELL_XZ))
			var cz0 := int(floor(mnz / CELL_XZ))
			var cz1 := int(floor(mxz / CELL_XZ))
			for cz in range(cz0, cz1 + 1):
				for cx in range(cx0, cx1 + 1):
					grid.get_or_add(Vector2i(cx, cz), []).append(tri)
	var oovo := (planet == 6)
	var spacing := 28.0 if oovo else 22.0
	var lamp_col := Color(0.84, 0.90, 1.0) if oovo else Color(0.56, 0.90, 1.0)
	var lamp_range := 36.0 if oovo else 32.0
	var lamp_energy := 3.8 if oovo else 4.6
	var placed: Array[Vector3] = []
	var s := 12.0
	while s < length:
		var sp := curve.sample_baked(s, true)
		var cell := Vector2i(int(floor(sp.x / CELL_XZ)), int(floor(sp.z / CELL_XZ)))
		var best_opaque := INF
		var has_glass := false
		for tri: Array in grid.get(cell, []):
			if float(tri[7]) < sp.y + 2.0 or sp.x < float(tri[3]) or sp.x > float(tri[4]) or sp.z < float(tri[5]) or sp.z > float(tri[6]):
				continue
			var a: Vector3 = tri[0]
			var b: Vector3 = tri[1]
			var c: Vector3 = tri[2]
			var dx1 := b.x - a.x; var dz1 := b.z - a.z
			var dx2 := c.x - a.x; var dz2 := c.z - a.z
			var denom := dx1 * dz2 - dx2 * dz1
			if absf(denom) < 1e-6:
				continue
			var qx := sp.x - a.x; var qz := sp.z - a.z
			var u := (qx * dz2 - dx2 * qz) / denom
			var v := (dx1 * qz - qx * dz1) / denom
			if u >= -0.02 and v >= -0.02 and u + v <= 1.02:
				var hy := a.y + u * (b.y - a.y) + v * (c.y - a.y)
				var dy := hy - sp.y
				if dy > 2.5 and dy < 40.0:
					if bool(tri[8]):
						has_glass = true
					elif dy < best_opaque:
						best_opaque = dy
		if best_opaque < INF and not has_glass:
			var ceil_pt := Vector3(sp.x, sp.y + best_opaque - 1.3, sp.z)
			var too_close := false
			for prev: Vector3 in placed:
				if prev.distance_squared_to(ceil_pt) < 20.0 * 20.0:
					too_close = true
					break
			if not too_close:
				for em: Dictionary in emissive_lights:
					if (em.pos as Vector3).distance_squared_to(ceil_pt) < 20.0 * 20.0:
						too_close = true
						break
			if not too_close:
				placed.append(ceil_pt)
				emissive_lights.append({
					pos = ceil_pt,
					color = lamp_col,
					range = lamp_range,
					energy = lamp_energy,
				})
		s += spacing
	if not placed.is_empty():
		var fix_mesh := CylinderMesh.new()
		fix_mesh.top_radius = 1.15
		fix_mesh.bottom_radius = 1.35
		fix_mesh.height = 0.28
		fix_mesh.radial_segments = 10
		var fix_mat := StandardMaterial3D.new()
		fix_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fix_mat.albedo_color = Color(1.6, 1.7, 1.95) if oovo else Color(1.4, 2.2, 2.6)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = fix_mesh
		mm.instance_count = placed.size()
		for i in placed.size():
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, placed[i] + Vector3(0.0, 1.05, 0.0)))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "TunnelLightFixtures"
		mmi.multimesh = mm
		mmi.material_override = fix_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


func _load_objects(info: Dictionary) -> void:
	for o: Dictionary in info.get("objects", []):
		var node := Node3D.new()
		var p := int(o.parent)
		(self if p < 0 else _objects[p]).add_child(node)
		_objects.append(node)
		_obj_base.append(_orig_xform(o.base))
		_obj_local.append(_orig_xform(o.rest))
		var anims := []
		for a: Dictionary in o.anims:
			anims.append({type = int(a.type), loop = bool(a.loop), dur = float(a.dur), speed = float(a.speed),
					times = PackedFloat32Array(a.times), values = PackedFloat32Array(a.values),
					time = 0.0, key = 0, reset = true, enabled = true})
		_obj_anims.append(anims)
	_obj_hidden.resize(_objects.size())
	_load_triggers(info)
	_animate(0.0)


# swrObjTrig load step (0x47d380): per type, desc flags and the animations' start state.
func _load_triggers(info: Dictionary) -> void:
	# swrObjJdge_AddTriggersToScene 0x4651f0: attach the trigger lists to their track meshes.
	# swrObjTrig_LoadAndInitializeTriggerModels 0x47ddc0 / FindAndInitializeTriggersInNode 0x47dc40.
	planet = int(info.get("planet", 0))
	planet_track = int(info.get("planet_track", 0))
	_trig = info.get("triggers", [])
	var n := _trig.size()
	_trig_flags.resize(n)
	_trig_obj.resize(n)
	_trig_t.resize(n)
	_trig_fx.resize(n)
	_trig_c.resize(n)
	_trig_dir.resize(n)
	for i in n:
		var d: Dictionary = _trig[i]
		_trig_c[i] = Vector3(d.c[0], d.c[1], d.c[2])
		_trig_dir[i] = Vector3(d.dir[0], d.dir[1], d.dir[2])
		_trig_obj[i] = -1
		var f := int(d.flags)
		match int(d.type):
			108:
				if FileAccess.file_exists(DataPaths.path("models/197.json")) and FileAccess.file_exists(DataPaths.path("models/196.json")):
					var flag := SLALOM_FLAG.new()
					flag.name = "SlalomFlag%d" % i
					add_child(flag)
					flag.setup()
					var at := _trig_c[i] + Vector3(8.0, 0.0, -24.0)
					flag.position = Vector3(-at.x if mirrored else at.x, at.z, -at.y) * Pod.UNIT
					if mirrored:
						flag.scale.x = -1.0
					_flags[i] = flag
			100, 212:
				f |= 2
			102:
				_disable_coll(int(d.obj))
			202:
				f |= 2
				if planet == 1:
					special_trig = i
			104:
				special_trig = i
			105:
				f |= 0x20
				_nsafs(d, true, true, false, 0.6)
			203:
				f |= 0x20
			208, 308:
				_find_or_create(i)
				_trig_obj[i] = TR_ACTIVE
				_own_speed(d, 1.0)
				_spawn_trig_prop(i, int(d.type), int(d.obj))
			211, 310:
				f |= 1
				if int(d.type) == 310:
					_spawn_trig_prop(i, 310, int(d.obj))
				elif planet == 4 or planet == 5:
					_spawn_flame_prop(i, d)
			213:
				f |= 0x24
			306:
				f |= 0x24 | (8 if randf() < 0.5 else 0)
			307:
				_nsafs(d, false, true, false, 1.0)
			312:
				f |= 0x20
				_nsafs(d, true, true, false, 1.0)
			314:
				f |= 0x20
				_hide(int(d.obj))
			501:
				_hide(int(d.obj))
		_trig_flags[i] = f


## swrModel_NodeSetAnimationFlagsAndSpeed: on the pivot nodes under the affected node, the
## first rotation and translation animation lose ENABLED/LOOP (off_*) or gain ENABLED (on), and
## the speed turns: -speed when it ran forward, else +speed.
func _nsafs(d: Dictionary, off_enabled: bool, off_loop: bool, on_enabled: bool, speed: float) -> void:
	for o in d.anim:
		for ty in [8, 9]:
			for a: Dictionary in _obj_anims[int(o)]:
				if a.type == ty:
					if off_enabled:
						a.enabled = false
					if off_loop:
						a.loop = false
					if on_enabled:
						a.enabled = true
					a.speed = -speed if a.speed > 0.0 else speed
					break


## The affected node's own first rotation and translation animation (swrObjTrig +0x40/+0x44).
func _own_anims(d: Dictionary) -> Array:
	var out := []
	var o := int(d.own)
	if o >= 0:
		for ty in [8, 9]:
			for a: Dictionary in _obj_anims[o]:
				if a.type == ty:
					out.append(a)
					break
	return out


func _own_speed(d: Dictionary, speed: float) -> void:
	# swrObjTrig_AnimationActive 0x47bf20 / EnableFXAnimation 0x47bea0.
	for a: Dictionary in _own_anims(d):
		a.speed = speed


## swrObjTrig_FindOrCreate: the running trigger object, or a new one whose own animations
## stand at time 0 with speed 0; false while it is fired.
## swrObjTrig_MaybeResetAnimation 0x47bf70 / EnableFXAnimation 0x47bea0 / StopFXAnimation 0x47bee0.
func _find_or_create(i: int) -> bool:
	if _trig_obj[i] >= 0:
		return _trig_obj[i] & TR_FIRED == 0
	_trig_obj[i] = 0
	_trig_t[i] = 0.0
	_trig_fx[i] = 0
	for a: Dictionary in _own_anims(_trig[i]):
		a.time = 0.0
		a.speed = 0.0
	return true


## NodeModifyFlags(node, 2, -4, 0x10, 3) and (node, 0, -3, 0x10, 3): not drawn, no collision.
func _hide(o: int) -> void:
	if o < 0 or _obj_hidden[o]:
		return
	_objects[o].visible = false
	_hide_tree(_objects[o])


func _hide_tree(n: Node) -> void:
	for c in n.get_children():
		if c is StaticBody3D:
			(c as StaticBody3D).collision_layer = 0
		elif c is Node3D:
			var o := _objects.find(c)
			if o >= 0:
				_obj_hidden[o] = 1
			_hide_tree(c)
	var me := _objects.find(n)
	if me >= 0:
		_obj_hidden[me] = 1


## Clears collision layers on a shatterable object while keeping its visual mesh visible until hit.
func _disable_coll(o: int) -> void:
	if o < 0 or o >= _objects.size() or _objects[o] == null:
		return
	_disable_coll_tree(_objects[o])


func _disable_coll_tree(n: Node) -> void:
	for c in n.get_children():
		if c is StaticBody3D:
			(c as StaticBody3D).collision_layer = 0
		elif c is Node3D:
			_disable_coll_tree(c)


## swrRace_ActivateTriggersInRange (0x476ac0): walks a trigger list for one pod. A trigger
## spans a vertical strip of width w across its centre, perpendicular to dir in the ground
## plane, h high; crossing types (102, 104) fire on passing through dir's plane inside the strip.
func activate_triggers(pod: Pod, head: int, pos: Vector3, lap: int) -> void:
	var i := head
	var guard := 0
	while i >= 0 and guard < 256:
		guard += 1
		var d: Dictionary = _trig[i]
		var f := _trig_flags[i]
		var skip := f & 1 != 0 or (f & 2 != 0 and pod.speed_value < 150.0) or (f & 0x20 != 0 and pod.ai) \
				or (lap == 0 and f & 4 != 0) or (lap == 1 and f & 8 != 0) or (lap == 2 and f & 0x10 != 0)
		if not skip and _find_or_create(i):
			var p := _orig(pos)
			var c := _trig_c[i]
			var dir := _trig_dir[i]
			var h := float(d.w) * 0.5
			var hz := float(d.h) * 0.5
			var a2 := Vector2(c.x - h * dir.y, c.y + h * dir.x)
			var ab := Vector2(c.x + h * dir.y, c.y - h * dir.x) - a2
			var p2 := Vector2(p.x, p.y)
			var t := 0.0
			if ab.length_squared() > 0.001:
				t = (p2 - a2).dot(ab) / ab.length_squared()
			var in_z := p.z > c.z - hz and p.z < c.z + hz
			var ty := int(d.type)
			var hit := false
			if ty == 102 or ty == 104:
				if t > 0.0 and t < 1.0 and in_z:
					var cd := c.dot(dir)
					hit = (_orig(pod.position_prev).dot(dir) > cd) == (p.dot(dir) < cd)
			else:
				hit = in_z and (a2 + ab * clampf(t, 0.0, 1.0)).distance_squared_to(p2) < h * h
			if hit:
				_trigger(i, pod)
		i = int(d.next)


## Pod units, Godot axes -> original coordinates (z up).
func _orig(v: Vector3) -> Vector3:
	return Vector3(-v.x if mirrored else v.x, -v.z, v.y)


# swrRace_TriggerHandler (0x47ce60) per type; crash and 314/501 follow
# swrObjTrig_HandleCrashHitTrigger 0x47ca90 / Handle314Or501Trigger 0x47cd90.
func _trigger(i: int, pod: Pod) -> void:
	var d: Dictionary = _trig[i]
	match int(d.type):
		108:
			_hide(int(d.obj))
			if _flags.has(i):
				_flags[i].hit(pod.global_position - pod.position_prev * Pod.UNIT)
			_trig_obj[i] |= TR_FIRED | TR_ACTIVE
			_trig_t[i] = 0.0
		100, 102, 201, 202, 212:                           # HandleCrashHitTrigger 0x47cb60
			match int(d.type):
				201: pod.trigger_hit(25.0, 100.0)
				202: pod.trigger_hit(2.5, 600.0)
				102: pod.trigger_hit(2.5, 300.0)
			Sfx.play_spatial_range(0x39, 6, pod.global_position, randf() * 0.15 + 0.25, 1.0, 10.0, 500.0)
			_spawn_trig_fx(int(d.type), pod.global_position, -pod.global_basis.z)
			_hide(int(d.obj))
			_trig_obj[i] |= TR_FIRED | TR_ACTIVE
			_trig_t[i] = 0.0
		101:
			_trig_obj[i] |= TR_ACTIVE
			var own := _own_anims(d)
			if not own.is_empty() and own[0].type == 8:
				own[0].loop = false
				if _trig_t[i] > 3.0:
					_trig_t[i] = 0.0
					own[0].speed = -20.0 if own[0].speed > 0.0 else 20.0
		103:
			_hide(int(d.obj))
			_trig_flags[i] |= 1
			_trig_obj[i] = -1
		104:
			pod.trigger_explode()
		105, 312:
			_trig_obj[i] |= TR_ACTIVE
			_trig_flags[i] |= 1
			_nsafs(d, false, false, true, 0.6)
			ChaseCamera.quake(0.05, 4.0)
			_trig_t[i] = 0.0
		106:
			_fire_volley(pod)
		213, 306:
			_trig_flags[i] |= 1
			ChaseCamera.quake(0.25, 8.0)
			_trig_obj[i] = TR_ACTIVE
			_trig_t[i] = 0.0
		304:
			_own_speed(d, 1.0)
			_trig_flags[i] |= 1
			_trig_obj[i] = -1
		307:
			_trig_obj[i] |= TR_ACTIVE
			if _trig_t[i] > 3.0:
				_trig_t[i] = 0.0
				_nsafs(d, false, true, false, 1.0)
		203:                                               # the first touch fires at once, then every 3 s
			if _trig_obj[i] & TR_ACTIVE == 0:
				_trig_t[i] = 100.0
			_trig_obj[i] |= TR_ACTIVE
			if _trig_t[i] > 3.0:
				_trig_t[i] = 0.0
				Sfx.play(0x30, 7, 0.25, 1.0)
				_fire_volley(pod)
		314, 501:
			_spawn_trig_fx(int(d.type), pod.global_position)
			_trig_flags[i] |= 1


## 0x47e450: every idle slot gets a fuse of 2..8 s and the spline spot the pod reaches by then
## (fuse · 2/7 · speed/300 · 1.2 segments ahead), ±100 aside and 8 below.
func _fire_volley(pod: Pod) -> void:
	if pod.cursor == null:
		return
	for k in 8:
		if _fire_t[k] > 0.0:
			continue
		var t := randf() * 6.0 + 2.0
		_fire_t[k] = t
		var m := pod.cursor.at_offset(t * 0.285714 * pod.speed_value * 0.0033333 * 1.2)
		_fire_at[k] = (m.origin + Vector3(randf() * 200.0 - 100.0, -8.0, randf() * 200.0 - 100.0)) * Pod.UNIT
		_fire_pod[k] = pod

## 0x47e605..0x47e713: the fuses burn down and trigger 0x6e (planet 6) or 0x43 (other planets)
## at 0.8 s, followed by spatial 0x43 (1000..2000 u) when the Smok type 2 flame starts at 0.0 s.
func _update_fires(dt: float) -> void:
	for k in 8:
		if _fire_t[k] <= 0.0:
			continue
		var before := _fire_t[k]
		_fire_t[k] -= dt
		if before > 0.8 and _fire_t[k] <= 0.8:
			var cue := 0x6e if planet == 6 else 0x43
			var vol := (0.8 if planet == 6 else 0.5) + 0.2 * randf()
			Sfx.play(cue, 7, 0.2 + 0.1 * randf(), vol)
		if _fire_t[k] <= 0.0:
			Sfx.play_spatial_range(0x43, 6, _fire_at[k], 0.1 + 0.08 * randf(),
					0.8 + 0.2 * randf(), 1000.0, 2000.0)
			if is_instance_valid(_fire_pod[k]):
				(_fire_pod[k] as Pod).spawn_flame(_fire_at[k], 5.0, 5.0)

# swrObjTrig_F0: active triggers count their time; quakes end after 4 s, collapses take the
# node away at 1.5 s and stop shaking 2.2 s later (SpawnEarthquakeShake 0x47c190).
# swrObjTrig_F2 0x47c500 / F4 0x47c710 / MaybeResetCameraShake 0x47c330.
func _update_triggers(dt: float) -> void:
	for i in _trig_obj.size():
		var s := _trig_obj[i]
		if s < 0 or s & TR_ACTIVE == 0:
			continue
		_trig_t[i] += dt
		match int(_trig[i].type):
			108:
				if _trig_t[i] >= 2.2:
					_trig_flags[i] |= 1
					_trig_obj[i] = -1
			105, 312:
				if _trig_t[i] > 4.0:
					ChaseCamera.quake(0.0, 0.0)
					_trig_obj[i] = -1
			213, 306:
				if not _trig_fx[i]:
					if _trig_t[i] > 1.5:
						_trig_fx[i] = 1
						var at := _trig_c[i]
						_spawn_trig_fx(int(_trig[i].type),
								Vector3(-at.x if mirrored else at.x, at.z, -at.y) * Pod.UNIT)
						_hide(int(_trig[i].obj))
						_trig_t[i] = 0.0
				elif _trig_t[i] > 2.2:
					ChaseCamera.quake(0.0, 0.0)
					_trig_obj[i] = -1
	for fx: OrigModel in _trig_fx_nodes.values():
		if fx.visible and fx.fx_anims_done():
			fx.visible = false
			fx.animate = false


## Attach a native ModelArray1 prop (308 balloon, 155 giant fish, 312 dozer) to its trigger
## locator object (0x47d47c / 0x47d714 / 0x47d7bd).
func _spawn_trig_prop(i: int, ty: int, obj: int) -> void:
	if obj < 0 or obj >= _objects.size():
		return
	var spec: Array = TRIG_PROP_MODELS.get(ty, [])
	if spec.size() < 2 or planet != int(spec[0]):
		return
	var mid := int(spec[1])
	if not FileAccess.file_exists(DataPaths.path("models/%d.json" % mid)):
		return
	var prop := OrigModel.create(mid)
	prop.name = "TrigProp%d_%d" % [i, mid]
	if mirrored:
		prop.scale.x = -1.0
	_objects[obj].add_child(prop)
	_trig_props[i] = prop


## Trigger 211 (Planet 4/5): place animated flame model 317 using trigger center - 0.5*h and dir
## orthonormalized with world +Z (0x47d533..0x47d6b7); Planet 5 scales by 2.4 (0x47e220).
func _spawn_flame_prop(i: int, d: Dictionary) -> void:
	if not FileAccess.file_exists(DataPaths.path("models/317.json")):
		return
	var lvec := _trig_dir[i].normalized()
	if lvec.length_squared() < 1e-6:
		lvec = Vector3(0.0, 1.0, 0.0)
	var rvec := lvec.cross(Vector3(0.0, 0.0, 1.0))
	if rvec.length_squared() < 1e-6:
		rvec = Vector3(1.0, 0.0, 0.0)
	rvec = rvec.normalized()
	var uvec := rvec.cross(lvec).normalized()
	var orig_pos := _trig_c[i] - Vector3(0.0, 0.0, 0.5 * float(d.get("h", 0.0)))
	var t := Transform3D(AXES * Basis(rvec, lvec, uvec) * AXES.transposed(), AXES * orig_pos * Pod.UNIT)
	if mirrored:
		t = Transform3D(MIR * t.basis * MIR, MIR * t.origin) * Transform3D(MIR, Vector3.ZERO)
	if planet == 5:
		t.basis = t.basis * Basis.from_scale(Vector3.ONE * 2.4)
	var prop := OrigModel.create(317)
	prop.name = "TrigFlame%d" % i
	prop.transform = t
	add_child(prop)
	_trig_props[i] = prop


## swrObjTrig_F2 (0x47c500): trigger burst / rock shatter FX from ModelArray2 (0x47ddc0).
func _spawn_trig_fx(ty: int, world_pos: Vector3, pod_fwd := Vector3.ZERO) -> void:
	var slot := 0
	match ty:
		100, 102, 201, 212, 314: slot = 0
		202, 306: slot = 1
		213: slot = 3
		501: slot = 5
		_: return
	var mid := int(TRIG_FX_MODELS.get(planet, {}).get(slot, -1))
	if mid < 0 or not FileAccess.file_exists(DataPaths.path("models/%d.json" % mid)):
		return
	var fx: OrigModel = _trig_fx_nodes.get(slot)
	if not is_instance_valid(fx):
		fx = OrigModel.create(mid)
		fx.name = "TrigFxSlot%d_%d" % [slot, mid]
		fx.top_level = true
		add_child(fx)
		_trig_fx_nodes[slot] = fx
	var off := pod_fwd * 12.0 if ty == 102 else Vector3(0.0, 20.0, 0.0)
	fx.global_transform = Transform3D(MIR if mirrored else Basis.IDENTITY,
			world_pos + off * Pod.UNIT)
	fx.reset_fx_anims(1.0)
	fx.visible = true
	fx.animate = true


static func _orig_xform(a: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])),
			Vector3(a[9], a[10], a[11]))


func _physics_process(dt: float) -> void:
	if not _trig_obj.is_empty():
		_update_triggers(dt)
		_update_fires(dt)
	if not _objects.is_empty():
		_animate(dt)


# swrModel_UpdateAnimations: every animation advances its time and sets the part of its
# node's transform it drives (8 axis-angle rotation, 9 translation, 0xA scale).
# Reset physics interpolation whenever a looping key wraps/teleports across frames.
func _animate(dt: float) -> void:
	for i in _objects.size():
		var m := _obj_local[i]
		var any_wrapped := false
		for a: Dictionary in _obj_anims[i]:
			if not a.enabled:
				continue
			var f := _anim_step(a, dt)
			if a.get("wrapped", false):
				any_wrapped = true
			var k: int = a.key
			var v: PackedFloat32Array = a.values
			match a.type:
				8:
					var q0 := _axis_angle(v, k)
					var q1 := _axis_angle(v, k + 1)
					if q0.dot(q1) < 0.0:
						q1 = -q1
					var q := q0.slerp(q1, f) if f > 0.0 else q0
					var s := Vector3(m.basis.x.length(), m.basis.y.length(), m.basis.z.length())
					m.basis = Basis(q) * Basis.from_scale(s)
				9:
					m.origin = Vector3(v[k * 3], v[k * 3 + 1], v[k * 3 + 2]).lerp(
							Vector3(v[k * 3 + 3], v[k * 3 + 4], v[k * 3 + 5]), f)
				0xA:
					var s := Vector3(v[k * 3], v[k * 3 + 1], v[k * 3 + 2]).lerp(
							Vector3(v[k * 3 + 3], v[k * 3 + 4], v[k * 3 + 5]), f)
					m.basis = m.basis.orthonormalized() * Basis.from_scale(s)
		_obj_local[i] = m
		var w := _obj_base[i] * m
		var t := Transform3D(AXES * w.basis * AXES.transposed(), AXES * w.origin * Pod.UNIT)
		var new_xf := Transform3D(MIR * t.basis * MIR, MIR * t.origin) if mirrored else t
		var prev_xf := _objects[i].transform
		_objects[i].transform = new_xf
		if any_wrapped or prev_xf.origin.distance_squared_to(new_xf.origin) > 9.0:
			_objects[i].reset_physics_interpolation()


# swrModel_AnimationUpdateTime: time moves by speed * dt (not on the first update after
# loading), loops or stops at the end; returns the blend factor between keys key and key + 1.
static func _anim_step(a: Dictionary, dt: float) -> float:
	a["wrapped"] = false
	if a.reset:
		a.reset = false
	else:
		a.time += a.speed * dt
	var lo: float = a.get("lo", 0.0)                  # loop points (puppet clips)
	var hi: float = a.get("hi", a.dur)
	if a.time > hi or a.time < lo:
		if a.loop and hi > lo:
			a.time = lo + fposmod(a.time - lo, hi - lo)
			a["wrapped"] = true
		else:
			a.time = clampf(a.time, lo, hi)
	var times: PackedFloat32Array = a.times
	if times.size() < 2:
		a.key = 0
		return 0.0
	var k: int = a.key
	while k > 0 and a.time < times[k]:
		k -= 1
	while k < times.size() - 2 and a.time > times[k + 1]:
		k += 1
	a.key = k
	if a.time <= times[k] or times[k + 1] <= times[k]:
		return 0.0
	return minf((a.time - times[k]) / (times[k + 1] - times[k]), 1.0)


static func _axis_angle(v: PackedFloat32Array, k: int) -> Quaternion:
	var axis := Vector3(v[k * 4], v[k * 4 + 1], v[k * 4 + 2])
	if axis.length_squared() < 1e-12 or absf(v[k * 4 + 3]) < 0.0001:
		return Quaternion.IDENTITY
	return Quaternion(axis.normalized(), deg_to_rad(v[k * 4 + 3]))


static func _vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _pt(a: Array) -> Vector3:
	return Vector3(-a[0] if mirrored else a[0], a[1], a[2])


func _load_graph(info: Dictionary) -> void:
	original = true
	closed = info.closed
	for nd: Dictionary in info.nodes:
		node_pos.append(_pt(nd.pos))
		node_h1.append(_pt(nd.h1))
		node_h2.append(_pt(nd.h2))
		node_next.append_array(_links(nd.next))
		node_prev.append_array(_links(nd.prev))
		for s in 8:
			node_set.append(int(nd.set[s]))
	node_count = node_pos.size()
	for p: Array in info.progress:
		progress.append(Vector2(p[0], p[1]))
	for s in info.samples:
		samples.append(int(s))
	for m: Dictionary in info.meshes:
		var b = m.b
		mesh_sample.append(int(m.s))
		_mesh_obj.append(int(m.get("o", -1)))
		mesh_trig.append(int(m.get("t", -1)))
		mesh_unk1.append(int(b[0]) if b != null else -1)
		mesh_reaction.append(int(b[1]) if b != null else 0)
		mesh_zone_off.append(int(b[2]) if b != null else 0)
		mesh_zone_on.append(int(b[3]) if b != null else 0)


static func _links(a: Array) -> PackedInt32Array:
	var arr := PackedInt32Array([a.size(), -1, -1])
	for i in mini(a.size(), 2):
		arr[1 + i] = int(a[i])
	return arr


func next_count(n: int) -> int:
	return node_next[n * 3]


func next_of(n: int, i: int) -> int:
	return node_next[n * 3 + 1 + i]


func prev_count(n: int) -> int:
	return node_prev[n * 3]


func prev_of(n: int, i: int) -> int:
	return node_prev[n * 3 + 1 + i]


## Physics layers of the collision groups switched on by a pod's collision toggles: a group
## counts when each of its zone masks shares a bit with the toggles.
func collision_mask_for(toggles: int) -> int:
	if _group_zones.is_empty():
		return 1
	if _mask_cache.has(toggles):
		return _mask_cache[toggles]
	var mask := 0
	for gi in _group_zones.size():
		var on := true
		for z in _group_zones[gi]:
			if z & toggles == 0:
				on = false
				break
		if on:
			mask |= 1 << gi
	_mask_cache[toggles] = mask
	return mask


## Mesh index of a physics ray hit, -1 on the test track.
func mesh_of(hit: Dictionary) -> int:
	var start: int = hit.collider.get_meta("start", -1)
	if start < 0:
		return -1
	return _tri_mesh[start + hit.face_index]


## Builds TriangleMesh acceleration structures for all meshes referenced by spline samples
## during loading, eliminating first-contact hitches during gameplay.
func prewarm_mesh_shapes() -> void:
	for m in samples:
		if m >= 0 and m < _mesh_tris.size() and not _mesh_shape.has(m):
			_build_mesh_shape(m)


func _build_mesh_shape(m: int) -> void:
	var tris: Array = _mesh_tris[m]
	var tm: TriangleMesh = null
	if not tris.is_empty():
		var f := PackedVector3Array()
		f.resize(tris.size() * 3)
		for j in tris.size():
			for k in 3:
				var o: int = tris[j] * 9 + k * 3
				f[j * 3 + k] = Vector3(_coll[o], _coll[o + 1], _coll[o + 2]) / Pod.UNIT
		tm = TriangleMesh.new()
		tm.create_from_faces(f)
	_mesh_shape[m] = tm


## Ray against one mesh only (pod units), both faces; {} on a miss.
func ray_mesh(m: int, from: Vector3, dir: Vector3) -> Dictionary:
	if m < 0 or m >= _mesh_tris.size():
		return {}
	if not _mesh_shape.has(m):
		_build_mesh_shape(m)
	var shape: TriangleMesh = _mesh_shape[m]
	if shape == null:
		return {}
	var o := _mesh_obj[m] if m < _mesh_obj.size() else -1
	if o < 0:
		return shape.intersect_ray(from, dir)
	if _obj_hidden[o]:
		return {}
	# Animated object: its faces are in the object frame.
	var t := _objects[o].global_transform
	var inv := t.affine_inverse()
	var h := shape.intersect_ray(inv * (from * Pod.UNIT) / Pod.UNIT, inv.basis * dir)
	if not h.is_empty():
		h.position = t * (h.position * Pod.UNIT) / Pod.UNIT
		h.normal = (inv.basis.transposed() * h.normal).normalized()
	return h


## Position and orientation at a track offset; -Z is the driving direction.
func frame_at(offset: float) -> Transform3D:
	var o := fposmod(offset, length)
	var p := curve.sample_baked(o, true)
	var ahead := curve.sample_baked(fposmod(o + 1.0, length), true)
	var behind := curve.sample_baked(fposmod(o - 1.0, length), true)
	var fwd := (ahead - behind).normalized()
	var up := curve.sample_baked_up_vector(o, true)
	if not _point_offsets.is_empty():
		var i := clampi(_point_offsets.bsearch(o) - 1, 0, _point_ups.size() - 2)
		var span := maxf(_point_offsets[i + 1] - _point_offsets[i], 0.001)
		up = _point_ups[i].slerp(_point_ups[i + 1], clampf((o - _point_offsets[i]) / span, 0.0, 1.0))
	var right := fwd.cross(up).normalized()
	up = right.cross(fwd).normalized()
	return Transform3D(Basis(right, up, -fwd), p)


func offset_of(world_pos: Vector3) -> float:
	return curve.get_closest_offset(to_local(world_pos))


func _strip(st: SurfaceTool, a: Transform3D, b: Transform3D, x0: float, x1: float,
		y0: float, y1: float, v0: float, v1: float) -> void:
	var a0 := a.origin + a.basis.x * x0 + a.basis.y * y0
	var a1 := a.origin + a.basis.x * x1 + a.basis.y * y1
	var b0 := b.origin + b.basis.x * x0 + b.basis.y * y0
	var b1 := b.origin + b.basis.x * x1 + b.basis.y * y1
	var u0 := x0 / 12.0
	var u1 := x1 / 12.0
	_quad(st, [a0, a1, b1, b0], [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)],
			[a.basis.y, a.basis.y, b.basis.y, b.basis.y])


func _wall(st: SurfaceTool, a: Transform3D, b: Transform3D, side: float, v0: float, v1: float) -> void:
	var half := width * 0.5
	var lean := 1.2 * side                 # walls lean outward a little
	var a0 := a.origin + a.basis.x * half * side
	var b0 := b.origin + b.basis.x * half * side
	var a1 := a0 + a.basis.y * wall_height + a.basis.x * lean
	var b1 := b0 + b.basis.y * wall_height + b.basis.x * lean
	var na := -a.basis.x * side
	var nb := -b.basis.x * side
	_quad(st, [a0, a1, b1, b0], [Vector2(0, v0), Vector2(0.4, v0), Vector2(0.4, v1), Vector2(0, v1)],
			[na, na, nb, nb])


func _quad(st: SurfaceTool, p: Array, uv: Array, n: Array) -> void:
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(n[i])
		st.set_uv(uv[i])
		st.add_vertex(p[i])


func _start_line() -> void:
	var f := frame_at(0.0)
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(width, 3.0)
	mi.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.95, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(1, 1, 0.9)
	mat.emission_energy_multiplier = 0.4
	mi.material_override = mat
	add_child(mi)
	mi.global_transform = Transform3D(f.basis, f.origin + f.basis.y * 0.05)
