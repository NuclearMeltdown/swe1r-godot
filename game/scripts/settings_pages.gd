class_name SettingsPages
extends Node
## The settings window pages (PC menu 21 and its sub-pages) on our own settings in the Controls
## autoload: fullscreen, render resolution, V-Sync and FPS limit on the original video page, its
## audio page plus a master volume slider, controller buttons and axes on the joystick page, keys on the keyboard page. Mouse, force
## feedback and load/save are left out. OK saves, Cancel and Esc revert, Default resets the page,
## Restore goes back to the values on entering.

const P_MENU := 21
const P_VIDEO := 22
const P_AUDIO := 23
const P_PAD := 24
const P_KEYS := 26
const P_LANGUAGE := 90040
const LANGUAGE_ROW := 90041
const SUBPAGES := {29: P_VIDEO, 30: P_AUDIO, 31: P_PAD, 32: P_KEYS,34:P_LANGUAGE}

# keyboard page value cells: id -> [action, slot]; slot -1 = the action's only key
const KEY_CELLS := {40: ["camera", -1], 44: ["brake", -1], 46: ["throttle", -1], 48: ["boost", -1],
		50: ["slide", -1], 58: ["repair", -1], 65: ["nose_up", 0], 66: ["nose_up", 1],
		71: ["steer_left", 0], 72: ["steer_left", 1], 74: ["steer_right", 0], 75: ["steer_right", 1],
		68: ["nose_down", 0], 69: ["nose_down", 1], 42: ["look_back", -1], 52: ["roll_left", -1],
		54: ["roll_right", -1], 56: ["taunt", -1], 90021: ["hud_mode", -1]}
const KEY_NONE: Array[int] = []
# joystick page: button rows id -> action; axis rows id -> [action, opposite action or ""]
const PAD_ROWS := {39: "camera", 43: "brake", 45: "throttle", 47: "boost", 49: "slide", 57: "repair",
		41: "look_back", 51: "roll_left", 53: "roll_right", 55: "taunt", 90020: "hud_mode"}
const AXIS_ROWS := {62: ["steer_right", "steer_left"], 59: ["brake", ""],
		63: ["nose_down", "nose_up"], 61: ["throttle", ""]}
const PAD_NONE := [60]
const FIXED_KEYS := [KEY_ESCAPE, KEY_BACKSPACE, KEY_F12]   # cancel, respawn, screenshot
# video page rows (the original's three boxes plus a copy below them)
const V_FULL := 98
const V_RES := 10044
const V_FPS := 10043
const V_VSYNC := 90001
const V_LENS := 90002
const V_ASPECT := 90004
const V_QUALITY := 90005
const V_HD_MODELS := 90006
const V_HD_UI := 90007
# audio page: sliders and boxes -> Controls.audio key (hi-res 10052 stays hidden)
const A_SLIDERS := {10046: "sfx", 10047: "music", 10048: "gain", 90002: "master"}
const A_MASTER_LABEL := 90003   # a copy of the effects slider and its label beside the sound-system box
const A_TOGGLES := {10049: "on", 10054: "voices", 10050: "spatial", 10051: "doppler"}
const A_MUSIC := 10055          # the race music box, a three-way row here: off, original, duel

var pc: PcUi
var _snap := {}
var _cap := -1   # value cell or row waiting for an input


func _init(ui: PcUi) -> void:
	pc = ui
	pc.opened.connect(_opened)
	Controls.language_changed.connect(_language_changed)
	# Reuse the native page's header, selector and OK/Cancel/Default/Restore widgets.
	if PcUi.find_page(P_LANGUAGE).is_empty():
		var language_page := PcUi.find_page(P_VIDEO).duplicate(true)
		language_page.id = P_LANGUAGE
		language_page.children = language_page.children.filter(func(n: Dictionary) -> bool:
			return int(n.id) in [2,4,37,38] or (int(n.id) == 1 and int(n["class"]) == 11))
		var row: Dictionary = PcUi.find_page(P_VIDEO).children.filter(func(n: Dictionary) -> bool: return int(n.id) == V_FPS)[0].duplicate(true)
		row.id = LANGUAGE_ROW
		language_page.children.append(row)
		PcUi._root.children.append(language_page)


