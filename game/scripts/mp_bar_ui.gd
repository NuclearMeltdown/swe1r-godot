class_name MpBarUi
extends PcUi
## Authentic Star Wars Episode I: Racer Multiplayer menu overlaid on the live Cantina bar view.
## Uses original PcUi frames, BACK/OK widgets, track-select 10-key tiles, and full EN/DE text.

signal closed
signal subview_changed(sub: int)

enum SubView { HOME, JOIN_CODE, BROWSER, LOBBY }

# Exact palette from original ui_pc.json
const C_TEXT := Color8(183, 245, 255)
const C_FOCUS := Color.WHITE
const C_TITLE := Color8(255, 0, 0)
const C_GOLD := Color8(255, 225, 0)
const C_ORANGE := Color8(255, 125, 0)
const C_GREEN := Color8(80, 255, 100)
const C_RED := Color8(255, 90, 70)
const C_DIM := Color8(130, 165, 175)

const KEYPAD_KEYS := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "DEL", "0", "CLR"]
const RECT_BACK := Rect2(0, 420, 180, 25)
const RECT_OK := Rect2(520, 380, 117, 93)
const MpSessionStateScript := preload("res://scripts/mp_session_state.gd")
const NAV_ACTIONS := [&"ui_accept", &"ui_cancel", &"ui_up", &"ui_down", &"ui_left", &"ui_right"]

var subview := SubView.HOME
var code_input := ""
var browsers_lobbies: Array = []
var browser_error := ""
var browser_loading := false
var browser_sel := 0
var browser_top := 0
var roster_sel := 0
var roster_top := 0

var _focus_id := ""
var _editing_field := ""          # "", "display_name", "lobby_name"
var _edit_buffer := ""
var _copy_toast_t := 0.0
var _browser_refresh_t := 0.0
var _key_flash_id := ""
var _key_flash_t := 0.0
var _items: Array[Dictionary] = []
var _last_action_held := {}
var _input_block_frames := 0


func sync_held_input(block_frames := 2) -> void:
	_input_block_frames = maxi(_input_block_frames, block_frames)
	for a: StringName in NAV_ACTIONS:
		_last_action_held[a] = Input.is_action_pressed(a)


func _init() -> void:
	super._init()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	var mp := _mp()
	if mp:
		mp.state_changed.connect(_on_mp_changed)
		mp.kicked_or_closed.connect(_on_kicked_or_closed)
	if not OnlineSession.lobbies_loaded.is_connected(_on_lobbies_loaded):
		OnlineSession.lobbies_loaded.connect(_on_lobbies_loaded)
	if not Controls.language_changed.is_connected(_on_language_changed):
		Controls.language_changed.connect(_on_language_changed)
	set_subview(SubView.LOBBY if OnlineSession.in_room() else SubView.HOME)
	sync_held_input(2)


func set_subview(s: int) -> void:
	subview = s
	_editing_field = ""
	_edit_buffer = ""
	_focus_id = ""
	if subview == SubView.JOIN_CODE:
		code_input = ""
	elif subview == SubView.BROWSER:
		_refresh_browser()
	_rebuild_items()
	if not _items.is_empty():
		_focus_id = _default_focus()
	sync_held_input(2)
	subview_changed.emit(subview)
	queue_redraw()


func _mp() -> MpSessionStateScript:
	return OnlineSession.mp as MpSessionStateScript if OnlineSession else null


func _on_language_changed(_lang: String) -> void:
	_rebuild_items()
	queue_redraw()


func _on_mp_changed() -> void:
	var mp := _mp()
	if mp == null:
		return
	if mp.phase == mp.Phase.BAR_LOBBY and subview != SubView.LOBBY:
		set_subview(SubView.LOBBY)
	elif mp.phase == mp.Phase.IDLE and subview == SubView.LOBBY:
		set_subview(SubView.HOME)
	_rebuild_items()
	queue_redraw()


func _on_kicked_or_closed(reason: String) -> void:
	set_subview(SubView.HOME)
	timed_message(reason, 3.0)


func _on_lobbies_loaded(lobbies: Array, err: String) -> void:
	browser_loading = false
	browsers_lobbies = lobbies.duplicate(true)
	browser_error = err
	browser_sel = clampi(browser_sel, 0, maxi(browsers_lobbies.size() - 1, 0))
	browser_top = clampi(browser_top, 0, maxi(browsers_lobbies.size() - 7, 0))
	_rebuild_items()
	queue_redraw()


func _refresh_browser() -> void:
	browser_loading = true
	browser_error = ""
	_browser_refresh_t = 5.0
	OnlineSession.fetch_public_lobbies()
	queue_redraw()


func _process(dt: float) -> void:
	if not visible:
		return
	_blink = fmod(_blink + dt, 1.0)
	if _msg_t > 0.0:
		_msg_t -= dt
	if _copy_toast_t > 0.0:
		_copy_toast_t = maxf(_copy_toast_t - dt, 0.0)
	if _key_flash_t > 0.0:
		_key_flash_t = maxf(_key_flash_t - dt, 0.0)
		if _key_flash_t <= 0.0:
			_key_flash_id = ""
	if subview == SubView.BROWSER and not browser_loading:
		_browser_refresh_t -= dt
		if _browser_refresh_t <= 0.0:
			_refresh_browser()
	if _input_block_frames > 0:
		_input_block_frames -= 1
		for a: StringName in NAV_ACTIONS:
			_last_action_held[a] = Input.is_action_pressed(a)
		queue_redraw()
		return
	_poll_navigation()
	queue_redraw()


func _poll_navigation() -> void:
	var up := _just_pressed("ui_up")
	var down := _just_pressed("ui_down")
	var left := _just_pressed("ui_left")
	var right := _just_pressed("ui_right")
	var acc := _just_pressed("ui_accept")
	var can := _just_pressed("ui_cancel")
	if _editing_field != "":
		if acc:
			_commit_edit()
		elif can:
			_cancel_edit()
		return
	if up:
		_navigate(Vector2.UP)
	elif down:
		_navigate(Vector2.DOWN)
	elif left:
		_handle_lr(-1)
	elif right:
		_handle_lr(1)
	elif acc:
		_activate_item(_focus_id)
	elif can:
		_handle_back()


func _just_pressed(action: StringName) -> bool:
	var down := Input.is_action_pressed(action)
	var was: bool = _last_action_held.get(action, false)
	_last_action_held[action] = down
	return down and not was


func _handle_lr(d: int) -> void:
	var item := _find_item(_focus_id)
	if item.get("kind") == "stepper":
		if item.get("enabled", true):
			_step_item(_focus_id, d)
		else:
			sound.emit(0x4b)
		return
	_navigate(Vector2.RIGHT if d > 0 else Vector2.LEFT)


