extends Node3D
## Imported nozzle geometry, not implementation mode flags: native pilot-specific
## disc behavior, independent repaired sides, cones, copies and material scrolling.

var failed := false
var checks := 0
var failures := 0

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		failures += 1
		if failures <= 25:
			push_error(why)

func vertices(node: Node3D) -> PackedVector3Array:
	var points := PackedVector3Array()
	var inverse := node.global_transform.affine_inverse()
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		var relative := inverse*mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var source: PackedVector3Array = mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			points.append_array(relative*source)
	return points

func dimensions(points: PackedVector3Array, transform: Transform3D) -> Dictionary:
	var min_y := INF
	var max_y := -INF
	var radial := 0.0
	var reference := Vector3.ZERO
	for point in points:
		var actual := transform*point
		min_y = minf(min_y,actual.y)
		max_y = maxf(max_y,actual.y)
		var radius := Vector2(actual.x,actual.z).length()
		if radius > radial:
			radial = radius
			reference = point
	return {radial=radial, length=max_y-min_y, reference=reference}

func measured(node: Node3D, points: PackedVector3Array) -> Dictionary:
	# Read the scene's actual transformed mesh vertices in the nozzle parent's space.
	var transform := node.get_parent_node_3d().global_transform.affine_inverse()*node.global_transform
	return dimensions(points,transform)

func settle(model: PodModel, pod: Pod, state: String) -> void:
	pod.throttle = 0.1 if state == "off" else 1.0
	pod.status.fill(0)
	pod.sliding = state == "slide"
	pod.boosting = state == "boost"
	pod.start_boost = false
	if state == "repair-left":
		pod.status[0] = 4
	elif state == "repair-right":
		pod.status[3] = 4
	for frame in 32:
		model._exhaust(pod)
	# Identical last-frame random jitter lets the geometric ratios isolate input effects.
	model._rng.seed = 20261110
	model._exhaust(pod)

func _ready() -> void:
	var pod := Pod.new() # Value carrier only: adding it would build a second model/physics scene.
	pod.locked = false
	for pilot in 25:
		var previous_failures := failures
		var model := PodModel.new()
		add_child(model)
		model.setup(pilot)
		model._t = 1.5 # Native default disc rotation must be 45 degrees, not zero.
		var native_pilot := 8 if pilot == 23 else (22 if pilot == 24 else pilot)
		var calm: bool = native_pilot in [4,6,16]
		var still: bool = native_pilot in [8,10]
		var fixtures: Array[Dictionary] = []
		check(model._ex_parts.size() >= 4,"Pilot%d lacks its imported four nozzle parts" % pilot)
		for entry: Array in model._ex_parts:
			var node: Node3D = entry[0]
			var points := vertices(node)
			# Boles' native model34 part28/42 are d065 nodes with childCount=0,
			# not missing imported sprites. His actual cones still undergo every state test.
			var source_empty: bool = native_pilot == 16 and node.name in ["part28","part42"]
			check(points.is_empty() == source_empty,"Pilot%d nozzle %s mesh presence differs from original" % [pilot,node.name])
			if points.is_empty():
				continue
			var raw := dimensions(points,Transform3D.IDENTITY)
			check(raw.radial > 0.001 and raw.length >= 0.0,"Pilot%d nozzle %s has degenerate source geometry" % [pilot,node.name])
			fixtures.append({entry=entry,points=points,raw=raw,full=0.0})
		for state: String in ["full","off","repair-left","repair-right","slide","boost"]:
			settle(model,pod,state)
			for fixture in fixtures:
				var entry: Array = fixture.entry
				var node: Node3D = entry[0]
				var points: PackedVector3Array = fixture.points
				var raw: Dictionary = fixture.raw
				var actual := measured(node,points)
				var side := 0 if node.name == "part28" or node.name == "part29" else 1
				var cone := node.name == "part29" or node.name == "part43"
				var expected_power := 0.1 if state == "off" else 1.0
				if state == "slide":
					expected_power = 0.5
				elif (state == "repair-left" and side == 0) or (state == "repair-right" and side == 1):
					expected_power = 0.2
				var label := "Pilot%d %s %s" % [pilot,node.name,state]
				check(node.is_visible_in_tree(),label+" nozzle became invisible")
				if cone:
					var length: float = actual.length/raw.length
					if state == "boost":
						check(length >= 3.499 and length <= 4.201,label+" boost cone is not 3.5–4.2 source lengths: %.5f" % length)
					else:
						check(length >= expected_power-0.001 and length <= expected_power*1.25+0.001,label+" cone has wrong geometric length: %.5f" % length)
						if state == "full":
							fixture.full = length
						else:
							check(absf(length/float(fixture.full)-expected_power) < 0.002,label+" cone did not follow independent side power")
				else:
					var radial: float = actual.radial/raw.radial
					var wanted_scale := 1.0 if calm or expected_power >= 0.25 else expected_power
					check(radial >= wanted_scale-0.001 and radial <= wanted_scale*(1.001 if calm else 1.201),label+" disc has wrong actual radial size: %.5f" % radial)
					var transform: Transform3D = node.get_parent_node_3d().global_transform.affine_inverse()*node.global_transform
					var before: Vector3 = raw.reference
					var after := transform*before
					var angle := absf(rad_to_deg(Vector2(before.x,before.z).angle_to(Vector2(after.x,after.z))))
					check(angle < 0.01 if calm or still else absf(angle-45.0)<0.01,label+" disc has wrong actual vertex rotation: %.5f" % angle)
					for material: ShaderMaterial in entry[6]:
						var color: Vector4 = material.get_shader_parameter("prim")
						check(color.w >= 0.899 and color.w <= 1.001 if calm else absf(color.w-1.0)<0.001,label+" disc alpha differs from native behavior")
				for copy: Node3D in entry[5]:
					check(copy.is_visible_in_tree(),label+" shared-engine copy is hidden")
					var copied := measured(copy,vertices(copy))
					check(absf(copied.radial-actual.radial)<0.001 and absf(copied.length-actual.length)<0.001,label+" shared-engine copy geometry differs")
		# Texture scrolling continues through state changes and uses whole source texels.
		var scrolls := {}
		for entry: Array in model._ex_parts:
			if not entry[4] or entry[6].is_empty():
				continue
			var material: ShaderMaterial = entry[6][0]
			if scrolls.has(material):
				scrolls[material].count += 1
			else:
				scrolls[material] = {before=material.get_shader_parameter("uv_offset"),count=1}
		model._exhaust(pod)
		for material: ShaderMaterial in scrolls:
			var record: Dictionary = scrolls[material]
			var resolution: Vector2 = material.get_meta("res",Vector2.ZERO)
			var after: Vector2 = material.get_shader_parameter("uv_offset")
			var expected := fposmod(record.before.x+floorf(resolution.x*0.11)/resolution.x*record.count,1.0) if resolution.x > 0.0 else float(record.before.x)
			check(absf(after.x-expected)<0.0001 and absf(after.y-float(record.before.y))<0.0001,"Pilot%d nozzle texture scroll reset or used wrong source texels" % pilot)
		model.free()
		if failures > previous_failures:
			print("Pilot%d: %d failed geometric/material checks" % [pilot,failures-previous_failures])
	pod.free()
	print(("FAIL" if failed else "PASS")+" exhaust imported geometry:25pilots ×6states, side-specific repair, native disc radii/vertex rotations, cone lengths, visible engine copies, alpha and continuous whole-texel scrolling; %dchecks/%dfailures" % [checks,failures])
	get_tree().quit(1 if failed else 0)
