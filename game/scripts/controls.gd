extends Node
signal language_changed(language: String)
signal audio_language_changed(language: String)
signal hd_models_changed(enabled: bool)
## Registers the input map in code so it stays readable and versionable, and keeps the player's
## settings (video, audio, bindings) in user://settings.cfg. Without that file nothing is touched.

const SETTINGS := "user://settings.cfg"
enum {KEY, BUTTON, AXIS}   # binding kinds

const KEYS := {
	"throttle": [KEY_W],
	"brake": [KEY_S],
	"steer_left": [KEY_A, KEY_LEFT],
	"steer_right": [KEY_D, KEY_RIGHT],
	"boost": [KEY_SPACE],
	"repair": [KEY_R],
	"taunt": [KEY_T],              # double-tap in a race; Sebulba also fires the flamejet
	"slide": [KEY_CTRL],
	"roll_left": [KEY_Z], "roll_right": [KEY_X],   # our default keys; the original's table not decoded
	"nose_down": [KEY_SHIFT, KEY_UP],
	"nose_up": [KEY_ALT, KEY_DOWN],
	"respawn": [],                 # debug 'Snap' only; --test/--debug rebinds Backspace
	"camera": [KEY_C],
	"hud_mode": [KEY_TAB],      # input bit 0x40, CycleHudMode 0x45e1a0; PC key not decoded
	"look_back": [KEY_Q],       # input bit 0x8; our default key, the original's table not decoded
	"screenshot": [KEY_F12],
	"free_left": [], "free_right": [], "free_up": [], "free_down": [],   # our free look, right stick
}

const PAD_BUTTONS := {
	"throttle": [],
	"brake": [],
	"boost": [JOY_BUTTON_A],
	"repair": [JOY_BUTTON_X],
	"taunt": [JOY_BUTTON_RIGHT_STICK],
	"slide": [JOY_BUTTON_LEFT_STICK],
	"roll_left": [JOY_BUTTON_LEFT_SHOULDER],
	"roll_right": [JOY_BUTTON_RIGHT_SHOULDER],
	"respawn": [],
	"camera": [JOY_BUTTON_Y],
	"hud_mode": [JOY_BUTTON_DPAD_DOWN],
	"look_back": [JOY_BUTTON_B],
}

const PAD_AXES := [
	["steer_left", JOY_AXIS_LEFT_X, -1.0],
	["steer_right", JOY_AXIS_LEFT_X, 1.0],
	["nose_down", JOY_AXIS_LEFT_Y, -1.0],     # stick forward tips the nose down, like Up on the keys
	["nose_up", JOY_AXIS_LEFT_Y, 1.0],
	["throttle", JOY_AXIS_TRIGGER_RIGHT, 1.0],
	["brake", JOY_AXIS_TRIGGER_LEFT, 1.0],
	["free_left", JOY_AXIS_RIGHT_X, -1.0],
	["free_right", JOY_AXIS_RIGHT_X, 1.0],
	["free_up", JOY_AXIS_RIGHT_Y, -1.0],
	["free_down", JOY_AXIS_RIGHT_Y, 1.0],
]

## Fixed pad buttons on top of Godot's ui actions (which come with keys only): A accepts,
## B goes back, START pauses the race like Escape.
const PAD_UI := {"ui_accept": JOY_BUTTON_A, "ui_cancel": JOY_BUTTON_B, "pause": JOY_BUTTON_START}
const PAD_VERSION := 3   # new defaults follow the user's Xbox layout; keep existing custom bindings

## Actions shown in the port's binding table; respawn and screenshot stay fixed.
const BINDABLE := ["camera", "brake", "throttle", "boost", "slide", "repair",
		"nose_up", "steer_left", "steer_right", "nose_down", "look_back", "roll_left", "roll_right", "taunt", "hud_mode"]
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1280, 800), Vector2i(1366, 768), Vector2i(1600, 900),
		Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)]
const FPS_CAPS := [0, 30, 60, 90, 120, 144, 165, 240]
const ASPECT_MODES := ["AUTO", "4:3", "16:9", "21:9", "16:10"]
const QUALITY_MODES := ["STEAM DECK", "BALANCED", "HIGH"]
const TEX_FILTERS := ["PIXELATED", "SMOOTH", "SHARP"]
const BLOOM_LEVELS := [0, 25, 50, 75, 100, 125, 150]
const MOTION_BLUR_MODES := ["OFF", "LOW", "MEDIUM", "HIGH"]
const PAD_PRESETS := ["FREE LOOK", "ROLL STICK"]
const MOUSE_HIDE_DELAY := 3.0
const DEFAULT_RES := Vector2i(1600, 900)
const PAD_NAMES := {JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_BACK: "BACK",
		JOY_BUTTON_START: "START", JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
		JOY_BUTTON_DPAD_UP: "UP", JOY_BUTTON_DPAD_DOWN: "DOWN", JOY_BUTTON_DPAD_LEFT: "LEFT",
		JOY_BUTTON_DPAD_RIGHT: "RIGHT", JOY_BUTTON_GUIDE: "GUIDE"}
