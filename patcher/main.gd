extends Control
## Native GUI Launcher & Auto-Patcher for swe1r-godot (Steam / GOG / PC).
## Reads the user's original installation strictly read-only, converts assets locally,
## optionally downloads community HD packs (OFF by default), and launches the port.

const CYAN := Color("54d8de")
const GOLD := Color("e3e96b")
const GREEN := Color("62e39a")
const AMBER := Color("ffad5c")
const INK := Color("101e27")
const CARD_BG := Color("0a1721")
const CARD_BORDER := Color("204b5c")
const MUTED := Color("8ca8ad")

var _root := ""
var _python := ""
var _deck := false
var _lang := "en"
var _no_scan := false
var _shot_path := ""
var _shot := false
var _frames := 0

var _pid := -1
var _progress_path := ""
var _last_progress := ""
var _done := false
var _busy_mode := ""
var _check_timer: Timer

var _status_state := {
	"installed": false,
	"godot_ready": false,
	"edition": "",
	"source": "",
	"hd_pods": "none",
	"hd_fonts": false,
	"movies": 0,
	"steam_shortcut": {"steam_found": false, "accounts": [], "installed": false, "steam_running": false, "icon": ""},
}
var _source_info := {"supported": false, "assets_ready": false, "edition": "", "missing": [], "path": ""}

# UI nodes
var _title_sub: Label
var _badge: Label
var _badge_box: PanelContainer
var _lang_btn: Button

var _src_card_title: Label
var _chips_row: HBoxContainer
var _source: LineEdit
var _browse_btn: Button
var _src_valid_lbl: Label
var _saves_row: HBoxContainer
var _import_saves_chk: CheckBox
var _import_saves_btn: Button
var _sep_target_chk: CheckBox
var _target_row: HBoxContainer
var _target: LineEdit
var _target_browse: Button

var _hd_card_title: Label
var _hd_pods_chk: CheckBox
var _hd_pods_opt: OptionButton
var _hd_fonts_chk: CheckBox
var _hd_note: Label

var _steam_card_title: Label
var _steam_shortcut_chk: CheckBox
var _steam_shortcut_btn: Button
var _steam_note: Label

var _bar: ProgressBar
var _status: Label
var _install: Button
var _play: Button
var _quit: Button

var _picker := FileDialog.new()
var _pick_target: LineEdit
var _inputs: Array[Control] = []