func _handle_back() -> void:
	sound.emit(0x4d)
	match subview:
		SubView.HOME:
			closed.emit()
		SubView.JOIN_CODE:
			if not code_input.is_empty():
				code_input = code_input.left(-1)
				_rebuild_items()
			else:
				set_subview(SubView.HOME)
		SubView.BROWSER:
			set_subview(SubView.HOME)
		SubView.LOBBY:
			var mp := _mp()
			if mp:
				mp.leave_room()
			set_subview(SubView.HOME)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _input_block_frames > 0 and not (event is InputEventMouseMotion):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_mouse = (event.position - _ui_off()) / _ui_scale()
		if _editing_field == "":
			var hit := _hit_at(_mouse)
			if not hit.is_empty() and hit != _focus_id:
				_focus_id = hit
				sound.emit(0x58)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_mouse = (event.position - _ui_off()) / _ui_scale()
			var hit := _hit_at(_mouse)
			if _editing_field != "" and hit != _editing_field:
				_commit_edit()
			if not hit.is_empty():
				_focus_id = hit
				_click_item(hit, _mouse, event.double_click)
				get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_back()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var step := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
			if subview == SubView.BROWSER and not browsers_lobbies.is_empty():
				browser_sel = clampi(browser_sel + step, 0, browsers_lobbies.size() - 1)
				_ensure_browser_visible()
				sound.emit(0x58)
				get_viewport().set_input_as_handled()
			elif subview == SubView.LOBBY:
				var mp := _mp()
				if mp and not mp.members.is_empty():
					roster_sel = clampi(roster_sel + step, 0, mp.members.size() - 1)
					_ensure_roster_visible(mp.members.size())
					sound.emit(0x58)
					get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed:
		if _editing_field != "":
			_handle_text_key(event)
			get_viewport().set_input_as_handled()
			return
		if subview == SubView.JOIN_CODE:
			if _handle_keypad_key(event):
				get_viewport().set_input_as_handled()
				return


func _handle_text_key(event: InputEventKey) -> void:
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		_commit_edit()
		return
	if event.keycode == KEY_ESCAPE:
		_cancel_edit()
		return
	if event.keycode == KEY_BACKSPACE:
		_edit_buffer = _edit_buffer.left(-1)
		sound.emit(0x58)
		return
	var max_len := 20 if _editing_field == "display_name" else 32
	if event.unicode >= 0x20 and event.unicode < 0x100 and _edit_buffer.length() < max_len:
		_edit_buffer += char(event.unicode)
		sound.emit(0x58)


func _handle_keypad_key(event: InputEventKey) -> bool:
	var digit := ""
	if event.keycode >= KEY_0 and event.keycode <= KEY_9:
		digit = str(event.keycode - KEY_0)
	elif event.keycode >= KEY_KP_0 and event.keycode <= KEY_KP_9:
		digit = str(event.keycode - KEY_KP_0)
	elif event.unicode >= 0x30 and event.unicode <= 0x39:
		digit = char(event.unicode)
	if not digit.is_empty():
		press_keypad_token(digit)
		return true
	if event.keycode == KEY_BACKSPACE:
		press_keypad_token("DEL")
		return true
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		if code_input.length() == 6:
			press_keypad_token("OK")
			return true
	if event.is_command_or_control_pressed() and event.keycode == KEY_V:
		var clip := DisplayServer.clipboard_get()
		for ch in clip:
			if ch >= "0" and ch <= "9" and code_input.length() < 6:
				code_input += ch
		_rebuild_items()
		if code_input.length() == 6:
			_focus_id = "btn_ok"
		sound.emit(0x54)
		return true
	return false


func press_keypad_token(token: String) -> void:
	if token == "DEL":
		if not code_input.is_empty():
			code_input = code_input.left(-1)
			sound.emit(0x4d)
		else:
			sound.emit(0x4b)
		_flash_key("key_DEL")
		_rebuild_items()
		return
	if token == "CLR":
		if not code_input.is_empty():
			code_input = ""
			sound.emit(0x4d)
		else:
			sound.emit(0x4b)
		_flash_key("key_CLR")
		_rebuild_items()
		return
	if token == "OK":
		_flash_key("btn_ok")
		if code_input.length() == 6:
			sound.emit(0x54)
			var mp := _mp()
			if mp:
				var err: int = mp.guest_join_code(code_input)
				if err != OK:
					sound.emit(0x4b)
		else:
			sound.emit(0x4b)
			timed_message(Ui320.own("ENTER 6 DIGITS", "BITTE 6 ZIFFERN EINGEBEN"), 1.8)
		return
	if token.length() == 1 and token >= "0" and token <= "9":
		_flash_key("key_" + token)
		if code_input.length() < 6:
			code_input += token
			sound.emit(0x54)
			_rebuild_items()
			if code_input.length() == 6:
				_focus_id = "btn_ok"
		else:
			sound.emit(0x4b)


func _flash_key(id: String) -> void:
	_key_flash_id = id
	_key_flash_t = 0.16


func _begin_edit(field_id: String) -> void:
	var mp := _mp()
	if field_id == "lobby_name" and (mp == null or not mp.is_host()):
		sound.emit(0x4b)
		return
	_editing_field = field_id
	if field_id == "display_name":
		_edit_buffer = GameState.mp_display_name
	elif field_id == "lobby_name":
		_edit_buffer = mp.lobby_name if mp else GameState.mp_lobby_name
	sound.emit(0x54)


func _commit_edit() -> void:
	var mp := _mp()
	if _editing_field == "display_name":
		if mp:
			mp.set_local_display_name(_edit_buffer)
		else:
			var clean := _edit_buffer.strip_edges().substr(0, 20)
			GameState.mp_display_name = clean if not clean.is_empty() else "Pilot"
			GameState.save_mp_prefs()
		sound.emit(0x54)
	elif _editing_field == "lobby_name":
		if mp and mp.is_host():
			mp.set_lobby_name(_edit_buffer)
		sound.emit(0x54)
	_editing_field = ""
	_edit_buffer = ""


func _cancel_edit() -> void:
	_editing_field = ""
	_edit_buffer = ""
	sound.emit(0x4d)


func _default_focus() -> String:
	match subview:
		SubView.HOME: return "btn_host"
		SubView.JOIN_CODE: return "key_1"
		SubView.BROWSER: return "browser_list"
		SubView.LOBBY: return "btn_ok"
	return ""


