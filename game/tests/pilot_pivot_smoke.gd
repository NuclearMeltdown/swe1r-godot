extends Node
## Vehicle-select puppets keep one fixed display position throughout clip 13.
## UpdatePitDroidAnims 0x43e620 has no animated foot-pivot correction.

const PILOTS := [0, 14, 18]
const CLIP_SECONDS := (1264.0 - 1118.0) / 30.0
const POSE_STEPS := 12

var _failed := false
var _samples := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	var hangar := Hangar.new()
	add_child(hangar)
	hangar.set_process(false)
	hangar.pc.clear()
	hangar._shot_frames = -1
	hangar.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	hangar.veh_shown = hangar.veh_sel
	hangar.veh_leave = -1
	for pilot: int in PILOTS:
		hangar._load_puppet(int(GameState.pods[pilot].puppet))
		var puppet := hangar._puppet
		check(puppet != null, "Pilot %d's imported character did not load" % pilot)
		if puppet == null:
			continue
		puppet.set_process(false)
		puppet.set_physics_process(false)
		var initial_position := puppet.position
		var worst_error := 0.0
		for pose in POSE_STEPS + 1:
			if pose > 0:
				puppet._animate(CLIP_SECONDS / POSE_STEPS)
			for yaw: int in [0, 90, 180, 270]:
				puppet.rotation.y = deg_to_rad(float(yaw))
				hangar._vehicle(1.0 / 60.0)
				var error := puppet.position.distance_to(initial_position)
				worst_error = maxf(worst_error, error)
				_samples += 1
				check(error < 0.000001,
						"Pilot %d pose %d yaw %d moved the fixed display position to %s" %
						[pilot, pose, yaw, puppet.position])
		print("Pilot %d fixed-position drift: %.9f" % [pilot, worst_error])
	hangar.free()
	for player: AudioStreamPlayer in Sfx._players:
		player.stop()
	print(("FAIL" if _failed else "PASS") + " fixed pilot position across %d imported-character poses/rotations" % _samples)
	get_tree().quit(1 if _failed else 0)
