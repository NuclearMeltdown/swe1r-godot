class_name Scenery
extends RefCounted
## Desert sky, sun, ground and the procedural track materials.


## swrObjJdge_SetupTrackEnvironment 0x464ed4..0x465184, per planet, by track number (the last
## row holds for higher numbers): [far plane, fog s, r, g, b]; s 0 = no fog. Fog runs linear
## from 5 / (1 - s/1000) (rdFace_ConfigureFogStartEnd 0x409380) to the far plane, and the
## clear colour is the fog colour. Last value 1: the sky is hidden (flags_1 &= ~3).
const FOG := [
	[[4500, 996, 220, 234, 229]],
	[[11000, 996, 210, 215, 225], [11000, 996, 210, 215, 225], [11000, 996, 210, 215, 225],
			[11000, 996, 173, 185, 198]],
	[[3500, 0], [3500, 996, 120, 100, 120], [11000, 0]],
	[[11000, 994, 154, 129, 129]],
	[[5000, 996, 202, 183, 195], [1200, 992, 155, 154, 167, 1], [1500, 990, 90, 54, 40, 1], [5000, 0]],
	[[8000, 990, 190, 55, 10], [2500, 996, 190, 55, 10], [4000, 996, 190, 55, 10]],
	[[11000, 0]],
	[[6000, 0], [2500, 0], [6000, 0]],
]

static var fog_far := 0.0        # camera far plane in m on a fogged original track, else 0
static var sky_hidden := false
static var planet_id := -1
static var _baroonda_blend := 0.0
static var _baroonda_number := 0
static var sun_positions: Array[Vector3] = []
static var sun_scales: Array[float] = []
static var sun_tints: Array[Color] = []
static var _lut_cache := {}


## Procedural 16x16x16 filmic split-tone color grading LUT per planet atmosphere.
static func _grade_lut(key: String, cfg: Dictionary) -> ImageTexture3D:
	if _lut_cache.has(key):
		return _lut_cache[key]
	const N := 16
	var sh_tint: Color = cfg.get("lut_shadow", Color.WHITE)
	var md_tint: Color = cfg.get("lut_mid", Color.WHITE)
	var hi_tint: Color = cfg.get("lut_high", Color.WHITE)
	var sat: float = cfg.get("lut_sat", 1.0)
	var contrast: float = cfg.get("lut_contrast", 1.0)
	var slices: Array[Image] = []
	for z in N:
		var img := Image.create(N, N, false, Image.FORMAT_RGB8)
		var bz := float(z) / float(N - 1)
		for y in N:
			var gy := float(y) / float(N - 1)
			for x in N:
				var rx := float(x) / float(N - 1)
				var c := Vector3(rx, gy, bz)
				if absf(contrast - 1.0) > 0.001:
					var smooth_s := c * c * (Vector3.ONE * 3.0 - 2.0 * c)
					c = c.lerp(smooth_s, clampf((contrast - 1.0) * 2.5, -0.5, 1.0))
				var lum := clampf(c.x * 0.2126 + c.y * 0.7152 + c.z * 0.0722, 0.0, 1.0)
				if absf(sat - 1.0) > 0.001:
					c = Vector3(lum, lum, lum).lerp(c, sat)
				var sw := pow(1.0 - lum, 2.0)
				var hw := pow(lum, 2.0)
				var mw := clampf(1.0 - sw - hw, 0.0, 1.0)
				var tint := Vector3(sh_tint.r, sh_tint.g, sh_tint.b) * sw \
						+ Vector3(md_tint.r, md_tint.g, md_tint.b) * mw \
						+ Vector3(hi_tint.r, hi_tint.g, hi_tint.b) * hw
				c *= tint
				img.set_pixel(x, y, Color(clampf(c.x, 0.0, 1.0), clampf(c.y, 0.0, 1.0), clampf(c.z, 0.0, 1.0)))
		slices.append(img)
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, N, N, N, false, slices)
	_lut_cache[key] = tex
	return tex


## Returns a luminance-normalized linear-RGB counter-tint that neutralizes the planet's highlight
## LUT color shift on self-lit neon signs and track light sources.
static func highlight_grade_inverse(planet: int, number := 0) -> Vector3:
	if planet < 0:
		return Vector3.ONE
	var prof := _planet_profile(planet, number)
	var hi: Color = prof.get("lut_high", Color.WHITE)
	var ir := 1.0 / maxf(hi.r, 0.5)
	var ig := 1.0 / maxf(hi.g, 0.5)
	var ib := 1.0 / maxf(hi.b, 0.5)
	var lin := Vector3(pow(ir, 2.2), pow(ig, 2.2), pow(ib, 2.2))
	var lum := maxf(lin.x * 0.2126 + lin.y * 0.7152 + lin.z * 0.0722, 0.001)
	return lin / lum


