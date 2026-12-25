class_name OrigModel
extends Node3D
## A model converted from the original by tools/import_model.py (data/models/<id>.json + .bin,
## textures in data/textures). The node tree keeps the original matrices; the root turns
## the original axes (Z up) into Godot's and scales original units to metres.
## Plays the model's own animations (swrModel_UpdateAnimations) while `animate` is on.

const AXES := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
const VERTEX := 28   # float pos[3], u8 rgba[4], float uv[2], s8 normal[3] + pad

var model_id := -1
var animate := true:
	set(v):
		animate = v
		_sync_anim_processing()
## The hangar has a separate walking pilot. Race models keep their seated pilot.
var hide_seated_pilot := false
var removed_seated_surfaces := 0
var is_hd := false
var nodes: Array[Node3D] = []
var _rest: Array[Transform3D] = []   # original local matrix of each node
var _pivot: Array[Vector3] = []
var _anims := []                     # per animation: {node, mat, state}
var _materials: Array[ShaderMaterial] = []
var _prim_rest: Array[Vector4] = []
var _root: Node3D
var _alt: Array = []                 # pods: parent node per AltN cell; alt models: node per entry
var _scene_rest := {}                # full-size display pose per node index (data/display_scene.json)
var _selection_rest := {}            # the imported selection pose for the same nodes
var _part_index := {}                # node name -> index
var _scene_pose := false

static var use_hd_models := true
static var _shaders := {}
static var _scene_data := {}
static var _hd_scene_data := {}
static var _hd_scene_loaded := false
## Races: Godot lights the original materials (sun, shadows, GI); the hangar keeps the
## original vertex lighting. Set before models are built.
static var shaded := false
## Tracks carry pre-baked vertex lighting; only true when Scenery builds a full lit world.
static var track_shaded := false
static var _textures := {}
static var _hd_textures := {}


static func has_hd_models() -> bool:
	var dir := DataPaths.path("hd/models")
	if not DirAccess.dir_exists_absolute(dir):
		return false
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".json"):
			return true
	return false


static func model_path(id: int) -> String:
	if use_hd_models:
		var hd := DataPaths.path("hd/models/%d" % id)
		if FileAccess.file_exists(hd + ".json") and FileAccess.file_exists(hd + ".bin"):
			return hd
	return DataPaths.path("models/%d" % id)


static func model_exists(id: int) -> bool:
	return id >= 0 and FileAccess.file_exists(model_path(id) + ".json")


static func create(id: int) -> OrigModel:
	var m := OrigModel.new()
	m.load_model(id)
	return m