const STRINGS := {
	"en": {
		"sub": "Unofficial Godot 4 Engine Port  ·  Local Asset Patcher & Launcher",
		"ready_badge": "READY TO PLAY",
		"setup_badge": "SETUP REQUIRED",
		"src_title": "1. ORIGINAL PC GAME FOLDER  (STEAM / GOG / CD)",
		"detected": "Detected:",
		"src_ph": "Browse to folder containing SWEP1RCR.EXE and data/ ...",
		"browse": "BROWSE...",
		"src_checking": "Select your legally owned Steam or GOG install folder (read-only).",
		"src_ok": "✓ Valid %s installation verified — original files stay untouched.",
		"src_missing_exe": "⚠ Assets found, but SWEP1RCR.EXE build is unsupported: %s",
		"src_incomplete": "⚠ Incomplete game folder — missing: %s",
		"saves_default": "Import existing original save files (.sav / tgfd.dat, non-destructive)",
		"saves_found": "Import existing saves (%s — keeps existing port saves)",
		"saves_btn": "IMPORT SAVES...",
		"sep_target": "Install into a separate target folder instead of this launcher folder",
		"target_ph": "New empty folder for portable port install",
		"hd_title": "2. OPTIONAL COMMUNITY HD PACKS  (OFF BY DEFAULT)",
		"hd_pods": "HD Pod Models  (SWE1R-model-overhaul by Digger)",
		"hd_full": "Full (~6.4 MB)",
		"hd_lite": "Lite (Lower poly)",
		"hd_fonts": "HD UI Fonts  (SW_RACER_RE crisp bitmap atlases)",
		"hd_note": "Optional downloads from GitHub. Off by default for stock 1999 visuals. You can add or remove HD packs anytime.",
		"steam_title": "3. STEAM DECK / GAMING MODE SHORTCUT",
		"steam_chk": "Add SWE1R-Godot to Steam automatically after patching (Gaming Mode)",
		"steam_btn_add": "ADD TO STEAM",
		"steam_btn_upd": "UPDATE SHORTCUT",
		"steam_note_idle": "Adds a native Linux Non-Steam shortcut (no Proton) with SWE1R cover art + Godot badge via shortcuts.vdf. Closes Steam safely while saving.",
		"steam_note_ok": "✓ Registered in Steam with SWE1R artwork + Godot badge — launch directly from Gaming Mode.",
		"steam_starting": "Adding SWE1R-Godot to Steam (closing Steam safely if running) ...",
		"btn_patch": "PATCH & INSTALL",
		"btn_repatch": "RE-PATCH ASSETS",
		"btn_hd": "APPLY HD PACKS",
		"btn_play": "PLAY GAME",
		"btn_quit": "QUIT",
		"status_ready_tpl": "Patched (%s) · HD Pods: %s · HD Fonts: %s · Cutscenes: %d",
		"status_idle": "Choose your original Steam or GOG folder above, then click PATCH & INSTALL.",
		"status_need_src": "Please select a valid original Steam or GOG game folder first.",
		"status_need_tgt": "Please choose a separate destination folder.",
		"status_starting": "Starting local conversion (original install is read-only) ...",
		"status_starting_hd": "Downloading & applying selected optional HD packs ...",
		"status_failed": "Process aborted. Check installer-logs/ for details.",
		"off": "Off",
		"on": "On",
	},
	"de": {
		"sub": "Inoffizieller Godot-4-Engine-Port  ·  Lokaler Asset-Patcher & Launcher",
		"ready_badge": "SPIELBEREIT",
		"setup_badge": "EINRICHTUNG NÖTIG",
		"src_title": "1. ORIGINAL-SPIELORDNER  (STEAM / GOG / CD)",
		"detected": "Gefunden:",
		"src_ph": "Ordner mit SWEP1RCR.EXE und data/ auswählen ...",
		"browse": "DURCHSUCHEN...",
		"src_checking": "Legal erworbene Steam- oder GOG-Installation wählen (wird nur gelesen).",
		"src_ok": "✓ Gültige %s-Installation erkannt — Originaldateien bleiben unverändert.",
		"src_missing_exe": "⚠ Spieldaten gefunden, aber SWEP1RCR.EXE nicht unterstützt: %s",
		"src_incomplete": "⚠ Unvollständiger Spielordner — fehlt: %s",
		"saves_default": "Vorhandene Original-Spielstände importieren (.sav / tgfd.dat, sicher)",
		"saves_found": "Vorhandene Spielstände importieren (%s — behält Port-Saves)",
		"saves_btn": "SAVES IMPORTIEREN...",
		"sep_target": "Port stattdessen in einen eigenen Zielordner installieren",
		"target_ph": "Neuer leerer Zielordner für den Port",
		"hd_title": "2. OPTIONALE COMMUNITY-HD-PAKETE  (STANDARDMÄSSIG AUS)",
		"hd_pods": "HD-Pod-Modelle  (SWE1R-model-overhaul von Digger)",
		"hd_full": "Full (~6,4 MB)",
		"hd_lite": "Lite (Weniger Polygone)",
		"hd_fonts": "HD-UI-Schriften  (SW_RACER_RE scharfe Bitmap-Atlanten)",
		"hd_note": "Optionale Downloads von GitHub. Standardmäßig deaktiviert für originalgetreuen Look; jederzeit an-/abwählbar.",
		"steam_title": "3. STEAM DECK / GAMING-MODE-VERKNÜPFUNG",
		"steam_chk": "SWE1R-Godot nach dem Patchen automatisch zu Steam hinzufügen (Gaming Mode)",
		"steam_btn_add": "ZU STEAM HINZUFÜGEN",
		"steam_btn_upd": "SHORTCUT AKTUALISIEREN",
		"steam_note_idle": "Legt einen nativen Linux-Steam-Eintrag (ohne Proton) samt SWE1R-Cover + Godot-Badge in shortcuts.vdf an. Beendet Steam beim Speichern sicher.",
		"steam_note_ok": "✓ In Steam inkl. SWE1R-Cover + Godot-Badge eingetragen — direkt im Gaming Mode startbar.",
		"steam_starting": "Füge SWE1R-Godot zu Steam hinzu (beendet laufendes Steam sicher) ...",
		"btn_patch": "PATCHEN & EINRICHTEN",
		"btn_repatch": "ASSETS NEU PATCHEN",
		"btn_hd": "HD-PAKETE ANWENDEN",
		"btn_play": "SPIEL STARTEN",
		"btn_quit": "BEENDEN",
		"status_ready_tpl": "Gepatcht (%s) · HD-Pods: %s · HD-Schriften: %s · Videos: %d",
		"status_idle": "Steam- oder GOG-Spielordner wählen und auf PATCHEN & EINRICHTEN klicken.",
		"status_need_src": "Bitte zuerst einen gültigen Steam- oder GOG-Spielordner auswählen.",
		"status_need_tgt": "Bitte einen separaten Zielordner angeben.",
		"status_starting": "Starte lokale Konvertierung (Original wird nur gelesen) ...",
		"status_starting_hd": "Lade und installiere gewählte optionale HD-Pakete ...",
		"status_failed": "Vorgang abgebrochen. Details siehe Ordner installer-logs/.",
		"off": "Aus",
		"on": "An",
	},
}


func _t(key: String) -> String:
	return str(STRINGS.get(_lang, STRINGS["en"]).get(key, key))


