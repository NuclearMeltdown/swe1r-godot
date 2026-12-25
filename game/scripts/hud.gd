class_name Hud
extends CanvasLayer
## The original in-race HUD on the 320x240 screen (docs/hud.md): frame sprites (0x4603f0),
## swrObjJdge_DrawRaceHUD 0x45f230: speed, time, lap and place (0x460950), speed dial (0x45fe70),
## minimap (0x4634a0) and the engine display (0x4611f0): three segments per engine coloured by
## the damage of each part, outlines coloured by heat, warning texts below.

const B := 175.0                     # top of the engine display (65 for player 2 in split screen)
const SPRITE_SCALE := 0.75
const TEXT_X := 54.0
const GREEN := Color8(89, 140, 54, 254)
const TEAL := Color8(0, 110, 143, 254)
const WHITE_190 := Color8(255, 255, 255, 190)
const SUN_SLOT := 63
const FLARE_SLOT := 65
const FLARE_POS := [1.0, 0.75, 0.63, 0.43, 0.25, -0.18, -0.43, -1.35]
const FLARE_SIZE := [0.8, 0.75, 0.75, 2.0, 1.4, 0.75, 0.75, 0.5]
const FLARE_TINT := [Color8(255, 255, 200), Color8(255, 255, 200), Color8(180, 255, 180),
		Color8(255, 255, 200), Color8(180, 255, 180), Color8(180, 255, 180),
		Color8(180, 180, 255), Color8(180, 180, 180)]
# Race sprite slot -> texture (loader 0x464630); 5 and 6 are plain fills.
const SLOT_TEX := {0: 100, 1: 100, 2: 103, 3: 102, 4: 105, 7: 107, 8: 107, 9: 108, 10: 102,
		11: 106, 12: 106, 13: 75, 15: 99, 16: 99, 17: 104, 18: 101, 25: 75,
		27: 46, 28: 47, 29: 48, 30: 46, 31: 47, 32: 48, 33: 49, 34: 49}
enum { GAP_ARROWS, PROGRESS_RING, MAP_FAR, MAP_NEAR, MAP_FULL, OFF }   # MAP_FULL = user wish

static var hud_mode := MAP_FAR        # CycleHudMode 0x45e1a0, kept across races

var pod: Pod
var race: Race

var _ui := Ui320.new()
var _mma := 0.0                        # minimap fade, +-2/s
var _map_range := 1500.0
var _map_step := 0.2
var _dial := 0.0                       # speed dial ring, +-4/s while boost can charge
var _odd := false
var _record_lap := -1                  # lap whose record sound already played
var _fade := 0.0
var _rate := 0.0
var _hold := 0.0
var _blink := 0.0                      # falls 1.5/s and wraps, drives every blinking colour
var _phase := false                    # engineStatus bit 2, flips every frame
var _repair_t := 0.0                   # how long Repair was held with nothing to repair
var _spec_arrow_alpha := 0.0
var _spec_arrow_dir := 1.0
var _seg_col: Array[Color] = []
var _out_col: Array[Color] = [Color(), Color()]
var _texts: Array = []                 # [text, y, colour]
var _full_paths := PackedVector2Array()
var _full_bounds := Rect2()
var _full_segments := PackedVector2Array()
var _full_dots := PackedVector2Array()
var _full_start_dots := PackedVector2Array()
var _full_centre := Vector2.ZERO
var _full_scale := 1.0
var _sun_visibility: Array[float] = []
var _sun_ray_frame := -1
var _sun_ray_vis: Array[bool] = []
var _map_cache_track: Track
var _map_edge_caches := {}


func _is_paused() -> bool:
	return is_inside_tree() and get_tree().paused


func _is_pause_menu_open() -> bool:
	return race != null and race.pause_menu != null and race.pause_menu.state != PauseMenu.CLOSED


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ui.wide_layout = true
	_ui.wide_span_slots.append(13) # full-width blue header gradient, not a menu slot override
	_ui.screen_space_slots[11] = true
	_ui.screen_space_slots[12] = true
	for slot: int in SLOT_TEX:
		_ui.tga_slots[slot] = Ui320.texture(SLOT_TEX[slot])
	var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var white := ImageTexture.create_from_image(img)
	_ui.tga_slots[5] = white
	_ui.tga_slots[6] = white
	for k in 3:                          # podium medals of the end panel
		_ui.tga_slots[0xa4 + k] = Ui320.texture(92 + k)
	for stage in range(1, 4):
		_ui.tga_slots[0xa0 + stage] = Ui320.texture(18 + stage) # original countdown glyphs
	for pair in [[0xaa, 83], [0xab, 85], [0xac, 82], [0xad, 83], [0xae, 85], [0xaf, 82], [0xb0, 84]]:
		_ui.tga_slots[pair[0]] = Ui320.texture(pair[1])
		_ui.screen_space_slots[pair[0]] = true
	for i in Scenery.sun_positions.size():
		_sun_visibility.append(0.0)
		_ui.screen_space_slots[SUN_SLOT + i] = true
		_ui.tga_slots[SUN_SLOT + i] = Ui320.texture(86)
		var first_flare := FLARE_SLOT + i * 8
		_ui.tga_slots[first_flare] = Ui320.texture(28)
		for j in range(1, 8):
			_ui.tga_slots[first_flare + j] = Ui320.texture(109)
		for j in 8: _ui.screen_space_slots[first_flare + j] = true
	add_child(_ui)
	_seg_col.resize(6)
	pod.crashed.connect(func(): _fade = 1.0; _rate = 0.0)