## swrModel_LoadFromId 0x448780: read the model archive, build its node tree and materials.
## When surface_shaded is true (used by hangar/cantina rooms), unlit baked vertex-color
## surfaces receive triangle face normals and respond to Godot Directional/Omni lights & shadows,
## except materials matching unshaded_textures or unshaded_mats (outdoor skyboxes/skylights).
func load_model(id: int, surface_shaded := false, unshaded_textures: Array[int] = [],
		unshaded_mats: Array[int] = [], unshaded_boost := 0.8) -> bool:
	var path := model_path(id)
	is_hd = DataPaths.is_hd_path(path)
	var info = JSON.parse_string(FileAccess.get_file_as_string(path + ".json"))
	var buf := FileAccess.get_file_as_bytes(path + ".bin")
	if not info is Dictionary or buf.is_empty():
		push_error("model %d missing" % id)
		return false
	model_id = id
	name = "Model%d" % id
	_root = Node3D.new()
	_root.transform = Transform3D(AXES * Basis.from_scale(Vector3.ONE * Pod.UNIT), Vector3.ZERO)
	add_child(_root)
	var outdoor_mats := {}
	for mat_i in info.materials.size():
		var mi: Dictionary = info.materials[mat_i]
		var tex_id := int(mi.get("tex", -1))
		var is_outdoor := (tex_id >= 0 and unshaded_textures.has(tex_id)) or unshaded_mats.has(mat_i)
		if is_outdoor:
			outdoor_mats[mat_i] = true
		var sm := material_from(mi, -1, false, is_hd, surface_shaded and not is_outdoor, 0, is_outdoor)
		sm.set_meta("tex_id", tex_id)
		sm.set_meta("raw_alpha", int(mi.get("alpha", 0)))
		sm.set_meta("mat_lit", bool(mi.get("lit", false)))
		sm.set_meta("is_outdoor", is_outdoor)
		sm.set_meta("cull", int(mi.get("cull", 0)))
		if is_outdoor and unshaded_boost > 0.0:
			sm.set_shader_parameter("emission_boost", unshaded_boost)
		_materials.append(sm)
		_prim_rest.append(sm.get_shader_parameter("prim"))
	for n: Dictionary in info.nodes:
		var node := Node3D.new()
		node.name = n.name
		var p := int(n.parent)
		(_root if p < 0 else nodes[p]).add_child(node)
		nodes.append(node)
		_part_index[String(n.name)] = nodes.size() - 1
		_rest.append(Track._orig_xform(n.xf) if n.has("xf") else Transform3D.IDENTITY)
		_pivot.append(Track._vec(n.pivot) if n.has("pivot") else Vector3.ZERO)
		node.transform = _local(nodes.size() - 1)
		node.visible = not n.get("hidden", false)
	if _scene_data.is_empty():
		var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("display_scene.json")))
		if raw is Dictionary:
			_scene_data = raw
	if not _hd_scene_loaded:
		_hd_scene_loaded = true
		if FileAccess.file_exists(DataPaths.path("hd/display_scene.json")):
			var hd_raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("hd/display_scene.json")))
			if hd_raw is Dictionary:
				_hd_scene_data = hd_raw
	var posed: Variant = _hd_scene_data.get(str(id)) if is_hd and _hd_scene_data.has(str(id)) else _scene_data.get(str(id))
	if posed is Dictionary:
		for i in info.nodes.size():
			var part_name := String(info.nodes[i].name)
			if posed.has(part_name):
				_selection_rest[i] = _rest[i]
				_scene_rest[i] = Track._orig_xform(posed[part_name])
			else:
				var off_key := str(int(info.nodes[i].get("off", 0)))
				if posed.has(off_key):
					_selection_rest[i] = _rest[i]
					_scene_rest[i] = Track._orig_xform(posed[off_key])
	_alt = info.get("alt_slots", info.get("alt_nodes", []))
	var meshes: Array = info.meshes
	if hide_seated_pilot:
		meshes = _without_seated_pilot(info, buf)
	_build_meshes(meshes, buf, outdoor_mats)
	for a: Dictionary in info.anims:
		var tp := int(a.type)
		var state := {type = tp, loop = bool(a.loop), dur = float(a.dur), speed = float(a.speed),
				times = PackedFloat32Array(a.times), values = PackedFloat32Array(a.values),
				time = 0.0, key = 0, reset = true}
		_anims.append({node = int(a.get("node", -1)), mat = int(a.get("mat", -1)), state = state,
				mats = a.get("mats", []), frames = a.get("frames", []), shown = -1})
	_animate(0.0)
	_sync_anim_processing()
	return true


func _ready() -> void:
	_sync_anim_processing()


func _sync_anim_processing() -> void:
	var on := animate and not _anims.is_empty()
	set_process(on)
	set_physics_process(on)


