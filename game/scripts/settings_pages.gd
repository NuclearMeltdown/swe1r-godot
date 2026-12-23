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
const AUDIO_LANGUAGE_ROW := 90042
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
		63: ["nose_down", "nose_up"], 60: ["roll_right", "roll_left"], 61: ["throttle", ""]}
const PAD_NONE: Array[int] = []
const PAD_RUMBLE := 84
const PAD_PRESET := 90030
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
const V_TEX_FILTER := 90008
const V_BLOOM := 90009
const V_MOTION_BLUR := 90010
const V_COCKPIT_COMFORT := 90011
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
	Controls.audio_language_changed.connect(_language_changed)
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
			pc.clone(LANGUAGE_ROW, AUDIO_LANGUAGE_ROW, 36)
			pc.spin_ids[AUDIO_LANGUAGE_ROW] = true
			pc.dropdown_ids[AUDIO_LANGUAGE_ROW] = true
			pc.box_off[AUDIO_LANGUAGE_ROW] = true
			pc.on_ids[AUDIO_LANGUAGE_ROW] = true
		P_VIDEO:
			pc.off_ids[103] = true
			pc.off_match.append([1, 1, 361])   # the model detail heading
			pc.clone(10043, V_VSYNC, 30)
			pc.clone(V_VSYNC, V_LENS, 30)
			pc.clone(V_LENS, V_ASPECT, 30)
			pc.clone(V_ASPECT, V_QUALITY, 30)
			var hd_y := -60
			pc.clone(10043, V_TEX_FILTER, hd_y, 300)
			hd_y += 30
			pc.clone(10043, V_BLOOM, hd_y, 300)
			hd_y += 30
			pc.clone(10043, V_MOTION_BLUR, hd_y, 300)
			hd_y += 30
			pc.clone(10043, V_COCKPIT_COMFORT, hd_y, 300)
			hd_y += 30
			if OrigModel.has_hd_models():
				pc.clone(10043, V_HD_MODELS, hd_y, 300)
				hd_y += 30
			if Ui320.has_hd_ui():
				pc.clone(10043, V_HD_UI, hd_y, 300)
				hd_y += 30
			for id: int in [V_RES, V_FPS, V_ASPECT, V_QUALITY, V_TEX_FILTER, V_BLOOM, V_MOTION_BLUR]:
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
			pc.clone(PAD_RUMBLE, PAD_PRESET, 29, -20)
			var pr_node := pc.node(PAD_PRESET)
			pr_node.rect[2] = 610
			pr_node.children = []
			pc.off_ids.merge({85: true, 86: true, 88: true, 77: true, 78: true})
			pc.on_ids.merge({PAD_RUMBLE: true, PAD_PRESET: true})
			pc.spin_ids[PAD_PRESET] = true
			pc.dropdown_ids[PAD_PRESET] = true
			pc.box_off[PAD_PRESET] = true
			pc.off_match.append_array([[1, 1, 365], [1, 1, 351], [1, 7, 270]])
			pc.drop_focus([200009, 200010] + PAD_NONE)
			_layout_binding_tables(page)
			for id: int in AXIS_ROWS:
				if AXIS_ROWS[id][1] != "":
					pc.spin_ids[id] = true
			pc.custom_draw = _draw_pad_map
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
			Controls.texture_filter = 2
			Controls.bloom = 100
			Controls.motion_blur = 0 if (OS.get_environment("SteamDeck") == "1" or OS.get_cmdline_user_args().has("--steam-deck")) else 1
			Controls.cockpit_comfort = false
			Controls.hd_models = true
			Controls.hd_ui = true
			Controls.apply_video()
			Controls.apply_hd()
		P_LANGUAGE:
			Controls.set_language("en")
			Controls.set_audio_language("en")
		P_AUDIO:
			Controls.audio = Controls.DEFAULT_AUDIO.duplicate()
			Controls.apply_audio()
		P_PAD, P_KEYS:
			Controls.default_bindings(page == P_PAD)
			if page == P_PAD:
				Controls.rumble = true


