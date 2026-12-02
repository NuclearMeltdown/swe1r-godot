extends Node
## Runs the real menu state machine and imported character animations. No profile is saved.
const Actor := preload("res://scripts/elmo_actor.gd")

class ProbeHangar extends Hangar:
	var loaded_races := 0
	func _load_race() -> void:
		loaded_races += 1

var failed := false

func check(ok: bool, description: String) -> void:
	if not ok:
		failed = true
		push_error(description)


func advance_to(actor: Actor, cmd: int) -> void:
	for frame in 1800:
		actor._process(1.0/60.0)
		if actor.command == cmd:
			return

func _ready() -> void:
	seed(7)
	var saved_pilot := GameState.pilot
	var saved_droids := GameState.pit_droids
	var saved_intro := GameState.startup_movies_seen
	GameState.pilot = 0
	GameState.pit_droids = 2
	GameState.startup_movies_seen = true
	var h := ProbeHangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h.set_state(Hangar.MAIN,Hangar.ROOM_CANTINA)
	h.ui._queue.clear()
	h._main(0.0)
	var track_title := Ui320._normalise_font_prefix(h._track_name(GameState.track))
	check(track_title == "" or not h.ui._queue.any(func(e: Array) -> bool: return str(e[3]).contains(track_title)),"Main menu must not draw a track title (0x4368a0 only creates T474)")
	var wrapped := Ui320._normalise_font_prefix("~c~s~f4~c~sTrack Favorite:")
	check(wrapped.begins_with("~f4") and wrapped.count("~f4") == 1,"Nested font code must precede visible menu text")
	var font: Dictionary = Ui320._fonts.fonts[Ui320._fonts.slots[4]]
	check(Ui320.string_width("~f4~sTEST", font) == Ui320.string_width("TEST", font),"Font commands must not affect text width")
	check(Ui320.string_width("~~Boost", font) == Ui320.string_width("Boost", font),"Nonprinting marker must not affect alignment")
	check(h._cantina_actors.get_child_count() == 4,"Cantina must use exactly its four source guest slots")
	var models: Array[int] = []
	for a in h._cantina_actors.get_children():
		models.append(a.model_id)
	check(models.has(244) and models.has(247) and h._cantina_guides[0].actor_type == 2,"Cantina must use its source alien models and a random racer")
	for a in h._cantina_actors.get_children():
		if a.model_id == 244:
			check(a.original_position.is_equal_approx(Actor.WAYPOINTS[8]) and is_equal_approx(a.original_yaw,190.08),"Protocol droid must use waypoint8 and its fixed 190.08-degree heading")
	check(h._cantina_guides[0].original_position.is_equal_approx(Actor.WAYPOINTS[9]),"Source racer guest must stand at waypoint9")
	check(h._cantina_guides[1].original_position in [Actor.WAYPOINTS[10],Actor.WAYPOINTS[11],Actor.WAYPOINTS[12]],"Second guest must use waypoint10, 11 or 12")
	check(h._cantina_guides[1].actor_type in [1,2],"Second Cantina guide must be a droid or racer")
	check(h._holo_projector != null and h._holo_projector.model_id == 175,"Cantina must load its separate holo projector")
	check(h._holo_projector.position.is_equal_approx(h._orig(Vector3(60,-375,-60))) and is_equal_approx(h._holo_projector.scale.x,0.2),"Projector must use the source position and scale")
	check(is_equal_approx(Hangar._holotable_speed(0.0),0.5) and is_equal_approx(Hangar._holotable_speed(6.26666/2.0),1.0)
			and is_equal_approx(Hangar._holotable_speed(6.26666),1.5),"Holotable spin speed is not the source ease 0.5..1.5")
	h._process(0.1)
	check(h._holo_projector._anims.size() == 3 and h._holo_projector._anims[0].state.speed > 0.5,
			"Holotable projection fields do not follow the spin speed")
	h.set_state(Hangar.VEHICLE_INTRO, Hangar.ROOM_CANTINA)
	var saved_tournament := GameState.tournament
	var saved_guide := h._cantina_guides[1]
	GameState.tournament = true
	for type in [1,2]:
		var guide := Actor.new()
		guide.focus_height = 90.0 if type == 1 else float(GameState.pods[0].scale)
		check(guide.setup(109 if type == 1 else int(GameState.pods[0].puppet),type,Actor.WAYPOINTS[9],0.0,0 if type == 1 else 0x11),"Both possible guide types must load")
		h._cantina_actors.add_child(guide)
		h._cantina_guides[1] = guide
		h._enter_vehicle_intro()
		h.vi_phase = 1
		h._cam_t = 1.0
		var guide_at := h._orig(Vector3(40.8,-267.0,guide.focus_height*0.8-60.0))
		h._vehicle_intro(0.0)
		check(h.vi_phase == 2 and (-h._cam_to.basis.z).dot((guide_at - h.cam.position).normalized()) > 0.999,"Intro camera must look at the Cantina guide")
		check(guide.walking and guide.command == (6 if type == 1 else 0x14),"Intro guide must start its native turn-and-walk sequence as the camera turns to it (0x43c93a)")
		h._cam_t = 1.0
		h._vehicle_intro(0.0)
		check(h.vi_phase == 3 and is_equal_approx(h.vi_t, 5.0),"Phase 2 completion must enter 5 s guide-follow phase 3 (0x43c988)")
		var start: Vector3 = guide.original_position
		guide._process(2.5)
		check(guide.original_position.distance_to(start) > 0.1,"Guide must walk out after completing its turn animation")
		h._vehicle_intro(0.25)
		check(h.cam_at.distance_to(h._vehicle_guide_focus()) < 0.001,"Camera stopped looking after the departing guide")
		guide._process(4.0)
		check(guide.original_position.distance_to(Hangar.CANTINA_EXIT) < start.distance_to(Hangar.CANTINA_EXIT),"Both guide types must walk towards the exit")
		guide.free()
	h._cantina_guides[1] = saved_guide
	GameState.tournament = saved_tournament
	h.set_state(Hangar.VEHICLE, Hangar.ROOM_CANTINA)
	h._vehicle(0.0)
	check(h._puppet != null, "Vehicle selection must show its pilot")
	check(is_zero_approx(h.veh_rot), "Vehicle selection must restart the display rotation at 0")
	check(h.veh_shown >= 0 and h._flag_shown == h.pilots[h.veh_shown], "Flag must show the displayed pilot")
	check(h._pilot_presentation.visible and h._puppet.get_parent() == h._pilot_presentation._viewport,"Selected pilot must use the independent presentation depth buffer")
	var start_time: float = h._puppet._anims[0].state.time
	var pilot_position: Vector3 = h._puppet.position
	for i in 150:
		h._puppet._process(1.0 / 30.0)
		h._vehicle(0.0)
		check(h._puppet.position.is_equal_approx(pilot_position),"Pilot animation must retain its fixed display position")
	check(h._puppet._anims[0].state.time != start_time,"Pilot animation must keep advancing")
	h.set_state(Hangar.PLANET, Hangar.ROOM_CANTINA)
	check(not h._pod_holder.visible and h._puppet == null, "Selected pod and pilot must leave during track selection")
	check(not h._pilot_presentation.visible and h._pilot_presentation._viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED,"Pilot presentation must stop rendering after pod selection")
	check(h._holo_projector.visible,"Track selection must keep the holo projector")
	h.set_state(Hangar.COURSE, Hangar.ROOM_CANTINA)
	if GameState.tournament:
		h.ui._queue.clear()
		h._course(0.0)
		var requirement := Ui320._normalise_font_prefix(Ui320.t(527 if GameState.required_place(GameState.circuit, h.trk_sel) == 3 else 528))
		var caption_y := -1.0
		for entry in h.ui._queue:
			if entry[3] == requirement: caption_y = float(entry[1])
		var rec: Dictionary = GameState.records[GameState.track * 2 + int(GameState.mirror)]
		var portrait := Ui320.sprite_texture(GameState.base_pilot(int(rec.pilot3)) + 0x17)
		check(portrait != null and caption_y >= 85.0 + portrait.get_height() * 0.25,"Course requirement text must not overlap the record portrait")
	h.set_state(Hangar.MAIN, Hangar.ROOM_CANTINA)
	check(not h._pod_holder.visible and h._puppet == null, "Selected pod must not reappear after track selection")

	h.set_state(Hangar.WATTO,Hangar.ROOM_SHOP)
	check(h._watto_model.model_id == 110,"Watto model missing")
	check(h._watto_model.original_position == Actor.WAYPOINTS[4],"Watto must start at waypoint4")
	check(is_equal_approx(h._watto_model.scale.x,0.24),"Watto source scale changed")
	check(h._shop_guest != null and h._shop_guest.original_position in [Actor.WAYPOINTS[13],Actor.WAYPOINTS[14]],"Shop must choose a source customer slot")
	check(h._shop_guest.actor_type in [2,8,9,10,11,12] and h._shop_guest.model_id != int(GameState.pods[GameState.pilot].puppet),"Shop customer must be a species guest or another racer")
	check(h._random_guest_racer(int(GameState.pods[GameState.pilot].puppet))[0] != int(GameState.pods[GameState.pilot].puppet),"Random racer customers must exclude the selected pilot")
	check(h._shop_player != null and h._shop_player.model_id == int(GameState.pods[GameState.pilot].puppet),"Shop must show the selected pilot")
	h._shop_player._process(15.0)
	check(h._shop_player.original_position.distance_to(Hangar.SHOP_PLAYER_TARGET) <= 10.0 and not h._shop_player.walking,"Shop pilot must walk into view and turn to face Watto")
	# PlayWattoVoiceLines_Maybe 0x437ea0 is event-driven, not a timer.
	Sfx.set_process(false)
	for p in Sfx._players:
		p.stop()
	Sfx._ids.fill(-1)
	Sfx._cat_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	h._shop_voice_greeted = false
	h._shop_voice_pending = false
	for i in 60:
		h._watto(1.0)
	var shop_random: Array[int] = []
	for id in [0x16,0x17,0x1e,0x1f,0x38]:
		shop_random.append(Sfx.voice_slot(2,0,id))
	check(not shop_random.any(func(slot): return slot in Sfx._ids),"Shop must not talk continuously on a timer")
	h._shop_voice_pending = true
	h._watto(0.0)
	check(Sfx.voice_slot(2,0,1) in Sfx._ids,"Shop entry must play Watto's greeting line")
	for p in Sfx._players:
		p.stop()
	Sfx._ids.fill(-1)
	Sfx._cat_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	h._shop_voice_pending = true
	h._watto(0.0)
	check(shop_random.any(func(slot): return slot in Sfx._ids),"A shop menu event must trigger one random Watto line")
	for p in Sfx._players:
		p.stop()
	Sfx._ids.fill(-1)
	# Every random guest choice must load its actual source clip, including type12's
	# index4, which aliases the following timing table in the original executable.
	for guest in [[247,10,0x2e],[246,9,0x32],[319,11,0x37],[248,12,0x3c],[245,8,0x41]]:
		var a := Actor.new()
		check(a.setup(guest[0],guest[1],Actor.WAYPOINTS[13],0.0,guest[2]),"Shop guest failed to load")
		var clip := Actor.clip_for(guest[1],guest[2])
		check(clip.y > clip.x,"Shop guest source timing invalid")
		a.free()
	var watto: OrigModel = h._watto_model
	watto.voices = false
	watto.target_position = Actor.WAYPOINTS[3]
	watto.play_state(0x1e)
	advance_to(watto,0x1f)
	check(watto.command == 0x1f,"Watto must enter counter arrival after flying to waypoint3")
	advance_to(watto,0x20)
	check(watto.command == 0x20,"Watto counter arrival must settle into waiting")
	advance_to(watto,0x21)
	check(watto.command == 0x21,"Watto counter wait must finish")
	advance_to(watto,0x1d)
	check(watto.command == 0x1d and watto.original_position == Actor.WAYPOINTS[4],"Watto must return to waypoint4")
	h._shop_reaction(true)
	check(h._shop_player.command == 0x19,"Bought part must play the pilot's command19")
	check(watto.command == 0x23,"Bought part must trigger Watto's reply23")
	h.shop_sel = 0
	h.shop_detail = true
	h._watto(0.0)
	check(h._shop_voice_greeted,"Shop entry must play Watto's greeting line")
	var before_sel := h.shop_sel
	Input.action_press("ui_right")
	h._watto(0.0)
	Input.action_release("ui_right")
	check(h.shop_sel == before_sel + 1,"The buy dialog must allow changing the selected part")
	h.shop_detail = false
	var guest := h._shop_guest
	var offers := h._shop.size()
	h._leave_watto()
	check(h.state == Hangar.MAIN and h.room == Hangar.ROOM_SHOP,"Leaving the shop must keep its room")
	check(h._watto_model == watto and h._shop_guest == guest and h._shop.size() == offers,"Leaving the shop must keep its actors and offers")
	h.set_state(Hangar.JUNKYARD, Hangar.ROOM_JUNKYARD)
	# UpdateJunkyard 0x43acb3 speaks on menu events, not every few seconds.
	Sfx.set_process(false)
	for p in Sfx._players:
		p.stop()
	Sfx._ids.fill(-1)
	Sfx._cat_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	check(h._junkyard_voice_pending,"Entering the junkyard must arm one Watto line")
	h._watto(0.0)
	check(Sfx.voice_slot(2,0,0x35) in Sfx._ids,"First junkyard line must be the 0x35 greeting")
	Sfx._cat_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	for p in Sfx._players:
		p.stop()
	Sfx._ids.fill(-1)
	Sfx._cat_cool.fill(0.0)
	for i in 60:
		h._watto(1.0)
	var random_slots: Array[int] = []
	for id in [0x1f,0x25,0x2f,0x33,0x37]:
		random_slots.append(Sfx.voice_slot(2,0,id))
	check(not random_slots.any(func(slot): return slot in Sfx._ids),"Junkyard must not talk continuously on a timer")
	h._junkyard_voice_pending = true
	Sfx._cat_cool.fill(0.0)
	Sfx._recent_voice.fill(-1)
	h._watto(0.0)
	check(random_slots.any(func(slot): return slot in Sfx._ids),"A menu event must trigger one random junkyard line")
	for p in Sfx._players:
		p.stop()
	Sfx._ids.fill(-1)
	var scrap_count := h._junk.size()
	h._leave_watto()
	check(h.state == Hangar.MAIN and h.room == Hangar.ROOM_JUNKYARD and h._junk.size() == scrap_count,"Leaving the junkyard must keep the room and scrap")

	h.set_state(Hangar.TAUNT,Hangar.ROOM_CANTINA)
	check(not h._cantina_actors.visible,"Background guest slots must be hidden for taunt")
	check(h._taunt_actors.size() == 2,"Both taunt pilots must load")
	check(h._taunt_pods.size() == 2,"Both taunt display pods must load")
	for pod: Node3D in h._taunt_pods:
		check(pod.get_child_count() > 0 and is_equal_approx(pod.scale.x,70.0),
				"Taunt display pod is empty or not at AnimateDisplayPod scale 70")
	check(h._taunt_actors[0].original_position == Vector3(200,-300,-157),"Player taunt position differs from source")
	check(h._taunt_actors[1].original_position == Vector3(200,-500,-157),"Favourite taunt position differs from source")
	h.taunt_t = 4.0
	h._taunt(0.0)
	check(h._taunt_actors[1].command == 0x18 and h._taunt_actors[0].command == 0x14,"Favourite must speak first")
	h.taunt_t = 2.0
	h._taunt(0.0)
	check(h._taunt_actors[0].command == 0x18,"Player must answer with the taunt gesture")
	check(h._taunt_actors[1].command == 0x18,"Favourite must keep the taunt gesture")
	check(h.cam.position.is_equal_approx(h._orig(Hangar.TAUNT_EYE[1])),"Second taunt cut must use original eye")

	h.set_state(Hangar.INSPECT,Hangar.ROOM_HANGAR)
	check(h._inspect_droids.size() == 2,"Inspection must show the purchased pit droids")
	check(is_equal_approx(h._pod_holder.scale.x,70.0),"Inspection must use full-size display-pod scale 70")
	var pod_pos := h._inspect_pod_pos()
	check(h.inspect_view == Hangar.INSPECT_DEFAULT_VIEW
			and h.cam_at.is_equal_approx(h._pod_center()),
			"Inspection reset must frame the display pod from the reference side view")
	check(h._inspect_target(Hangar.INSPECT_DEFAULT_VIEW).is_equal_approx(h._orig(pod_pos)),"AimHoloCamera(0x14) target remains the display pod origin")
	var pod: OrigModel = h._pod_models[0]
	for part_id in [62,63,64]:
		if pod.part(part_id):
			check(is_equal_approx(pod.part(part_id).global_position.y,-157.0*Pod.UNIT),"Full-size shadow must stay at absolute floor height")
	h._inspect_camera(true,0x15)
	check(h._inspect_target(0x15).is_equal_approx(h._inspect_holo(pod.part(5).position)),"Cockpit camera must target the scaled local cockpit node")
	check(h._inspect_target(0x16).is_equal_approx(h._inspect_holo(pod.part(1).position)) and h._inspect_target(0x17).is_equal_approx(h._inspect_holo(pod.part(2).position)),"Engine cameras must target the scaled local engine nodes")
	var fresh := OrigModel.new()
	fresh.load_model(pod.model_id)
	check(pod.part(5).position.z < fresh.part(5).position.z - 1.0,"Workshop must use the full-size scene cockpit height")
	fresh.free()
	var cockpit_before := pod.part(5).position
	var engine_before := pod.part(1).position
	pod.display_bob(4.0)
	check(not pod.part(5).position.is_equal_approx(cockpit_before),"Display pod cockpit must hover like the original")
	check(not pod.part(1).position.is_equal_approx(engine_before),"Display pod engines must hover like the original")
	pod.display_bob(0.0)
	var low_eye: Vector3 = h._inspect_clamp(h._inspect_target(Hangar.INSPECT_DEFAULT_VIEW)+Vector3(0,-1000*Pod.UNIT,0),h._inspect_target(Hangar.INSPECT_DEFAULT_VIEW))
	check(low_eye.y >= h._orig(pod_pos+Vector3(0,0,-147)).y-0.01,"Inspection camera must not enter the display floor")
	check(h._pod_models.size() > 1 and h._pod_models[1].removed_seated_surfaces > 0,"Hangar cockpit must not include the seated pilot")
	var untouched := OrigModel.new()
	untouched.load_model(int(GameState.pods[0].alt))
	check(untouched.removed_seated_surfaces == 0,"Normal racing models must retain their seated pilot")
	untouched.free()
	var actor_start: Vector3 = h._inspect_actor.original_position
	h._inspect_startup = false
	h.mouse_extras = true                 # debug-only drag gesture under test
	var yaw_before: float = h._inspect_orbit.x
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	drag.relative = Vector2(80, -30)
	h._input(drag)
	h._inspect(0.5)
	h._inspect_actor._process(0.5)
	check(h._inspect_orbit.x != yaw_before,"Right mouse drag must orbit the inspection camera")
	check(h._inspect_actor.original_position.distance_to(h._inspect_walk_target) < actor_start.distance_to(h._inspect_walk_target),"Pilot must walk towards the vehicle")
	var radius_before: float = h._inspect_orbit.z
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	h._input(wheel)
	h._inspect(0.0)
	check(h._inspect_orbit.z < radius_before,"Mouse wheel must zoom the inspection camera")
	h.inspect_view = Hangar.INSPECT_DEFAULT_VIEW
	h._inspect_camera_mode = 0
	Input.action_press("ui_right")
	h._inspect(0.25)
	Input.action_release("ui_right")
	check(h.inspect_view == 0x15,"Right camera input must select the cockpit view")
	radius_before = h._inspect_orbit.z
	Input.action_press("throttle")
	h._inspect(0.25)
	Input.action_release("throttle")
	check(h._inspect_orbit.z < radius_before,"Right trigger or throttle key must zoom the inspection camera")
	h._inspect(10.0)
	advance_to(h._inspect_actor,0x11)
	check(h._inspect_actor.command == 0x11,"Pilot must stop walking and use an idle animation at the pod")
	h.set_state(Hangar.MAIN, Hangar.ROOM_HANGAR)
	check(h._pod_holder.visible and h._inspect_actor != null and h._inspect_droids.size() == 2,"Returning from inspection must keep the vehicle, pilot and droids")
	h.set_state(Hangar.DROIDS, Hangar.ROOM_HANGAR)
	h.insp_sel = 0
	h._upgrade_cam_sel = -1
	h._upgrade_camera(true)
	var upair: Array = h._upgrade_camera_pair(0)
	check(h.cam.position.is_equal_approx(h._orig(upair[0])) and h.cam_at.is_equal_approx(h._orig(upair[1])),"Upgrade camera must use the computed pod-node placement")
	var upairs := [h._upgrade_camera_pair(0),h._upgrade_camera_pair(1),h._upgrade_camera_pair(2),h._upgrade_camera_pair(3)]
	for i in upairs.size():
		for j in range(i + 1,upairs.size()):
			check(not (upairs[i][0] as Vector3).is_equal_approx((upairs[j][0] as Vector3)),"Upgrade camera placements must differ")
	h._upgrades(0.4)
	check(h._upgrade_parts.size() == 8,"Upgrade grid must show all seven installed part models plus the Pit Droid cell")
	var forward: Vector3 = -h.cam.global_basis.z.normalized()
	for e in h._upgrade_parts:
		check((e[1] as Node3D).visible and ((e[1] as Node3D).global_position-h.cam.global_position).dot(forward) > 1.0,"Upgrade part model must sit in front of the camera grid")
	h._held.erase(&"ui_cancel")
	Input.action_press("ui_cancel")
	h._upgrades(0.0)
	Input.action_release("ui_cancel")
	check(h.state == Hangar.MAIN and h.room == Hangar.ROOM_HANGAR and h._pod_holder.visible,"Returning from upgrades must keep the hangar")
	h._held.erase(&"ui_cancel")
	Input.action_press("ui_cancel")
	h._main(0.0)
	Input.action_release("ui_cancel")
	check(h.room == Hangar.ROOM_HANGAR and h._pending == [Hangar.COURSE, Hangar.ROOM_CANTINA],"Main menu cancel must return to course info in the Cantina")
	h._process(0.3)
	check(h.room == Hangar.ROOM_CANTINA and h.state == Hangar.COURSE,"Main menu cancel must enter course info in the Cantina")
	h._held.erase(&"ui_cancel")
	Input.action_press("ui_cancel")
	h._course(0.0)
	Input.action_release("ui_cancel")
	check(h.room == Hangar.ROOM_CANTINA and h.state == Hangar.PLANET,"Course info cancel must return to track selection")

	# Rendering the same planet or changing the selected planet reuses the cache.
	h._draw_holo(0,0.5,0.0)
	var first: Node3D = h._holo[0].node
	h._draw_holo(0,0.5,0.0)
	check(h._holo[0].node == first,"Repeated planet draw spawned a second model")
	h._draw_holo(1,0.5,0.0)
	check(not first.visible and h._holo[1].node.visible,"Planet change must hide the previous planet")
	h._init_holo()
	check(not first.visible,"Holo reinitialization must hide old model immediately")
	await get_tree().process_frame
	check(not is_instance_valid(first),"Holo reinitialization leaked the previous planet")
	h._draw_holo(0,0.5,0.0)
	check(h._holo[0].node != null,"Planet cache must rebuild after reset")

	h.res_unlocked = 1
	h.set_state(Hangar.UNLOCK_SHOW,Hangar.ROOM_HANGAR)
	check(h.cam.position.is_equal_approx(h._orig(Hangar.SHOW_EYE)),"Unlock camera must be derived from the original droid slot")
	check(h._unlock_droid.model_id == 109 and h._unlock_droid.command == 0x10,"Unlock must use the waving pit droid")
	h.show_t = 9.0
	h._unlock_show(0.0)
	check(h.show_moved and h._cam_to.origin.is_equal_approx(h._orig(Hangar.SHOW_EYE+Vector3(500,0,0))),"Unlock camera must pan500X after2s")

	check(Hangar._result_time({"out":true,"total":12.5}) == "DNF","Out results must show DNF")
	check(Hangar._result_time({"total":-1.0}) == "DNF","Missing finish time must show DNF")
	check(Hangar._result_time({"out":false,"total":61.0}) == Race.fmt_time(61.0),"Finished results must retain their time")
	var old_name := GameState.player_name
	var old_money := GameState.truguts
	var old_result := GameState.last_result
	GameState.player_name = ""
	GameState.last_result = {"ram_bonus":1500,"hardcore":false}
	check(GameState.award_race_bonus() == 0,"Non-hardcore race must not pay ram bonus")
	GameState.last_result = {"ram_bonus":1500,"hardcore":true}
	check(GameState.award_race_bonus() == 1200,"User ram bonus must respect the cap in hardcore")
	GameState.award_race_bonus()
	check(GameState.truguts == old_money+1200,"Reopening results must not pay the ram bonus twice")
	GameState.player_name = old_name
	GameState.truguts = old_money
	GameState.last_result = old_result
	check(Race.fmt_time(61.234) == "1:01.23","Results use hundredths like 0x450670")
	check(Race.fmt_time(5.239) == "05.24","Sub-minute results use ss.hh with rounding")
	GameState.pilot = saved_pilot
	GameState.pit_droids = saved_droids
	GameState.startup_movies_seen = saved_intro

	_test_voices()
	# Source planet table and the new opening sequence must reach their callback exactly once.
	check(Hangar.PLANET_MOVIES == ["PlanetTAT","PlanetA","PlanetB","PlanetC","PlanetD","PlanetE","PlanetF","PlanetJ"],"Planet movie pointer table changed")
	h._play_movie("Opening")
	check(h._movie_queue == ["Goldie","TextCrawl","IntroScene"],"Opening must include all three converted source movies")
	check(h._movie_player.is_playing() and h._movie_audio.playing,"Opening must start both video and audio playback")
	h._advance_movie()
	check(h._movie_index == 1,"Opening next action must advance one clip")
	check(h._movie_player.is_playing() and h._movie_audio.playing,"Opening crawl must start both video and audio")
	h._advance_movie()
	check(h._movie_index == 2 and h._movie_player.is_playing() and h._movie_audio.playing,"Full intro must start after the crawl")
	h._finish_movie_sequence()
	GameState.demo = PackedInt32Array()
	for clip: String in Hangar.PLANET_MOVIES:
		check(FileAccess.file_exists("res://data/videos/%s.ogv" % clip) and FileAccess.file_exists("res://data/videos/%s.mp3" % clip),"Planet movie or its audio is missing: " + clip)
	h._begin_race()
	check(h._movie_active and h.loaded_races == 0,"Race must wait for its planet movie")
	check(h._movie_player.is_playing() and h._movie_audio.playing,"Planet movie must play video and audio before the race")
	h._finish_movie_sequence()
	h._finish_movie_sequence()
	check(h.loaded_races == 1,"Planet movie completion/skip must start one race")
	h.queue_free()
	await get_tree().process_frame
	Sfx.set_process(false)
	for player in Sfx._players:
		player.stop()
		player.stream = null
	for player in Sfx._spatial_players:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.2).timeout
	print("PASS menu scenes, source actors, cameras, holo lifecycle, DNF/bonus, voices and movie callbacks" if not failed else "FAIL menu scene smoke")
	get_tree().quit(1 if failed else 0)