func _language_changed(_value: String) -> void:
	_refresh(pc.page())


func _opened(page: int) -> void:
	_cap = -1
	if SUBPAGES.values().has(page) and _snap.is_empty():
		_snap = Controls.snapshot()
	match page:
		P_MENU:
			pc.off_ids.merge({33: true,35: true})
			pc.on_ids[34] = true
			pc.texts[34] = Ui320.own("LANGUAGE","SPRACHE")
			pc.texts[32] = pc.element_text(pc.node(33))
		P_LANGUAGE:
			pc.spin_ids[LANGUAGE_ROW] = true
			pc.dropdown_ids[LANGUAGE_ROW] = true
			pc.box_off[LANGUAGE_ROW] = true
		P_VIDEO:
			pc.off_ids[103] = true
			pc.off_match.append([1, 1, 361])   # the model detail heading
			pc.clone(10043, V_VSYNC, 30)
			pc.clone(V_VSYNC, V_LENS, 30)
			pc.clone(V_LENS, V_ASPECT, 30)
			pc.clone(V_ASPECT, V_QUALITY, 30)
			var hd_y := -60
			if OrigModel.has_hd_models():
				pc.clone(10043, V_HD_MODELS, hd_y, 300)
				hd_y += 30
			if Ui320.has_hd_ui():
				pc.clone(10043, V_HD_UI, hd_y, 300)
				hd_y += 30
			for id: int in [V_RES, V_FPS, V_ASPECT, V_QUALITY]:
				pc.spin_ids[id] = true
				pc.box_off[id] = true
				pc.dropdown_ids[id] = true
		P_AUDIO:
			pc.off_ids[88] = true
			pc.clone(10046, 90002, -96)
			pc.clone(10000, A_MASTER_LABEL, -96)
			pc.texts[A_MASTER_LABEL] = Ui320.own("MASTER VOLUME","GESAMTLAUTSTÄRKE")
			pc.on_ids.merge({10000: true, 10001: true, 10002: true, A_MASTER_LABEL: true})
			pc.spin_ids[A_MUSIC] = true
			pc.dropdown_ids[A_MUSIC] = true
			pc.box_off[A_MUSIC] = true
			pc.on_ids[A_MUSIC] = true
			for id: int in A_SLIDERS.keys() + A_TOGGLES.keys():
				pc.on_ids[id] = true
		P_PAD:
			pc.clone(55, 90020, 36)
			pc.texts[90020] = Ui320.own("~sHUD Mode","~sAnzeigemodus")
			pc.off_ids.merge({84: true, 85: true, 86: true, 88: true, 77: true, 78: true})
			pc.off_match.append_array([[1, 1, 365], [1, 1, 351], [1, 7, 270]])
			pc.drop_focus([200009, 200010] + PAD_NONE)
			_layout_binding_tables(page)
			for id: int in AXIS_ROWS:
				if AXIS_ROWS[id][1] != "":
					pc.spin_ids[id] = true
		P_KEYS:
			pc.clone(55, 90020, 36)
			pc.clone(56, 90021, 36)
			pc.texts[90020] = Ui320.own("~sHUD Mode","~sAnzeigemodus")
			pc.off_ids[76] = true
			pc.add_focus(KEY_CELLS.keys())
			_layout_binding_tables(page)
	_refresh(page)


func _layout_binding_tables(page: int) -> void:
	# The extra HUD row needs a real row of panel space. Move the axis panel and its contents
	# with it instead of putting text over the lower frame cap.
	for n: Dictionary in pc.page_node.get("children", []):
		var cls := int(n["class"]) & 0x7fffffff
		if cls in [5, 8] and int(n.rect[1]) == 15:
			n.rect[3] += 18
			n.sprites = PcUi._panel_sprites(int(n.rect[0]), int(n.rect[1]), int(n.rect[2]), int(n.rect[3]))
		elif cls in [5, 8] and int(n.rect[1]) in [249, 252]:
			_move_node(n, 18)
		elif page == P_KEYS and cls == 3 and int(n.rect[1]) >= 278 and int(n.rect[1]) < 367:
			_move_node(n, 18)
		elif page == P_PAD and cls == 1 and n.get("text", "") == "M270":
			_move_node(n, 18)