## The converted alt models duplicate the separately identified part59 pilot geometry
## inside an alt_node cockpit mesh. Remove only byte-identical surfaces with the same material.
func _without_seated_pilot(info: Dictionary, buf: PackedByteArray) -> Array:
	var pilot_node := -1
	for i in info.nodes.size():
		if info.nodes[i].name == "part59":
			pilot_node = i
			break
	var alt_nodes: Array = info.get("alt_nodes", [])
	if pilot_node < 0 or alt_nodes.is_empty():
		return info.meshes
	var alt_set := {}
	for n: Variant in alt_nodes:
		if int(n) != pilot_node:
			alt_set[int(n)] = true
	var pilot_surfaces: Array[Dictionary] = []
	for mesh: Dictionary in info.meshes:
		if int(mesh.node) == pilot_node:
			pilot_surfaces.append({"mat": mesh.mat, "bytes": buf.slice(int(mesh.start) * VERTEX, (int(mesh.start) + int(mesh.count)) * VERTEX)})
	var remaining: Array = []
	for mesh: Dictionary in info.meshes:
		var is_pilot := false
		if alt_set.has(int(mesh.node)):
			var bytes := buf.slice(int(mesh.start) * VERTEX, (int(mesh.start) + int(mesh.count)) * VERTEX)
			for pilot: Dictionary in pilot_surfaces:
				if mesh.mat == pilot.mat and bytes == pilot.bytes:
					is_pilot = true
					break
		if is_pilot:
			removed_seated_surfaces += 1
		else:
			remaining.append(mesh)
	return remaining


## The node of root part i (pods: 1/2 engines, 5 cockpit, 10/11 cables, 62-64 shadows).
func part(i: int) -> Node3D:
	return _root.find_child("part%d" % i, true, false)


## Parts 3/4 of a four-engine pod reference the engine nodes of parts 1/2; the import walks
## shared nodes once, so they arrive empty and get copies here (after graft).
func fill_shared_engines() -> void:
	for k in [3, 4]:
		if part(k) and part(k).get_child_count() == 0 and part(k - 2):
			for ch in part(k - 2).get_children():
				part(k).add_child(ch.duplicate())


## Hides imported static 2D exhaust nozzle sprites/cones (part28/29/42/43 and tex 116/117)
## for menu/holo/taunt display pods so no leftover 2D exhaust planes appear in pod selection.
func hide_exhaust_sprites() -> void:
	if _root == null:
		return
	for n: Node in _root.find_children("*", "Node3D", true, false):
		if n.name in ["part28", "part29", "part42", "part43"]:
			(n as Node3D).visible = false
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var all_ex := mi.mesh.get_surface_count() > 0
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as ShaderMaterial
			if mat != null and int(mat.get_meta("tex_id", -1)) in [116, 117]:
				mat.set_shader_parameter("opacity", 0.0)
				mat.set_shader_parameter("emission_boost", 0.0)
			else:
				all_ex = false
		if all_ex:
			mi.visible = false


## Hangs the parts of alt model `alt` into this pod model where the game puts them
## (swrModel_FixupAltNodePointers 0x448c70). The nodes stay in alt.nodes, so alt keeps
## animating them; a node listed for a second parent is drawn there as a copy.
func graft(alt: OrigModel) -> void:
	var placed := {}
	for j in mini(_alt.size(), alt._alt.size()):
		var slot := int(_alt[j])
		var src := int(alt._alt[j])
		if slot < 0 or src < 0 or slot >= nodes.size() or src >= alt.nodes.size() or placed.get(src) == slot:
			continue
		var n := alt.nodes[src]
		if placed.has(src):
			n = n.duplicate() as Node3D
		else:
			n.get_parent().remove_child(n)
			placed[src] = slot
		nodes[slot].add_child(n)
	alt._root.visible = false            # the rest of an alt model is never drawn on its own


## Darkens all materials of this model by k (pod light pulse).
func set_fade(k: float) -> void:
	for m in _materials:
		m.set_shader_parameter("fade", k)


## Multiplies the rendered colour without changing shared textures or model vertex data.
func set_tint(c: Color) -> void:
	for m in _materials:
		m.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))


## swrModel_NodeSetColorsOnAllMaterials 0x42b640 / MeshMaterialSetColors 0x42b5e0:
## writes the material's primitive colour (original bytes, here 0..1).
func set_prim(c: Color) -> void:
	for m in _materials:
		m.set_shader_parameter("prim", Vector4(c.r, c.g, c.b, c.a))


## Adds selective HDR emission (bloom glow) without changing base texture/primitive colours.
func set_emission_boost(boost: float) -> void:
	for m in _materials:
		m.set_shader_parameter("emission_boost", boost)


func reset_prim() -> void:
	for i in _materials.size():
		_materials[i].set_shader_parameter("prim", _prim_rest[i])