func _edit(page: int, id: int, kind: String) -> void:
	var d := -1 if kind == "left" else 1
	match page:
		P_LANGUAGE:
			if id == LANGUAGE_ROW:
				var languages := Ui320.available_languages()
				var index := languages.find(Controls.language)
				if kind == "press":
					pc.open_popup(id,PackedStringArray(Array(languages).map(func(code: String) -> String: return Controls.LANGUAGE_LABELS[code])),index)
					return
				Controls.set_language(languages[pc.popup.sel if kind == "pick" else posmod(index+d,languages.size())])
			elif id == AUDIO_LANGUAGE_ROW:
				var audio_langs := Sfx.available_audio_languages()
				var aindex := maxi(audio_langs.find(Controls.audio_language), 0)
				if kind == "press":
					pc.open_popup(id, PackedStringArray(Array(audio_langs).map(func(code: String) -> String:
						if audio_langs.size() <= 1 and code == "en":
							return Ui320.own("ENGLISH (STOCK)", "ENGLISCH (STANDARD)")
						return str(Controls.LANGUAGE_LABELS.get(code, code.to_upper())))), aindex)
					return
				Controls.set_audio_language(audio_langs[pc.popup.sel if kind == "pick" else posmod(aindex + d, audio_langs.size())])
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
				V_TEX_FILTER:
					if kind == "press":
						pc.open_popup(id, _tex_filter_names(), Controls.texture_filter)
						return
					Controls.texture_filter = pc.popup.sel if kind == "pick" else posmod(Controls.texture_filter + d, Controls.TEX_FILTERS.size())
				V_BLOOM:
					var b := Controls.BLOOM_LEVELS
					if kind == "press":
						pc.open_popup(id, PackedStringArray(b.map(_bloom_name)), maxi(b.find(Controls.bloom), 0))
						return
					var bi := b.find(Controls.bloom)
					if bi < 0:
						bi = b.find(100)
					Controls.bloom = b[pc.popup.sel if kind == "pick" else posmod(bi + d, b.size())]
				V_MOTION_BLUR:
					if kind == "press":
						pc.open_popup(id, _motion_blur_names(), clampi(Controls.motion_blur, 0, Controls.MOTION_BLUR_MODES.size() - 1))
						return
					Controls.motion_blur = pc.popup.sel if kind == "pick" else posmod(Controls.motion_blur + d, Controls.MOTION_BLUR_MODES.size())
				V_COCKPIT_COMFORT:
					if kind != "press":
						return
					Controls.cockpit_comfort = pc.checked[id]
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
			if id == PAD_PRESET:
				if kind == "press":
					pc.open_popup(id, _pad_preset_names(), maxi(Controls.pad_preset(), 0))
					return
				var next: int = int(pc.popup.sel) if kind == "pick" else posmod(maxi(Controls.pad_preset(), 0) + d, Controls.PAD_PRESETS.size())
				Controls.apply_pad_preset(next)
			elif kind == "press" and id == PAD_RUMBLE:
				Controls.rumble = pc.checked[PAD_RUMBLE]
				if not Controls.rumble:
					Controls.stop_rumble()
				else:
					Controls.rumble_pulse(0.45, 0.45, 0.16)
			elif kind == "press" and (PAD_ROWS.has(id) or AXIS_ROWS.has(id)):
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
		elif page == P_PAD and code == KEY_DELETE:
			_clear_pad_binding(_cap)
			_end_capture()
	elif page != P_PAD:
		return
	elif e is InputEventJoypadButton:
		get_viewport().set_input_as_handled()
		if e.button_index == JOY_BUTTON_START:
			_end_capture()
		elif e.button_index == JOY_BUTTON_BACK:
			_clear_pad_binding(_cap)
			_end_capture()
		elif PAD_ROWS.has(_cap):
			var act: String = PAD_ROWS[_cap]
			Controls.set_binding(act, Controls.BUTTON, -1, Controls.pad_button(e.button_index))
			if act in ["roll_left", "roll_right"]:
				Controls.set_binding("roll_left", Controls.AXIS, -1, null)
				Controls.set_binding("roll_right", Controls.AXIS, -1, null)
			_end_capture()
	elif e is InputEventJoypadMotion and absf(e.axis_value) > 0.6 and AXIS_ROWS.has(_cap):
		get_viewport().set_input_as_handled()
		var row: Array = AXIS_ROWS[_cap]
		var value: float = e.axis_value
		if row[1] != "":   # a stick keeps the row's direction; left/right flips it
			var b := Controls.bindings(row[0], Controls.AXIS)
			value = b[0].axis_value if not b.is_empty() else 1.0
		_set_axis(row, e.axis, value)
		if row[0] == "roll_right":
			Controls.set_binding("roll_left", Controls.BUTTON, -1, null)
			Controls.set_binding("roll_right", Controls.BUTTON, -1, null)
		_end_capture()