const PAD_NAMES_PS := {JOY_BUTTON_A: "CROSS", JOY_BUTTON_B: "CIRCLE", JOY_BUTTON_X: "SQUARE", JOY_BUTTON_Y: "TRIANGLE",
		JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", JOY_BUTTON_BACK: "CREATE",
		JOY_BUTTON_START: "OPTIONS", JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
		JOY_BUTTON_DPAD_UP: "UP", JOY_BUTTON_DPAD_DOWN: "DOWN", JOY_BUTTON_DPAD_LEFT: "LEFT",
		JOY_BUTTON_DPAD_RIGHT: "RIGHT", JOY_BUTTON_GUIDE: "PS",
		JOY_BUTTON_MISC1: "MUTE", JOY_BUTTON_TOUCHPAD: "TOUCHPAD"}
const AXIS_NAMES := ["LS LEFT", "LS RIGHT", "LS UP", "LS DOWN", "RS LEFT", "RS RIGHT", "RS UP",
		"RS DOWN", "LT", "LT", "RT", "RT"]   # by axis * 2 + (value > 0)
const AXIS_NAMES_PS := ["LS LEFT", "LS RIGHT", "LS UP", "LS DOWN", "RS LEFT", "RS RIGHT", "RS UP",
		"RS DOWN", "L2", "L2", "R2", "R2"]
const PAD_LIGHT_MENU := Color(0.10, 0.52, 0.96)
static var _active_pad_device := -1

## The original's audio page (defaults 0x422100: effects 0xe1, music 0xc8 of 255); spatial and
## doppler are on here, the original starts with 3D off. Master is ours (the Master bus).
const DEFAULT_AUDIO := {on = true, master = 100, sfx = 88, music = 78, gain = 100, hires = true, voices = true,
		race_music = 1, spatial = true, doppler = true}   # race_music: 0 off, 1 original, 2 duel

var resolution := Vector2i.ZERO  # 3D render resolution; ZERO = the window's own
var fullscreen := false          # a borderless window over the whole screen
var window_size := DEFAULT_RES   # the window's size when not fullscreen
var vsync := true
var fps_cap := 60               # 0 = unlimited
var lensflare := true
var aspect_mode := 0           # AUTO follows the window; fixed modes preserve their ratio with bars
var graphics_quality := 1
var texture_filter := 2          # 0 PIXELATED, 1 SMOOTH, 2 SHARP
var bloom := 100                 # HDR glow intensity % (0..150)
var motion_blur := 1             # 0 OFF, 1 LOW, 2 MEDIUM, 3 HIGH (Vulkan Forward+ Compute POST_SKY)
var cockpit_comfort := false     # Motion-sickness stabilization for cockpit camera (false = dynamic swinging cockpit)
var rumble := true
var hd_models := true
var hd_ui := true
var audio := DEFAULT_AUDIO.duplicate()
var language := "en"
var audio_language := "en"
const LANGUAGE_LABELS := {
	"en": "ENGLISH",
	"de": "DEUTSCH",
	"fr": "FRANÇAIS",
	"es": "ESPAÑOL",
	"it": "ITALIANO",
}