func _rebuild_items() -> void:
	_items.clear()
	var mp := _mp()
	var host: bool = mp != null and mp.is_host()
	match subview:
		SubView.HOME:
			_add_item("display_name", Rect2(170, 134, 300, 40), "edit", true)
			_add_item("btn_host", Rect2(150, 204, 340, 24), "btn_large", true)
			_add_item("btn_join_code", Rect2(150, 248, 340, 24), "btn_large", true)
			_add_item("btn_browser", Rect2(150, 292, 340, 24), "btn_large", true)
			_add_item("btn_back", RECT_BACK, "btn_back", true)
		SubView.JOIN_CODE:
			var kx0 := 222.0
			var ky0 := 166.0
			for idx in KEYPAD_KEYS.size():
				var col := idx % 3
				var row := idx / 3
				var token: String = KEYPAD_KEYS[idx]
				var r := Rect2(kx0 + col * 70.0, ky0 + row * 48.0, 56.0, 42.0)
				_add_item("key_" + token, r, "keypad", true, {"token": token})
			_add_item("btn_back", RECT_BACK, "btn_back", true)
			_add_item("btn_ok", RECT_OK, "btn_ok", code_input.length() == 6)
		SubView.BROWSER:
			_add_item("browser_list", Rect2(50, 108, 540, 242), "browser_list", true)
			_add_item("btn_back", RECT_BACK, "btn_back", true)
			_add_item("btn_refresh", Rect2(220, 420, 200, 24), "btn_large", true)
			_add_item("btn_ok", RECT_OK, "btn_ok", not browsers_lobbies.is_empty())
		SubView.LOBBY:
			_add_item("lobby_name", Rect2(28, 36, 268, 40), "edit", host)
			var can_copy := not OnlineSession.room_code.is_empty()
			_add_item("btn_hide_code", Rect2(304, 54, 102, 22), "btn_small", can_copy)
			_add_item("btn_copy_code", Rect2(410, 54, 84, 22), "btn_small", can_copy)
			_add_item("btn_rotate_code", Rect2(498, 54, 106, 22), "btn_small", host)
			_add_item("roster_list", Rect2(36, 158, 284, 154), "roster_list", true)
			if host:
				var kickable := _selected_kick_peer_id() != ""
				_add_item("btn_kick", Rect2(204, 322, 114, 22), "btn_small", kickable)
			_add_item("opt_public", Rect2(356, 133, 246, 24), "check", host)
			_add_item("opt_upgrade", Rect2(356, 158, 246, 24), "stepper", host)
			var balanced := mp == null or String(mp.settings.get("stats_mode", GameState.MP_STATS_BALANCED)) != GameState.MP_STATS_IDENTICAL
			_add_item("opt_stats_mode", Rect2(356, 183, 246, 24), "stepper", host)
			_add_item("opt_base_pod", Rect2(356, 208, 246, 24), "stepper", host and not balanced)
			_add_item("opt_laps", Rect2(356, 233, 246, 24), "stepper", host)
			_add_item("opt_bots", Rect2(356, 258, 246, 24), "check", host)
			var bots_on := mp != null and bool(mp.settings.get("bots", true))
			_add_item("opt_ai_speed", Rect2(356, 283, 246, 24), "stepper", host and bots_on)
			_add_item("opt_hardcore", Rect2(356, 308, 246, 24), "check", host)
			_add_item("opt_mirror", Rect2(356, 333, 246, 24), "check", host)
			_add_item("btn_back", RECT_BACK, "btn_back", true)
			var can_solo: bool = host and mp != null and mp.members.size() == 1 and bots_on
			if can_solo:
				_add_item("btn_solo", Rect2(220, 420, 200, 24), "btn_large", true)
			_add_item("btn_ok", RECT_OK, "btn_ok", true)


func _add_item(id: String, rect: Rect2, kind: String, enabled: bool, data := {}) -> void:
	_items.append({"id": id, "rect": rect, "kind": kind, "enabled": enabled, "data": data})


func _find_item(id: String) -> Dictionary:
	for it in _items:
		if it.id == id:
			return it
	return {}


func _effective_rect(it: Dictionary) -> Rect2:
	var r: Rect2 = it.rect
	if it.id == "btn_back":
		return Rect2(r.position + Vector2(-_side_margin(), 0.0), r.size)
	if it.id == "btn_ok":
		return Rect2(r.position + Vector2(_side_margin(), 0.0), r.size)
	return r


func _hit_at(p: Vector2) -> String:
	for it in _items:
		if _effective_rect(it).has_point(p):
			return it.id
	return ""


func _navigate(dir: Vector2) -> void:
	var cur_item := _find_item(_focus_id)
	var cur := _effective_rect(cur_item).get_center() if not cur_item.is_empty() else Vector2(PW * 0.5, 0.0)
	if subview == SubView.BROWSER and _focus_id == "browser_list":
		if dir == Vector2.UP and browser_sel > 0:
			browser_sel -= 1
			_ensure_browser_visible()
			sound.emit(0x58)
			return
		elif dir == Vector2.DOWN and browser_sel < browsers_lobbies.size() - 1:
			browser_sel += 1
			_ensure_browser_visible()
			sound.emit(0x58)
			return
	elif subview == SubView.LOBBY and _focus_id == "roster_list":
		var mp := _mp()
		var n: int = mp.members.size() if mp else 0
		if dir == Vector2.UP and roster_sel > 0:
			roster_sel -= 1
			_ensure_roster_visible(n)
			_rebuild_items()
			sound.emit(0x58)
			return
		elif dir == Vector2.DOWN and roster_sel < n - 1:
			roster_sel += 1
			_ensure_roster_visible(n)
			_rebuild_items()
			sound.emit(0x58)
			return
	var best := ""
	var best_score := INF
	for it in _items:
		if it.id == _focus_id or not bool(it.get("enabled", true)):
			continue
		var d := _effective_rect(it).get_center() - cur
		var along := d.dot(dir)
		if along <= 2.0:
			continue
		var score := along + absf(d.dot(Vector2(dir.y, dir.x))) * 2.0
		if score < best_score:
			best_score = score
			best = it.id
	if not best.is_empty():
		_focus_id = best
		sound.emit(0x58)


func _click_item(id: String, pos: Vector2, double_click := false) -> void:
	var item := _find_item(id)
	if item.is_empty():
		return
	var kind: String = item.kind
	if kind == "browser_list":
		if browsers_lobbies.is_empty():
			return
		var idx := clampi(browser_top + int((pos.y - 110.0) / 32.0), 0, browsers_lobbies.size() - 1)
		browser_sel = idx
		_ensure_browser_visible()
		_rebuild_items()
		sound.emit(0x58)
		if double_click:
			_activate_item("btn_ok")
		return
	if kind == "roster_list":
		var mp := _mp()
		if mp == null or mp.members.is_empty():
			return
		var idx := clampi(roster_top + int((pos.y - 158.0) / 22.0), 0, mp.members.size() - 1)
		roster_sel = idx
		_ensure_roster_visible(mp.members.size())
		_rebuild_items()
		sound.emit(0x58)
		return
	if kind == "stepper":
		if not bool(item.get("enabled", true)):
			sound.emit(0x4b)
			return
		var r: Rect2 = item.rect
		var minus_r := Rect2(r.end.x - 122, r.position.y - 2, 24, r.size.y + 4)
		var plus_r := Rect2(r.end.x - 24, r.position.y - 2, 24, r.size.y + 4)
		if minus_r.has_point(pos):
			_step_item(id, -1)
		else:
			_step_item(id, 1 if plus_r.has_point(pos) or pos.x >= r.end.x - 70 else -1)
		return
	_activate_item(id)