func _process(dt: float) -> void:
	if pod == null:
		return
	var paused := _is_paused()
	var step := 0.0 if paused else dt
	if not paused and not _is_pause_menu_open() and Input.is_action_just_pressed("hud_mode"):
		# swrObjJdge_OnCycleHudButton 0x462cf0: step to the next display mode.
		hud_mode = (hud_mode + 1) % 6
	if not paused:
		_odd = not _odd
		_spec_arrow_alpha += _spec_arrow_dir * 838.2 * step
		if _spec_arrow_alpha >= 254.0 or _spec_arrow_alpha <= 0.0:
			_spec_arrow_alpha = clampf(_spec_arrow_alpha, 0.0, 254.0)
			_spec_arrow_dir = -_spec_arrow_dir
	_mma = clampf(_mma + (2.0 if hud_mode in [MAP_FAR, MAP_NEAR, MAP_FULL] else -2.0) * step, 0.0, 1.0)
	_sun_and_lensflare(step)
	# UpdatePlayerHUD 0x462b20: once the own pod is through, the end panel replaces frame,
	# texts, dial and engine display; the minimap and its modes carry on.
	var done := race.player.order > 0
	if done:
		_map_back()
		_end_stats()
	else:
		_frame()
		_texts_top()
		_speed_dial(step)
	_minimap()
	if hud_mode == GAP_ARROWS:
		_gap_bar()
	elif hud_mode == PROGRESS_RING:
		_ring()
	if not done:
		_update_engine(step)
		_draw_engine()
	if not _draw_countdown() and race.banner != "":
		_ui.text(160, 100, "~f6~c~s" + race.banner, Color.WHITE)
	_draw_elim_feed()
	_draw_spectator_bar()
	_draw_online_ping()


func _draw_elim_feed() -> void:
	if not GameState.hardcore or race == null or race.elim_feed.is_empty():
		return
	var feed_x := 30.0 if hud_mode == PROGRESS_RING else 16.0
	for i in race.elim_feed.size():
		var ev: Dictionary = race.elim_feed[i]
		var a := clampf(float(ev.get("t", 0.0)) / 0.8, 0.0, 1.0)
		var killer := String(ev.get("killer", ""))
		var victim := String(ev.get("victim", ""))
		var cause := String(ev.get("cause", "crash"))
		var line := ""
		var col := Color(1.0, 0.36, 0.32, a)
		match cause:
			"flame":
				line = Ui320.own("%s FLAME KO: %s", "%s FLAMMEN-KO: %s") % [killer, victim]
				col = Color(1.0, 0.55, 0.18, a)
			"takedown":
				line = Ui320.own("%s TAKEDOWN: %s", "%s TAKEDOWN: %s") % [killer, victim]
				col = Color(1.0, 0.86, 0.30, a)
			"engine":
				line = Ui320.own("%s ENGINE BLOWN", "%s MOTOR EXPLODIERT") % victim
				col = Color(1.0, 0.45, 0.25, a)
			_:
				line = Ui320.own("%s CRASHED", "%s ABGESTÜRZT") % victim
		_ui.text(feed_x, 62.0 + float(i) * 10.0, "~f4~s" + line, col)


func _draw_spectator_bar() -> void:
	if race == null or not race.is_spectating():
		return
	var e := race.watched_entry()
	var cx := _ui.anchor_x(160.0)
	var y := 215.0
	_ui.text(160, 194, "~f4~c~s" + Ui320.own("SPECTATING", "ZUSCHAUER"), Color8(120, 240, 255))
	_ui.text(160, 203, "~f4~c~s" + Race._entry_short_name(e), Color8(0, 255, 0))
	var line_col := Color8(163, 190, 17, 210)
	_ui.sprite(0xb0, cx - 56.0, y - 3.5, 112.0 / 3.0, 0.55, line_col)
	if race.alive_spectate_targets().size() > 1:
		var arrow_col := Color8(163, 190, 17, 245)
		var tip_col := Color(Color8(50, 255, 255), _spec_arrow_alpha / 255.0)
		var sc := 0.55
		_ui.sprite(0xae, cx - 72.0, y - 9.0, sc, sc, arrow_col, Ui320.MIRROR_X)
		_ui.sprite(0xad, cx - 69.0, y - 5.0, sc, sc, tip_col, Ui320.MIRROR_X)
		_ui.sprite(0xab, cx + 56.0, y - 9.0, sc, sc, arrow_col)
		_ui.sprite(0xaa, cx + 59.0, y - 5.0, sc, sc, tip_col)
		if race.spectate_flash_dir < 0 or Input.is_action_pressed("ui_left"):
			_ui.sprite(0xaf, cx - 76.0, y - 11.5, sc, sc, arrow_col, Ui320.MIRROR_X)
		if race.spectate_flash_dir > 0 or Input.is_action_pressed("ui_right"):
			_ui.sprite(0xac, cx + 37.5, y - 11.5, sc, sc, arrow_col)


func _draw_online_ping() -> void:
	if not GameState.online or not OnlineSession.in_room():
		return
	var label := ""
	var ms := -1
	if OnlineSession.role == "host":
		ms = OnlineSession.max_guest_ping_ms()
		label = "HOST" if ms < 0 else "HOST %d MS" % ms
	else:
		ms = OnlineSession.my_ping_ms()
		label = "PING --" if ms < 0 else "PING %d MS" % ms
	var col := Color8(130, 165, 175) if ms < 0 else (
		Color8(80, 255, 100) if ms < 60 else (
		Color8(255, 230, 60) if ms < 130 else Color8(255, 90, 70)))
	_ui.text(308, 10, "~f4~r~s" + label, col)