func _ready() -> void:
	_root = ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\").get_base_dir()
	_deck = OS.has_environment("SteamDeck") or OS.get_cmdline_user_args().has("--steam-deck")
	_python = _root.path_join("tools/venv/Scripts/python.exe" if OS.get_name() == "Windows" else ".runtime/venv/bin/python")
	var arg_source := ""
	var arg_pods := false
	var arg_pods_lite := false
	var arg_fonts := false
	var fresh_preview := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--python="): _python = arg.trim_prefix("--python=")
		elif arg.begins_with("--source="): arg_source = arg.trim_prefix("--source=")
		elif arg.begins_with("--lang="): _lang = arg.trim_prefix("--lang=").to_lower()
		elif arg == "--no-scan": _no_scan = true
		elif arg == "--fresh": fresh_preview = true
		elif arg == "--check-hd-pods": arg_pods = true
		elif arg == "--hd-lite":
			arg_pods = true
			arg_pods_lite = true
		elif arg == "--check-hd-fonts": arg_fonts = true
		elif arg == "--shot":
			_shot = true
			_shot_path = _root.path_join("patcher-preview.png")
		elif arg.begins_with("--shot="):
			_shot = true
			_shot_path = arg.trim_prefix("--shot=")
	if _lang not in STRINGS:
		_lang = "en"

	Engine.max_fps = 60
	_apply_theme()
	_build_ui()

	_check_timer = Timer.new()
	_check_timer.one_shot = true
	_check_timer.wait_time = 0.25
	_check_timer.timeout.connect(_validate_source_now)
	add_child(_check_timer)

	add_child(_picker)
	_picker.access = FileDialog.ACCESS_FILESYSTEM
	_picker.use_native_dialog = true
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_picker.dir_selected.connect(func(p: String):
		if _pick_target == null:
			_run_import_saves(p)
		else:
			_pick_target.text = p
			_on_source_changed(p))

	if not fresh_preview:
		_refresh_install_status()
	if not arg_source.is_empty():
		_source.text = arg_source
		_validate_source_now()
	elif not _no_scan and FileAccess.file_exists(_python):
		_scan()
	elif not _source.text.is_empty():
		_validate_source_now()

	if arg_pods:
		_hd_pods_chk.button_pressed = true
		_hd_pods_opt.select(1 if arg_pods_lite else 0)
	if arg_fonts:
		_hd_fonts_chk.button_pressed = true

	_apply_language()
	_sync_controls()
	_install.grab_focus.call_deferred()
	queue_redraw()


func _apply_theme() -> void:
	var theme_res := Theme.new()
	theme_res.default_font_size = 18
	for kind in ["normal", "hover", "pressed", "focus", "disabled"]:
		var box := StyleBoxFlat.new()
		if kind == "disabled":
			box.bg_color = Color("0a131a")
			box.border_color = Color("1b323d")
		else:
			box.bg_color = Color("183847") if kind in ["hover", "focus", "pressed"] else INK
			box.border_color = GOLD if kind in ["hover", "focus"] else CYAN.darkened(0.42)
		box.set_border_width_all(2)
		box.set_corner_radius_all(4)
		box.content_margin_left = 16
		box.content_margin_right = 16
		box.content_margin_top = 10
		box.content_margin_bottom = 10
		theme_res.set_stylebox(kind, "Button", box)
		var opt_box := box.duplicate()
		opt_box.content_margin_right = 28
		theme_res.set_stylebox(kind, "OptionButton", opt_box)
		var chk_box := StyleBoxFlat.new()
		chk_box.bg_color = Color("122a38") if kind in ["hover", "focus", "pressed"] else Color(0, 0, 0, 0)
		chk_box.set_corner_radius_all(4)
		chk_box.content_margin_left = 8
		chk_box.content_margin_right = 10
		chk_box.content_margin_top = 6
		chk_box.content_margin_bottom = 6
		theme_res.set_stylebox(kind, "CheckBox", chk_box)

	for kind in ["normal", "focus", "read_only"]:
		var field := StyleBoxFlat.new()
		field.bg_color = Color("061119")
		field.border_color = GOLD if kind == "focus" else CYAN.darkened(0.55)
		field.set_border_width_all(2)
		field.set_corner_radius_all(4)
		field.set_content_margin_all(10)
		theme_res.set_stylebox(kind, "LineEdit", field)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color("061119")
	bar_bg.border_color = CARD_BORDER
	bar_bg.set_border_width_all(2)
	bar_bg.set_corner_radius_all(4)
	theme_res.set_stylebox("background", "ProgressBar", bar_bg)
	var bar_fg := StyleBoxFlat.new()
	bar_fg.bg_color = CYAN
	bar_fg.set_corner_radius_all(3)
	theme_res.set_stylebox("fill", "ProgressBar", bar_fg)

	theme_res.set_color("font_color", "Button", GOLD)
	theme_res.set_color("font_hover_color", "Button", Color("ffffff"))
	theme_res.set_color("font_disabled_color", "Button", Color("486369"))
	theme_res.set_color("font_color", "CheckBox", Color("e4eff0"))
	theme_res.set_color("font_hover_color", "CheckBox", GOLD)
	theme_res.set_color("font_pressed_color", "CheckBox", CYAN)
	theme_res.set_color("font_disabled_color", "CheckBox", Color("5b787e"))
	theme_res.set_icon("unchecked", "CheckBox", _checkbox_tex(false, false))
	theme_res.set_icon("checked", "CheckBox", _checkbox_tex(true, false))
	theme_res.set_icon("unchecked_disabled", "CheckBox", _checkbox_tex(false, true))
	theme_res.set_icon("checked_disabled", "CheckBox", _checkbox_tex(true, true))
	theme_res.set_constant("h_separation", "CheckBox", 10)
	theme_res.set_color("font_color", "OptionButton", CYAN)
	theme_res.set_color("font_color", "Label", Color("d2e0df"))
	theme = theme_res