var debug_bindings := false
var _ready_done := false
var _rumble_pulses: Array[Dictionary] = []
var _rumble_cont: Dictionary = {}
var _rumble_active := false
var _mouse_idle := 0.0
var _mouse_hidden := false
var _pad_light_rgb := Vector3i(-1, -1, -1)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	debug_bindings = OS.get_cmdline_user_args().has("--debug") or OS.get_cmdline_user_args().has("--test")
	var sys_lang := OS.get_locale_language().left(2).to_lower()
	language = sys_lang if Ui320.available_languages().has(sys_lang) else "en"
	audio_language = sys_lang if Sfx.available_audio_languages().has(sys_lang) else "en"
	_apply_window_icon()
	_apply_window_title()
	get_window().title_changed.connect(_apply_window_title)
	for action in KEYS:
		_ensure(action)
	_ensure("pause")
	InputMap.action_add_event("pause", key(KEY_ESCAPE))
	for action in PAD_UI:
		InputMap.action_add_event(action, pad_button(PAD_UI[action]))
	default_bindings(false)
	default_bindings(true)
	for bus in ["Voice", "Sfx3D"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	_attach_audio_dynamics(0, -3.0, -7.0, 3.5, 2000.0, 160.0, -1.0)
	_attach_audio_dynamics(AudioServer.get_bus_index("Sfx3D"), -3.0, -9.0, 3.5, 1500.0, 140.0, -1.5)
	get_window().size_changed.connect(_render_scale)
	if OS.get_environment("SteamDeck") == "1" or OS.get_cmdline_user_args().has("--steam-deck"):
		fullscreen = true
		window_size = Vector2i(1280, 800)
		fps_cap = 90
		aspect_mode = 4
		graphics_quality = 0
		motion_blur = 0
	_load()
	set_language(language)
	set_audio_language(audio_language)
	# Explicit launch options override the saved video values for this run, without saving them.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--language="):
			set_language(arg.trim_prefix("--language=").to_lower())
		if arg.begins_with("--audio-language="):
			set_audio_language(arg.trim_prefix("--audio-language=").to_lower())
		if arg.begins_with("--window="):
			var dimensions := arg.trim_prefix("--window=").split("x")
			if dimensions.size() == 2 and dimensions[0].is_valid_int() and dimensions[1].is_valid_int():
				window_size = Vector2i(clampi(dimensions[0].to_int(), 640, 7680), clampi(dimensions[1].to_int(), 480, 4320))
				fullscreen = false
				get_window().mode = Window.MODE_WINDOWED
				get_window().size = window_size
		if arg.begins_with("--quality="):
			var quality := QUALITY_MODES.find(arg.trim_prefix("--quality=").replace("-", " ").to_upper())
			if quality >= 0: graphics_quality = quality
		if arg.begins_with("--tex-filter="):
			var tf := TEX_FILTERS.find(arg.trim_prefix("--tex-filter=").to_upper())
			if tf >= 0: texture_filter = tf
		if arg.begins_with("--bloom=") and arg.trim_prefix("--bloom=").is_valid_int():
			bloom = clampi(arg.trim_prefix("--bloom=").to_int(), 0, 150)
		if arg.begins_with("--motion-blur="):
			var mb := MOTION_BLUR_MODES.find(arg.trim_prefix("--motion-blur=").to_upper())
			if mb >= 0: motion_blur = mb
		if arg == "--cockpit-comfort": cockpit_comfort = true
		if arg == "--no-cockpit-comfort": cockpit_comfort = false
		if arg.begins_with("--fps=") and arg.trim_prefix("--fps=").is_valid_int():
			fps_cap = clampi(arg.trim_prefix("--fps=").to_int(), 0, 1000)
		if arg == "--no-vsync": vsync = false
		if arg.begins_with("--aspect="):
			var aspect := ASPECT_MODES.find(arg.trim_prefix("--aspect=").to_upper())
			if aspect >= 0: aspect_mode = aspect
		if arg == "--no-hd":
			hd_models = false
			hd_ui = false
		if arg == "--no-hd-models": hd_models = false
		if arg == "--no-hd-ui": hd_ui = false
	apply_hd()
	apply_video.call_deferred()
	_apply_window_title.call_deferred()
	reset_pad_light.call_deferred()


## Puts the default keys (pad false) or controller bindings (pad true) back.
func default_bindings(pad: bool) -> void:
	for action in KEYS:
		for e: InputEvent in InputMap.action_get_events(action):
			if (kind_of(e) != KEY) == pad:
				InputMap.action_erase_event(action, e)
	if pad:
		for action in PAD_BUTTONS:
			for b in PAD_BUTTONS[action]:
				InputMap.action_add_event(action, pad_button(b))
		for a in PAD_AXES:
			InputMap.action_add_event(a[0], pad_axis(a[1], a[2]))
	else:
		for action in KEYS:
			for code in KEYS[action]:
				InputMap.action_add_event(action, key(code))
	if debug_bindings:
		# Original 'Snap' debug command only; a release build has no respawn key.
		if pad:
			InputMap.action_add_event("respawn", pad_button(JOY_BUTTON_BACK))
		else:
			InputMap.action_add_event("respawn", key(KEY_BACKSPACE))


## Applies a named controller preset while keeping all non-conflicting pad bindings clean.
## Preset 0 ("FREE LOOK"): LB/RB = Roll Left/Right, Right Stick = Free-Look.
## Preset 1 ("ROLL STICK"): Right Stick X = Roll Left/Right, LB/RB freed for Look Left/Right (+ Back).
func apply_pad_preset(preset: int) -> void:
	default_bindings(true)
	if preset == 1:
		set_binding("roll_left", BUTTON, -1, null)
		set_binding("roll_right", BUTTON, -1, null)
		set_binding("roll_left", AXIS, -1, pad_axis(JOY_AXIS_RIGHT_X, -1.0))
		set_binding("roll_right", AXIS, -1, pad_axis(JOY_AXIS_RIGHT_X, 1.0))


func _matches_roll_buttons_default() -> bool:
	var bl := bindings("roll_left", BUTTON)
	var br := bindings("roll_right", BUTTON)
	return bl.size() == 1 and bl[0].button_index == JOY_BUTTON_LEFT_SHOULDER \
			and br.size() == 1 and br[0].button_index == JOY_BUTTON_RIGHT_SHOULDER \
			and bindings("roll_left", AXIS).is_empty() and bindings("roll_right", AXIS).is_empty()


func _matches_roll_stick_preset() -> bool:
	var al := bindings("roll_left", AXIS)
	var ar := bindings("roll_right", AXIS)
	return al.size() == 1 and al[0].axis == JOY_AXIS_RIGHT_X and al[0].axis_value < 0.0 \
			and ar.size() == 1 and ar[0].axis == JOY_AXIS_RIGHT_X and ar[0].axis_value > 0.0 \
			and bindings("roll_left", BUTTON).is_empty() and bindings("roll_right", BUTTON).is_empty()


func pad_preset() -> int:
	for a in PAD_BUTTONS:
		if a in ["roll_left", "roll_right", "respawn"]:
			continue
		var cur_b := bindings(a, BUTTON)
		var def_b: Array = PAD_BUTTONS[a]
		if cur_b.size() != def_b.size():
			return -1
		for idx in def_b.size():
			if cur_b[idx].button_index != def_b[idx]:
				return -1
	if _matches_roll_buttons_default():
		return 0
	if _matches_roll_stick_preset():
		return 1
	return -1


static func kind_of(e: InputEvent) -> int:
	return KEY if e is InputEventKey else BUTTON if e is InputEventJoypadButton else AXIS


func bindings(action: String, kind: int) -> Array:
	return InputMap.action_get_events(action).filter(func(e: InputEvent) -> bool:
		return kind_of(e) == kind)


## Binds e to action in slot (−1: as its only binding of that kind; e null clears the slot);
## any other action loses e.
func set_binding(action: String, kind: int, slot: int, e: InputEvent) -> void:
	if e:
		for a in BINDABLE:
			for o: InputEvent in bindings(a, kind):
				if o.is_match(e, true):
					InputMap.action_erase_event(a, o)
	var cur := bindings(action, kind)
	for o in cur:
		InputMap.action_erase_event(action, o)
	if slot < 0:
		cur = [e]
	elif slot < cur.size():
		cur[slot] = e
	else:
		cur.append(e)
	for o in cur:
		if o:
			InputMap.action_add_event(action, o)


static func key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.physical_keycode = code as Key
	return k


static func pad_button(b: int) -> InputEventJoypadButton:
	var jb := InputEventJoypadButton.new()
	jb.button_index = b as JoyButton
	return jb


static func pad_axis(axis: int, sign_: float) -> InputEventJoypadMotion:
	var m := InputEventJoypadMotion.new()
	m.axis = axis as JoyAxis
	m.axis_value = signf(sign_)
	return m


static func _parse_usb_id(v: Variant) -> int:
	if v is int:
		return int(v)
	var s := str(v).strip_edges().to_lower()
	if s == "":
		return 0
	if s.begins_with("0x"):
		return s.hex_to_int()
	if s.length() == 4 and s.begins_with("0") and s.is_valid_hex_number(false):
		return ("0x" + s).hex_to_int()
	if s.is_valid_int():
		return s.to_int()
	if s.is_valid_hex_number(false):
		return ("0x" + s).hex_to_int()
	return 0


static func pad_style_for(joy_name: String, info: Dictionary = {}) -> String:
	var vid := _parse_usb_id(info.get("vendor_id", 0))
	var pid := _parse_usb_id(info.get("product_id", 0))
	if vid == 0x054c:
		if pid in [0x0ce6, 0x0df2]:
			return "ds5"
		if pid in [0x05c4, 0x09cc, 0x0ba0]:
			return "ps4"
	var low := joy_name.to_lower()
	if "dualsense" in low or "ps5" in low:
		return "ds5"
	if "dualshock" in low or "ps4" in low or "sony" in low or "wireless controller" in low:
		return "ps4"
	return "xbox"


static func active_pad_style() -> String:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return "xbox"
	var dev := _active_pad_device if pads.has(_active_pad_device) else pads[0]
	return pad_style_for(Input.get_joy_name(dev), Input.get_joy_info(dev))


static func is_playstation_pad() -> bool:
	return active_pad_style() != "xbox"


static func event_name(e: InputEvent, style: String = "") -> String:
	if e is InputEventKey:
		var code := DisplayServer.keyboard_get_keycode_from_physical(e.physical_keycode)
		return OS.get_keycode_string(code if code else e.physical_keycode).to_upper()
	var st := style if style != "" else active_pad_style()
	var is_ps := st in ["ds5", "ps4"]
	if e is InputEventJoypadButton:
		if is_ps:
			if st == "ps4" and e.button_index == JOY_BUTTON_BACK:
				return "SHARE"
			return PAD_NAMES_PS.get(e.button_index, PAD_NAMES.get(e.button_index, "B%d" % e.button_index))
		return PAD_NAMES.get(e.button_index, "B%d" % e.button_index)
	if e is InputEventJoypadMotion:
		var i: int = e.axis * 2 + int(e.axis_value > 0.0)
		var arr := AXIS_NAMES_PS if is_ps else AXIS_NAMES
		return arr[i] if i < arr.size() else "AXIS %d" % e.axis
	return ""


## swrRace_UpdatePlayerControl 0x46bec0: `swrRace_ThrottleInput` is the analog throttle axis;
## a deflected axis sets swrScore.flag bit 8. Keyboard throttle is digital and clears it.
static func throttle_axis_active() -> bool:
	var axes: Array[int] = []
	for e in InputMap.action_get_events("throttle"):
		if e is InputEventJoypadMotion:
			axes.append(e.axis)
	if axes.is_empty():
		return false
	for pad in Input.get_connected_joypads():
		for axis in axes:
			if absf(Input.get_joy_axis(pad, axis)) > 0.2:
				return true
	return false


## ZERO (the window's own), then the render resolutions up to the screen's.
func resolutions() -> Array:
	var screen := DisplayServer.screen_get_size()
	return [Vector2i.ZERO] + RESOLUTIONS.filter(func(r: Vector2i) -> bool: return r.y <= screen.y)


func apply_video() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = fps_cap
	var q := clampi(graphics_quality, 0, 2)
	RenderingServer.global_shader_parameter_set("n64_tex_filter", clampi(texture_filter, 0, TEX_FILTERS.size() - 1))
	RenderingServer.global_shader_parameter_set("n64_fx_quality", q)
	var w := get_window()
	if aspect_mode == 0:
		w.content_scale_size = Vector2i.ZERO
		w.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	else:
		var ratios := [0.0, 4.0 / 3.0, 16.0 / 9.0, 21.0 / 9.0, 16.0 / 10.0]
		w.content_scale_size = Vector2i(roundi(900.0 * ratios[clampi(aspect_mode, 1, ratios.size() - 1)]), 900)
		w.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	w.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]
	w.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096][q], false)
	RenderingServer.directional_soft_shadow_filter_set_quality([
		RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	][q])
	var scene := get_tree().current_scene
	if scene:
		Scenery.apply_quality(scene)
		Scenery.apply_bloom(scene)
	if fullscreen:
		w.mode = Window.MODE_FULLSCREEN   # borderless, not exclusive
	elif w.mode != Window.MODE_WINDOWED:
		var size := window_size   # leaving fullscreen reports the screen's size first
		w.mode = Window.MODE_WINDOWED
		w.size = size
		w.move_to_center()
	_render_scale()
	_apply_window_icon()
	_apply_window_title()