## UpdateCountdownLights 0x462da0: original three glyph sprites, scaled and faded
## down over their respective one-second windows. The source flickers each colour channel.
func _draw_countdown() -> bool:
	if race._intro > 0.0 or race._countdown <= 0.0 or race._countdown >= 3.0:
		return false
	var stage := clampi(ceili(race._countdown), 1, 3)
	var fraction := clampf(race._countdown - float(stage - 1), 0.0, 1.0)
	var colour := Color(randf(), randf(), randf(), fraction)
	_ui.sprite(0xa0 + stage, 160, 100, fraction * 2.0, fraction * 2.0, colour, Ui320.CENTRED)
	return true


## UpdateSunAndLensFlareSprites 0x42c1a0: project the track lights to the 4:3 overlay.
## Native world positions and the eight flare offsets come from 0x464010 / 0x463ec0.
func _sun_and_lensflare(dt: float) -> void:
	if race == null or race._cam == null or Scenery.sun_positions.is_empty():
		return
	var camera: Camera3D = race._cam
	var viewport := get_viewport().get_visible_rect().size
	var k := viewport.y / Ui320.H
	var width := viewport.x / maxf(k, 0.001)
	var centre := Vector2(width * 0.5, Ui320.H * 0.5)
	var pf := Engine.get_physics_frames()
	var refresh_rays := pf != _sun_ray_frame
	if refresh_rays:
		_sun_ray_frame = pf
	for i in Scenery.sun_positions.size():
		var alpha := 1.0
		if i == 0 and Weather.sun_alpha >= 0:
			alpha = float(Weather.sun_alpha) / 255.0
		if alpha <= 0.0:
			continue
		var raw_sun: Vector3 = Scenery.sun_positions[i]
		if raw_sun.length_squared() < 1e-6:
			continue
		var sun_dir := raw_sun.normalized()
		# Place celestial suns at optical infinity relative to the camera so they stay behind
		# far horizon cliffs/canyons and stay 1:1 aligned with DirectionalLight3D shadows.
		var world_pos := camera.global_position + sun_dir * 15000.0
		var ray_end := camera.global_position + sun_dir * 8000.0
		var visible_sun := not camera.is_position_behind(world_pos)
		if visible_sun:
			if i >= _sun_ray_vis.size():
				_sun_ray_vis.resize(i + 1)
				refresh_rays = true
			if refresh_rays:
				# The track owns layers 1..30; racer bodies on layer31 must not hide the sky.
				var query := PhysicsRayQueryParameters3D.create(camera.global_position, ray_end, 0x3fffffff)
				_sun_ray_vis[i] = get_viewport().world_3d.direct_space_state.intersect_ray(query).is_empty()
			visible_sun = _sun_ray_vis[i]
		if i >= _sun_visibility.size(): _sun_visibility.append(0.0)
		_sun_visibility[i] = move_toward(_sun_visibility[i], 1.0 if visible_sun else 0.0, dt * 8.0)
		alpha *= _sun_visibility[i]
		if alpha <= 0.001: continue
		var pixel := camera.unproject_position(world_pos)
		var p := pixel / k
		if p.x < -32.0 or p.x > width + 32.0 or p.y < -32.0 or p.y > Ui320.H + 32.0:
			continue
		var sun_slot := SUN_SLOT + i
		var sun_scale: float = Scenery.sun_scales[i] * 0.5
		var sun_tint: Color = Scenery.sun_tints[i]
		sun_tint.a *= alpha
		_ui.sprite(sun_slot, p.x, p.y, sun_scale, sun_scale,
			sun_tint, Ui320.CENTRED)
		if not Controls.lensflare:
			continue
		var axis := p - centre
		var first := FLARE_SLOT + i * 8
		for j in 8:
			var pos: Vector2 = centre + axis * float(FLARE_POS[j])
			if pos.x < -48.0 or pos.x > width + 48.0 or pos.y < -48.0 or pos.y > Ui320.H + 48.0:
				continue
			var tint: Color = FLARE_TINT[j]
			var edge := clampf(1.0 - axis.length() / maxf(centre.length(), 1.0), 0.0, 1.0)
			tint.a *= alpha * edge * 0.2
			var size: float = Scenery.sun_scales[i] * FLARE_SIZE[j] * 0.5
			_ui.sprite(first + j, pos.x, pos.y, size, size, tint, Ui320.CENTRED)


## Frame sprites, LayoutHudFrameSprites 0x4603f0.
func _frame() -> void:
	var bl := 5 if hud_mode == PROGRESS_RING else (2 if hud_mode == GAP_ARROWS else 0)
	var green_dim := Color8(89, 140, 54, 64)
	# 0x460404/0x460409: the ring takes the inset-bar branch, normal HUD the blue header.
	if not (bl & 1):
		_ui.sprite(5, 0, 21, 320, 2, green_dim)
		_ui.sprite(13, 0, 23, 80, 1, TEAL)
		_ui.sprite(0, 18, 34, 1, 1, GREEN)
		var left_end := _ui.anchor_x(66.0)
		var center_x := _ui.anchor_x(160.0)
		var right_start := _ui.anchor_x(254.0)
		_ui.sprite(11, left_end, 35, maxf((center_x - 51.0) - left_end, 0.0) * 0.5, 1, GREEN)
		_ui.sprite(4, 160, 47, 1, 1, GREEN, Ui320.CENTRED)
		_ui.sprite(12, center_x + 51.0, 35, maxf(right_start - (center_x + 51.0), 0.0) * 0.5, 1, GREEN)
		_ui.sprite(1, 254, 34, 1, 1, GREEN)
	else:
		_ui.sprite(5, 23, 20, 270, 2, green_dim)
		_ui.sprite(6, 23, 220, 270, 2, green_dim)
	_ui.sprite(3, 229, 180, 1, 1, TEAL)
	_ui.sprite(2, 243, 180, 6, 1, TEAL)
	_ui.sprite(10, 267, 180, 1, 1, TEAL, Ui320.MIRROR_X)
	if bl & 4:
		_ui.sprite(7, 22, 21, 1, 99.5, GREEN)
		_ui.sprite(8, 283, 21, 1, 99.5, GREEN)
		_ui.sprite(9, 275, 160, 1, 1, GREEN)
	else:
		var v := ((1.0 - _mma) if bl & 2 else 0.0) * 90.0
		_ui.sprite(7, 275, int(164.0 - v), 1, v * 0.5, GREEN)
		_ui.sprite(9, 275, int(160.0 - v), 1, 1, GREEN)
	_map_back()


