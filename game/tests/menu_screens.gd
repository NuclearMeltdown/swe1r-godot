extends Node
## Captures one image per front-end screen for comparison with ref/original/*.webp.
## Run windowed:  Godot --path game res://tests/menu_screens.tscn -- --shot

const SCREENS := [
	["cantina-menu", Hangar.MAIN, Hangar.ROOM_CANTINA],
	["buy-parts", Hangar.WATTO, Hangar.ROOM_SHOP],
	["junkyard", Hangar.WATTO, Hangar.ROOM_JUNKYARD],
	["pit-droids", Hangar.DROIDS, Hangar.ROOM_HANGAR],
	["vehicle-select", Hangar.VEHICLE, Hangar.ROOM_CANTINA],
	["planet-select", Hangar.PLANET, Hangar.ROOM_CANTINA],
	["course-info", Hangar.COURSE, Hangar.ROOM_CANTINA],
	["inspect-engine", Hangar.INSPECT, Hangar.ROOM_HANGAR],
	["inspect-default", Hangar.INSPECT, Hangar.ROOM_HANGAR],
	["droid-dialog", Hangar.WATTO, Hangar.ROOM_SHOP],
	["taunt", Hangar.TAUNT, Hangar.ROOM_CANTINA],
]


func _ready() -> void:
	GameState.startup_movies_seen = true
	GameState.pilot = 0
	GameState.pit_droids = 4
	GameState.generate_junkyard()
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.pc.clear()
	h._shot_frames = -1
	if not OS.get_cmdline_user_args().has("--shot"):
		print("SKIP menu screens: pass --shot")
		h.queue_free()
		get_tree().quit()
		return
	get_window().size = Vector2i(1280,720)
	h.set_process(true)
	for entry: Array in SCREENS:
		h.active_menu = 1 if entry[0] == "droid-dialog" else 0
		if int(entry[1]) == Hangar.INSPECT:
			h.veh_shown = -1          # force a fresh pod load in this direct-state harness
		h.set_state(int(entry[1]), int(entry[2]))
		if entry[0] == "inspect-default":
			h.inspect_view = Hangar.INSPECT_DEFAULT_VIEW
			h._inspect_reset(true)
		if entry[0] == "buy-parts":
			if h._shop_player:
				h._shop_player._process(15.0)
			if h._watto_model:
				h._watto_model._process(15.0)
		if entry[1] == Hangar.PLANET:
			h.trk_trans = 1.0
			h.trk_target = h.trk_sel
			h._holo_p = int(GameState.hangar.tracks[GameState.track].planet)
			h._holo_s = 0.5
		await get_tree().create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://../artifacts/effects/screen-%s.png" % entry[0])
		get_viewport().get_texture().get_image().save_png(path)
		print("screen %s -> %s" % [entry[0], path])
	h.set_process(false)
	h.queue_free()
	await get_tree().process_frame
	get_tree().quit()