static func _checkbox_tex(is_checked: bool, disabled: bool) -> ImageTexture:
	var s := 20
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var bg := Color("07131c") if not is_checked else (Color("2b636b") if disabled else CYAN)
	var border := Color("2e5563") if disabled else (GOLD if is_checked else CYAN)
	img.fill(Color(0, 0, 0, 0))
	for y in range(1, s - 1):
		for x in range(1, s - 1):
			var edge := (x <= 2 or x >= s - 3 or y <= 2 or y >= s - 3)
			img.set_pixel(x, y, border if edge else bg)
	if is_checked:
		var ink := Color("061119")
		var pts := [Vector2i(5, 10), Vector2i(6, 11), Vector2i(7, 12), Vector2i(8, 13),
			Vector2i(9, 12), Vector2i(10, 11), Vector2i(11, 10), Vector2i(12, 9), Vector2i(13, 8), Vector2i(14, 7)]
		for p in pts:
			for dy in range(-1, 2):
				for dx in range(0, 2):
					if p.x + dx < s - 2 and p.y + dy < s - 2:
						img.set_pixel(p.x + dx, p.y + dy, ink)
	return ImageTexture.create_from_image(img)


func _show_steam_card() -> bool:
	return _deck or OS.get_name() == "Linux"


func _build_ui() -> void:
	var compact := _show_steam_card()
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 52)
	margin.add_theme_constant_override("margin_right", 52)
	margin.add_theme_constant_override("margin_top", 28 if compact else 36)
	margin.add_theme_constant_override("margin_bottom", 30 if compact else 38)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10 if compact else 14)
	margin.add_child(col)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 14)
	col.add_child(hdr)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	hdr.add_child(title_box)
	_label(title_box, "SWE1R-GODOT", 40, GOLD)
	_title_sub = _label(title_box, "", 16, CYAN)

	var hdr_right := HBoxContainer.new()
	hdr_right.add_theme_constant_override("separation", 10)
	hdr_right.alignment = BoxContainer.ALIGNMENT_END
	hdr_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(hdr_right)

	_badge_box = PanelContainer.new()
	var b_style := StyleBoxFlat.new()
	b_style.bg_color = Color("102a36")
	b_style.border_color = CYAN
	b_style.set_border_width_all(2)
	b_style.set_corner_radius_all(4)
	b_style.set_content_margin_all(8)
	b_style.content_margin_left = 14
	b_style.content_margin_right = 14
	_badge_box.add_theme_stylebox_override("panel", b_style)
	hdr_right.add_child(_badge_box)
	_badge = _label(_badge_box, "", 14, CYAN)

	_lang_btn = _button(hdr_right, "EN / DE", func():
		_lang = "de" if _lang == "en" else "en"
		_apply_language()
		_sync_controls())
	_lang_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_lang_btn.add_theme_font_size_override("font_size", 15)

	col.add_child(HSeparator.new())

	# Card 1: Source Installation
	var src_card := _card(col, compact)
	_src_card_title = _label(src_card, "", 15, GOLD)
	_chips_row = HBoxContainer.new()
	_chips_row.add_theme_constant_override("separation", 8)
	_chips_row.visible = false
	src_card.add_child(_chips_row)

	var src_row := HBoxContainer.new()
	src_row.add_theme_constant_override("separation", 10)
	src_card.add_child(src_row)
	_source = LineEdit.new()
	_source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_source.add_theme_font_size_override("font_size", 17)
	_source.text_changed.connect(_on_source_changed)
	src_row.add_child(_source)
	_browse_btn = _button(src_row, "", func():
		_pick_target = _source
		_picker.current_dir = _source.text if DirAccess.dir_exists_absolute(_source.text) else ""
		_picker.popup_centered_ratio(0.78))
	_browse_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_inputs.append_array([_source, _browse_btn])

	_src_valid_lbl = _label(src_card, "", 15, MUTED)
	_src_valid_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_saves_row = HBoxContainer.new()
	_saves_row.add_theme_constant_override("separation", 10)
	src_card.add_child(_saves_row)
	_import_saves_chk = CheckBox.new()
	_import_saves_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_import_saves_chk.add_theme_font_size_override("font_size", 15)
	_import_saves_chk.button_pressed = false
	_saves_row.add_child(_import_saves_chk)
	_import_saves_btn = _button(_saves_row, "", _on_import_saves_pressed)
	_import_saves_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_import_saves_btn.add_theme_font_size_override("font_size", 14)
	_inputs.append_array([_import_saves_chk, _import_saves_btn])

	# Optional separate folder toggle (hidden row by default for clean UX)
	_sep_target_chk = CheckBox.new()
	_sep_target_chk.add_theme_font_size_override("font_size", 14)
	_sep_target_chk.toggled.connect(func(on: bool):
		_target_row.visible = on
		_sync_controls())
	src_card.add_child(_sep_target_chk)
	_inputs.append(_sep_target_chk)

	_target_row = HBoxContainer.new()
	_target_row.add_theme_constant_override("separation", 10)
	_target_row.visible = false
	src_card.add_child(_target_row)
	_target = LineEdit.new()
	_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_target.add_theme_font_size_override("font_size", 16)
	_target.text = OS.get_environment("USERPROFILE" if OS.get_name() == "Windows" else "HOME").path_join("Games/SWE1R-Godot")
	_target_row.add_child(_target)
	_target_browse = _button(_target_row, "...", func():
		_pick_target = _target
		_picker.popup_centered_ratio(0.78))
	_target_browse.size_flags_horizontal = Control.SIZE_SHRINK_END
	_inputs.append_array([_target, _target_browse])

	# Card 2: Optional Community HD Packs (OFF by default)
	var hd_card := _card(col, compact)
	_hd_card_title = _label(hd_card, "", 15, GOLD)

	var hd_row1 := HBoxContainer.new()
	hd_row1.add_theme_constant_override("separation", 12)
	hd_card.add_child(hd_row1)
	_hd_pods_chk = CheckBox.new()
	_hd_pods_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hd_pods_chk.add_theme_font_size_override("font_size", 17)
	_hd_pods_chk.button_pressed = false
	_hd_pods_chk.toggled.connect(func(_v: bool): _sync_controls())
	hd_row1.add_child(_hd_pods_chk)

	_hd_pods_opt = OptionButton.new()
	_hd_pods_opt.add_theme_font_size_override("font_size", 15)
	_hd_pods_opt.add_item("Full (~6.4 MB archive)", 0)
	_hd_pods_opt.add_item("Lite (Lower poly / VR)", 1)
	_hd_pods_opt.item_selected.connect(func(_idx: int): _sync_controls())
	hd_row1.add_child(_hd_pods_opt)

	_hd_fonts_chk = CheckBox.new()
	_hd_fonts_chk.add_theme_font_size_override("font_size", 17)
	_hd_fonts_chk.button_pressed = false
	_hd_fonts_chk.toggled.connect(func(_v: bool): _sync_controls())
	hd_card.add_child(_hd_fonts_chk)
	_inputs.append_array([_hd_pods_chk, _hd_pods_opt, _hd_fonts_chk])

	_hd_note = _label(hd_card, "", 14, MUTED)
	_hd_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	if compact:
		# Card 3: Steam Deck / Gaming Mode Non-Steam Shortcut (Linux & Steam Deck)
		var steam_card := _card(col, true)
		_steam_card_title = _label(steam_card, "", 15, GOLD)
		var steam_row := HBoxContainer.new()
		steam_row.add_theme_constant_override("separation", 10)
		steam_card.add_child(steam_row)
		_steam_shortcut_chk = CheckBox.new()
		_steam_shortcut_chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_steam_shortcut_chk.add_theme_font_size_override("font_size", 15)
		_steam_shortcut_chk.button_pressed = _deck
		steam_row.add_child(_steam_shortcut_chk)
		_steam_shortcut_btn = _button(steam_row, "", _on_add_steam_pressed)
		_steam_shortcut_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		_steam_shortcut_btn.add_theme_font_size_override("font_size", 14)
		_inputs.append_array([_steam_shortcut_chk, _steam_shortcut_btn])
		_steam_note = _label(steam_card, "", 14, MUTED)
		_steam_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	# Progress & Status
	_bar = ProgressBar.new()
	_bar.custom_minimum_size.y = 14
	_bar.show_percentage = false
	col.add_child(_bar)

	_status = _label(col, "", 16, CYAN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.y = 32

	# Action Row
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 14)
	col.add_child(actions)
	_install = _button(actions, "", _start)
	_play = _button(actions, "", _launch)
	_quit = _button(actions, "", func():
		if _pid < 0: get_tree().quit())
	_quit.size_flags_horizontal = Control.SIZE_SHRINK_END
	_quit.custom_minimum_size.x = 150

	var play_norm := StyleBoxFlat.new()
	play_norm.bg_color = Color("163b2d")
	play_norm.border_color = GREEN
	play_norm.set_border_width_all(2)
	play_norm.set_corner_radius_all(4)
	play_norm.content_margin_left = 18
	play_norm.content_margin_right = 18
	play_norm.content_margin_top = 12
	play_norm.content_margin_bottom = 12
	var play_hov := play_norm.duplicate()
	play_hov.bg_color = Color("215641")
	play_hov.border_color = GOLD
	_play.add_theme_stylebox_override("normal", play_norm)
	_play.add_theme_stylebox_override("hover", play_hov)
	_play.add_theme_stylebox_override("focus", play_hov)
	_play.add_theme_color_override("font_color", GREEN)