func _map_back() -> void:
	if _mma > 0.0:
		if hud_mode == MAP_FULL:
			# Native blue gradient backdrop (4x16 tex 75), scaled to 80x84 around (264, 96).
			_ui.sprite(25, 224, 54, 20.0, 5.25, Color8(0, 55, 71, int(_mma * 254.0)))
		else:
			_ui.sprite(25, 232, 60, 15.625, 3.90625, Color8(0, 55, 71, int(_mma * 254.0)))


static func _time(t: float) -> String:
	return "~f3~c~s" + _clock(t)


## swrText_CreateTimeEntry 0x450670: hundredths rounded, seconds and minutes carried.
static func _clock(t: float) -> String:
	var whole := int(t)
	var h := int((t - whole + 0.005) * 100.0)
	if h >= 100:
		h -= 100
		whole += 1
	var m := whole / 60
	var s := whole % 60
	return "%02d.%02d" % [s, h] if m == 0 else "%d:%02d.%02d" % [m, s, h]


## InRaceEndStatistics 0x462320: lap times and total bottom left, flickering where they hold the
## judge's best lap or 3-lap record; then the place banner slides through, with a medal on the podium.
func _end_stats() -> void:
	var e: Race.Entry = race.player
	var total := e.total()
	var x := 91.0 if total < 60.0 else 105.0 if total < 600.0 else 115.0 if total < 6000.0 \
			else 125.0 if total < 60000.0 else 135.0
	var y := 215.0 - race.laps * 14.0
	var yellow := Color8(255, 255, 0, 255)
	for i in e.times.size():
		var t: float = e.times[i]
		_ui.text(25, y + 1.0, "~f4" + Ui320.t(211), yellow)
		_ui.text(45, y, "~s%d" % (i + 1), yellow)
		var r := 223.25 if _is_paused() else (randf() * 127.0 + 128.0)
		_ui.text(x, y - 3.0, "~f1~r~s" + _clock(t),
				Color8(255, 128, 0) if race.record_lap < t else Color8(int(r), int(r - 20.0), 0))
		y += 14.0
	var c := Color8(50, 255, 5)
	if race.record3 >= total:
		race.record3 = total
		c = Color8(43, 223, 0) if _is_paused() else Color8(int(randf() * 26.0 + 24.0), int(randf() * 127.0 + 128.0), 0)
	_ui.text(25, y + 1.0, "~f4" + Ui320.t(534), Color8(240, 255, 0))
	_ui.text(x, y - 3.0, "~f1~r~s" + _clock(total), c)
	var t := race.end_t
	if race.entries.size() < 2 or t > 8.0:
		return
	var bx := 160.0
	if t < 0.5:
		bx -= (0.5 - t) * 380.0
	elif t > 7.5:
		bx += (t - 7.5) * 380.0
	var place := race.place()
	var ty := 55.0
	if place < 4:
		bx -= 20.0
		ty += 20.0
		_ui.sprite(0xa3 + place, 320.0 - bx, 55.0, 1, 1, Color.WHITE)
	c = Color8(223, 223, 223, 254) if _is_paused() else Color8(int(randf() * 127.0 + 128.0), int(randf() * 127.0 + 128.0), int(randf() * 127.0 + 128.0), 254)
	_ui.text(bx, ty, "~f2~r~s%d" % place, c)
	_ui.text(bx + 1.0, ty, Ui320.t(426 + mini(place, 4)), c)