func _move_node(n: Dictionary, dy: int) -> void:
	n.rect[1] += dy
	n.rect[3] += dy
	for sprite: Dictionary in n.get("sprites", []):
		sprite.rect[1] += dy
		sprite.rect[3] += dy
	for child: Dictionary in n.get("children", []):
		_move_node(child, dy)


func event(page: int, id: int, kind: String) -> void:
	if page == P_MENU:
		if kind == "press" and SUBPAGES.has(id):
			_snap = Controls.snapshot()
			pc.push_page(SUBPAGES[id])
		elif kind == "press" and PcUi._flags(pc.node(id)) & PcUi.F_BACK:
			pc.pop_page()
		return
	if kind == "press":
		match id:
			2:
				Controls.save()
				pc.pop_page()
				return
			4:
				Controls.restore(_snap)
				pc.pop_page()
				return
			37:
				_defaults(page)
			38:
				Controls.restore(_snap)
	_edit(page, id, kind)
	_refresh(page)


func _defaults(page: int) -> void:
	match page:
		P_VIDEO:
			Controls.resolution = Vector2i.ZERO
			Controls.fullscreen = false
			Controls.vsync = true
			Controls.fps_cap = 60
			Controls.lensflare = true
			Controls.aspect_mode = 0
			Controls.graphics_quality = 1
			Controls.hd_models = true
			Controls.hd_ui = true
			Controls.apply_video()
			Controls.apply_hd()
		P_LANGUAGE:
			Controls.set_language("en")
		P_AUDIO:
			Controls.audio = Controls.DEFAULT_AUDIO.duplicate()
			Controls.apply_audio()
		P_PAD, P_KEYS:
			Controls.default_bindings(page == P_PAD)


func _edit(page: int, id: int, kind: String) -> void:
	var d := -1 if kind == "left" else 1
	match page:
		P_LANGUAGE:
			if id != LANGUAGE_ROW:
				return
			var languages := Ui320.available_languages()
			var index := languages.find(Controls.language)
			if kind == "press":
				pc.open_popup(id,PackedStringArray(Array(languages).map(func(code: String) -> String: return Controls.LANGUAGE_LABELS[code])),index)
				return
			Controls.set_language(languages[pc.popup.sel if kind == "pick" else posmod(index+d,languages.size())])
		P_VIDEO:
			var l := Controls.resolutions()
			match id:
				V_FULL:
					if kind != "press":
						return
					Controls.fullscreen = pc.checked[id]
				V_VSYNC:
					if kind != "press":
						return
					Controls.vsync = pc.checked[id]
				V_LENS:
					if kind != "press":
						return
					Controls.lensflare = pc.checked[id]
				V_HD_MODELS:
					if kind != "press":
						return
					Controls.hd_models = pc.checked[id]
					Controls.apply_hd()
					return
				V_HD_UI:
					if kind != "press":
						return
					Controls.hd_ui = pc.checked[id]
					Controls.apply_hd()
					return
				V_RES:
					if kind == "press":
						pc.open_popup(id, PackedStringArray(l.map(_res_name)), maxi(l.find(Controls.resolution), 0))
						return
					var i := l.find(Controls.resolution)
					Controls.resolution = l[pc.popup.sel if kind == "pick" else posmod(i + d, l.size())]
				V_FPS:
					var f := Controls.FPS_CAPS
					if kind == "press":
						pc.open_popup(id, PackedStringArray(f.map(func(value: int) -> String: return str(value) if value else Ui320.own("OFF","AUS"))), maxi(f.find(Controls.fps_cap), 0))
						return
					Controls.fps_cap = f[pc.popup.sel if kind == "pick" else posmod(f.find(Controls.fps_cap) + d, f.size())]
				V_ASPECT:
					if kind == "press":
						pc.open_popup(id, PackedStringArray(Controls.ASPECT_MODES), Controls.aspect_mode)
						return
					Controls.aspect_mode = pc.popup.sel if kind == "pick" else posmod(Controls.aspect_mode + d, Controls.ASPECT_MODES.size())
				V_QUALITY:
					if kind == "press":
						pc.open_popup(id,_quality_names(),Controls.graphics_quality)
						return
					Controls.graphics_quality = pc.popup.sel if kind == "pick" else posmod(Controls.graphics_quality + d, Controls.QUALITY_MODES.size())
				_:
					return
			Controls.apply_video()
		P_AUDIO:
			if kind == "change" and A_SLIDERS.has(id):
				Controls.audio[A_SLIDERS[id]] = pc.sliders[id]
			elif id == A_MUSIC:
				if kind == "press":
					pc.open_popup(id,_music_names(),Controls.audio.race_music)
					return
				Controls.audio.race_music = pc.popup.sel if kind == "pick" else posmod(Controls.audio.race_music + d, 3)
			elif kind == "press" and A_TOGGLES.has(id):
				Controls.audio[A_TOGGLES[id]] = pc.checked[id]
			else:
				return
			Controls.apply_audio()
		P_PAD:
			if kind == "press" and (PAD_ROWS.has(id) or AXIS_ROWS.has(id)):
				_capture(id)
			elif kind != "press" and AXIS_ROWS.has(id):   # flips a stick axis
				var row: Array = AXIS_ROWS[id]
				var b := Controls.bindings(row[0], Controls.AXIS)
				if not b.is_empty():
					_set_axis(row, b[0].axis, -b[0].axis_value)
		P_KEYS:
			if kind == "press" and KEY_CELLS.has(id):
				_capture(id)