## Film / Wookieepedia-inspired planet color grading, lighting and atmospheric fog profiles.
static func _planet_profile(planet: int, number: int) -> Dictionary:
	var p := {
		key = "p%d_%d" % [planet, number],
		sky_top = Color(0.32, 0.50, 0.78),
		sky_horizon = Color(0.86, 0.78, 0.66),
		ground_horizon = Color(0.82, 0.70, 0.54),
		ground_bottom = Color(0.56, 0.44, 0.30),
		sky_energy = 1.0,
		ae_min = 82.0,
		ae_max = 140.0,
		ae_scale = 0.33,
		amb_floor = 0.72,
		sun_color = Color(1.0, 0.94, 0.84),
		sun_energy = 1.35,
		sun_rot = Vector3(-38.0, 35.0, 0.0),
		sun2_color = Color(1.0, 0.85, 0.66),
		sun2_energy = 0.0,
		ambient_energy = 0.88,
		exposure = 1.06,
		fog_color = Color(-1, 0, 0),
		haze_color = Color(0.75, 0.78, 0.84),
		haze_density = 0.00016,
		fog_curve = 1.35,
		aerial = 0.30,
		scatter = 0.18,
		lut_shadow = Color(1.0, 1.0, 1.0),
		lut_mid = Color(1.0, 1.0, 1.0),
		lut_high = Color(1.0, 1.0, 1.0),
		lut_sat = 1.04,
		lut_contrast = 1.03,
	}
	match planet:
		0: # Tatooine (sunlit desert sky & sand, balanced highlight headroom without blowout)
			p.key = "tatooine"
			p.sky_top = Color(0.20, 0.54, 0.94)
			p.sky_horizon = Color(0.94, 0.94, 0.90)
			p.ground_horizon = Color(0.95, 0.89, 0.76)
			p.ground_bottom = Color(0.78, 0.68, 0.52)
			p.sky_energy = 1.28
			p.sun_color = Color(1.0, 0.97, 0.89)
			p.sun_energy = 1.85
			p.sun2_color = Color(1.0, 0.93, 0.80)
			p.sun2_energy = 0.32
			p.ambient_energy = 0.96
			p.exposure = 1.02
			p.fog_color = Color(0.95, 0.91, 0.82)
			p.fog_curve = 1.65
			p.aerial = 0.22
			p.scatter = 0.26
			p.lut_shadow = Color(1.01, 0.99, 0.96)
			p.lut_mid = Color(1.02, 1.00, 0.96)
			p.lut_high = Color(1.00, 0.99, 0.97)
			p.lut_sat = 1.03
			p.lut_contrast = 1.02
		1: # Ando Prime (glacial alpine ice canyons; Centrum T05 alpine dusk)
			var centrum := number >= 3
			p.key = "ando_%d" % int(centrum)
			p.sky_top = Color(0.20, 0.38, 0.72) if centrum else Color(0.24, 0.54, 0.94)
			p.sky_horizon = Color(0.60, 0.72, 0.88) if centrum else Color(0.88, 0.94, 1.0)
			p.ground_horizon = Color(0.58, 0.68, 0.82) if centrum else Color(0.82, 0.90, 0.98)
			p.ground_bottom = Color(0.36, 0.46, 0.62) if centrum else Color(0.54, 0.64, 0.78)
			p.sky_energy = 1.0 if centrum else 1.24
			p.sun_color = Color(0.72, 0.84, 1.0) if centrum else Color(0.94, 0.98, 1.0)
			p.sun_energy = 1.12 if centrum else 1.75
			p.ambient_energy = 0.92 if centrum else 0.96
			p.exposure = 1.04
			if centrum:
				p.ae_max = 128.0
				p.amb_floor = 0.62
			p.fog_color = Color(0.46, 0.56, 0.74) if centrum else Color(0.78, 0.88, 0.98)
			p.fog_curve = 1.45
			p.aerial = 0.38
			p.scatter = 0.18
			p.lut_shadow = Color(0.90, 0.97, 1.10)
			p.lut_mid = Color(0.96, 0.99, 1.04)
			p.lut_high = Color(1.01, 1.02, 1.03)
			p.lut_sat = 1.04
			p.lut_contrast = 1.02
		2: # Aquilaris (sunlit tropical ocean world vs readable Sunken City T07)
			var sunken := number == 1
			p.key = "aquilaris_%d" % int(sunken)
			p.sky_top = Color(0.20, 0.38, 0.58) if sunken else Color(0.16, 0.58, 0.94)
			p.sky_horizon = Color(0.42, 0.46, 0.60) if sunken else Color(0.72, 0.92, 0.96)
			p.ground_horizon = Color(0.32, 0.44, 0.56) if sunken else Color(0.40, 0.80, 0.84)
			p.ground_bottom = Color(0.20, 0.32, 0.44) if sunken else Color(0.24, 0.54, 0.62)
			p.sky_energy = 1.18 if sunken else 1.26
			p.sun_color = Color(0.84, 0.92, 1.0) if sunken else Color(1.0, 0.96, 0.86)
			p.sun_energy = 1.38 if sunken else 1.80
			p.ambient_energy = 1.18 if sunken else 0.98
			p.exposure = 1.10 if sunken else 1.06
			p.fog_color = Color(0.36, 0.44, 0.58) if sunken else Color(-1, 0, 0)
			p.haze_color = Color(0.48, 0.82, 0.90)
			p.haze_density = 0.00018
			p.fog_curve = 1.32
			p.aerial = 0.42
			p.scatter = 0.18
			p.lut_shadow = Color(0.96, 1.06, 1.12) if sunken else Color(0.88, 1.00, 1.08)
			p.lut_mid = Color(0.98, 1.03, 1.04) if sunken else Color(0.96, 1.01, 1.03)
			p.lut_high = Color(1.03, 1.01, 0.97)
			p.lut_sat = 1.08
			p.lut_contrast = 1.00 if sunken else 1.02
		3: # Ord Ibanna (rust-amber gas-giant sunset & warm mauve cloud decks)
			p.key = "ord_ibanna"
			p.sky_top = Color(0.40, 0.28, 0.40)
			p.sky_horizon = Color(0.82, 0.58, 0.52)
			p.ground_horizon = Color(0.70, 0.48, 0.40)
			p.ground_bottom = Color(0.46, 0.30, 0.26)
			p.sun_color = Color(1.0, 0.82, 0.66)
			p.sun_energy = 1.32
			p.ambient_energy = 0.96
			p.exposure = 1.06
			p.ae_max = 128.0
			p.amb_floor = 0.62
			p.fog_color = Color(0.70, 0.52, 0.50)
			p.fog_curve = 1.35
			p.aerial = 0.34
			p.scatter = 0.24
			p.lut_shadow = Color(1.02, 0.92, 0.98)
			p.lut_mid = Color(1.04, 0.96, 0.92)
			p.lut_high = Color(1.06, 0.98, 0.90)
			p.lut_sat = 1.06
			p.lut_contrast = 1.02
		4: # Baroonda (tracks 0..2 start in emerald rainforest jungle and dynamically transition near volcano lava)
			var init_volcano := 1.0 if number >= 3 else 0.0
			return _baroonda_blended_profile(number, init_volcano)
		5: # Mon Gazza (dusty burnt-orange spice canyon & industrial mines)
			var mine := number == 1
			p.key = "mon_gazza"
			p.sky_top = Color(0.46, 0.22, 0.12)
			p.sky_horizon = Color(0.86, 0.44, 0.20)
			p.ground_horizon = Color(0.72, 0.36, 0.18)
			p.ground_bottom = Color(0.46, 0.22, 0.12)
			p.sun_color = Color(1.0, 0.76, 0.50)
			p.sun_energy = 1.12 if mine else 1.34
			p.sun_rot = Vector3(-36.0, 28.0, 0.0)
			p.ambient_energy = 0.96
			p.exposure = 1.08
			p.fog_color = Color(0.78, 0.34, 0.14)
			p.fog_curve = 1.35
			p.aerial = 0.26
			p.scatter = 0.20
			p.lut_shadow = Color(1.05, 0.93, 0.86)
			p.lut_mid = Color(1.06, 0.96, 0.87)
			p.lut_high = Color(1.06, 0.98, 0.89)
			p.lut_sat = 1.06
			p.lut_contrast = 1.02
		6: # Oovo IV (stark cold asteroid prison, controlled dark shadows)
			p.key = "oovo_iv"
			p.sky_top = Color(0.14, 0.20, 0.34)
			p.sky_horizon = Color(0.38, 0.46, 0.60)
			p.ground_horizon = Color(0.32, 0.36, 0.46)
			p.ground_bottom = Color(0.18, 0.22, 0.30)
			p.sky_energy = 0.92
			p.sun_color = Color(0.88, 0.94, 1.0)
			p.sun_energy = 1.12
			p.ambient_energy = 0.72
			p.exposure = 0.96
			p.ae_min = 84.0
			p.ae_max = 118.0
			p.ae_scale = 0.30
			p.amb_floor = 0.50
			p.haze_color = Color(0.24, 0.32, 0.44)
			p.haze_density = 0.00018
			p.aerial = 0.24
			p.scatter = 0.14
			p.lut_shadow = Color(0.92, 0.97, 1.08)
			p.lut_mid = Color(0.97, 0.99, 1.03)
			p.lut_high = Color(1.00, 1.02, 1.04)
			p.lut_sat = 1.04
			p.lut_contrast = 1.02
		7: # Malastare (emerald-indigo methane twilight forests & stadium floodlights)
			p.key = "malastare"
			p.sky_top = Color(0.12, 0.24, 0.36)
			p.sky_horizon = Color(0.30, 0.48, 0.50)
			p.ground_horizon = Color(0.24, 0.38, 0.38)
			p.ground_bottom = Color(0.14, 0.24, 0.26)
			p.sky_energy = 0.82
			p.sun_color = Color(0.84, 0.98, 0.90)
			p.sun_energy = 0.88
			p.sun_rot = Vector3(-34.0, -32.0, 0.0)
			p.ambient_energy = 0.54
			p.exposure = 0.90
			p.ae_min = 84.0
			p.ae_max = 110.0
			p.ae_scale = 0.29
			p.amb_floor = 0.44
			p.haze_color = Color(0.20, 0.36, 0.38)
			p.haze_density = 0.00022
			p.aerial = 0.32
			p.scatter = 0.16
			p.lut_shadow = Color(0.92, 1.00, 1.07)
			p.lut_mid = Color(0.97, 1.02, 1.00)
			p.lut_high = Color(1.02, 1.03, 0.96)
			p.lut_sat = 1.07
			p.lut_contrast = 1.02
	return p


