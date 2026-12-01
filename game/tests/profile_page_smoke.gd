extends Node
## Profile page 10038 / SelectProfileMenu 0x401340: focus, create field and empty selection.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	GameState.startup_movies_seen = true
	var saved_name := GameState.player_name
	var h := Hangar.new()
	add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h._shot_frames = -1
	h.profile_auto_select = false
	h.pc.clear()
	h.pc.push_page(Hangar.PAGE_PROFILE)

	GameState.player_name = ""
	h._profile_page(true)
	check(h.pc.focus == 2, "Profile page must enter with the standard OK button focused")
	check(int(h.pc.node(10033).size[1]) == 42 and h.pc.entry_max == 24, "Profile name field must keep its source size and 24 characters")
	check(not h.pc.visible_id(10033), "The profile name field must start hidden")
	check(h.pc.visible_id(10042), "The current-player label must start visible")
	check(h.pc.texts.get(10042, "") == Ui320.t("M345"), "No loaded profile must show Current Player: -none-")
	check(int(h.pc.lists[10034].sel) == -1, "No loaded profile must leave the player list unselected")
	check(h.pc.list_selected(10034) == "", "An unselected profile list must not return a row")

	h._profile_event(10039, "press")
	check(h.pc.entry_on and h.pc.visible_id(10033), "CREATE RACER must show the name field")
	check(not h.pc.visible_id(10042), "CREATE RACER must hide the current-player label")
	check(h.pc.focus == 10033, "CREATE RACER must focus the name field")

	h.pc.entry = "CG4K"
	h._profile_event(10033, "cancel")
	check(not h.pc.visible_id(10033) and h.pc.visible_id(10042), "Esc must close the create field only")
	check(h.pc.focus == 10039, "Esc must return the focus to CREATE RACER")
	check(h.pc.page() == Hangar.PAGE_PROFILE, "Esc in the name field must not leave the profile page")

	# The text-entry proc consumes Esc; the generic page-back handler must not fire.
	h._profile_event(10039, "press")
	var events: Array = []
	var collect := func(page: int, id: int, kind: String) -> void: events.append([page, id, kind])
	h.pc.ui_event.connect(collect)
	Input.action_press("ui_cancel")
	h.pc._keys()
	Input.action_release("ui_cancel")
	h.pc.ui_event.disconnect(collect)
	check(events.has([Hangar.PAGE_PROFILE, 10033, "cancel"]), "Text-entry Esc must reach the profile page")
	check(h.pc.page() == Hangar.PAGE_PROFILE, "Text-entry Esc must not trigger BACK")

	# Without a loaded profile, REMOVE RACER only shows M4; it must not open a confirm dialog.
	h.pc.dialog.clear()
	h._profile_event(10040, "press")
	check(h.pc.dialog.is_empty(), "REMOVE RACER without a loaded profile must not ask for confirmation")

	# A list with no selection can scroll and then select its first row on demand.
	h.pc.set_list(99999, PackedStringArray(["one", "two", "three"]), -1)
	check(h.pc.list_selected(99999) == "", "A -1 list selection must stay empty")
	h.pc.lists[99999].sel = 0
	check(h.pc.list_selected(99999) == "one", "Selecting the first row must work after an empty selection")

	if OS.get_cmdline_user_args().has("--shot"):
		var shot_names := GameState.profile_names()
		if shot_names.size() == 1:
			GameState.player_name = ""
			h.profile_auto_select = true
			h._profile_page(true)             # capture the real single-profile roster
		else:
			h.pc.set_list(10034, PackedStringArray(["CG4K", "Pilot Two"]), 0)
			h.pc.texts[10042] = Ui320.t("M2") % "CG4K"
			h.pc.focus = 2
		h.pc._msg = ""
		h.pc._msg_t = 0.0
		h.pc.queue_redraw()
		h.set_process(true)
		await get_tree().create_timer(0.1).timeout
		for frame in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://../artifacts/effects/profile-page.png")
		get_viewport().get_texture().get_image().save_png(path)
		print("Profile page screenshot: %s" % path)

	# Exercise the real roster as well: with exactly one existing profile and no current
	# name, page entry selects/loads it and the already-focused OK button accepts it.
	var names := GameState.profile_names()
	if names.size() == 1:
		GameState.player_name = ""
		h.profile_auto_select = true
		h._profile_page(true)
		check(int(h.pc.lists[10034].sel) == 0, "The only existing profile must be selected")
		check(GameState.player_name == names[0], "The only existing profile must be loaded")
		check(h.pc.focus == 2, "OK must remain focused after automatic profile selection")
		h._profile_event(2, "press")         # same callback as Enter on the focused OK button
		check(h.state == Hangar.VEHICLE_INTRO or (h._pending.size() == 2 \
				and h._pending[0] == Hangar.VEHICLE_INTRO and h._pending[1] == Hangar.ROOM_CANTINA),
				"Enter must continue with the automatically selected profile")
	else:
		print("Single-profile runtime check skipped: roster contains %d profiles" % names.size())

	GameState.player_name = saved_name
	h.queue_free()
	await get_tree().process_frame
	print("FAIL profile page" if failed else "PASS profile page focus, empty selection, auto-selection and create-field behaviour")
	get_tree().quit(1 if failed else 0)
