class_name Hangar
extends Node3D
## The original's front end (swrObjHang): one state machine over the four rooms, drawn with
## the 320x240 sprite/text layer. States as SetMenuState (docs/menues.md).
## Menu sounds (swrUI 0x4b-0x58) play through Sfx; the other _snd ids are still stubs.

enum { LEGAL, SPLASH, NAME, MAIN, JUNKYARD, RESULTS, DROIDS, WATTO, INSPECT, VEHICLE,
		PLANET = 12, COURSE, LOAD, TAUNT, PLANET_INTRO, UNLOCK_SHOW, VEHICLE_INTRO,
		MP_BAR_INTRO, MP_BAR, MP_POD_SELECT, MP_TRACK_VOTE, MP_TRACK_ROULETTE }
enum { ROOM_SHOP, ROOM_JUNKYARD, ROOM_HANGAR, ROOM_CANTINA }

const ROOM_MODEL := [84, 85, 83, 154]
const TRANS_RATE := 3.3
const POD_POS := Vector3(44, -285, 30)        # holo pod in vehicle select (original space)
const PILOT_POS := Vector3(88.84258,-341.2721,-6.83998) # fixed left-field display translation
const PILOT_TURN_SPEED := 30.0                 # degrees/s for the selected pilot's display turn
const PILOT_SCALE := 0.3                       # swrObjElmo type 2 display scale
const CANTINA_GUIDE_SPEED := 1.0              # source animation speed; stride and turn stay in sync
const CANTINA_EXIT := Vector3(-680,-420,-60)  # past the Cantina exit corridor so the guide walks completely out
const POD_CAM := 36
const MENU_CAMERA_SPEED := 1.0              # StepCameraToward 0x45c560 uses 1.0, fixed 60-Hz steps
const HOLO_FIELD_OPACITY := 0.2
const HOLO_LEFT_EMITTER := Vector3(-1.961212, 0.712402, 17.96944) # raised left-field display pad
const ElmoActor := preload("res://scripts/elmo_actor.gd")
const PilotPresentation := preload("res://scripts/model_presentation.gd")
const MpBarUiScript := preload("res://scripts/mp_bar_ui.gd")
const MpSessionStateScript := preload("res://scripts/mp_session_state.gd")

const MP_BAR_MID_EYE := Vector3(-183.0, -200.0, 28.0)   # open Cantina floor (same corridor as VI_EYE[0])
const MP_BAR_EYE := Vector3(16.0, -148.0, 28.0)         # guest side in front of bar counter, facing bartender
const MP_BAR_AT := Vector3(0.0, 110.0, 16.0)            # bartender protocol droid (model 244 at WAYPOINTS[8])

# colours of the original (0..255)
const CYAN := Color8(50, 255, 255)
const GREEN := Color8(0, 255, 0)
const OLIVE := Color8(163, 190, 17)
const CIRCUIT_COL := [Color8(50, 255, 255), Color8(68, 255, 62), Color8(163, 190, 17),
		Color8(157, 89, 32)]

# main menu entries
enum { E_START, E_INSPECT, E_UPGRADES, E_BUY, E_JUNKYARD, E_DROIDS, E_CHANGE }
const ENTRY_TEXT := [69, 523, 524, 102, 103, 587, 473]

var state := -1
var prev_state := -1
var room := -1
var active_menu := 0
var from_main := false            # vehicle select entered from the main menu

var ui: Ui320
var pc: PcUi                       # the PC window menus (title, profiles, settings)
var settings: SettingsPages
var _online_lobby: OnlineLobby
var _mp_bar_layer: CanvasLayer
var _mp_bar_ui: Control
var _mp_bar_phase := 0
var cam: Camera3D
var _rooms := {}
var _cam_from := Transform3D()
var _cam_to := Transform3D()
var _cam_t := 1.0
var _cam_initialised := false
var _cam_eye_speed := 0.0
var _cam_at_speed := 0.0
var cam_at := Vector3.ZERO          # camera target (holoCameraMatrix+0x30), lerped like the eye
var _at_from := Vector3.ZERO
var _at_to := Vector3.ZERO
var cam_state := -1                 # hang->cameraState, the table index FocusMenuItem selected
var _room_changed := false
var _cam_fast_main := false
var _veh_flag_pilot := -1
var _taunt_cables: Array = []
var _orbit := Vector2.ZERO        # main menu: yaw, pitch around the pod
var _idle_angle := 0.0            # UpdateIdleCamera 0x45c810: side sway phase
var _idle_base := Vector3.ZERO
var _idle_look := Vector3.ZERO
var _idle_right := Vector3.ZERO
var _idle_seeded := false
var _taunt_actors: Array[OrigModel] = []
var _cantina_actors: Node3D
var _cantina_guides: Array[Node3D] = [null, null]
var _holo_projector: OrigModel
var _holo_spin_t := 0.0
var _projector_alpha := 0.0
var _env: Environment
var _room_lights: Node3D
var _room_sun: DirectionalLight3D
var _room_omnis: Array[OmniLight3D] = []
var _room_spots: Array[SpotLight3D] = []
var _holo_light: OmniLight3D
var _pod_holo_light: OmniLight3D
var _shop_guest: OrigModel
var _shop_player: OrigModel
var _inspect_actor: OrigModel
var _movie_layer: CanvasLayer
var _movie_player: VideoStreamPlayer
var _movie_audio: AudioStreamPlayer
var _movie_queue: Array[String] = []
var _movie_index := 0
var _movie_state := MAIN
var _movie_room := ROOM_CANTINA
var _movie_active := false
var _movie_after := Callable()

const OPENING_MOVIES := ["Goldie", "TextCrawl", "IntroScene"]
# Original planet-movie pointer table at 0x4b7a08, indexed by TrackInfo.planet.
const PLANET_MOVIES := ["PlanetTAT", "PlanetA", "PlanetB", "PlanetC", "PlanetD", "PlanetE", "PlanetF", "PlanetJ"]
const CINEMATIC_ASPECT := 2542.0 / 1080.0

var phase := 0.0                  # TextMenu pulse
var _arrow_alpha := 0.0
var _arrow_dir := 1.0
var _fade := 0.0                  # room change: 0..1 black, -1 = none
var _pending := []                # [state, room] after the fade
var _shot_frames := 120           # test (--menu=S --shot --wait=N)

# input
var _held := {}
var _repeat := 0.0
var _repeat_dir := 0

# vehicle select
var pilots: Array[int] = []
var veh_sel := 0
var veh_shown := -1
var veh_trans := 0.0
var veh_leave := -1                 # menu state to switch to once the transition reaches 0
var veh_rot := 360.0
var show_stats := true
var _pod_holder: Node3D
var _pod_models: Array[Node3D] = []

# main menu
var main_sel := 0

# planet / track select
var trk_sel := 0
var trk_target := 0               # e295d4: selection the transition is heading for
var trk_trans := 0.0
var _sb_alpha := [0.0, 0.0]          # DrawScrollbar arrow alphas, 0..254
var _track_hover_pos := Vector2(-1.0, -1.0)
var _track_hover_dirty := false
var _track_click_pos := Vector2(-1.0, -1.0)
var _track_click_pending := false
## Planet name texts (0x45b11d; the texts carry their ~f4~c~s prefix themselves)
const PLANET_TEXT := [578, 579, 580, 581, 582, 583, 576, 584]
var shown_circuit := 0
var shown_planet := 0

# holo planet of track select and course info (DrawHoloPlanet 0x456800)
const HOLO_PLANET_MODELS := [79, 117, 118, 253, 119, 116, 82, 121]   # slots 0x3d..0x44
const HOLO_MOON_MODEL := 81                   # slots 0x46..0x48
const HOLO_MOONS := [2, 1, 1, 2, 3, 3, 0, 3]  # moons per planet (0x45ab50)
const HOLO_POS := [60.0, -375.0, 30.0]        # 0x4c449c, the look target of camera 36
const HOLO_TINT := Color(0.20, 0.38, 0.24)    # green, dim hologram tint matched against streckenwahl.webp
# 3D track preview holo in course info (swrUI_Front_LoadMapPartModels 0x457cf0 / DrawTrackPreview 0x456c70)
const HOLO_TRACK_MODELS := [279, 280, 177, 178, 179, 122, 180, 181, 185, 186, 187, 188,
		236, 249, 250, 191, 189, 190, 192, 193, 194, 195, 182, 183, 184]
const HOLO_TRACK_SCALES := [1.5, 1.5, 1.2, 1.0, 0.8, 1.2, 1.5, 1.5, 1.3, 1.5, 1.5, 1.7,
		1.5, 2.2, 1.8, 2.3, 5.0, 1.2, 1.2, 1.3, 1.0, 1.0, 2.3, 2.5, 2.5]
const HOLO_TRACK_OFFS := [
	Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 0),
	Vector3(0, 0, 2), Vector3(0, 0, 0), Vector3(-4, 0, -2), Vector3(-4, 0, 0),
	Vector3(0, 0, -1), Vector3(-4, 0, 0), Vector3(-2, 0, 2), Vector3(-2, 0, 4),
	Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(-1, 0, 1), Vector3(0, 0, -12),
	Vector3(-4, 0, 1), Vector3(0, 0, 2), Vector3(0, 0, 2), Vector3(-4, 0, -2),
	Vector3(0, 0, -5), Vector3(0, 0, -6), Vector3(-4, 0, -6), Vector3(16, 0, 2),
	Vector3(-6, 0, 12)]
const TRUGUT_COIN_MODEL := 120                # swrObjHang_PositionHoloNode 0x457140 (slot 0x53)
var _holo: Array = []                         # per planet: node, tilt, spin, rate, moons
var _moon_nodes: Array = [null, null, null]
var _holo_p := -1                             # planet and size the state asked for this frame
var _holo_s := 0.0
var _track_holos := {}                        # track_id -> OrigModel
var _track_holo_t := -1                       # track_id requested for this frame (-1 = hidden)
var _track_holo_s := 0.0
var _coin_node: OrigModel                     # model 120 (3D Trugut coin)
var _coin_req := Vector4.ZERO                 # (x, y, scale, active_flag) requested this frame

# course info
var course_sel := 0


func _ready() -> void:
	OrigModel.shaded = true                 # enable 3D lighting + shadows on rooms, characters & pods
	OrigModel.track_shaded = false
	# SetupScreenScene 0x459a94: ambient 80,75,50, light 255,255,200 from straight above
	OrigModel.set_light(OrigModel.AXES * Vector3(0, 0, -1), Color8(255, 255, 200), Color8(80, 75, 50))
	var env := WorldEnvironment.new()
	env.name = "HangarEnv"
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color.BLACK
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.28, 0.23, 0.19)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.15
	e.ssao_enabled = Controls.graphics_quality >= 1
	e.ssao_radius = 1.1
	e.ssao_intensity = 1.25
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_light_color = Color(0.22, 0.16, 0.12)
	e.fog_density = 0.0
	_env = e
	env.environment = e
	add_child(env)
	Scenery.apply_bloom(self)
	_setup_room_lighting()
	cam = Camera3D.new()
	cam.fov = ChaseCamera._vfov(45.0)        # SetCameraParameters in SetupScreenScene: 45° horizontal at 4:3
	cam.near = 0.05
	cam.far = 7500.0                         # spans full Hangar outdoor skyboxes at ~4.6 km
	add_child(cam)
	_pod_holder = Node3D.new()
	add_child(_pod_holder)
	_init_holo()
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Ui320.new()
	ui.clip_43 = false
	layer.add_child(ui)
	_init_track_sprites()
	pilots = GameState.pilot_list()
	var pc_layer := CanvasLayer.new()
	pc_layer.layer = 2
	add_child(pc_layer)
	pc = PcUi.new()
	pc_layer.add_child(pc)
	pc.ui_event.connect(_on_pc)
	pc.sound.connect(_snd)
	settings = SettingsPages.new(pc)
	add_child(settings)
	Controls.hd_models_changed.connect(_on_hd_models_changed)
	if OnlineSession and OnlineSession.mp:
		OnlineSession.mp.phase_changed.connect(_on_mp_phase_changed)
		OnlineSession.mp.roulette_tick.connect(_on_mp_roulette_tick)
		OnlineSession.mp.race_launch_requested.connect(_on_mp_race_launch)
	var args := OS.get_cmdline_user_args()
	# Every state/room/camera/screenshot argument is a test tool. The release build ignores
	# them unless --test (or --debug) was passed explicitly.
	debug_enabled = args.has("--debug") or args.has("--test")
	mouse_extras = debug_enabled
	var test_state := -1
	var test_room := ROOM_CANTINA
	var test_inspect_view := -1
	var test_circuit := -1
	var test_track_index := -1
	var test_movie := ""
	for a in (args if debug_enabled else []):
		if a.begins_with("--menu="):        # test: straight into a front-end state
			test_state = int(a.substr(7))
		elif a.begins_with("--room="):      # with --menu: the room (0 shop, 1 junkyard, 2 hangar)
			test_room = int(a.substr(7))
		elif a.begins_with("--wait="):      # with --shot: picture after N frames, then quit
			_shot_frames = int(a.substr(7))
		elif a.begins_with("--pilot="):     # with --menu: the profile's racer
			GameState.pilot = int(a.substr(8))
		elif a.begins_with("--inspect-view="): # test: select a vehicle-inspection camera (0..3)
			test_inspect_view = int(a.substr(15))
		elif a.begins_with("--circuit="):      # test: start a planet menu on a chosen circuit
			test_circuit = int(a.substr(10))
		elif a.begins_with("--track-index="):  # test: select a race within that circuit
			test_track_index = int(a.substr(14))
		elif a.begins_with("--video="):            # test: play a converted movie by name
			test_movie = a.substr(8)
	if test_circuit >= 0:
		GameState.circuit = test_circuit
	if not debug_enabled or not args.has("--shot"):
		_shot_frames = -1
	if test_state >= 0:
		if OS.get_cmdline_user_args().has("--pit"):
			active_menu = 1                 # test: with --menu=7 the pit droid menu
		set_state(test_state, test_room)
		if state == INSPECT and test_inspect_view >= 0:
			inspect_view = clampi(INSPECT_DEFAULT_VIEW+test_inspect_view,INSPECT_DEFAULT_VIEW,INSPECT_LAST_VIEW)
			_inspect_camera(true, inspect_view)
		if state == PLANET and test_track_index >= 0:
			trk_sel = clampi(test_track_index, 0, maxi(GameState.circuit_open_tracks(GameState.circuit) - 1, 0))
			trk_target = trk_sel
			shown_circuit = GameState.circuit
			GameState.track = _sel_track()
			shown_planet = int(GameState.hangar.tracks[GameState.track].planet)
		if OS.get_cmdline_user_args().has("--detail") and not shop_items.is_empty():
			shop_detail = true             # test: the shop's buy dialog open
			if state == WATTO:
				_shop_layout()
	elif GameState.menu_return >= 0:
		var s := GameState.menu_return
		GameState.menu_return = -1
		set_state(s, ROOM_CANTINA)
	else:
		set_state(SPLASH)   # the N64 legal page (434ec0) and its load screen are left out
	for a in (args if debug_enabled else []):
		if a.begins_with("--page="):        # test: window pages pushed in order, e.g. 21,24
			for p in a.substr(7).split(","):
				pc.push_page(int(p))
		elif a.begins_with("--pcpress="):   # test: a press on the current window page's id
			_on_pc.call_deferred(pc.page(), int(a.substr(10)), "press")
	if not test_movie.is_empty():
		call_deferred("_play_movie", test_movie)
	elif test_state < 0 and not (debug_enabled and args.has("--shot")) \
			and not (debug_enabled and args.has("--skip-intro")) and not GameState.startup_movies_seen:
		GameState.startup_movies_seen = true
		call_deferred("_play_movie", "Opening")


# --- states ---

static func _canonical_room(s: int, r: int) -> int:
	if s in [TAUNT, UNLOCK_SHOW]:
		return ROOM_HANGAR
	if s in [RESULTS, PLANET, COURSE, VEHICLE, VEHICLE_INTRO,
			MP_BAR_INTRO, MP_BAR, MP_POD_SELECT, MP_TRACK_VOTE, MP_TRACK_ROULETTE]:
		return ROOM_CANTINA
	return r


func set_state(s: int, r := room) -> void:
	r = _canonical_room(s, r)
	var old_room := room
	_room_changed = (r >= 0 and r != old_room) or state < 0
	if r != room and r >= 0:
		_show_room(r)
	prev_state = state
	state = s
	if prev_state == TAUNT and s != TAUNT:
		Sfx.stop_voices()
		Sfx.stop_id(0x1b)
	if prev_state == RESULTS and s != RESULTS:
		Sfx.stop_id(0xb6)
	if prev_state in [WATTO, JUNKYARD, PLANET_INTRO] and s != prev_state:
		Sfx.stop_voices()
	if s != DROIDS:
		_upgrade_parts_hide()
	if NAV_PAGE.values().has(pc.page()):
		pc.clear()
	match s:
		VEHICLE: _enter_vehicle()
		MAIN: _enter_main()
		PLANET: _enter_planet()
		COURSE: _enter_course()
		WATTO, JUNKYARD: _enter_watto()
		INSPECT: _enter_inspect()
		SPLASH: _enter_splash()
		VEHICLE_INTRO: _enter_vehicle_intro()
		RESULTS: _enter_results()
		TAUNT: _enter_taunt()
		UNLOCK_SHOW: _enter_unlock_show()
		DROIDS: _enter_upgrades()
		NAME: _enter_name()
		PLANET_INTRO: _enter_podium()
		MP_BAR_INTRO: _enter_mp_bar_intro()
		MP_BAR: _enter_mp_bar()
		MP_POD_SELECT: _enter_mp_pod_select()
		MP_TRACK_VOTE: _enter_mp_track_vote()
		MP_TRACK_ROULETTE: _enter_mp_track_roulette()
	if not (s in [MP_POD_SELECT, MP_TRACK_VOTE, MP_TRACK_ROULETTE]):
		GameState.online_all_unlocked = false
	_set_mp_bar_visible(s == MP_BAR)
	var keep_hangar := s == MAIN and room == ROOM_HANGAR and prev_state in [INSPECT, DROIDS]
	var keep_shop := s == MAIN and room == ROOM_SHOP
	var keep_junkyard := s == MAIN and room == ROOM_JUNKYARD
	_pod_holder.visible = s in [VEHICLE, MP_POD_SELECT, INSPECT, DROIDS, UNLOCK_SHOW] or keep_hangar
	if not (s in [PLANET, COURSE, VEHICLE_INTRO, MP_TRACK_VOTE, MP_TRACK_ROULETTE]):
		_hide_holo()
	if s != WATTO and s != RESULTS:
		_hide_coin()
	if s in [VEHICLE, MP_POD_SELECT] or (s == VEHICLE_INTRO and _holo_s > 0.0):
		_projector_fields(true)
	elif s == MP_BAR:
		_projector_opacity(HOLO_FIELD_OPACITY * 0.55)
	elif not (s in [PLANET, COURSE, MP_TRACK_VOTE, MP_TRACK_ROULETTE]):
		_projector_fields(false)
	if s != INSPECT and s != DROIDS:
		_inspect_camera_mode = 0
	if _puppet and not (s in [VEHICLE, MP_POD_SELECT]):
		_puppet.queue_free()
		_puppet = null
	if _pilot_presentation:
		_pilot_presentation.visible = s in [VEHICLE, MP_POD_SELECT]
		_pilot_presentation.sync_camera()
	if _flag and not (s in [VEHICLE, MP_POD_SELECT]):
		_flag.visible = false
	if s != WATTO and s != JUNKYARD and not keep_shop and not keep_junkyard:
		_hide_part()
	if s != WATTO and not keep_shop:
		_droids_free()
		_watto_free()
	if s != TAUNT:
		_taunt_free()
	if s != PLANET_INTRO:
		_clear_podium()
		if s != SPLASH and room >= 0:
			for k: int in _rooms:
				_rooms[k].visible = k == room
			if _holo_projector:
				_holo_projector.visible = room == ROOM_CANTINA
	if s != UNLOCK_SHOW and _unlock_droid:
		_unlock_droid.queue_free()
		_unlock_droid = null
	if s != INSPECT and s != DROIDS and not keep_hangar and _inspect_actor:
		_inspect_actor.queue_free()
		_inspect_actor = null
	if s != INSPECT and s != DROIDS and not keep_hangar:
		_inspect_droids_free()
		_inspect_background_free()
	_sync_cantina_actors_visibility()
	if s == SPLASH and prev_state >= 0 and pc != null:
		pc.block_input_frames(2)
	if NAV_PAGE.has(s) and pc.stack.is_empty():
		pc.push_page(NAV_PAGE[s])
		if NAV_PAGE[s] in NAV_BUTTONS:
			pc.attach(PAGE_NAV)
		if s in [MP_POD_SELECT, MP_TRACK_VOTE]:
			pc.off_ids[4] = true
		pc.keys_off = true
	_latch_input()


const LATCH_ACTIONS := [&"ui_accept", &"ui_cancel", &"ui_up", &"ui_down", &"ui_left", &"ui_right"]


func _latch_input() -> void:
	for a: StringName in _virt.keys():
		Input.action_release(a)
	_virt.clear()
	_track_click_pending = false
	for a: StringName in LATCH_ACTIONS:
		_held[a] = Input.is_action_pressed(a)


func _sync_cantina_actors_visibility() -> void:
	if _cantina_actors == null:
		return
	_cantina_actors.visible = room == ROOM_CANTINA and state != TAUNT and state != PLANET_INTRO
	var mp_cantina := state in [MP_BAR_INTRO, MP_BAR, MP_POD_SELECT, MP_TRACK_VOTE, MP_TRACK_ROULETTE]
	if _cantina_guides.size() > 1 and is_instance_valid(_cantina_guides[1]):
		var g1 := _cantina_guides[1] as ElmoActor
		if g1 != null and g1.actor_type == 1:
			g1.visible = not mp_cantina


## SetMenuState enables one PC page per state (0x454e2b); five borrow the BACK and OK buttons
## of page 200017 (0x419180..), and the hotspots of 0x81/0x82 stand on the name bar's end
## circles and the scrollbar arrows. Their page procs turn clicks into input (0x41921f).
const NAV_PAGE := {MAIN: 0x84, JUNKYARD: 0x87, WATTO: 0x85, INSPECT: 0x88, VEHICLE: 0x81,
		PLANET: 0x82, COURSE: 0x83, MP_POD_SELECT: 0x81, MP_TRACK_VOTE: 0x82}
const NAV_BUTTONS := [0x81, 0x82, 0x83, 0x84, 0x88]
const PAGE_NAV := 200017
var _virt := {}                    # action -> frames left before the click's press is released


func _nav_event(id: int, kind: String) -> void:
	if kind != "press":
		return
	var a: StringName
	match id:
		4: a = &"ui_cancel"
		2: a = &"ui_accept"
		700000, 700002, 700006, 700008: a = &"ui_left"
		700001, 700003, 700007, 700009: a = &"ui_right"
		700004: a = &"ui_up"
		700005: a = &"ui_down"
		_: return
	Input.action_press(a)
	_virt[a] = 1


## Changes state with the original's fade when the room changes (fadeState -1).
func go(s: int, r := room) -> void:
	r = _canonical_room(s, r)
	if r == room:
		set_state(s, r)
	else:
		_pending = [s, r]
		_fade = 0.0


func _show_room(r: int) -> void:
	room = r
	if not _rooms.has(r):
		var m := OrigModel.new()
		var unshaded_texs: Array[int] = []
		var unshaded_mats: Array[int] = []
		var outdoor_boost := 0.85
		match r:
			ROOM_CANTINA:
				unshaded_texs = [707]
				unshaded_mats = [24]
				outdoor_boost = 1.55
			ROOM_SHOP:
				unshaded_texs = [707]
				unshaded_mats = [24]
				outdoor_boost = 0.75
			ROOM_HANGAR:
				unshaded_texs = [697, 700, 707, 94]
				outdoor_boost = 2.15
		if m.load_model(ROOM_MODEL[r], true, unshaded_texs, unshaded_mats, outdoor_boost):
			for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
				if not mi.name.ends_with("_Outdoor"):
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
			add_child(m)
			_inject_room_emissives(m)
		_rooms[r] = m
	for k: int in _rooms:
		_rooms[k].visible = k == r
	_apply_room_lighting(r)
	if r == ROOM_CANTINA:
		_cantina_build()
		_projector_build()
	if _cantina_actors:
		_cantina_actors.visible = r == ROOM_CANTINA
	if _holo_projector:
		_holo_projector.visible = r == ROOM_CANTINA
	if _shop_guest:
		_shop_guest.visible = r == ROOM_SHOP


func _setup_room_lighting() -> void:
	_room_lights = Node3D.new()
	_room_lights.name = "HangarLighting"
	add_child(_room_lights)
	_room_sun = DirectionalLight3D.new()
	_room_sun.name = "RoomSun"
	_room_sun.shadow_enabled = true
	_room_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_room_sun.directional_shadow_max_distance = 140.0
	_room_sun.shadow_bias = 0.04
	_room_sun.shadow_normal_bias = 1.2
	_room_sun.shadow_blur = 1.8
	_room_lights.add_child(_room_sun)
	_room_omnis.clear()
	for i in 5:
		var ol := OmniLight3D.new()
		ol.name = "RoomOmni%d" % i
		ol.shadow_enabled = false
		ol.omni_attenuation = 1.0
		ol.visible = false
		_room_lights.add_child(ol)
		_room_omnis.append(ol)
	_room_spots.clear()
	for i in 3:
		var sp := SpotLight3D.new()
		sp.name = "RoomSpot%d" % i
		sp.shadow_enabled = true
		sp.shadow_bias = 0.06
		sp.visible = false
		_room_lights.add_child(sp)
		_room_spots.append(sp)
	_holo_light = OmniLight3D.new()
	_holo_light.name = "CantinaHoloLight"
	_holo_light.light_color = Color(0.26, 0.98, 0.90)
	_holo_light.omni_range = 24.0
	_holo_light.omni_attenuation = 1.05
	_holo_light.light_energy = 6.5
	_holo_light.position = _orig(Vector3(60, -375, -18))
	_holo_light.visible = false
	_room_lights.add_child(_holo_light)
	_pod_holo_light = OmniLight3D.new()
	_pod_holo_light.name = "CantinaPodHoloLight"
	_pod_holo_light.light_color = Color(0.26, 0.96, 1.0)
	_pod_holo_light.omni_range = 34.0
	_pod_holo_light.omni_attenuation = 0.78
	_pod_holo_light.shadow_enabled = false
	_pod_holo_light.light_energy = 0.0
	_pod_holo_light.visible = false
	_room_lights.add_child(_pod_holo_light)


func _inject_room_emissives(room_model: OrigModel) -> void:
	const ROOM_LAMP_TEX := [103, 340, 1391, 1392]
	var tex_cache := {}
	for mat_i in room_model._materials.size():
		var sm: ShaderMaterial = room_model._materials[mat_i]
		if bool(sm.get_meta("is_outdoor", false)):
			continue
		var tex_id := int(sm.get_meta("tex_id", -1))
		if tex_id < 0:
			continue
		var raw_alpha := int(sm.get_meta("raw_alpha", 0))
		var is_lit := bool(sm.get_meta("mat_lit", false))
		var info := Track._sample_neon_texture(tex_id, tex_cache)
		var is_neon := false
		if tex_id in ROOM_LAMP_TEX:
			is_neon = true
		elif (raw_alpha == 1 or raw_alpha == 2) and bool(info.emissive):
			is_neon = true
		elif not is_lit and bool(info.sat_emissive):
			is_neon = true
		if not is_neon:
			continue
		sm.set_shader_parameter("emission_boost", 2.85)
		var light_col: Color = (info.color as Color).lerp(Color.WHITE, 0.14) if bool(info.emissive) else Color(1.0, 0.84, 0.56)
		for anc: Dictionary in room_model.emissive_anchors_for_mat(mat_i, 12.0):
			var ol := OmniLight3D.new()
			ol.name = "RoomNeonLight_%d" % mat_i
			ol.light_color = light_col
			ol.omni_range = 16.0
			ol.omni_attenuation = 1.15
			ol.light_energy = 5.4
			ol.shadow_enabled = false
			ol.position = anc.pos as Vector3
			room_model.add_child(ol)


func _set_room_omni(idx: int, orig_pos: Vector3, col: Color, energy: float, r: float) -> void:
	if idx < 0 or idx >= _room_omnis.size():
		return
	var ol := _room_omnis[idx]
	ol.position = _orig(orig_pos)
	ol.light_color = col
	ol.light_energy = energy
	ol.omni_range = r
	ol.visible = energy > 0.01


func _set_room_spot(idx: int, orig_from: Vector3, orig_to: Vector3, col: Color, energy: float, r: float, angle_deg: float) -> void:
	if idx < 0 or idx >= _room_spots.size():
		return
	var sp := _room_spots[idx]
	sp.position = _orig(orig_from)
	sp.look_at(_orig(orig_to), Vector3.UP)
	sp.light_color = col
	sp.light_energy = energy
	sp.spot_range = r
	sp.spot_angle = angle_deg
	sp.spot_attenuation = 0.72
	sp.spot_angle_attenuation = 0.65
	sp.visible = energy > 0.01