static func _baroonda_blended_profile(number: int, blend: float) -> Dictionary:
	var j := {
		sky_top = Color(0.24, 0.48, 0.38),
		sky_horizon = Color(0.80, 0.84, 0.68),
		ground_horizon = Color(0.56, 0.62, 0.40),
		ground_bottom = Color(0.34, 0.40, 0.24),
		sun_color = Color(0.96, 1.0, 0.82),
		sun_energy = 1.12 if number == 1 else 1.72,
		ambient_energy = 0.95 if number == 1 else 0.96,
		fog_color = Color(0.56, 0.66, 0.58) if number == 1 else Color(0.76, 0.82, 0.68),
		haze_color = Color(0.64, 0.72, 0.58),
		lut_shadow = Color(0.93, 1.02, 0.95),
		lut_mid = Color(1.00, 1.02, 0.95),
		lut_high = Color(1.04, 1.01, 0.91),
	}
	var v := {
		sky_top = Color(0.36, 0.20, 0.16),
		sky_horizon = Color(0.78, 0.42, 0.24),
		ground_horizon = Color(0.60, 0.32, 0.18),
		ground_bottom = Color(0.38, 0.20, 0.14),
		sun_color = Color(1.0, 0.68, 0.42),
		sun_energy = 1.30,
		ambient_energy = 0.94,
		fog_color = Color(0.46, 0.24, 0.14),
		haze_color = Color(0.48, 0.24, 0.16),
		lut_shadow = Color(1.05, 0.92, 0.86),
		lut_mid = Color(1.06, 0.96, 0.87),
		lut_high = Color(1.08, 0.96, 0.84),
	}
	var t := clampf(blend, 0.0, 1.0)
	var step_idx := clampi(int(round(t * 4.0)), 0, 4)
	var st := float(step_idx) * 0.25
	return {
		key = "baroonda_mix_%d" % step_idx,
		sky_top = (j.sky_top as Color).lerp(v.sky_top, t),
		sky_horizon = (j.sky_horizon as Color).lerp(v.sky_horizon, t),
		ground_horizon = (j.ground_horizon as Color).lerp(v.ground_horizon, t),
		ground_bottom = (j.ground_bottom as Color).lerp(v.ground_bottom, t),
		sky_energy = 1.0 if number == 1 else lerpf(1.22, 1.0, t),
		sun_color = (j.sun_color as Color).lerp(v.sun_color, t),
		sun_energy = lerpf(float(j.sun_energy), float(v.sun_energy), t),
		sun_rot = Vector3(-38.0, 35.0, 0.0),
		sun2_color = Color(1.0, 0.85, 0.66),
		sun2_energy = 0.0,
		ambient_energy = lerpf(float(j.ambient_energy), float(v.ambient_energy), t),
		exposure = 1.06 if number == 1 else lerpf(1.07, 1.04, t),
		fog_color = (j.fog_color as Color).lerp(v.fog_color, t),
		haze_color = (j.haze_color as Color).lerp(v.haze_color, t),
		haze_density = 0.00024,
		fog_curve = 1.28,
		aerial = 0.28,
		scatter = 0.22,
		lut_shadow = (j.lut_shadow as Color).lerp(v.lut_shadow, st),
		lut_mid = (j.lut_mid as Color).lerp(v.lut_mid, st),
		lut_high = (j.lut_high as Color).lerp(v.lut_high, st),
		lut_sat = 1.07,
		lut_contrast = 1.03,
	}