func _apply_window_title() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_title(str(ProjectSettings.get_setting("application/config/name", "Episode One Racer")))


func _apply_window_icon() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if OS.get_name() == "Windows":
		var ico_path := DataPaths.path("application.ico")
		if FileAccess.file_exists(ico_path):
			DisplayServer.set_native_icon(ico_path)
	var png_path := DataPaths.path("application.png")
	if FileAccess.file_exists(png_path):
		var img := Image.new()
		if img.load_png_from_buffer(FileAccess.get_file_as_bytes(png_path)) == OK and not img.is_empty():
			DisplayServer.set_icon(img)


## The 3D picture renders at the chosen resolution and is scaled to the window; the menus stay sharp.
func _render_scale() -> void:
	var w := get_window()
	if not fullscreen and w.mode == Window.MODE_WINDOWED:
		window_size = w.size
	var s := 1.0 if resolution == Vector2i.ZERO else float(resolution.y) / maxf(w.size.y, 1.0)
	if graphics_quality == 0 and resolution == Vector2i.ZERO:
		s = 0.85
	w.scaling_3d_scale = clampf(s, 0.25, 2.0)


func apply_audio() -> void:
	AudioServer.set_bus_mute(0, not audio.on)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(audio.master / 100.0, 0.0001)))
	Sfx.sfx_volume = audio.sfx / 100.0
	Sfx.music_volume = audio.music / 100.0
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Voice"), not audio.voices)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Sfx3D"), linear_to_db(maxf(audio.gain / 100.0, 0.001)))