func _refresh(page: int) -> void:
	match page:
		P_LANGUAGE:
			pc.texts[1] = Ui320.own("LANGUAGE","SPRACHE")
			pc.texts[LANGUAGE_ROW] = Ui320.own("LANGUAGE  ","SPRACHE  ")+str(Controls.LANGUAGE_LABELS.get(Controls.language, Controls.language.to_upper()))
			var audio_langs := Sfx.available_audio_languages()
			var audio_lbl := str(Controls.LANGUAGE_LABELS.get(Controls.audio_language, Controls.audio_language.to_upper()))
			if audio_langs.size() <= 1 and Controls.audio_language == "en":
				audio_lbl = Ui320.own("ENGLISH (STOCK)", "ENGLISCH (STANDARD)")
			pc.texts[AUDIO_LANGUAGE_ROW] = Ui320.own("VOICE & VIDEO LANGUAGE  ", "SPRACHAUSGABE & VIDEOS  ") + audio_lbl
		P_VIDEO:
			pc.texts[V_FULL] = Ui320.own("FULLSCREEN","VOLLBILD")
			pc.texts[V_RES] = Ui320.own("RESOLUTION  ","AUFLÖSUNG  ")+_res_name(Controls.resolution)
			pc.texts[V_FPS] = "FPS LIMIT  " + (str(Controls.fps_cap) if Controls.fps_cap else Ui320.own("OFF","AUS"))
			pc.texts[V_VSYNC] = "V-SYNC"
			pc.texts[V_LENS] = Ui320.own("LENS FLARE","LINSENREFLEXE")
			pc.texts[V_ASPECT] = Ui320.own("ASPECT RATIO  ","SEITENVERHÄLTNIS  ")+Controls.ASPECT_MODES[Controls.aspect_mode]
			pc.texts[V_QUALITY] = Ui320.own("QUALITY  ","QUALITÄT  ")+_quality_names()[Controls.graphics_quality]
			pc.texts[V_TEX_FILTER] = Ui320.own("TEXTURE FILTER  ","TEXTURFILTER  ")+_tex_filter_names()[clampi(Controls.texture_filter, 0, 2)]
			pc.texts[V_BLOOM] = "BLOOM  " + _bloom_name(Controls.bloom)
			pc.texts[V_MOTION_BLUR] = Ui320.own("MOTION BLUR  ", "BEWEGUNGSUNSCHÄRFE  ") + _motion_blur_names()[clampi(Controls.motion_blur, 0, 3)]
			pc.texts[V_COCKPIT_COMFORT] = Ui320.own("COCKPIT COMFORT", "COCKPIT-KOMFORT")
			pc.checked[V_FULL] = Controls.fullscreen
			pc.checked[V_VSYNC] = Controls.vsync
			pc.checked[V_LENS] = Controls.lensflare
			pc.checked[V_COCKPIT_COMFORT] = Controls.cockpit_comfort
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
			pc.texts[PAD_RUMBLE] = "VIBRATION"
			pc.checked[PAD_RUMBLE] = Controls.rumble
			var p_idx := Controls.pad_preset()
			var p_lbl := _pad_preset_names()[p_idx] if p_idx >= 0 else Ui320.own("CUSTOM","EIGEN")
			pc.texts[PAD_PRESET] = Ui320.own("PRESET  ","VORLAGE  ") + p_lbl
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


static func _tex_filter_names() -> PackedStringArray:
	return PackedStringArray([Ui320.own("PIXELATED","PIXELIG"),Ui320.own("SMOOTH","WEICH"),Ui320.own("SHARP","SCHARF")])


