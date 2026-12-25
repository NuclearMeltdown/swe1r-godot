extends RefCounted
## Breaks the existing hull triangles into spatial pieces. Materials, UVs and geometry
## come from the pod; this adds no replacement explosion or decorative geometry.

const PIECES := 6
const LIFE := 30.0
const FADE_DURATION := 4.0
const SETTLE_TIME := 4.5


static func build(source: Node3D, velocity: Vector3, mask: int,
		rng: RandomNumberGenerator) -> Array[RigidBody3D]:
	var bodies: Array[RigidBody3D] = []
	var frame := Transform3D(source.global_basis.orthonormalized(), source.global_position)
	var inverse := frame.affine_inverse()
	var surfaces: Array[Dictionary] = []
	var bounds := AABB()
	var first := true
	for mi: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not _shown(mi, source):
			continue
		var xf := inverse * mi.global_transform
		if absf(xf.basis.determinant()) < 1e-12:
			continue
		for s in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var a := mi.mesh.surface_get_arrays(s)
			var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			if points.is_empty():
				continue
			for i in points.size():
				points[i] = xf * points[i]
				bounds = AABB(points[i], Vector3.ZERO) if first else bounds.expand(points[i])
				first = false
			a[Mesh.ARRAY_VERTEX] = points
			if a[Mesh.ARRAY_NORMAL] != null:
				var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
				var normal_basis := xf.basis.inverse().transposed()
				for i in normals.size():
					normals[i] = (normal_basis * normals[i]).normalized()
				a[Mesh.ARRAY_NORMAL] = normals
			var mat := mi.get_active_material(s)
			if mat != null:
				mat = mat.duplicate() as Material
				if mat is ShaderMaterial:
					(mat as ShaderMaterial).set_shader_parameter("fade", 1.0)
			surfaces.append({arrays = a, material = mat})
	if first or bounds.size.length_squared() < 0.00001:
		return bodies
	var axis := bounds.size.max_axis_index()
	var bins: Array[ArrayMesh] = []
	for _i in PIECES:
		bins.append(ArrayMesh.new())
	for surface: Dictionary in surfaces:
		var a: Array = surface.arrays
		var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var indices := PackedInt32Array()
		if a[Mesh.ARRAY_INDEX] != null:
			indices = a[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			for i in points.size():
				indices.append(i)
		var buckets: Array[Array] = []
		for _i in PIECES:
			buckets.append([])
		for i in range(0, indices.size() - 2, 3):
			var centroid := (points[indices[i]] + points[indices[i + 1]] + points[indices[i + 2]]) / 3.0
			var fraction := (centroid[axis] - bounds.position[axis]) / maxf(bounds.size[axis], 0.001)
			var b := clampi(int(fraction * PIECES), 0, PIECES - 1)
			buckets[b].append_array([indices[i], indices[i + 1], indices[i + 2]])
		for b in PIECES:
			if buckets[b].is_empty():
				continue
			var chunk: Array = []
			chunk.resize(Mesh.ARRAY_MAX)
			for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
				if a[channel] == null or a[channel].is_empty():
					continue
				var values = a[channel].duplicate()
				values.resize(buckets[b].size())
				for j in buckets[b].size():
					values[j] = a[channel][buckets[b][j]]
				chunk[channel] = values
			bins[b].add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, chunk)
			bins[b].surface_set_material(bins[b].get_surface_count() - 1, surface.material)
	for mesh: ArrayMesh in bins:
		if mesh.get_surface_count() == 0:
			continue
		var box := mesh.get_aabb()
		var centre := box.get_center()
		var body := RigidBody3D.new()
		body.name = "PodDebris"
		body.mass = maxf(0.2, box.size.length() * 0.15)
		body.linear_damp = 0.25
		body.angular_damp = 0.8
		# Debris can hit the road, but must never become a road for the pod's ground rays.
		body.collision_layer = 0
		body.collision_mask = mask
		body.continuous_cd = false
		body.transform = frame.translated_local(centre)
		var visual := MeshInstance3D.new()
		visual.mesh = mesh
		visual.position = -centre
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if OrigModel.shaded else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(visual)
		var shape := BoxShape3D.new()
		shape.size = box.size.max(Vector3.ONE * 0.04)
		var collider := CollisionShape3D.new()
		collider.shape = shape
		body.add_child(collider)
		var outward := (frame.basis * centre).normalized()
		if outward.length_squared() < 0.01:
			outward = frame.basis.x
		body.linear_velocity = velocity + outward * rng.randf_range(5.0, 11.0) + Vector3.UP * rng.randf_range(4.0, 9.5)
		body.angular_velocity = Vector3(rng.randf_range(-7.0, 7.0), rng.randf_range(-7.0, 7.0), rng.randf_range(-7.0, 7.0))
		bodies.append(body)
	return bodies


static func _shown(node: Node3D, source: Node3D) -> bool:
	while node != source:
		if not node.visible:
			return false
		node = node.get_parent() as Node3D
		if node == null:
			return false
	return true
