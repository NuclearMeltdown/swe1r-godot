extends OrigModel
## Menu character clips and scales from swrObjElmo_SetAnimState (0x466ec0),
## SetTransformAndAnimById (0x468800), and GetAnimTiming (0x468a30).
## Coordinates remain original Z-up units until the final transform.

const PILOT_FRAMES := [[1,14],[15,49],[51,65],[66,215],[216,365],[366,425],
		[426,575],[576,725],[726,875],[876,935],[936,995],[996,1055],[1056,1115],[1118,1264]]
const WATTO_FRAMES := [[1,60],[61,120],[121,180],[181,240],[241,300],[301,420],
		[421,480],[481,540],[541,600],[601,644],[645,720],[721,770],[771,820],[821,870],[871,920],[921,965]]
const DROID_FRAMES := [[1,100],[101,185],[187,197],[206,217],[218,242],[243,256],
		[257,406],[407,515],[516,519],[520,528],[529,545],[545,560],[562,570],[570,604],
		[604,627],[627,651],[652,692],[693,724],[724,754],[759,769],[770,825],[826,865],
		[866,955],[956,964],[965,978],[979,1104],[1105,1230],[1231,1290],[1291,1345]]
const GUEST_FRAMES := {8:[[1,15],[16,60],[61,75],[76,195],[76,195],[0,0]],
		9:[[2,14],[15,80],[81,105],[106,227],[228,397],[308,397]],
		10:[[2,16],[17,40],[41,65],[66,150]],11:[[1,15],[16,45],[46,60],[61,140],[141,240],[0,0]],
		12:[[2,14],[15,50],[51,65],[66,200],[1,15],[16,45]]} # 0x4c2698..0x4c26ff
const WAYPOINTS := [Vector3(-200,-280,-60),Vector3(-516,-467,-60),Vector3(-564,-621,-60),
		Vector3(-82,70,12),Vector3(-48,173,-40),Vector3(-67,-76,-125),Vector3(-14,101,35),
		Vector3(-8,40,4),Vector3(0,110,-60),Vector3(-210,-44,-60),Vector3(-67,-22,-60),
		Vector3(139,22,-60),Vector3(289,-36,-60),Vector3(-155,0,-60),Vector3(131,45,-60),
		Vector3(32,200,-145)] # 0x4c4510
const WATTO_BANTER := [[0x30,0x31,0x32,0x22,0x2b],[0x23,0x24,0x25,0x26,0x27],
		[0x19,0x20,0x2c,0x19,0x20],[0x18,0x2e,0x13,0x29,0x2b]] # 0x4676c2

var actor_type := 2
var command := 0x14
var original_position := Vector3.ZERO
var original_yaw := 0.0
var target_position := Vector3.ZERO
var voices := false
var focus_height := 90.0 # Elmo+0xbc; racer PodData+0x20, pit-droid height set by LoadPuppet
var display_scale := 1.0 # podium sets the source node scale 0.1; normal scenes keep 1.0
var walking := false
var _wait := 0.0
var _last_idle := -1
var _arrival_yaw := NAN
var _moving_turn := false
var _walk_speed := 1.0
var role_timer := 0.0                 # role 0's 8+4*U delay
var _command_elapsed := 0.0
var _motion_node: Node3D
var _body_node: Node3D


## swrModel_LoadPuppet 0x45ce10 / swrObjElmo_Init_Maybe 0x4686b0: load the puppet model and
## start its animation state.
func setup(model: int, type: int, pos: Vector3, yaw: float, cmd: int) -> bool:
	actor_type = type
	original_position = pos
	target_position = pos
	original_yaw = yaw
	if not load_model(model):
		return false
	_motion_node = part(1)
	_body_node = part(2) if actor_type == 2 else null
	play_state(cmd)
	return true


static func scale_for(type: int, cmd: int) -> float:
	match type:
		1: return 0.3
		2: return 0.1 if cmd == 0x1b or cmd == 0x1c else 0.3
		3: return 0.24
		4: return 2.5
		5: return 0.4
		7: return 0.23
		8: return 1.8
		9: return 1.7
		10: return 1.5
		11: return 2.0
		12: return 1.7
	return 1.0