func _apply_room_lighting(r: int) -> void:
	if _room_sun == null:
		return
	for ol in _room_omnis:
		ol.visible = false
	for sp in _room_spots:
		sp.visible = false
	_holo_light.visible = (r == ROOM_CANTINA)
	if _pod_holo_light:
		_pod_holo_light.visible = false
	match r:
		ROOM_CANTINA:
			# Cozy shaded Mos Espa cantina: warm amber booths, cyan holoprojector centerpiece, and bright desert doorway light.
			if _env:
				_env.background_color = Color(0.75, 0.60, 0.42)
				_env.ambient_light_color = Color(0.54, 0.45, 0.36)
				_env.ambient_light_energy = 0.72
				_env.tonemap_exposure = 1.14
				_env.fog_light_color = Color(0.28, 0.20, 0.14)
				_env.fog_density = 0.0007
			_room_sun.directional_shadow_max_distance = 140.0
			_room_sun.rotation_degrees = Vector3(-52.0, 28.0, 0.0)
			_room_sun.light_color = Color(1.0, 0.88, 0.72)
			_room_sun.light_energy = 0.65
			_set_room_omni(0, Vector3(60, -180, 115), Color(1.0, 0.72, 0.38), 7.5, 52.0)
			_set_room_omni(1, Vector3(-200, -320, 100), Color(1.0, 0.62, 0.30), 6.5, 44.0)
			_set_room_omni(2, Vector3(240, -340, 100), Color(1.0, 0.68, 0.36), 6.0, 44.0)
			# Pit-droid exit corridor flood + sunlight streaming inward through the archway
			_set_room_omni(3, Vector3(-580, -420, 65), Color(1.0, 0.94, 0.80), 68.0, 130.0)
			_set_room_omni(4, Vector3(-340, -370, 50), Color(1.0, 0.90, 0.72), 36.0, 95.0)
			_set_room_spot(0, Vector3(-680, -430, 85), Vector3(-180, -290, -50), Color(1.0, 0.93, 0.76), 240.0, 190.0, 54.0)
		ROOM_SHOP:
			# Watto's shady junkshop: ceiling worklamp over counter + bright outside doorway behind camera.
			if _env:
				_env.background_color = Color(0.75, 0.62, 0.44)
				_env.ambient_light_color = Color(0.56, 0.48, 0.38)
				_env.ambient_light_energy = 0.72
				_env.tonemap_exposure = 1.14
				_env.fog_light_color = Color(0.36, 0.28, 0.20)
				_env.fog_density = 0.0006
			_room_sun.directional_shadow_max_distance = 140.0
			_room_sun.rotation_degrees = Vector3(-34.0, 42.0, 0.0)
			_room_sun.light_color = Color(1.0, 0.88, 0.68)
			_room_sun.light_energy = 1.25
			_set_room_omni(0, Vector3(-60, -240, 175), Color(1.0, 0.78, 0.46), 9.0, 50.0)
			_set_room_omni(1, Vector3(190, -540, 105), Color(1.0, 0.92, 0.74), 14.0, 68.0)
			_set_room_omni(2, Vector3(-340, -340, 120), Color(1.0, 0.80, 0.56), 5.5, 46.0)
		ROOM_JUNKYARD:
			# Outdoor sunlit Tatooine junkyard piles under harsh desert daylight.
			if _env:
				_env.background_color = Color(0.86, 0.78, 0.64)
				_env.ambient_light_color = Color(0.64, 0.60, 0.52)
				_env.ambient_light_energy = 0.80
				_env.tonemap_exposure = 1.12
				_env.fog_light_color = Color(0.74, 0.66, 0.52)
				_env.fog_density = 0.0003
			_room_sun.directional_shadow_max_distance = 180.0
			_room_sun.rotation_degrees = Vector3(-42.0, 32.0, 0.0)
			_room_sun.light_color = Color(1.0, 0.95, 0.84)
			_room_sun.light_energy = 1.65
		ROOM_HANGAR:
			# Mos Espa hangar workshop bay: open roof skylight, bright Tatooine outdoors through gates, desert sun streaming inside.
			if _env:
				_env.background_color = Color(0.96, 0.86, 0.68)
				_env.ambient_light_color = Color(0.66, 0.62, 0.56)
				_env.ambient_light_energy = 0.82
				_env.tonemap_exposure = 1.18
				_env.fog_light_color = Color(0.86, 0.74, 0.56)
				_env.fog_density = 0.0
			_room_sun.directional_shadow_max_distance = 900.0
			_room_sun.rotation_degrees = Vector3(-56.0, 26.0, 0.0)
			_room_sun.light_color = Color(1.0, 0.93, 0.78)
			_room_sun.light_energy = 2.8
			_set_room_omni(0, Vector3(0, 0, 950), Color(0.96, 0.98, 1.0), 34.0, 420.0)
			_set_room_omni(1, Vector3(0, 4600, 520), Color(1.0, 0.93, 0.78), 145.0, 1600.0)
			_set_room_omni(2, Vector3(0, -4800, 520), Color(1.0, 0.93, 0.78), 160.0, 1800.0)
			_set_room_omni(3, Vector3(-320, 180, 240), Color(1.0, 0.82, 0.56), 10.0, 110.0)
			_set_room_omni(4, Vector3(0, -9200, 1400), Color(1.0, 0.95, 0.82), 280.0, 3800.0)
			_set_room_spot(0, Vector3(0, 5600, 900), Vector3(0, -100, 0), Color(1.0, 0.93, 0.78), 420.0, 2600.0, 52.0)
			_set_room_spot(1, Vector3(0, -5800, 950), Vector3(0, 200, -150), Color(1.0, 0.93, 0.78), 460.0, 2800.0, 56.0)
			_set_room_spot(2, Vector3(280, -350, 2100), Vector3(-60, 80, -120), Color(1.0, 0.95, 0.84), 190.0, 950.0, 48.0)


## LoadHangar 0x458971 and SetupScreenScene 0x4592d3: four original guest slots.
## 0x4589bd loads slot 0x38 as an unlocked racer. 0x4589cf branches on (unlock mask &
## 0x7ffff): any racer unlocked -> pit droid model 109 (type 1); otherwise a random still
## locked racer (type 2). There is no random species variation.
func _cantina_build() -> void:
	if _cantina_actors:
		return
	_cantina_actors = Node3D.new()
	_cantina_actors.name = "CantinaGuests"
	add_child(_cantina_actors)
	var racer := _random_guest_racer()
	var other := _cantina_slot39(racer[0])
	var slots_10_12 := [10, 11, 12]
	slots_10_12.shuffle()
	# SetupScreenScene 0x4592d3: slot38 at waypoint 9, slot39 at 10..12 (0x4593d5),
	# slot 0x17/0x2e at 10..12 (0x4593f1) and slot 0x16/0x2a at waypoint 8
	# (0x459436). Keep actors[1] and actors[2] on distinct waypoints so they
	# never overlap inside the Cantina. The protocol droid keeps yaw 190.08 (0x433e147b).
	var actors := [
		[racer[0],racer[1],9,randf()*360.0,racer[2],racer[3]],
		[other[0],other[1],slots_10_12[0],randf()*360.0,other[2],other[3]],
		[247,10,slots_10_12[1],randf()*360.0,0x2e,90.0],
		[244,7,8,190.08,0x2a,90.0]]
	for i in actors.size():
		var a: Array = actors[i]
		var actor_home: Vector3 = ElmoActor.WAYPOINTS[a[2]]
		var actor := ElmoActor.new()
		actor.focus_height = a[5]
		if actor.setup(a[0],a[1],ElmoActor.WAYPOINTS[a[2]],a[3],a[4]):
			_cantina_actors.add_child(actor)
			actor.set_meta("cantina_home",actor_home)
			if i < _cantina_guides.size():
				_cantina_guides[i] = actor
		else:
			actor.free()
	_sync_cantina_actors_visibility()


## Model, Elmo type, idle command and native height (+0x20 in PodData).
## Exclude by puppet so secret racers sharing a base model cannot duplicate the player.
func _random_guest_racer(exclude_model := -1) -> Array:
	var racers: Array[int] = []
	for p in GameState.pilot_list():
		if int(GameState.pods[p].puppet) != exclude_model:
			racers.append(p)
	var p: int = racers.pick_random() if not racers.is_empty() else GameState.pilot
	var pd: Dictionary = GameState.pods[p]
	return [int(pd.puppet), 2, 0x11, float(pd.scale)]


## 0x4589cf: a pit droid as soon as any base racer is unlocked, otherwise a random locked one.
func _cantina_slot39(exclude_model: int) -> Array:
	var mask := GameState.pilots_unlocked if GameState.tournament else GameState.pilots_global
	if mask & 0x7ffff:
		return [109, 1, 0x11, 90.0]
	var locked: Array[int] = []
	for p in mini(23, GameState.pods.size()):
		if mask & (1 << p) == 0:
			locked.append(p)
	if locked.is_empty():
		return [109, 1, 0x11, 90.0]
	var p: int = locked.pick_random()
	var pd: Dictionary = GameState.pods[p]
	return [int(pd.puppet), 2, 0x11, float(pd.scale)]


## HangInit 0x45bce7..0x45bd62 loads the projector separately from room154:
## model175, Elmo type6 (scale0.2), at (60,-375,-60), facing away from camera36.
func _projector_build() -> void:
	if _holo_projector:
		return
	_holo_projector = OrigModel.new()
	if not _holo_projector.load_model(175):
		_holo_projector.free()
		_holo_projector = null
		return
	var yaw := rad_to_deg(atan2(60.0 - 28.0, -195.0 + 375.0)) + 180.0
	_holo_projector.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)) * 0.2,
			_orig(Vector3(60, -375, -60)))
	# Only the three texture1461 projection fields; the physical table stays opaque.
	for material in [5,10,11]:
		var field: ShaderMaterial = _holo_projector._materials[material]
		field.set_shader_parameter("opacity",HOLO_FIELD_OPACITY)
		field.set_shader_parameter("emission_boost", 1.8)
		# Projection fields must respect the depth of the guide and other room figures.
		field.shader = OrigModel._shader(true,true)
	# N64 profile-select panel baked into the model: screen, frame and pedestal.
	for node_name in ["part7","n15b0","n1e98"]:
		var node := _holo_projector.find_child(node_name,true,false)
		if node:
			node.visible = false
	add_child(_holo_projector)


## TickHolotableSpin 0x469010: EaseSine(t, 6.26666) · 0.159575 + 0.5, t wrapping at 6.26666.
static func _holotable_speed(t: float) -> float:
	var eased := (1.0 - cos(deg_to_rad(t / 6.26666 * 180.0))) * 0.5 * 6.26666
	return 0.5 + 0.159575 * eased


## Texture1461 projection fields (materials 5/10/11): only visible while a hologram is drawn.
func _projector_fields(on: bool) -> void:
	_projector_opacity(HOLO_FIELD_OPACITY if on else 0.0)


func _projector_opacity(k: float) -> void:
	_projector_alpha = k
	if _holo_projector == null:
		return
	for material in [5,10,11]:
		var field: ShaderMaterial = _holo_projector._materials[material]
		field.set_shader_parameter("opacity",k)


func _holo_facing(pos: Vector3) -> float:
	return rad_to_deg(atan2(pos.x-HOLO_POS[0],HOLO_POS[1]-pos.y))


func _holo_pilot_anchor() -> Vector3:
	if _holo_projector and _holo_projector.part(8):
		return _holo_projector.part(8).to_global(HOLO_LEFT_EMITTER)
	return _orig(PILOT_POS)


# playUISound for the menu ids; fanfare, ambience, voices and crowd have their own paths (open).
func _snd(id: int) -> void:
	if id >= 0x4b and id <= 0x58:
		Sfx.ui(id)


func _process(dt: float) -> void:
	if is_instance_valid(_online_lobby):
		return
	if _shot_frames >= 0:
		_shot_frames -= 1
		if _shot_frames < 0:
			get_viewport().get_texture().get_image().save_png(
					ProjectSettings.globalize_path("res://../autotest.png"))
			get_tree().quit()
	if _movie_active:
		if _pressed(&"ui_cancel"):
			_finish_movie_sequence()
		elif _pressed(&"ui_accept"):
			_advance_movie()
		return
	for a: StringName in _virt.keys():            # a click reads as one frame of key press
		if _virt[a] == 0:
			Input.action_release(a)
			_virt.erase(a)
		else:
			_virt[a] -= 1
	phase = fmod(phase + dt, 1.0)
	_arrow_alpha += _arrow_dir * 838.2 * dt
	if _arrow_alpha >= 254.0 or _arrow_alpha <= 0.0:
		_arrow_alpha = clampf(_arrow_alpha, 0.0, 254.0)
		_arrow_dir = -_arrow_dir
	if not _pending.is_empty():
		for a: StringName in LATCH_ACTIONS:
			_held[a] = Input.is_action_pressed(a)
		_fade += dt * 4.0
		ui.fade_front = Color(0, 0, 0, minf(_fade, 1.0))
		if _fade >= 1.0:
			var p: Array = _pending
			_pending = []
			set_state(p[0], p[1])
			_fade = 1.0
		return
	if _fade > 0.0:
		_fade = maxf(_fade - dt * 4.0, 0.0)
		ui.fade_front = Color(0, 0, 0, _fade)
	Sfx.set_music_fade(1 if state == SPLASH and pc.page() > 0 and pc.page() != PAGE_END else 0)
	_veh_flag_pilot = -1
	_holo_p = -1
	_holo_s = 0.0
	_track_holo_t = -1
	_track_holo_s = 0.0
	_coin_req = Vector4.ZERO
	match state:
		VEHICLE: _vehicle(dt)
		MAIN: _main(dt)
		PLANET: _planet(dt)
		COURSE: _course(dt)
		WATTO, JUNKYARD: _watto(dt)
		INSPECT: _inspect(dt)
		SPLASH: _splash(dt)
		VEHICLE_INTRO: _vehicle_intro(dt)
		RESULTS: _results(dt)
		TAUNT: _taunt(dt)
		UNLOCK_SHOW: _unlock_show(dt)
		DROIDS: _upgrades(dt)
		NAME: pass
		PLANET_INTRO: _podium(dt)
		MP_BAR_INTRO: _mp_bar_intro(dt)
		MP_BAR: _mp_bar(dt)
		MP_POD_SELECT: _mp_pod_select(dt)
		MP_TRACK_VOTE: _mp_track_vote(dt)
		MP_TRACK_ROULETTE: _mp_track_roulette(dt)
		_: _unported(dt)
	# TickHolotableSpin 0x469010: the projection fields' uv scroll runs at 0.5..1.5×,
	# eased over 6.26666 s and wrapping there.
	if _holo_projector and _holo_projector.visible:
		_holo_spin_t = fposmod(_holo_spin_t + dt, 6.26666)
		var speed := _holotable_speed(_holo_spin_t)
		for a: Dictionary in _holo_projector._anims:
			a.state.speed = speed
	_update_camera(dt)
	if state in [MAIN, PLANET, COURSE, VEHICLE, WATTO, JUNKYARD, DROIDS, MP_BAR, MP_POD_SELECT, MP_TRACK_VOTE, MP_TRACK_ROULETTE]:
		_idle_camera(dt)
	if state == DROIDS:
		_upgrade_parts_update()
	elif state == WATTO and active_menu == 0 and not shop_items.is_empty():
		_shop_place()
	elif state == JUNKYARD and not shop_items.is_empty():
		_junk_place()
	elif _veh_flag_pilot >= 0:
		_show_flag(_veh_flag_pilot)
	if state in [PLANET, COURSE, MP_TRACK_VOTE, MP_TRACK_ROULETTE]:
		_draw_holo(_holo_p, _holo_s, dt)      # after the camera: the moons orbit in its axes
	elif state == VEHICLE_INTRO and _holo_s > 0.0:
		_draw_holo(_holo_p, _holo_s, dt)      # the guide watches the selected planet
	# 0x457a33..0x457a64: Cantina holo projector drone (0x4f) runs whenever the holo field is lit.
	var holo_on := room == ROOM_CANTINA and _holo_projector != null and _holo_projector.visible
	if _holo_light:
		_holo_light.visible = holo_on
		if holo_on:
			var pulse := 0.88 + 0.12 * sin(phase * 3.5)
			var boost := maxf(_projector_alpha / HOLO_FIELD_OPACITY, _holo_s * 1.4)
			_holo_light.light_energy = (5.2 + 3.2 * clampf(boost, 0.0, 1.2)) * pulse
	if _pilot_presentation and _pilot_presentation.visible:
		var pulse := 0.88 + 0.12 * sin(phase * 3.5)
		_pilot_presentation.set_projector_light(28.0 * pulse * clampf(veh_trans, 0.1, 1.0), Color(0.26, 0.96, 1.0))
	_update_pod_holo_light()
	if holo_on and _projector_alpha > 0.0 and state != MAIN:
		_snd(0x4f)
	_draw_track_holo(_track_holo_t, _track_holo_s)
	_draw_coin(_coin_req.x, _coin_req.y, _coin_req.z if _coin_req.w > 0.0 else 0.0)


func _update_pod_holo_light() -> void:
	if _pod_holo_light == null:
		return
	var pod_holo_on := room == ROOM_CANTINA and (state == VEHICLE or state == MP_POD_SELECT) and veh_trans > 0.02 and not _pod_models.is_empty()
	var planet_holo_on := room == ROOM_CANTINA and state in [PLANET, COURSE, VEHICLE_INTRO, MP_TRACK_VOTE, MP_TRACK_ROULETTE] and _holo_s > 0.02 and _holo_p >= 0
	var holo_on := pod_holo_on or planet_holo_on
	_pod_holo_light.visible = holo_on
	if holo_on:
		var holo_world := _orig(POD_POS) if pod_holo_on else _orig(HOLO_POS)
		var to_cam := Vector3(0.0, 0.0, -1.0)
		if is_instance_valid(cam):
			var d := cam.global_position - holo_world
			d.y = 0.0
			if d.length_squared() > 1e-4:
				to_cam = d.normalized()
		var pulse := 0.88 + 0.12 * sin(phase * 3.5)
		var alpha := clampf(veh_trans, 0.0, 1.0) if pod_holo_on else clampf(_holo_s * 2.0, 0.0, 1.0)
		var planet_r := 14.31 * maxf(_holo_s, 0.25)
		var off_d := 4.5 if pod_holo_on else (planet_r + 12.0)
		var off_y := -3.2 if pod_holo_on else -4.5
		_pod_holo_light.omni_range = 34.0 if pod_holo_on else 85.0
		_pod_holo_light.omni_attenuation = 0.78 if pod_holo_on else 0.42
		_pod_holo_light.global_position = holo_world + Vector3(0.0, off_y, 0.0) + to_cam * off_d
		_pod_holo_light.light_energy = (26.0 if pod_holo_on else 52.0) * pulse * alpha


## Automatic cinematics only: the opening sequence after start and the planet movie before a
## race. There is no menu shortcut in the original (F5 was a port addition and is removed).
func _play_movie(requested := "") -> void:
	var clips: Array[String] = []
	if not requested.is_empty():
		if requested.to_lower() == "opening":
			clips.assign(OPENING_MOVIES)
		else:
			clips.append(requested)
	else:
		return
	var available: Array[String] = []
	for clip in clips:
		var paths := _movie_paths(clip)
		if FileAccess.file_exists(str(paths["video"])):
			available.append(clip)
	if available.is_empty():
		push_warning("No converted cinematic files found in game/data/videos.")
		return
	_movie_state = state
	_movie_room = room
	_movie_queue = available
	_movie_index = 0
	_ensure_movie_player()
	_movie_active = true
	_movie_layer.visible = true
	if pc:
		pc.input_off = true
		pc.keys_off = true
		pc.focus = -1
		pc.visible = false
	Sfx.stop_voices()
	Sfx.stop_id(0xb6)
	Sfx.set_music_fade(0)
	_show_movie()


func _ensure_movie_player() -> void:
	if _movie_player:
		return
	_movie_layer = CanvasLayer.new()
	_movie_layer.layer = 80
	_movie_layer.name = "CinematicLayer"
	add_child(_movie_layer)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_movie_layer.add_child(bg)
	_movie_player = VideoStreamPlayer.new()
	_movie_player.name = "CinematicPlayer"
	_movie_player.expand = true
	_movie_player.loop = false
	_movie_player.bus = "Master"
	_movie_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_movie_player.finished.connect(_advance_movie)
	_movie_layer.add_child(_movie_player)
	_movie_audio = AudioStreamPlayer.new()
	_movie_audio.bus = "Master"
	add_child(_movie_audio)
	_movie_layer.visible = false
	_fit_movie()
	get_viewport().size_changed.connect(_fit_movie)


func _fit_movie() -> void:
	if not _movie_player:
		return
	var viewport: Vector2 = get_viewport().get_visible_rect().size
	var fitted := Vector2(viewport.x, viewport.x / CINEMATIC_ASPECT)
	if fitted.y > viewport.y:
		fitted = Vector2(viewport.y * CINEMATIC_ASPECT, viewport.y)
	_movie_player.anchor_left = 0.0
	_movie_player.anchor_top = 0.0
	_movie_player.anchor_right = 0.0
	_movie_player.anchor_bottom = 0.0
	_movie_player.position = (viewport - fitted) * 0.5
	_movie_player.size = fitted


func _movie_paths(clip: String) -> Dictionary:
	var lang: String = Sfx.audio_language if Sfx else "en"
	if lang != "en":
		var local_video := DataPaths.path("locales/%s/videos/%s.ogv" % [lang, clip])
		if FileAccess.file_exists(local_video):
			return {"video": local_video, "audio": DataPaths.path("locales/%s/videos/%s.mp3" % [lang, clip])}
	return {"video": DataPaths.path("videos/%s.ogv" % clip), "audio": DataPaths.path("videos/%s.mp3" % clip)}


func _show_movie() -> void:
	if _movie_index >= _movie_queue.size():
		_finish_movie_sequence()
		return
	var clip: String = _movie_queue[_movie_index]
	var paths := _movie_paths(clip)
	var path := str(paths["video"])
	var stream: VideoStream = null
	if FileAccess.file_exists(path):
		var theora := VideoStreamTheora.new()
		theora.file = path
		stream = theora
	if not stream:
		push_warning("Could not load cinematic: %s" % path)
		_advance_movie()
		return
	_movie_player.stop()
	_movie_player.stream = stream
	_movie_player.play()
	_movie_audio.stop()
	var audio_path := str(paths["audio"])
	if FileAccess.file_exists(audio_path):
		var astream: AudioStream = AudioStreamMP3.load_from_file(audio_path)
		if astream:
			_movie_audio.stream = astream
			_movie_audio.play()


func _advance_movie() -> void:
	if not _movie_active:
		return
	_movie_player.stop()
	_movie_audio.stop()
	_movie_index += 1
	if _movie_index < _movie_queue.size():
		_show_movie()
	else:
		_finish_movie_sequence()


func _finish_movie_sequence() -> void:
	if not _movie_active:
		return
	_movie_active = false
	if _movie_player:
		_movie_player.stop()
		_movie_player.stream = null
		_movie_layer.visible = false
	if _movie_audio:
		_movie_audio.stop()
		_movie_audio.stream = null
	for a: StringName in [&"ui_accept", &"ui_cancel"]:
		_held[a] = Input.is_action_pressed(a)
	if pc:
		pc.visible = true
		pc.input_off = false
		pc.keys_off = false
		pc.block_input_frames(2)
	var after := _movie_after
	_movie_after = Callable()
	if after.is_valid():
		after.call()
	else:
		set_state(_movie_state, _movie_room)
	if pc:
		pc.keys_off = NAV_PAGE.has(state)
		pc.block_input_frames(2)


# --- input (swrUI menu bits) ---

func _pressed(action: StringName) -> bool:
	var down := Input.is_action_pressed(action)
	var was: bool = _held.get(action, false)
	_held[action] = down
	return down and not was


## Left/right with repeat: first step at once, then after 0.6 s every 0.1 s. -1, 0, 1.
func _lr(dt: float) -> int:
	var d := int(Input.is_action_pressed("ui_right")) - int(Input.is_action_pressed("ui_left"))
	if d == 0:
		_repeat_dir = 0
		return 0
	if d != _repeat_dir:
		_repeat_dir = d
		_repeat = 0.6
		return d
	_repeat -= dt
	if _repeat <= 0.0:
		_repeat += 0.1
		return d
	return 0


func _key_edge(key: Key) -> bool:
	var down := Input.is_physical_key_pressed(key)
	var was: bool = _held.get(key, false)
	_held[key] = down
	return down and not was


# --- shared drawing ---

## swrUI_Front_TextMenu: entries at (x, y + i * spacing), the selected one pulsing.
func text_menu(x: float, y: float, spacing: float, entries: Array, sel: int) -> void:
	var t := (sin(phase * TAU) + 1.0) * 0.5
	var pulse := OLIVE * t + GREEN * (1.0 - t)
	pulse.a = 1.0
	for i in entries.size():
		ui.text(x, y + i * spacing, entries[i], pulse if i == sel else CYAN)


## MenuAxisHorizontal: the left/right arrows around a centred title at y.
func menu_axis_horizontal(y: float) -> void:
	var tip := Color(CYAN, _arrow_alpha / 255.0)
	var col := Color(OLIVE, 254.0 / 255.0)
	ui.sprite(0xae, 19, y - 14, 1, 1, col, Ui320.MIRROR_X)
	ui.sprite(0xad, 22, y - 7, 1, 1, tip, Ui320.MIRROR_X)
	ui.sprite(0xab, 267, y - 14, 1, 1, col)
	ui.sprite(0xaa, 274, y - 7, 1, 1, tip)
	var w := Ui320.sprite_size(0xb0).x
	ui.sprite(0xb0, 48, y - 4, 219.0 / maxf(w, 1.0), 1, col)
	if Input.is_action_pressed("ui_right"):
		ui.sprite(0xac, 232, y - 19, 1, 1, col)
	if Input.is_action_pressed("ui_left"):
		ui.sprite(0xaf, 12, y - 19, 1, 1, col, Ui320.MIRROR_X)


## VehicleStatistics (0x4550d0): frame, seven rows and their bars (preview = comparison values or null).
func stats_panel(x0: float, y0: float, bars: PackedFloat32Array, preview = null,
		highlight_cat := -1, upgrade_mode := false) -> void:
	ui.sprite(0x57, x0, y0, 1, 1, OLIVE)
	ui.text(x0 + 5, y0 - 4, Ui320.t(475), CYAN)
	ui.sprite(0x5f, x0 + 65, y0 + 69, 1, 1, CYAN)
	ui.sprite(0x60, x0 + 167, y0 + 5, 1, 1, CYAN)
	var flicker := lerpf(100.0, 255.0, (sin(phase * TAU * 4.0) + 1.0) * 0.5) / 255.0
	if highlight_cat >= 0 and highlight_cat < 7:
		ui.sprite(0x61, x0 - 6, y0 + 9.5 * highlight_cat, 1, 1, CYAN)
	for i in 7:
		var y := y0 + 9.5 * i
		ui.sprite(0x58 + i, x0 + 5, y + 5, 1, 1, CYAN)
		ui.text(x0 + 5, y + 7, Ui320.t(403 + i), CYAN)
		var v := bars[i]
		var base_v := minf(v, float(preview[i])) if preview != null else v
		ui.rect(x0 + 67, y + 6, 96.0 * base_v, 5, CYAN)
		if preview != null:
			var p: float = preview[i]
			if p > v:
				ui.rect(x0 + 67 + 96.0 * v, y + 6, 96.0 * (p - v), 5, Color(OLIVE, flicker))
			elif p < v:
				if upgrade_mode:
					ui.rect(x0 + 67 + 96.0 * p, y + 6, 96.0 * (v - p), 5, OLIVE)
				else:
					ui.rect(x0 + 67 + 96.0 * p, y + 6, 96.0 * (v - p), 5,
							Color(Color8(255, 100, 100), flicker))


func _title(n: int, y := 25.0) -> void:
	var title := Ui320.t(n)
	var font := ""
	if title.length() >= 3 and title[0] == "~" and title[1].to_lower() == "f":
		font = title.substr(0, 3)
		title = title.substr(3)
	var shadow := "" if title.begins_with("~s") or title.begins_with("~c~s") else "~s"
	ui.text(160, y, font + "~c" + shadow + title, Color.WHITE)


func _track_name(t: int) -> String:
	if t < 0:
		return ""
	var id := 497 + t
	if t == 5:
		id = 539
	elif t == 15:
		id = 540
	return Ui320.t(id)


# --- camera ---

func _orig(p) -> Vector3:
	return OrigModel.AXES * Vector3(p[0], p[1], p[2]) * Pod.UNIT


func _look(eye: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, eye).looking_at(at, Vector3.UP)


## SetHoloCameraTarget 0x45c010: keep independent eye and look-at positions.
func cam_look(eye: Vector3, at: Vector3, instant := false) -> void:
	instant = instant or not _cam_initialised
	_cam_initialised = true
	_idle_seeded = false
	_cam_from = cam.transform if not instant else _look(eye,at)
	_at_from = cam_at if not instant else at
	_cam_to = _look(eye,at)
	var changed := not _at_to.is_equal_approx(at)
	_at_to = at
	_cam_t = 1.0 if instant else 0.0
	if instant:
		cam.transform = _cam_to
		cam_at = at
		_cam_eye_speed = 0.0
		_cam_at_speed = 0.0
	elif changed and cam_at.distance_to(cam.position) > 500.0*Pod.UNIT:
		# UpdateHoloCamera 0x45c3c0 shortens a far-away current focus on retarget.
		cam_at = cam.position+(cam_at-cam.position).normalized()*500.0*Pod.UNIT


func cam_index(i: int, instant := false) -> void:
	cam_state = i
	var c: Dictionary = GameState.hangar.cameras[i]
	cam_look(_orig(c.eye),_orig(c.at),instant)


## FocusMenuItem 0x45bee0 sets cameraState and the placement targets; a following
## BeginCameraMove(mode != 0) replaces both targets with its own pose (shop counter jitter).
func focus_menu_item(i: int) -> void:
	cam_state = i


func _update_camera(dt: float) -> void:
	if _cam_t >= 1.0 or dt <= 0.0:
		if _cam_t >= 1.0:
			_cam_fast_main = false
		return
	var remaining := dt*MENU_CAMERA_SPEED
	while remaining > 0.000001 and _cam_t < 1.0:
		var step := minf(remaining,1.0/120.0)
		_step_camera_frame(step)
		remaining -= step
	if _cam_t >= 1.0:
		_cam_fast_main = false


func _step_camera_frame(dt: float) -> void:
	var focus := _camera_step(cam_at,_at_to,_at_from,_cam_at_speed,1.5,dt)
	var eye := _camera_step(cam.position,_cam_to.origin,_cam_from.origin,_cam_eye_speed,1.0,dt)
	cam_at = Vector3(focus.x,focus.y,focus.z)
	_cam_at_speed = focus.w
	_cam_eye_speed = eye.w
	cam.transform = _look(Vector3(eye.x,eye.y,eye.z),cam_at)
	if cam.position.is_equal_approx(_cam_to.origin) and cam_at.is_equal_approx(_at_to):
		_cam_t = 1.0