## Speed, time panel (lap popup or total), lap and place, 0x460950.
func _texts_top() -> void:
	_ui.text(254, 190, "~f2~c~s%d" % roundi(maxf(pod.speed_kmh(), 0.0)), Color8(0, 195, 254, 254))
	var e: Race.Entry = race.watched_entry()
	var ring := hud_mode == PROGRESS_RING
	var x := 240.0 if ring else 160.0
	var y := 30.0 if ring else 23.0
	var fade := 1.0 - 0.25 * e.lap_time
	if e.lap > 0 and fade > 0.0 and fade < 1.0 and not e.times.is_empty():
		var last: float = e.times[-1]
		var r := 223.25 if _is_paused() else (randf() * 127.0 + 128.0)
		var c := Color8(int(r), int(r * 0.5), 64, mini(int(fade * 255.0) * 8, 255))
		_ui.text(x, y, _time(last), c)
		_ui.text(x, y + 17.0, Ui320.t(420), c)
		if last <= race.record_lap and int(fade * 16.0) & 1:     # the judge's best lap
			_ui.text(x, y + 25.0, Ui320.t(538), Color8(200, 255, 0, c.a8))
			if _record_lap != e.lap:
				_record_lap = e.lap
				Sfx.voice(6, 0, 0x27)                 # 0x460c83
		var f := (fade - 0.5) * 2.0
		if e.lap == race.laps - 1 and f > 0.0:
			var final_col := Color8(191, 191, 191, mini(int(f * 255.0) * 4, 255)) if _is_paused() \
					else Color8(randi() % 256, randi() % 256, randi() % 256, mini(int(f * 255.0) * 4, 255))
			_ui.text(160, 70, Ui320.t(526), final_col)
	else:
		_ui.text(x, y, _time(e.total() + e.lap_time), WHITE_190)
		_ui.text(x, y + 17.0, Ui320.t(422), WHITE_190)
	var lx := 62.0 if ring else 42.0
	_ui.text(lx, y, "~f3~c~s%d/%d" % [mini(e.lap + 1, race.laps), race.laps], WHITE_190)
	_ui.text(lx, y + 17.0, Ui320.t(424), WHITE_190)
	if not ring and race.entries.size() > 1:
		_ui.text(278, y, "~f3~c~s%d/%d" % [race.entry_place(e), race.alive_count()], WHITE_190)
		_ui.text(278, y + 17.0, Ui320.t(426), WHITE_190)


## Speed dial 0x45fe70 with the boost colours of 0x46bc50.
func _speed_dial(dt: float) -> void:
	var paused := _is_paused()
	var max_speed: float = pod.stats.max_speed
	var can_charge := pod.speed_value > max_speed * 0.75 and not (pod.exploding or pod.invincible
			or pod.respawn_pending)
	if not paused:
		_dial = clampf(_dial + (4.0 if can_charge else -4.0) * dt, 0.0, 1.0)
	var a := _dial * (0.775 if paused else (1.0 - 0.3 * randf()))
	var c18 := Color(0, 1, 0)
	var c20: Color
	var fill := 1.0
	if pod.boosting:
		c18 = Color(1, 0, 0)
		c20 = Color8(0, 255, 0, 230)
		_ui.wipe(16, 259, 170, 1.0 - pod.heat * 0.01, Color.WHITE)
	elif pod.boost_state == 0:
		c20 = Color8(255, 255, 255, 100)
		fill = minf(pod.speed_value / (0.75 * max_speed), 1.0)
	else:
		c20 = Color8(255, 128, 0, 200)
		fill = pod.boost_timer if pod.boost_state == 1 else 1.0
		if pod.boost_state == 2:
			c18 = Color(1, 1, 0)
	_ui.sprite(17, 225, 164, 1, 1, GREEN)
	c18.a = a
	_ui.sprite(18, 249, 157, 1, 1, c18)
	if not _is_paused() and race != null and race._planet == 0 and race._number == 0 \
			and c18.r > 0.5 and c18.g > 0.5 and c18.b < 0.5 and _odd:
		_ui.text(244, 162, "~f4~c" + Ui320.t(380), Color(1, 1, randf(), a))   # 0x460174..0x460231
	_ui.wipe(15, 259, 170, fill, c20)


## Minimap 0x4634a0: the track around the camera, turned with it, as dots.
func _minimap() -> void:
	if hud_mode == MAP_FULL:
		if _mma > 0.0: _full_minimap()
		return
	if hud_mode == MAP_FAR:
		_map_range = 1500.0
		_map_step = 1.0 / 5.0
	elif hud_mode == MAP_NEAR:
		_map_range = 500.0
		_map_step = 1.0 / 8.0
	if _mma <= 0.0:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var track := race.track
	var view := _ground(track, cam.global_position)
	var f := track.global_basis.inverse() * -cam.global_basis.z
	var dir := Vector2(f.x, -f.z).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2(0, 1)
	var rg := _map_range
	var paused := _is_paused()
	var r1 := 0.78 if paused else (randf() * 0.5 + 0.5)
	var r2 := 0.83 if paused else (randf() * 0.5 + 0.5)
	# swrSpline_CollectNearbyPoints 0x480170: every link sampled, at most 170 points.
	var c0 := Color(0, 1, 0, _mma * r1)
	var count := 0
	for edge: Dictionary in _get_map_edges(track):
		var d0: Vector2 = edge.a - view
		var d1: Vector2 = edge.b - view
		if (d0.x > rg and d1.x > rg) or (d0.x < -rg and d1.x < -rg) \
				or (d0.y > rg and d1.y > rg) or (d0.y < -rg and d1.y < -rg):
			continue
		var pts: PackedVector2Array = edge.pts
		for pt in pts:
			var d := pt - view
			if absf(d.x) < rg and absf(d.y) < rg:
				_map_dot(d, dir, ".", c0, false)
				count += 1
				if count >= 170:
					break
		if count >= 170:
			break
	var start := track.frame_at(0.0)
	for m in 4:
		var p := start.origin / Pod.UNIT + start.basis.x.normalized() * ((m - 1.5) * rg * 0.05)
		_map_dot(_flat(p) - view, dir, ".", Color(0, 1, 1, _mma), true)
	var rival := Color(1, 1, 0, _mma * r2) if hud_mode != MAP_NEAR else Color(0, 0, 1, _mma)
	var glyph := "." if hud_mode != MAP_NEAR else "X"
	for e in race.entries:
		if e.pod != pod and not e.pod.dead:
			_map_dot(_ground(track, e.pod.global_position) - view, dir, glyph, rival, true)
	_map_dot(_ground(track, pod.global_position) - view, dir, "X",
			Color(100.0 / 255.0, 1, 100.0 / 255.0, _mma * r2), true)