func apply_hd() -> void:
	var models_changed := OrigModel.use_hd_models != hd_models
	var ui_changed := Ui320.use_hd_ui != hd_ui
	OrigModel.use_hd_models = hd_models
	Ui320.use_hd_ui = hd_ui
	if ui_changed:
		Ui320.reload_hd_ui()
	if models_changed:
		hd_models_changed.emit(hd_models)


func snapshot() -> Dictionary:
	var d := {resolution = resolution, fullscreen = fullscreen, vsync = vsync, fps_cap = fps_cap,
			lensflare = lensflare, aspect_mode = aspect_mode,
			graphics_quality = graphics_quality, texture_filter = texture_filter, bloom = bloom, motion_blur = motion_blur, cockpit_comfort = cockpit_comfort, rumble = rumble,
			hd_models = hd_models, hd_ui = hd_ui,
			audio = audio.duplicate(), language = language, audio_language = audio_language, events = {}}
	for a in KEYS:
		d.events[a] = InputMap.action_get_events(a)
	return d


func restore(d: Dictionary) -> void:
	var video: bool = d.resolution != resolution or d.fullscreen != fullscreen or d.vsync != vsync \
			or d.fps_cap != fps_cap or int(d.get("aspect_mode", 0)) != aspect_mode \
			or int(d.get("graphics_quality", 1)) != graphics_quality \
			or int(d.get("texture_filter", 2)) != texture_filter \
			or int(d.get("bloom", 100)) != bloom
	resolution = d.resolution
	fullscreen = d.fullscreen
	vsync = d.vsync
	fps_cap = d.fps_cap
	lensflare = d.lensflare
	aspect_mode = clampi(int(d.get("aspect_mode", 0)), 0, ASPECT_MODES.size() - 1)
	graphics_quality = clampi(int(d.get("graphics_quality", 1)), 0, QUALITY_MODES.size() - 1)
	texture_filter = clampi(int(d.get("texture_filter", 2)), 0, TEX_FILTERS.size() - 1)
	bloom = clampi(int(d.get("bloom", 100)), 0, 150)
	motion_blur = clampi(int(d.get("motion_blur", 1)), 0, MOTION_BLUR_MODES.size() - 1)
	cockpit_comfort = bool(d.get("cockpit_comfort", false))
	rumble = bool(d.get("rumble", true))
	if not rumble:
		stop_rumble()
	hd_models = bool(d.get("hd_models", hd_models))
	hd_ui = bool(d.get("hd_ui", hd_ui))
	audio = d.audio.duplicate()
	set_language(str(d.get("language",language)))
	set_audio_language(str(d.get("audio_language", audio_language)))
	for a in d.events:
		InputMap.action_erase_events(a)
		for e: InputEvent in d.events[a]:
			InputMap.action_add_event(a, e)
	if video:
		apply_video()
	apply_hd()
	apply_audio()