static func _bloom_name(v: int) -> String:
	return Ui320.own("OFF", "AUS") if v <= 0 else str(v)


static func _motion_blur_names() -> PackedStringArray:
	return PackedStringArray([
		Ui320.own("OFF", "AUS"),
		Ui320.own("LOW", "NIEDRIG"),
		Ui320.own("MEDIUM", "MITTEL"),
		Ui320.own("HIGH", "HOCH"),
	])


static func _pad_preset_names() -> PackedStringArray:
	return PackedStringArray([Ui320.own("FREE LOOK","FREIE KAMERA"),Ui320.own("ROLL STICK","ROLL-STICK")])


func _short_action(a: String) -> String:
	match a:
		"throttle": return Ui320.own("THRUST", "SCHUB")
		"brake": return Ui320.own("BRAKE", "BREMSE")
		"boost": return "BOOST"
		"repair": return Ui320.own("REPAIR", "REPAR.")
		"slide": return Ui320.own("SLIDE", "DRIFT")
		"roll_left": return "ROLL L"
		"roll_right": return "ROLL R"
		"camera": return Ui320.own("CAMERA", "KAMERA")
		"look_back": return Ui320.own("LOOK BK", "RUECKBL")
		"taunt": return Ui320.own("TAUNT", "SPOTT")
		"hud_mode": return "HUD"
		"steer_left", "steer_right": return Ui320.own("STEER", "LENKEN")
		"nose_down", "nose_up": return Ui320.own("PITCH", "NEIGEN")
	return a.to_upper()


func _bound_for_button(btn: int) -> String:
	for a in Controls.BINDABLE:
		for e: InputEvent in Controls.bindings(a, Controls.BUTTON):
			if e is InputEventJoypadButton and e.button_index == btn:
				return _short_action(a)
	return "-"


func _bound_for_axis(ax: int) -> String:
	for a in Controls.BINDABLE:
		for e: InputEvent in Controls.bindings(a, Controls.AXIS):
			if e is InputEventJoypadMotion and e.axis == ax:
				return _short_action(a)
	return "-"


