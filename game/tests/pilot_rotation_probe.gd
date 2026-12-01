extends Node

func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	var hangar := Hangar.new()
	add_child(hangar)
	await get_tree().process_frame
	hangar.set_process(false)
	hangar.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	hangar._vehicle(0.1)
	var puppet: OrigModel = hangar._puppet
	if not puppet or puppet._anims.is_empty():
		push_error("Selected pilot or its original animation is missing")
		get_tree().quit(1)
		return
	var old := _yaw(puppet)
	var total := 0.0
	for i in 120:
		hangar._vehicle(0.1)
		puppet._process(0.1)
		var angle := _yaw(puppet)
		total += wrapf(angle - old, -PI, PI)
		old = angle
	var complete := absf(rad_to_deg(total)) > 350.0
	if not complete:
		push_error("Selected pilot did not turn: %.1f degrees" % rad_to_deg(total))
	else:
		print("PASS selected pilot turns while its original animation plays")
	hangar.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if complete else 1)

func _yaw(puppet: Node3D) -> float:
	var facing := puppet.global_basis.z.normalized()
	return atan2(facing.x, facing.z)