## AnimateDisplayPod full-size scene pose (0x4337e0 with scale 70 and the scene cockpit
## offset). The imported data carries the vehicle-selection pose; display_scene.json holds only
## the nodes AnimateDisplayPod actually modifies, already unscaled back into model space (top-level
## parts relative to the workshop pod origin, exhaust discs/cones raw).
func _scene_xform(i: int) -> Transform3D:
	return _scene_rest[i]


func set_scene_pose(on: bool) -> void:
	if _scene_rest.is_empty() or _scene_pose == on:
		return
	_scene_pose = on
	for i: int in _scene_rest:
		_rest[i] = _scene_xform(i) if on else _selection_rest[i]
		nodes[i].transform = _local(i)
	if not on:
		for part_id in [1, 2, 3, 4, 5]:
			var idx: int = _part_index.get("part%d" % part_id, -1)
			if idx >= 0:
				nodes[idx].transform = _local(idx)


## Idle hover of the display pod: the original bobs engine 1/2 (5°), a four-engine pod's
## engine 3/4 (10°) and the cockpit (10°) around the original Y axis, plus the small
## vertical offset the same code adds to those nodes (0x433b67/0x433c73/0x433e4b/0x43416b).
func display_bob(t: float) -> void:
	if not _scene_pose:
		return
	var bob := [[1, 5.0, 0.11, 0.23], [2, 5.0, 0.12, 0.225],
			[3, 10.0, 0.11, 0.46], [4, 10.0, 0.11, 0.46], [5, 10.0, 0.11, 0.128]]
	for entry: Array in bob:
		var idx: int = _part_index.get("part%d" % int(entry[0]), -1)
		if idx < 0:
			continue
		var s := sin(TAU * float(entry[2]) * t)
		var base: Transform3D = _scene_xform(idx) if _scene_rest.has(idx) else _rest[idx]
		var b := Basis(Vector3(0, 1, 0), deg_to_rad(-float(entry[1]) * s)) * base.basis
		var origin := base.origin + Vector3(0, 0, float(entry[3]) * s)
		var xf := Transform3D(b, origin)
		if _pivot[idx] != Vector3.ZERO:
			xf.origin += _pivot[idx] - xf.basis * _pivot[idx]
		nodes[idx].transform = xf


## Light for all lit original materials, on Godot axes.
static func set_light(dir: Vector3, colour: Color, ambient: Color) -> void:
	RenderingServer.global_shader_parameter_set("n64_light_dir", dir.normalized())
	RenderingServer.global_shader_parameter_set("n64_light_col", Vector3(colour.r, colour.g, colour.b))
	RenderingServer.global_shader_parameter_set("n64_ambient", Vector3(ambient.r, ambient.g, ambient.b))


## swrModel_NodeSetTransform 0x431640 with a pure rotation: node i's matrix becomes b, translation 0.
func set_node_basis(i: int, b: Basis) -> void:
	_rest[i] = Transform3D(b, Vector3.ZERO)
	nodes[i].transform = _local(i)


## rdMatrix_BuildRotation44 0x430e00, angles in degrees on original axes: a1 about Z, a2 about X, a3 about Y.
static func rd_rotation(a1: float, a2: float, a3: float) -> Basis:
	var sg := sin(deg_to_rad(a1))
	var cg := cos(deg_to_rad(a1))
	var sa := sin(deg_to_rad(a2))
	var ca := cos(deg_to_rad(a2))
	var sb := sin(deg_to_rad(a3))
	var cb := cos(deg_to_rad(a3))
	return Basis(Vector3(cb * cg - sb * sg * sa, sb * cg * sa + cb * sg, -sb * ca),
			Vector3(-ca * sg, ca * cg, sa),
			Vector3(cb * sg * sa + sb * cg, sb * sg - cb * cg * sa, cb * ca))


# Pivot nodes turn about their pivot: pos - pivot * R + pivot.
func _local(i: int) -> Transform3D:
	var t := _rest[i]
	if _pivot[i] != Vector3.ZERO:
		t.origin += _pivot[i] - t.basis * _pivot[i]
	return t