func _card(parent: Node, compact := false) -> VBoxContainer:
	var panel := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = CARD_BG
	st.border_color = CARD_BORDER
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.content_margin_left = 20
	st.content_margin_right = 20
	st.content_margin_top = 10 if compact else 14
	st.content_margin_bottom = 10 if compact else 14
	panel.add_theme_stylebox_override("panel", st)
	parent.add_child(panel)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 7 if compact else 9)
	panel.add_child(inner)
	return inner


func _label(parent: Node, text: String, font_size: int, color := Color("d2e0df")) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	parent.add_child(result)
	return result


func _button(parent: Node, text: String, action: Callable) -> Button:
	var result := Button.new()
	result.text = text
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.pressed.connect(action)
	parent.add_child(result)
	return result


func _apply_language() -> void:
	_title_sub.text = _t("sub") + ("  ·  STEAM DECK" if _deck else "")
	_src_card_title.text = _t("src_title")
	_source.placeholder_text = _t("src_ph")
	_browse_btn.text = _t("browse")
	_import_saves_btn.text = _t("saves_btn")
	_sep_target_chk.text = _t("sep_target")
	_target.placeholder_text = _t("target_ph")
	_hd_card_title.text = _t("hd_title")
	_hd_pods_chk.text = _t("hd_pods")
	_hd_pods_opt.set_item_text(0, _t("hd_full"))
	_hd_pods_opt.set_item_text(1, _t("hd_lite"))
	_hd_fonts_chk.text = _t("hd_fonts")
	_hd_note.text = _t("hd_note")
	if _steam_card_title:
		_steam_card_title.text = _t("steam_title")
		_steam_shortcut_chk.text = _t("steam_chk")
	_play.text = _t("btn_play")
	_quit.text = _t("btn_quit")
	_lang_btn.text = "DE | EN" if _lang == "de" else "EN | DE"
	_update_source_label()
	_update_status_summary()


