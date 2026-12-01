extends Node3D
const Actor := preload("res://scripts/elmo_actor.gd")
var failed := false
func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)

func _ready() -> void:
	if OS.get_cmdline_user_args().has("--shot"):
		get_window().size = Vector2i(1280,720)
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	GameState.pit_droids = 4
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h.pc.clear()
	h._shot_frames = -1
	if OS.get_cmdline_user_args().has("--shot"):
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(1280,720)
	h.set_state(Hangar.MAIN,Hangar.ROOM_CANTINA)
	var homes: Array[Vector3] = [h._cantina_guides[0].original_position,h._cantina_guides[1].original_position]
	h.set_state(Hangar.VEHICLE_INTRO,Hangar.ROOM_CANTINA)
	h._finish_vehicle_intro()
	for i in 2:
		check(h._cantina_guides[i].original_position.is_equal_approx(homes[i]),"Intro reset stacked observers at the same waypoint")
	for material in h._holo_projector._materials.size():
		var opacity = h._holo_projector._materials[material].get_shader_parameter("opacity")
		if material in [5,10,11]:
			check(opacity != null and float(opacity) <= 0.2,"Hologram field was not made transparent")
		else:
			check(opacity == null or is_equal_approx(float(opacity),1.0),"Physical projector was made transparent")
	for pilot in [0,8,14,18]:
		h._load_pod(pilot)
		for rotation in [0.0,600.0,1100.0,1600.0]:
			h.veh_rot = rotation
			h._spin_pod(0.0,1.0)
			var origin := h._pod_holder.position-h._pod_holder.basis*h._pod_centre
			check(origin.distance_to(h._orig(Hangar.POD_POS)) < 0.001,"Pod lost its original central origin")
			check(h._puppet.position.is_equal_approx(h._holo_pilot_anchor()),"Selected pilot left its fixed display position")
	h._load_pod(0)
	h.veh_shown = h.veh_sel
	h.veh_trans = 1.0
	h.cam_index(Hangar.POD_CAM,true)
	h.veh_rot = 360.0
	h._vehicle(0.0)
	await capture(h,"holo-feedback")
	h.set_state(Hangar.INSPECT,Hangar.ROOM_HANGAR)
	h._inspect(0.0)
	check(h._inspect_droids.size() == 4,"All four purchased workshop droids must be present")
	for droid: Actor in h._inspect_droids:
		var contact: Vector3 = droid.get_meta("weld_contact")
		var role := int(droid.get_meta("workshop_role"))
		if role == 0:
			check(droid.command == 0x0e and is_equal_approx(droid.original_position.z,contact.z-90.0),"Role 0 must use its own animation and height")
		else:
			check(droid.command == 8 and is_equal_approx(droid.original_position.z,contact.z-20.0),"Droid weld pose was anchored to the floor instead of the engine surface")
			check(absf(droid.original_position.x-contact.x) >= 29.9,"Droid was placed inside the engine")
		var first_frame := 218.0 if role == 0 else 770.0
		check(is_equal_approx(float(droid._anims[0].state.lo),first_frame*0.0666),"Droid role uses the wrong animation")
	var weld_index := -1
	for i in h._inspect_droids.size():
		if int(h._inspect_droids[i].get_meta("workshop_role")) != 0:
			weld_index = i
			break
	check(weld_index >= 0,"At least one original welding role must be present")
	if weld_index >= 0:
		var spark: OrigModel = h._inspect_sparks[weld_index]
		check(spark != null and spark.visible,"Model49 sparks must be visible during the welding clip")
		if spark:
			var prim: Vector4 = spark._materials[0].get_shader_parameter("prim")
			check(prim.z > prim.x + 0.1 and prim.x > 0.7,"Model49 sparks must get the blue material colour")
		check(h._inspect_effect70[weld_index].visible and h._inspect_effect321[weld_index].visible,
				"Models70 and321 must follow the active workshop droid")
	h._inspect(0.0)
	var engine: AABB = h._inspect_droids[0].get_meta("engine_bounds")
	h.cam_look(h._orig(engine.get_center()+Vector3(350,-450,300)),h._orig(engine.get_center()),true)
	await capture(h,"workshop-feedback")
	h.inspect_view = Hangar.INSPECT_DEFAULT_VIEW
	h._inspect_camera_mode = 0
	h._inspect_startup = false
	Input.action_press("ui_right")
	h._inspect(0.0)
	Input.action_release("ui_right")
	check(h.inspect_view == 0x15,"Right camera input must select the cockpit view")
	h._inspect(0.5)
	Input.action_press("ui_left")
	h._inspect(0.0)
	Input.action_release("ui_left")
	check(h.inspect_view == Hangar.INSPECT_DEFAULT_VIEW,"Left camera input must return to the default view")
	h.set_state(Hangar.WATTO,Hangar.ROOM_SHOP)
	h._shop_player._process(20.0)
	check(not h._shop_player.walking and absf(h._shop_player.original_position.y) <= 10.0,"Shop pilot did not stop at the counter")
	var furthest := -INF
	for mesh: MeshInstance3D in h._shop_player.find_children("*","MeshInstance3D",true,false):
		var box := mesh.get_aabb()
		for corner in 8:
			var point := box.position+box.size*Vector3(corner&1,(corner>>1)&1,(corner>>2)&1)
			furthest = maxf(furthest,(OrigModel.AXES.inverse()*(mesh.global_transform*point)/Pod.UNIT).y)
	check(furthest < 30.0,"Shop pilot's actual mesh intersects the front of the counter")
	h._update_camera(5.0)
	h._watto(0.0)
	await capture(h,"counter-feedback")
	h.free()
	for player: AudioStreamPlayer in Sfx._players:
		player.stop()
	await get_tree().create_timer(0.2).timeout
	print("FAIL menu feedback" if failed else "PASS fixed pilot position, central pod, observer homes, field opacity, droid weld overlay, stick views and counter clearance")
	get_tree().quit(1 if failed else 0)

func capture(h: Hangar, label: String) -> void:
	if not OS.get_cmdline_user_args().has("--shot"):
		return
	h.set_process(true)
	await get_tree().create_timer(0.1).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://../artifacts/effects/"+label+".png"))
	h.set_process(false)
