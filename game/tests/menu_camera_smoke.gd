extends Node3D
## Real menu camera: native first step, independent focus, counter framing and intro handoff.
var failed := false

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func settle(h: Hangar) -> void:
	for frame in 1800:
		h._update_camera(1.0/60.0)
		if h._cam_t >= 1.0:
			return
	check(false,"Menu camera never reached its eye and focus targets")

func _ready() -> void:
	GameState.startup_movies_seen = true
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h.state = Hangar.VEHICLE_INTRO
	var first_eye := h._orig(Hangar.VI_EYE[0])
	var first_at := h._orig(Hangar.VI_AT[0])
	var table := h._orig(Hangar.VI_AT[1])
	h.cam_look(first_eye,first_at,true)
	h.cam_look(first_eye,table)
	h._update_camera(1.0/60.0)
	var opening_step := first_at.distance_to(h.cam_at)/Pod.UNIT
	check(opening_step > 0.45 and opening_step < 0.9,
			"Intro focus must use StepCameraToward's original 1.0 rate, not 2.0 (got %.3f units/frame)" % opening_step)
	check(h.cam.position.is_equal_approx(first_eye),"Stationary eye drifted during a focus-only move")
	for frame in 29:
		h._update_camera(1.0/60.0)
	check(h._cam_t < 1.0,"Intro must not snap on the old fixed half-second timer")
	settle(h)
	check(h.cam_at.is_equal_approx(table),"Intro focus did not arrive on the holotable")
	var positions: Array[Vector3] = []
	for fps in [30,60,144]:
		h.cam_look(first_eye,first_at,true)
		h.cam_look(first_eye,table)
		for frame in int(fps/2):
			h._update_camera(1.0/float(fps))
		positions.append(h.cam_at)
	check(positions[0].distance_to(positions[2])/Pod.UNIT < 2.0,"High-refresh rendering slowed the menu camera")
	settle(h)

	var moved_eye := h.cam.position
	var moved_at := h.cam_at
	h.cam_look(h._orig(Hangar.VI_EYE[2]),first_at)
	check(h.cam.position.is_equal_approx(moved_eye) and h.cam_at.is_equal_approx(moved_at),"Retarget snapped a near camera")
	var bad_aim := false
	for frame in 300:
		h._update_camera(1.0/60.0)
		bad_aim = bad_aim or (-h.cam.basis.z).dot((h.cam_at-h.cam.position).normalized()) < 0.99999
	check(not bad_aim,"Interpolated camera rotated away from its actual focus")
	settle(h)

	h.cam_look(Vector3.ZERO,h._orig(Vector3(0,1000,0)),true)
	h.cam_look(h._orig(Vector3(100,0,0)),table)
	check(is_equal_approx(h.cam_at.distance_to(h.cam.position)/Pod.UNIT,500.0),"Far focus was not shortened in original units")

	h.state = Hangar.WATTO
	var counter := Vector3(Hangar.SHOP_COUNTER[0],Hangar.SHOP_COUNTER[1],Hangar.SHOP_COUNTER[2])
	var xmin := INF
	var xmax := -INF
	for sample in 256:
		h._shop_camera(true)
		var eye := OrigModel.AXES.inverse()*h.cam.position/Pod.UNIT
		var dx := eye.x - counter.x
		xmin = minf(xmin, dx)
		xmax = maxf(xmax, dx)
		check(absf(dx) >= 179.999 and absf(dx) <= 190.001,"Shop camera x offset outside 180..190")
		check(eye.y >= counter.y-375.001 and eye.y <= counter.y-249.999 and eye.z >= 39.999 and eye.z <= 70.001,"Shop camera left the source eye range")
		var expected := (h._orig(counter)-h.cam.position).normalized()
		check((-h.cam.basis.z).dot(expected) > 0.99999,"Shop close-up did not frame the counter")
	check(xmin <= -179.999 and xmax >= 179.999,"Shop camera never produced the native -1/+1 sign sides")

	h.state = Hangar.MAIN
	h._orbit = Vector2.ZERO
	h._main_camera(true)
	var native: Dictionary = GameState.hangar.cameras[Hangar.POD_CAM]
	check(h.cam_at.is_equal_approx(h._orig(native.at)),"Cantina orbit uses the small pod instead of the table as pivot")
	# UpdateIdleCamera 0x45c810: the settled eye sways +-8 units along its right axis at 40 deg/s.
	h._idle_seeded = false
	h._idle_camera(1.0/60.0)
	var idle_base := h._cam_to.origin
	check(h._idle_base.is_equal_approx(idle_base),"Idle camera did not seed on its settled eye")
	h._idle_angle = 0.0
	h._idle_camera(2.25)
	var idle_off := h.cam.position - idle_base
	check(absf(idle_off.length()/Pod.UNIT - 8.0) < 0.01,"Idle camera sway is not 8 original units")
	check(absf(idle_off.normalized().dot(h._idle_right)) > 0.999,"Idle camera did not sway along its right axis")
	var next_eye := h._orig(Hangar.VI_EYE[0])
	h.cam_look(next_eye,table,true)
	h._idle_camera(1.0/60.0)
	check(h._idle_base.is_equal_approx(next_eye),"New camera target did not re-seed the idle sway")
	h.set_state(Hangar.VEHICLE_INTRO,Hangar.ROOM_CANTINA)
	var entrance: Dictionary = GameState.hangar.cameras[39]
	check(h.cam.position.is_equal_approx(h._orig(entrance.eye)) and h._cam_t < 1.0,"Cantina intro must start in the entrance")
	check(h._cam_to.origin.is_equal_approx(first_eye),"Entrance walk must lead to the first interior eye")
	h._update_camera(0.25)
	check(h.cam.position.distance_to(h._orig(entrance.eye)) > 0.1 and not h.cam.position.is_equal_approx(first_eye),"Entrance camera did not walk into the room")
	h.cam_look(first_eye,table,true)
	h.vi_phase = 4
	h._vehicle_intro(0.0)
	check(h._cam_to.origin.is_equal_approx(h._orig(Hangar.VI_EYE[2])) and h._at_to.is_equal_approx(table),"Final intro move changed the holotable focus")
	settle(h)
	h._vehicle_intro(0.0)
	check(h.state == Hangar.VEHICLE and h._at_to.is_equal_approx(table),"Pod-selection handoff jumped to a different focus")
	h.free()
	for player: AudioStreamPlayer in Sfx._players:
		player.stop()
	await get_tree().create_timer(0.2).timeout
	print("FAIL menu cameras" if failed else "PASS original 1.0 FPS-independent menu camera, eye/focus continuity, shop counter range, Cantina pivot and intro handoff")
	get_tree().quit(1 if failed else 0)
