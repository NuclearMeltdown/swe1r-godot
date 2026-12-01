extends Node
## A steep driveable floor must not be mistaken for a wall beside that same floor.

func _ready() -> void:
	var ramp_basis := Basis(Vector3.RIGHT, deg_to_rad(60.0))
	var up := ramp_basis.y
	_add_slab(Vector3.ZERO, ramp_basis, 1)
	_add_slab(Vector3(300, 0, 0), Basis(Vector3.FORWARD, PI * 0.5), 2)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_viewport().world_3d.direct_space_state
	if PodController.Racer._blocked(space, 1, up * 10.0, -up * 10.0, up):
		_fail("a floor aligned to the pod's 60-degree road was classified as a wall")
		return
	if not PodController.Racer._blocked(space, 2, Vector3(290, 0, 0), Vector3(310, 0, 0), up):
		_fail("a wall perpendicular to the same road was ignored")
		return
	print("PASS AI surface-relative obstacle checks on steep roads")
	get_tree().quit(0)


func _add_slab(pos: Vector3, basis: Basis, layer: int) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.transform = Transform3D(basis, pos * Pod.UNIT)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(100.0, 1.0, 100.0) * Pod.UNIT
	collider.shape = shape
	body.add_child(collider)
	add_child(body)


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