## Smoothly shifts Baroonda's sky, fog, sun, ambient & color LUT between tropical jungle (0.0) and
## fiery volcano caldera (1.0) based on the viewer's proximity to lava.
static func update_baroonda_atmosphere(root: Node, target_blend: float, dt: float, instant := false) -> float:
	if root == null or planet_id != 4:
		return 0.0
	var tb := clampf(target_blend, 0.0, 1.0)
	_baroonda_blend = tb if instant else lerpf(_baroonda_blend, tb, minf(1.0, maxf(dt, 0.0) * 1.4))
	var prof := _baroonda_blended_profile(_baroonda_number, _baroonda_blend)
	var we := root.get_node_or_null("SceneryEnv") as WorldEnvironment
	if we == null:
		we = root.find_child("SceneryEnv", true, false) as WorldEnvironment
	if we and we.environment:
		var env := we.environment
		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sm := env.sky.sky_material as ProceduralSkyMaterial
			sm.sky_top_color = prof.sky_top
			sm.sky_horizon_color = prof.sky_horizon
			sm.ground_horizon_color = prof.ground_horizon
			sm.ground_bottom_color = prof.ground_bottom
		var amb_base: Color = (prof.sky_horizon as Color).lerp(prof.sky_top as Color, 0.25)
		var amb_lum := maxf(amb_base.get_luminance(), 0.01)
		var amb_fill := amb_base * (0.78 / amb_lum) if amb_lum < 0.78 else amb_base
		env.ambient_light_color = Color(clampf(amb_fill.r, 0.0, 1.0), clampf(amb_fill.g, 0.0, 1.0), clampf(amb_fill.b, 0.0, 1.0))
		env.ambient_light_energy = prof.ambient_energy
		env.fog_light_color = prof.fog_color if fog_far > 0.0 else prof.haze_color
		if fog_far > 0.0:
			env.background_color = prof.fog_color
		env.adjustment_color_correction = _grade_lut(String(prof.key), prof)
	var sun := root.get_node_or_null("ScenerySun") as DirectionalLight3D
	if sun:
		sun.light_color = prof.sun_color
		sun.light_energy = prof.sun_energy
	return _baroonda_blend


