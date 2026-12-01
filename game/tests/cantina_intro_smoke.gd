extends Node
## Runs the full real-frame intro, including child animation order and live camera tracking.
const Actor := preload("res://scripts/elmo_actor.gd")
var failed := false

func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func capture(label: String) -> void:
	if not OS.get_cmdline_user_args().has("--shot"):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../artifacts/effects/cantina-"+label+".png"))

func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	GameState.tournament = true
	seed(7)
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.pc.clear()
	h._shot_frames = -1
	h.set_state(Hangar.MAIN,Hangar.ROOM_CANTINA)
	var old: Actor = h._cantina_guides[1]
	var home: Vector3 = old.get_meta("cantina_home")
	old.free()
	var guide := Actor.new()
	guide.focus_height = float(GameState.pods[0].scale)
	check(guide.setup(int(GameState.pods[0].puppet),2,home,0.0,0x11),"Intro guide failed to load")
	guide.set_meta("cantina_home",home)
	h._cantina_actors.add_child(guide)
	h._cantina_guides[1] = guide
	if OS.get_cmdline_user_args().has("--shot"):
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(960,540)
	h.set_state(Hangar.VEHICLE_INTRO,Hangar.ROOM_CANTINA)
	var entrance: Vector3 = h._orig(GameState.hangar.cameras[39].eye)
	check(h.cam.position.is_equal_approx(entrance),"Intro skipped its entrance camera")
	check(h._cantina_actors.get_child_count() == 4,"Cantina must use its four original guests")
	# SetupScreenScene 0x4592d3: the type-10 droid stands at waypoint 10..12, the type-7
	# protocol droid at waypoint 8 (0x459436). Sharing 8 made the small one clip into it.
	var small: Node3D = null
	var tall: Node3D = null
	for child in h._cantina_actors.get_children():
		if child is Actor:
			if child.actor_type == 10: small = child
			elif child.actor_type == 7: tall = child
	check(small != null and tall != null, "Both original cantina droids must exist")
	if small and tall:
		check(small.original_position.z == tall.original_position.z,
				"Both cantina droids stand on the cantina floor")
		check(small.original_position.distance_to(tall.original_position) > 10.0,
				"The cantina droids must not share a waypoint (distance %.2f)" %
				small.original_position.distance_to(tall.original_position))
	var entry_travel := 0.0
	var tracking := 0
	var turning := 0
	var turning_steps := 0
	var walking_steps := 0
	var max_focus_error := 0.0
	var prior := guide.original_position
	var completed := false
	var snapshots := {}
	var final_frames := 0
	for frame in 4000:
		await get_tree().process_frame
		if h.state == Hangar.VEHICLE_INTRO:
			if h.vi_phase == 0:
				entry_travel = maxf(entry_travel,h.cam.position.distance_to(entrance)/Pod.UNIT)
				if frame >= 12 and not snapshots.has("entrance"):
					snapshots.entrance = true
					await capture("entrance-walk")
			if h.vi_phase == 3:
				tracking += 1
				max_focus_error = maxf(max_focus_error,h.cam_at.distance_to(h._vehicle_guide_focus())/Pod.UNIT)
				var error := absf(guide._heading_error(guide._desired_heading()))
				if error > 5.0:
					turning += 1
					if guide.original_position.distance_to(prior) > 0.001:
						turning_steps += 1
				elif guide.original_position.distance_to(prior) > 0.001:
					walking_steps += 1
				if tracking >= 36 and not snapshots.has("following"):
					snapshots.following = true
					await capture("following-guide")
			prior = guide.original_position
		elif h.state == Hangar.VEHICLE:
			final_frames += 1
			if final_frames >= 120:
				check(h._puppet != null,"Pilot missing in vehicle selection")
				check(h._puppet.position.is_equal_approx(h._holo_pilot_anchor()),"Pilot left its fixed display position")
				var pod_origin := h._pod_holder.position-h._pod_holder.basis*h._pod_centre
				check(pod_origin.distance_to(h._orig(Hangar.POD_POS)) < 0.001,"Pod lost its original middle origin")
				await capture("pilot-left-pod-middle")
				completed = true
				break
	check(completed,"Full Cantina intro did not reach pod selection")
	check(entry_travel > 100.0,"Entrance camera did not walk through the room")
	check(tracking >= 60 and max_focus_error < 4.0,"Camera lost the guide while it departed")
	check(walking_steps >= 60,"Guide must walk out after turning")
	print("Cantina timeline: entry %.1f units; tracking %d frames; turning %d/%d; walking %d; focus error %.3f" % [entry_travel,tracking,turning_steps,turning,walking_steps,max_focus_error])
	h.free()
	for player: AudioStreamPlayer in Sfx._players:
		player.stop()
	await get_tree().create_timer(0.2).timeout
	print("FAIL Cantina timeline" if failed else "PASS full Cantina entrance, native turn-and-walk cycle, full walk-out, live following, four original guests, pilot-left/pod-middle handoff")
	get_tree().quit(1 if failed else 0)