## StepCameraToward 0x45c560. Speeds/radii are evaluated in original units.
func _camera_step(current: Vector3, target: Vector3, start: Vector3, carried: float, multiplier: float, dt: float, rate_override := -1.0) -> Vector4:
	var rate := 1.0
	var span := 1600.0
	if state in [UNLOCK_SHOW, VEHICLE_INTRO, MP_BAR_INTRO] or (state == MAIN and not _cam_fast_main and _fade <= 0.0):
		rate = 0.2
		span = 320.0
	elif state == PLANET_INTRO:
		rate = 0.05
		span = 80.0
	if rate_override >= 0.0:
		rate = rate_override
		span = 1600.0*rate
	var remaining := target-current
	var distance := remaining.length()/Pod.UNIT
	# Normalize the original60-Hz speed cap: high-refresh monitors must not slow the move.
	var maximum := 1000.0*rate*multiplier
	var radius := minf(target.distance_to(start)/Pod.UNIT*0.5,maximum*6.0)
	if distance < radius or maximum <= carried:
		if distance < radius and distance > 1.0:
			carried = sqrt(distance/(span*multiplier))*span*multiplier
	else:
		carried = minf(carried+multiplier*dt*2000.0,maximum)
	if distance > 1.0:
		var direction := remaining.normalized()
		var next := current+direction*carried*dt*Pod.UNIT
		if direction.dot(target-next) >= 0.0:
			return Vector4(next.x,next.y,next.z,carried)
	return Vector4(target.x,target.y,target.z,0.0)


# --- vehicle select (state 9) ---

func _enter_vehicle() -> void:
	from_main = prev_state == MAIN
	pilots = GameState.pilot_list()
	veh_sel = maxi(pilots.find(GameState.pilot), 0)
	veh_shown = -1
	veh_trans = 0.0
	veh_leave = -1
	veh_rot = 360.0
	if _room_changed:
		cam_index(37 if prev_state == PLANET else POD_CAM, true)
		if prev_state == PLANET:
			cam_index(POD_CAM, false)
	else:
		cam_index(POD_CAM, false)


## 0x410525 / 0x41058c in vehicle select (objHang2 state 9): classic three-key chord jumps to
## the separate secret pod (23 Jinn Reeso / 24 Cy Yunga) and unlocks it for the session if its
## base racer (8 / 22) is still locked.
const SECRET_KEYS := [[KEY_C, KEY_Y, 22, -1], [KEY_N, KEY_K, 8, 0x2d]]   # DIK 0x2e/0x15, 0x31/0x25


func _secret_keys() -> void:
	if not Input.is_physical_key_pressed(KEY_CTRL):
		return
	for c: Array in SECRET_KEYS:
		if Input.is_physical_key_pressed(c[0]) and Input.is_physical_key_pressed(c[1]) \
				and GameState.unlock_secret(c[2]):
			_snd(c[3])
			pilots = GameState.pilot_list()
			var at := pilots.find(GameState.secret_for(c[2]))
			if at >= 0:
				veh_sel = at


func _vehicle(dt: float) -> void:
	if veh_leave >= 0:
		veh_trans = maxf(veh_trans - TRANS_RATE * dt, 0.0)
		if veh_trans <= 0.0:
			go(veh_leave)
			return
	var p := _step_pod_holo_visuals(dt, veh_leave < 0)
	if show_stats:
		stats_panel(105, 135, GameState.stat_bars(GameState.stats_for(p)))

	# Accept (0x435e58) and cancel (0x436027) both set state 1: the transition runs down
	# (StepTransition −3.3), pod and flag shrink away, and only then the menu switches (0x4358e9).
	if veh_leave >= 0:
		return
	if _pressed("ui_accept") and veh_trans >= 1.0:
		_snd(0x54)
		var empty := GameState.player_name == "" and GameState.truguts < 4
		GameState.pilot = p
		if empty:
			GameState.pit_droids = 1
			GameState.truguts = GameState.MONEY if GameState.infinite_money \
					else GameState.DEFAULT_TRUGUTS
		GameState.generate_junkyard()
		GameState.save_game()
		if from_main:
			veh_leave = MAIN
		elif GameState.player_name == "":
			veh_leave = NAME
		else:
			veh_leave = PLANET
	elif _pressed("ui_cancel"):
		_snd(0x4d)
		if not from_main:
			GameState.save_game()
		veh_leave = MAIN if from_main else SPLASH


func _step_pod_holo_visuals(dt: float, allow_browse: bool) -> int:
	var d := 0 if not allow_browse else _lr(dt)
	if d != 0:
		var n := veh_sel + d
		if n >= 0 and n < pilots.size():
			veh_sel = n
			_snd(0x58)
	# NavigateVehicleSelect 0x469ced/0x469d77: edge sound 0x4b keeps playing while held at either end.
	if allow_browse and ((Input.is_action_pressed("ui_left") and veh_sel <= 0)
			or (Input.is_action_pressed("ui_right") and veh_sel >= pilots.size() - 1)):
		_snd(0x4b)
	if _key_edge(KEY_TAB):
		show_stats = not show_stats
		_snd(0x54)
	if allow_browse:
		_secret_keys()
	if veh_leave >= 0:
		pass
	elif veh_shown != veh_sel:
		veh_trans -= TRANS_RATE * dt
		if veh_trans <= 0.0:
			veh_trans = 0.0
			veh_shown = veh_sel
			veh_rot = 0.0      # 0x435a75: model changes restart the display rotation
			_load_pod(pilots[veh_shown])
	else:
		veh_trans = minf(veh_trans + TRANS_RATE * dt, 1.0)
	_spin_pod(dt, veh_trans)
	_update_display_cables()
	_projector_opacity(HOLO_FIELD_OPACITY * veh_trans)
	_update_pod_holo_light()
	if _puppet:
		_puppet.rotate_y(deg_to_rad(PILOT_TURN_SPEED * dt))
		var fade := maxf(veh_trans, 0.00025)
		_puppet.basis = _puppet.basis.orthonormalized() \
				* Basis.from_scale(Vector3.ONE * _puppet_base_scale * fade)

	var p := pilots[veh_sel]
	_title(525)
	ui.text(160, 42, "~c~s" + GameState.pilot_name(p), GREEN)     # CreateTextEntry1 rgba 0,255,0,255
	var shown := pilots[veh_shown] if veh_shown >= 0 and veh_shown < pilots.size() else p
	_veh_flag_pilot = shown
	_show_flag(shown)
	menu_axis_horizontal(43)
	return p


var _display_cables: Array = []   # [model, holder, engine part] for DeformPoddConnectionMesh


## swrModel_DeformPoddConnectionMesh 0x481c30: cables 10/11 are three-sided tubes generated from
## the cockpit to each engine, not the modelled strips. The race builds them in PodModel; the
## menus need the same, placed with the race's own CABLE_ENDS endpoints.
func _build_display_cables(m: OrigModel, cables: Array = _display_cables) -> void:
	var row := pil_row(m)
	if row < 0 or row >= PodModel.CABLE_ENDS.size() or not m.part(5):
		return
	for pid in [10,11,12,13]:
		var part: Node3D = m.part(pid)
		if part == null:
			continue
		for mi: MeshInstance3D in part.find_children("*","MeshInstance3D",true,false):
			if mi.material_override == null:
				mi.material_override = mi.get_active_material(0)
			if mi.material_override is ShaderMaterial:
				(mi.material_override as ShaderMaterial).set_shader_parameter("unlit_white", false)
			mi.visible = false
	var meshes := {}
	for pid in [10,11,12,13]:
		var part: Node3D = m.part(pid)
		if part:
			for mi: MeshInstance3D in part.find_children("*","MeshInstance3D",true,false):
				meshes[pid] = mi.material_override
				break
	var pair := [[1, 1.0, 1.0], [2, -1.0, 1.0]]   # engine part, cockpit x sign, engine x sign
	if m.part(3) and m.part(4):
		# Four engines: partNodes 10..13 with (+1,+1), (-1,+1), (+1,-1), (-1,-1).
		pair.append([3, 1.0, -1.0])
		pair.append([4, -1.0, -1.0])
	for idx in pair.size():
		var p: Array = pair[idx]
		if not m.part(p[0]):
			continue
		var holder := Node3D.new()
		m._root.add_child(holder)
		var mi := MeshInstance3D.new()
		mi.mesh = PodModel._cable_tube()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = meshes.get(10 + idx)
		holder.add_child(mi)
		cables.append([m, holder, m.part(p[0]), p[1], p[2]])


func _update_display_cables(cables: Array = _display_cables) -> void:
	for c: Array in cables:
		if not is_instance_valid(c[0]) or not is_instance_valid(c[1]) or not is_instance_valid(c[2]):
			continue
		var m: OrigModel = c[0]
		var holder: Node3D = c[1]
		if not m.part(5):
			continue
		var row := pil_row(m)
		var ce: Array = PodModel.CABLE_ENDS[row]
		var cockpit: Transform3D = _node_in_root(m, m.part(5))
		var engine: Transform3D = _node_in_root(m, c[2])
		var p0: Vector3 = cockpit * Vector3(ce[0] * float(c[3]), ce[1], ce[2])
		var p1: Vector3 = engine * Vector3(ce[3] * float(c[3]), ce[4], ce[5] * float(c[4]))
		var up := (m._root.global_basis.inverse() * Vector3.UP).normalized()
		var y := (p0 - p1).normalized()
		var x := y.cross(up)
		holder.transform = Transform3D(
				Basis(x * 0.004, (p0 - p1) * 0.01, x.cross(y) * 0.004), p0)
		# 0x4345c5..0x434605: AnimateDisplayPod bobFlag (arg8) == 0 in vehicle select sets
		# sag 0.5, while bobFlag != 0 in workshop/upgrades/taunt/unlock sets sag 1.3.
		var mi := holder.get_child(0) as MeshInstance3D
		if mi:
			mi.set_blend_shape_value(0, 0.5 if (state == VEHICLE or state == MP_POD_SELECT) else 1.3)


## Pod-data row of the model currently displayed in the holder.
func pil_row(m: OrigModel) -> int:
	for i in GameState.pods.size():
		if int(GameState.pods[i].pod) == m.model_id or int(GameState.pods[i].alt) == m.model_id:
			return i
	return -1


static func _node_in_root(m: OrigModel, n: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	while n and n != m._root:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## Pod (pod + alt model) of pilot p in the holo holder; in vehicle select also the puppet.
func _load_pod(p: int) -> void:
	for c: Array in _display_cables:
		if is_instance_valid(c[1]):
			(c[1] as Node).queue_free()
	_display_cables.clear()
	for m in _pod_models:
		m.queue_free()
	_pod_models.clear()
	var pd: Dictionary = GameState.pods[p]
	pod_scale = float(pd.pod_scale)
	for id: int in [int(pd.pod), int(pd.alt)]:
		if not OrigModel.model_exists(id):   # alt 0 is a model
			continue
		var m := OrigModel.new()
		m.hide_seated_pilot = id == int(pd.alt)
		if m.load_model(id):
			_pod_holder.add_child(m)
			_pod_models.append(m)
			if id == int(pd.alt) and _pod_models[0].model_id == int(pd.pod):
				_pod_models[0].graft(m)       # engines and cockpit into the pod (AltN)
	if not _pod_models.is_empty() and _pod_models[0].model_id == int(pd.pod):
		_pod_models[0].fill_shared_engines()
	for m in _pod_models:
		if m is OrigModel:
			m.hide_exhaust_sprites()
	_apply_pod_pose()
	for m in _pod_models:
		if m is OrigModel:
			_build_display_cables(m)
	_update_display_cables()
	_fit_pod()
	_puppet_height = float(pd.scale)
	if state == VEHICLE or state == MP_POD_SELECT:
		_load_puppet(int(pd.puppet))


func _on_hd_models_changed(_enabled: bool) -> void:
	if not _pod_models.is_empty():
		var p := pilots[veh_shown] if veh_shown >= 0 and veh_shown < pilots.size() else GameState.pilot
		_load_pod(p)


## Full-size display scenes (inspect/upgrades/unlock) use the AnimateDisplayPod scene pose;
## the vehicle selection keeps the imported selection pose.
func _apply_pod_pose() -> void:
	var scene := not (state in [VEHICLE, VEHICLE_INTRO, MP_POD_SELECT])
	for m in _pod_models:
		if m is OrigModel:
			m.set_scene_pose(scene)


var pod_scale := 1.0
var _puppet: OrigModel
var _puppet_base_scale := 1.0
var _pilot_presentation: PilotPresentation
var _flag: OrigModel
var _flag_shown := -1


## Pilot flag behind the pod: model 48 in scene slot 6 (0x458969), a flipbook with one picture
## per racer; 0x435826 holds its animation at 0.025 + 0.05·racer.
func _show_flag(p: int) -> void:
	if not _flag:
		_flag = OrigModel.new()
		if not _flag.load_model(48):
			return
		add_child(_flag)
	_flag.visible = true
	# AnimateTransitionNode 0x457350: at the camera target, SetRotation44(10.08, 0, 180),
	# basis scaled by e295a0 · 0.05
	var b := OrigModel.AXES * OrigModel.rd_rotation(10.08, 0.0, 180.0) * OrigModel.AXES.inverse() \
			* Basis.from_scale(Vector3.ONE * maxf(veh_trans * 0.05, 0.0001))
	var anchor := _orig(GameState.hangar.cameras[POD_CAM].at) if GameState.hangar.cameras.size() > POD_CAM else _orig(HOLO_POS)
	_flag.transform = Transform3D(b, anchor)
	if p != _flag_shown:
		_flag_shown = p
		var t := 0.025 + 0.05 * GameState.base_pilot(p)
		_flag.play_clip(t, t)


## Vehicle-select pilot (LoadPuppet slot 0x1c, UpdatePitDroidAnims 0x43e620):
## original clip13 (frames1118..1264 at30fps), model position (0,0,0).  The source's
## separate holo renderer is represented by one fixed display translation.  There is
## deliberately no foot-pivot correction: animation must never move this root position.
func _load_puppet(id: int) -> void:
	if _puppet:
		_puppet.queue_free()
		_puppet = null
	if id <= 0 or not FileAccess.file_exists(DataPaths.path("models/%d.json" % id)):
		return
	_puppet = OrigModel.new()
	if not _puppet.load_model(id):
		_puppet = null
		return
	add_child(_puppet)
	_puppet.process_priority = -1
	_puppet.play_clip(1118.0 / 30.0, 1264.0 / 30.0)
	var bounds := AABB()
	var first := true
	for mesh: MeshInstance3D in _puppet.find_children("*","MeshInstance3D",true,false):
		if not PodModel._shown(mesh,_puppet):
			continue
		var xf := _puppet.global_transform.affine_inverse()*mesh.global_transform
		var box: AABB = xf*mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	# PodData+0x20 is the rendered character height (77..150); the source's Elmo type-2 scale
	# is 0.3, so no bbox auto-fit is needed.
	var scale_factor := _puppet_height*PILOT_SCALE*Pod.UNIT/maxf(bounds.size.y,0.001)
	_puppet_base_scale = scale_factor
	_puppet.transform = Transform3D(Basis.from_scale(Vector3.ONE*scale_factor), _holo_pilot_anchor())
	if not _pilot_presentation:
		_pilot_presentation = PilotPresentation.new()
		add_child(_pilot_presentation)
	_pilot_presentation.visible = true
	_pilot_presentation.configure(cam)
	_pilot_presentation.add_model(_puppet)


var _pod_centre := Vector3.ZERO
var _puppet_height := 90.0


## The display root keeps the original model origin (0,0,0). Only the AABB centre is removed
## from the child nodes so the display matrix can rotate the pod about that centre.
func _fit_pod() -> void:
	_pod_holder.transform = Transform3D.IDENTITY
	var box := AABB()
	var first := true
	for m in _pod_models:
		var shadows := [m.part(62), m.part(63), m.part(64)]   # baked shadows sit far below the pod
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			if not PodModel._shown(mi, _pod_holder) \
					or shadows.any(func(s): return s and (s == mi or s.is_ancestor_of(mi))):
				continue
			var xf: Transform3D = _pod_holder.global_transform.affine_inverse() * mi.global_transform
			var b: AABB = xf * (mi as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
	_pod_centre = box.get_center()
	for m in _pod_models:
		m.position -= _pod_centre


## Holo turn of the vehicle select (A += 90/s, 20 s cycle) in original space.
func _spin_pod(dt: float, trans: float) -> void:
	veh_rot = fmod(veh_rot + 90.0 * dt, 1800.0)
	var a := veh_rot
	var yaw := 100.08
	var pitch := 0.0
	var roll := 0.0
	if a < 540.0:
		yaw = 100.08 - _ease(a, 540.0)
	elif a < 900.0:
		pitch = 180.0
		roll = 180.0 - _ease(a - 540.0, 360.0)
	elif a < 1440.0:
		yaw = 280.08 - _ease(a - 900.0, 540.0)
	else:
		roll = -_ease(a - 1440.0, 360.0)
	var r := Basis(Vector3(0, 0, 1), deg_to_rad(yaw)) * Basis(Vector3(1, 0, 0), deg_to_rad(pitch)) \
			* Basis(Vector3(0, 1, 0), deg_to_rad(roll))
	# 0x435d02: 0.5 * max(transition * 4, 0.001), times PodData+0x1c when inside 0.3..5
	var k := pod_scale if pod_scale >= 0.3 and pod_scale <= 5.0 else 1.0
	var s := 0.5 * maxf(trans * 4.0, 0.001) * k
	var b := OrigModel.AXES * r * OrigModel.AXES.inverse() * Basis.from_scale(Vector3.ONE * s)
	# Restore the original central pod origin; the left field belongs to its pilot.
	_pod_holder.transform = Transform3D(b,_orig(POD_POS)+b*_pod_centre)


static func _ease(t: float, period: float) -> float:
	return (1.0 - cos(deg_to_rad(180.0 * t / period))) * 0.5 * period


# --- main menu (state 3) ---

func _main_entries() -> Array[int]:
	var e: Array[int] = [E_START, E_INSPECT]
	if GameState.tournament:
		e.append_array([E_UPGRADES, E_BUY, E_JUNKYARD])
		if GameState.pit_droids < 4:
			e.append(E_DROIDS)
	e.append(E_CHANGE)
	return e


func _enter_main() -> void:
	if prev_state == COURSE:
		main_sel = 0
	_orbit = Vector2.ZERO
	_cam_fast_main = prev_state == COURSE and not _room_changed
	if room == ROOM_CANTINA:
		_main_camera(_room_changed)


func _main_camera(instant := false) -> void:
	var c: Dictionary = GameState.hangar.cameras[POD_CAM]
	var centre := _orig(c.at)
	var eye := _orig(c.eye)
	var off := eye - centre
	off = off.rotated(Vector3.UP, deg_to_rad(_orbit.x))
	var side := off.cross(Vector3.UP).normalized()
	off = off.rotated(side, deg_to_rad(_orbit.y))
	cam_look(centre+off,centre,instant)


## UpdateIdleCamera 0x45c810: once the menu camera has settled, the eye sways +-8 units along
## its own right axis at 40 deg/s (sine); the look-at stays put. A new camera target re-seeds
## the phase to 0 or 180 degrees, like the original's truncated double random.
func _idle_camera(dt: float) -> void:
	if _cam_t < 1.0 or dt <= 0.0:
		return
	if Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_ALT):
		_idle_seeded = false               # the port's manual orbit owns the camera
		return
	var base := _cam_to.origin
	var look := _at_to
	if not _idle_seeded or not _idle_base.is_equal_approx(base) \
			or not _idle_look.is_equal_approx(look):
		_idle_base = base
		_idle_look = look
		_idle_right = _cam_to.basis.x.normalized()
		_idle_angle = float(randi() % 2) * 180.0
		_idle_seeded = true
	_idle_angle = fposmod(_idle_angle + 40.0 * dt, 360.0)
	var sway := 4.0 if state == MP_BAR else 8.0
	var eye := _idle_base + _idle_right * (sway * Pod.UNIT * sin(deg_to_rad(_idle_angle)))
	cam.transform = _look(eye, _idle_look)
	cam_at = _idle_look


## swrObjHang_UpdateMainMenu 0x436860: entries, selection, sound and the camera orbit.
func _main(dt: float) -> void:
	var entries := _main_entries()
	main_sel = clampi(main_sel, 0, entries.size() - 1)
	if room == ROOM_CANTINA and (Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_ALT)):
		var ax := Input.get_axis("ui_left", "ui_right")
		var ay := Input.get_axis("ui_up", "ui_down")
		_orbit.x -= ax * dt * 105.0
		_orbit.y = clampf(_orbit.y + ay * dt * 67.5, -45.0, 45.0)
		_main_camera(true)
	else:
		if _pressed("ui_down"):
			main_sel = (main_sel + 1) % entries.size()
			_snd(0x58)
		elif _pressed("ui_up"):
			main_sel = (main_sel + entries.size() - 1) % entries.size()
			_snd(0x58)

	_title(474)
	var texts := []
	for e in entries:
		texts.append(Ui320.t(ENTRY_TEXT[e]))
	text_menu(60, 80, 10, texts, main_sel)

	if _pressed("ui_cancel"):
		_snd(77)
		go(COURSE, ROOM_CANTINA)
	elif _pressed("ui_accept"):
		_snd(84)
		active_menu = 0
		match entries[main_sel]:
			E_START: _start_race()
			E_INSPECT: go(INSPECT, ROOM_HANGAR)
			E_UPGRADES:
				active_menu = 1
				go(DROIDS, ROOM_HANGAR)
			E_BUY: go(WATTO, ROOM_SHOP)
			E_JUNKYARD: go(JUNKYARD, ROOM_JUNKYARD)
			E_DROIDS:
				active_menu = 1
				go(WATTO, ROOM_SHOP)
			E_CHANGE: go(VEHICLE, ROOM_CANTINA)


## 0x436ec9..0x436f00: starting a tournament race enters state 15 (taunt) automatically when
## the track favourite is not the player's racer, the slide/lean input is not held and the game
## is not in multiplayer. Space is not a shortcut; the source has no such test.
func _start_race() -> void:
	if _wants_taunt():
		go(TAUNT, ROOM_HANGAR)
		return
	_begin_race()


func _wants_taunt() -> bool:
	var fav := int(GameState.hangar.tracks[GameState.track].favourite)
	var own := GameState.base_pilot(GameState.pilot)
	return GameState.tournament and not GameState.online and fav != own \
			and not Input.is_action_pressed("slide")


## Hang flag 8 (440c10): a demo chosen by the results runs before the planet screen. Where the
## original loads it is not decoded; it starts once the results and the podium are done.
func _after_results() -> void:
	if bool(GameState.last_result.get("online", false)):
		if OnlineSession and OnlineSession.in_room() and OnlineSession.mp:
			OnlineSession.mp.on_race_returned_to_lobby()
			go(MP_BAR, ROOM_CANTINA)
		else:
			GameState.online = false
			go(MP_BAR, ROOM_CANTINA)
	elif GameState.demo.is_empty():
		go(PLANET, ROOM_CANTINA)
	else:
		_begin_race()


func _begin_race() -> void:
	if GameState.demo.is_empty() and not GameState.online:
		var planet := int(GameState.hangar.tracks[GameState.track].planet)
		var bit := 1 << planet
		# swrObjHang_LoadScreen 0x4574fd..0x457566: play each planet movie once per loaded profile (unk3c / 0xe364f0).
		if GameState.planet_movies_seen & bit == 0:
			GameState.planet_movies_seen |= bit
			GameState.profile_meta["unk3c"] = int(GameState.profile_meta.get("unk3c", 0)) | bit
			_play_movie(PLANET_MOVIES[planet])
			if _movie_active:
				_movie_after = _load_race
				return
	_load_race()


func _load_race() -> void:
	set_process(false)                            # the scene change is deferred
	Sfx.stop_voices()
	Sfx.stop_id(0x1b)
	Sfx.stop_id(0xb6)
	GameState.save_game()
	Loading.change_scene("res://scenes/race.tscn", 0.0)


# --- planet / track select (state 12) ---

## InitTrackSprites: backgrounds (awards in the tournament), borders, planet images.
func _init_track_sprites() -> void:
	for c in 4:
		for i in 7:
			var id := c * 7 + i
			var tex := 95
			if GameState.tournament and c < 4:
				match GameState.best_place(c, i):
					1: tex = 94
					2: tex = 93
					3: tex = 92
			Ui320.set_slot(99 + id, tex)
			Ui320.set_slot(127 + id, 97)              # thin border (hangar field c4)
	Ui320.set_slot(98, 96)                           # selection glow (0x458adf)
	for p in 8:
		Ui320.set_slot(0x45 + p, 137 if p == 0 else 129 + p)


func _playable(c: int, i: int) -> bool:
	if GameState.all_tracks or GameState.online_all_unlocked:
		return true
	var mask: int
	if GameState.tournament:
		mask = GameState.tracks_unlocked[c] if c < 3 else GameState.circuits_completed
	else:
		mask = GameState.beat_global[c]
	return mask & (1 << i) != 0


func _sel_slot(idx := trk_sel, c := GameState.circuit) -> int:
	if idx < 0:
		return -1
	var seen := -1
	var size := int(GameState.hangar.circuit_sizes[c])
	for i in size:
		if _playable(c, i):
			seen += 1
			if seen == idx:
				return i
	return -1


func _sel_track() -> int:
	var slot := _sel_slot()
	return -1 if slot < 0 else GameState.circuit_track(GameState.circuit, slot)


func _enter_planet() -> void:
	_init_track_sprites()
	_track_hover_dirty = false
	_track_click_pending = false
	# e295a0 starts at 0, back from course info (or a re-entry) at 1
	trk_trans = 1.0 if prev_state == COURSE or prev_state == PLANET else 0.0
	if prev_state == VEHICLE or prev_state == SPLASH or prev_state < 0:
		GameState.circuit = 0
		_handle_circuits()
		trk_sel = 0
		var n := GameState.circuit_open_tracks(0)
		var last_slot := _sel_slot(n - 1, 0)
		if GameState.tournament and last_slot >= 0 and GameState.track_pays(0, last_slot):
			trk_sel = n - 1
	else:
		_handle_circuits()
		var size := int(GameState.hangar.circuit_sizes[GameState.circuit])
		var found := false
		var seen := 0
		for i in size:
			if GameState.circuit_track(GameState.circuit, i) == GameState.track:
				found = true
				break
			if _playable(GameState.circuit, i):
				seen += 1
		if found:
			trk_sel = clampi(seen, 0, maxi(GameState.circuit_open_tracks(GameState.circuit) - 1, 0))
	trk_target = trk_sel
	shown_circuit = GameState.circuit
	GameState.track = _sel_track()
	if GameState.track >= 0:
		shown_planet = int(GameState.hangar.tracks[GameState.track].planet)
	# SetupScreenScene cuts to camera 36 on room entry (37 when back from course info), then
	# FocusMenuItem moves smoothly to 37 (0x43b26d); same-room entries pan without snapping.
	if _room_changed:
		if prev_state == COURSE:
			cam_index(37, true)
		else:
			cam_index(36, true)
			cam_index(37)
	else:
		cam_index(37)


## HandleCircuits: clamp the circuit and the selection to what is open.
func _handle_circuits() -> void:
	GameState.circuit = clampi(GameState.circuit, 0, GameState.circuit_max())
	var n := maxi(GameState.circuit_open_tracks(GameState.circuit), 1)
	trk_sel = clampi(trk_sel, 0, n - 1)


func _planet(dt: float) -> void:
	var res := _step_planet_holo_visuals(dt, true, Ui320.t(541 if GameState.tournament else 542))
	var clicked := bool(res.clicked)
	var t := int(res.track)
	# SetMenuState(13) switches at once (0x43b7f0); course info keeps the holo at 1
	if (_pressed("ui_accept") or clicked) and t >= 0:
		_snd(0x54)
		go(COURSE, ROOM_CANTINA)
	elif _pressed("ui_cancel"):
		_snd(0x4d)
		go(VEHICLE, ROOM_CANTINA)


func _step_planet_holo_visuals(dt: float, allow_browse: bool, mode_label: String) -> Dictionary:
	if trk_target == trk_sel and shown_circuit == GameState.circuit:
		trk_trans = minf(trk_trans + TRANS_RATE * dt, 1.0)
		var sel_t := _sel_track()
		if sel_t >= 0:
			shown_planet = int(GameState.hangar.tracks[sel_t].planet)
	else:
		trk_trans -= TRANS_RATE * dt
		if trk_trans <= 0.0:
			trk_trans = 0.0
			trk_target = trk_sel
			shown_circuit = GameState.circuit
	var c := GameState.circuit
	var n := GameState.circuit_open_tracks(c)
	var clicked := false
	if allow_browse:
		clicked = _track_mouse(c)
		var d := _lr(dt)
		if d != 0:
			var s := trk_sel + d
			if s >= 0 and s < n:
				trk_sel = s
				_snd(0x58)
		if trk_trans >= 1.0 and ((Input.is_action_pressed("ui_left") and trk_sel <= 0)
				or (Input.is_action_pressed("ui_right") and trk_sel >= n - 1)):
			_snd(0x4b)
		if shown_circuit == c:
			if _pressed("ui_down") and c < GameState.circuit_max():
				GameState.circuit += 1
				_snd(0x58)
				trk_target = -1
				_handle_circuits()
			elif _pressed("ui_up") and c > 0:
				GameState.circuit -= 1
				_snd(0x58)
				trk_target = -1
				_handle_circuits()
			if (Input.is_action_pressed("ui_down") and c >= GameState.circuit_max()) \
					or (Input.is_action_pressed("ui_up") and c <= 0):
				_snd(0x4b)
	else:
		_track_click_pending = false
		_track_hover_dirty = false
	c = GameState.circuit
	var t := _sel_track()
	GameState.track = t

	ui.text(160, 54, "~c~s" + _track_name(t), GREEN)
	menu_axis_horizontal(55)
	ui.text(160, 34, Ui320.t(530 + shown_circuit), CIRCUIT_COL[shown_circuit])
	ui.text(160, 24, "~c~s" + mode_label, CYAN)
	_draw_tracks(shown_circuit)
	var a := trk_trans
	ui.sprite(0x45 + shown_planet, 160, 145, 1, 1, Color(1, 1, 1, a))     # top-left (0x43b4..)
	ui.text(224, 138, Ui320.t(PLANET_TEXT[shown_planet]), GREEN)
	_scrollbar(45, 84, 30, c > 0, c < GameState.circuit_max(), dt)
	_holo_p = shown_planet
	_holo_s = 0.5 * trk_trans
	return {"clicked": clicked, "track": t}