func _step_item(id: String, d: int) -> void:
	var mp := _mp()
	if mp == null or not mp.is_host():
		sound.emit(0x4b)
		return
	match id:
		"opt_upgrade":
			var nxt := clampi(int(mp.settings.upgrade_level) + d, 0, 5)
			if nxt != int(mp.settings.upgrade_level):
				mp.set_setting("upgrade_level", nxt)
				sound.emit(0x58)
			else:
				sound.emit(0x4b)
		"opt_stats_mode":
			var cur_m := String(mp.settings.get("stats_mode", GameState.MP_STATS_BALANCED))
			mp.set_setting("stats_mode", GameState.MP_STATS_IDENTICAL if cur_m != GameState.MP_STATS_IDENTICAL else GameState.MP_STATS_BALANCED)
			sound.emit(0x58)
		"opt_base_pod":
			var bp := wrapi(int(mp.settings.get("base_pilot", 0)) + d, 0, 23)
			mp.set_setting("base_pilot", bp)
			sound.emit(0x58)
		"opt_laps":
			mp.set_setting("laps", wrapi(int(mp.settings.laps) - 1 + d, 0, 5) + 1)
			sound.emit(0x58)
		"opt_ai_speed":
			mp.set_setting("ai_speed", wrapi(int(mp.settings.ai_speed) + d, 0, 4))
			sound.emit(0x58)


func _activate_item(id: String) -> void:
	var item := _find_item(id)
	if item.is_empty():
		return
	if not bool(item.get("enabled", true)):
		sound.emit(0x4b)
		return
	var mp := _mp()
	if item.kind == "keypad":
		press_keypad_token(String(item.data.token))
		return
	match id:
		"display_name", "lobby_name":
			_begin_edit(id)
		"btn_host":
			sound.emit(0x54)
			if mp:
				var err: int = mp.host_create_lobby()
				if err != OK:
					sound.emit(0x4b)
		"btn_join_code":
			sound.emit(0x54)
			set_subview(SubView.JOIN_CODE)
		"btn_browser":
			sound.emit(0x54)
			set_subview(SubView.BROWSER)
		"btn_refresh":
			sound.emit(0x54)
			_refresh_browser()
		"btn_ok":
			match subview:
				SubView.JOIN_CODE:
					press_keypad_token("OK")
				SubView.BROWSER:
					if browser_sel >= 0 and browser_sel < browsers_lobbies.size():
						sound.emit(0x54)
						var rid := String(browsers_lobbies[browser_sel].get("room_id", ""))
						if mp and not rid.is_empty():
							var err: int = mp.guest_join_public(rid)
							if err != OK:
								sound.emit(0x4b)
				SubView.LOBBY:
					sound.emit(0x54)
					if mp:
						mp.toggle_local_ready()
		"btn_hide_code":
			sound.emit(0x54)
			if mp:
				mp.set_code_hidden(not mp.code_hidden)
		"btn_copy_code":
			if not OnlineSession.room_code.is_empty():
				DisplayServer.clipboard_set(OnlineSession.room_code)
				_copy_toast_t = 1.6
				sound.emit(0x54)
		"btn_rotate_code":
			sound.emit(0x54)
			OnlineSession.rotate_room_code()
		"btn_kick":
			var target := _selected_kick_peer_id()
			if not target.is_empty():
				sound.emit(0x54)
				OnlineSession.kick_peer(target)
		"opt_public":
			sound.emit(0x54)
			if mp:
				mp.set_public(not mp.is_public)
		"opt_bots":
			sound.emit(0x54)
			if mp:
				mp.set_setting("bots", not bool(mp.settings.bots))
		"opt_hardcore":
			sound.emit(0x54)
			if mp:
				mp.set_setting("hardcore", not bool(mp.settings.hardcore))
		"opt_mirror":
			sound.emit(0x54)
			if mp:
				mp.set_setting("mirror", not bool(mp.settings.mirror))
		"opt_upgrade", "opt_stats_mode", "opt_base_pod", "opt_laps", "opt_ai_speed":
			_step_item(id, 1)
		"btn_solo":
			sound.emit(0x54)
			if mp:
				mp.host_start_solo_with_bots()
		"btn_back":
			_handle_back()


func _selected_kick_peer_id() -> String:
	var mp := _mp()
	if mp == null or not mp.is_host():
		return ""
	var ids: Array = mp.sorted_member_ids()
	if roster_sel < 0 or roster_sel >= ids.size():
		return ""
	var pid := String(ids[roster_sel])
	return "" if pid == "host" else pid


func _ensure_browser_visible() -> void:
	if browser_sel < browser_top:
		browser_top = browser_sel
	elif browser_sel >= browser_top + 7:
		browser_top = browser_sel - 6


func _ensure_roster_visible(total: int) -> void:
	if roster_sel < roster_top:
		roster_top = roster_sel
	elif roster_sel >= roster_top + 7:
		roster_top = roster_sel - 6
	roster_top = clampi(roster_top, 0, maxi(total - 7, 0))


# --- Authentic Star Wars Episode I: Racer Helpers ---

static func _strip_tags(s: String) -> String:
	var i := 0
	while i + 1 < s.length() and s[i] == "~":
		if (s[i + 1] == "f" or s[i + 1] == "F") and i + 2 < s.length():
			i += 3
		else:
			i += 2
	return s.substr(i)


static func _plain(key: String) -> String:
	return _strip_tags(Ui320.t(key)).strip_edges()


func _fit_text(s: String, max_w: float, font_slot: int, from_end := false) -> String:
	var fd := _font(font_slot)
	var pad := 4.0 if font_slot == 6 else 0.0
	if float(string_width(s, fd)) + pad <= max_w:
		return s
	var out := s
	while not out.is_empty() and float(string_width(out, fd)) + pad > max_w:
		out = out.substr(1) if from_end else out.left(-1)
	return out


func _draw() -> void:
	var k := Vector2.ONE * _ui_scale()
	draw_set_transform(_ui_off())
	match subview:
		SubView.HOME: _draw_home(k)
		SubView.JOIN_CODE: _draw_join_code(k)
		SubView.BROWSER: _draw_browser(k)
		SubView.LOBBY: _draw_lobby(k)
	if _msg_t > 0.0 and not _msg.is_empty():
		_text640(320, 444, "~c~s" + _msg, C_GOLD, 0, k)


func _draw_title_bar(x0: float, y0: float, w: float, title: String, k: Vector2) -> void:
	var x1 := x0 + w - 1
	var cap_w := 34.0
	_draw_widget_sprite(_spr("background", int(x0), int(y0), int(x1), int(y0 + 37), 0x30000, [0, 0, 0, 130]), Vector2.ZERO, false, k)
	_draw_widget_sprite(_spr("undrline_tab", int(x0), int(y0), int(x0 + cap_w - 1), int(y0 + 37), 0x30000), Vector2.ZERO, false, k)
	_draw_widget_sprite(_spr("undrline_mid_strch", int(x0 + cap_w), int(y0), int(x1 - cap_w), int(y0 + 37), 0x30000), Vector2.ZERO, false, k)
	_draw_widget_sprite(_spr("undrline_tab", int(x1 - cap_w + 1), int(y0), int(x1), int(y0 + 37), 0x430000), Vector2.ZERO, false, k)
	var fitted := _fit_text(title, w - cap_w * 2.0 - 12.0, 6)
	_text640(x0 + cap_w + 6.0, y0 + 8.0, "~s" + fitted, C_TITLE, 6, k)