func _active_target() -> String:
	if _sep_target_chk and _sep_target_chk.button_pressed and not _target.text.strip_edges().is_empty():
		return _target.text.strip_edges()
	return _root


func _refresh_install_status() -> void:
	if not FileAccess.file_exists(_python):
		return
	var output: Array = []
	var tgt := _active_target()
	if OS.execute(_python, PackedStringArray(["-I", _root.path_join("tools/install_port.py"), "status", "--target", tgt]), output) == 0:
		var parsed = JSON.parse_string("".join(output))
		if parsed is Dictionary:
			_status_state = parsed
			var installed := bool(_status_state.get("installed", false))
			if installed and _source.text.strip_edges().is_empty() and not str(_status_state.get("source", "")).is_empty():
				_source.text = str(_status_state.get("source", ""))
			# Reflect currently installed HD packs only on initial read when UI hasn't overridden them
			var cur_pods := str(_status_state.get("hd_pods", "none"))
			_hd_pods_chk.set_pressed_no_signal(cur_pods in ["full", "lite"])
			_hd_pods_opt.select(1 if cur_pods == "lite" else 0)
			_hd_fonts_chk.set_pressed_no_signal(bool(_status_state.get("hd_fonts", false)))
			if bool(_status_state.get("godot_ready", false)):
				_bar.value = 100
				_done = true
	_update_status_summary()


func _scan() -> void:
	for c in _chips_row.get_children():
		c.queue_free()
	_chips_row.visible = false
	var output: Array = []
	if OS.execute(_python, PackedStringArray(["-I", _root.path_join("tools/install_port.py"), "scan"]), output) != 0:
		return
	var sources = JSON.parse_string("".join(output))
	if not sources is Array or sources.is_empty():
		return
	_label(_chips_row, _t("detected"), 14, MUTED)
	var picked := ""
	for source: Dictionary in sources:
		var p := str(source.get("path", ""))
		var ed := str(source.get("edition", "pc")).to_upper()
		var ok := bool(source.get("supported", false))
		var chip := _button(_chips_row, "%s (%s)" % [ed, "OK" if ok else "!"], func():
			_source.text = p
			_validate_source_now())
		chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		chip.add_theme_font_size_override("font_size", 14)
		_inputs.append(chip)
		if picked.is_empty() and ok:
			picked = p
	_chips_row.visible = true
	if _source.text.is_empty() and not picked.is_empty():
		_source.text = picked
	if not _source.text.is_empty():
		_validate_source_now()


func _on_source_changed(_new_text: String) -> void:
	if _check_timer:
		_check_timer.start()


func _validate_source_now() -> void:
	var p := _source.text.strip_edges()
	if p.is_empty() or not FileAccess.file_exists(_python):
		_source_info = {"supported": false, "assets_ready": false, "edition": "", "missing": []}
		_update_source_label()
		_sync_controls()
		return
	var output: Array = []
	if OS.execute(_python, PackedStringArray(["-I", _root.path_join("tools/install_port.py"), "check", "--source", p]), output) == 0:
		var parsed = JSON.parse_string("".join(output))
		if parsed is Dictionary:
			_source_info = parsed
			if bool(_source_info.get("saves", {}).get("found", false)):
				_import_saves_chk.set_pressed_no_signal(true)
	_update_source_label()
	_sync_controls()


func _update_source_label() -> void:
	var p := _source.text.strip_edges()
	var saves: Dictionary = _source_info.get("saves", {})
	if bool(saves.get("found", false)):
		var names: Array = []
		for prof: Variant in saves.get("profiles", []):
			if prof is Dictionary and not str(prof.get("name", "")).is_empty():
				names.append(str(prof.get("name", "")))
		var desc := ", ".join(names) if not names.is_empty() else "tgfd.dat"
		if bool(saves.get("has_tgfd", false)) and not names.is_empty():
			desc += " + records" if _lang == "en" else " + Rekorde"
		_import_saves_chk.text = _t("saves_found") % desc
	else:
		_import_saves_chk.text = _t("saves_default")

	if p.is_empty():
		_src_valid_lbl.text = _t("src_checking")
		_src_valid_lbl.add_theme_color_override("font_color", MUTED)
		return
	if bool(_source_info.get("supported", false)):
		var ed := str(_source_info.get("edition", "PC")).to_upper()
		_src_valid_lbl.text = _t("src_ok") % ed
		_src_valid_lbl.add_theme_color_override("font_color", GREEN)
	elif bool(_source_info.get("assets_ready", false)):
		var ed := str(_source_info.get("edition", "unknown"))
		_src_valid_lbl.text = _t("src_missing_exe") % ed
		_src_valid_lbl.add_theme_color_override("font_color", AMBER)
	else:
		var miss: Array = _source_info.get("missing", [])
		_src_valid_lbl.text = _t("src_incomplete") % (", ".join(miss) if not miss.is_empty() else "SWEP1RCR.EXE / data")
		_src_valid_lbl.add_theme_color_override("font_color", AMBER)


