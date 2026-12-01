extends Node
## U22: unlock fly-by timing, camera pan and menu music.

var failed := false

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	Sfx.racing = false
	Sfx.music_volume = 1.0
	Sfx.set_process(false)
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.pc.clear()
	h.res_unlocked = 0
	h.res_unlocked = 0
	h.set_state(Hangar.UNLOCK_SHOW, Hangar.ROOM_HANGAR)
	check(is_equal_approx(h.show_t,12.0),"Unlock show must start with the source 12 s timer")
	check(h._pod_holder.visible,"Unlock show must display the pod")
	var start := h._pod_holder.global_position
	check(start.z < -300.0,"Unlock pod must start at source Y=1200")
	var eye := h.cam.position
	h._unlock_show(2.0)
	h._unlock_show(0.0)
	var after := h._pod_holder.global_position
	check(absf((after.z-start.z)-200.0*Pod.UNIT) < 0.5,"Unlock pod must travel 100 units/s")
	check(is_equal_approx(h.show_t,10.0),"Unlock timer must count down in real seconds")
	h._unlock_show(0.01)
	check(h.show_moved,"Unlock camera must pan after the first two seconds")
	check(h._cam_to.origin.distance_to(h._orig(Hangar.SHOW_EYE+Vector3(500,0,0))) < 0.01,"Unlock camera must pan 500 units sideways")
	check(h.show_t < 10.0,"Unlock show must keep running after the pan")
	Sfx._process(0.016)
	var menu_playing := false
	for i in Sfx.VOICES:
		if Sfx._ids[i] == Sfx.MENU_THEME and Sfx._players[i].playing:
			menu_playing = true
	check(not menu_playing,"Unlock show must not play the menu theme")
	print("FAIL unlock show" if failed else "PASS unlock show 12 s / 100 per s / camera pan / no menu theme")
	get_tree().quit(1 if failed else 0)