static func clip_for(type: int, cmd: int, variant := 0) -> Vector2:
	var frames: Array
	var index := 0
	var fps := 30.0
	match type:
		1:
			frames = DROID_FRAMES
			fps = 1.0/0.0666             # SetAnimState's exact frame-to-seconds factor
			index = {0x10:0,2:15,3:14,4:16,5:16,6:11,7:19,8:20,9:21,
					0x0a:8,0x0b:9,0x0d:3,0x0e:4,0x0f:5}.get(cmd,16)
		2:
			frames = PILOT_FRAMES
			match cmd:
				0x11: index = 5
				0x12: index = [3,6,7,4,8][posmod(variant,5)]
				0x14: index = variant if variant in [11,12] else 1
				0x18,0x19: index = 9
				0x1a: index = 10
				0x1b,0x1c: index = 13
				_: index = 1
		3:
			frames = WATTO_FRAMES
			index = {0x1f:11,0x20:12,0x21:15,0x23:3,0x24:1,0x25:13,0x26:14,0x27:2}.get(cmd,0)
		4: return Vector2(0.03333,14.3333)  # workshop Elmo 0x13 / model111
		5: return Vector2(0.03333,4.2)      # workshop Elmo 0x14 / model112
		7: return Vector2(0.0666,5.0616) # fixed timing at 0x468b61
		8,9,10,11,12:
			frames = GUEST_FRAMES[type]
			index = {0x2b:0,0x2c:1,0x2d:2,0x2e:3,0x2f:0,0x30:1,0x31:2,0x32:3,
					0x33:0,0x34:1,0x35:2,0x36:3,0x37:4,0x38:0,0x39:1,0x3a:2,0x3b:3,0x3c:4,
					0x3d:0,0x3e:1,0x3f:2,0x40:3,0x41:4,0x42:5}.get(cmd,3)
		_: return Vector2.ZERO
	return Vector2(frames[index][0] / fps, frames[index][1] / fps)


func play_state(cmd: int, clip_speed := 0.0) -> void:
	# swrObjElmo_SetAnimState 0x466ec0 / SetAnimStateById 0x468fe0.
	command = cmd
	_command_elapsed = 0.0
	walking = (actor_type == 2 and cmd in [0x13,0x14]) or (actor_type == 1 and cmd in [6,0x0a,0x0b])
	if cmd == 0:
		animate = false # state0 clears the animation-enabled flags and keeps the current pose
		_place_actor()
		return
	visible = true
	var variant := 0
	if actor_type == 2 and cmd == 0x12:
		variant = randi() % 5
		if variant == _last_idle:
			variant = (variant + 1) % 5
		_last_idle = variant
	if actor_type == 2 and cmd == 0x14:
		var angle := _heading_error(_desired_heading())
		variant = 12 if absf(angle) >= 175.0 else (11 if absf(angle) > 85.0 else 1)
	var timing := clip_for(actor_type, cmd, variant)
	var speed := clip_speed if clip_speed > 0.0 else (0.5 if actor_type == 10 else 1.0)
	var loop := not ((actor_type == 2 and (cmd in [0x12,0x19,0x1a] or (cmd == 0x14 and variant != 1))) or (actor_type == 1 and cmd in [2,3,4,5,6,0x0a,7,9,0x0f]) or (actor_type == 3 and cmd in [0x1f,0x21,0x23,0x24,0x25,0x26,0x27]) or cmd == 0x10)
	animate = cmd != 0
	play_clip(timing.x, timing.y, speed, loop)
	if actor_type == 1 and cmd == 8:
		Sfx.play(0x31 if randf() < 0.3 else 0x32,6,0.25,0.5)
	# SetAnimState 0x46728b plays the opposite turn backwards, from its end.
	if actor_type == 2 and cmd == 0x14 and variant == 11 and _heading_error(_desired_heading()) < 0.0:
		for a: Dictionary in _anims:
			a.state.speed = -1.0
			a.state.time = timing.y
			a.state.reset = true
		_animate(0.0)
	_wait = randf_range(3.0,5.0)
	if actor_type == 3 and cmd == 0x1d and voices:
		# swrObjElmo_PlayRandomVoiceSfx_Maybe 0x467c80
		# SetAnimState chooses these groups with probabilities .5, .25, .05, .20.
		var r := randf()
		var group := 0 if r < 0.5 else (1 if r < 0.75 else (2 if r < 0.8 else 3))
		if GameState.base_pilot(GameState.pilot) == 2 and group == 2:
			group = 3
		Sfx.voice_random(2,0,WATTO_BANTER[group])
	if actor_type == 3 and voices and cmd in [0x23,0x24,0x25,0x26] and randf() < 0.25:
		Sfx.voice_random(2,0,[0xb,0xc,0xd,0x2d,0x14] if cmd in [0x23,0x25] else [0x12,0x28,0x36,0xe,0x17])
	_place_actor()


## Intro 0x43c93a: begin the source turn/walk sequence without teleporting the heading.
func walk_to(pos: Vector3, face_at_end := NAN, moving_turn := false, speed := 1.0, start_cmd := -1) -> void:
	target_position = pos
	_arrival_yaw = face_at_end
	_moving_turn = moving_turn
	_walk_speed = speed
	if start_cmd >= 0:
		play_state(start_cmd)
	elif moving_turn:
		play_state(0x0b if actor_type == 1 else 0x13)
	else:
		play_state(6 if actor_type == 1 else 0x14)
	walking = true