## Mouse comfort on track selection: hover over open tiles to preview/switch tracks, left-click
## to select & confirm, and mouse wheel up/down to switch circuits.
func _track_tile_at(c: int, m: Vector2) -> int:
	var sz := Ui320.sprite_size(98) * 0.6667
	var first := maxi(_sel_slot(trk_sel, c) - 6, 0)
	var size := int(GameState.hangar.circuit_sizes[c])
	var playable_idx := -1
	for i in size:
		if not _playable(c, i):
			continue
		playable_idx += 1
		var slot := i - first
		if slot >= 0 and slot <= 6 and Rect2(slot * 35.0 + 50.0, 89.0, minf(sz.x, 35.0), sz.y).has_point(m):
			return playable_idx
	return -1


func _track_mouse(c: int) -> bool:
	if shown_circuit != c or (pc != null and pc.visible and not pc.dialog.is_empty()):
		_track_click_pending = false
		return false
	if _track_hover_dirty:
		_track_hover_dirty = false
		var hov := _track_tile_at(c, _track_hover_pos)
		if hov >= 0 and hov != trk_sel:
			trk_sel = hov
			_snd(0x58)
	if _track_click_pending:
		_track_click_pending = false
		var hit := _track_tile_at(c, _track_click_pos)
		if hit >= 0:
			trk_sel = hit
			return true
	return false


func _input(e: InputEvent) -> void:
	if _movie_active:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_advance_movie()
		get_viewport().set_input_as_handled()
		return
	if state == INSPECT:
		if e is InputEventMouseMotion and (e.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_LEFT)) != 0:
			_inspect_drag += e.relative
			return
		if e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
			_inspect_pan_drag += e.relative
			return
		if e is InputEventMouseButton and e.pressed:
			if e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_inspect_wheel += -1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
				_inspect_zoom_dirty = true
				return
	if state in [PLANET, MP_TRACK_VOTE] and ui != null and not (pc != null and pc.visible and not pc.dialog.is_empty()):
		if e is InputEventMouseMotion:
			_track_hover_pos = ui.to_ui_pos(e.position)
			_track_hover_dirty = true
			return
		if e is InputEventMouseButton and e.pressed:
			var b: int = e.button_index
			if b == MOUSE_BUTTON_LEFT:
				_track_click_pos = ui.to_ui_pos(e.position)
				_track_click_pending = true
				return
			if b == MOUSE_BUTTON_WHEEL_UP or b == MOUSE_BUTTON_WHEEL_DOWN:
				var a := &"ui_up" if b == MOUSE_BUTTON_WHEEL_UP else &"ui_down"
				Input.action_press(a)
				_virt[a] = 1
				return
	# The original PC menus use their class-7 click hotspots, not wheel or drag gestures. Those
	# port extras stay off unless the debug flag was requested.
	if not mouse_extras:
		return


## DrawTracks: the track tiles of circuit c, scrolled so the selection stays in view.
func _draw_tracks(c: int) -> void:
	var size := int(GameState.hangar.circuit_sizes[c])
	var active_slot := _sel_slot(trk_sel, c)
	var first := maxi(active_slot - 6, 0)
	for i in size:
		var slot := i - first
		var x := slot * 35.0
		var a := 1.0 if shown_circuit == GameState.circuit else trk_trans
		if slot < 0:
			a /= -slot * 3.0
		elif slot > 6:
			a /= (slot - 6) * 3.0
		var playable := _playable(c, i)
		var beaten := GameState.best_place(c, i) != 0
		# the texts keep the circuit colour (grey when locked); only the tile turns white
		var tcol: Color = CIRCUIT_COL[c] if playable else Color8(128, 128, 128)
		tcol.a = a
		var col := Color(1, 1, 1, a) if playable and beaten else tcol
		var id := c * 7 + i
		ui.sprite(99 + id, x + 55, 94, 0.6667, 0.6667, col)
		if not GameState.tournament or GameState.track_pays(c, i):
			var num := "~f2~s%d" % (i + 1)
			ui.text(x + 60 - (5 if i + 1 >= 10 else 0), 109, num, tcol)
			ui.text(x + 67, 111, Ui320.t(585), tcol)
		elif not beaten:
			ui.text(x + 58, 111, Ui320.t(229), tcol)
		if i == active_slot and c == GameState.circuit:
			ui.sprite(98, x + 50, 89, 0.6667, 0.6667, Color(CYAN, a))
		else:
			var bc := Color(OLIVE, a) if playable else Color(0.5, 0.5, 0.5, a)
			ui.sprite(127 + id, x + 53, 92, 0.6667, 0.6667, bc)


# --- holo planet (DrawHoloPlanet 0x456800) ---

static func _rsign() -> float:                 # RandFloat 0x45cf00
	return 1.0 if randf() < 0.5 else -1.0


## Tilt, spin and moon orbits are rolled anew on every hangar visit (0x45adcd, 0x45af4f).
func _init_holo() -> void:
	# A rebuilt hangar must release the previous cache; clearing only its dictionaries
	# leaves the old planets visible beside the new instances.
	for h in _holo:
		if is_instance_valid(h.node):
			h.node.visible = false
			h.node.queue_free()
	for m in _moon_nodes:
		if is_instance_valid(m):
			m.visible = false
			m.queue_free()
	_moon_nodes.fill(null)
	for th: Node3D in _track_holos.values():
		if is_instance_valid(th):
			th.visible = false
			th.queue_free()
	_track_holos.clear()
	if is_instance_valid(_coin_node):
		_coin_node.visible = false
		_coin_node.queue_free()
	_coin_node = null
	_holo.clear()
	for p in 8:
		var tilt := randf() * 360.0
		if p != 6 and ((tilt > 45.0 and tilt < 135.0) or (tilt > 225.0 and tilt < 315.0)):
			tilt += 90.0
		var rate := (randf() * 10.0 + 5.0) * _rsign()
		if p == 6:
			rate *= 5.0
		var n: int = HOLO_MOONS[p]
		var moons := []
		for i in n:
			moons.append({
				angle = (i + randf()) * 360.0 / n,
				rate = (randf() * 15.0 + 45.0 - 20.0 * i) * _rsign(),
				r = Vector3((randf() * 10.0 + 65.0 + 40.0 * i) * _rsign(),
						(randf() * 10.0 + 65.0 + 40.0 * i) * _rsign(), (randf() * 40.0 + 5.0) * _rsign()),
				size = randf() * 0.15 + 0.075 + 0.15 * i})
		_holo.append({node = null, tilt = tilt, spin = randf() * 360.0, rate = rate, moons = moons})


func _load_holo(id: int, is_track_wireframe := false) -> Node3D:
	if not FileAccess.file_exists(DataPaths.path("models/%d.json" % id)):
		return null
	var m := OrigModel.new()
	if not m.load_model(id):
		m.free()
		return null
	add_child(m)
	if is_track_wireframe:
		m.set_tint(HOLO_TINT)   # visible approximation of the source's green holo wireframe
		m.set_emission_boost(0.55)
	else:
		# Track selection planets & moons preserve native cull=1 (Godot cull_front for CCW-outward
		# spheres) with depth testing enabled so the unlit back hemisphere never draws over the
		# cyan-lit front hemisphere and moons depth-sort cleanly around the planet.
		var holo_sh := OrigModel._shader(false, true, false, true, 1)
		for mat: ShaderMaterial in m._materials:
			mat.shader = holo_sh
		m.set_tint(Color(0.68, 0.94, 1.0))
		m.set_emission_boost(0.28)
	return m


func _hide_holo() -> void:
	for h in _holo:
		if h.node:
			h.node.visible = false
	for m in _moon_nodes:
		if m:
			m.visible = false
	for th: Node3D in _track_holos.values():
		if is_instance_valid(th):
			th.visible = false


func _hide_coin() -> void:
	if is_instance_valid(_coin_node):
		_coin_node.visible = false


## Every call turns all planets (rate/s) and moons (2 rate/s); only planet p is drawn, size s.
## Planet and moons tilt about the view axis and spin about the camera's up axis.
func _draw_holo(p: int, s: float, dt: float) -> void:
	for h in _holo:
		h.spin = fposmod(h.spin + h.rate * dt, 360.0)
		for m in h.moons:
			m.angle = fposmod(m.angle + 2.0 * m.rate * dt, 360.0)
	_hide_holo()
	_projector_fields(s > 0.0)
	if s <= 0.0 or p < 0 or p >= _holo.size():
		return
	var h: Dictionary = _holo[p]
	if h.node == null:
		h.node = _load_holo(HOLO_PLANET_MODELS[p])
		if h.node == null:
			return
	var b := cam.transform.basis
	var right := b.x
	var up := b.y
	var fwd := -b.z
	var tilt := Basis(fwd, deg_to_rad(h.tilt))
	var pos := _orig(HOLO_POS)
	var size := (0.15 if p == 6 else 1.847) * s
	h.node.transform = Transform3D(tilt * Basis(up, deg_to_rad(h.spin)) * Basis.from_scale(Vector3.ONE * size), pos)
	h.node.visible = true
	for i in h.moons.size():
		var m: Dictionary = h.moons[i]
		if _moon_nodes[i] == null:
			_moon_nodes[i] = _load_holo(HOLO_MOON_MODEL)
			if _moon_nodes[i] == null:
				return
		var a := deg_to_rad(m.angle)
		var off: Vector3 = right * (m.r.x * sin(a)) + fwd * (m.r.y * cos(a)) + up * (m.r.z * cos(a))
		_moon_nodes[i].transform = Transform3D(tilt * Basis(up, a) * Basis.from_scale(Vector3.ONE * m.size * s),
				pos + off * s * Pod.UNIT)
		_moon_nodes[i].visible = true


## DrawTrackPreview 0x456c70: 3D green track preview wireframe floating beside the planet holo
## in COURSE state, using the 25 per-track scale factors and world-space offset nudges.
func _draw_track_holo(t: int, s: float) -> void:
	for th: Node3D in _track_holos.values():
		if is_instance_valid(th):
			th.visible = false
	if s <= 0.0 or t < 0 or t >= HOLO_TRACK_MODELS.size():
		return
	var node: OrigModel = _track_holos.get(t)
	if not is_instance_valid(node):
		node = _load_holo(HOLO_TRACK_MODELS[t], true)
		if node == null:
			return
		_track_holos[t] = node
	node.set_tint(Color.WHITE)
	node.set_prim(Color8(0, 255, 0, 170 + randi_range(0, 60)))
	var b := cam.transform.basis
	var right := b.x
	var fwd := -b.z
	var pos := cam.position * 0.6667 + cam_at * 0.3333 + _orig(HOLO_TRACK_OFFS[t])
	var sc := s * 0.0018 * float(HOLO_TRACK_SCALES[t])
	node.transform = Transform3D(
			Basis(fwd, deg_to_rad(160.0)) * Basis(right, deg_to_rad(90.0)) * Basis.from_scale(Vector3.ONE * sc), pos)
	node.visible = true


## swrObjHang_PositionHoloNode 0x457140: 3D spinning Trugut coin (model 120) placed relative to the camera.
func _draw_coin(x: float, y: float, sc: float) -> void:
	if sc <= 0.0:
		_hide_coin()
		return
	if not is_instance_valid(_coin_node):
		if not FileAccess.file_exists(DataPaths.path("models/%d.json" % TRUGUT_COIN_MODEL)):
			return
		_coin_node = OrigModel.new()
		if not _coin_node.load_model(TRUGUT_COIN_MODEL):
			_coin_node.free()
			_coin_node = null
			return
		add_child(_coin_node)
	var b := cam.transform.basis
	var pos := cam.position + (b.x * (x + 18.0) + (-b.z) * 126.0 + b.y * (y - 20.0)) * Pod.UNIT
	_coin_node.transform = Transform3D(b * Basis.from_scale(Vector3.ONE * (0.04 * sc)), pos)
	_coin_node.visible = true


# --- course info (state 13) ---

enum { C_MIRROR, C_WINNINGS, C_HARDCORE, C_LAPS, C_RACERS, C_AI }


func _mirror_open() -> bool:
	if not GameState.tournament:
		return (GameState.unlock_flags & 0x20) != 0
	return GameState.beat_place[0] == 0x3fff and GameState.beat_place[1] == 0x3fff \
			and GameState.beat_place[2] == 0x3fff and GameState.beat_place[3] == 0xff


func _course_items() -> Array[int]:
	var e: Array[int] = []
	if _mirror_open():
		e.append(C_MIRROR)
	if GameState.tournament:
		var slot := _sel_slot()
		if slot >= 0 and GameState.track_pays(GameState.circuit, slot):
			e.append(C_WINNINGS)
			e.append(C_HARDCORE)
	else:
		e.append_array([C_LAPS, C_RACERS, C_AI])
	return e


func _enter_course() -> void:
	course_sel = 0
	if GameState.tournament:
		GameState.laps = 3
		GameState.racers = 12
	trk_trans = 1.0 if prev_state == PLANET else 0.0      # 0x43b8e8
	cam_index(37, _room_changed)


func _course(dt: float) -> void:
	trk_trans = minf(trk_trans + TRANS_RATE * dt, 1.0)
	_holo_p = int(GameState.hangar.tracks[GameState.track].planet)     # TrackInfo+9
	_holo_s = 0.5 * trk_trans
	_track_holo_t = GameState.track
	_track_holo_s = 0.5                                               # 0x43beb6
	var items := _course_items()
	if items.size() > 0:
		course_sel = clampi(course_sel, 0, items.size() - 1)
		if _pressed("ui_down"):
			course_sel = (course_sel + 1) % items.size()
			_snd(0x58)
		elif _pressed("ui_up"):
			course_sel = (course_sel + items.size() - 1) % items.size()
			_snd(0x58)
		var d := int(_pressed("ui_right")) - int(_pressed("ui_left"))
		if d != 0:
			_change_item(items[course_sel], d)
			_snd(0x58)

	var t := GameState.track
	ui.text(160, 37, "~c~s" + _track_name(t), GREEN)
	menu_axis_horizontal(38)
	var rec: Dictionary = GameState.records[t * 2 + int(GameState.mirror)]
	_draw_record(100, 55, 0, rec.time3, rec.name3)
	_draw_record(220, 55, 3, rec.lap, rec.name_lap)
	if float(rec.time3) < GameState.RECORD_EMPTY:
		_holder(100, 84, int(rec.pilot3), 0x17)
	if float(rec.lap) < GameState.RECORD_EMPTY:
		_holder(220, 204, int(rec.pilot_lap), 0x2e)
	var fav := int(GameState.hangar.tracks[t].favourite)
	ui.text(240, 130, Ui320.t(529), CYAN)
	ui.text(240, 137, "~f4~c~s" + GameState.pilot_name(fav), OLIVE)
	ui.sprite(fav, 208, 145, 1.0, 1.0)
	var slot := _sel_slot()
	if GameState.tournament and slot >= 0 and GameState.track_pays(GameState.circuit, slot):
		var req := GameState.required_place(GameState.circuit, slot)
		ui.text(160, 115, Ui320.t(527 if req == 3 else 528), OLIVE)

	var labels := []
	var values := []
	for it in items:
		match it:
			C_MIRROR:
				labels.append(Ui320.t(655))
				values.append(Ui320.t(232 if GameState.mirror else 233))
			C_WINNINGS:
				labels.append(Ui320.t(222))
				values.append(Ui320.t(222 + GameState.winnings))
			C_HARDCORE:
				labels.append("~f4~sHARDCORE")      # own option, matching the surrounding text
				values.append(Ui320.t(232 if GameState.hardcore else 233))
			C_LAPS:
				labels.append(Ui320.t(214))
				values.append("%d" % GameState.laps)
			C_RACERS:
				labels.append(Ui320.t(216))
				values.append("%d" % GameState.racers)
			C_AI:
				labels.append(Ui320.t(218))
				values.append(Ui320.t(GameState.ai_speed_key(GameState.ai_speed)))
	var hard_row := items.find(C_HARDCORE)
	var prize_y := 0.0
	var prize_rows := 0
	if items.has(C_WINNINGS):
		prize_y = 160.0 + items.find(C_WINNINGS) * 10
		for place in range(1, 5):
			var p := GameState.prize(place)
			if p <= 0:
				continue
			prize_rows += 1
			ui.text(45, prize_y + prize_rows * 10, Ui320.t(225 + place), CYAN)
			ui.text(105, prize_y + prize_rows * 10, "~f0~r~s%d" % p, OLIVE)
	if hard_row < 0:
		text_menu(30, 160, 10, labels, course_sel)
		for i in values.size():
			ui.text(85, 160 + i * 10, values[i], CYAN)
	else:
		# Own option, kept below the original prize table (docs/menues.md).
		text_menu(30, 160, 10, labels.slice(0, hard_row), course_sel)
		for i in hard_row:
			ui.text(85, 160 + i * 10, values[i], CYAN)
		var wave := (sin(phase * TAU) + 1.0) * 0.5
		var pulse := OLIVE * wave + GREEN * (1.0 - wave)
		pulse.a = 1.0
		# Own option: below the prize table but right of the BACK button, left of OK.
		var hx := 150.0
		var hy := prize_y + (prize_rows + 1) * 10
		ui.text(hx, hy, labels[hard_row], pulse if course_sel == hard_row else CYAN)
		ui.text(hx + 50.0, hy, values[hard_row], CYAN)

	if _pressed("ui_accept"):
		_snd(0x54)
		go(MAIN)
	elif _pressed("ui_cancel"):
		_snd(0x4d)
		go(PLANET, ROOM_CANTINA)


func _change_item(it: int, d: int) -> void:
	match it:
		C_MIRROR:
			GameState.mirror = not GameState.mirror
		C_WINNINGS:
			GameState.winnings = wrapi(GameState.winnings - 1 + d, 0, 3) + 1
		C_HARDCORE:
			GameState.hardcore = not GameState.hardcore
		C_LAPS:
			GameState.laps = wrapi(GameState.laps - 1 + d, 0, 5) + 1
		C_RACERS:
			const STEPS := [1, 2, 4, 8, 12]
			var i := maxi(STEPS.find(GameState.racers), 0)
			GameState.racers = STEPS[wrapi(i + d, 0, STEPS.size())]
		C_AI:
			GameState.ai_speed = wrapi(GameState.ai_speed + d, 0, 4)


## DrawRecord (0x4403e0): heading, time (or the empty placeholder) and holder name.
func _draw_record(x: float, y: float, kind: int, time: float, holder: String) -> void:
	ui.text(x, y, Ui320.t(545 if kind == 0 else 546), CYAN)
	if time >= GameState.RECORD_EMPTY:
		ui.text(x, y + 7, "~c~s--:--.--- ---", CYAN)
	else:
		ui.text(x, y + 7, "~c~s" + Race.fmt_time(time), CYAN)
		ui.text(x, y + 15, "~f4~c~s" + holder, CYAN)


func _holder(x: float, sx: float, p: int, slot_base: int) -> void:
	ui.text(x, 78, "~f4~c~s" + GameState.pilot_name(p), OLIVE)
	ui.sprite(GameState.base_pilot(p) + slot_base, sx, 85, 0.5, 0.5)


# --- Watto's shop (state 7: parts, active_menu 1 = pit droids) ---

const DLG_HIDDEN := -300.0
const DLG_OPEN := 20.0
const DLG_SPEED := 1200.0          # PositionHoloNode 0x43daf8: direction · -300 · 4 units/s

var shop_items: Array = []         # [cat, level, health]
var shop_sel := 0
var shop_detail := false           # 0x50c470: the buy dialog is open
var dlg_sel := 0                   # 0xe99400
var dlg_y := DLG_HIDDEN            # 0xe99358
var shop_from_inspect := false     # 0x50c47c
var shop_back := INSPECT           # grid the shop was opened from (6 or 8)
var _junkyard_voice_greeted := false
var _junkyard_voice_pending := false
var _shop_voice_greeted := false
var _shop_voice_pending := false


func _enter_watto() -> void:
	# the shop scene reloads 0x74..0x81 (LoadPartsUIElements 0x4580e0 from LoadScreenAssets
	# 0x458d61); InitTrackSprites points 0x7f.. at the track borders
	Ui320.reset_slots(0x74, 0x81)
	shop_from_inspect = prev_state == INSPECT or prev_state == DROIDS
	if shop_from_inspect:
		shop_back = prev_state
	shop_detail = false
	_junkyard_voice_greeted = false
	_junkyard_voice_pending = false
	_shop_voice_greeted = false
	_shop_voice_pending = false
	dlg_y = DLG_HIDDEN
	if state == JUNKYARD and GameState.junkyard.is_empty():
		GameState.generate_junkyard()
	if active_menu == 1 and state == WATTO:
		shop_detail = true
		dlg_sel = 1 if GameState.truguts < 1000 else 0
	else:
		shop_items = _stock()
		shop_sel = clampi(shop_sel, 0, maxi(shop_items.size() - 1, 0))
		if shop_from_inspect:
			# entered from the hangar: focus the first offer of the chosen part
			for i in shop_items.size():
				if shop_items[i][0] == insp_sel:
					shop_sel = i
					break
	if state == JUNKYARD:
		_junk_camera(_room_changed)
		_junk_build()
		# UpdateJunkyard 0x43acb3 only speaks when the fade flag 0x10 and the menu flag
		# 0x20 meet: once on entering, then after a menu state change, not on a timer.
		_junkyard_voice_pending = true
	elif active_menu == 1:
		cam_index(2, _room_changed)    # FocusMenuItem(2): the droids for sale
		_droids_build()
	else:
		if _room_changed:
			cam_index(1, true)         # SetupScreenScene 0x459517: cut to shop cam 1 on room entry
		_shop_camera(false)            # FocusMenuItem(1) + BeginCameraMove(1) to counter
		_shop_return = false
		_swing = 0.0
		_swing_amp = 0.0
		_shop_build()
	if state == WATTO:
		_watto_build()
		_shop_voice_pending = true


func _stock() -> Array:
	return GameState.junkyard_stock() if state == JUNKYARD else GameState.shop_stock()


## BeginCameraMove(1) 0x45c9d0 for HangCameraState_CounterBuyParts: the counter eye is
## jittered; x = (rand*10+180)*rand, y = rand*125-375, z = rand*30+40; the look-at is the
## counter mirrored across that eye (holo = 2*counter-eye).
func _shop_camera(instant := false) -> void:
	focus_menu_item(1)                 # 0x43774b; BeginCameraMove(1) follows at 0x43775c
	var counter := Vector3(SHOP_COUNTER[0],SHOP_COUNTER[1],SHOP_COUNTER[2])
	# BeginCameraMove 0x45ca5d: RandFloat first (returns -1 or +1), then the x/y/z draws.
	var sign := -1.0 if randf() < 0.5 else 1.0
	var eye := Vector3(counter.x+(randf()*10.0+180.0)*sign,
			counter.y+randf()*125.0-375.0,randf()*30.0+40.0)
	cam_look(_orig(eye),_orig(counter*2.0-eye),instant)


## Junkyard cameras 4..19 look at the 16 heaps, 3 is the overview.
## BeginCameraMove(1) (zoom=true, 0x45ca1c) zooms eye to 0.3333*eye + 0.6667*at.
func _junk_camera(instant := false, zoom := false) -> void:
	var cam_i := 3
	if not shop_items.is_empty():
		var it: Array = shop_items[shop_sel]
		for j in GameState.junkyard.size():
			var s: Array = GameState.junkyard[j]
			if s[0] == it[0] and s[1] == it[1] and s[2] == it[2]:
				cam_i = 4 + j
				break
	cam_state = cam_i
	var c: Dictionary = GameState.hangar.cameras[cam_i]
	var eye := _orig(c.eye)
	var at := _orig(c.at)
	if zoom:
		eye = eye.lerp(at, 2.0 / 3.0)
	cam_look(eye, at, instant)


func _hide_part() -> void:
	for e in _junk:
		(e[1] as Node3D).queue_free()
	_junk.clear()
	for e in _shop:
		if e[0]:
			(e[0] as Node3D).queue_free()
	_shop.clear()
	if _inst:
		_inst.queue_free()
		_inst = null
	_inst_model = -1


## Camera basis with the buy-view tumble (0x455dc0): 4t about up, 45 deg about forward, -t about up.
func _tumble(c: Transform3D) -> Basis:
	return c.basis.orthonormalized() * Basis(Vector3.UP, deg_to_rad(-_spin)) \
			* Basis(Vector3.FORWARD, deg_to_rad(45.0)) * Basis(Vector3.UP, deg_to_rad(4.0 * _spin))


## 0x456000: while the buy dialog is open, the installed part of the category tumbles in the
## right window (camera right 6, forward 30, up 3.5, scale 0.004). Shop and junkyard.
func _holo_update(c: Transform3D) -> void:
	var model := -1
	if shop_detail and not shop_items.is_empty():
		var cat: int = shop_items[shop_sel][0]
		model = int(GameState.upgrade(cat, GameState.levels[cat]).model)
	if model != _inst_model:
		_inst_model = model
		if _inst:
			_inst.queue_free()
			_inst = null
		if model > 0:
			_inst = OrigModel.new()
			if _inst.load_model(model):
				add_child(_inst)
			else:
				_inst.free()
				_inst = null
	if _inst:
		_inst.transform = Transform3D(_tumble(c) * INST_SCALE, c * _orig(INST_NEAR))


# --- Watto's parts (UpdatePartMenuLayout 0x43dba0, UpdateStatPartModels 0x455dc0) ---
const SHOP_CENTRE := [12.0, -116.0]    # 0x4ac7ac / 0x4ac850: the shelf arc
const SHOP_RADIUS := 256.0             # 0x4ac9bc
const SHOP_Z := 106.0
const SHOP_COUNTER := [-14.0, 101.0, 35.0]  # wattoCounterEyePos 0x4c4558: the selected part
const INST_NEAR := [6.0, 30.0, 3.5]    # 0x456000
const INST_SCALE := 0.004

var _shop: Array = []          # per offer: [OrigModel, pos, from, to, yaw]
var _shop_t := 1.0             # 0x50c56c, 0..1 over JUNK_LERP
var _shop_return := false      # 0x50c954: the part flies from the camera back to the counter
var _swing := 0.0              # 0x50c938
var _swing_amp := 0.0          # 0x50c93c
var _inst: OrigModel
var _inst_model := -1
var _watto_model: OrigModel
const SHOP_PLAYER_TARGET := Vector3(0,0,-60) # 0x4597a9: run target at the counter


## Watto is model 110 in the local model archive. The room archive contains the counter but no
## actor node, so the shop screen places his animated puppet beside it.
func _watto_build() -> void:
	if _watto_model:
		return
	_watto_model = ElmoActor.new()
	var pos: Vector3 = ElmoActor.WAYPOINTS[4]
	var yaw := rad_to_deg(atan2(pos.x-12.0,-116.0-pos.y))
	_watto_model.voices = true
	if not _watto_model.setup(110,3,pos,yaw,0x1d):
		_watto_model.free()
		_watto_model = null
		return
	add_child(_watto_model)
	# SetupScreenScene 0x459604..0x45971d: one of the five source species at waypoint 13/14.
	# Its Elmo id 0x13..0x17 selects command 0x2e/0x32/0x37/0x3c/0x41; racers are not customers.
	if not _shop_guest:
		var guest: Array = _shop_guest_species()
		var guest_slot := randi_range(13,14)
		var guest_pos: Vector3 = ElmoActor.WAYPOINTS[guest_slot]
		var guest_yaw := rad_to_deg(atan2(guest_pos.x-pos.x,pos.y-guest_pos.y))
		if guest_slot == 13:
			guest_yaw -= randf() * 90.0
		_shop_guest = ElmoActor.new()
		if _shop_guest.setup(guest[0],guest[1],guest_pos,guest_yaw,guest[2]):
			add_child(_shop_guest)
		else:
			_shop_guest.free()
			_shop_guest = null
	_shop_player = ElmoActor.new()
	var player_start := Vector3(-20, -100, -60)      # 0x4597d0
	var player_yaw := -11.309931755                   # 0x4597bc
	if _shop_player.setup(int(GameState.pods[GameState.pilot].puppet),2,player_start,player_yaw,0x13):
		_shop_player.focus_height = float(GameState.pods[GameState.pilot].scale)
		add_child(_shop_player)
		_shop_player.walk_to(SHOP_PLAYER_TARGET)
	else:
		_shop_player.free()
		_shop_player = null


## 0x4596d5..0x45971d: ecx = 0x17 - int(rand*5), mapping ids 0x13..0x17 to commands
## 0x2e, 0x32, 0x37, 0x3c, 0x41. The model/type pairs are those loaded for those Elmo ids.
const SHOP_SPECIES := [[247,10,0x2e],[246,9,0x32],[319,11,0x37],[248,12,0x3c],[245,8,0x41]]


func _shop_guest_species() -> Array:
	return SHOP_SPECIES.pick_random()


func _watto_free() -> void:
	if _watto_model:
		_watto_model.queue_free()
		_watto_model = null
	if _shop_player:
		_shop_player.queue_free()
		_shop_player = null
	if _shop_guest:
		_shop_guest.queue_free()
		_shop_guest = null


## Pilot command19/1a and Watto replies23..26 (0x46755a,0x4675f8).
func _shop_reaction(bought: bool) -> void:
	if state == JUNKYARD:
		# The original returns to UpdateJunkyard after the buy/cancel fade; the menu flag
		# 0x20 is set again, so exactly one random scrap-yard line follows.
		_junkyard_voice_pending = true
		return
	if state != WATTO:
		return
	if _shop_player:
		_shop_player.play_state(0x19 if bought else 0x1a)
	if randf() < 0.75:
		Sfx.voice_random(2,0,[0xa,0xb,0xc,0xd,0x12] if bought else [2,0x1f,7,8,9])
	else:
		Sfx.voice_random(0,GameState.base_pilot(GameState.pilot),[2,2,2,2,2] if bought else [3,3,3,5,5])
	if _watto_model:
		var cmd: int = _watto_model.command
		if cmd == 0x20:
			_watto_model.play_state(0x25 if bought else 0x26)
		elif cmd == 0x1d:
			_watto_model.play_state(0x23 if bought else 0x24)


## keep: position the selected part keeps (after a buy it stays in front of the camera).
func _shop_build(keep = null) -> void:
	_hide_part()
	for it in shop_items:
		var m := OrigModel.new()
		if m.load_model(int(GameState.upgrade(it[0], it[1]).model)):
			add_child(m)
		else:
			m.free()
			m = null
		_shop.append([m, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 0.0])
	_shop_layout(true)
	if keep != null and not _shop.is_empty():
		_shop[shop_sel][1] = keep