func _selected_hd_pods() -> String:
	if not _hd_pods_chk.button_pressed:
		return "none"
	return "lite" if _hd_pods_opt.selected == 1 else "full"


func _is_hd_only_delta() -> bool:
	if not bool(_status_state.get("installed", false)) or _sep_target_chk.button_pressed:
		return false
	return (_selected_hd_pods() != str(_status_state.get("hd_pods", "none"))) or (_hd_fonts_chk.button_pressed != bool(_status_state.get("hd_fonts", false)))


func _update_status_summary() -> void:
	var ready := bool(_status_state.get("installed", false)) and bool(_status_state.get("godot_ready", false))
	_badge.text = _t("ready_badge") if ready else _t("setup_badge")
	_badge.add_theme_color_override("font_color", GREEN if ready else GOLD)
	var b_style := _badge_box.get_theme_stylebox("panel") as StyleBoxFlat
	if b_style:
		b_style.border_color = GREEN if ready else CYAN
	if _steam_shortcut_btn:
		var sc: Dictionary = _status_state.get("steam_shortcut", {})
		var sc_ok := bool(sc.get("installed", false))
		_steam_shortcut_btn.text = _t("steam_btn_upd") if sc_ok else _t("steam_btn_add")
		_steam_note.text = _t("steam_note_ok") if sc_ok else _t("steam_note_idle")
		_steam_note.add_theme_color_override("font_color", GREEN if sc_ok else MUTED)
	if _pid < 0 and _last_progress.is_empty():
		if ready:
			var ed := str(_status_state.get("edition", "PC")).to_upper()
			var hp := str(_status_state.get("hd_pods", "none"))
			var hp_str := _t("off") if hp == "none" else hp.capitalize()
			var hf_str := _t("on") if bool(_status_state.get("hd_fonts", false)) else _t("off")
			_status.text = _t("status_ready_tpl") % [ed, hp_str, hf_str, int(_status_state.get("movies", 0))]
			_status.add_theme_color_override("font_color", GREEN)
		else:
			_status.text = _t("status_idle")
			_status.add_theme_color_override("font_color", CYAN)


func _sync_controls() -> void:
	var busy := _pid >= 0
	_hd_pods_opt.disabled = busy or not _hd_pods_chk.button_pressed
	if busy:
		return
	var ready := bool(_status_state.get("installed", false)) and bool(_status_state.get("godot_ready", false))
	_play.disabled = not (ready or _done)
	if _steam_shortcut_btn:
		_steam_shortcut_btn.disabled = not (ready or _done)
	if _is_hd_only_delta():
		_install.text = _t("btn_hd")
	elif ready:
		_install.text = _t("btn_repatch")
	else:
		_install.text = _t("btn_patch")
	_update_status_summary()


func _start() -> void:
	var src := _source.text.strip_edges()
	var hd_only := _is_hd_only_delta()
	if not hd_only and (src.is_empty() or not bool(_source_info.get("supported", false))):
		_status.text = _t("status_need_src")
		_status.add_theme_color_override("font_color", AMBER)
		return
	if _sep_target_chk.button_pressed and _target.text.strip_edges().is_empty():
		_status.text = _t("status_need_tgt")
		_status.add_theme_color_override("font_color", AMBER)
		return

	_progress_path = _root.path_join("installer-logs/progress-%d.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py")])
	var mode := ""
	var start_msg := ""
	if hd_only:
		mode = "hd"
		args.append_array(["hd-update", "--target", _root, "--hd-pods", _selected_hd_pods(), "--progress", _progress_path])
		if _hd_fonts_chk.button_pressed:
			args.append("--hd-fonts")
		if _selected_hd_pods() != "none" and not src.is_empty():
			args.append_array(["--source", src])
		start_msg = _t("status_starting_hd")
	else:
		mode = "install"
		args.append_array(["install", "--source", src, "--godot", OS.get_executable_path(), "--hd-pods", _selected_hd_pods(), "--progress", _progress_path])
		if _sep_target_chk.button_pressed:
			args.append_array(["--target", _target.text.strip_edges()])
		else:
			args.append("--in-place")
		if _hd_fonts_chk.button_pressed:
			args.append("--hd-fonts")
		if _import_saves_chk.button_pressed:
			args.append("--import-saves")
		if _deck:
			args.append("--steam-deck")
		if _show_steam_card() and _steam_shortcut_chk and _steam_shortcut_chk.button_pressed:
			args.append_array(["--add-steam-shortcut", "--close-steam"])
		start_msg = _t("status_starting")

	_spawn_tool(mode, args, start_msg, 2.0)