static func _waypoint_index(pos: Vector3) -> int:
	for i in WAYPOINTS.size():
		if absf(pos.x - WAYPOINTS[i].x) < 0.1 and absf(pos.y - WAYPOINTS[i].y) < 0.1:
			return i
	return -1


func _place_actor() -> void:
	var yaw := original_yaw
	# F0 0x46845e subtracts the pilot's animated body yaw (GetNodeYaw 0x44b4a0)
	# before turning the root. Otherwise the clip's own turn reverses the actor's facing.
	var body := _body_node
	if body and command != 0x1b:
		yaw -= rad_to_deg(atan2(-body.basis.y.x,body.basis.y.y))
	transform = Transform3D(Basis(Vector3.UP,deg_to_rad(yaw))
			* scale_for(actor_type,command) * display_scale,
			AXES * original_position * Pod.UNIT)
	# GetEngineNodeOffsetPos 0x44afb0 counts part1's animated local Y in the position.
	# Keep that travel in original_position, so the model does not translate a second time.
	var motion := _motion_node if actor_type in [1,2] else null
	if motion:
		transform.origin -= transform.basis * AXES * Vector3(0,motion.position.y,0) * Pod.UNIT


func _heading_error(goal: float) -> float:
	return wrapf(goal-original_yaw,-180.0,180.0)


func _desired_heading() -> float:
	# swrObjElmo_GetWaypointIndex 0x4691c0 / SetTargetWaypoint 0x469200.
	if original_position.distance_to(target_position) <= 10.0:
		return original_yaw if is_nan(_arrival_yaw) else _arrival_yaw
	return rad_to_deg(atan2(original_position.x-target_position.x,target_position.y-original_position.y))


## swrObjElmo_TurnToFaceTarget 0x4692a0: five-degree snap, otherwise 90 degrees/s. The
## separate movement update 0x468d50 turns at 90/factor degrees/s where factor is 2 for a
## target at z=-60 (Cantina), i.e. 45 degrees/s; that rate is passed by its command branch
## and is not part of this helper.
func _turn_towards(goal: float, dt: float, moving_rate := 0.0) -> bool:
	var angle := _heading_error(goal)
	var rate := moving_rate if moving_rate > 0.0 else 90.0
	if absf(angle) <= 5.0:
		original_yaw = goal
		return true
	original_yaw = wrapf(original_yaw+signf(angle)*rate*dt,-180.0,180.0)
	return false


func _motion_done() -> bool:
	if not _anims.is_empty() and float(_anims[0].state.speed) < 0.0:
		return float(_anims[0].state.time) <= float(_anims[0].state.lo)
	return clip_done()


func _walk_step(dt: float) -> void:
	var arrived := original_position.distance_to(target_position) <= 10.0
	if actor_type == 2:
		if command == 0x13:
			if arrived:
				play_state(0x14)
			elif _moving_turn:
				_turn_towards(_desired_heading(),dt,90.0)
			else:
				original_yaw = _desired_heading()
		if command == 0x14 and _turn_towards(_desired_heading(),dt,
				45.0 if is_equal_approx(target_position.z,-60.0) else 90.0):
			play_state(0x11 if arrived else 0x13)
	elif actor_type == 1:
		# F0 0x467dbf..0x467df6 + F3 0x4685cf..0x4685fb: clip 6 (DROID_FRAMES[11] = [545,560])
		# already bakes a smooth -90 deg turn on part1. Keep original_yaw fixed while it plays,
		# then fold the clip's final yaw into original_yaw on the handoff to 0x0a so the root
		# continues seamlessly with zero snap or double-rotation.
		if command == 6:
			if _motion_done():
				var baked := rad_to_deg(atan2(-_motion_node.basis.y.x, _motion_node.basis.y.y)) \
						if _motion_node else -78.0
				original_yaw = wrapf(original_yaw + baked, -180.0, 180.0)
				play_state(0x0a)
		elif command == 0x0a:
			_turn_towards(_desired_heading(), dt, 90.0)
			if _motion_done():
				play_state(0x0b)
		elif command == 0x0b:
			_turn_towards(_desired_heading(), dt, 90.0)
			if arrived:
				# TryTransition 0x469230: shop waypoint 0 -> 1 -> 2 -> stop & hide (0x4685c7).
				var wp := _waypoint_index(target_position)
				if wp == 0:
					target_position = WAYPOINTS[1]
				elif wp == 1:
					target_position = WAYPOINTS[2]
				else:
					walking = false
					play_state(0)
					if wp == 2:
						visible = false