func _shop_yaw(p: Array) -> float:
	return rad_to_deg(atan2(p[0] - SHOP_CENTRE[0], SHOP_CENTRE[1] - p[1])) - 90.0


## Relayout (flag 0x50c474): the shelf parts on an arc at (sel - i + 9)·10 deg, the selected one
## on the counter, in the buy view in front of the camera. Linear flight from where each part is.
## Camera-side points start or end at 0.2·part + 0.8·eye: at scale 0.01 that looks the same.
func _shop_layout(instant := false) -> void:
	var c := cam.global_transform
	var counter := _orig(SHOP_COUNTER)
	for i in _shop.size():
		var e: Array = _shop[i]
		var from: Vector3 = e[1]
		var to: Vector3
		if i == shop_sel:
			e[4] = _shop_yaw(SHOP_COUNTER)
			if shop_detail:
				to = c * _orig(JUNK_NEAR)
				from = from * 0.2 + c.origin * 0.8
			elif _shop_return:
				to = counter * 0.2 + c.origin * 0.8
			else:
				to = counter
		else:
			var a := deg_to_rad((shop_sel - i + 9) * 10.0)
			var p := [SHOP_CENTRE[0] + SHOP_RADIUS * cos(a), SHOP_CENTRE[1] + SHOP_RADIUS * sin(a), SHOP_Z]
			to = _orig(p)
			e[4] = _shop_yaw(p)
		e[2] = to if instant else from
		e[3] = to
		e[1] = e[2]
	_shop_t = 1.0 if instant else 0.0


func _shop_step(dt: float) -> void:
	_spin = fmod(_spin + dt * SPIN_RATE, 360.0)
	_swing_amp = move_toward(_swing_amp, 0.0, dt)
	_swing = maxf(_swing - dt, 0.0)
	if _shop_t < 1.0:
		_shop_t = minf(_shop_t + dt / JUNK_LERP, 1.0)
		for e in _shop:
			e[1] = (e[2] as Vector3).lerp(e[3], _shop_t)
		if _shop_t >= 1.0 and _shop_return:
			_shop_return = false
			_shop[shop_sel][1] = _orig(SHOP_COUNTER)


func _shop_place() -> void:
	var c := cam.global_transform
	# shelf parts swing like a pendulum after left/right
	var pitch := deg_to_rad(cos(deg_to_rad((1.5 - _swing) * 360.0)) * _swing_amp * 45.0)
	for i in _shop.size():
		var e: Array = _shop[i]
		if e[0] == null:
			continue
		var pos: Vector3 = e[1]
		var b: Basis
		if i == shop_sel and (shop_detail or _shop_return):
			if shop_detail:
				e[3] = c * _orig(JUNK_NEAR)
				pos = e[3] if _shop_t >= 1.0 else (e[2] as Vector3).lerp(e[3], _shop_t)
				e[1] = pos
			b = _tumble(c) * JUNK_NEAR_SCALE
		elif i == shop_sel:
			b = Basis(Vector3.UP, deg_to_rad(e[4])) * JUNK_SCALE
		else:
			b = Basis(Vector3.UP, deg_to_rad(e[4])) * Basis(Vector3.RIGHT, pitch) * JUNK_SCALE
		(e[0] as Node3D).transform = Transform3D(b, pos)
	_holo_update(c)


func _shop_update(dt: float) -> void:
	_shop_step(dt)
	_shop_place()


# --- junkyard parts (LayoutVehicleSelectIcons 0x45aa0a, UpdatePartMenuLayout 0x43df7f,
# UpdateStatPartModels 0x455dc0) ---
const JUNK_Z := -130.0                 # parts lie at the heap cameras' at-points, z -130
const JUNK_SCALE := 0.05               # 0x455e08
const JUNK_NEAR := [-8.0, 40.0, 4.0]   # 0x4c4564: buy view, camera right/forward/up
const JUNK_NEAR_SCALE := 0.01          # 0x455f7c
const JUNK_LERP := 0.2                 # 0x43dbb3: flight heap <-> camera in seconds
const SPIN_RATE := 40.0                # 0x457701: spin timer 0x50c8f0, degrees/s

var _junk: Array = []                  # [heap slot, OrigModel]
var _junk_k := 0.0                     # 0 on the heap, 1 in front of the camera
var _spin := 0.0


func _junk_build() -> void:
	_hide_part()
	for j in GameState.junkyard.size():
		var s: Array = GameState.junkyard[j]
		if s[0] < 0:
			continue
		var m := OrigModel.new()
		if not m.load_model(int(GameState.upgrade(s[0], s[1]).model)):
			m.free()
			continue
		add_child(m)
		_junk.append([j, m])
	_junk_k = 0.0
	_junk_update(0.0)


func _junk_step(dt: float) -> void:
	_spin = fmod(_spin + dt * SPIN_RATE, 360.0)
	_junk_k = move_toward(_junk_k, 1.0 if shop_detail else 0.0, dt / JUNK_LERP)


func _junk_place() -> void:
	var sel := -1
	if not shop_items.is_empty():
		var it: Array = shop_items[shop_sel]
		for j in GameState.junkyard.size():
			var s: Array = GameState.junkyard[j]
			if s[0] == it[0] and s[1] == it[1] and s[2] == it[2]:
				sel = j
				break
	var c := cam.global_transform
	for e in _junk:
		var at: Array = GameState.hangar.cameras[4 + e[0]].at
		var heap := _orig([at[0], at[1], JUNK_Z])
		var m: Node3D = e[1]
		if e[0] != sel:
			m.transform = Transform3D(Basis.from_scale(Vector3.ONE * JUNK_SCALE), heap)
			continue
		var b := Basis.from_scale(Vector3.ONE * JUNK_SCALE)
		if shop_detail:
			b = _tumble(c) * JUNK_NEAR_SCALE
		m.transform = Transform3D(b, heap.lerp(c * _orig(JUNK_NEAR), _junk_k))
	_holo_update(c)


## Every part on its heap, unturned at 0.05; the one in the buy dialog flies to the camera
## (lerped) and tumbles there: spin 4t about up, 45 deg about forward, -t about up.
func _junk_update(dt: float) -> void:
	_junk_step(dt)
	_junk_place()


## swrObjHang_UpdateWattoShop 0x4376c0 / UpdateJunkyard 0x43abc0: menu events, voices and
## the buy/sell dialogs of both rooms.
func _watto(dt: float) -> void:
	if state == JUNKYARD:
		# UpdateJunkyard 0x43acb3: the greeting 0x35 once, then one of the five scrap-yard
		# lines per menu event (fade flag 0x10 + menu flag 0x20), not on a timer.
		if _junkyard_voice_pending:
			_junkyard_voice_pending = false
			if not _junkyard_voice_greeted:
				_junkyard_voice_greeted = true
				Sfx.voice(2, 0, 0x35)
			else:
				Sfx.voice_random(2, 0, [0x1f, 0x25, 0x2f, 0x33, 0x37])
	elif state == WATTO:
		# PlayWattoVoiceLines_Maybe 0x437ea0: greeting 1 (0xf for the droid menu) once,
		# then one of the five source lines per menu event (flags 0x10/0x20), not on a timer.
		if _shop_voice_pending:
			_shop_voice_pending = false
			var droid_menu := active_menu == 1
			if not _shop_voice_greeted:
				_shop_voice_greeted = true
				Sfx.voice(2, 0, 0xf if droid_menu else 1)
			else:
				Sfx.voice_random(2, 0, [0x29, 0x2e, 0x2f, 0x30, 0xc] if droid_menu
						else [0x16, 0x17, 0x1e, 0x1f, 0x38])
	var open := DLG_OPEN if shop_detail else DLG_HIDDEN
	dlg_y = move_toward(dlg_y, open, DLG_SPEED * dt)
	if active_menu == 1:
		_pit_droids()
		return
	if shop_items.is_empty():
		_title(102)
		if _pressed("ui_cancel") or _pressed("ui_accept"):
			_leave_watto()
		return
	var it: Array = shop_items[shop_sel]
	var u := GameState.upgrade(it[0], it[1])
	if state == JUNKYARD:
		_junk_update(dt)
	else:
		_shop_update(dt)

	# title with the arrows, stats with the part's preview (ComputeUpgradedStats)
	if not shop_detail:                # 0x4378f3: only without the buy dialog
		ui.text(160, 25, "~c~s" + Ui320.translate_raw(str(u.name)), CYAN)
		menu_axis_horizontal(26)
	var lv := GameState.levels.duplicate()
	var hp := GameState.healths.duplicate()
	lv[it[0]] = it[1]
	hp[it[0]] = it[2]
	stats_panel(20, 135, GameState.stat_bars(GameState.stats_for(GameState.pilot)),
			GameState.stat_bars(GameState.stats_for(GameState.pilot, lv, hp)), it[0])
	if dlg_y > DLG_HIDDEN:
		_part_dialog(dlg_y, it)

	# NavigateVehicleSelect 0x469c30 stops at both ends; the original also navigates
	# while the buy dialog is open, so the next part flies into the dialog.
	var d := _lr(dt)
	if d != 0 and shop_sel + d >= 0 and shop_sel + d < shop_items.size():
		shop_sel += d
		_snd(0x58)
		if state == JUNKYARD:
			_junk_camera(false, shop_detail)
		else:
			_shop_layout()
		it = shop_items[shop_sel]
		dlg_sel = 0
	if not shop_items.is_empty() and ((Input.is_action_pressed("ui_left") and shop_sel <= 0)
			or (Input.is_action_pressed("ui_right") and shop_sel >= shop_items.size() - 1)):
		_snd(0x4b)
	# 0x437d22: held left/right winds up the shelf swing (only without the dialog)
	if state == WATTO and not shop_detail:
		if Input.is_action_pressed("ui_right") and shop_sel < shop_items.size() - 1:
			_swing = minf(_swing + 50.0 * dt, 1.5)
			_swing_amp = maxf(_swing_amp - 5.5 * dt, -1.0)
		if Input.is_action_pressed("ui_left") and shop_sel > 0:
			_swing = minf(_swing + 50.0 * dt, 1.5)
			_swing_amp = minf(_swing_amp + 5.5 * dt, 1.0)
	var affordable := GameState.affordable(it[0], it[1], it[2])
	if shop_detail:
		if not affordable:
			dlg_sel = 1
		if _pressed("ui_up") or _pressed("ui_down"):
			if affordable:
				dlg_sel ^= 1
				_snd(0x58)
		if not affordable and (Input.is_action_pressed("ui_up") or Input.is_action_pressed("ui_down")):
			_snd(0x4b)
	if _pressed("ui_accept"):
		_snd(0x54)
		if not shop_detail:
			shop_detail = true
			dlg_sel = 0
			if state == WATTO:
				_shop_layout()
				_shop_voice_pending = true
			else:
				_junk_camera(false, true)
		else:
			var old_level: int = GameState.levels[it[0]]
			var old_health: int = GameState.healths[it[0]]
			var keep = _shop[shop_sel][1] if shop_sel < _shop.size() else null
			var bought := dlg_sel == 0 and GameState.buy(it[0], it[1], it[2], state == JUNKYARD)
			_shop_reaction(bought)
			if bought:
				if state == JUNKYARD:
					shop_items = _stock()
					shop_sel = clampi(shop_sel, 0, maxi(shop_items.size() - 1, 0))
					_junk_build()
				else:
					# SwapSelectedPart 0x440800: swap the worn installed part into this slot in place.
					shop_items[shop_sel] = [it[0], old_level, old_health]
					_shop_build(keep)
			_shop_close()
	elif _pressed("ui_cancel"):
		_snd(0x4d)
		if shop_detail:
			_shop_reaction(false)
			_shop_close()
		else:
			_leave_watto()


## Buy or cancel closes the dialog (0x437c2a, 0x437cb1): the part returns to the counter.
func _shop_close() -> void:
	shop_detail = false
	if state == WATTO:
		_shop_return = true
		_shop_layout()
		_shop_voice_pending = true
	elif state == JUNKYARD:
		_junk_camera(false, false)


func _leave_watto() -> void:
	if shop_from_inspect:
		go(shop_back, ROOM_HANGAR)
	else:
		go(MAIN)


## DrawStatBar (4557e0): a part's condition (health 0..255) as an upright bar, black above,
## green (whole) to red (worn) below. On the part grid (state 8 in the original) it stands at
## x, y; elsewhere at x + 3, y + 1 and w − 2 wide. Alpha in 0..255.
func _stat_bar(x: float, y: float, health: int, alpha: float, w: float, h: float, grid := false) -> void:
	var v := health / 255.0
	if not grid:
		x += 3
		y += 1
		w -= 2
	var a := alpha / 255.0
	ui.rect(x, y, w, h * (1 - v), Color(0, 0, 0, a))
	ui.rect(x, y + h * (1 - v), w, h * v, Color(1 - v, v, 0, a))


## DrawPartShopScreen: the new part (left), the installed one (right), prices, BUY/CANCEL.
func _part_dialog(o: float, it: Array) -> void:
	var cat: int = it[0]
	var a := o - 3.0
	var b := o - 5.0
	var u := GameState.upgrade(cat, it[1])
	var old := GameState.upgrade(cat, GameState.levels[cat])
	var price := GameState.cost(cat, it[1], it[2])
	var trade := GameState.trade_in(cat)
	ui.sprite(0x7b, 30, a, 1, 1, OLIVE)
	ui.sprite(0x78, 34, a + 4, 1, 1, CYAN)
	ui.text(0x56, a + 6, "~f4~c~s" + Ui320.translate_raw(str(u.name)), CYAN)
	ui.sprite(0x80, 33, a + 0x13, 1, 1, CYAN)
	ui.sprite(0x79, 0x2a, a + 0x10, 1, 1, CYAN)
	ui.text(0x2c, a + 0x12, Ui320.t(246), CYAN)
	ui.text(0x87, a + 0x12, "~r~s%d" % price, CYAN)
	ui.sprite(0x7a, 0x29, a + 0x1b, 1, 1, CYAN)
	_stat_bar(0x88, a + 0x11, it[2], 254, 10, 41)

	ui.sprite(0x7f, 0xae, b, 1, 1, OLIVE)
	ui.sprite(0x7d, 0xb3, b + 5, 1, 1, CYAN)
	ui.text(0xb6, b + 6, Ui320.t(248), CYAN)
	ui.sprite(0x81, 0xb2, b + 0x14, 1, 1, CYAN)
	ui.sprite(0x7c, 0xbe, b + 0x17, 1, 1, CYAN)
	ui.text(0xee, b + 0x1a, "~f4~c~s" + Ui320.translate_raw(str(old.name)), CYAN)
	ui.sprite(0x7e, 0xd6, b + 0x28, 1, 1, CYAN)
	_stat_bar(0xff, b + 0x30, GameState.healths[cat], 254, 7, 26)

	for i in 2:
		var y := b + 0x5d + 11 * i
		ui.sprite(0x76 + i, 0xc2, y, 1, 1, CYAN)
		ui.sprite(0x74 + i, 0xdb, b + 0x7c + 13 * i, 1, 1, CYAN)
		ui.text(0xc4, y + 3, "~f4" + Ui320.t(250 + i), CYAN)
		ui.text(0x114, y + 3, "~f4~r~s%d" % (trade if i == 0 else price - trade), CYAN)
	text_menu(0xfc, b + 0x7e, 0xd, [Ui320.t(254), Ui320.t(257)], dlg_sel)
	_truguts(b + 0xb4, price - trade)


## The trugut count at the bottom right of a buy dialog, its label 15 above; red when it
## doesn't cover cost.
func _truguts(y: float, cost: int, show_coin := true) -> void:
	ui.text(0xfe, y - 15, Ui320.t(599), OLIVE)
	var col := CYAN if GameState.truguts >= cost else Color8(255, 0, 0)
	ui.text(0x122, y, "~r~sX %d" % GameState.truguts, col)
	if show_coin:
		var coin_y := 20.0 - (dlg_y - 20.0) * 0.326 - 26.5   # -6.5 at DLG_OPEN = 20.0 (0x43f273)
		_coin_req = Vector4(5.0, coin_y, 1.0, 1.0)


## BuyPitdroidsMenu (43f380): one droid for 1000 truguts, up to four.
func _pit_droids() -> void:
	var b := dlg_y - 5.0
	ui.sprite(0x7f, 0xae, b, 1, 1, OLIVE)
	ui.sprite(0x81, 0xb2, b + 0x14, 1, 1, CYAN)
	ui.sprite(0x7c, 0xbe, b + 0x17, 1, 1, CYAN)
	ui.text(0xc1, b + 0x1a, Ui320.t(589), CYAN)
	for i in 3:
		ui.text(0x63, b + 0x1e + 8 * i, Ui320.t(590 + i), CYAN)
	ui.sprite(0x76, 0xc2, b + 0x68, 1, 1, CYAN)
	ui.text(0xc4, b + 0x6b, "~f4" + Ui320.t(251), CYAN)
	ui.text(0x114, b + 0x6b, "~f4~r~s%d" % 1000, CYAN)
	for i in 2:
		ui.sprite(0x74 + i, 0xdb, b + 0x7c + 13 * i, 1, 1, CYAN)
	text_menu(0xfc, b + 0x7e, 0xd, [Ui320.t(254), Ui320.t(257)], dlg_sel)
	_truguts(b + 0xb4, 1000, _cam_t >= 1.0)
	var affordable := GameState.truguts >= 1000
	if not affordable:
		dlg_sel = 1
	if _pressed("ui_up") or _pressed("ui_down"):
		if affordable:
			dlg_sel ^= 1
			_snd(0x58)
	if not affordable and (Input.is_action_pressed("ui_up") or Input.is_action_pressed("ui_down")):
		_snd(0x4b)
	if _pressed("ui_accept"):
		_snd(0x54)
		if dlg_sel == 0 and GameState.buy_pit_droid():
			_droid_bought()
			if GameState.pit_droids >= 4:
				if shop_from_inspect:
					go(shop_back, ROOM_HANGAR)
				else:
					main_sel = 1
					go(MAIN)
		else:
			_droid_focus(4)
			_leave_watto()
	elif _pressed("ui_cancel"):
		_snd(0x4d)
		_droid_focus(4)
		_leave_watto()


## The droids for sale (scene setup 0x458ddc: LoadPuppet model 109 in Elmo slots 0x34 + i;
## placement 0x45982e): droid i at (29 - i)·10 deg on a 281.6 circle around the shelf centre,
## z -60, facing the centre (SetTransformAndAnimById 0x468800 cmd 5 -> 0x10 wait, scale 0.3,
## speed 0.8..1.2 below slot 0x37). The last one is focused (cmd 3 -> 0xe -> cmd 2 -> 0xf).
## Buying (0x437ae7) starts ElmoActor cmd 0x0a -> 0x0b toward WAYPOINTS[0] -> [1] -> [2] with
## root-motion compensation and smooth 90 deg/s turning while walking.
const DROID_MODEL := 109
const DROID_RADIUS := 281.6
const DROID_Z := -60.0
const DROID_SCALE := 0.3
var _droids: Array = []        # shop ElmoActor instances for sale or walking out


func _droids_build() -> void:
	_droids_free()
	var n := 4 - GameState.pit_droids
	for i in n:
		var m := ElmoActor.new()
		var a := deg_to_rad((29 - i) * 10.0)
		var p := Vector3(SHOP_CENTRE[0] + DROID_RADIUS * cos(a), SHOP_CENTRE[1] + DROID_RADIUS * sin(a),
				DROID_Z)
		var yaw := _droid_yaw(p, Vector2(SHOP_CENTRE[0], SHOP_CENTRE[1]))
		if not m.setup(DROID_MODEL, 1, p, yaw, 3 if i == n - 1 else 5):
			m.free()
			return
		if i < n - 1 and 0x34 + i < 0x37:
			m.play_state(5, randf() * 0.4 + 0.8)
		m.set_meta("shop_for_sale", true)
		add_child(m)
		_droids.append(m)
	if OS.get_cmdline_user_args().has("--pitbuy"):
		_droid_bought()                 # test: the walk of a bought droid


func _droids_free() -> void:
	for d in _droids:
		if is_instance_valid(d):
			(d as Node3D).queue_free()
	_droids.clear()


## Yaw facing `to` (ArcTan2(x - to.x, to.y - y), the models look along +y).
func _droid_yaw(p: Vector3, to: Vector2) -> float:
	return rad_to_deg(atan2(p.x - to.x, to.y - p.y))


## The focused droid: the last one still for sale.
func _droid_focus(cmd: int) -> void:
	for i in range(_droids.size() - 1, -1, -1):
		var d = _droids[i]
		if is_instance_valid(d) and bool(d.get_meta("shop_for_sale", false)):
			(d as ElmoActor).play_state(cmd)
			return


## Bought (0x437ae7): the focused droid gets cmd 0xa towards WAYPOINTS[0] -> [1] -> [2],
## and the previous droid gets cmd 3.
func _droid_bought() -> void:
	for i in range(_droids.size() - 1, -1, -1):
		var d = _droids[i]
		if not (is_instance_valid(d) and bool(d.get_meta("shop_for_sale", false))):
			continue
		d.set_meta("shop_for_sale", false)
		(d as ElmoActor).walk_to(ElmoActor.WAYPOINTS[0], NAN, true, 1.0, 0x0a)
		if i > 0 and is_instance_valid(_droids[i - 1]):
			(_droids[i - 1] as ElmoActor).play_state(3)
		return


# --- inspect vehicle (state 8: LookAtVehicle + HangarMenu) ---

const DISPLAY_SCALE := 70.0                    # AnimateDisplayPod in full-size menu scenes
const INSPECT_HEIGHT := [2,5,8,8,12,5,12,17,8,5,3,10,14,5,15,0,9,13,5,20,0,4,2] # PodData+0x24
const INSPECT_DROIDS := 7                       # selection 7 = pit droids
const INSPECT_DEFAULT_VIEW := 0x14
const INSPECT_LAST_VIEW := 0x1e
const INSPECT_ZOOM_SPEED := 800.0               # original units/s, UpdateInspectCamera 0x439161
const INSPECT_FOCUS_TIME := 0.5                 # LerpHoloCamera mode 3
const INSPECT_PARTS := {0x15:5, 0x16:1, 0x17:2, 0x18:3, 0x19:4}
## User-approved inspect side view (reference inspect_vehicle.webp): whole pod, engine 1,
## engine 2 and cockpit, each at a fraction of the pod's longest axis.
const INSPECT_CAMERAS := [
	[Vector3(1, 0, 0.08), 1.45],
	[Vector3(1, 0, 0.06), 1.05],
	[Vector3(1, 0, 0.06), 1.05],
	[Vector3(1, 0, 0.08), 1.05],
]

var insp_sel := 0                  # 0x50c950: parts 0..6 in two columns, 7 = pit droids
var inspect_view := INSPECT_DEFAULT_VIEW # original camera IDs 0x14..0x1e
var _inspect_orbit := Vector3.ZERO # requested yaw, pitch, distance on original axes
var _inspect_drag := Vector2.ZERO
var _inspect_pan_drag := Vector2.ZERO
var _inspect_pan := Vector3.ZERO
var _inspect_zoom_dirty := false
var _inspect_wheel := 0.0          # port mouse-wheel extension, in 0.1-second zoom steps
var _inspect_walk_target := Vector3(200, -300, -157)
var _inspect_droids: Array[OrigModel] = []
var _inspect_sparks: Array[OrigModel] = []       # model49 per droid
var _inspect_effect70: Array[OrigModel] = []
var _inspect_effect321: Array[OrigModel] = []
var _inspect_background_actors: Array[OrigModel] = []
var _inspect_droid_pilot := -1
var _inspect_roles: Array[int] = []
var _display_time := 0.0

# UpdateInspectCamera 0x438d20 state.  Modes match the original camera dispatcher:
# 0 = idle, 1 = speed-based move, 3 = 0.5-second focus interpolation.
var _inspect_camera_mode := 0
var _inspect_reset_requested := false
var _inspect_startup := false
var _inspect_camera_timer := 0.0
var _inspect_focus_from := Vector3.ZERO
var _inspect_focus_to := Vector3.ZERO
var _inspect_eye_from := Vector3.ZERO
var _inspect_eye_to := Vector3.ZERO
var _inspect_focus_t := 1.0
var _inspect_focus_speed := 0.0
var _inspect_eye_speed := 0.0
## Room camera (ComputeCameraEye / table 0x1e, 0x45cb80). The port has one viewport, so only
## the pod camera is rendered; this pair documents the original room framing (A4).
var _inspect_scene_eye := Vector3.ZERO
var _inspect_scene_at := Vector3.ZERO


func _enter_inspect() -> void:
	if prev_state != WATTO:
		insp_sel = 0
		inspect_view = INSPECT_DEFAULT_VIEW
	_enter_inspect_pod()


func _enter_inspect_pod(view := -1) -> void:
	if veh_shown < 0 or pilots[veh_shown] != GameState.pilot:
		veh_sel = maxi(pilots.find(GameState.pilot), 0)
		veh_shown = veh_sel
		_load_pod(GameState.pilot)
	else:
		_apply_pod_pose()
	# 0x437fe6: position(0,-2500*localPlayer,50+10*PodData[+24]), identity rotation,
	# AnimateDisplayPod scale70. The old position(781,-389,-103) belongs to stand321.
	var p := GameState.base_pilot(GameState.pilot)
	_native_display_pod(Vector3(0,0,50+10*INSPECT_HEIGHT[p]))
	var cockpit_bounds := _first_mesh_bounds(_pod_models[0].part(5)) if not _pod_models.is_empty() else AABB()
	_inspect_walk_target = Vector3(cockpit_bounds.end.x+100.0,cockpit_bounds.get_center().y,-157.0)
	if not _inspect_actor:
		# UpdateLookAtVehicle0x438286: enter at camera30's XY and approach the cockpit.
		var pos := Vector3(300,-870,-157)
		var yaw := rad_to_deg(atan2(pos.x-_inspect_walk_target.x,_inspect_walk_target.y-pos.y))
		_inspect_actor = ElmoActor.new()
		if _inspect_actor.setup(int(GameState.pods[GameState.pilot].puppet),2,pos,yaw,0x14):
			add_child(_inspect_actor)
			var c := OrigModel.AXES.inverse()*cam_at/Pod.UNIT
			var arrival_yaw := rad_to_deg(atan2(_inspect_walk_target.x-c.x,c.y-_inspect_walk_target.y))
			_inspect_actor.walk_to(_inspect_walk_target,arrival_yaw)
		else:
			_inspect_actor.free()
			_inspect_actor = null
	_inspect_droids_build()
	_inspect_background_build()
	_inspect_camera(false, view)


## UpdateLookAtVehicle 0x438262..0x438b27: four unique roles, not one fixed
## welding droid per part.  Contacts stay local to their mesh and follow display_bob.
func _inspect_droids_build() -> void:
	var count := clampi(GameState.pit_droids,0,4)
	if _inspect_droids.size() == count and _inspect_droid_pilot == GameState.pilot:
		return
	_inspect_droids_free()
	_inspect_droid_pilot = GameState.pilot
	if count == 0 or _pod_models.is_empty():
		return
	var pod: OrigModel = _pod_models[0]
	var e1 := _first_mesh_bounds(pod.part(1))
	var e2 := _first_mesh_bounds(pod.part(2))
	var cockpit := _first_mesh_bounds(pod.part(5))
	var engine_z := [0.0,0.0,0.0,0.0,0.0,0.0]
	for id in [1,2,5]:
		if pod.part(id):
			engine_z[id] = (OrigModel.AXES.inverse()*pod.part(id).global_position/Pod.UNIT).z
	var surfaces := {}
	_inspect_roles.clear()
	for i in 4:                              # all four roles are drawn even with fewer droids
		var role := int(randf()*4.0)
		while role in _inspect_roles:
			role = int(randf()*4.0)
		_inspect_roles.append(role)
	for i in count:
		var role: int = _inspect_roles[i]
		var target: Node3D
		var engine: Node3D
		var contact := {}
		if role == 0:
			var y0 := (2.0*e2.position.y+e2.end.y)/3.0
			for attempt in 21:
				var side := 1.0 if randf() >= 0.5 else -1.0
				var query := Vector3(side*lerpf(e2.position.x,e2.end.x,randf()),
						lerpf(y0,e2.end.y,randf()),-157.0)
				if query.x < 0.0:
					target = _workshop_node([17,45,2,5])
					engine = pod.part(2)
				else:
					target = _workshop_node([31,45,1,5])
					engine = pod.part(1)
				contact = _nearest_workshop_contact(target,query,surfaces)
				if not contact.is_empty() and contact.point.z-90.0-32.0 > -157.0:
					break
		else:
			var query := Vector3.ZERO
			if role == 1:                    # cockpit
				target = _workshop_node([45,5])
				var side := 1.0 if randf() >= 0.5 else -1.0
				query = Vector3(side*(cockpit.position.x-30.0),
						lerpf(cockpit.position.y,cockpit.end.y,randf()),engine_z[5])
			elif role == 2:                  # engine 2
				target = _workshop_node([17,45,2,5])
				var y0 := (2.0*e2.position.y+e2.end.y)/3.0
				query = Vector3(e2.position.x-30.0,lerpf(y0,e2.end.y,randf()),engine_z[2])
			else:                            # engine 1; source deliberately uses E2's Y range
				target = _workshop_node([31,45,1,5])
				var y0 := (2.0*e2.position.y+e2.end.y)/3.0
				query = Vector3(e1.end.x+30.0,lerpf(y0,e2.end.y,randf()),engine_z[1])
			contact = _nearest_workshop_contact(target,query,surfaces)
		if contact.is_empty():
			continue
		_spawn_workshop_droid(i,role,contact,engine)


func _workshop_node(ids: Array) -> Node3D:
	if _pod_models.is_empty():
		return null
	var pod: OrigModel = _pod_models[0]
	for id: int in ids:
		if pod.part(id):
			return pod.part(id)
	return null


## ComputeModelViewBounds: first recursive mesh, with its two AABB endpoints transformed.
func _first_mesh_bounds(part: Node3D) -> AABB:
	if not part:
		return AABB()
	for mesh: MeshInstance3D in part.find_children("*","MeshInstance3D",true,false):
		if not PodModel._shown(mesh,_pod_holder):
			continue
		var box := mesh.get_aabb()
		var a := OrigModel.AXES.inverse()*(mesh.global_transform*box.position)/Pod.UNIT
		var b := OrigModel.AXES.inverse()*(mesh.global_transform*box.end)/Pod.UNIT
		return AABB(a,Vector3.ZERO).expand(b)
	return AABB()