func _test_voices() -> void:
	var old_ring := Sfx._recent_voice.duplicate()
	var old_next := Sfx._recent_voice_next
	Sfx._recent_voice.fill(-1)
	Sfx._cat_cool.fill(0.0)
	var slot := Sfx.voice(2,0,1)
	check(slot >= 0 and is_equal_approx(Sfx._cat_cool[2],9.436),"Watto cooldown must use source duration+0.25")
	Sfx._cat_cool.fill(0.0)
	check(Sfx.voice(2,0,1) == -1,"Recent ring must suppress the previous line even after its category cooldown")
	for line in [2,3,4]:
		for p in Sfx._players:
			p.stop()
		Sfx._cat_cool.fill(0.0)
		check(Sfx.voice(2,0,line) >= 0,"A new Watto line must remain available")
	for p in Sfx._players:
		p.stop()
	Sfx._cat_cool.fill(0.0)
	check(Sfx.voice(2,0,1) == slot,"Recent ring must evict its oldest entry after three new lines")
	var enabled: bool = Controls.audio.voices
	Controls.audio.voices = false
	Sfx.racing = true
	Sfx._spk_cool.fill(0.0)
	check(Sfx.voice(0,0,2) == -1,"Disabled race voices must not play a positional or nonpositional line")
	Controls.audio.voices = enabled
	Sfx.racing = false
	Sfx._recent_voice = old_ring
	Sfx._recent_voice_next = old_next