func _draw_pad_map(ui: PcUi, k: Vector2) -> void:
	var card := Rect2(294, 144, 332, 232)
	ui.draw_rect(Rect2(card.position * k, card.size * k), Color8(3, 17, 24, 215))
	ui.draw_rect(Rect2(card.position * k, card.size * k), Color8(50, 220, 230), false, 1.2 * k.x)

	var c_line := Color8(72, 228, 244)
	var c_body := Color8(10, 32, 46, 238)
	var c_wire := Color8(48, 178, 198, 210)
	var c_gold := Color8(255, 224, 68)
	var c_txt := Color8(183, 245, 255)
	var c_dim := Color8(120, 182, 202)
	var fd := ui._font(0)

	# Shoulder triggers & bumpers
	var lt_r := Rect2(409, 206, 20, 9)
	var rt_r := Rect2(491, 206, 20, 9)
	var lb_r := Rect2(404, 217, 30, 8)
	var rb_r := Rect2(486, 217, 30, 8)
	for r: Rect2 in [lt_r, rt_r, lb_r, rb_r]:
		ui.draw_rect(Rect2(r.position * k, r.size * k), Color8(14, 46, 66, 230))
		ui.draw_rect(Rect2(r.position * k, r.size * k), c_line, false, 1.1 * k.x)

	# Ergonomic gamepad contour
	var raw_pts := [
		Vector2(416, 225), Vector2(444, 227), Vector2(476, 227), Vector2(504, 225),
		Vector2(517, 232), Vector2(524, 254), Vector2(521, 286), Vector2(511, 298),
		Vector2(499, 296), Vector2(487, 278), Vector2(433, 278), Vector2(421, 296),
		Vector2(409, 298), Vector2(399, 286), Vector2(396, 254), Vector2(403, 232),
		Vector2(416, 225)
	]
	var body_pts := PackedVector2Array()
	for p: Vector2 in raw_pts:
		body_pts.append(p * k)
	ui.draw_colored_polygon(body_pts, c_body)
	ui.draw_polyline(body_pts, c_line, 1.6 * k.x, true)

	# Thumbsticks, D-pad, center buttons, face buttons (symmetrical for PlayStation/DualSense)
	var ps := Controls.is_playstation_pad()
	var ds5 := Controls.active_pad_style() == "ds5"
	var rs_roll := Controls.right_stick_bound_to_gameplay()
	var lb_look := rs_roll and Controls.shoulders_free_for_look()
	var ls_c := Vector2(442, 267) if ps else Vector2(422, 245)
	var rs_c := Vector2(478, 267) if ps else Vector2(479, 266)
	var dpad_c := Vector2(422, 245) if ps else Vector2(440, 266)
	for st: Array in [[ls_c, c_line], [rs_c, c_gold if not rs_roll else c_line]]:
		var sc: Vector2 = st[0]
		var scol: Color = st[1]
		ui.draw_circle(sc * k, (9.5 if ps else 10.5) * k.x, Color8(6, 22, 34))
		ui.draw_arc(sc * k, (9.5 if ps else 10.5) * k.x, 0.0, TAU, 24, scol, 1.3 * k.x, true)
		ui.draw_circle(sc * k, (4.8 if ps else 5.2) * k.x, Color8(26, 78, 98))

	ui.draw_rect(Rect2(Vector2(dpad_c.x - 7.5, dpad_c.y - 2.5) * k, Vector2(15, 5) * k), c_line, false, 1.1 * k.x)
	ui.draw_rect(Rect2(Vector2(dpad_c.x - 2.5, dpad_c.y - 7.5) * k, Vector2(5, 15) * k), c_line, false, 1.1 * k.x)
	if ps:
		var tp := Rect2(444, 229, 32, 18)
		ui.draw_rect(Rect2(tp.position * k, tp.size * k), Color8(6, 22, 34))
		ui.draw_rect(Rect2(tp.position * k, tp.size * k), c_line, false, 1.1 * k.x)
		if ds5:
			var glow := Color(0.25, 0.72, 1.0, 0.95)
			ui.draw_rect(Rect2(Vector2(443, 230) * k, Vector2(2.2, 16) * k), glow)
			ui.draw_rect(Rect2(Vector2(474.8, 230) * k, Vector2(2.2, 16) * k), glow)
		ui.draw_rect(Rect2(Vector2(438, 231) * k, Vector2(3, 6) * k), c_wire, false, 1.0 * k.x)
		ui.draw_rect(Rect2(Vector2(479, 231) * k, Vector2(3, 6) * k), c_wire, false, 1.0 * k.x)
		ui.draw_circle(Vector2(460, 255) * k, 2.2 * k.x, c_wire)
	else:
		ui.draw_rect(Rect2(Vector2(451, 241) * k, Vector2(6, 4) * k), c_wire, false, 1.0 * k.x)
		ui.draw_rect(Rect2(Vector2(463, 241) * k, Vector2(6, 4) * k), c_wire, false, 1.0 * k.x)

	var face_c := Vector2(498, 245)
	if ps:
		var ps_btns := [
			[Vector2(0, -8.5), Color8(72, 218, 152), 0],   # Triangle
			[Vector2(8.5, 0), Color8(245, 96, 92), 1],     # Circle
			[Vector2(0, 8.5), Color8(92, 165, 255), 2],    # Cross
			[Vector2(-8.5, 0), Color8(232, 130, 215), 3],  # Square
		]
		for b_info: Array in ps_btns:
			var bp := face_c + (b_info[0] as Vector2)
			var col: Color = b_info[1]
			ui.draw_circle(bp * k, 4.2 * k.x, Color8(14, 34, 46))
			ui.draw_arc(bp * k, 4.2 * k.x, 0.0, TAU, 16, col, 1.0 * k.x, true)
			match int(b_info[2]):
				0:
					var tri := PackedVector2Array([
						(bp + Vector2(0, -2.4)) * k,
						(bp + Vector2(2.3, 1.8)) * k,
						(bp + Vector2(-2.3, 1.8)) * k,
						(bp + Vector2(0, -2.4)) * k,
					])
					ui.draw_polyline(tri, col, 1.1 * k.x, true)
				1:
					ui.draw_arc(bp * k, 2.2 * k.x, 0.0, TAU, 16, col, 1.1 * k.x, true)
				2:
					ui.draw_line((bp + Vector2(-2.0, -2.0)) * k, (bp + Vector2(2.0, 2.0)) * k, col, 1.1 * k.x, true)
					ui.draw_line((bp + Vector2(2.0, -2.0)) * k, (bp + Vector2(-2.0, 2.0)) * k, col, 1.1 * k.x, true)
				3:
					ui.draw_rect(Rect2((bp - Vector2(1.9, 1.9)) * k, Vector2(3.8, 3.8) * k), col, false, 1.1 * k.x)
	else:
		var btns := [
			[Vector2(0, -8.5), Color8(245, 200, 56)],   # Y
			[Vector2(8.5, 0), Color8(240, 96, 84)],     # B
			[Vector2(0, 8.5), Color8(84, 225, 130)],    # A
			[Vector2(-8.5, 0), Color8(80, 195, 250)],   # X
		]
		for b_info: Array in btns:
			var bp := face_c + (b_info[0] as Vector2)
			ui.draw_circle(bp * k, 4.0 * k.x, b_info[1])

	if lb_look:
		ui.draw_rect(Rect2(lb_r.position * k, lb_r.size * k), c_gold, false, 1.4 * k.x)
		ui.draw_rect(Rect2(rb_r.position * k, rb_r.size * k), c_gold, false, 1.4 * k.x)

	# Helper to draw leader lines in 640-space
	var wire := func(pts: Array, col: Color = c_wire) -> void:
		var mapped := PackedVector2Array()
		for pt: Vector2 in pts:
			mapped.append(pt * k)
		ui.draw_polyline(mapped, col, 1.0 * k.x, true)

	# Left margin callouts
	var lt_act := _bound_for_axis(JOY_AXIS_TRIGGER_LEFT)
	var rt_act := _bound_for_axis(JOY_AXIS_TRIGGER_RIGHT)
	var lb_act := Ui320.own("LOOK L", "BLICK L") if lb_look else _bound_for_button(JOY_BUTTON_LEFT_SHOULDER)
	var rb_act := Ui320.own("LOOK R", "BLICK R") if lb_look else _bound_for_button(JOY_BUTTON_RIGHT_SHOULDER)
	var dpad_act := _bound_for_button(JOY_BUTTON_DPAD_DOWN)
	var ls_click := _bound_for_button(JOY_BUTTON_LEFT_STICK)
	var rs_click := _bound_for_button(JOY_BUTTON_RIGHT_STICK)

	var l2_lbl := ("L2:" if ps else "LT:") + lt_act
	ui._text640(300, 152, l2_lbl, c_txt, 0, k)
	wire.call([Vector2(300 + ui.string_width(l2_lbl, fd) + 3, 158), Vector2(419, 158), Vector2(419, 206)])

	var l1_lbl := ("L1:" if ps else "LB:") + lb_act
	var lb_col := c_gold if lb_look else c_txt
	ui._text640(300, 178, l1_lbl, lb_col, 0, k)
	wire.call([Vector2(300 + ui.string_width(l1_lbl, fd) + 3, 184), Vector2(408, 184), Vector2(412, 217)], lb_col if lb_look else c_wire)

	var ls_txt := "LS:" + Ui320.own("STEER", "LENK")
	var dp_txt := "DP:" + dpad_act
	var ls_btn_lbl := ("L3 BTN:" if ps else "LS BTN:") + ls_click
	if ps:
		ui._text640(300, 238, dp_txt, c_txt, 0, k)
		wire.call([Vector2(300 + ui.string_width(dp_txt, fd) + 3, 245), Vector2(414, 245)])
		ui._text640(300, 266, ls_txt, c_txt, 0, k)
		wire.call([Vector2(300 + ui.string_width(ls_txt, fd) + 3, 273), Vector2(430, 273), Vector2(434, 270)])
		ui._text640(300, 281, ls_btn_lbl, c_dim, 0, k)
	else:
		ui._text640(300, 238, ls_txt, c_txt, 0, k)
		wire.call([Vector2(300 + ui.string_width(ls_txt, fd) + 3, 245), Vector2(411, 245)])
		ui._text640(300, 253, ls_btn_lbl, c_dim, 0, k)
		ui._text640(300, 294, dp_txt, c_txt, 0, k)
		wire.call([Vector2(300 + ui.string_width(dp_txt, fd) + 3, 300), Vector2(440, 300), Vector2(440, 274)])

	# Right margin callouts (right-aligned at x = 620)
	var draw_r := func(y: float, txt: String, col: Color, target: Array) -> void:
		var tw := ui.string_width(txt, fd)
		ui._text640(620 - tw, y, txt, col, 0, k)
		var pts: Array = [Vector2(620 - tw - 4, y + 6)] + target
		wire.call(pts, col if col == c_gold else c_wire)

	draw_r.call(152, rt_act + (":R2" if ps else ":RT"), c_txt, [Vector2(501, 158), Vector2(501, 206)])
	draw_r.call(178, rb_act + (":R1" if ps else ":RB"), c_gold if lb_look else c_txt, [Vector2(512, 184), Vector2(508, 217)])
	draw_r.call(214, _bound_for_button(JOY_BUTTON_Y) + (":TRI" if ps else ":Y"), c_txt, [Vector2(524, 220), Vector2(498, 234)])
	draw_r.call(238, _bound_for_button(JOY_BUTTON_B) + (":CIR" if ps else ":B"), c_txt, [Vector2(508, 244)])
	draw_r.call(262, _bound_for_button(JOY_BUTTON_A) + (":X" if ps else ":A"), c_txt, [Vector2(522, 268), Vector2(500, 256)])
	draw_r.call(286, _bound_for_button(JOY_BUTTON_X) + (":SQ" if ps else ":X"), c_txt, [Vector2(512, 292), Vector2(490, 249)])

	# Bottom summary for Right Stick & shoulder look state
	wire.call([Vector2(rs_c.x, 277), Vector2(rs_c.x, 316), Vector2(460, 316), Vector2(460, 323)], c_gold)
	var rs_label := ("RS:" + Ui320.own("ROLL L/R", "ROLLEN")) if rs_roll else ("RS:" + Ui320.own("FREE LOOK", "FREIE KAM"))
	var rs_full := rs_label + "  /  " + ("R3 BTN:" if ps else "RS BTN:") + rs_click
	var rw := ui.string_width(rs_full, fd)
	ui._text640(460 - rw * 0.5, 326, rs_full, c_gold, 0, k)

	var hint_look := Ui320.own("L1/R1: LOOK L/R  /  RS: ROLL  /  L1+R1: BACK", "L1/R1: BLICK L/R  /  RS: ROLLEN  /  L1+R1: RUECK") if ps \
			else Ui320.own("LB/RB: LOOK L/R  /  RS: ROLL  /  LB+RB: BACK", "LB/RB: BLICK L/R  /  RS: ROLLEN  /  LB+RB: RUECK")
	var hint_roll := Ui320.own("L1/R1: ROLL  /  RS: FREE LOOK", "L1/R1: ROLLEN  /  RS: FREIE KAM.") if ps \
			else Ui320.own("LB/RB: ROLL  /  RS: FREE LOOK", "LB/RB: ROLLEN  /  RS: FREIE KAM.")
	var hint := hint_look if lb_look else hint_roll
	var hw := ui.string_width(hint, fd)
	ui._text640(460 - hw * 0.5, 349, hint, c_dim, 0, k)


func _clear_pad_binding(cap_id: int) -> void:
	if PAD_ROWS.has(cap_id):
		Controls.set_binding(PAD_ROWS[cap_id], Controls.BUTTON, -1, null)
	elif AXIS_ROWS.has(cap_id):
		var row: Array = AXIS_ROWS[cap_id]
		Controls.set_binding(row[0], Controls.AXIS, -1, null)
		if row[1] != "":
			Controls.set_binding(row[1], Controls.AXIS, -1, null)


static func _music_names() -> PackedStringArray:
	return PackedStringArray([Ui320.own("OFF","AUS"),Ui320.own("FINAL LAP","LETZTE RUNDE"),Ui320.own("DUEL","DUELL")])


static func _name(b: Array, slot: int) -> String:
	return Controls.event_name(b[slot]) if slot < b.size() else "-"