func _draw_frame_panel(r: Rect2, k: Vector2) -> void:
	for s: Dictionary in PcUi._panel_sprites(int(r.position.x), int(r.position.y), int(r.end.x) - 1, int(r.end.y) - 1):
		_draw_widget_sprite(s, Vector2.ZERO, false, k)


func _draw_edit_box(id: String, r: Rect2, value: String, enabled: bool, k: Vector2) -> void:
	var l := int(r.position.x)
	var t := int(r.position.y)
	var ri := int(r.end.x) - 1
	var b := int(r.end.y) - 1
	var sprites := [
		_spr("background", l + 24, t + 4, ri - 24, b - 4, 0x30000, [0, 0, 0, 150]),
		_spr("sml_edit_box_corner", l, t, l + 23, t + 15, 0x230000),
		_spr("sml_edit_box_bottom", l + 24, t, ri - 24, t + 15, 0x230000),
		_spr("sml_edit_box_corner", ri - 23, t, ri, t + 15, 0x630000),
		_spr("sml_edit_box_left", l, t + 16, l + 23, b - 16, 0x30000),
		_spr("sml_edit_box_left", ri - 23, t + 16, ri, b - 16, 0x430000),
		_spr("sml_edit_box_corner", l, b - 15, l + 23, b, 0x30000),
		_spr("sml_edit_box_bottom", l + 24, b - 15, ri - 24, b, 0x30000),
		_spr("sml_edit_box_corner", ri - 23, b - 15, ri, b, 0x430000),
	]
	for s in sprites:
		_draw_widget_sprite(s, Vector2.ZERO, not enabled, k)
	var editing := _editing_field == id
	var focused := _focus_id == id
	if editing or focused:
		_draw_select_frame(l + 10, ri - 10, t + 8, Vector2.ZERO, k)
	var shown := _edit_buffer if editing else value
	var cursor := "_" if editing and _blink < 0.5 else ""
	var col := C_FOCUS if editing else (C_GOLD if focused else C_TEXT)
	var fitted := _fit_text(shown + cursor, r.size.x - 56.0, 6, editing)
	_text640(l + 28, float(t) + 10.0, "~s" + fitted, col, 6, k)


func _draw_back_btn(k: Vector2) -> void:
	var focused := _focus_id == "btn_back"
	var off := Vector2(-_side_margin(), 0.0)
	var mod := Color(1, 1, 1, randi_range(100, 255) / 255.0) if focused else Color.WHITE
	var rect_arr := [int(RECT_BACK.position.x), int(RECT_BACK.position.y), int(RECT_BACK.end.x) - 1, int(RECT_BACK.end.y) - 1]
	var sp: Array = []
	if focused:
		sp = _cap_sprites(rect_arr, [0x7db, 0x7dc, 0x7dd], -14, S_MIRROR_Y)
	else:
		sp = [
			_spr("settings_btnback_end", rect_arr[0], rect_arr[1], rect_arr[0] + 127, rect_arr[1] + 63, 0x230000),
			_spr("settings_btn_strch_end", rect_arr[0] + 128, rect_arr[1], rect_arr[2] - 32, rect_arr[1] + 63, 0x230000),
			_spr("settings_btn_end2", rect_arr[2] - 31, rect_arr[1], rect_arr[2], rect_arr[1] + 63, 0x630000),
		]
		for s in sp:
			s.pos = [0, -14]
	for s: Dictionary in sp:
		_draw_widget_sprite(s, off, false, k, mod)
	var label := _plain("M371")
	var fd := _font(6)
	var w := string_width(label, fd)
	var x := int(roundf(106.0 - float(w + 2) * 0.5))
	var y := 423
	_text640(float(x) + off.x, float(y) + off.y, "~s" + label, C_FOCUS if focused else C_TEXT, 6, k)


func _draw_ok_btn(label: String, enabled: bool, k: Vector2, label_col := Color.WHITE) -> void:
	var focused := _focus_id == "btn_ok" and enabled
	var off := Vector2(_side_margin(), 0.0)
	var mod := Color(1, 1, 1, randi_range(100, 255) / 255.0) if focused else Color.WHITE
	var s := _spr("ok_button", int(RECT_OK.position.x), int(RECT_OK.position.y), int(RECT_OK.end.x), int(RECT_OK.end.y), 0x30000)
	_draw_widget_sprite(s, off, not enabled, k, mod)
	var col := C_FOCUS if focused else (label_col if label_col != Color.WHITE else C_TEXT)
	if not enabled:
		col.a = 100.0 / 255.0
	var font := 6 if _strip_tags(label).length() <= 3 else 0
	var fd := _font(font)
	var w := string_width(label, fd)
	var x := int(roundf(577.5 - float(w + (2 if font == 6 else 0)) * 0.5))
	var y := 416 if font == 6 else 422
	_text640(float(x) + off.x, float(y) + off.y, label, col, font, k)


func _draw_btn(id: String, r: Rect2, label: String, kind: String, enabled: bool, k: Vector2, accent := Color.WHITE) -> void:
	var focused := _focus_id == id and enabled
	var mod := Color(1, 1, 1, randi_range(100, 255) / 255.0) if focused else Color.WHITE
	var rect_arr := [int(r.position.x), int(r.position.y), int(r.end.x) - 1, int(r.end.y) - 1]
	var sp: Array = []
	var font := 6
	if kind == "btn_small":
		font = 4
		sp = _cap_sprites(rect_arr, [0x7d6, 0x7d7, 0x7d6] if focused else [0x7d4, 0x7d5, 0x7d4], -7)
	else:
		sp = _cap_sprites(rect_arr, [0x7d2, 0x7d3, 0x7d2] if focused else [0x7d0, 0x7d1, 0x7d0], -20)
	for s: Dictionary in sp:
		_draw_widget_sprite(s, Vector2.ZERO, not enabled, k, mod)
	var col := C_FOCUS if focused else (accent if accent != Color.WHITE and enabled else C_TEXT)
	if not enabled:
		col.a = 100.0 / 255.0
	var fd := _font(font)
	var w := string_width(label, fd)
	var pad_x := 2.0 if font == 6 else 0.0
	var x := int(roundf(r.position.x + (r.size.x - float(w) - pad_x) * 0.5))
	var y := int(r.position.y) + (2 if font == 6 else 8)
	_text640(float(x), float(y), "~s" + label, col, font, k)