## Puppet clip (swrModel_AnimationsSetSettings): every track jumps to start (s) and loops
## inside [start, end].
func play_clip(start: float, end: float, speed := 0.0, loop := true) -> void:
	for a: Dictionary in _anims:
		var s: Dictionary = a.state
		if speed > 0.0:
			s.speed = speed
		s.lo = start
		s.hi = end
		s.loop = loop
		s.time = start
		s.reset = true
	_animate(0.0)


## A clip played once has reached its end.
func clip_done() -> bool:
	if _anims.is_empty():
		return true
	var s: Dictionary = _anims[0].state
	return not s.loop and s.time >= s.get("hi", s.dur)


## swrModel_AnimationsResetToZero 0x46d610 / ResetToZero2 0x46d5c0: rewind all tracks to 0
## and set their playback speed for one-shot burst / fireball FX models.
func reset_fx_anims(speed := 1.0) -> void:
	for a: Dictionary in _anims:
		var s: Dictionary = a.state
		s.time = 0.0
		s.key = 0
		s.reset = true
		s.speed = speed
		s.erase("lo")
		s.erase("hi")
		a.shown = -1
	_animate(0.0)
	_sync_anim_processing()


## swrModel_AnyFxAnimDone 0x46d650: true when no animations exist or any non-looping FX track
## has reached its end duration.
func fx_anims_done() -> bool:
	if _anims.is_empty():
		return true
	for a: Dictionary in _anims:
		var s: Dictionary = a.state
		if not s.loop and s.time >= s.get("hi", s.dur):
			return true
	return false


## Per frame in the menus; in the race (physics interpolation on) per physics tick, so the
## interpolation smooths the animated parts like everything else there.
func _process(dt: float) -> void:
	if animate and not _anims.is_empty() and not is_physics_interpolated_and_enabled():
		_animate(dt)


func _physics_process(dt: float) -> void:
	if animate and not _anims.is_empty() and is_physics_interpolated_and_enabled():
		_animate(dt)


func _animate(dt: float) -> void:
	var touched := {}
	for a: Dictionary in _anims:
		var s: Dictionary = a.state
		var f := Track._anim_step(s, dt)
		var k: int = s.key
		var v: PackedFloat32Array = s.values
		var i: int = a.node
		if s.type == 2:
			# flipbook 0x426080: the key's texture, the next one once the time is past it
			var times: PackedFloat32Array = s.times
			var j := k + 1 if k + 1 < times.size() and s.time > times[k + 1] else k
			if j != a.shown:
				a.shown = j
				var fr: Array = a.frames[j]
				for mi: int in a.mats:
					_materials[mi].set_shader_parameter("tex", _texture(int(fr[0]), is_hd))
					_materials[mi].set_shader_parameter("tex_size", Vector2(fr[1], fr[2]))
			continue
		if i < 0:
			# uv scroll (0xB: s, 0xC: t)
			var mat := _materials[a.mat]
			var off: Vector2 = mat.get_shader_parameter("uv_offset")
			var val := lerpf(v[k], v[mini(k + 1, v.size() - 1)], f)
			if s.type == 0xB:
				off.x = val
			else:
				off.y = val
			mat.set_shader_parameter("uv_offset", off)
			continue
		var m := _rest[i]
		match s.type:
			8:
				var q := Track._axis_angle(v, k).slerp(Track._axis_angle(v, k + 1), f) if f > 0.0 \
						else Track._axis_angle(v, k)
				var sc := Vector3(m.basis.x.length(), m.basis.y.length(), m.basis.z.length())
				m.basis = Basis(q) * Basis.from_scale(sc)
			9:
				m.origin = Vector3(v[k * 3], v[k * 3 + 1], v[k * 3 + 2]).lerp(
						Vector3(v[k * 3 + 3], v[k * 3 + 4], v[k * 3 + 5]), f) if f > 0.0 \
						else Vector3(v[k * 3], v[k * 3 + 1], v[k * 3 + 2])
			0xA:
				var sc := Vector3(v[k * 3], v[k * 3 + 1], v[k * 3 + 2]).lerp(
						Vector3(v[k * 3 + 3], v[k * 3 + 4], v[k * 3 + 5]), f) if f > 0.0 \
						else Vector3(v[k * 3], v[k * 3 + 1], v[k * 3 + 2])
				m.basis = m.basis.orthonormalized() * Basis.from_scale(sc)
		_rest[i] = m
		touched[i] = true
	for i: int in touched:
		nodes[i].transform = _local(i)