func _nearest_workshop_contact(part: Node3D, query: Vector3, cache: Dictionary) -> Dictionary:
	if not part:
		return {}
	var key := part.get_instance_id()
	if not cache.has(key):
		cache[key] = _workshop_surface(part)
	var geometry: Dictionary = cache[key]
	var best := INF
	var point := Vector3.ZERO
	var normal := Vector3.ZERO
	var nearest_mesh: MeshInstance3D
	for group: Dictionary in geometry.meshes:
		var triangles: PackedVector3Array = group.triangles
		for j in range(0,triangles.size(),3):
			var p := _surface_contact(query,triangles[j],triangles[j+1],triangles[j+2])
			var distance := query.distance_squared_to(p)
			if distance < best:
				best = distance
				point = p
				normal = (triangles[j+1]-triangles[j]).cross(triangles[j+2]-triangles[j]).normalized()
				nearest_mesh = group.node
	if not nearest_mesh:
		return {}
	return {point=point,normal=normal,node=nearest_mesh,
			local=nearest_mesh.global_transform.affine_inverse()*_orig(point)}


func _spawn_workshop_droid(index: int, role: int, contact: Dictionary, engine: Node3D) -> void:
	var p: Vector3 = contact.point
	var pos := p
	var yaw := 0.0
	var command := 0x0e if role == 0 else 8
	if role == 0:
		if engine:
			var origin := OrigModel.AXES.inverse()*engine.global_position/Pod.UNIT
			yaw = rad_to_deg(atan2(p.x-origin.x,origin.y-p.y))
	else:
		if role == 1:
			pos.x += -30.0 if pos.x < 0.0 else 30.0
		elif role == 2:
			pos.x -= 30.0
		else:
			pos.x += 30.0
		pos.z -= 20.0
		yaw = rad_to_deg(atan2(2.0*pos.x,0.0))
	var model := ElmoActor.new()
	if not model.setup(DROID_MODEL,1,pos,yaw,command):
		model.free()
		return
	add_child(model)
	model.set_meta("workshop_role",role)
	model.set_meta("workshop_mesh",contact.node)
	model.set_meta("workshop_local",contact.local)
	model.set_meta("workshop_normal",contact.normal)
	model.set_meta("weld_contact",p)
	model.set_meta("engine_bounds",_first_mesh_bounds(engine) if engine else AABB())
	var speed := 0.8+0.4*randf() if index < 3 else 1.0
	for a: Dictionary in model._anims:
		a.state.speed = speed
	if role == 0:
		model.role_timer = 8.0+4.0*randf()
	_inspect_droids.append(model)
	_spawn_workshop_effects()


func _spawn_workshop_effects() -> void:
	for id in [49,70,321]:
		var model := OrigModel.new()
		if model.load_model(id):
			add_child(model)
			model.visible = false
		else:
			model.free()
			model = null
		match id:
			49:
				if model:
					model.set_emission_boost(2.2)
				_inspect_sparks.append(model)
			70: _inspect_effect70.append(model)
			321: _inspect_effect321.append(model)


## swrRace_UpdatePitDroidModels_Maybe 0x456200: live welding contacts, offsets, cycles and colors.
func _inspect_droids_update() -> void:
	var eye := _orig_inv(cam.position)
	var focus := _orig_inv(cam_at)
	var spark_yaw := rad_to_deg(atan2(eye.x-focus.x,focus.y-eye.y))
	var ambient_blue := 50
	for i in _inspect_droids.size():
		var spark_scale := 2.0+2.5*randf()   # drawn before the source's floor test
		var droid = _inspect_droids[i]
		if not is_instance_valid(droid):
			continue
		var mesh_ref: Variant = droid.get_meta("workshop_mesh", null)
		if not is_instance_valid(mesh_ref):
			continue
		var mesh: MeshInstance3D = mesh_ref
		var local: Vector3 = droid.get_meta("workshop_local")
		var p := OrigModel.AXES.inverse()*(mesh.global_transform*local)/Pod.UNIT
		droid.set_meta("weld_contact",p)
		var pos := p
		var role := int(droid.get_meta("workshop_role",1))
		if role == 0:
			pos.z -= 90.0
		else:
			if role == 1:
				pos.x += -30.0 if pos.x < 0.0 else 30.0
			elif role == 2:
				pos.x -= 30.0
			else:
				pos.x += 30.0
			pos.z -= 20.0
		droid.original_position = pos
		(droid as ElmoActor)._place_actor()
		if pos.z <= -157.0:
			continue                       # source leaves all previous effect states untouched
		var spark: OrigModel = _inspect_sparks[i] if i < _inspect_sparks.size() else null
		if spark:
			spark.set_prim(Color8(200,200,255,255))
			spark.visible = false
			if not droid._anims.is_empty():
				var t: float = droid._anims[0].state.time
				if t >= 770.0*0.0666 and t <= 825.0*0.0666:
					var at := Vector3(pos.x+(30.0 if pos.x < 0.0 else -30.0),pos.y,pos.z+13.0)
					var b := OrigModel.AXES*OrigModel.rd_rotation(spark_yaw,0.0,-90.0)*OrigModel.AXES.inverse() \
							* Basis.from_scale(Vector3.ONE*spark_scale)
					spark.transform = Transform3D(b,_orig(at))
					spark.visible = true
					ambient_blue = int(20.0+120.0*randf())
		var effect70: OrigModel = _inspect_effect70[i] if i < _inspect_effect70.size() else null
		if effect70:
			effect70.transform = Transform3D(Basis.from_scale(Vector3.ONE*0.3),_orig(pos-Vector3(0,0,30)))
			effect70.visible = true
		var effect321: OrigModel = _inspect_effect321[i] if i < _inspect_effect321.size() else null
		if effect321:
			effect321.transform = Transform3D(Basis.from_scale(Vector3.ONE*0.3),_orig(Vector3(pos.x,pos.y,-157)))
			effect321.visible = true
	OrigModel.set_light(OrigModel.AXES*Vector3(0,0,-1),Color8(255,255,200),Color8(80,75,ambient_blue))


## The two additional workshop Elmos, model112/type5 and model111/type4.
func _inspect_background_build() -> void:
	if not _inspect_background_actors.is_empty() or _pod_models.is_empty():
		return
	var e2 := _first_mesh_bounds(_pod_models[0].part(2))
	var definitions := [
		[112,5,0x29,Vector3(2000.0*randf()-1000.0,e2.end.y+500.0+1000.0*randf(),-157.0)],
		[111,4,0x28,Vector3(lerpf(e2.position.x-500.0,e2.position.x-1000.0,randf()),
				(e2.end.y+1000.0)*randf()-1000.0,-157.0)]
	]
	for definition: Array in definitions:
		var actor := ElmoActor.new()
		if actor.setup(definition[0],definition[1],definition[3],360.0*randf(),definition[2]):
			add_child(actor)
			_inspect_background_actors.append(actor)
		else:
			actor.free()


## Closest-point geometry, grouped per mesh so contacts can be retransformed.
func _workshop_surface(part: Node3D) -> Dictionary:
	var triangles := PackedVector3Array()
	var groups: Array[Dictionary] = []
	var bounds := AABB()
	var first := true
	for mesh: MeshInstance3D in part.find_children("*","MeshInstance3D",true,false):
		if not PodModel._shown(mesh,_pod_holder):
			continue
		var local_triangles := PackedVector3Array()
		for surface in mesh.mesh.get_surface_count():
			var mat := mesh.get_active_material(surface) as ShaderMaterial
			if mat and mat.shader.code.contains("#define N64_BLEND"):
				continue
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			for index in (indices if not indices.is_empty() else range(vertices.size())):
				var point := OrigModel.AXES.inverse()*(mesh.global_transform*vertices[index])/Pod.UNIT
				triangles.append(point)
				local_triangles.append(point)
				bounds = AABB(point,Vector3.ZERO) if first else bounds.expand(point)
				first = false
		if not local_triangles.is_empty():
			groups.append({node=mesh,triangles=local_triangles})
	return {"triangles":triangles,"bounds":bounds,"meshes":groups}


static func _surface_contact(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var normal := (b-a).cross(c-a)
	if normal.length_squared() > 0.000001:
		var projected := point-normal*normal.dot(point-a)/normal.length_squared()
		if normal.dot((b-a).cross(projected-a)) >= 0.0 \
				and normal.dot((c-b).cross(projected-b)) >= 0.0 \
				and normal.dot((a-c).cross(projected-c)) >= 0.0:
			return projected
	var nearest := a
	var distance := INF
	for edge in [[a,b],[b,c],[c,a]]:
		var start: Vector3 = edge[0]
		var direction: Vector3 = edge[1]-start
		var ratio := clampf((point-start).dot(direction)/maxf(direction.length_squared(),0.000001),0.0,1.0)
		var contact := start+direction*ratio
		var squared := point.distance_squared_to(contact)
		if squared < distance:
			distance = squared
			nearest = contact
	return nearest


func _inspect_droids_free() -> void:
	for droid in _inspect_droids:
		droid.queue_free()
	_inspect_droids.clear()
	_inspect_droid_pilot = -1
	_inspect_roles.clear()
	for effect in _inspect_sparks+_inspect_effect70+_inspect_effect321:
		if effect:
			effect.queue_free()
	_inspect_sparks.clear()
	_inspect_effect70.clear()
	_inspect_effect321.clear()


func _inspect_background_free() -> void:
	for actor in _inspect_background_actors:
		actor.queue_free()
	_inspect_background_actors.clear()


## Workshop cameras: AimHoloCamera 0x43f8e0 and UpdateInspectCamera 0x438d20.
## The upgrade grid keeps its own computed placements from 0x439771.
func _inspect_camera(instant := false, view := -1) -> void:
	_inspect_pan = Vector3.ZERO
	_inspect_drag = Vector2.ZERO
	_inspect_pan_drag = Vector2.ZERO
	_inspect_zoom_dirty = false
	_inspect_wheel = 0.0
	if state == DROIDS:
		var camera_view := insp_sel & 3
		var pod: OrigModel = _pod_models[0] if not _pod_models.is_empty() else null
		var part_id: int = [1,5,5,2][camera_view]
		var at := Vector3.ZERO
		if pod and pod.part(part_id):
			at = pod.part(part_id).global_position
		var op := OrigModel.AXES.inverse()*at/Pod.UNIT
		var eye: Vector3 = op + [Vector3(200,300,200),Vector3(50,-300,0),Vector3(-100,-500,100),Vector3(-300,300,0)][camera_view]
		if camera_view == 1 or camera_view == 3:
			eye.z = -152.0
		var world_eye := _camera_clamp(_orig(eye), at)
		_inspect_orbit = _orbit_from_eye(world_eye, at)
		cam_look(world_eye,at,instant)
		return
	if view >= 0:
		inspect_view = clampi(view, INSPECT_DEFAULT_VIEW, INSPECT_LAST_VIEW)
		if inspect_view <= 0x19:
			var idx := _inspect_side_index(inspect_view)
			var at := _inspect_side_target(inspect_view)
			var eye := _inspect_eye(idx, at)
			cam_look(eye, at, instant)
			_inspect_orbit = _orbit_from_eye(eye, at)
			_inspect_camera_mode = 0
			_inspect_eye_to = eye
			_inspect_focus_to = at
			return
		_inspect_aim(inspect_view, false)
		if instant:                         # explicit screenshot/debug selection only
			var eye := _inspect_eye_to
			_inspect_apply_camera(eye, _inspect_focus_to)
			_inspect_camera_mode = 0
			_sync_inspect_orbit()
	else:
		_inspect_reset(true)


## Reset in 0x438d20: cameraState 0x14. AimHoloCamera's random eye is a close-up in the
## 70-scaled pod space; the one-viewport port frames the whole pod with the 0x14 table eye
## aimed at the pod origin. The 0x15..0x19 views use the exact holo pair below.
func _inspect_reset(entered: bool) -> void:
	if not _cam_initialised:
		cam_index(30, true)                # direct --menu=8 starts need a valid scene rig
	inspect_view = INSPECT_DEFAULT_VIEW
	# The native reset 0x438d82 uses AimHoloCamera(0x14,0). The user explicitly rejected
	# that random/room view in favour of the earlier reference side view
	# (inspect_vehicle.webp). 78aac92 replaced it with native camera IDs; that is the
	# "other weird camera" regression. The native reset remains documented in R3; the
	# visible port contract is the user-approved side view.
	var at := _pod_center()
	var eye := _inspect_eye(0, at)
	_inspect_scene_eye = eye
	_inspect_scene_at = at
	cam_state = INSPECT_DEFAULT_VIEW
	cam_look(eye, at, true)
	_inspect_camera_mode = 0
	_inspect_focus_to = cam_at
	_inspect_eye_to = cam.position
	_inspect_focus_speed = 0.0
	_inspect_eye_speed = 0.0
	_inspect_startup = true
	_sync_inspect_orbit()
	_inspect_camera_timer = 0.0
	_inspect_reset_requested = false
	_sync_inspect_orbit()


## param3=0 creates the original random eye and a mode-1 transition.  param3=1
## preserves the current offset and starts the 0.5-second mode-3 focus transition.
func _inspect_aim(view: int, keep_offset: bool) -> void:
	var target := _inspect_target(view)
	_inspect_focus_from = cam_at
	_inspect_focus_to = target
	_inspect_eye_from = cam.position
	_inspect_focus_speed = 0.0
	_inspect_eye_speed = 0.0
	if keep_offset:
		_inspect_camera_mode = 3
		_inspect_focus_t = 0.0
	else:
		var t := OrigModel.AXES.inverse()*target/Pod.UNIT
		var eye := Vector3.ZERO
		if view <= 0x19:
			# 0x43fa50..0x43fab6: target + (500·U−250, 500·U−250, 400). The offset is
			# already in the display space whose node targets _inspect_holo scales by 70.
			eye = Vector3(randf()*500.0-250.0,randf()*500.0-250.0,400.0)
			_inspect_eye_to = target + _orig(eye)
		else:
			var sx := 2.0*floorf(randf()*2.0)-1.0
			var sy := 2.0*floorf(randf()*2.0)-1.0
			eye = Vector3(t.x+sx*(200.0+150.0*randf()),t.y+sy*(200.0+150.0*randf()),
					t.z+(-30.0 if is_equal_approx(t.z,-97.0) else 400.0))
			_inspect_eye_to = _orig(eye)
		_inspect_camera_mode = 1
		_inspect_focus_t = 1.0
	_cam_t = 1.0                              # workshop transitions are stepped locally


## AnimateDisplayPod places the pod at scale 70; AimHoloCamera's eye/target are in that same
## scaled pod space (0x43386b, 0x43f8e0). World point = display origin + 70·original units.
func _inspect_pod_pos() -> Vector3:
	return Vector3(0,0,50+10*INSPECT_HEIGHT[GameState.base_pilot(GameState.pilot)])


func _inspect_holo(p: Vector3) -> Vector3:
	return _orig(_inspect_pod_pos()) + _orig(p) * DISPLAY_SCALE


## AimHoloCamera's eye offsets and the orbit radius are already in displayed units; only the
## node target itself is a raw local matrix that AnimateDisplayPod scales by 70.
func _inspect_space_scale() -> float:
	return 1.0


## AimHoloCamera's target for the pod views in display space (relative to the display root).
func _inspect_target_local(view: int) -> Vector3:
	if view == INSPECT_DEFAULT_VIEW:
		return Vector3.ZERO
	if INSPECT_PARTS.has(view) and not _pod_models.is_empty():
		var part: Node3D = _pod_models[0].part(INSPECT_PARTS[view])
		if part:
			# Nodes stay in raw model coordinates; _fit_pod offsets the model root, which the
			# display holder cancels again.
			return part.position
	return Vector3.ZERO


func _inspect_target(view: int) -> Vector3:
	if view == INSPECT_DEFAULT_VIEW or INSPECT_PARTS.has(view):
		return _inspect_holo(_inspect_target_local(view))
	if view >= 0x1a and view <= 0x1d:
		var index := view-0x1a
		if index < _inspect_droids.size():
			var p: Vector3 = _inspect_droids[index].original_position
			p.z += 60.0 if is_equal_approx(p.z,-157.0) else 30.0
			return _orig(p)
		return Vector3.ZERO
	if view == 0x1e and _inspect_actor:
		var p: Vector3 = _inspect_actor.original_position
		p.z = float(GameState.pods[GameState.pilot].scale)*0.6667-157.0
		return _orig(p)
	return Vector3.ZERO


## Maps the four user-approved inspect views (whole pod, cockpit, engine 1, engine 2)
## to INSPECT_CAMERAS. 0x18/0x19 (second engine pair) reuse the engine looks.
func _inspect_side_index(view: int) -> int:
	match view:
		0x14: return 0
		0x15: return 3
		0x16, 0x18: return 1
		0x17, 0x19: return 2
	return 0


func _inspect_side_target(view: int) -> Vector3:
	if view == 0x14:
		return _pod_center()
	var part_id := 5 if view == 0x15 else (1 if view in [0x16, 0x18] else 2)
	if view == 0x18:
		part_id = 3
	elif view == 0x19:
		part_id = 4
	if not _pod_models.is_empty() and _pod_models[0].part(part_id):
		return _pod_models[0].part(part_id).global_position
	return _pod_center()


## User-approved side view: whole pod, engine 1, engine 2, cockpit.
func _inspect_eye(view: int, at: Vector3) -> Vector3:
	var pair: Array = INSPECT_CAMERAS[clampi(view, 0, INSPECT_CAMERAS.size() - 1)]
	var dir: Vector3 = pair[0]
	var length := _pod_length() * float(pair[1])
	return _camera_clamp(at + OrigModel.AXES * dir.normalized() * length, at)


func _pod_length() -> float:
	var box := AABB()
	var first := true
	for m in _pod_models:
		var b := _part_box(m, true)
		if b.size == Vector3.ZERO:
			continue
		box = b if first else box.merge(b)
		first = false
	return maxf(box.get_longest_axis_size(), 1.0)


func _pod_center() -> Vector3:
	var box := AABB()
	var first := true
	for m in _pod_models:
		var b := _part_box(m, true)
		if b.size == Vector3.ZERO:
			continue
		box = b if first else box.merge(b)
		first = false
	return box.get_center() if not first else Vector3.ZERO


func _inspect_view_title() -> String:
	if inspect_view >= 0x15 and inspect_view <= 0x19:
		return Ui320.t("SCREENTEXT_%d" % (152+inspect_view-0x15))
	if inspect_view >= 0x1a and inspect_view <= 0x1d:
		return Ui320.t("SCREENTEXT_%d" % (158+inspect_view-0x1a))
	if inspect_view == 0x1e:
		return "~c~s"+GameState.pilot_name(GameState.pilot)
	return ""


## Original next/previous ring, including its asymmetric zero-droid backwards case.
func _inspect_step_view(direction: int) -> void:
	var pod_id := int(GameState.pods[GameState.pilot].pod)
	if direction > 0:
		inspect_view += 1
		if inspect_view == 0x16 and pod_id == 0x1e:
			inspect_view = 0x1a
		if inspect_view == 0x18 and pod_id != 0x28:
			inspect_view = 0x1a
		if inspect_view <= 0x1d and inspect_view-0x19 > GameState.pit_droids:
			inspect_view = 0x1e
		if inspect_view > INSPECT_LAST_VIEW:
			inspect_view = INSPECT_DEFAULT_VIEW
	else:
		inspect_view -= 1
		if inspect_view == 0x19:
			if pod_id == 0x1e:
				inspect_view = 0x15
			elif pod_id != 0x28:
				inspect_view = 0x17
		if inspect_view-0x19 > GameState.pit_droids:
			inspect_view = GameState.pit_droids+0x19
		if inspect_view < INSPECT_DEFAULT_VIEW:
			inspect_view = INSPECT_LAST_VIEW


func _inspect_direction() -> Vector3:
	var yaw := deg_to_rad(_inspect_orbit.x)
	var pitch := deg_to_rad(_inspect_orbit.y)
	return Vector3(-sin(yaw)*cos(pitch),cos(yaw)*cos(pitch),sin(pitch))


## Stores an absolute eye as the original yaw/pitch/distance used by the orbit controls.
func _orbit_from_eye(eye: Vector3, at: Vector3) -> Vector3:
	var d := OrigModel.AXES.inverse()*(eye-at)/(Pod.UNIT*_inspect_space_scale())
	var radius := maxf(d.length(), 0.001)
	return Vector3(rad_to_deg(atan2(-d.x,d.y)),rad_to_deg(asin(clampf(d.z/radius,-1.0,1.0))),radius)


func _sync_inspect_orbit() -> void:
	_inspect_orbit = _orbit_from_eye(cam.position, cam_at)


## 0x439418..0x4394b8: clamp only height; the 100..1336 radius limits belong
## exclusively to zoom commands.  Both source checks are independent ifs.
## 0x439418..0x4394b8 is evaluated in the camera's own space. The pod views live at scale 70,
## so their local z limits are transformed to world before the same ray shortening.
func _inspect_clamp(eye: Vector3, at: Vector3) -> Vector3:
	# The display-space limits -147..1066 are measured from the pod root, not the room origin.
	var origin := _orig(_inspect_pod_pos())
	var le := OrigModel.AXES.inverse()*(eye-origin)/Pod.UNIT
	var la := OrigModel.AXES.inverse()*(at-origin)/Pod.UNIT
	var low := -147.0
	var high := 1066.0
	if le.z < low and not is_equal_approx(le.z, la.z):
		le = la+(le-la)*((low-la.z)/(le.z-la.z))
	if le.z > high and not is_equal_approx(le.z, la.z):
		le = la+(le-la)*((high-la.z)/(le.z-la.z))
	return origin+_orig(le)


func _camera_clamp(eye: Vector3, at: Vector3) -> Vector3:
	var low := _orig(Vector3(0,0,-147.0)).y
	var high := _orig(Vector3(0,0,1066.0)).y
	if eye.y < low and not is_equal_approx(eye.y, at.y):
		eye = at+(eye-at)*((low-at.y)/(eye.y-at.y))
	if eye.y > high and not is_equal_approx(eye.y, at.y):
		eye = at+(eye-at)*((high-at.y)/(eye.y-at.y))
	return eye


func _inspect_apply_camera(eye: Vector3, at: Vector3) -> void:
	_cam_initialised = true
	_cam_t = 1.0
	cam.transform = _look(eye,at)
	cam_at = at
	_cam_from = cam.transform
	_cam_to = cam.transform
	_at_from = at
	_at_to = at
	_cam_eye_speed = 0.0
	_cam_at_speed = 0.0


## UpdateHoloCameraTarget 0x43fbc0: only PT01..PT04 and the pilot are dynamic.
func _inspect_update_target() -> void:
	if inspect_view < 0x1a:
		return
	var target := _inspect_target(inspect_view)
	if _inspect_camera_mode in [1,3]:
		_inspect_focus_to = target
	else:
		var offset := cam.position-cam_at
		_inspect_apply_camera(target+offset,target)


## Returns true while a mode-3 focus transition needs its orbit eye recomputed.
func _inspect_update_transition(dt: float) -> bool:
	if _inspect_camera_mode == 3:
		_inspect_focus_t = minf(_inspect_focus_t+dt/INSPECT_FOCUS_TIME,1.0)
		_inspect_apply_camera(cam.position,_inspect_focus_from.lerp(_inspect_focus_to,_inspect_focus_t))
		if _inspect_focus_t >= 1.0:
			_inspect_camera_mode = 0
		return true
	if _inspect_camera_mode == 1:
		var rate := 0.2 if _inspect_camera_timer >= 5.0 else 1.0
		var focus := _camera_step(cam_at,_inspect_focus_to,_inspect_focus_from,
				_inspect_focus_speed,1.5,dt,rate)
		var eye := _camera_step(cam.position,_inspect_eye_to,_inspect_eye_from,
				_inspect_eye_speed,1.0,dt,rate)
		_inspect_focus_speed = focus.w
		_inspect_eye_speed = eye.w
		_inspect_apply_camera(Vector3(eye.x,eye.y,eye.z),Vector3(focus.x,focus.y,focus.z))
		if cam.position.is_equal_approx(_inspect_eye_to) and cam_at.is_equal_approx(_inspect_focus_to):
			_inspect_camera_mode = 0
	return false


func _part_box(root: Node3D, skip_shadows: bool) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		if not PodModel._shown(mesh, _pod_holder):
			continue
		if skip_shadows and root is OrigModel:
			var skip := false
			for part_id in [62,63,64]:
				var shadow: Node3D = (root as OrigModel).part(part_id)
				if shadow and (shadow == mesh or shadow.is_ancestor_of(mesh)):
					skip = true
					break
			if skip:
				continue
		var b: AABB = mesh.global_transform * mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## Imported pods use the source display pose at scale1. The workshop scene pose uses
## AnimateDisplayPod with Arg3=0, so the 70 is NOT multiplied by pod_scale (emulator
## 0x433856: arg3=0, arg4=70); only the vehicle-select pose multiplies. The floor
## shadows keep their absolute Z=-157 (0x433cc6), independent of pod height.
func _native_display_pod(pos: Vector3) -> void:
	var scale := DISPLAY_SCALE
	var b := Basis.from_scale(Vector3.ONE*scale)
	_pod_holder.transform = Transform3D(b,_orig(pos)+b*_pod_centre)
	for m in _pod_models:
		if not m is OrigModel:
			continue
		for part_id in [62,63,64]:
			var shadow: Node3D = m.part(part_id)
			if shadow:
				var index: int = m.nodes.find(shadow)
				m._rest[index].origin.z = (-157.0-pos.z)/scale
				shadow.transform = m._local(index)
				_fix_shadow_depth(shadow, scale)


static func _fix_shadow_depth(shadow: Node3D, scale := 70.0) -> void:
	# Baked pod shadows have N64 Z_CMP=0 (depth_test_disabled), which in Godot's blended pass
	# draws over the pod, pilot and droids. Keep the part node at exact floor height (-157.0),
	# enable depth testing on its material, and lift the child mesh 0.5 u off the floor to avoid Z-fighting.
	for mi: MeshInstance3D in shadow.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.has_meta("_shadow_depth_fixed"):
			continue
		mi.set_meta("_shadow_depth_fixed", true)
		mi.position.z += 0.5 / maxf(scale, 1.0)
		for si in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(si)
			if mat is ShaderMaterial:
				var dup := (mat as ShaderMaterial).duplicate() as ShaderMaterial
				dup.shader = OrigModel._shader(true, true, false, bool(dup.get_shader_parameter("lit")), 0)
				dup.render_priority = -5
				mi.set_surface_override_material(si, dup)


## Grid of states 6 and 8: left/right ±1, up/down ±2 over 0..7, sound 0x58.
func _grid_nav() -> void:
	var moved := insp_sel
	if _pressed("ui_left") and insp_sel > 0:
		insp_sel -= 1
	elif _pressed("ui_right") and insp_sel < INSPECT_DROIDS:
		insp_sel += 1
	elif _pressed("ui_up") and insp_sel > 1:
		insp_sel -= 2
	elif _pressed("ui_down") and insp_sel <= 5:
		insp_sel += 2
	if moved != insp_sel:
		_snd(0x58)
		if state == DROIDS:
			_upgrade_camera(false)
		else:
			_inspect_camera()


func _inspect(dt: float) -> void:
	_display_time += dt
	for m in _pod_models:
		if m is OrigModel:
			(m as OrigModel).display_bob(_display_time)
	_update_display_cables()
	_inspect_droids_update()
	if _inspect_reset_requested:
		_inspect_reset(false)
	if _inspect_startup:
		_inspect_camera_timer = minf(_inspect_camera_timer+dt,5.0)

	var old_radius := _inspect_orbit.z
	var reaim := false
	var manual := _inspect_zoom_dirty
	var orbiting := Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_ALT)
	var key_x := (Input.get_axis("ui_left", "ui_right") if orbiting else 0.0) \
			+ (float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)))
	var key_y := Input.get_axis("ui_down", "ui_up")
	var free_x := Input.get_axis("free_left", "free_right")
	var free_y := Input.get_axis("free_up", "free_down")
	var mouse_rot := not is_zero_approx(_inspect_drag.x) or not is_zero_approx(_inspect_drag.y)
	var rotate_x := absf(key_x+free_x) > 0.1 or not is_zero_approx(_inspect_drag.x)
	var rotate_y := absf(key_y-free_y) > 0.1 or not is_zero_approx(_inspect_drag.y)
	# The first rotation/zoom input after a reset only clears startupFlag (0x4c0220) for stick/key;
	# mouse drag/wheel responds immediately so desktop orbiting feels direct.
	if rotate_x:
		if not _inspect_startup or mouse_rot:
			_inspect_orbit.x += (key_x+free_x)*105.0*dt-_inspect_drag.x*0.25
			manual = true
		if _inspect_camera_timer >= 5.0:
			reaim = true
		_inspect_startup = false
	if rotate_y:
		if not _inspect_startup or mouse_rot:
			_inspect_orbit.y = clampf(_inspect_orbit.y+(key_y-free_y)*67.5*dt-_inspect_drag.y*0.25,-89.0,89.0)
			manual = true
		if _inspect_camera_timer >= 5.0:
			reaim = true
		_inspect_startup = false

	var zoom := Input.get_axis("brake", "throttle")
	if not is_zero_approx(zoom) or not is_zero_approx(_inspect_wheel):
		if not _inspect_startup or not is_zero_approx(_inspect_wheel):
			_inspect_orbit.z = clampf(_inspect_orbit.z-zoom*INSPECT_ZOOM_SPEED*dt+
					_inspect_wheel*INSPECT_ZOOM_SPEED*0.1,100.0,1336.0)
			manual = true
		if _inspect_camera_timer >= 5.0:
			reaim = true
		_inspect_startup = false

	var view_direction := 0 if orbiting else (int(_pressed("ui_right"))-int(_pressed("ui_left")))
	var view_changed := false
	if view_direction != 0 and _inspect_camera_mode != 3:
		_inspect_step_view(view_direction)
		view_changed = true
		if _inspect_camera_timer >= 5.0:
			reaim = true
		_inspect_startup = false
		_inspect_camera_timer = 0.0
	if view_changed and not reaim:
		_inspect_aim(inspect_view, true)

	_inspect_update_target()
	var following := _inspect_update_transition(dt)
	if manual or following:
		var at := cam_at
		var space := _inspect_space_scale()
		var eye := at+OrigModel.AXES*_inspect_direction()*_inspect_orbit.z*Pod.UNIT*space
		eye = _inspect_clamp(eye,at)
		# 0x4394bb: only a real zoom change adopts the clamped distance.  Pure
		# rotation retains the requested radius and therefore zooms back out.
		if _inspect_orbit.z != old_radius:
			_inspect_orbit.z = eye.distance_to(at)/(Pod.UNIT*space)
		_inspect_apply_camera(eye,at)
	if reaim:
		_inspect_startup = false
		_inspect_camera_timer = 0.0
		_inspect_aim(inspect_view,true)
		_sync_inspect_orbit()
	_inspect_drag = Vector2.ZERO
	_inspect_wheel = 0.0
	_inspect_zoom_dirty = false

	_title(523)
	ui.text(160,195,_inspect_view_title())
	if _pressed("ui_accept"):
		_snd(0x54)
		_inspect_reset_requested = true       # OK resets the camera; it does not leave
	elif _pressed("ui_cancel"):
		_snd(0x4d)
		_inspect_reset_requested = true
		go(MAIN)


