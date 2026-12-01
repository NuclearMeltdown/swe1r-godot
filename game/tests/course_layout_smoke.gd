extends Node
## GPU check for U06: HARDCORE is an own option below the original prize table; its
## label and ON/OFF value must not intersect any prize row.

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)


func text_rect(e: Array) -> Rect2:
	var s: String = e[3]
	var slot := 0
	if s.length() >= 3 and s[0] == "~" and (s[1] == "f" or s[1] == "F"):
		slot = s.unicode_at(2) - 0x30
	var fi: int = Ui320._fonts.slots[clampi(slot, 0, Ui320._fonts.slots.size() - 1)]
	var font: Dictionary = Ui320._fonts.fonts[fi]
	return Rect2(e[0], e[1], Ui320.string_width(s, font), font.line)


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Course layout regression requires an actual rendering display")
		get_tree().quit(1)
		return
	GameState.tournament = true
	GameState.hardcore = true
	GameState.mirror = true
	GameState.unlock_flags |= 0x20
	GameState.startup_movies_seen = true
	GameState.track = 17
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 480)
	viewport.transparent_bg = true
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var h := Hangar.new()
	viewport.add_child(h)
	await get_tree().process_frame
	h.set_process(false)
	h.set_state(Hangar.COURSE, Hangar.ROOM_CANTINA)
	h.pc.clear()
	h.trk_trans = 1.0
	h.ui._queue.clear()
	h._course(0.0)
	var hard_label: Array = []
	var hard_value: Array = []
	var prizes: Array = []
	for e: Array in h.ui._queue:
		var s: String = e[3]
		if s.contains("HARDCORE"):
			hard_label = e
		elif (s.contains("ON") or s.contains("OFF") or s.contains("AN") or s.contains("AUS")) \
				and not s.contains("HARDCORE") and not s.contains("BACK"):
			hard_value = e
		elif (e[0] == 45.0 or e[0] == 105.0) and e[1] >= 160.0:
			prizes.append(e)
	check(not hard_label.is_empty(), "HARDCORE row missing")
	check(not hard_value.is_empty(), "HARDCORE value missing")
	check(prizes.size() >= 2, "prize rows missing")
	if not hard_label.is_empty() and not hard_value.is_empty():
		var lr := text_rect(hard_label)
		var vr := text_rect(hard_value)
		for e: Array in prizes:
			var pr := text_rect(e)
			check(not lr.intersects(pr), "HARDCORE label overlaps prize row %s" % e[3])
			check(not vr.intersects(pr), "HARDCORE value overlaps prize row %s" % e[3])
		for e: Array in prizes:
			check(hard_label[1] > e[1], "HARDCORE must stay below the prize table")
	h.set_process(true)
	h.ui.queue_redraw()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var shot := viewport.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://").path_join("../artifacts/course-layout-u06.png")
	shot.save_png(path)
	print("Course screenshot: %s" % path)
	if failures == 0:
		print("PASS course menu: HARDCORE below the prize table without overlap")
	else:
		print("FAIL course menu: %d problem(s)" % failures)
	get_tree().quit(1 if failures else 0)