## True when every vertex colour of a surface is fully black (unset in the source data).
static func _all_black(col: PackedColorArray) -> bool:
	for c: Color in col:
		if c.r > 0.004 or c.g > 0.004 or c.b > 0.004:
			return false
	return true


func _build_meshes(meshes: Array, buf: PackedByteArray, outdoor_mats := {}) -> void:
	# one ArrayMesh per node (plus optional shadow-off outdoor ArrayMesh), one surface per original mesh
	var per_node := {}
	for m: Dictionary in meshes:
		per_node.get_or_add(int(m.node), []).append(m)
	for ni: int in per_node:
		var mesh := ArrayMesh.new()
		var outdoor_mesh := ArrayMesh.new()
		for m: Dictionary in per_node[ni]:
			var start: int = m.start
			var count: int = m.count
			var pos := PackedVector3Array()
			var nrm := PackedVector3Array()
			var col := PackedColorArray()
			var uv := PackedVector2Array()
			pos.resize(count)
			nrm.resize(count)
			col.resize(count)
			uv.resize(count)
			for k in count:
				var o := (start + k) * VERTEX
				pos[k] = Vector3(buf.decode_float(o), buf.decode_float(o + 4), buf.decode_float(o + 8))
				col[k] = Color8(buf[o + 12], buf[o + 13], buf[o + 14], buf[o + 15])
				uv[k] = Vector2(buf.decode_float(o + 16), buf.decode_float(o + 20))
				nrm[k] = Vector3(buf.decode_s8(o + 24), buf.decode_s8(o + 25), buf.decode_s8(o + 26)).normalized()
			for t in range(0, count - 2, 3):
				if nrm[t] == Vector3.ZERO and nrm[t + 1] == Vector3.ZERO and nrm[t + 2] == Vector3.ZERO:
					var fn := (pos[t + 1] - pos[t]).cross(pos[t + 2] - pos[t])
					if fn.length_squared() > 1e-8:
						var nf := fn.normalized()
						nrm[t] = nf
						nrm[t + 1] = nf
						nrm[t + 2] = nf
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = pos
			arrays[Mesh.ARRAY_NORMAL] = nrm
			arrays[Mesh.ARRAY_COLOR] = col
			arrays[Mesh.ARRAY_TEX_UV] = uv
			# rdModel3Mesh_ApplySwrModelColors 0x432b80 starts from colour 1.0 and only uses the
			# primitive colour when the material requests it. An unlit mesh whose vertices carry
			# no colour at all therefore renders with that default white, not black.
			var mat_i := int(m.mat)
			if not _materials[mat_i].get_shader_parameter("lit") and _all_black(col):
				_materials[mat_i].set_shader_parameter("unlit_white", true)
			var target_mesh := outdoor_mesh if outdoor_mats.has(mat_i) else mesh
			target_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			target_mesh.surface_set_material(target_mesh.get_surface_count() - 1, _materials[mat_i])
		if mesh.get_surface_count() > 0:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shaded \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			nodes[ni].add_child(mi)
		if outdoor_mesh.get_surface_count() > 0:
			var omi := MeshInstance3D.new()
			omi.name = "%s_Outdoor" % nodes[ni].name
			omi.mesh = outdoor_mesh
			omi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			nodes[ni].add_child(omi)


static func _rm_is_zupd_cutout(info: Dictionary) -> bool:
	var rm: Array = info.get("rm", [])
	if rm.size() < 2:
		return false
	var rm0 := ("%s" % rm[0]).hex_to_int()
	var rm1 := ("%s" % rm[1]).hex_to_int()
	return (rm1 & 0x20) != 0 and ((rm0 | rm1) & 3) == 1