func set_language(value: String) -> void:
	if Ui320.set_language(value):
		language = value
		language_changed.emit(language)


func set_audio_language(value: String) -> void:
	var norm := value.to_lower()
	var next := norm if Sfx.available_audio_languages().has(norm) else "en"
	if Sfx.set_audio_language(next):
		audio_language = next
		audio_language_changed.emit(audio_language)


func save(path := SETTINGS) -> void:
	var c := ConfigFile.new()
	c.set_value("interface","language",language)
	c.set_value("interface", "audio_language", audio_language)
	c.set_value("video", "render_resolution", resolution)
	c.set_value("video", "fullscreen", fullscreen)
	c.set_value("video", "window_size", window_size)
	c.set_value("video", "vsync", vsync)
	c.set_value("video", "fps_cap", fps_cap)
	c.set_value("video", "lensflare", lensflare)
	c.set_value("video", "aspect_mode", aspect_mode)
	c.set_value("video", "graphics_quality", graphics_quality)
	c.set_value("video", "texture_filter", texture_filter)
	c.set_value("video", "bloom", bloom)
	c.set_value("video", "motion_blur", motion_blur)
	c.set_value("video", "cockpit_comfort", cockpit_comfort)
	c.set_value("video", "hd_models", hd_models)
	c.set_value("video", "hd_ui", hd_ui)
	c.set_value("pad", "rumble", rumble)
	for k in audio:
		c.set_value("audio", k, audio[k])
	for a in BINDABLE:
		c.set_value("keys", a, bindings(a, KEY).map(func(e: InputEventKey) -> int: return e.physical_keycode))
		c.set_value("pad", a, (bindings(a, BUTTON) + bindings(a, AXIS)).map(_pad_code))
	c.set_value("pad", "version", PAD_VERSION)
	c.save(path)


