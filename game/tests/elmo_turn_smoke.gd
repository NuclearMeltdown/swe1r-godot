extends Node
## R5 ElmoTurnToFaceTarget 0x4692a0: 5° snap, 90°/s in the helper; the Cantina movement
## command keeps its own explicit 45°/s rate.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	var a: Node3D = Hangar.ElmoActor.new()
	a.original_position = Vector3(0, 0, 0)
	a.original_yaw = 0.0
	check(not a._turn_towards(90.0, 1.0 / 60.0), "far goal must keep turning")
	check(absf(a.original_yaw - 1.5) < 0.0001,
			"helper must turn 90 degrees/s by default (got %.4f)" % a.original_yaw)
	a.original_yaw = 0.0
	check(a._turn_towards(4.9, 1.0 / 60.0), "within five degrees must snap")
	check(is_equal_approx(a.original_yaw, 4.9), "snap must take the goal angle")
	a.original_yaw = 0.0
	a._turn_towards(90.0, 1.0 / 60.0, 45.0)
	check(absf(a.original_yaw - 0.75) < 0.0001,
			"explicit Cantina rate must stay 45 degrees/s (got %.4f)" % a.original_yaw)
	a.free()
	print("FAIL elmo turn" if failed else "PASS ElmoTurnToFaceTarget five-degree snap, 90/s helper and explicit 45/s Cantina rate")
	get_tree().quit(1 if failed else 0)