## Cached 2D bezier edge samples for _minimap() keyed by (track, _map_step).
func _get_map_edges(track: Track) -> Array:
	if _map_cache_track != track:
		_map_cache_track = track
		_map_edge_caches.clear()
	if not _map_edge_caches.has(_map_step):
		var edges: Array = []
		for n in track.node_count:
			var a := _flat(track.node_pos[n])
			for i in track.next_count(n):
				var b := track.next_of(n, i)
				var pts := PackedVector2Array()
				var t := 0.0
				while t < 1.0:
					pts.append(_flat(track.node_pos[n].bezier_interpolate(track.node_h2[n],
							track.node_h1[b], track.node_pos[b], t)))
					t += _map_step
				edges.append({a = a, b = _flat(track.node_pos[b]), pts = pts})
		_map_edge_caches[_map_step] = edges
	return _map_edge_caches[_map_step] as Array


## User-requested sixth HUD mode: entire spline graph, including every alternate link,
## north-up and fitted without distortion, rendered in the native dot-radar style.
func _full_map_pt(world_flat: Vector2) -> Vector2:
	var rel := world_flat - _full_centre
	return Vector2(rel.x, -rel.y) * _full_scale + Vector2(264.0, 96.0)


func _build_full_minimap(track: Track) -> void:
	_full_paths.clear()
	_full_dots.clear()
	_full_start_dots.clear()
	var edges: Array = []
	for n in track.node_count:
		for i in track.next_count(n):
			var b := track.next_of(n, i)
			var pts := PackedVector2Array()
			pts.resize(25)
			for step in 25:
				var p := _flat(track.node_pos[n].bezier_interpolate(track.node_h2[n], track.node_h1[b],
						track.node_pos[b], float(step) / 24.0))
				pts[step] = p
				_full_paths.append(p)
			edges.append(pts)
	if _full_paths.is_empty():
		return
	_full_bounds = Rect2(_full_paths[0], Vector2.ZERO)
	for p in _full_paths:
		_full_bounds = _full_bounds.expand(p)
	_full_centre = _full_bounds.get_center()
	_full_scale = 70.0 / maxf(maxf(_full_bounds.size.x, _full_bounds.size.y), 1.0)
	const DOT_STEP := 2.0
	const MIN_DIST_SQ := 1.25 * 1.25
	for pts: PackedVector2Array in edges:
		var prev := _full_map_pt(pts[0])
		var carry := DOT_STEP
		for step in range(1, pts.size()):
			var cur := _full_map_pt(pts[step])
			var seg := cur - prev
			var seg_len := seg.length()
			if seg_len <= 0.0001:
				continue
			var dir := seg / seg_len
			var pos := 0.0
			while carry + (seg_len - pos) >= DOT_STEP:
				var advance := DOT_STEP - carry
				pos += advance
				var cand := prev + dir * pos
				carry = 0.0
				var dup := false
				for existing in _full_dots:
					if existing.distance_squared_to(cand) < MIN_DIST_SQ:
						dup = true
						break
				if not dup:
					_full_dots.append(cand)
			carry += seg_len - pos
			prev = cur
	var s0: Vector2
	var s1: Vector2
	if track.node_count > 0:
		var sc := SplineCursor.new(track)
		var m0 := sc.matrix()
		s0 = _full_map_pt(_flat(m0.origin))
		s1 = _full_map_pt(_flat(m0.origin + m0.basis.x.normalized() * 100.0))
	else:
		var start_f := track.frame_at(0.0)
		s0 = _full_map_pt(_flat(start_f.origin / Pod.UNIT))
		s1 = _full_map_pt(_flat(start_f.origin / Pod.UNIT + start_f.basis.x.normalized() * 100.0))
	var across := (s1 - s0).normalized()
	if across == Vector2.ZERO:
		across = Vector2(1, 0)
	for m in 4:
		_full_start_dots.append(s0 + across * ((m - 1.5) * 1.9))


func _full_minimap() -> void:
	if _full_dots.is_empty():
		_build_full_minimap(race.track)
		if _full_dots.is_empty():
			return
	var paused := _is_paused()
	var r1 := 0.78 if paused else (randf() * 0.5 + 0.5)
	var r2 := 0.83 if paused else (randf() * 0.5 + 0.5)
	_ui.map_dots(_full_dots, Color(0, 1, 0, _mma * r1), 1.2, 264.0)
	_ui.map_dots(_full_start_dots, Color(0, 1, 1, _mma), 1.35, 264.0)
	# Draw DNF/dead rivals first, live rivals second, and local player last so active icons stay legible.
	# Font 0 glyph centres: "." is 2x2 at (+0, +5) -> centre (+1, +6); "X" is 7x7 at (0, 0) -> centre (+3.5, +3.5).
	for e in race.entries:
		if e.pod == pod or not (e.pod.out or e.pod.dead):
			continue
		var p := _full_map_pt(_ground(race.track, e.pod.global_position))
		_ui.dot(p.x - 1.0, p.y - 6.0, ".", Color(0.85, 0.25, 0.25, _mma * 0.75))
	for e in race.entries:
		if e.pod == pod or e.pod.out or e.pod.dead:
			continue
		var p := _full_map_pt(_ground(race.track, e.pod.global_position))
		_ui.dot(p.x - 1.0, p.y - 6.0, ".", Color(1, 1, 0, _mma * r2))
	var me := _full_map_pt(_ground(race.track, pod.global_position))
	_ui.dot(me.x - 3.5, me.y - 3.5, "X", Color(100.0 / 255.0, 1, 100.0 / 255.0, _mma * r2))