func _load(path := SETTINGS) -> void:
	var c := ConfigFile.new()
	if c.load(path) != OK:
		return
	var requested_language: String = c.get_value("interface","language",language)
	set_language(requested_language if Ui320.available_languages().has(requested_language) else "en")
	var default_audio_lang := language if Sfx.available_audio_languages().has(language) else "en"
	var requested_audio: String = str(c.get_value("interface", "audio_language", default_audio_lang))
	set_audio_language(requested_audio)
	var old: Vector2i = c.get_value("video", "resolution", DEFAULT_RES)   # the old window size, ZERO = fullscreen
	resolution = c.get_value("video", "render_resolution", Vector2i.ZERO)
	fullscreen = c.get_value("video", "fullscreen", old == Vector2i.ZERO or old == DisplayServer.screen_get_size())
	window_size = c.get_value("video", "window_size", old if old != Vector2i.ZERO else DEFAULT_RES)
	vsync = c.get_value("video", "vsync", true)
	fps_cap = c.get_value("video", "fps_cap", fps_cap)
	lensflare = c.get_value("video", "lensflare", true)
	aspect_mode = clampi(int(c.get_value("video", "aspect_mode", aspect_mode)), 0, ASPECT_MODES.size() - 1)
	graphics_quality = clampi(int(c.get_value("video", "graphics_quality", graphics_quality)), 0, QUALITY_MODES.size() - 1)
	texture_filter = clampi(int(c.get_value("video", "texture_filter", texture_filter)), 0, TEX_FILTERS.size() - 1)
	bloom = clampi(int(c.get_value("video", "bloom", bloom)), 0, 150)
	motion_blur = clampi(int(c.get_value("video", "motion_blur", motion_blur)), 0, MOTION_BLUR_MODES.size() - 1)
	cockpit_comfort = bool(c.get_value("video", "cockpit_comfort", cockpit_comfort))
	rumble = bool(c.get_value("pad", "rumble", rumble))
	hd_models = bool(c.get_value("video", "hd_models", hd_models))
	hd_ui = bool(c.get_value("video", "hd_ui", hd_ui))
	audio.master = roundi(c.get_value("audio", "volume", 1.0) * 100.0)   # the old master volume
	for k in audio:
		audio[k] = c.get_value("audio", k, audio[k])
	if audio.race_music is bool:                  # before the duel mode it was a toggle
		audio.race_music = 1 if audio.race_music else 0
	var old_pad: bool = c.get_value("pad", "version", 1) < 2
	for a in BINDABLE:
		if c.has_section_key("keys", a):
			for e in bindings(a, KEY):
				InputMap.action_erase_event(a, e)
			for code: int in c.get_value("keys", a):
				InputMap.action_add_event(a, key(code))
		if c.has_section_key("pad", a):
			for e in bindings(a, BUTTON) + bindings(a, AXIS):
				InputMap.action_erase_event(a, e)
			for code: int in c.get_value("pad", a):
				if old_pad and (code == 102 or code == 103):   # left stick up/down swap sides
					code = 205 - code
				InputMap.action_add_event(a, pad_button(code) if code < 100 else
						pad_axis((code - 100) >> 1, 1.0 if code & 1 else -1.0))
	apply_video.call_deferred()
	apply_audio()


## Buttons as their index, axes as 100 + axis * 2 + (positive).
static func _pad_code(e: InputEvent) -> int:
	if e is InputEventJoypadButton:
		return e.button_index
	return 100 + e.axis * 2 + int(e.axis_value > 0.0)


func _on_joy_connection_changed(dev: int, connected: bool) -> void:
	if connected:
		_active_pad_device = dev
		set_pad_light(PAD_LIGHT_MENU, true)
	elif _active_pad_device == dev:
		var pads := Input.get_connected_joypads()
		_active_pad_device = -1 if pads.is_empty() else pads[0]


func set_pad_light(col: Color, force: bool = false) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var q := Vector3i(clampi(roundi(col.r * 255.0), 0, 255),
			clampi(roundi(col.g * 255.0), 0, 255),
			clampi(roundi(col.b * 255.0), 0, 255))
	if not force and q == _pad_light_rgb:
		return
	_pad_light_rgb = q
	var c := Color8(q.x, q.y, q.z)
	for dev in Input.get_connected_joypads():
		if Input.has_joy_light(dev):
			Input.set_joy_light(dev, c)


func reset_pad_light() -> void:
	set_pad_light(PAD_LIGHT_MENU, true)


## F12 saves the current frame to user://screenshots, anywhere in the game.
func _input(event: InputEvent) -> void:
	if (event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed) \
			or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.35):
		_active_pad_device = event.device
	if (event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length_squared() > 1.0) \
			or event is InputEventMouseButton:
		_mouse_idle = 0.0
		_set_mouse_hidden(false)
	if event.is_action_pressed("screenshot") and not event.is_echo():
		DirAccess.make_dir_recursive_absolute("user://screenshots")
		var path := "user://screenshots/%s.png" % Time.get_datetime_string_from_system().replace(":", "-")
		get_viewport().get_texture().get_image().save_png(path)
		print("screenshot: ", ProjectSettings.globalize_path(path))


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)