# --- upgrade categories (state 6, 4396d0) ---

var upg_fade := 0.0                # 0x50c958, text alpha = fade · 2.5
var _upgrade_parts: Array = []     # [category, installed part model] shown in the grid cells
var _upgrade_cam_sel := -1
# maybeUICameraPlacements 0x4c4000 entries 31..34 and 26: FocusMenuItem(0x1f + sel&3),
# for the droid cell AimHoloCamera(0x1a). Eye first, look-at second (original space).
const UPGRADE_CAMERAS := [
	[Vector3(1050,-1200,0), Vector3(0,0,0)],
	[Vector3(0,-500,-137), Vector3(0,0,0)],
	[Vector3(1050,-1200,0), Vector3(0,0,0)],
	[Vector3(50,0,1000), Vector3(0,0,0)],
]
const UPGRADE_DROID_CAM := [Vector3(1050,-1200,550), Vector3(0,0,0)]


## The original's state 8 with activeMenu 1 (437f70 → 4396d0): the category's name (or
## 588 / 99 for the pit droids) and the part grid fade in; accept opens Watto's shop on
## that category, droids only below 4.
func _enter_upgrades() -> void:
	if prev_state != WATTO:
		insp_sel = 0
	upg_fade = 0.0
	Ui320.reset_slots(0x62, 0x73)       # the track select lends these slots to its tiles
	_enter_inspect_pod()
	_upgrade_parts_build()
	_upgrade_cam_sel = -1
	_upgrade_camera(true)


## FocusMenuItem 0x45bee0: the category picks camera 31..34; the droid cell uses the
## AimHoloCamera(0x1a) placement. Only changes when the grid selection moves.
func _upgrade_camera(instant := false) -> void:
	if _upgrade_cam_sel == insp_sel:
		return
	_upgrade_cam_sel = insp_sel
	var pair: Array = UPGRADE_DROID_CAM if insp_sel == INSPECT_DROIDS \
			else _upgrade_camera_pair(insp_sel & 3)
	cam_look(_orig(pair[0]), _orig(pair[1]), instant)


## 0x439771: cameras 31..34 are rebuilt from the display pod's engine/cockpit nodes.
## e9932c/e99330 and e99300/e99310 are the AABB extents used by that code.
func _upgrade_camera_pair(kind: int) -> Array:
	if _pod_models.is_empty() or not _pod_models[0] is OrigModel:
		return UPGRADE_CAMERAS[kind]
	var model := _pod_models[0] as OrigModel
	var e1 := model.part(1)
	var e2 := model.part(2)
	var cockpit := model.part(5)
	if e1 == null or e2 == null or cockpit == null:
		return UPGRADE_CAMERAS[kind]
	var p1 := _orig_inv(e1.global_position)
	var p2 := _orig_inv(e2.global_position)
	var p5 := _orig_inv(cockpit.global_position)
	var b1 := _orig_aabb(e1)
	var b2 := _orig_aabb(e2)
	if b1.size == Vector3.ZERO or b2.size == Vector3.ZERO:
		var ba := _orig_aabb(model)
		if b1.size == Vector3.ZERO:
			b1 = ba
		if b2.size == Vector3.ZERO:
			b2 = ba
			var mid_y := (ba.position.y + ba.end.y) * 0.5
			b1.size.y = mid_y - b1.position.y
			b2.size.y = mid_y - b2.position.y
	match kind:
		0:
			# Placement 31: centre line at engine1, eye outside the pod's right side.
			return [Vector3(b1.end.x + 200.0, b1.end.y + 300.0,
					p1.z + 200.0), Vector3(0.0, p1.y, p1.z)]
		1:
			return [Vector3(p5.x + 50.0, p5.y - 300.0, -152.0), p5]
		2:
			return [p5 + Vector3(-100.0, -500.0, 100.0), p5]
		_:
			# Placement 34: the corresponding view around engine2.
			return [Vector3(b2.position.x - 300.0,
					b2.end.y + 300.0, -152.0), p2]


func _orig_inv(p: Vector3) -> Vector3:
	return OrigModel.AXES.inverse() * p / Pod.UNIT


func _orig_aabb(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree():
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return AABB(Vector3.ZERO, Vector3.ZERO)
	var mn := Vector3.INF
	var mx := -Vector3.INF
	for c in 8:
		var point := box.position + box.size * Vector3(c & 1, (c >> 1) & 1, (c >> 2) & 1)
		var q := _orig_inv(point)
		mn = mn.min(q)
		mx = mx.max(q)
	return AABB(mn, mx - mn)


## 455930 draws the installed part of every category as a camera-space 3D model in its
## grid cell (plus Pit Droid model 109 in cell 7, 0x458d19 / 0x45aa67). The table is rebuilt
## on every entry so bought parts appear immediately.
func _upgrade_parts_build() -> void:
	for e in _upgrade_parts:
		(e[1] as Node).queue_free()
	_upgrade_parts.clear()
	for cat in INSPECT_DROIDS:
		var model := int(GameState.upgrade(cat, GameState.levels[cat]).model)
		if model <= 0:
			continue
		var m := OrigModel.new()
		if not m.load_model(model):
			m.free()
			continue
		m.visible = false
		add_child(m)
		_upgrade_parts.append([cat, m])
	var droid_m := OrigModel.new()
	if droid_m.load_model(DROID_MODEL):
		droid_m.visible = false
		add_child(droid_m)
		_upgrade_parts.append([INSPECT_DROIDS, droid_m])
	else:
		droid_m.free()


func _upgrade_parts_hide() -> void:
	for e in _upgrade_parts:
		(e[1] as Node3D).visible = false


## Exact DrawUpgradeGrid placement: right 7.7/3.4, forward 40, up 9/5.2/1.4/-2.4 (-4.1 for droid),
## scale fade·2.5·0.003 (x 5.5 for droid, 0x4acfe8); the selected part category tumbles.
func _upgrade_parts_update() -> void:
	var c := cam.global_transform
	var right := c.basis.x.normalized()
	var forward := -c.basis.z.normalized()
	var up := c.basis.y.normalized()
	var scale := upg_fade * 2.5 * 0.003
	for e in _upgrade_parts:
		var cat: int = e[0]
		var m: OrigModel = e[1]
		var z := 9.0 - float(cat >> 1) * 3.8 - (4.1 if cat == INSPECT_DROIDS else 0.0)
		var b := c.basis.orthonormalized()
		if insp_sel == cat and cat < INSPECT_DROIDS:
			b = _tumble(c)
		var cell_scale := scale * 5.5 if cat == INSPECT_DROIDS else scale
		m.transform = Transform3D(b * Basis.from_scale(Vector3.ONE * cell_scale),
				c.origin + (right * (7.7 + float(cat & 1) * 4.3) + forward * 40.0 + up * z) * Pod.UNIT)
		m.visible = upg_fade > 0.01


func _upgrades(dt: float) -> void:
	_display_time += dt
	for m in _pod_models:
		if m is OrigModel:
			(m as OrigModel).display_bob(_display_time)
	_update_display_cables()
	_inspect_droids_update()
	_grid_nav()
	_spin = fmod(_spin + dt * SPIN_RATE, 360.0)
	upg_fade = minf(upg_fade + dt, 0.4)
	_part_grid(upg_fade)
	_upgrade_parts_update()
	var c := Color(1, 1, 1, upg_fade * 2.5)
	var current := GameState.stat_bars(GameState.stats_for(GameState.pilot))
	if insp_sel < INSPECT_DROIDS:
		ui.text(0x1e, 0x2c, "~s" + Ui320.translate_raw(str(GameState.upgrade(insp_sel, GameState.levels[insp_sel]).name)), c)
		var lv := GameState.levels.duplicate()
		var hp := GameState.healths.duplicate()
		lv[insp_sel] = 0
		hp[insp_sel] = 255
		stats_panel(20, 135, current,
				GameState.stat_bars(GameState.stats_for(GameState.pilot, lv, hp)), insp_sel, true)
	else:
		ui.text(0x1e, 0x2c, Ui320.t(588 if GameState.pit_droids < 4 else 99), c)
		stats_panel(20, 135, current)
	if _pressed("ui_cancel"):
		_snd(0x4d)
		go(MAIN)
	elif _pressed("ui_accept") and not (insp_sel == INSPECT_DROIDS and GameState.pit_droids >= 4):
		_snd(0x54)
		upg_fade = 0.4
		active_menu = 1 if insp_sel == INSPECT_DROIDS else 0
		go(WATTO, ROOM_SHOP)


## 455930, drawn while the fade is above 0: per cell (two columns, 0..7) a panel 0x62 + i
## (cyan), its frame 0x6a + i (olive), the selection's highlight (0x72, droids 0x73) and
## the part's condition bar inside the frame's right edge; the droid cell is the tall one.
## The turning 3D parts the original puts in the cells are not ported.
func _part_grid(fade: float) -> void:
	var a := minf(fade * 2.5 * 255.0, 254.0)
	var cyan := Color(CYAN, a / 255.0)
	var cell := func(i: int) -> Vector2: return Vector2(40 * (i % 2) + 0xd7, 35 * (i >> 1) + 0x14)
	for i in INSPECT_DROIDS + 1:
		var p: Vector2 = cell.call(i)
		ui.sprite(0x62 + i, p.x + 2, p.y + (2 if i == INSPECT_DROIDS else 1), 1, 1, cyan)
	for i in INSPECT_DROIDS + 1:
		var p: Vector2 = cell.call(i)
		ui.sprite(0x6a + i, p.x, p.y, 1, 1, Color(OLIVE, a / 255.0))
	var s: Vector2 = cell.call(insp_sel)
	if insp_sel == INSPECT_DROIDS:
		ui.sprite(0x73, s.x - 5, s.y - 4, 1, 1, cyan)
	else:
		ui.sprite(0x72, s.x - 5, s.y - 7, 1, 1, cyan)
	for i in INSPECT_DROIDS:
		var p: Vector2 = cell.call(i)
		_stat_bar(p.x + 36, p.y + 2, GameState.healths[i], a, 3, 30, true)


# --- not yet ported ---

# --- splash (435240) ---

const PAGE_MAIN := 11
const PAGE_PROFILE := 10038
const PAGE_SETTINGS := 21
const PAGE_END := 0x81           # pushing it closes the window menus
enum { DLG_QUIT = 1, DLG_DELETE, DLG_NO_MP }

var splash_a := 0.0
var splash_b := 0.0
var splash_c := 0.0
var demo_t := 0.0
var dev_photo := false
var debug_enabled := false              # explicit --test/--debug: test states, dev photo, mouse extras
var mouse_extras := false               # original menus have click hotspots, not wheel/drag extras
var _last_page := -1
var profile_auto_select := true   # select/load a single existing profile when no current name is set


func _enter_splash() -> void:
	splash_a = 2.0
	splash_b = 1.0
	splash_c = 1.0
	demo_t = 30.0
	ui.use_tgas()
	# the menu pages are 4:3 pictures; a room left from the cantina would show in the side bars
	for k: int in _rooms:
		_rooms[k].visible = false
	if _holo_projector:
		_holo_projector.visible = false
	if _shop_guest:
		_shop_guest.visible = false
	room = -1
	if pc.stack.is_empty():
		pc.push_page(PAGE_MAIN)
		_main_page_labels()


func _main_page_labels() -> void:
	for id in range(10000, 10026):
		if dev_photo:
			pc.off_ids.erase(id)
		else:
			pc.off_ids[id] = true
	pc.off_ids[10026] = true
	pc.off_ids[10027] = true


func _splash(dt: float) -> void:
	splash_a = maxf(splash_a - dt, 0.0)
	if splash_a <= 0.0:
		splash_b = maxf(splash_b - dt, 0.0)
	if splash_b <= 0.5:
		splash_c = maxf(splash_c - 5.0 * dt, 0.0)
	if Input.is_anything_pressed():
		demo_t = 30.0
	else:
		demo_t -= dt
	if debug_enabled and Input.is_physical_key_pressed(KEY_SHIFT) and _key_edge(KEY_F12):
		dev_photo = not dev_photo
		if pc.page() == PAGE_MAIN:
			_main_page_labels()
	var p := pc.page()
	if p == PAGE_MAIN and _last_page != PAGE_MAIN:
		_main_page_labels()   # reopening the page clears the hidden ids
	_last_page = p
	var bg := 0x50
	if p == PAGE_MAIN:
		bg = 0x4d if dev_photo else 0x50
	elif p >= 0:
		bg = 0x4e + (p & 1) if p != PAGE_END else 0x4e
	ui.sprite(bg, 0, 0, 1, 1, Color.WHITE, Ui320.HALF | Ui320.FIT_COVER)
	if not dev_photo:   # 435566: the logo stays on every page, the TM labels are looked up on the current one
		ui.sprite(0x52, 12, 18 - splash_a * 100, 1, 1, Color.WHITE, Ui320.HALF)
		ui.sprite(0x53, 155, 18 - splash_a * 100, 1, 1, Color.WHITE, Ui320.HALF)
		ui.sprite(0x51, 14, 51, 1, 1, Color8(255, 255, 255, int((1.0 - splash_b) * 254)), Ui320.HALF)
		if splash_c < 0.999:
			var ui_k := maxf(ui.size.y / float(Ui320.H), 0.001) if ui.size.y > 0.0 else 1.0
			var left_pad_640 := maxf(ui.size.x / ui_k - float(Ui320.W), 0.0)
			var racer_start_x := -left_pad_640 - 340.0
			ui.sprite(0x54, lerpf(12.0, racer_start_x, splash_c), 70, 1, 1, Color.WHITE, Ui320.HALF)
		if splash_a <= 0.0:
			pc.off_ids.erase(10026)
		if splash_c <= 0.0:
			pc.off_ids.erase(10027)


## Window-menu events (PageMain 401000, SelectProfileMenu 401340).
func _on_pc(page: int, id: int, kind: String) -> void:
	if kind == "dialog":
		_on_dialog(id >> 4, id & 15)
		return
	match page:
		PAGE_MAIN:
			if kind != "press":
				return
			match id:
				12, 14:   # by label: 12 free play, 14 tournament, 13 multiplayer
					GameState.tournament = id == 14
					pc.push_page(PAGE_PROFILE)
					_profile_page(true)
				13:
					pc.clear()
					go(MP_BAR_INTRO, ROOM_CANTINA)
				15:
					pc.push_page(PAGE_SETTINGS)
				16:
					pc.confirm(Ui320.t("M523"), PackedStringArray([Ui320.t("M32"), Ui320.t("M33")]),
							DLG_QUIT)
		PAGE_PROFILE:
			_profile_event(id, kind)
		PAGE_SETTINGS, 22, 23, 24, 26, SettingsPages.P_LANGUAGE:
			settings.event(page, id, kind)
		0x81, 0x82, 0x83, 0x84, 0x85, 0x87, 0x88:
			_nav_event(id, kind)
		_:
			if kind == "press" and pc.node(id).has("flags") \
					and PcUi._flags(pc.node(id)) & PcUi.F_BACK:
				pc.pop_page()


func _on_dialog(tag: int, button: int) -> void:
	match tag:
		DLG_QUIT:
			if button == 0:
				get_tree().quit()
		DLG_DELETE:
			if button == 0:
				var n := GameState.player_name if GameState.player_name != "" else pc.list_selected(10034)
				if n != "":
					GameState.delete_profile(n)
					_profile_page(false, false)


func _open_online_lobby() -> void:
	Sfx.set_music_fade(0)
	if is_instance_valid(_online_lobby):
		_online_lobby.queue_free()
	_online_lobby = OnlineLobby.new()
	add_child(_online_lobby)
	_online_lobby.race_start_requested.connect(_start_online_race)


func _start_online_race(_settings: Dictionary) -> void:
	set_process(false)
	Loading.change_scene("res://scenes/race.tscn", 0.0)


func _profile_page(focus_ok := false, allow_auto_select := true) -> void:
	var names := GameState.profile_names()
	# The PC version normally has the saved current player in the roster.  If the port
	# starts without that name but only one profile exists, select/load it so Enter works.
	var selected := names.find(GameState.player_name)
	if allow_auto_select and profile_auto_select and selected < 0 and GameState.player_name == "" \
			and names.size() == 1 and GameState.load_profile(names[0]):
		selected = 0
	pc.set_list(10034, names, selected)
	pc.entry_on = false
	pc.entry = ""
	pc.on_ids.erase(10033)   # built hidden (0x20004), only the create button shows it
	pc.off_ids[10033] = true
	pc.off_ids.erase(10042)  # the current-player label returns after create/cancel
	pc.texts[10042] = Ui320.t("M345") if GameState.player_name == "" \
			else Ui320.t("M2") % GameState.player_name
	if focus_ok:   # DefaultElementProc page-enter 4158e9 focuses the standard OK button
		pc.focus = 2


func _profile_event(id: int, kind: String) -> void:
	match [id, kind]:
		[10034, "select"], [10034, "press"]:
			var n := pc.list_selected(10034)
			if n == "":
				return
			if not GameState.load_profile(n):
				_snd(-1)
				pc.timed_message(Ui320.t("M3"))
				pc.focus = 2
				return
			pc.texts[10042] = Ui320.t("M2") % n
			if kind == "press":
				_profile_ok()
		[10033, "enter"]:
			var n := pc.entry.strip_edges()
			if n == "":
				_snd(-1)
				pc.timed_message(Ui320.t("M6"))
				pc.focus = 10033
			elif GameState.profile_exists(n):
				_snd(-1)
				pc.timed_message(Ui320.t("M7"))
				pc.focus = 10033
			else:
				GameState.new_profile(n)
				GameState.generate_junkyard()
				GameState.save_game()
				_profile_page(true)
		[10033, "cancel"]:
			# 0x40190f: text-entry Escape only closes the create field.
			_profile_page()
			pc.focus = 10039
		[10039, "press"]:
			pc.entry_on = true
			pc.on_ids[10033] = true
			pc.off_ids.erase(10033)
			pc.off_ids[10042] = true
			pc.entry = ""
			pc.focus = 10033
		[10040, "press"]:
			# 0x4015d6: only a loaded profile can be removed.
			if GameState.player_name == "" or not GameState.profile_exists(GameState.player_name):
				_snd(-1)
				pc.timed_message(Ui320.t("M4"))
			else:
				pc.confirm(Ui320.t("M512") % GameState.player_name,
						PackedStringArray([Ui320.t("M32"), Ui320.t("M33")]), DLG_DELETE)
		[2, "press"]:
			_profile_ok()
		[10056, "press"]:
			pc.pop_page()


func _profile_ok() -> void:
	if GameState.player_name == "" or not GameState.profile_exists(GameState.player_name):
		_snd(-1)
		pc.timed_message(Ui320.t("M4"))
		return
	pc.clear()
	GameState.racers = 12
	from_main = false
	go(VEHICLE_INTRO, ROOM_CANTINA)


# --- vehicle select intro (state 18, 43c6f0) ---

const VI_EYE := [[-183, -200, 30], [60, -375, 30], [28, -195, 30]]
const VI_AT := [[0, 110, 30], [60, -375, 30]]

var vi_phase := 0
var vi_t := 0.0
var vi_planet := 0


## Five camera moves; phases 0 and 3 wait on a timer, the rest on the end of the move.
## SetupScreenScene 0x459d10 chooses slot38 or39; each can now contain a racer.
func _enter_vehicle_intro() -> void:
	vi_phase = 0
	vi_t = 3.0
	vi_planet = randi() % 8
	if prev_state != PLANET and prev_state != COURSE:
		_holo_s = 0.0
		_hide_holo()
	var guide := _cantina_guides[1 if GameState.tournament else 0] as ElmoActor
	if guide:
		# 0x459d5d: 0.6*camera36.eye + 0.4*holotable, at the room floor.
		guide.original_position = Vector3(28,-195,30) * 0.6 + Vector3(60,-375,30) * 0.4
		guide.original_position.z = -60.0
		guide.target_position = guide.original_position
		guide.original_yaw = rad_to_deg(atan2(guide.original_position.x-60.0,-375.0-guide.original_position.y))
		guide.play_state(2 if guide.actor_type == 1 else 0x11)
	for a: StringName in [&"ui_accept", &"ui_cancel"]:
		_held[a] = Input.is_action_pressed(a)
	# SetupScreenScene 0x459d36 starts at camera39, in the entrance, before walking in.
	cam_index(39,true)
	cam_look(_orig(VI_EYE[0]),_orig(VI_AT[0]))


## UpdateVehicleSelectIntro 0x43c77f /0x43c915: absolute Z = 0.8*Elmo height -60.
## The phase-one guide focus is independent of the camera eye.
func _vehicle_guide_focus() -> Vector3:
	var guide := _cantina_guides[1 if GameState.tournament else 0] as ElmoActor
	if not guide:
		return _orig(POD_POS)
	return _orig(Vector3(guide.original_position.x, guide.original_position.y, guide.focus_height * 0.8 - 60.0))


func _finish_vehicle_intro() -> void:
	var guide := _cantina_guides[1 if GameState.tournament else 0] as ElmoActor
	if guide:
		guide.original_position = guide.get_meta("cantina_home",ElmoActor.WAYPOINTS[9])
		guide.target_position = guide.original_position
		guide.original_yaw = _holo_facing(guide.original_position)
		guide.play_state(2 if guide.actor_type == 1 else 0x11)
	set_state(VEHICLE)


func _vehicle_intro(dt: float) -> void:
	var acc := _pressed(&"ui_accept")
	var can := _pressed(&"ui_cancel")
	if acc or can:
		_finish_vehicle_intro()
		return
	var moved := _cam_t >= 1.0
	if vi_phase < 2:
		_holo_p = vi_planet
		_holo_s = 0.5
	match vi_phase:
		0:
			vi_t -= dt
			if vi_t <= 0.0:
				cam_look(_orig(VI_EYE[0]),_orig(VI_AT[1]))
				vi_phase = 1
		1:
			if moved:
				# 0x43c90e..0x43c99b: holo off, guide plays native turn+walk (6/0x14), camera pans to track.
				_holo_s = 0.0
				_hide_holo()
				_projector_fields(false)
				var guide := _cantina_guides[1 if GameState.tournament else 0] as ElmoActor
				if guide:
					guide.walk_to(CANTINA_EXIT, NAN, false, CANTINA_GUIDE_SPEED)
				cam_look(cam.position, _vehicle_guide_focus())
				vi_phase = 2
		2:
			if moved:
				vi_t = 5.0
				vi_phase = 3
				cam_look(cam.position, _vehicle_guide_focus(), true)
		3:
			# Track the departing guide for 5.0 s (0x43c93a/0x43c988) or until it has exited.
			cam_look(cam.position, _vehicle_guide_focus(), true)
			vi_t -= dt
			var guide := _cantina_guides[1 if GameState.tournament else 0] as ElmoActor
			if vi_t <= 0.0 or guide == null or not guide.walking:
				cam_look(cam.position, _orig(VI_AT[1]))
				vi_phase = 4
		4:
			if moved:
				cam_look(_orig(VI_EYE[2]),cam_at)
				vi_phase = 5
		5:
			if moved:
				_finish_vehicle_intro()


# --- results (state 5, 439ce0) ---

var res_scores: Array = []        # last_result.scores sorted by place
var res_place := 0                # the local player's place (placeP1)
var res_track_idx := -1           # trackInCircuitIdx of the raced track
var res_scroll := 0.0
var res_won := 0
var res_ram_bonus := 0            # user-requested ram bounty, paid once
var res_fanfare := 0.0
var res_out := false              # hardcore: the player crashed out, no unlock, no purse
var res_step := 0                 # 0: unlock check due (flag 8), 1: payout due, 2: done
var res_unlocked := -1


## Entry (flag 4): records and the start scroll. Coming back from the show keeps the state.
## The name entry for a new record (state 2) is skipped: records take the profile name.
func _enter_results() -> void:
	cam_index(POD_CAM, true)
	if prev_state == UNLOCK_SHOW:
		return
	var r: Dictionary = GameState.last_result
	if not bool(r.get("junkyard_refreshed", false)):
		# swrObjHang_F4 ('Fini' @ 0x45a1d4): refresh junkyard once per finished race.
		r["junkyard_refreshed"] = true
		GameState.generate_junkyard()
	res_ram_bonus = GameState.award_race_bonus()
	res_scores = (r.get("scores", []) as Array).duplicate()
	res_scores.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.place < b.place)
	res_place = 0
	res_out = false
	for s: Dictionary in res_scores:
		if s.get("player", false):
			res_place = int(s.place)
			res_out = s.get("out", false)
			if not res_out and not bool(r.get("online",false)):
				GameState.enter_records(float(s.total), float(s.best), int(r.get("laps", 3)))
	if GameState.tournament and res_scores.size() > 3:
		# swrRace_ResultsMenu 0x43a24d..0x43a281: tied finishing totals share the earlier rank.
		for i in range(1, res_scores.size()):
			var cur: Dictionary = res_scores[i]
			var prev_s: Dictionary = res_scores[i - 1]
			if not bool(cur.get("out", false)) and not bool(prev_s.get("out", false)) \
					and float(cur.get("total", -1.0)) > 0.0 \
					and is_equal_approx(float(cur.total), float(prev_s.total)):
				cur.place = prev_s.place
				if cur.get("player", false):
					res_place = int(cur.place)
	res_track_idx = GameState.track_in_circuit()
	res_scroll = 0.0
	if res_place > 3:
		res_scroll = maxf((res_place - 3) * -30.0, 150.0 - 30.0 * res_scores.size())
	res_won = 0
	res_fanfare = 2.0
	res_step = 0
	# without opponents the configured field stands in for numPlayers > 3 (deviation)
	if not (GameState.tournament and GameState.racers > 3 and res_place > 0):
		res_step = 2
		GameState.save_game()


func _results(dt: float) -> void:
	if res_step == 0:
		res_step = 1
		if res_place == 1 and not res_out:
			res_unlocked = GameState.unlock_favourite()
			if res_unlocked >= 0:
				go(UNLOCK_SHOW, ROOM_HANGAR)
				return
	if res_step == 1:
		res_step = 2
		res_won = GameState.tournament_result(99 if res_out else res_place, float(GameState.last_result.get("damage", 0.0)))
	if res_fanfare > 0.0:
		res_fanfare -= dt
		if res_fanfare <= 0.0:
			Sfx.play(0xb6, 7, 0.25, 1.0)                # 43a5dc

	_title(189, 20)
	var n := res_scores.size()
	for i in n:
		var s: Dictionary = res_scores[i]
		var y := 30.0 * i + 30.0 + res_scroll + 15.0
		var a := 255.0
		if y < 45.0:
			a = 255.0 - (45.0 - y) * 8.0
		if y > 160.0:
			a = 255.0 - (y - 160.0) * 8.0
		a = clampf(a, 0.0, 255.0) / 255.0
		var p := int(s.pilot)
		var slot := GameState.base_pilot(p)          # a secret pod shows its base racer's portrait
		for k in i:
			if GameState.base_pilot(int(res_scores[k].pilot)) == slot:
				slot += 0x17
		ui.sprite(slot, 30, y, 0.5, 0.5, Color(1, 1, 1, a))
		var mine: bool = s.get("player", false)
		var col := Color(OLIVE if mine else CYAN, a)
		ui.text(88, y + 10, "~r~s%d:" % int(s.place), col)
		ui.text(92, y + 11, "~f4~s" + GameState.pilot_name(p), col)
		ui.text(265, y + 10, "~s" + _result_time(s), col)
		var display := String(s.get("player_name", ""))
		if display != "":
			ui.text(100, y + 19, "~f4~s" + display, col)
		elif mine:
			ui.text(100, y + 19, "~f4~s" + GameState.player_name, col)
	if n > 4:
		# swrRace_ResultsMenu 0x43ab58: down compares int(150 - 30 * n) against res_scroll.
		_scrollbar(290, 30, 144, res_scroll < 0.0, (150.0 - 30.0 * n) < res_scroll, dt)
		res_scroll = clampf(res_scroll + 300.0 * Input.get_axis("ui_down", "ui_up") * dt,
				150.0 - 30.0 * n, 0.0)
	if res_won+res_ram_bonus > 0:
		ui.text(135,205,Ui320.t(575) % (res_won+res_ram_bonus),Color.WHITE)
		_coin_req = Vector4(7.0, -7.0, 1.0, 1.0)            # 0x43a9f9
		if res_ram_bonus > 0:
			ui.text(160,218,"~c~sRAM BONUS: %d" % res_ram_bonus,CYAN)

	var acc := _pressed(&"ui_accept")
	var can := _pressed(&"ui_cancel")
	if acc or can:
		_snd(0x54)
		if GameState.tournament and not res_out and res_place > 0 and res_place <= 3 and res_track_idx == 6:
			var top: Array[int] = []
			for i in mini(3, n):
				top.append(int(res_scores[i].pilot))
			GameState.last_result.podium = top
			go(PLANET_INTRO)
		else:
			_after_results()


static func _result_time(score: Dictionary) -> String:
	return "DNF" if score.get("out",false) or float(score.get("total",-1.0)) < 0.0 else Race.fmt_time(float(score.total))