## Racer i's icon in slot 0x2b+i (loader 0x464b31: pilot data +0x2c); false for racers the
## original skips (score flag 1 off or 2 on, no pilot).
func _icon(i: int, e: Race.Entry) -> bool:
	if e.order > 0 or e.pod.out or e.pilot < 0 or e.pilot >= GameState.pods.size():
		return false
	if not _ui.tga_slots.has(0x2b + i):
		var tex := Ui320.texture(int(GameState.pods[e.pilot].get("icon", -1)))
		if tex == null:
			return false
		_ui.tga_slots[0x2b + i] = tex
	return true


## Lap share 0..1 as the HUD reads it (test + 0xe0).
func _lap_share(e: Race.Entry) -> float:
	return e.pod.lap_comp if e.pod.cursor != null else e.last_offset / race.track.length


## Mode 0, 0x45f292 (only with rivals): every icon on the frame's vertical bar, 1 px per 45
## units of track behind the player (ahead = up), inside 74..164, the place beside it.
func _gap_bar() -> void:
	var length := race.track.length / Pod.UNIT
	if race.entries.size() <= 1 or length <= 0.0:
		return
	var st := race.standings()
	var watched := race.watched_entry()
	var mine := _lap_share(watched)
	for i in race.entries.size():
		var e: Race.Entry = race.entries[i]
		if not _icon(i, e):
			continue
		var d := mine - _lap_share(e)
		if d > 0.5:
			d -= 1.0
		if d < -0.5:
			d += 1.0
		var y := d * length / 45.0 + 119.0
		if y > 164.0 or y < 74.0:
			continue
		var me := e == watched
		if me:
			_ui.sprite(0x2b + i, 274, int(y - 1.0), 0.75, 0.75, Color8(255, 255, 255, 220))
		else:
			_ui.sprite(0x2b + i, 276, int(y), 0.5, 0.5, Color8(255, 255, 255, 128))
		_ui.text(284, int(y), "~f4~s%d" % (st.find(e) + 1), Color(1, 1, 0) if me else Color.WHITE)


## Mode 1, 0x45f4c9: every icon round the screen, 920 px per lap clockwise from the top left
## (top 20..280 at 15, right 15..215 at 280, back along 215 and up at 20), with rivals the place.
func _ring() -> void:
	var st := race.standings()
	for i in race.entries.size():
		var e: Race.Entry = race.entries[i]
		if not _icon(i, e):
			continue
		var p := _lap_share(e) * 920.0
		var x := 20.0
		var y := 935.0 - p
		if p >= 0.0 and p <= 260.0:
			x = p + 20.0
			y = 15.0
		elif p > 260.0 and p <= 460.0:
			x = 280.0
			y = p - 245.0
		elif p > 460.0 and p <= 720.0:
			x = 740.0 - p
			y = 215.0
		_ui.sprite(0x2b + i, int(x), int(y), 1, 1, Color.WHITE)
		if race.entries.size() > 1:
			if e == race.watched_entry():
				_ui.text(int(x - 1.0), int(y - 3.0), "~f3~o%d" % (st.find(e) + 1), Color(1, 1, 0))
			else:
				_ui.text(int(x), int(y), "~f4~o%d" % (st.find(e) + 1), Color.WHITE)


## Godot track-local position in original units -> the original's ground plane (x, -z).
static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, -p.z)


## World position -> ground plane in original units, like the graph (the world is scaled by Pod.UNIT).
static func _ground(track: Node3D, p: Vector3) -> Vector2:
	return _flat(track.to_local(p) / Pod.UNIT)


func _map_dot(d: Vector2, dir: Vector2, glyph: String, colour: Color, clip: bool) -> void:
	var px := d.x * 25.0 / _map_range
	var py := d.y * 25.0 / _map_range
	if clip and (absf(px) > 25.0 or absf(py) > 25.0):
		return
	var sx := -py * dir.x + px * dir.y
	var sy := px * dir.x + py * dir.y
	# Align font 0 "X" (7x7 at 0,0 -> centre +3.5,+3.5) with "." (2x2 at 0,+5 -> centre +1,+6).
	var ox := -2.5 if glyph == "X" else 0.0
	var oy := 2.5 if glyph == "X" else 0.0
	_ui.dot(sx + 264.0 + ox, 82.0 - sy + oy, glyph, colour)


func _needs_attention() -> bool:
	if race != null and race.is_spectating() and not pod.dead:
		return true
	if pod.invincible or pod.exploding or pod.vibration > 0.0 or pod.heat < 50.0 or pod.repair_held:
		return true
	for i in 6:
		if pod.health[i] > 0.6 or pod.status[i] & 0x1c:
			return true
	return false


static func _rgba(r: float, g: float, b: float, a: float) -> Color:
	return Color(clampf(r, 0, 255) / 255.0, clampf(g, 0, 255) / 255.0, clampf(b, 0, 255) / 255.0,
			clampf(a, 0, 255) / 255.0)