func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	# Small steps preserve native root-jump detection and transitions after a slow frame.
	var remaining := dt
	while remaining > 0.000001:
		var step := minf(remaining,1.0/60.0)
		_step_actor(step)
		remaining -= step


func _step_actor(dt: float) -> void:
	# swrObjElmo_F3 0x468570: per-frame movement/animation state.
	if walking and _moving_turn:
		_walk_step(dt)
	var motion := _motion_node if actor_type in [1,2] else null
	var before := motion.position.y if motion else 0.0
	# Faster departure uses a faster walk cycle, preserving stride/foot timing.
	super._process(dt*_walk_speed if walking else dt)
	var locomotion := (actor_type == 2 and command == 0x13) or (actor_type == 1 and command in [0x0a,0x0b])
	if motion and walking and locomotion and (_moving_turn or absf(_heading_error(_desired_heading())) <= 5.0):
		var travel := motion.position.y-before
		# F0 helper 0x44b060 cancels animation reset/wrap jumps outside +/-30 (and negative
		# wrap jumps on Pit Droid's 0x0a/0x0b cycle so feet never snap backwards).
		var valid_step := (travel > 0.0 and travel <= 30.0) if actor_type == 1 else (absf(travel) <= 30.0)
		if valid_step:
			var to_goal := target_position-original_position
			# Use the clip's stride. The Cantina guide follows its changing heading in
			# an arc instead of playing a walk cycle while its root is held still.
			if actor_type == 2:
				to_goal.z = 0.0
			var stride := travel*scale_for(actor_type,command)
			if _moving_turn:
				var heading := deg_to_rad(original_yaw)
				var delta := Vector3(-sin(heading),cos(heading),0.0)*stride
				original_position += delta if delta.dot(to_goal) < to_goal.length_squared() else to_goal
			else:
				original_position += to_goal.normalized()*minf(stride,to_goal.length())
	_wait -= dt
	if walking and not _moving_turn:
		_walk_step(dt)
	if actor_type == 2:
		if command == 0x11 and _wait <= 0.0:
			play_state(0x12)
		elif command in [0x12,0x19,0x1a] and clip_done():
			play_state(0x11)
	elif actor_type == 3:
		if command == 0x1d and _wait <= 0.0:
			if original_position.is_equal_approx(WAYPOINTS[4]) and randi()%6 == 0:
				# swrObjElmo_TryTransition 0x469230: pick the next waypoint or despawn.
				target_position = WAYPOINTS[3]
				play_state(0x1e)
			else:
				play_state(0x27)
		elif command in [0x23,0x24,0x25,0x26,0x27] and clip_done():
			play_state(0x1d)
		elif command == 0x1e:
			# Watto's flight really is 130 units/s (F0 0x468210); not animation travel.
			original_position = original_position.move_toward(target_position,130.0*dt)
			if original_position.is_equal_approx(target_position):
				play_state(0x22)
		elif command == 0x22:
			var heading := rad_to_deg(atan2(original_position.x-12.0,-116.0-original_position.y))
			# F0 0x4682b1 calls UpdateMovement 0x468d50: 90°/s here (the 45°/s factor
			# applies only at target z=-60).
			if _turn_towards(heading,dt):
				play_state(0x1f if target_position == WAYPOINTS[3] else 0x1d)
		elif command == 0x1f and clip_done():
			play_state(0x20)
		elif command == 0x20 and _wait <= 0.0:
			play_state(0x21)
		elif command == 0x21 and clip_done():
			target_position = WAYPOINTS[4]
			play_state(0x1e)
	elif actor_type == 1:
		_command_elapsed += dt
		# Workshop droid states.  Role 0 uses 0x0e -> 0x0f -> 0x0d; welding roles
		# cycle 8 -> 9 -> 7 -> 8 and keep sound 0x33 alive while welding.
		if command == 8:
			Sfx.keep(0x33,6,0.25,0.5)
			var choice := randf()              # drawn before the clip-end test in the source
			if int(choice*3.0) == 0 and not _anims.is_empty() \
					and float(_anims[0].state.time) >= 825.0*0.0666-0.1:
				play_state(9)
		elif command == 9 and clip_done():
			play_state(7)
		elif command == 7 and clip_done():
			play_state(8)
		elif command == 3 and clip_done():
			play_state(2)
		elif command == 0x0e:
			if not _anims.is_empty() and float(_anims[0].state.time) >= 242.0*0.0666-0.1 \
					and _command_elapsed > role_timer:
				play_state(0x0f)
		elif command == 0x0f and clip_done():
			play_state(0x0d)
	_place_actor()