func _capture(id: int) -> void:
	_cap = id
	pc.input_off = true


func _end_capture() -> void:
	_cap = -1
	_refresh(pc.page())
	# the key that ended the capture is still "just pressed" for the menu this frame
	get_tree().create_timer(0.15).timeout.connect(func() -> void: pc.input_off = false)


func _set_axis(row: Array, axis: int, value: float) -> void:
	Controls.set_binding(row[0], Controls.AXIS, -1, Controls.pad_axis(axis, value))
	if row[1] != "":
		Controls.set_binding(row[1], Controls.AXIS, -1, Controls.pad_axis(axis, -value))


func _input(e: InputEvent) -> void:
	if _cap < 0 or e.is_echo() or not e.is_pressed():
		return
	var page := pc.page()
	if e is InputEventKey:
		get_viewport().set_input_as_handled()
		var code: int = e.physical_keycode if e.physical_keycode else e.keycode
		if code == KEY_ESCAPE:
			_end_capture()
		elif page == P_KEYS:
			var cell: Array = KEY_CELLS[_cap]
			if code == KEY_DELETE:
				Controls.set_binding(cell[0], Controls.KEY, maxi(cell[1], 0), null)
			elif code in FIXED_KEYS:
				return
			else:
				Controls.set_binding(cell[0], Controls.KEY, cell[1], Controls.key(code))
			_end_capture()
	elif page != P_PAD:
		return
	elif e is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		if e.button_index == JOY_BUTTON_START:
			_end_capture()
		elif PAD_ROWS.has(_cap) and e.button_index != JOY_BUTTON_BACK:
			Controls.set_binding(PAD_ROWS[_cap], Controls.BUTTON, -1, Controls.pad_button(e.button_index))
			_end_capture()
	elif e is InputEventJoypadMotion and absf(e.axis_value) > 0.6 and AXIS_ROWS.has(_cap):
		get_viewport().set_input_as_handled()
		var row: Array = AXIS_ROWS[_cap]
		var value: float = e.axis_value
		if row[1] != "":   # a stick keeps the row's direction; left/right flips it
			var b := Controls.bindings(row[0], Controls.AXIS)
			value = b[0].axis_value if not b.is_empty() else 1.0
		_set_axis(row, e.axis, value)
		_end_capture()