## Planet-specific real 3D lamp tint/intensity used by the track's LStr light pool.
static func lamp_style(planet: int, number := 0) -> Dictionary:
	match planet:
		1:
			return {color = Color(0.74, 0.90, 1.0), energy = 2.5, range = 26.0}
		3:
			return {color = Color(1.0, 0.72, 0.54), energy = 2.4, range = 25.0}
		4:
			return {color = Color(1.0, 0.56, 0.28), energy = 2.6, range = 26.0}
		5:
			return {color = Color(1.0, 0.66, 0.34), energy = 2.6, range = 26.0}
		6:
			return {color = Color(0.76, 0.92, 1.0), energy = 2.6, range = 27.0}
		7:
			var arena := number == 2
			return {color = Color(1.0, 0.82, 0.56) if arena else Color(0.72, 0.96, 0.86), energy = 2.5, range = 26.0}
		_:
			return {color = Color(1.0, 0.88, 0.70), energy = 2.3, range = 24.0}


static func _orient_sun(light: DirectionalLight3D, sky_pos: Vector3) -> void:
	var dir := sky_pos.normalized()
	if dir.length_squared() < 1e-6:
		return
	var up := Vector3.BACK if absf(dir.y) > 0.98 else Vector3.UP
	light.basis = Basis.looking_at(-dir, up)