func _draw_checkbox_row(id: String, r: Rect2, label: String, is_on: bool, enabled: bool, k: Vector2, val_label := "") -> void:
	var l := int(r.position.x)
	var t := int(r.position.y)
	var ri := int(r.end.x) - 1
	var b := int(r.end.y) - 1
	_draw_widget_sprite(_spr("background", l, t + 2, ri, b - 2, 0x30000, [0, 0, 0, 115]), Vector2.ZERO, false, k)
	_draw_widget_sprite(_spr("sml_undrline_tab", l, t, l + 25, t + 25, 0x30000), Vector2.ZERO, not enabled, k)
	_draw_widget_sprite(_spr("sml_undrline_strch", l + 26, t, ri - 30, t + 25, 0x30000), Vector2.ZERO, not enabled, k)
	var focused := _focus_id == id
	if focused:
		_draw_select_frame(l - 4, ri + 4, t - 2, Vector2.ZERO, k)
	var col := C_FOCUS if focused else C_TEXT
	if not enabled:
		col.a = 0.48
	_text640(l + 28, float(t) + 8.5, "~s" + label, col, 4, k)
	if not val_label.is_empty():
		var vcol := C_GREEN if is_on else C_DIM
		if not enabled:
			vcol.a = 0.48
		_text640(ri - 38, float(t) + 8.5, "~r~s" + val_label, vcol, 4, k)
	_draw_widget_sprite({
		"tex": "tiny_box_selected" if is_on else "tiny_box",
		"rect": [ri - 31, t - 2, ri + 1, t + 23],
		"pos": [0, 0],
		"flag": "30000",
		"rgba": [255, 255, 255, 255],
	}, Vector2.ZERO, not enabled, k)


func _draw_stepper_row(id: String, r: Rect2, label: String, value_str: String, enabled: bool, k: Vector2) -> void:
	var l := int(r.position.x)
	var t := int(r.position.y)
	var ri := int(r.end.x) - 1
	var b := int(r.end.y) - 1
	_draw_widget_sprite(_spr("background", l, t + 2, ri, b - 2, 0x30000, [0, 0, 0, 115]), Vector2.ZERO, false, k)
	_draw_widget_sprite(_spr("sml_undrline_tab", l, t, l + 25, t + 25, 0x30000), Vector2.ZERO, not enabled, k)
	_draw_widget_sprite(_spr("sml_undrline_strch", l + 26, t, ri - 4, t + 25, 0x30000), Vector2.ZERO, not enabled, k)
	var focused := _focus_id == id
	if focused:
		_draw_select_frame(l - 4, ri + 4, t - 2, Vector2.ZERO, k)
	var col := C_FOCUS if focused else C_TEXT
	if not enabled:
		col.a = 0.48
	_text640(l + 28, float(t) + 8.5, "~s" + label, col, 4, k)
	var mx := ri - 118
	var px := ri - 18
	var ay := t + 2
	_draw_widget_sprite(_spr("slider_minus", mx, ay, mx + 17, ay + 17, 0x30000), Vector2.ZERO, not enabled, k)
	_draw_widget_sprite(_spr("slider_plus", px, ay, px + 17, ay + 17, 0x30000), Vector2.ZERO, not enabled, k)
	var vcol := C_GOLD if focused else C_TEXT
	if not enabled:
		vcol.a = 0.48
	_text640((mx + 18 + px) * 0.5, float(t) + 8.5, "~c~s" + value_str, vcol, 4, k)


func _draw_track_tile(r: Rect2, fill_tex: int, lit: bool, tint: Color, k: Vector2) -> void:
	var t_fill := Ui320.texture(fill_tex)
	if t_fill:
		draw_texture_rect(t_fill, Rect2(r.position * k, r.size * k), false, tint)
	var border_id := 96 if lit else 97
	var t_border := Ui320.texture(border_id)
	if t_border:
		var margin := 5.0 if lit else 2.0
		var bd := Rect2((r.position - Vector2.ONE * margin) * k, (r.size + Vector2.ONE * (margin * 2.0)) * k)
		var bcol := Color(C_FOCUS, randi_range(165, 255) / 255.0) if lit else Color(C_TEXT, 0.72)
		draw_texture_rect(t_border, bd, false, bcol)


func _draw_tile_digit(r: Rect2, digit: String, col: Color, k: Vector2) -> void:
	const SC := 1.25
	var c := r.get_center()
	_draw_text((c.x - 0.5) / SC, c.y / SC - 4.5, col, "~F2~c~s" + digit, k * (2.0 * SC))


func _draw_home(k: Vector2) -> void:
	var mp := _mp()
	_draw_title_bar(300, 22, 300, _plain("M519"), k)
	_text640(320, 106, "~c~s" + _plain("M399"), C_TEXT, 6, k)
	_draw_edit_box("display_name", Rect2(170, 134, 300, 40), GameState.mp_display_name, true, k)
	_draw_btn("btn_host", Rect2(150, 204, 340, 24), _plain("M395"), "btn_large", true, k)
	_draw_btn("btn_join_code", Rect2(150, 248, 340, 24), _plain("M396"), "btn_large", true, k)
	_draw_btn("btn_browser", Rect2(150, 292, 340, 24), Ui320.own("Public Lobbies", "Öffentliche Lobbies"), "btn_large", true, k)
	_draw_back_btn(k)
	if mp and not mp.status_text.is_empty():
		var lines := _wrap(mp.status_text, 440.0, 4)
		for i in mini(lines.size(), 2):
			_text640(320, 342 + i * 16, "~c~s" + lines[i], C_GOLD, 4, k)


func _draw_join_code(k: Vector2) -> void:
	var mp := _mp()
	_draw_title_bar(300, 22, 300, _plain("M402"), k)
	_draw_frame_panel(Rect2(150, 68, 340, 340), k)
	_text640(320, 86, "~c~s" + Ui320.own("6-DIGIT LOBBY CODE", "6-STELLIGER LOBBY-CODE"), C_ORANGE, 4, k)

	# 6 track-tile code slots (grouped 3 + 3 like XXX XXX)
	var slot_x0 := 188.0
	for i in 6:
		var gx := slot_x0 + i * 42.0 + (12.0 if i >= 3 else 0.0)
		var sr := Rect2(gx, 104, 36, 46)
		var is_cur := i == code_input.length() or (code_input.length() == 6 and i == 5)
		var filled := i < code_input.length()
		_draw_track_tile(sr, 95, is_cur or filled, Color(0.95, 1.0, 1.0, 0.94) if filled else Color(0.55, 0.72, 0.72, 0.75), k)
		if filled:
			_draw_tile_digit(sr, code_input[i], C_FOCUS, k)
		elif i == code_input.length() and _blink < 0.5:
			draw_rect(Rect2(Vector2(sr.get_center().x - 8, sr.get_center().y + 10) * k, Vector2(16, 3) * k), C_TEXT)

	# 10-Key Track-Tile Numpad
	for it in _items:
		if it.kind != "keypad":
			continue
		var r: Rect2 = it.rect
		var token: String = it.data.token
		var lit: bool = _focus_id == String(it.id) or _key_flash_id == String(it.id)
		_draw_track_tile(r, 95, lit, Color(0.9, 0.96, 0.98, 0.92), k)
		if token.length() == 1:
			_draw_tile_digit(r, token, C_FOCUS if lit else C_TEXT, k)
		else:
			var tcol := C_GOLD if lit else C_RED
			_text640(r.get_center().x, r.get_center().y - 3.5, "~c~s" + token, tcol, 0, k)

	_draw_back_btn(k)
	_draw_ok_btn(Ui320.t("M372"), code_input.length() == 6, k)
	if mp and not mp.status_text.is_empty():
		var lines := _wrap(mp.status_text, 300.0, 4)
		for i in mini(lines.size(), 2):
			_text640(320, 362 + i * 14, "~c~s" + lines[i], C_GOLD, 4, k)