## DrawScrollbar 0x43fe90: frame caps and a bar h/3 tall, arrows fading in/out at 838,2/s
## (0x50c57c/0x50c580) while there is more above/below; the held direction lights its arrow.
func _scrollbar(x: float, y: float, h: float, up: bool, down: bool, dt: float) -> void:
	_sb_alpha[0] = clampf(_sb_alpha[0] + (838.2 if up else -838.2) * dt, 0.0, 254.0)
	_sb_alpha[1] = clampf(_sb_alpha[1] + (838.2 if down else -838.2) * dt, 0.0, 254.0)
	var frame := Color8(163, 190, 17, 254)
	var lit := Color8(50, 255, 255, 254)
	ui.sprite(0xb2, x - 27, y - 11, 1, 1, frame)
	ui.sprite(0xb1, x - 20, y - 7, 1, 1, Color(CYAN, _sb_alpha[0] / 255.0))
	ui.sprite(0xb5, x - 27, y + h + 15, 1, 1, frame)
	ui.sprite(0xb4, x - 20, y + h + 23, 1, 1, Color(CYAN, _sb_alpha[1] / 255.0))
	ui.sprite(0xb7, x - 17, y + 18, 1, h * 0.3333, frame)
	if down and Input.is_action_pressed("ui_down"):
		ui.sprite(0xb6, x - 32, y + h - 19, 1, 1, lit)
	if up and Input.is_action_pressed("ui_up"):
		ui.sprite(0xb3, x - 32, y - 17, 1, 1, lit)


# --- new pilot show (state 17, 43d4e0) ---

const SHOW_POD := Vector3(0, 1200, 50)
const SHOW_FOCUS := Vector3(0,-1000,-97) # 0x459f9f slot52 droid position, 0x43d54d sets focus Z=-97
const SHOW_EYE := Vector3(0,-500,-97)   # focus+(0,500,0), then eye X+=500 after2s

var show_t := 0.0
var show_moved := false
var _unlock_droid: OrigModel


## 12 s fly-by: the pod runs down y at 100/s, the camera starts 500 aside and pans after 2 s.
func _enter_unlock_show() -> void:
	show_t = 12.0
	show_moved = false
	_display_time = 0.0
	_load_pod(res_unlocked if res_unlocked >= 0 else int(GameState.hangar.tracks[GameState.track].favourite))
	_native_display_pod(SHOW_POD)
	if _unlock_droid:
		_unlock_droid.queue_free()
	_unlock_droid = ElmoActor.new()
	if _unlock_droid.setup(109,1,Vector3(0,-1000,-157),0.0,0x10):
		add_child(_unlock_droid)
	else:
		_unlock_droid.free()
		_unlock_droid = null
	for a: StringName in [&"ui_accept", &"ui_cancel"]:
		_held[a] = Input.is_action_pressed(a)
	Sfx.play(0xa1, 7, 0.25, 0.8)
	cam_look(_orig(SHOW_EYE),_orig(SHOW_FOCUS),true)


func _unlock_show(dt: float) -> void:
	var p := SHOW_POD + Vector3(0, -100.0 * (12.0 - show_t), 0)
	_native_display_pod(p)
	_display_time += dt
	for m in _pod_models:
		if m is OrigModel:
			(m as OrigModel).display_bob(_display_time)
	_update_display_cables()
	if show_t <= 10.0 and not show_moved:
		show_moved = true
		cam_look(_orig(SHOW_EYE+Vector3(500,0,0)),Vector3.ZERO)
	show_t -= dt
	var acc := _pressed(&"ui_accept")
	var can := _pressed(&"ui_cancel")
	if show_t <= 0.0 or acc or can:
		go(RESULTS, ROOM_CANTINA)


# --- taunt (state 15, 43ca30) ---

const TAUNT_EYE := [[296,-206,-68],[315,-566,-70]] # 0x43ca30
const TAUNT_AT := [[0,-680,-68],[-315,365,-82]]
const TAUNT_POS := [Vector3(200,-300,-157),Vector3(200,-500,-157)] # 0x459e93

var taunt_t := 0.0
var taunt_said := [false, false]
var _taunt_pods: Array[Node3D] = []
var _taunt_pod_t := 0.0


## The track favourite taunts, then the player's pilot answers (Space on Start Race, _start_race).
## Timer 5 at half speed (10 s), original Elmo positions, gesture clips and camera cuts.
func _enter_taunt() -> void:
	taunt_t = 5.0
	taunt_said = [false, false]
	_taunt_build()
	for a: StringName in [&"ui_accept", &"ui_cancel"]:
		_held[a] = Input.is_action_pressed(a)
	cam_look(_orig(TAUNT_EYE[0]),_orig(TAUNT_AT[0]),true)


## The secret pre-race sequence cuts between the two pilots. The pilot puppets use their native
## model animation data. Actor 0 is the player; actor 1 (the favourite) speaks first.
func _taunt_build() -> void:
	_taunt_free()
	_taunt_pod_t = 0.0
	var player := GameState.pilot
	var favourite := GameState.base_pilot(int(GameState.hangar.tracks[GameState.track].favourite))
	var ids := [player, favourite]
	for i in ids.size():
		var pilot := int(ids[i])
		var base_p := GameState.base_pilot(pilot)
		var actor := ElmoActor.new()
		if not actor.setup(int(GameState.pods[pilot].puppet),2,TAUNT_POS[i],180.0 if i == 0 else 0.0,0x14):
			actor.free()
			continue
		add_child(actor)
		_taunt_actors.append(actor)
		# 0x43cc58 / 0x43cc84..0x43cca5: two display pods; player pod shifts Y by 200 (pilot 7) or 400 (pilot 17).
		var pod_y := (200.0 if base_p == 7 else (400.0 if base_p == 17 else 0.0)) if i == 0 else -2500.0
		_taunt_pod(pilot, Vector3(0.0, pod_y, 50.0))


## AnimateDisplayPod 0x4337e0 for one taunt pod: the scene pose, the model centre offset and
## the baked shadows at original z −157. The pods are only background dressing here.
func _taunt_pod(pilot: int, pos: Vector3) -> void:
	var holder := Node3D.new()
	add_child(holder)
	var pd: Dictionary = GameState.pods[pilot]
	var models: Array[OrigModel] = []
	for id: int in [int(pd.pod), int(pd.alt)]:
		if not OrigModel.model_exists(id):
			continue
		var m := OrigModel.new()
		m.hide_seated_pilot = id == int(pd.alt)
		if m.load_model(id):
			holder.add_child(m)
			models.append(m)
			if id == int(pd.alt) and models[0].model_id == int(pd.pod):
				models[0].graft(m)
		else:
			m.free()
	if models.is_empty():
		holder.queue_free()
		return
	if models[0].model_id == int(pd.pod):
		models[0].fill_shared_engines()
	for m in models:
		m.hide_exhaust_sprites()
		m.set_scene_pose(true)
	var box := AABB()
	var first := true
	for m in models:
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			if not PodModel._shown(mi, holder):
				continue
			var xf: Transform3D = holder.global_transform.affine_inverse() * mi.global_transform
			var b: AABB = xf * (mi as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b)
			first = false
	var centre := box.get_center()
	for m in models:
		m.position -= centre
	var basis := Basis.from_scale(Vector3.ONE * DISPLAY_SCALE)
	holder.transform = Transform3D(basis, _orig(pos) + basis * centre)
	for m in models:
		for part_id in [62, 63, 64]:
			var shadow: Node3D = m.part(part_id)
			if shadow == null:
				continue
			for index: int in m._rest.size():
				if m.nodes[index] == shadow:
					m._rest[index].origin.z = (-157.0 - pos.z) / DISPLAY_SCALE
					shadow.transform = m._local(index)
					_fix_shadow_depth(shadow, DISPLAY_SCALE)
					break
	if models[0].model_id == int(pd.pod):
		_build_display_cables(models[0], _taunt_cables)
		_update_display_cables(_taunt_cables)
	_taunt_pods.append(holder)


func _taunt_free() -> void:
	for c: Array in _taunt_cables:
		if is_instance_valid(c[1]):
			(c[1] as Node).queue_free()
	_taunt_cables.clear()
	for actor in _taunt_actors:
		if is_instance_valid(actor):
			actor.queue_free()
	_taunt_actors.clear()
	for pod in _taunt_pods:
		if is_instance_valid(pod):
			pod.queue_free()
	_taunt_pods.clear()


func _taunt(dt: float) -> void:
	Sfx.keep(0x1b, 7, 0.05, 0.8)                  # cantina ambience (43cc0e), asked each frame
	_taunt_pod_t += dt
	for pod in _taunt_pods:
		for m in pod.get_children():
			if m is OrigModel:
				(m as OrigModel).display_bob(_taunt_pod_t)
	_update_display_cables(_taunt_cables)
	var fav := int(GameState.hangar.tracks[GameState.track].favourite)
	if taunt_t > 2.75 and taunt_t < 4.5:
		if not taunt_said[0]:
			taunt_said[0] = true
			if _taunt_actors.size() == 2:
				_taunt_actors[1].play_state(0x18)
			Sfx.play(0xb7 + fav, 7, 0.25, 1.0, false, &"Voice")
		ui.text(160, 200, "~c~s" + Ui320.t("TAUNT%d" % fav), Color8(120, 170, 170))
	if taunt_t > 0.25 and taunt_t < 2.5:
		if not taunt_said[1]:
			taunt_said[1] = true
			if _taunt_actors.size() == 2:
				# 0x43ce17: only SetAnimStateById(0x1c, 0x18); the favourite keeps 0x18.
				_taunt_actors[0].play_state(0x18)
			cam_look(_orig(TAUNT_EYE[1]),_orig(TAUNT_AT[1]),true)
			Sfx.play(0xb7 + GameState.base_pilot(GameState.pilot), 7, 0.25, 1.0, false, &"Voice")
		ui.text(160, 200, "~c~s" + Ui320.t("TAUNT%d" % GameState.base_pilot(GameState.pilot)), Color8(170, 170, 0))
	if taunt_t > 0.0:
		taunt_t -= dt * 0.5
		var acc := _pressed(&"ui_accept")
		var can := _pressed(&"ui_cancel")
		if taunt_t > 0.0 and not (acc or can):
			return
	taunt_t = 0.0
	Sfx.stop_voices()
	Sfx.stop_id(0x1b)
	_begin_race()


# --- podium / planet intro (state 16, 43ceb0) ---

## Camera cuts by timer: [below, look target, cam target]; phase 0 is relative (+125 / +150 z).
const PODIUM_CUTS := [
	[30.0, [0, 0, 25], [-500, 250, 150]],
	[23.0, null, [-500, -200, 50]],
	[20.0, [0, -150, -25], [800, -400, 0]],
	[14.0, [0, 150, -50], [100, 300, -25]],
	[9.0, [0, 0, 25], [-5000, -2000, 1000]],
]

# 0x4c0298 by the player's circuit place, swrObjJdge_tauntSoundIdsDelayed 0x4c4a68 by pilot
const PODIUM_LINE := [2, 3, 4, 1, 3]
const TAUNT_DELAYED := [3, 22, 20, 19, 2, 16, 8, 24, 15, 11, 10, 14, 9, 12, 17, 6, 5, 18, 13, 4, 21, 23, 7, 0]
const PODIUM_Y := [0.0, -150.0, 150.0]
const PODIUM_ARENA_MODEL := 127        # 0x7f: LoadScreenAssets 0x459033
const PODIUM_PLATFORM_MODEL := 124     # 0x7c: LoadScreenAssets 0x458ff0
const PODIUM_BADGE_MODELS := [123, 125, 126] # 0x7b, 0x7d, 0x7e: places 1..3

var podium_t := 0.0
var podium_said := false             # sfx flag 0x1000000: the pilot's line after the announcer
var podium_phase := 0
var podium_winner := 0
var podium_angle := [0.0, 0.0, 0.0]
var podium_look := Vector3.ZERO
var podium_eye := Vector3.ZERO
var _podium_nodes: Array[Node3D] = []
var _podium_stands: Array[Node3D] = []
var _podium_holo: OrigModel


## 0x43d298..0x43d303 / LoadScreenAssets 0x459033: native podium arena model 127 (0x7f), scale 0.4, untinted.
func _build_podium_holo() -> void:
	var m := OrigModel.new()
	if m.load_model(PODIUM_ARENA_MODEL):
		m.scale = Vector3.ONE * 0.4
		m.position = Vector3.ZERO
		add_child(m)
		_podium_holo = m
	else:
		m.free()


## After the last track of a circuit the top three Cantina characters stand at PODIUM_Y
## (place 1 at z 0, then 50 lower each) and bob by 15 sin(angle); the angle runs at
## PodData+0x20 / 2 per second. 33 s, cannot be skipped. SetupScreenScene 0x459f2b..0x459f9a
## sets yaw -90° and animation 0x1c; 0x43d298 draws arena 127 + stand/badge models 124/[123,125,126].
func _enter_podium() -> void:
	podium_t = 33.0
	podium_phase = 0
	podium_look = Vector3(0, 0, -100)
	podium_eye = Vector3(300, 0, -100)
	_clear_podium()
	for k: int in _rooms:
		_rooms[k].visible = false
	if _holo_projector:
		_holo_projector.visible = false
	if _shop_guest:
		_shop_guest.visible = false
	var top: Array = GameState.last_result.get("podium", [])
	for i in mini(top.size(), 3):
		podium_angle[i] = randf() * 360.0
		var z := -50.0 * i + 15.0 * sin(deg_to_rad(podium_angle[i]))
		var pos_xf := Transform3D(Basis.IDENTITY, _orig(Vector3(0.0, PODIUM_Y[i], z)))
		var holder := Node3D.new()
		holder.transform = pos_xf
		add_child(holder)
		_podium_nodes.append(holder)
		var pd: Dictionary = GameState.pods[int(top[i])]
		var actor := ElmoActor.new()
		if actor.setup(int(pd.puppet), 2, Vector3.ZERO, -90.0, 0x1c):
			holder.add_child(actor)
		else:
			actor.free()
		var stand := Node3D.new()
		stand.transform = pos_xf
		add_child(stand)
		_podium_stands.append(stand)
		var stand_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(-75.0)) * 0.1, Vector3.ZERO)
		for model_id: int in [PODIUM_PLATFORM_MODEL, PODIUM_BADGE_MODELS[i]]:
			var sm := OrigModel.new()
			if sm.load_model(model_id):
				sm.transform = stand_xf
				stand.add_child(sm)
			else:
				sm.free()
	_build_podium_holo()
	podium_winner = GameState.base_pilot(int(top[0])) if not top.is_empty() else GameState.base_pilot(GameState.pilot)
	var circ := clampi(GameState.circuit, 0, PODIUM_LINE.size() - 1)
	podium_said = false
	Sfx.voice_then(3, 0, PODIUM_LINE[circ], 5, 0, TAUNT_DELAYED[podium_winner % 24])   # 43cfab
	cam_look(_orig(podium_eye),_orig(podium_look),true)


func _clear_podium() -> void:
	for n in _podium_nodes:
		n.queue_free()
	_podium_nodes.clear()
	for s_node in _podium_stands:
		s_node.queue_free()
	_podium_stands.clear()
	if _podium_holo:
		_podium_holo.queue_free()
		_podium_holo = null


func _podium(dt: float) -> void:
	# crowd loop 5 (43d02d), asked each frame: 0.75 while a voice cools down
	var busy := Sfx.voice_busy()
	if not busy and not podium_said:
		podium_said = true
		Sfx.voice(1, podium_winner, 0xf)
	Sfx.keep(5, 6, 0.25, 0.75 if busy else 1.0)
	var top: Array = GameState.last_result.get("podium", [])
	for i in _podium_nodes.size():
		var rate := float(GameState.pods[int(top[i])].scale)
		podium_angle[i] = fmod(podium_angle[i] + rate * dt * 0.5, 360.0)
		var z := -50.0 * i + 15.0 * sin(deg_to_rad(podium_angle[i]))
		_podium_nodes[i].transform = Transform3D(Basis.IDENTITY, _orig(Vector3(0.0, PODIUM_Y[i], z)))
		if i < _podium_stands.size():
			_podium_stands[i].transform = _podium_nodes[i].transform
	var cut := -1.0
	if podium_phase == 0:
		cut = 32.0
	elif podium_phase <= PODIUM_CUTS.size():
		cut = PODIUM_CUTS[podium_phase - 1][0]
	if cut > 0.0 and podium_t < cut:
		if podium_phase == 0:
			podium_look.z += 125.0
			podium_eye.z += 150.0
		else:
			var c: Array = PODIUM_CUTS[podium_phase - 1]
			if c[1] != null:
				podium_look = Vector3(c[1][0], c[1][1], c[1][2])
			podium_eye = Vector3(c[2][0], c[2][1], c[2][2])
		podium_phase += 1
		cam_look(_orig(podium_eye),_orig(podium_look))
	podium_t -= dt
	if podium_t <= 0.0:
		_clear_podium()
		_after_results()


# --- name entry (state 2, 4367c0) ---

## On PC the name comes from the window menu's profile page; state 2 only saves the profile
## and moves on to the next state (from vehicle select: planet select).
func _enter_name() -> void:
	GameState.save_game()
	go(PLANET, ROOM_CANTINA)


func _unported(_dt: float) -> void:
	ui.text(160, 110, "~c~sstate %d" % state, Color.WHITE)
	if _pressed("ui_cancel") or _pressed("ui_accept"):
		go(MAIN, ROOM_CANTINA)


func _exit_tree() -> void:
	if OnlineSession and OnlineSession.mp:
		if OnlineSession.mp.phase_changed.is_connected(_on_mp_phase_changed):
			OnlineSession.mp.phase_changed.disconnect(_on_mp_phase_changed)
		if OnlineSession.mp.roulette_tick.is_connected(_on_mp_roulette_tick):
			OnlineSession.mp.roulette_tick.disconnect(_on_mp_roulette_tick)
		if OnlineSession.mp.race_launch_requested.is_connected(_on_mp_race_launch):
			OnlineSession.mp.race_launch_requested.disconnect(_on_mp_race_launch)


# --- Multiplayer Cantina Bar & Holo-Table Voting ---

func _mp() -> MpSessionStateScript:
	return OnlineSession.mp as MpSessionStateScript if OnlineSession else null


func _ensure_mp_bar() -> void:
	if is_instance_valid(_mp_bar_ui):
		return
	_mp_bar_layer = CanvasLayer.new()
	_mp_bar_layer.layer = 32
	_mp_bar_layer.name = "MpBarLayer"
	add_child(_mp_bar_layer)
	_mp_bar_ui = MpBarUiScript.new()
	_mp_bar_layer.add_child(_mp_bar_ui)
	_mp_bar_ui.sound.connect(_snd)
	_mp_bar_ui.closed.connect(_on_mp_bar_closed)


func _set_mp_bar_visible(on: bool) -> void:
	if on:
		if pc and not pc.stack.is_empty():
			pc.clear()
		_ensure_mp_bar()
		_mp_bar_layer.visible = true
		_mp_bar_ui.visible = true
		_mp_bar_ui.call("set_subview", 3 if OnlineSession.in_room() else 0)
		_mp_bar_ui.call("sync_held_input", 2)
	elif is_instance_valid(_mp_bar_layer):
		_mp_bar_ui.visible = false
		_mp_bar_layer.visible = false


func _on_mp_bar_closed() -> void:
	var mp := _mp()
	if mp:
		mp.leave_room()
	else:
		OnlineSession.disconnect_session()
	GameState.online = false
	GameState.online_all_unlocked = false
	_set_mp_bar_visible(false)
	set_state(SPLASH)


func _on_mp_phase_changed(new_phase: int) -> void:
	var mp := _mp()
	if mp == null or not is_inside_tree():
		return
	match new_phase:
		mp.Phase.BAR_LOBBY:
			go(MP_BAR, ROOM_CANTINA)
		mp.Phase.POD_SELECT:
			go(MP_POD_SELECT, ROOM_CANTINA)
		mp.Phase.TRACK_VOTE:
			go(MP_TRACK_VOTE, ROOM_CANTINA)
		mp.Phase.TRACK_ROULETTE:
			go(MP_TRACK_ROULETTE, ROOM_CANTINA)


func _on_mp_roulette_tick(_idx: int, landed: bool) -> void:
	_snd(0x54 if landed else 0x58)


func _on_mp_race_launch() -> void:
	GameState.online_all_unlocked = false
	_start_online_race({})


func _enter_mp_bar_intro() -> void:
	_mp_bar_phase = 0
	for a: StringName in [&"ui_accept", &"ui_cancel"]:
		_held[a] = Input.is_action_pressed(a)
	cam_index(39, true)
	cam_look(_orig(MP_BAR_MID_EYE), _orig(MP_BAR_AT))


func _mp_bar_intro(_dt: float) -> void:
	var acc := _pressed(&"ui_accept")
	var can := _pressed(&"ui_cancel")
	if acc or can:
		_snd(0x54)
		cam_look(_orig(MP_BAR_EYE), _orig(MP_BAR_AT), true)
		set_state(MP_BAR, ROOM_CANTINA)
		return
	if _cam_t >= 1.0:
		if _mp_bar_phase == 0:
			_mp_bar_phase = 1
			cam_look(_orig(MP_BAR_EYE), _orig(MP_BAR_AT))
		else:
			set_state(MP_BAR, ROOM_CANTINA)


func _enter_mp_bar() -> void:
	var instant := prev_state == MP_BAR_INTRO or _room_changed or prev_state < 0
	cam_look(_orig(MP_BAR_EYE), _orig(MP_BAR_AT), instant)


func _mp_bar(_dt: float) -> void:
	_projector_opacity(HOLO_FIELD_OPACITY * 0.55)


func _enter_mp_pod_select() -> void:
	GameState.tournament = false
	GameState.online_all_unlocked = true
	pilots = GameState.pilot_list(true)
	veh_sel = clampi(pilots.find(GameState.pilot), 0, maxi(pilots.size() - 1, 0))
	veh_shown = -1
	veh_trans = 0.0
	veh_leave = -1
	veh_rot = 360.0
	cam_index(POD_CAM, _room_changed)


func _mp_pod_select(dt: float) -> void:
	var mp := _mp()
	var confirmed := mp != null and bool(mp.local_member().get("pod_confirmed", false))
	if confirmed:
		pc.off_ids.erase(4)
		pc.off_ids[2] = true
	else:
		pc.off_ids[4] = true
		pc.off_ids.erase(2)
	var prev_sel := veh_sel
	var p := _step_pod_holo_visuals(dt, not confirmed)
	if not confirmed and veh_sel != prev_sel and mp:
		mp.set_local_pod(p, false)

	var lv := clampi(int(mp.settings.upgrade_level) if mp else GameState.online_upgrade_level, 0, 5)
	var mode := String(mp.settings.get("stats_mode", GameState.online_stats_mode)) if mp else GameState.online_stats_mode
	var base_p := clampi(int(mp.settings.get("base_pilot", GameState.online_base_pilot)) if mp else GameState.online_base_pilot, 0, 22)
	var kmh := GameState.mp_upgrade_speed_kmh(lv, mode, base_p)
	if show_stats:
		stats_panel(105, 126, GameState.stat_bars(GameState.mp_stats_for(p, lv, mode, base_p)))
		var mode_tag := (Ui320.own("FAIRPLAY (%s) / LV.%d (%d KM/H)", "FAIRPLAY (%s) / ST.%d (%d KM/H)") % [GameState.mp_short_pilot_name(base_p).to_upper(), lv, kmh]) \
				if mode == GameState.MP_STATS_IDENTICAL \
				else (Ui320.own("BALANCED / LV.%d (%d KM/H)", "AUSGEGLICHEN / ST.%d (%d KM/H)") % [lv, kmh])
		ui.text(188, 212, "~f4~c~s" + mode_tag, CYAN)

	var total_players := maxi(mp.members.size(), 1) if mp else 1
	var ready_players: int = mp.confirmed_pod_count() if mp else 0
	ui.text(16, 10, "~f4~s" + (Ui320.own("POD SELECT: %d/%d", "POD-WAHL: %d/%d") % [ready_players, total_players]), CYAN)
	var secs := ceili(maxf(mp.phase_time_left, 0.0)) if mp else 60
	var tcol := C_MP_TIME(secs)
	ui.text(306, 10, "~r~s%d:%02d" % [secs / 60, secs % 60], tcol)
	if confirmed:
		ui.text(160, 224, "~f4~c~s" + Ui320.own("POD CONFIRMED - WAITING...", "POD BESTÄTIGT - WARTE..."), Color8(80, 255, 100))

	if not confirmed and _pressed("ui_accept") and veh_trans >= 0.75:
		_snd(0x54)
		if mp:
			mp.set_local_pod(p, true)
	elif confirmed and _pressed("ui_cancel"):
		_snd(0x4d)
		if mp:
			mp.set_local_pod(p, false)


func _enter_mp_track_vote() -> void:
	GameState.tournament = false
	GameState.online_all_unlocked = true
	_init_track_sprites()
	_track_hover_dirty = false
	_track_click_pending = false
	GameState.circuit = 0
	_handle_circuits()
	trk_sel = 0
	trk_target = trk_sel
	shown_circuit = GameState.circuit
	GameState.track = _sel_track()
	if GameState.track >= 0:
		shown_planet = int(GameState.hangar.tracks[GameState.track].planet)
	trk_trans = 0.0
	cam_index(37, _room_changed)


func _mp_track_vote(dt: float) -> void:
	var mp := _mp()
	var voted := mp != null and bool(mp.local_member().get("vote_confirmed", false))
	if voted:
		pc.off_ids.erase(4)
		pc.off_ids[2] = true
	else:
		pc.off_ids[4] = true
		pc.off_ids.erase(2)
	var res := _step_planet_holo_visuals(dt, not voted, Ui320.own("TRACK VOTING", "STRECKEN-VOTING"))
	var clicked := bool(res.clicked)
	var t := int(res.track)
	if not voted and mp and t >= 0 and int(mp.local_member().get("vote_track", -1)) != t:
		mp.set_local_vote(t, false)

	var total_players := maxi(mp.members.size(), 1) if mp else 1
	var voted_players: int = mp.confirmed_vote_count() if mp else 0
	ui.text(16, 10, "~f4~s" + (Ui320.own("VOTES: %d/%d", "STIMMEN: %d/%d") % [voted_players, total_players]), CYAN)
	var secs := ceili(maxf(mp.phase_time_left, 0.0)) if mp else 60
	ui.text(306, 10, "~r~s%d:%02d" % [secs / 60, secs % 60], C_MP_TIME(secs))

	if mp:
		var summary: Array = mp.vote_summary()
		if not summary.is_empty():
			var parts: Array[String] = []
			for i in mini(3, summary.size()):
				var row: Dictionary = summary[i]
				parts.append("%s X%d" % [_track_name(int(row.track)).substr(0, 14), int(row.votes)])
			ui.text(160, 217, "~f4~c~s" + Ui320.own("POOL: ", "LOS-POOL: ") + " / ".join(parts), OLIVE)

	if voted:
		var vt := int(mp.local_member().get("vote_track", t)) if mp else t
		ui.text(160, 228, "~f4~c~s" + (Ui320.own("VOTE: %s", "STIMME: %s") % _track_name(vt)), Color8(80, 255, 100))

	if not voted and (_pressed("ui_accept") or clicked) and t >= 0:
		_snd(0x54)
		if mp:
			mp.set_local_vote(t, true)
	elif voted and _pressed("ui_cancel"):
		_snd(0x4d)
		if mp:
			mp.set_local_vote(int(mp.local_member().get("vote_track", t)), false)


func _enter_mp_track_roulette() -> void:
	cam_index(37, _room_changed)
	_projector_fields(true)


func _mp_track_roulette(_dt: float) -> void:
	var mp := _mp()
	if mp == null:
		return
	var r: Dictionary = mp.roulette
	var tickets: Array = r.get("tickets", [])
	if tickets.is_empty():
		return
	var cur := clampi(mp.roulette_cursor, 0, tickets.size() - 1)
	var active_ticket: Dictionary = tickets[cur]
	var t_id := clampi(int(active_ticket.get("track", 0)), 0, 24)
	_holo_p = int(GameState.hangar.tracks[t_id].planet)
	_holo_s = 0.55
	var landed: bool = mp.roulette_landed
	if landed:
		_track_holo_t = int(r.get("winner_track", t_id))
		_track_holo_s = 0.55

	ui.text(160, 24, "~c~s" + (Ui320.own("SELECTED TRACK!", "GEWÄHLTE STRECKE!") if landed else Ui320.own("RANDOM DRAW", "ZUFALLSAUSLOSUNG")), GREEN if landed else CYAN)
	var show_n := mini(tickets.size(), 5)
	var first := clampi(cur - 2, 0, maxi(tickets.size() - show_n, 0))
	var f4: Dictionary = Ui320._fonts.fonts[Ui320._fonts.slots[4]]
	for i in show_n:
		var idx := first + i
		var tk: Dictionary = tickets[idx]
		var tr := int(tk.get("track", 0))
		var voter := String(tk.get("voter", "")).substr(0, 16)
		var line_txt := "%s (%s)" % [_track_name(tr), voter]
		var y := 48.0 + i * 15.0
		var is_cur := idx == cur
		if is_cur:
			var box_w := clampf(float(Ui320.string_width(line_txt, f4)) + 16.0, 184.0, 304.0)
			ui.rect(160.0 - box_w * 0.5, y - 2, box_w, 13, Color8(10, 62, 74, 210))
		var col := (Color8(80, 255, 100) if landed else Color8(255, 240, 60)) if is_cur else CYAN
		ui.text(160, y + 2, "~f4~c~s" + line_txt, col)

	if landed:
		var win_tr := int(r.get("winner_track", t_id))
		var win_tk: Dictionary = tickets[clampi(int(r.get("winner_index", cur)), 0, tickets.size() - 1)]
		ui.text(160, 184, "~c~s" + _track_name(win_tr), GREEN)
		ui.text(160, 200, "~f4~c~s" + (Ui320.own("PICKED BY: %s", "LOS VON: %s") % String(win_tk.get("voter", ""))), OLIVE)
		ui.text(160, 217, "~f4~c~s" + Ui320.own("LOADING RACE...", "RENNEN WIRD GELADEN..."), CYAN)


func C_MP_TIME(secs: int) -> Color:
	if secs <= 5:
		return Color8(255, 80, 60) if int(phase * 4.0) % 2 == 0 else Color.WHITE
	if secs <= 15:
		return Color8(255, 220, 60)
	return CYAN