## Updates glow/bloom intensity from Controls.bloom on race (SceneryEnv) and hangar (HangarEnv) scenes.
static func apply_bloom(root: Node) -> void:
	if root == null:
		return
	var scale := clampf(float(Controls.bloom) / 100.0, 0.0, 2.0)
	var enabled := scale > 0.001
	var we := root.get_node_or_null("SceneryEnv") as WorldEnvironment
	if we == null:
		we = root.find_child("SceneryEnv", true, false) as WorldEnvironment
	if we and we.environment:
		var env := we.environment
		env.glow_enabled = enabled
		env.glow_normalized = false
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
		env.glow_intensity = 0.44 * scale
		env.glow_strength = 0.85
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.45
		env.glow_hdr_scale = 2.0
		env.glow_hdr_luminance_cap = 8.0
		env.set_glow_level(0, 0.30)
		env.set_glow_level(1, 0.72)
		env.set_glow_level(2, 0.42)
		var q_glow := clampi(Controls.graphics_quality, 0, 2)
		env.set_glow_level(3, 0.0 if q_glow == 0 else 0.16)
		env.set_glow_level(4, 0.0 if q_glow == 0 else 0.04)
		env.set_glow_level(5, 0.0)
		env.set_glow_level(6, 0.0)
	var he := root.get_node_or_null("HangarEnv") as WorldEnvironment
	if he == null:
		he = root.find_child("HangarEnv", true, false) as WorldEnvironment
	if he and he.environment:
		var env := he.environment
		env.glow_enabled = enabled
		env.glow_normalized = false
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
		env.glow_intensity = 0.36 * scale
		env.glow_strength = 0.85
		env.glow_bloom = 0.0
		env.glow_hdr_threshold = 1.35
		env.glow_hdr_scale = 2.0
		env.set_glow_level(0, 0.25)
		env.set_glow_level(1, 0.65)
		env.set_glow_level(2, 0.35)
		env.set_glow_level(3, 0.12)
		env.set_glow_level(4, 0.0)
		env.set_glow_level(5, 0.0)
		env.set_glow_level(6, 0.0)


## Updates shadow range, SSAO and SSIL on an existing scene when graphics_quality changes.
static func apply_quality(root: Node) -> void:
	if root == null:
		return
	var q := clampi(Controls.graphics_quality, 0, 2)
	var we := root.get_node_or_null("SceneryEnv") as WorldEnvironment
	if we == null:
		we = root.find_child("SceneryEnv", true, false) as WorldEnvironment
	if we and we.environment:
		var env := we.environment
		env.sdfgi_enabled = false
		env.ssao_enabled = q >= 1
		env.ssao_radius = 1.6
		env.ssao_intensity = 1.45
		env.ssao_power = 1.6
		env.ssao_detail = 0.6
		env.ssao_horizon = 0.08
		env.ssao_sharpness = 0.92
		env.ssao_light_affect = 0.15
		env.ssil_enabled = q >= 2
		env.ssil_radius = 3.5
		env.ssil_intensity = 0.50
		env.ssil_normal_rejection = 1.0
		env.ssr_enabled = q >= 1
		env.ssr_max_steps = 20 if q == 1 else 40
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 2.0
		env.ssr_depth_tolerance = 0.35
	var ssr_scale := 0.0 if q == 0 else (0.72 if q == 1 else 1.0)
	for c in root.get_children():
		if c is Track:
			for shmat: ShaderMaterial in (c as Track).reflective_materials:
				if is_instance_valid(shmat):
					shmat.set_shader_parameter("ssr_strength", float(shmat.get_meta("base_ssr", 0.8)) * ssr_scale)
	var sun := root.get_node_or_null("ScenerySun") as DirectionalLight3D
	if sun:
		if q <= 1:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_split_1 = 0.22
			sun.directional_shadow_blend_splits = false
		else:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			sun.directional_shadow_split_1 = 0.045
			sun.directional_shadow_split_2 = 0.14
			sun.directional_shadow_split_3 = 0.38
			sun.directional_shadow_blend_splits = true
		sun.directional_shadow_max_distance = [85.0, 220.0, 380.0][q]
		sun.directional_shadow_fade_start = 0.82
		sun.shadow_bias = 0.04
		sun.shadow_normal_bias = 1.35
		sun.shadow_blur = [1.0, 1.4, 1.7][q]
	apply_bloom(root)