## Collects clustered world-space anchors and outward normals for a given material index inside
## this OrigModel (used for real room neon/lamp lights).
func emissive_anchors_for_mat(mat_idx: int, cell_size := 14.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if mat_idx < 0 or mat_idx >= _materials.size():
		return out
	var target_mat := _materials[mat_idx]
	var cull := int(target_mat.get_meta("cull", 0))
	var n_sign := -1.0 if cull == 1 else 1.0
	var clusters := {}
	for n: Node in find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != self:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(s) != target_mat:
				continue
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for t in range(0, verts.size() - 2, 3):
				var p0 := xf * verts[t]
				var p1 := xf * verts[t + 1]
				var p2 := xf * verts[t + 2]
				var fn := (p1 - p0).cross(p2 - p0)
				var fl := fn.length()
				if fl < 1e-4:
					continue
				var center := (p0 + p1 + p2) * (1.0 / 3.0)
				var anchor := center + (fn / fl) * n_sign * 0.45
				var key := Vector3i(int(floor(anchor.x / cell_size)), int(floor(anchor.y / cell_size)), int(floor(anchor.z / cell_size)))
				var cl: Dictionary = clusters.get_or_add(key, {sum = Vector3.ZERO, wt = 0.0})
				cl.sum = (cl.sum as Vector3) + anchor * fl
				cl.wt = float(cl.wt) + fl
	for key: Vector3i in clusters:
		var cl: Dictionary = clusters[key]
		if float(cl.wt) > 0.0:
			out.append({pos = (cl.sum as Vector3) / float(cl.wt)})
	return out


## sky >= 0: a track's sky layer. Track-only facing preserves the Aquilaris water layers;
## standalone models retain their established two-sided rendering (pods were inverted by
## applying the track winding convention to them).
static func material_from(info: Dictionary, sky := -1, track_facing := false, prefer_hd_tex := false,
		surface_shaded := false, reflective := 0, fog_off := false) -> ShaderMaterial:
	var raw_alpha: int = info.get("alpha", 0)
	var zupd_cutout := raw_alpha == 2 and sky < 0 and reflective == 0 and _rm_is_zupd_cutout(info)
	var alpha := 1 if zupd_cutout else raw_alpha
	var mat := ShaderMaterial.new()
	mat.shader = _shader(alpha == 2, info.get("zcmp", true), sky >= 0,
			bool(info.get("lit", false)), int(info.get("cull", 0)) if track_facing else 0,
			track_facing, surface_shaded, reflective, fog_off)
	if sky >= 0:
		mat.render_priority = mini(sky, 254) - 127
	var tex: int = info.get("tex", -1)
	if tex >= 0:
		mat.set_shader_parameter("tex", _texture(tex, prefer_hd_tex))
		mat.set_shader_parameter("has_tex", true)
		mat.set_shader_parameter("tex_size", Vector2(info.size[0], info.size[1]))
		mat.set_shader_parameter("wrap", Vector2i(info.wrap[0], info.wrap[1]))
		mat.set_shader_parameter("uv_offset", Vector2(info.uv_off[0], info.uv_off[1]))
		if info.has("res"):
			mat.set_meta("res", Vector2(info.res[0], info.res[1]))   # uv step unit (texels)
	else:
		mat.set_shader_parameter("uv_offset", Vector2.ZERO)
	mat.set_shader_parameter("lit", info.get("lit", false))
	mat.set_shader_parameter("alpha_cut", alpha == 1)
	if info.has("prim"):
		var p: Array = info.prim
		# rdModel3Mesh_ApplySwrModelColors 0x432b80 initialises the renderer colour to 1.0 and
		# only overwrites it when the material asks for the primitive colour. A fully zero
		# primitive colour therefore means "not set" (0x432ba3), not black.
		var prim := Vector4(1.0, 1.0, 1.0, 1.0) if int(p[0]) + int(p[1]) + int(p[2]) + int(p[3]) == 0 \
				else Vector4(p[0], p[1], p[2], p[3]) / 255.0
		mat.set_shader_parameter("prim", prim)
	if info.has("cc"):
		var names := ["cc_c1", "cc_a1", "cc_c2", "cc_a2"]
		for c in 4:
			var v := ("%s" % info.cc[c]).hex_to_int()
			mat.set_shader_parameter(names[c], Vector4i((v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF))
	return mat


# Opaque, or blended (FORCE_BL); without Z_CMP the original draws over everything (shadows).
# The sky is drawn first in the original, so all else covers it: here it lies on the far
# plane and goes through the blended pass, where the render priority keeps its layer order.
static func _shader(blend: bool, zcmp: bool, sky := false, native_lit := false, cull := 0,
		track_facing := false, surface_shaded := false, reflective := 0, fog_off := false) -> Shader:
	var scene_lit := shaded and native_lit and not sky
	var refl_mode := reflective if (track_facing and not sky and not scene_lit) else 0
	var track_lit := (((track_shaded and track_facing) or surface_shaded) and not sky and not blend and not scene_lit) \
			or (refl_mode >= 2 and track_shaded and blend)
	var key := "%d%d%d%d%d%d%d%d" % [int(blend), int(zcmp), int(scene_lit), int(track_lit), int(sky), cull, refl_mode, int(fog_off)]
	if not _shaders.has(key):
		# The original models use diffuse N64 lighting; Godot's PBR specular makes
		# their low-resolution textures look like glossy plastic.
		# Native triangles use the opposite front winding to Godot. Preserve their one-sided
		# material flag: Aquilaris water has separate, coplanar top and underside textures.
		var facing: String = ["cull_disabled", "cull_front", "cull_back"][clampi(cull, 0, 2)]
		var lit_surface := scene_lit or track_lit
		var allow_spec := refl_mode > 0 and lit_surface
		var modes := (facing if allow_spec else facing + ", specular_disabled") if lit_surface else ("unshaded, " + facing + ", specular_disabled")
		if sky:
			modes = "unshaded, cull_disabled, specular_disabled, blend_mix, depth_draw_never, fog_disabled"
		elif blend:
			modes += ", blend_mix, depth_draw_never"
		if fog_off and not sky:
			modes += ", fog_disabled"
		if not zcmp and not sky:
			modes += ", depth_test_disabled"
		var refl_def := "#define N64_REFLECTIVE\n" if refl_mode == 1 else ("#define N64_REFLECTIVE_BLEND\n" if refl_mode >= 2 else "")
		var sh := Shader.new()
		sh.code = "shader_type spatial;\nrender_mode %s;\n%s%s%s%s%s%s#include \"res://shaders/n64_combiner.gdshaderinc\"\n" % [
				modes, "#define N64_BLEND\n" if blend else "", "#define N64_SHADED\n" if scene_lit else "",
				"#define N64_TRACK_SHADED\n" if track_lit else "",
				"#define N64_TWOSIDED\n" if cull == 0 else "",
				"#define N64_SKY\n" if sky else "",
				refl_def]
		_shaders[key] = sh
	return _shaders[key]


static func _texture(idx: int, prefer_hd := false) -> ImageTexture:
	if prefer_hd:
		if not _hd_textures.has(idx):
			var hd_path := DataPaths.path("hd/textures/%d.png" % idx)
			if FileAccess.file_exists(hd_path):
				var img := Image.new()
				img.load_png_from_buffer(FileAccess.get_file_as_bytes(hd_path))
				img.generate_mipmaps()
				_hd_textures[idx] = ImageTexture.create_from_image(img)
			else:
				_hd_textures[idx] = _texture(idx, false)
		return _hd_textures[idx]
	if not _textures.has(idx):
		var img := Image.new()
		img.load_png_from_buffer(FileAccess.get_file_as_bytes(DataPaths.path("textures/%d.png" % idx)))
		img.generate_mipmaps()           # runtime only: sampled nearest per level, no new texels
		_textures[idx] = ImageTexture.create_from_image(img)
	return _textures[idx]