## Attaches headroom trim, smooth compressor, and true lookahead hard limiter to prevent digital saturation.
func _attach_audio_dynamics(bus_idx: int, headroom_db: float, comp_threshold_db: float,
		comp_ratio: float, attack_us: float, release_ms: float, ceiling_db: float) -> void:
	if bus_idx < 0:
		return
	var amp := AudioEffectAmplify.new()
	amp.volume_db = headroom_db
	AudioServer.add_bus_effect(bus_idx, amp)
	var comp := AudioEffectCompressor.new()
	comp.threshold = comp_threshold_db
	comp.ratio = comp_ratio
	comp.attack_us = attack_us
	comp.release_ms = release_ms
	comp.gain = 0.0
	AudioServer.add_bus_effect(bus_idx, comp)
	var lim := AudioEffectHardLimiter.new()
	lim.pre_gain_db = 0.0
	lim.ceiling_db = ceiling_db
	lim.release = 0.12
	AudioServer.add_bus_effect(bus_idx, lim)


func right_stick_bound_to_gameplay() -> bool:
	for a in BINDABLE:
		for e: InputEvent in bindings(a, AXIS):
			if e is InputEventJoypadMotion and (e.axis == JOY_AXIS_RIGHT_X or e.axis == JOY_AXIS_RIGHT_Y):
				return true
	return false


func shoulders_free_for_look() -> bool:
	for a in BINDABLE:
		for e: InputEvent in bindings(a, BUTTON):
			if e is InputEventJoypadButton and (e.button_index == JOY_BUTTON_LEFT_SHOULDER or e.button_index == JOY_BUTTON_RIGHT_SHOULDER):
				return false
	return true


func rumble_pulse(weak: float, strong: float, duration: float) -> void:
	if not rumble or duration <= 0.0 or Input.get_connected_joypads().is_empty():
		return
	if _rumble_pulses.size() >= 8:
		_rumble_pulses.pop_front()
	_rumble_pulses.append({weak = clampf(weak, 0.0, 1.0), strong = clampf(strong, 0.0, 1.0), left = duration})


func set_rumble_channel(channel: StringName, weak: float, strong: float) -> void:
	var w := clampf(weak, 0.0, 1.0)
	var s := clampf(strong, 0.0, 1.0)
	if w <= 0.001 and s <= 0.001:
		_rumble_cont.erase(channel)
	else:
		_rumble_cont[channel] = Vector2(w, s)


func stop_rumble() -> void:
	_rumble_pulses.clear()
	_rumble_cont.clear()
	for dev in Input.get_connected_joypads():
		Input.stop_joy_vibration(dev)
	_rumble_active = false
	reset_pad_light()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_mouse_idle = 0.0
		_set_mouse_hidden(false)


func _set_mouse_hidden(hide: bool) -> void:
	if DisplayServer.get_name() == "headless":
		_mouse_hidden = false
		return
	if _mouse_hidden == hide:
		return
	_mouse_hidden = hide
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if hide else Input.MOUSE_MODE_VISIBLE


func _update_mouse_autohide(dt: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var win := get_window()
	if win == null or not win.has_focus() or Input.get_mouse_button_mask() != 0:
		_mouse_idle = 0.0
		_set_mouse_hidden(false)
		return
	_mouse_idle += dt
	if not _mouse_hidden and _mouse_idle >= MOUSE_HIDE_DELAY:
		_set_mouse_hidden(true)


func _process(dt: float) -> void:
	_update_mouse_autohide(dt)
	if not rumble or get_tree().paused:
		if _rumble_active:
			stop_rumble()
		return
	var weak := 0.0
	var strong := 0.0
	for k in _rumble_cont:
		var v: Vector2 = _rumble_cont[k]
		weak = maxf(weak, v.x)
		strong = maxf(strong, v.y)
	var kept: Array[Dictionary] = []
	for p in _rumble_pulses:
		var rem: float = float(p.left) - dt
		if rem > 0.0:
			weak = maxf(weak, float(p.weak))
			strong = maxf(strong, float(p.strong))
			p.left = rem
			kept.append(p)
	_rumble_pulses = kept
	var pads := Input.get_connected_joypads()
	if (weak > 0.01 or strong > 0.01) and not pads.is_empty():
		for dev in pads:
			Input.start_joy_vibration(dev, weak, strong, 0.12)
		_rumble_active = true
	elif _rumble_active:
		stop_rumble()