func _refresh(page: int) -> void:
	match page:
		P_LANGUAGE:
			pc.texts[1] = Ui320.own("LANGUAGE","SPRACHE")
			pc.texts[LANGUAGE_ROW] = Ui320.own("LANGUAGE  ","SPRACHE  ")+str(Controls.LANGUAGE_LABELS[Controls.language])
		P_VIDEO:
			pc.texts[V_FULL] = Ui320.own("FULLSCREEN","VOLLBILD")
			pc.texts[V_RES] = Ui320.own("RESOLUTION  ","AUFLÖSUNG  ")+_res_name(Controls.resolution)
			pc.texts[V_FPS] = "FPS LIMIT  " + (str(Controls.fps_cap) if Controls.fps_cap else Ui320.own("OFF","AUS"))
			pc.texts[V_VSYNC] = "V-SYNC"
			pc.texts[V_LENS] = Ui320.own("LENS FLARE","LINSENREFLEXE")
			pc.texts[V_ASPECT] = Ui320.own("ASPECT RATIO  ","SEITENVERHÄLTNIS  ")+Controls.ASPECT_MODES[Controls.aspect_mode]
			pc.texts[V_QUALITY] = Ui320.own("QUALITY  ","QUALITÄT  ")+_quality_names()[Controls.graphics_quality]
			pc.checked[V_FULL] = Controls.fullscreen
			pc.checked[V_VSYNC] = Controls.vsync
			pc.checked[V_LENS] = Controls.lensflare
			if OrigModel.has_hd_models():
				pc.texts[V_HD_MODELS] = Ui320.own("HD POD MODELS","HD-POD-MODELLE")
				pc.checked[V_HD_MODELS] = Controls.hd_models
			if Ui320.has_hd_ui():
				pc.texts[V_HD_UI] = Ui320.own("HD INTERFACE","HD-OBERFLÄCHE")
				pc.checked[V_HD_UI] = Controls.hd_ui
		P_AUDIO:
			for id: int in A_SLIDERS:
				pc.sliders[id] = Controls.audio[A_SLIDERS[id]]
			pc.texts[A_MASTER_LABEL] = Ui320.own("MASTER VOLUME","GESAMTLAUTSTÄRKE")
			pc.texts[A_MUSIC] = Ui320.own("RACE MUSIC  ","RENNMUSIK  ")+_music_names()[clampi(Controls.audio.race_music,0,2)]
			for id: int in A_TOGGLES:
				pc.checked[id] = Controls.audio[A_TOGGLES[id]]
		P_PAD:
			pc.texts[90020] = Ui320.own("~sHUD Mode","~sAnzeigemodus")
			for id: int in PAD_ROWS:
				pc.values[id] = _name(Controls.bindings(PAD_ROWS[id], Controls.BUTTON), 0)
			for id: int in AXIS_ROWS:
				pc.values[id] = _name(Controls.bindings(AXIS_ROWS[id][0], Controls.AXIS), 0)
			for id: int in PAD_NONE:
				pc.values[id] = "-"
			if _cap >= 0:
				pc.values[_cap] = "..."
		P_KEYS:
			pc.texts[90020] = Ui320.own("~sHUD Mode","~sAnzeigemodus")
			for id: int in KEY_CELLS:
				pc.cells[id] = _name(Controls.bindings(KEY_CELLS[id][0], Controls.KEY), maxi(KEY_CELLS[id][1], 0))
			for id: int in KEY_NONE:
				pc.cells[id] = "-"
			if _cap >= 0:
				pc.cells[_cap] = "..."


static func _res_name(r: Vector2i) -> String:
	return Ui320.own("NATIVE","NATIV") if r == Vector2i.ZERO else "%d X %d" % [r.x,r.y]


static func _quality_names() -> PackedStringArray:
	return PackedStringArray(["STEAM DECK",Ui320.own("BALANCED","AUSGEWOGEN"),Ui320.own("HIGH","HOCH")])


static func _music_names() -> PackedStringArray:
	return PackedStringArray([Ui320.own("OFF","AUS"),Ui320.own("FINAL LAP","LETZTE RUNDE"),Ui320.own("DUEL","DUELL")])


static func _name(b: Array, slot: int) -> String:
	return Controls.event_name(b[slot]) if slot < b.size() else "-"