## planet: hangar.json planet of the track (0 Tatooine: two suns, glaring outside, tunnels stay dark).
static func build(root: Node3D, with_ground := true, planet := -1, number := 0) -> void:
	fog_far = 0.0
	sky_hidden = false
	planet_id = planet
	_baroonda_number = number
	_baroonda_blend = 1.0 if (planet == 4 and number >= 3) else 0.0
	_setup_suns(planet, number)
	if not with_ground and OrigModel.shaded:
		OrigModel.track_shaded = true
	var prof := _planet_profile(planet, number)
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = prof.sky_top
	sky_mat.sky_horizon_color = prof.sky_horizon
	sky_mat.ground_horizon_color = prof.ground_horizon
	sky_mat.ground_bottom_color = prof.ground_bottom
	sky_mat.sky_energy_multiplier = prof.sky_energy
	sky_mat.sun_angle_max = 10.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# Blend uniform planet-tinted fill with sky irradiance so dark baked tunnel ceilings and
	# cliff shadow faces never crush to black while sunlit areas still get crisp shadow contrast.
	var amb_base: Color = (prof.sky_horizon as Color).lerp(prof.sky_top as Color, 0.25)
	var amb_lum := maxf(amb_base.get_luminance(), 0.01)
	var amb_floor := float(prof.get("amb_floor", 0.72))
	var amb_fill := amb_base * (amb_floor / amb_lum) if amb_lum < amb_floor else amb_base
	env.ambient_light_color = Color(clampf(amb_fill.r, 0.0, 1.0), clampf(amb_fill.g, 0.0, 1.0), clampf(amb_fill.b, 0.0, 1.0))
	env.ambient_light_sky_contribution = 0.42
	env.ambient_light_energy = prof.ambient_energy if not with_ground else 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = prof.exposure if not with_ground else 1.15
	if not with_ground or planet >= 0:
		env.adjustment_enabled = true
		env.adjustment_brightness = 1.0
		env.adjustment_contrast = 1.0
		env.adjustment_saturation = 1.0
		env.adjustment_color_correction = _grade_lut(String(prof.key), prof)
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_intensity = 0.72
	env.glow_strength = 0.95
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.35
	env.glow_hdr_scale = 2.0
	env.glow_hdr_luminance_cap = 8.0
	env.set_glow_level(0, 0.35)
	env.set_glow_level(1, 0.85)
	env.set_glow_level(2, 0.65)
	env.set_glow_level(3, 0.35)
	env.set_glow_level(4, 0.12)
	env.set_glow_level(5, 0.0)
	env.set_glow_level(6, 0.0)
	env.fog_enabled = true
	env.fog_light_color = Color(0.85, 0.76, 0.62)
	env.fog_density = 0.0006
	env.fog_sky_affect = 0.3
	if not with_ground:
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.fog_light_color = prof.haze_color
		env.fog_density = prof.haze_density
		env.fog_aerial_perspective = prof.aerial
		env.fog_sun_scatter = prof.scatter
		env.fog_sky_affect = 0.12
		if planet >= 0 and planet < FOG.size():
			var rows: Array = FOG[planet]
			var f: Array = rows[mini(number, rows.size() - 1)]
			if f[1] > 0:
				# The original's fog: the far plane clips like there, so beyond it the sky shows.
				var col: Color = prof.fog_color if (prof.fog_color as Color).r >= 0.0 else Color8(f[2], f[3], f[4])
				fog_far = f[0] * Pod.UNIT
				sky_hidden = f.size() > 5
				env.fog_mode = Environment.FOG_MODE_DEPTH
				env.fog_depth_begin = 5.0 / (1.0 - f[1] / 1000.0) * Pod.UNIT
				env.fog_depth_end = fog_far
				env.fog_depth_curve = prof.fog_curve
				env.fog_density = 1.0
				env.fog_light_color = col
				env.fog_sky_affect = 0.30
				env.background_mode = Environment.BG_COLOR   # ambient still comes from the sky
				env.background_color = col
	var we := WorldEnvironment.new()
	we.name = "SceneryEnv"
	we.environment = env
	if not with_ground:
		var cam_attr := CameraAttributesPractical.new()
		cam_attr.exposure_multiplier = 1.0
		cam_attr.auto_exposure_enabled = true
		cam_attr.auto_exposure_scale = float(prof.get("ae_scale", 0.33))
		cam_attr.auto_exposure_speed = 0.82
		cam_attr.auto_exposure_min_sensitivity = float(prof.get("ae_min", 82.0))
		cam_attr.auto_exposure_max_sensitivity = float(prof.get("ae_max", 140.0))
		we.camera_attributes = cam_attr
	root.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "ScenerySun"
	if not sun_positions.is_empty():
		_orient_sun(sun, sun_positions[0])
	else:
		sun.rotation_degrees = prof.sun_rot
	sun.light_color = prof.sun_color
	sun.light_energy = prof.sun_energy if not with_ground else 1.4
	sun.shadow_enabled = true
	root.add_child(sun)
	if float(prof.sun2_energy) > 0.0:
		var sun2 := DirectionalLight3D.new()       # the second sun: weaker, shadows from the first only
		sun2.name = "ScenerySun2"
		if sun_positions.size() > 1:
			_orient_sun(sun2, sun_positions[1])
		else:
			sun2.rotation_degrees = Vector3(-30.0, 52.0, 0.0)
		sun2.light_color = prof.sun2_color
		sun2.light_energy = prof.sun2_energy
		root.add_child(sun2)
	apply_quality(root)
	if not with_ground:
		return

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(12000, 12000)
	ground.mesh = plane
	var gm := _noise_material(Color(0.78, 0.62, 0.42), 0.012, 400.0)
	ground.material_override = gm
	ground.position = Vector3(300, -60, -100)
	root.add_child(ground)