func _draw_browser(k: Vector2) -> void:
	_draw_title_bar(300, 22, 300, Ui320.own("Public Lobbies", "Öffentliche Lobbies"), k)
	_draw_frame_panel(Rect2(44, 70, 552, 310), k)
	_text640(68, 90, "~sLOBBY", C_ORANGE, 4, k)
	_text640(274, 90, "~sHOST", C_ORANGE, 4, k)
	_text640(400, 90, "~s" + Ui320.own("PLAYERS", "SPIELER"), C_ORANGE, 4, k)
	_text640(464, 90, "~s" + Ui320.own("LEVEL / MODE", "STUFE / MODUS"), C_ORANGE, 4, k)
	draw_line(Vector2(62, 106) * k, Vector2(578, 106) * k, Color(C_TEXT, 0.45), maxf(1.0, k.x))

	if not browser_error.is_empty():
		_text640(320, 210, "~c~s" + browser_error, C_RED, 0, k)
	elif browser_loading and browsers_lobbies.is_empty():
		_text640(320, 210, "~c~s" + Ui320.own("Searching public lobbies...", "Suche öffentliche Lobbies..."), C_TEXT, 0, k)
	elif browsers_lobbies.is_empty():
		_text640(320, 206, "~c~s" + Ui320.own("No public lobbies found", "Keine öffentlichen Lobbies aktiv"), C_DIM, 0, k)
		_text640(320, 232, "~c~s" + Ui320.own("Host a lobby and enable Public", "Lobby erstellen und Öffentlich aktivieren"), C_DIM, 4, k)
	else:
		var visible_count := mini(7, browsers_lobbies.size() - browser_top)
		for row_i in visible_count:
			var idx := browser_top + row_i
			var lb: Dictionary = browsers_lobbies[idx]
			var y := 112.0 + row_i * 32.0
			var selected := idx == browser_sel
			if selected:
				_draw_select_frame(58, 580, int(y) - 6, Vector2.ZERO, k)
			var col := C_FOCUS if selected else C_TEXT
			var s: Dictionary = lb.get("settings", {})
			var lv := clampi(int(s.get("upgrade_level", 3)), 0, 5)
			var laps := clampi(int(s.get("laps", 3)), 1, 5)
			var tags := "%s%d / %d%s" % [Ui320.own("LV.", "ST."), lv, laps, Ui320.own("L", "R")]
			if String(s.get("stats_mode", GameState.MP_STATS_BALANCED)) == GameState.MP_STATS_IDENTICAL:
				tags += " / FP"
			if bool(s.get("hardcore", false)):
				tags += " / HC"
			if bool(s.get("mirror", false)):
				tags += Ui320.own(" / MIR", " / SP")
			_text640(68, y + 4, "~s" + _fit_text(String(lb.get("lobby_name", "Lobby")), 198.0, 4), col, 4, k)
			_text640(274, y + 4, "~s" + _fit_text(String(lb.get("host_name", "Host")), 118.0, 4), col, 4, k)
			_text640(416, y + 4, "~s%d/%d" % [int(lb.get("players", 1)), int(lb.get("max_players", 12))], C_GOLD if selected else col, 4, k)
			_text640(464, y + 4, "~s" + tags, C_FOCUS if selected else C_DIM, 4, k)

	_draw_back_btn(k)
	_draw_btn("btn_refresh", Rect2(220, 420, 200, 24), Ui320.own("Refresh", "Aktualisieren"), "btn_large", true, k)
	_draw_ok_btn(Ui320.t("M372"), not browsers_lobbies.is_empty(), k)