func _update_engine(dt: float) -> void:
	var paused := _is_paused()
	if paused:
		dt = 0.0
	# Shown while anything is wrong, held 5 s after that, then faded out in 1/4 s.
	if pod.dead:
		_rate = -1.0
	elif _needs_attention():
		_rate = 4.0
		_hold = 5.0
	_blink -= 1.5 * dt
	if _blink <= 0.0:
		_blink += 1.0
	_fade += _rate * dt
	if _fade > 1.0:
		_fade = 1.0
		_rate = 0.0
	if _fade > 0.0:
		_hold -= dt
		if _hold <= 0.0:
			_rate = -4.0
	_texts.clear()
	if _fade <= 0.0:
		_fade = 0.0
		_rate = 0.0
		return
	if not paused:
		_phase = not _phase
	var v := _blink
	_out_col[0] = _rgba(0, 255, 255, randf() * 64.0 + 64.0)
	_out_col[1] = _rgba(0, 255, 255, randf() * 64.0 + 64.0)

	if pod.invincible:
		for i in 6:
			_seg_col[i] = _rgba(100, 100, randf() * 127.0 + 128.0, 255) if _phase else _rgba(200, 200, 200, 255)
		return
	if pod.dead or pod.exploding or pod.respawn_pending:
		for i in 6:
			var g := randf() * 200.0
			_seg_col[i] = _rgba(255, g, minf(randf() * 128.0, g), 255)
		return

	var repair_l := false
	var repair_r := false
	var extinguishing := false
	var destroyed := false
	var burning := false
	for i in 6:
		var s := pod.status[i]
		if s & 4:
			if i < 3: repair_l = true
			else: repair_r = true
		extinguishing = extinguishing or s & 0x10 != 0
		destroyed = destroyed or pod.health[i] >= 1.0
		burning = burning or s & 8 != 0
	if repair_l:
		_out_col[0] = _rgba(255, 255, 0, randf() * 127.0 + 128.0)
	if repair_r:
		_out_col[1] = _rgba(255, 255, 0, randf() * 127.0 + 128.0)

	for i in 6:
		var h := clampf(pod.health[i], 0.0, 1.0)
		var r := minf(510.0 * h, 255.0)
		var g := minf(510.0 * (1.0 - h), 255.0)
		var b := 0.0
		var a := 100.0
		if h > 0.8 and randf() > 0.5:
			r = 128.0
			g = 0.0
		if h >= 1.0:
			r = v * 127.0 + 128.0
			g = v * 127.0
			b = g
			a = r
		var s := pod.status[i]
		if not s & 8 and pod.vibration > 0.0 and s & 1 and _phase:
			r = 255.0; g = 255.0; b = 150.0; a = 255.0
		if s & 4 and _phase:
			r = 128.0; g = 128.0; b = 255.0; a = 200.0
		if s & 8:
			if (repair_l or repair_r) and _phase:
				r = 128.0; g = 128.0; b = 255.0; a = 200.0
			else:
				r += (255.0 - r) * v
				g += (128.0 - g) * v
				b -= b * v
				a += (200.0 - a) * v
		_seg_col[i] = _rgba(r, g, b, a)

	var y := B - 45.0
	if burning:
		_texts.append([Ui320.t(433), y + 63.0, _rgba(255, 128, 0, v * 255.0)])
	if pod.heat < 20.0:
		if not burning and pod.boosting:
			_texts.append([Ui320.t(434), y + 63.0, _rgba(255, 128, 0, v * 255.0)])
		_out_col[0] = _rgba(255, 128, 0, v * 255.0)
		_out_col[1] = _out_col[0]
	elif pod.heat < 50.0:
		var k := clampf((50.0 - pod.heat) / 30.0, 0.0, 1.0)
		var c := _rgba(k * 255.0, (1.0 - k) * 127.0 + 128.0, (1.0 - k) * 255.0, v * 255.0)
		if pod.boosting:
			_texts.append([Ui320.t(435), y + 63.0, c])
		c.a = (randf() * 127.0 + 128.0) / 255.0
		_out_col[0] = c
		_out_col[1] = c
	if destroyed:
		_texts.append([Ui320.t(432), y + 48.0, _rgba(v * 127.0 + 128.0, v * 127.0, v * 127.0, v * 127.0 + 128.0)])
		y -= 12.0
	if pod.repair_held:
		if not (repair_l or repair_r or extinguishing):
			# Nothing to repair: a dim text for 0.8 s.
			_repair_t += dt
			if _repair_t < 0.8:
				_texts.append([Ui320.t(437), y + 48.0, _rgba(64, 128, 64, randf() * 127.0 + 128.0)])
		else:
			_repair_t = 0.0
			_texts.append([Ui320.t(436), y + 48.0, _rgba(128, 128, 255, randf() * 127.0 + 128.0)])
	else:
		_repair_t = 0.0


## Segments in slots 27-32 (the right engine mirrored), outlines in 33/34.
func _draw_engine() -> void:
	# swrObjJdge_HideEngineUI 0x461150: hidden after the finish / on the results screen.
	if _fade <= 0.0:
		return
	var o := 15.0 * (1.0 - _fade)   # parts fly in from the sides while fading in
	for side in 2:
		for j in 3:
			var oo := o * 1.5 if j == 1 else o
			var x := 34.0 - oo if side == 0 else 58.0 + oo
			var y := B + 2.0 + 14.0 * j
			if j == 0:
				y -= o
			elif j == 2:
				y += o
			var c := _seg_col[side * 3 + j]
			c.a *= _fade
			_ui.sprite(27 + side * 3 + j, x, y, SPRITE_SCALE, SPRITE_SCALE, c, Ui320.MIRROR_X if side else 0)
	for side in 2:
		var c := _out_col[side]
		c.a *= _fade * _fade
		_ui.sprite(33 + side, 30.0 + 24.0 * side, B, SPRITE_SCALE, SPRITE_SCALE, c)
	for t in _texts:
		_ui.text(TEXT_X, t[1], t[0], t[2])