## Sun positions/scales from swrObjJdge_SetupTrackEnvironment 0x464010. The source uses
## Original world coordinates are Z-up; imported track nodes use (x, z, -y), in native units.
static func _setup_suns(planet: int, number: int) -> void:
	sun_positions.clear()
	sun_scales.clear()
	sun_tints.clear()
	match planet:
		0: # Tatooine, two high midday desert suns (blazing overhead Sahara sunlight, 1:1 aligned shadows)
			sun_positions.append(_sun_point(Vector3(-180.0, 340.0, 480.0)))
			sun_positions.append(_sun_point(Vector3(-125.0, 365.0, 415.0)))
			sun_scales.append_array([0.85, 0.62])
			sun_tints.append_array([Color(1.0, 0.99, 0.93), Color(1.0, 0.94, 0.80)])
		1:
			sun_positions.append(_sun_point(Vector3(278.13, -121.01, 213.05)))
			sun_scales.append(0.3)
			sun_tints.append(Color8(205, 240, 255))
		2:
			sun_positions.append(_sun_point(Vector3(0.0, 512.0, 230.0) if number == 1 else Vector3(0.0, 420.0, 380.0)))
			sun_scales.append(1.0)
			sun_tints.append(Color8(255, 244, 190))
		3:
			sun_positions.append(_sun_point(Vector3(278.13, -121.01, 213.05)))
			sun_scales.append(1.2)
			sun_tints.append(Color8(255, 218, 204))
		4:
			sun_positions.append(_sun_point(Vector3(-144.9, 84.0, 68.0)))
			sun_scales.append(1.2 if number == 3 else 0.48)
			sun_tints.append(Color.WHITE if number == 3 else Color8(115, 230, 90, 128))
		6:
			sun_positions.append(_sun_point(Vector3(-145.08, 69.15, 126.97)))
			sun_scales.append(0.24)
			sun_tints.append(Color8(240, 240, 240))
		# Planets 5 and 7 intentionally have no sun sprite in the original.


static func _sun_point(native: Vector3) -> Vector3:
	return Vector3(native.x, native.z, -native.y)


static func road_material() -> StandardMaterial3D:
	var m := _noise_material(Color(0.72, 0.58, 0.42), 0.08, 1.0)
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func wall_material() -> StandardMaterial3D:
	var m := _noise_material(Color(0.6, 0.45, 0.32), 0.15, 1.0)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _noise_material(col: Color, freq: float, uv_scale: float) -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.frequency = freq
	noise.fractal_octaves = 5
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.width = 512
	tex.height = 512
	var ramp := Gradient.new()
	ramp.set_color(0, col.darkened(0.25))
	ramp.set_color(1, col.lightened(0.12))
	tex.color_ramp = ramp
	var nrm := NoiseTexture2D.new()
	nrm.noise = noise
	nrm.seamless = true
	nrm.as_normal_map = true
	nrm.bump_strength = 4.0
	nrm.width = 512
	nrm.height = 512

	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.normal_enabled = true
	m.normal_texture = nrm
	m.roughness = 0.95
	m.uv1_scale = Vector3(uv_scale, uv_scale, 1)
	return m