func _draw_lobby(k: Vector2) -> void:
	var mp := _mp()
	if mp == null:
		return
	var host: bool = mp.is_host()
	var can_copy := not OnlineSession.room_code.is_empty()

	# Top Lobby Bar (subtle backdrop, matching original uncluttered top spacing)
	_draw_widget_sprite(_spr("background", 24, 12, 616, 86, 0x30000, [0, 0, 0, 145]), Vector2.ZERO, false, k)
	_text640(32, 18, "~s" + Ui320.own("LOBBY NAME", "LOBBYNAME") + ("" if host else " (HOST)"), C_ORANGE, 4, k)
	_draw_edit_box("lobby_name", Rect2(28, 36, 268, 40), mp.lobby_name, host, k)

	_text640(306, 24, "~s" + Ui320.own("LOBBY CODE:", "LOBBY-CODE:"), C_ORANGE, 4, k)
	var code_str := OnlineSession.room_code
	if code_str.is_empty():
		_text640(404, 17, "~s" + Ui320.own("PUBLIC", "ÖFFENTLICH"), C_GREEN, 6, k)
	elif mp.code_hidden:
		for i in 6:
			var px := 406.0 + i * 16.0 + (8.0 if i >= 3 else 0.0)
			draw_rect(Rect2(Vector2(px, 20) * k, Vector2(11, 14) * k), Color(0.18, 0.42, 0.48, 0.9))
			draw_rect(Rect2(Vector2(px, 20) * k, Vector2(11, 14) * k), C_TEXT, false, maxf(1.0, k.x))
	else:
		_text640(404, 17, "~s%s %s" % [code_str.substr(0, 3), code_str.substr(3, 3)], C_GOLD, 6, k)
	if _copy_toast_t > 0.0:
		_text640(604, 24, "~r~s" + Ui320.own("COPIED!", "KOPIERT!"), C_GREEN, 4, k)

	var hide_label := Ui320.own("SHOW", "ZEIGEN") if mp.code_hidden else Ui320.own("HIDE", "VERBERGEN")
	_draw_btn("btn_hide_code", Rect2(304, 54, 102, 22), hide_label, "btn_small", can_copy, k)
	_draw_btn("btn_copy_code", Rect2(410, 54, 84, 22), Ui320.own("COPY", "KOPIEREN"), "btn_small", can_copy, k)
	_draw_btn("btn_rotate_code", Rect2(498, 54, 106, 22), Ui320.own("NEW CODE", "NEUER CODE"), "btn_small", host, k)

	# Left Panel: Player Roster + Ping + Ready + Boot
	_draw_frame_panel(Rect2(20, 96, 314, 280), k)
	var ids: Array = mp.sorted_member_ids()
	_text640(38, 116, "~s" + Ui320.own("RACERS (%d/12)", "SPIELER (%d/12)") % ids.size(), C_ORANGE, 4, k)
	_text640(38, 136, "~s" + Ui320.own("NAME", "NAME"), C_TEXT, 4, k)
	_text640(198, 136, "~sPING", C_TEXT, 4, k)
	_text640(258, 136, "~sSTATUS", C_TEXT, 4, k)
	draw_line(Vector2(36, 150) * k, Vector2(318, 150) * k, Color(C_TEXT, 0.45), maxf(1.0, k.x))

	var visible_rows := mini(7, ids.size() - roster_top)
	for i in visible_rows:
		var idx := roster_top + i
		var pid := String(ids[idx])
		var m: Dictionary = mp.members[pid]
		var y := 158.0 + i * 22.0
		var is_sel := idx == roster_sel and (_focus_id == "roster_list" or _focus_id == "btn_kick")
		if is_sel:
			_draw_select_frame(34, 318, int(y) - 6, Vector2.ZERO, k)
		var mine: bool = pid == mp.local_id()
		var ncol := C_GOLD if mine else C_TEXT
		_text640(38, y + 4, "~s" + _fit_text(String(m.name), 152.0, 4), ncol, 4, k)
		var ping_ms := OnlineSession.ping_of(pid)
		var pstr := "HOST" if pid == "host" else ("--" if ping_ms < 0 else "%d MS" % ping_ms)
		var pcol := C_GOLD if pid == "host" else _ping_color(ping_ms)
		_text640(198, y + 4, "~s" + pstr, pcol, 4, k)
		var rdy := bool(m.ready)
		var rstr := Ui320.own("READY", "BEREIT") if rdy else Ui320.own("WAITING", "WARTET")
		_text640(258, y + 4, "~s" + rstr, C_GREEN if rdy else C_DIM, 4, k)

	if host:
		var kick_ok := not _selected_kick_peer_id().is_empty()
		_draw_btn("btn_kick", Rect2(204, 322, 114, 22), _plain("M421"), "btn_small", kick_ok, k, C_RED if kick_ok else C_TEXT)

	# Right Panel: Host Race Options
	_draw_frame_panel(Rect2(338, 96, 282, 280), k)
	_text640(358, 114, "~s" + Ui320.own("LOBBY OPTIONS", "LOBBY-OPTIONEN"), C_ORANGE, 4, k)
	draw_line(Vector2(356, 129) * k, Vector2(602, 129) * k, Color(C_TEXT, 0.45), maxf(1.0, k.x))

	var s: Dictionary = mp.settings
	var lv := clampi(int(s.upgrade_level), 0, 5)
	var mode := String(s.get("stats_mode", GameState.MP_STATS_BALANCED))
	var is_fairplay := mode == GameState.MP_STATS_IDENTICAL
	var base_p := clampi(int(s.get("base_pilot", 0)), 0, 22)
	var kmh := GameState.mp_upgrade_speed_kmh(lv, mode, base_p)
	_draw_checkbox_row("opt_public", Rect2(356, 133, 246, 24), Ui320.own("Public", "Öffentlich"), mp.is_public, host, k)
	_draw_stepper_row("opt_upgrade", Rect2(356, 158, 246, 24), "Upgrade", "%s%d (%d)" % [Ui320.own("Lv.", "St."), lv, kmh], host, k)
	var mode_str := "Fairplay" if is_fairplay else Ui320.own("Balanced", "Ausgegl.")
	_draw_stepper_row("opt_stats_mode", Rect2(356, 183, 246, 24), Ui320.own("Pod Stats", "Pod-Werte"), mode_str, host, k)
	var base_str := _fit_text(GameState.mp_short_pilot_name(base_p), 80.0, 4) if is_fairplay else _fit_text(Ui320.own("Pod-Own", "Pod-Eigen"), 80.0, 4)
	_draw_stepper_row("opt_base_pod", Rect2(356, 208, 246, 24), Ui320.own("Base Pod", "Basis-Pod"), base_str, host and is_fairplay, k)
	_draw_stepper_row("opt_laps", Rect2(356, 233, 246, 24), _plain("M414"), str(int(s.laps)), host, k)
	var bots_on := bool(s.bots)
	_draw_checkbox_row("opt_bots", Rect2(356, 258, 246, 24), Ui320.own("AI Racers", "KI-Gegner"), bots_on, host, k, Ui320.own("MAX 12", "BIS 12") if bots_on else "")
	var spd_txt := _plain(GameState.ai_speed_key(clampi(int(s.ai_speed), 0, 3)))
	_draw_stepper_row("opt_ai_speed", Rect2(356, 283, 246, 24), Ui320.own("AI Speed", "KI-Tempo"), spd_txt, host and bots_on, k)
	_draw_checkbox_row("opt_hardcore", Rect2(356, 308, 246, 24), "Hardcore", bool(s.hardcore), host, k)
	var mirror_lbl := _plain("T655").trim_suffix(":").strip_edges()
	_draw_checkbox_row("opt_mirror", Rect2(356, 333, 246, 24), mirror_lbl, bool(s.mirror), host, k)

	# Bottom Actions + Countdown Banner
	if mp.ready_countdown >= 0.0:
		var secs := ceili(maxf(mp.ready_countdown, 0.0))
		_text640(320, 388, "~c~s" + Ui320.own("All ready - heading to Holo Table in %d...", "Alle bereit - zum Holo-Tisch in %d...") % secs, C_GREEN, 4, k)
	elif host and ids.size() < 2:
		var msg := Ui320.own("Share code or enable Public", "Code teilen oder Öffentlich aktivieren") if bots_on else Ui320.own("Need 2+ racers or enable AI", "Mind. 2 Spieler oder KI aktivieren")
		_text640(320, 388, "~c~s" + msg, C_TEXT, 4, k)

	_draw_back_btn(k)
	if host and ids.size() == 1 and bots_on:
		_draw_btn("btn_solo", Rect2(220, 420, 200, 24), Ui320.own("Solo + AI", "Solo + KI"), "btn_large", true, k, C_GOLD)
	var mine_ready := bool(mp.local_member().get("ready", false))
	var ready_tag := Ui320.own("READY!", "BEREIT!") if mine_ready else Ui320.own("READY", "BEREIT")
	_text640(514.0 + _side_margin(), 422.0, "~r~s" + ready_tag, C_GREEN if mine_ready else C_GOLD, 0, k)
	_draw_ok_btn(Ui320.t("M372"), true, k, C_GREEN if mine_ready else C_GOLD)


static func _ping_color(ms: int) -> Color:
	if ms < 0:
		return C_DIM
	if ms < 60:
		return C_GREEN
	if ms < 130:
		return C_GOLD
	return C_RED