func _spawn_tool(mode: String, args: PackedStringArray, start_msg: String, initial_pct := 15.0) -> void:
	_last_progress = ""
	_busy_mode = mode
	_status.text = start_msg
	_status.add_theme_color_override("font_color", CYAN)
	_pid = OS.create_process(_python, args, false)
	if _pid < 0:
		_status.text = _t("status_failed")
		_status.add_theme_color_override("font_color", AMBER)
		return
	_done = false
	_bar.value = initial_pct
	_play.disabled = true
	_install.disabled = true
	for item in _inputs:
		if item is LineEdit: item.editable = false
		if item is Control and item is BaseButton: (item as BaseButton).disabled = true


func _process(_dt: float) -> void:
	_frames += 1
	if _shot and _frames == 25:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_shot_path)
		get_tree().quit()
		return
	if _pid < 0:
		return
	if FileAccess.file_exists(_progress_path):
		var progress := FileAccess.get_file_as_string(_progress_path)
		if progress != _last_progress:
			_last_progress = progress
			for line in progress.split("\n", false):
				var event = JSON.parse_string(line)
				if not event is Dictionary: continue
				_status.text = str(event.get("message", ""))
				_bar.value = float(event.get("percent", 0))
				var phase := str(event.get("phase", ""))
				if phase == "error":
					_status.add_theme_color_override("font_color", AMBER)
				else:
					_status.add_theme_color_override("font_color", GREEN if phase == "done" else CYAN)
				_done = phase == "done"
	if not OS.is_process_running(_pid):
		_pid = -1
		_install.disabled = false
		for item in _inputs:
			if item is LineEdit: item.editable = true
			if item is BaseButton: (item as BaseButton).disabled = false
		if not _done and _last_progress.is_empty():
			_status.text = _t("status_failed")
			_status.add_theme_color_override("font_color", AMBER)
		_refresh_install_status()
		_sync_controls()


func _on_import_saves_pressed() -> void:
	var saves: Dictionary = _source_info.get("saves", {})
	if bool(saves.get("found", false)) and not _source.text.strip_edges().is_empty():
		_run_import_saves(_source.text.strip_edges())
		return
	_pick_target = null
	_picker.current_dir = _source.text if DirAccess.dir_exists_absolute(_source.text) else ""
	_picker.popup_centered_ratio(0.78)


func _run_import_saves(folder: String) -> void:
	if _pid >= 0 or not FileAccess.file_exists(_python):
		return
	_progress_path = _root.path_join("installer-logs/progress-%d-saves.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py"),
		"import-saves", "--source", folder, "--progress", _progress_path])
	_spawn_tool("saves", args, _t("saves_default"), 15.0)


func _on_add_steam_pressed() -> void:
	if _pid >= 0 or not FileAccess.file_exists(_python):
		return
	_progress_path = _root.path_join("installer-logs/progress-%d-steam.jsonl" % Time.get_ticks_msec())
	var args := PackedStringArray(["-I", _root.path_join("tools/install_port.py"),
		"steam-shortcut", "--target", _active_target(), "--godot", OS.get_executable_path(), "--close-steam", "--progress", _progress_path])
	_spawn_tool("steam", args, _t("steam_starting"), 20.0)


func _launch() -> void:
	var tgt := _active_target()
	if OS.get_name() == "Windows":
		var exe := tgt.path_join("SWE1R-Godot.exe")
		if FileAccess.file_exists(exe):
			OS.create_process(exe, PackedStringArray(["--play"]), false)
			return
		var bat := tgt.path_join("Play.bat")
		if not FileAccess.file_exists(bat):
			bat = tgt.path_join("Spielen.bat")
		if FileAccess.file_exists(bat):
			OS.create_process("cmd.exe", PackedStringArray(["/c", bat]), false)
			return
		OS.create_process(OS.get_executable_path(), PackedStringArray(["--path", tgt.path_join("game")]), false)
	else:
		var lin_bin := tgt.path_join("SWE1R-Godot")
		if FileAccess.file_exists(lin_bin):
			OS.create_process(lin_bin, PackedStringArray(["--play"]), false)
			return
		var sh := tgt.path_join("Play.sh")
		if not FileAccess.file_exists(sh):
			sh = tgt.path_join("Spielen.sh")
		if FileAccess.file_exists(sh):
			OS.create_process("bash", PackedStringArray([sh]), false)
		else:
			var args := PackedStringArray(["--path", tgt.path_join("game")])
			if _deck:
				args.append_array(["--", "--steam-deck"])
			OS.create_process(OS.get_executable_path(), args, false)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("071019"))
	for i in 48:
		var point := Vector2(fmod(i * 257.13 + 81.0, size.x), fmod(i * 173.9 + 35.0, size.y))
		draw_circle(point, 1.0 if i % 3 else 1.8, Color(0.4, 0.65, 0.7, 0.22))
	draw_rect(Rect2(20, 16, size.x - 40, size.y - 32), Color("0d1a24"))
	draw_rect(Rect2(20, 16, size.x - 40, size.y - 32), CYAN.darkened(0.55), false, 2)
	draw_line(Vector2(36, 14), Vector2(size.x * 0.62, 14), GOLD, 4)
	draw_line(Vector2(size.x * 0.65, size.y - 14), Vector2(size.x - 36, size.y - 14), CYAN, 4)
