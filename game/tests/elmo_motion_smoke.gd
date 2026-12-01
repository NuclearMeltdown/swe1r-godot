extends Node3D
## Real puppet tracks: no added walking velocity, continuous loops, turns and Watto's flight.
const Actor := preload("res://scripts/elmo_actor.gd")
var failed := false

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func _actor(model: int, type: int) -> Actor:
	var a := Actor.new()
	check(a.setup(model,type,Vector3(0,0,-60),0.0,0x11 if type == 2 else 0),"Puppet load failed")
	add_child(a)
	a.set_process(false)
	return a

func _ready() -> void:
	for pod: Dictionary in GameState.pods:
		var a := _actor(int(pod.puppet),2)
		var initial_drawn := OrigModel.AXES.inverse()*a._motion_node.global_position/Pod.UNIT
		var initial_forward := OrigModel.AXES.inverse()*(a.transform.basis*Vector3.FORWARD).normalized()
		var native_offset := (initial_drawn-a.original_position).dot(initial_forward)
		a.walk_to(Vector3(0,500,-60))
		var previous := a.original_position
		var max_offset := 0.0
		var backwards := false
		for frame in 240:
			a._process(1.0/60.0)
			backwards = backwards or a.original_position.y < previous.y-0.05
			var drawn := OrigModel.AXES.inverse()*a._motion_node.global_position/Pod.UNIT
			var forward := OrigModel.AXES.inverse()*(a.transform.basis*Vector3.FORWARD).normalized()
			max_offset = maxf(max_offset,absf((drawn-a.original_position).dot(forward)-native_offset))
			previous = a.original_position
		check(not backwards,"Pilot%d moved backwards at a walk-loop reset" % int(pod.id))
		check(max_offset < 0.1,"Pilot%d has doubled forward travel (offset %f)" % [int(pod.id),max_offset])
		check(a.original_position.y > 10.0,"Pilot walking animation made no progress")
		a.original_position = Vector3(40.8,-267,-60)
		a.original_yaw = -169.9194
		a.walk_to(Vector3(-516,-320,-60))
		var turn_start := a.original_position
		a._process(0.25)
		check(a.original_position.is_equal_approx(turn_start),"Pilot advanced towards the table before turning to the exit")
		a._process(4.0)
		check(a.original_position.distance_to(a.target_position) < turn_start.distance_to(a.target_position),"Cantina pilot walks away from the exit")
		if a._body_node: # Native GetNodeYaw also returns zero when that optional node is absent.
			var body_forward := a._body_node.global_basis.y
			body_forward.y = 0.0
			var wanted := OrigModel.AXES*(a.target_position-a.original_position)
			wanted.y = 0.0
			check(body_forward.normalized().dot(wanted.normalized()) > 0.98,"Pilot%d rendered body faces away from its walking direction" % int(pod.id))
		a.original_position = Vector3(40.8,-267,-60)
		a.original_yaw = -169.9194
		a.walk_to(Vector3(-516,-320,-60),NAN,true)
		var arc_start := a.original_position
		a._process(0.25)
		check(a.original_position.distance_to(arc_start) > 0.1,"Cantina pilot%d walks in place during its turn" % int(pod.id))
		a._process(4.0)
		check(a.original_position.distance_to(a.target_position) < arc_start.distance_to(a.target_position),"Cantina pilot%d curved away from its destination" % int(pod.id))
		a.free()
	var pilot := _actor(int(GameState.pods[0].puppet),2)
	pilot.original_yaw = 180.0
	pilot.walk_to(Vector3(0,500,-60))
	check(is_equal_approx(pilot.original_yaw,180.0),"Starting a walk snapped the pilot heading")
	pilot._process(0.5)
	check(absf(wrapf(pilot.original_yaw-180.0,-180.0,180.0)) <= 22.501,"Pilot turns faster than the source floor rate")
	pilot.free()
	var droid := _actor(109,1)
	droid.walk_to(Vector3(0,300,-60))
	var seen := {}
	for frame in 300:
		seen[droid.command] = true
		droid._process(1.0/60.0)
	check(seen.has(6) and seen.has(0x0a) and seen.has(0x0b),"Droid skipped its unfold/start/walk clips")
	check(droid.original_position.y > 10.0,"Droid walking animation made no progress")
	droid.free()
	var watto := _actor(110,3)
	watto.original_yaw = 170.0
	watto.target_position = Vector3(0,500,-60)
	watto.play_state(0x1e)
	watto._process(0.5)
	check(is_equal_approx(watto.original_position.y,65.0),"Watto lost his original 130-unit flight speed")
	watto.free()
	print("FAIL Elmo motion" if failed else "PASS all25 pilot root-motion loops, no doubled travel, source turning, droid walk states and Watto flight")
	get_tree().quit(1 if failed else 0)
