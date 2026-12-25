class_name PodModel
extends Node3D
## The pod in a race: the pilot's original model (data/models, display pose fitted to the
## hitbox) or, without converted data, a placeholder built from primitives. Our own additions
## on top: the engine lights, the energy binder, lean, spin-out and the light pulse.

const ENGINE_X := 2.4
const ENGINE_Z := -7.5
const METAL := Color(0.55, 0.42, 0.25)
const DARK := Color(0.12, 0.12, 0.13)
const FLAME_COL := Color(0.95, 0.44, 0.22)   # engine light, ours
const FIRE_N := 5                     # type-6 Smok: particles
const FIRE_T := 3.0                   # and their cycle, s
## swrRace_UpdateEngineExhaust: pilots whose nozzle discs stand still at full size, and
## those whose discs pulse without turning.
const DISC_CALM := [4, 6, 16]
const DISC_STILL := [8, 10]
## PodVisualData (0x4c7088 + i·0x6c) +4: the cockpit's offset along the pod, units. The cockpit
## is leashed to 1.5× that from the pod, which leaves it about half of it to swing.
const COCKPIT_Y := [-4.44, -11.5, -7.0, -5.52, -6.0, -4.54, -4.46, -4.22, -6.8, -5.9, -6.52, -3.9,
		-7.36, -5.4, 0.0, -3.16, -7.36, -9.68, -6.08, -5.76, -7.68, -7.32, -4.94]
## Cockpit eye: EYE_HEAD units above the top of the pilot figure (else of the cockpit's centre
## strip, EYE_STRIP of its width to each side). Tall canopies/noses above EGO_CLIP_SLOPE
## (oriented to Anakin's cockpit front height) are cleanly split and hidden in ego view.
const EYE_HEAD := 0.15
const EYE_STRIP := 0.15
const EGO_CLIP_SLOPE := -0.175
const EGO_CLIP_SLOPE_CANOPY := -0.30
## PoddAnimateEngines 0x470d88 / 0x4717bf check the pilot index for 14: that pod is one piece,
## cockpit and engines take the pod matrix unlagged, no binder, cables hidden.
const ONE_PIECE := 14
## PodVisualData +0x24, read by swrRace_BuildStretchedQuad 0x46f0e0: the cable ends on orig axes
## and units, cockpit end (c0·sx, c1, c2) on the cockpit, engine end (c3·sx, c4, c5·sy) on the
## engine; sx −1 for the left cable, sy −1 for the second pair.
static var CABLE_ENDS := [
	[0.98, 2.18, 0.0, 0.0, -0.98, 0.76], [0.42, 4.3, -1.48, 0.0, -1.7, 2.11],
	[0.7, 2.3, -0.2, 0.0, -1.6, 1.35], [0.2, 1.64, -0.1, 0.0, 0.9, 2.01],
	[1.1, 1.1, -0.68, -1.64, -1.4, 1.81], [1.0, 2.16, -0.26, 0.0, -2.58, 0.57],
	[0.58, 1.2, -1.0, 0.0, -2.88, 1.65], [0.7, -0.66, -0.98, 1.28, -1.52, 1.17],
	[1.26, 3.06, -0.74, -2.32, -3.74, 0.47], [1.48, 0.66, -0.4, -0.42, -3.5, 1.13],
	[0.5, 2.42, -0.16, -0.98, -2.76, 0.43], [1.06, 1.42, 0.04, 0.0, -1.34, 1.87],
	[1.12, 2.3, 0.44, 0.0, 2.16, 2.45], [0.58, -0.06, 0.04, 0.0, -0.8, 1.45],
	[0.0, 0.0, 0.0, 0.0, 0.0, 0.0], [0.78, 1.98, -0.6, 0.0, -2.64, 0.87],
	[0.72, 2.84, -0.58, 0.0, -2.72, 1.31], [2.92, 2.74, -0.82, 0.0, -1.18, 2.57],
	[0.84, 1.4, -0.22, 0.0, -4.44, 1.33], [1.22, 2.28, 0.16, -0.7, 1.2, 0.83],
	[0.84, 2.16, 0.16, 0.0, -2.56, 1.33], [0.92, 3.2, 0.12, 0.0, -0.92, 1.41],
	[0.26, 2.12, -0.1, 0.0, 0.98, 0.93],
	# the secret pods 23/24: rows 8 and 22 as their patch functions 0x44b530 / 0x44b5e0 leave them
	[1.26, 0.24, -0.46, 0.26, -3.64, -0.31], [0.26, 2.12, -0.1, -0.08, -1.66, 2.15],
]
## PodVisualData +0x3c: the binder end on each engine (engine axes and units), x mirrored to the
## inner side: (−e0, e1, e2) on the R-type engine, (e0, e1, e2) on the L-type one (0x4717b3).
static var BINDER_END := [
	[0.55, 0.14, 0.0], [1.94, 0.94, 0.02], [1.52, 1.42, 0.0], [1.12, -0.06, 0.0], [3.12, 1.1, 1.0],
	[1.0, 0.86, 0.0], [3.08, -0.66, 0.0], [1.66, 0.0, 0.0], [2.38, 0.0, 0.0], [1.32, -2.56, 0.06],
	[1.6, -0.46, -0.06], [1.74, -0.12, -0.08], [1.0, 0.7, 0.0], [1.5, 1.0, 0.0], [0.0, 0.0, 0.0],
	[0.82, -2.04, 0.24], [2.0, 1.0, 0.0], [2.7, 2.04, 0.14], [2.82, 1.0, 0.0], [1.04, 1.64, 0.0],
	[0.88, -1.58, 0.0], [1.24, -0.52, 0.4], [1.04, 1.08, 0.1],
	[2.22, 2.78, 0.0], [1.04, 2.08, -1.08],     # secret pods 23/24 (0x44b530 / 0x44b5e0)
]
const BINDER_MODEL := 146                # the game's two animated crossed strips
const SPARK_MODEL := 49                  # scrape sparks: one quad with an 11-frame flipbook
const DEBRIS := preload("res://scripts/pod_debris.gd")
## Second engine pair (parts 3/4, they share the engine model of parts 1/2): engineXfR2/L2 =
## engineXfR/L + (±1.5, 0, 3) along the pod axes (0x4c7a40); binders cross R–L2 and R2–L.
# swrRace_PoddAnimateSteeringParts 0x472a50, switch on the pilot index: per pod
# [part, angle (0 about Z, 1 about X, 2 about Y), value (see _steer_v), factor]
const STEER_PARTS := [
	[[18,1,4,1.0],[19,1,4,1.0],[20,1,4,1.0],[21,0,6,-1.0],[22,0,5,1.0],[32,1,3,1.0],[33,1,3,1.0],[34,1,3,1.0],[35,0,5,-1.0],[36,0,6,1.0],[46,0,6,-1.0],[47,0,5,1.0]],
	[[18,2,0,1.0],[19,1,4,-1.0],[20,1,4,-1.0],[32,2,0,1.0],[33,1,3,-1.0],[34,1,3,-1.0],[46,0,1,1.0],[47,0,1,1.0]],
	[[18,1,4,-1.0],[19,1,4,-1.0],[32,1,3,-1.0],[33,1,3,-1.0]],
	[[18,2,0,1.0],[32,2,0,1.0],[46,1,3,1.0],[47,1,4,1.0],[48,0,1,1.0],[49,0,1,1.0],[50,0,1,1.0],[51,0,1,1.0]],
	[[18,0,4,-1.0],[19,0,4,-1.0],[20,1,4,-1.0],[21,1,4,-1.0],[32,0,3,-1.0],[33,0,3,-1.0],[34,1,3,-1.0],[35,1,3,-1.0],[46,2,1,-1.0],[51,2,1,-1.0]],
	[[18,2,0,1.0],[19,1,4,-1.0],[20,2,0,1.0],[21,2,0,1.0],[22,1,4,-1.0],[25,1,4,-1.0],[32,2,0,1.0],[33,1,3,-1.0],[34,2,0,1.0],[35,2,0,1.0],[36,1,3,-1.0],[39,1,3,-1.0]],
	[[50,0,1,1.0],[51,2,1,-1.0],[52,0,1,1.0],[53,2,1,-1.0]],
	[[18,1,4,1.0],[32,1,3,1.0]],
	[[18,2,0,1.0],[19,1,4,-2.0],[20,1,4,-2.0],[21,1,4,-2.0],[32,2,0,1.0],[33,1,3,-2.0],[34,1,3,-2.0],[35,1,3,-2.0]],
	[],
	[[18,0,4,-1.0],[19,0,3,1.0],[32,0,3,-1.0],[33,0,4,1.0],[50,0,4,-1.0],[51,0,4,-1.0]],
	[],
	[[50,1,1,0.5],[51,1,1,-0.5],[52,1,4,-1.0],[53,1,1,0.5],[54,1,4,-1.0],[55,1,1,-0.5]],
	[[18,2,0,1.0],[19,1,4,1.0],[20,2,0,1.0],[21,1,4,1.0],[32,2,0,1.0],[33,1,3,1.0],[34,2,0,1.0],[35,1,3,1.0]],
	[[22,1,4,-1.0],[23,1,4,-1.0],[24,1,4,-1.0],[25,1,4,-1.0],[26,1,4,-1.0],[27,1,4,-1.0],[36,1,3,-1.0],[37,1,3,-1.0],[38,1,3,-1.0],[39,1,3,-1.0],[40,1,3,-1.0],[41,1,3,-1.0]],
	[[18,1,4,-1.0],[19,1,4,-1.0],[20,1,4,-1.0],[21,1,4,-1.0],[32,1,3,-1.0],[33,1,3,-1.0],[34,1,3,-1.0],[35,1,3,-1.0]],
	[], [], [], [], [], [],
	[[48,0,1,1.0],[49,0,1,1.0]],
]
const BOOST_COL := Color(0.55, 0.8, 1.0)
const HOT_COL := Color(1.0, 0.22, 0.08)
const CONTRAIL_MAX_PTS := 96
const CONTRAIL_STEP_DIST := 0.55
const CONTRAIL_STEP_TIME := 0.02
const CONTRAIL_MM_STRIDE := 20
const FIRE_VOL_NODES := 16
const EXPLOSION_MAX_SPEED := 28.0
const EXPLOSION_DRAG := 2.35

const VOLUMETRIC_EXHAUST_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_front, shadows_disabled;
global uniform int n64_fx_quality;
uniform vec4 core_col : source_color = vec4(1.0, 0.56, 0.14, 1.0);
uniform vec4 outer_col : source_color = vec4(0.88, 0.25, 0.02, 1.0);
uniform vec3 nozzle_shape = vec3(2.0, 0.24, 0.24);
uniform float nozzle_prof[64];
uniform float box_pad = 1.14;
uniform float power = 0.9;
uniform float emission = 0.65;
uniform float flicker_amount = 1.0;
uniform float dist_fade = 1.0;
uniform float idle_glow = 0.55;
uniform float plume_amt = 1.0;
uniform float plug_frac = 0.0;
uniform float ring_inner = 0.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec3 v_cam_w;
varying vec3 v_world_pos;
varying vec3 v_cam_l;
varying vec3 v_end_l;

float h31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n00 = mix(h31(i), h31(i + vec3(1, 0, 0)), f.x);
	float n10 = mix(h31(i + vec3(0, 1, 0)), h31(i + vec3(1, 1, 0)), f.x);
	float n01 = mix(h31(i + vec3(0, 0, 1)), h31(i + vec3(1, 0, 1)), f.x);
	float n11 = mix(h31(i + vec3(0, 1, 1)), h31(i + vec3(1, 1, 1)), f.x);
	return mix(mix(n00, n10, f.y), mix(n01, n11, f.y), f.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_w = INV_VIEW_MATRIX[3].xyz;
	v_cam_l = (inverse(MODEL_MATRIX) * vec4(v_cam_w, 1.0)).xyz;
	v_end_l = VERTEX;
}

void fragment() {
	if (dist_fade <= 0.01) {
		discard;
	}
	vec3 dir_w = v_world_pos - v_cam_w;
	float ray_len_w = length(dir_w);
	if (ray_len_w < 1e-4) {
		discard;
	}
	vec3 dir_raw = v_end_l - v_cam_l;
	float ray_len = length(dir_raw);
	if (ray_len < 1e-4) {
		discard;
	}
	vec3 rd_l = dir_raw / ray_len;
	vec3 cam_l = v_cam_l;

	float t_scene = 1e6;
	float raw_d = texture(depth_tex, SCREEN_UV).x;
	if (raw_d > 0.00001) {
		vec4 vs = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
		vs.xyz /= vs.w;
		vec3 ws = (INV_VIEW_MATRIX * vec4(vs.xyz, 1.0)).xyz;
		t_scene = (length(ws - v_cam_w) / ray_len_w) * ray_len;
	}

	vec3 inv_rd = vec3(
		abs(rd_l.x) > 1e-6 ? 1.0 / rd_l.x : 1e6,
		abs(rd_l.y) > 1e-6 ? 1.0 / rd_l.y : 1e6,
		abs(rd_l.z) > 1e-6 ? 1.0 / rd_l.z : 1e6
	);
	vec3 t0 = (vec3(-0.5) - cam_l) * inv_rd;
	vec3 t1 = (vec3(0.5) - cam_l) * inv_rd;
	vec3 tmn = min(t0, t1);
	vec3 tmx = max(t0, t1);
	float t_near = max(max(tmn.x, tmn.y), max(tmn.z, 0.0));
	float t_far = min(min(tmx.x, tmx.y), min(tmx.z, t_scene));
	if (t_far <= t_near) {
		discard;
	}

	int steps = n64_fx_quality <= 0 ? 6 : (n64_fx_quality == 1 ? 10 : 14);
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float dt = (t_far - t_near) / float(steps);
	vec3 accum = vec3(0.0);
	float trans = 1.0;
	float flk = clamp(flicker_amount, 0.0, 1.0);
	float p_amt = clamp(plume_amt, 0.0, 1.0);
	float i_glow = clamp(idle_glow, 0.0, 1.0);

	for (int i = 0; i < steps; i++) {
		if (trans < 0.04) {
			break;
		}
		float t = t_near + (float(i) + jitter) * dt;
		vec3 p = cam_l + rd_l * t;
		float s = clamp(p.z + 0.5, 0.0, 1.0);
		float s_vis = clamp((s - plug_frac * 0.65) / max(1.0 - plug_frac * 0.65, 0.32), 0.0, 1.0);
		float s_cone = mix(s, s_vis, smoothstep(0.0, 0.12, plug_frac) * 0.25);
		float is_box = smoothstep(3.0, 4.0, nozzle_shape.x);
		float ring_tap = smoothstep(0.05, 0.25, ring_inner) * (1.0 - is_box);
		float cone_t = pow(s_cone, 1.25);
		float end_tx = clamp(nozzle_shape.y * 0.18 + 0.56, 0.56, 0.72);
		float end_ty = clamp(nozzle_shape.z * 0.18 + 0.56, 0.56, 0.72);
		end_tx = mix(mix(end_tx, 0.28, ring_tap), 0.76, is_box);
		end_ty = mix(mix(end_ty, 0.28, ring_tap), 0.48, is_box);
		float tx = mix(1.0, end_tx, cone_t * p_amt);
		float ty = mix(1.0, end_ty, cone_t * p_amt);
		vec2 uv = (p.xy * (2.0 * box_pad)) / vec2(max(tx, 0.06), max(ty, 0.06));
		float r_uv = length(uv);
		float ang = atan(uv.y, uv.x);
		float fb = (ang + 3.14159265) * (64.0 / 6.28318530) - 0.5;
		fb = fb - 64.0 * floor(fb / 64.0);
		int i0 = clamp(int(floor(fb)), 0, 63);
		int i1 = (i0 + 1) & 63;
		float r_prof = mix(nozzle_prof[i0], nozzle_prof[i1], fract(fb));
		float r_bound = mix(r_prof, clamp(r_prof * 0.25 + 0.72, 0.68, 1.08), smoothstep(0.02, 0.28, s) * p_amt);
		float nr_polar = r_uv / max(r_bound, 0.12);
		float p_box = clamp(nozzle_shape.x, 4.0, 6.0);
		vec2 a_uv = max(abs(uv), vec2(1e-4));
		float nr_box = pow(pow(a_uv.x, p_box) + pow(a_uv.y, p_box), 1.0 / p_box);
		float nr = mix(nr_polar, nr_box, is_box);
		if (nr < 1.12) {
			vec2 f_xy = mix(vec2(sin(ang) * 2.2, cos(ang) * 2.2), vec2(uv.x * 3.0, uv.y * 2.2), is_box);
			float n_low = vnoise3(vec3(f_xy * 0.75 + vec2(1.7, -2.3), s * 1.65 - TIME * 42.0));
			float n_streak = vnoise3(vec3(f_xy * 1.35, s * 3.1 - TIME * 125.0));
			float n_fine = vnoise3(vec3(uv.x * 5.6 + 3.1, uv.y * 5.6 - 1.9, s * 5.4 - TIME * 165.0));
			float jet_flow = smoothstep(0.22, 0.82, n_streak * 0.58 + n_fine * 0.42);
			float hum = 0.94 + 0.06 * sin(TIME * 76.0 + s * 3.2);
			float shim = (n_streak - 0.5) * mix(0.05, 0.14, flk) + (n_fine - 0.5) * 0.05;

			float s_plug = clamp(s / max(plug_frac, 0.01), 0.0, 1.0);
			float r_cone_wall = ring_inner * (1.0 - s_plug);
			float cone_cut = mix(1.0, smoothstep(max(r_cone_wall - 0.08, 0.0), r_cone_wall + 0.12, nr + shim * 0.25), ring_tap * (1.0 - smoothstep(0.82, 1.0, s_plug)));

			float tail_noise = n_low * 0.58 + n_streak * 0.42;
			float edge_short = mix(1.0, 0.58, clamp(nr * 0.92, 0.0, 1.0));
			float fade_end = clamp((0.54 + tail_noise * 0.44) * edge_short, 0.24, 0.98);
			float fade_start = fade_end * 0.08;
			float axial_round = smoothstep(0.0, 0.04, s) * pow(smoothstep(fade_end, fade_start, s_vis), 1.25);

			float bay_s = 0.5 - 0.5 * cos(clamp(uv.x, -1.0, 1.0) * 3.14159265 * 4.0);
			float bay_split = smoothstep(0.05, 0.45, s);
			float bay_m = mix(0.88 + 0.12 * bay_s, 0.30 + 0.75 * pow(bay_s, 0.80), bay_split);
			float x_wall = 1.0 - smoothstep(0.82, 1.03, abs(uv.x));
			float y_fall = pow(clamp(1.0 - abs(uv.y) * (1.02 + 0.06 * s) + shim * 0.35, 0.0, 1.0), 1.35);
			float slot_arch = 1.0 - 0.18 * uv.x * uv.x;
			float box_fade_end = clamp((0.62 + tail_noise * 0.36) * slot_arch * mix(1.0, 0.62, clamp(abs(uv.y), 0.0, 1.0)), 0.28, 0.98);
			float axial_box = smoothstep(0.0, 0.04, s) * pow(smoothstep(box_fade_end, box_fade_end * 0.14, s), 1.20);

			float rad_round = pow(clamp(1.0 - nr * 0.94 + shim, 0.0, 1.0), 1.50) * cone_cut;
			float rad_box = x_wall * y_fall * bay_m;
			float rad_fall = mix(rad_round, rad_box, is_box);
			float axial = mix(axial_round, axial_box, is_box);

			// Standing supersonic Mach shock rings/diamonds tapering down the jet centerline
			float mach_wave = pow(clamp(0.5 + 0.5 * cos(s_cone * 22.0 - 0.40 + sin(TIME * 42.0) * 0.25), 0.0, 1.0), 5.0);
			float shock_env = (1.0 - smoothstep(fade_start, fade_end * 0.88, s_cone)) * smoothstep(0.03, 0.14, s_cone);
			float core_axis = mix(clamp(1.0 - nr * 1.32, 0.0, 1.0) * cone_cut, clamp(1.0 - abs(uv.y) * 1.42, 0.0, 1.0) * x_wall * (0.45 + 0.55 * bay_s), is_box);
			float shock_diamond = mach_wave * shock_env * core_axis * p_amt;

			float round_core = pow(clamp(1.0 - nr * 1.22, 0.0, 1.0), 1.85) * (1.0 - s_cone * 0.35) * cone_cut;
			float box_core_w = pow(clamp(1.0 - abs(uv.y) * 1.30, 0.0, 1.0), 1.80) * x_wall * mix(0.60, 1.0, bay_s) * pow(clamp(1.0 - s, 0.0, 1.0), 0.90);
			float core_w = mix(round_core, box_core_w, is_box);
			float diamond_core = clamp(core_w * (0.52 + 1.40 * shock_diamond), 0.0, 1.0);

			// Internal turbine nozzle glow recessed inside the exit shroud (strong even off-throttle)
			float t_end = mix(plug_frac > 0.15 ? min(plug_frac * 0.38, 0.34) : 0.96, 0.32, p_amt);
			float t_peak = mix(plug_frac > 0.15 ? 0.20 : 0.64, 0.10, p_amt);
			float throat_env = smoothstep(0.0, mix(0.14, 0.03, p_amt), s) * smoothstep(t_end, t_peak, s);
			float n_throat = vnoise3(vec3(f_xy * 1.35 + vec2(4.2, -1.3), s * 2.2 - TIME * 18.0));
			float throat_ring = 0.82 + 0.22 * cos(nr * 5.2) + 0.18 * (n_throat - 0.5);
			float hollow_ring = smoothstep(0.76, 0.88, nr) * (1.0 - smoothstep(0.95, 1.03, nr));
			float throat_rad_base = pow(clamp(1.0 - nr * 0.92, 0.0, 1.0), 1.20) * cone_cut * (1.0 - is_box) + x_wall * pow(clamp(1.0 - abs(uv.y), 0.0, 1.0), 1.15) * is_box;
			float throat_rad = mix(throat_rad_base, hollow_ring, smoothstep(0.15, 0.42, plug_frac) * (1.0 - p_amt));
			float throat_core = pow(clamp(1.0 - nr * 1.35, 0.0, 1.0), 1.75) * cone_cut;
			float plug_rim = 1.0 + plug_frac * (0.10 + 0.50 * smoothstep(0.45, 0.92, nr));
			float throat_dens = throat_rad * throat_env * throat_ring * plug_rim * i_glow * mix(0.95, 1.15, core_w);

			float plume_dens = rad_fall * axial * (0.58 + 0.52 * jet_flow + 1.15 * shock_diamond) * hum * clamp(power, 0.0, 1.55) * p_amt;
			float dens = plume_dens + throat_dens * 0.72;

			vec3 sheath_col = outer_col.rgb * (0.65 + 0.45 * jet_flow);
			vec3 core_bright = core_col.rgb * (1.28 + 1.05 * shock_diamond);
			vec3 plume_col = mix(sheath_col, core_bright, diamond_core) * (1.12 + emission * 1.48 + shock_diamond * 1.18);
			vec3 throat_col = mix(outer_col.rgb * 1.35, core_col.rgb * 1.75, clamp(throat_core * 1.15, 0.0, 1.0)) * (1.35 + emission * 1.10);
			float tw = clamp(throat_dens / max(plume_dens + throat_dens, 1e-4), 0.0, 1.0);
			vec3 col = mix(plume_col, throat_col, tw);

			float sig_plume = plume_dens * dt * mix(10.0, 8.2, flk) * mix(1.0, 1.30, is_box);
			float sig_throat = throat_dens * dt * 16.5 * mix(1.0, 1.20, is_box);
			float step_sig = sig_plume + sig_throat;
			float step_a = 1.0 - exp(-step_sig);
			accum += trans * col * step_a;
			trans *= exp(-step_sig);
		}
	}

	float a = clamp((1.0 - trans) * dist_fade * 0.82, 0.0, 0.76);
	if (a < 0.004) {
		discard;
	}
	vec3 out_col = accum / max(1.0 - trans, 1e-4);
	// Soft high-ceiling HDR roll-off keeps core bloom well above WorldEnvironment glow_hdr_threshold
	out_col = out_col / (vec3(1.0) + out_col * 0.08);
	ALBEDO = out_col;
	ALPHA = a;
}
"""

const VOLUMETRIC_COUPLING_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_front, shadows_disabled;
global uniform int n64_fx_quality;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform float arc_span = 2.0;
uniform float power_load = 1.0;
uniform float startup = 1.0;
uniform float seed_v = 1.0;
uniform float dist_fade = 1.0;

varying vec3 v_world_pos;
varying vec3 v_cam_w;
varying vec3 v_cam_l;
varying vec3 v_end_l;
varying vec3 v_scale_v;

float cp_hash1(float n) {
	return fract(sin(n * 127.1 + 311.7) * 43758.5453123);
}

float cp_kink1(float x, float t) {
	float i = floor(x);
	float f = fract(x);
	return mix(cp_hash1(i + t * 53.17), cp_hash1(i + 1.0 + t * 53.17), f) * 2.0 - 1.0;
}

vec2 cp_arc_off(float s, float t, float seed, float amp, float dir_sign) {
	float snap_a = floor(t * 19.0 + seed * 3.7) * 1.6180339;
	float snap_b = floor(t * 27.0 + seed * 5.3) * 2.2360679;
	vec2 o = vec2(
		cp_kink1(s * 5.0 - dir_sign * t * 1.45 + snap_a * 0.47, seed * 0.37),
		cp_kink1(s * 5.0 - dir_sign * t * 1.25 + snap_b * 0.59 + 19.3, seed * 0.53)
	) * 0.52;
	o += vec2(
		cp_kink1(s * 11.0 - dir_sign * t * 4.20 + snap_b * 0.83, seed * 0.71 + 7.1),
		cp_kink1(s * 11.0 - dir_sign * t * 3.85 + snap_a * 1.09 + 31.7, seed * 0.91 + 11.4)
	) * 0.32;
	o += vec2(
		cp_kink1(s * 21.0 - dir_sign * t * 7.80 + snap_a * 1.37, seed * 1.13 + 3.7),
		cp_kink1(s * 21.0 - dir_sign * t * 8.30 + snap_b * 1.73 + 47.2, seed * 1.31 + 17.9)
	) * 0.16;
	return clamp(o * amp, vec2(-0.68), vec2(0.68));
}

float cp_ray_seg_dist(vec3 O_m, vec3 D_m, float t0_m, float t1_m, vec3 A_m, vec3 B_m) {
	vec3 seg_e = B_m - A_m;
	vec3 seg_w = O_m - A_m;
	float e2 = max(dot(seg_e, seg_e), 1e-6);
	float b = dot(D_m, seg_e);
	float c = dot(D_m, seg_w);
	float f = dot(seg_e, seg_w);
	float raw_denom = e2 - b * b;
	float u = raw_denom > 1e-6 ? clamp((f - b * c) / raw_denom, 0.0, 1.0) : 0.0;
	float t_ray = clamp(u * b - c, t0_m, t1_m);
	u = clamp((f + t_ray * b) / e2, 0.0, 1.0);
	return length((O_m + D_m * t_ray) - (A_m + seg_e * u));
}

float cp_ray_pt_dist(vec3 O_m, vec3 D_m, float t0_m, float t1_m, vec3 P_m) {
	float t_ray = clamp(dot(P_m - O_m, D_m), t0_m, t1_m);
	return length((O_m + D_m * t_ray) - P_m);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_w = INV_VIEW_MATRIX[3].xyz;
	v_cam_l = (inverse(MODEL_MATRIX) * vec4(v_cam_w, 1.0)).xyz;
	v_end_l = VERTEX;
	v_scale_v = vec3(
		max(length(MODEL_MATRIX[0].xyz), 0.08),
		max(length(MODEL_MATRIX[1].xyz), 0.08),
		max(length(MODEL_MATRIX[2].xyz), 0.12)
	);
}

void fragment() {
	if (startup < 0.01 || dist_fade < 0.01) {
		discard;
	}
	vec3 dir_w = v_world_pos - v_cam_w;
	float ray_len_w = length(dir_w);
	if (ray_len_w < 1e-4) {
		discard;
	}
	vec3 cam_l = v_cam_l;
	vec3 dir_raw = v_end_l - cam_l;
	float ray_len = length(dir_raw);
	if (ray_len < 1e-4) {
		discard;
	}
	vec3 rd_l = dir_raw / ray_len;

	float t_scene = 1e6;
	float raw_d = texture(depth_tex, SCREEN_UV).x;
	if (raw_d > 0.00001) {
		vec4 vs = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
		vs.xyz /= vs.w;
		vec3 ws = (INV_VIEW_MATRIX * vec4(vs.xyz, 1.0)).xyz;
		t_scene = (length(ws - v_cam_w) / ray_len_w) * ray_len;
	}

	vec3 inv_rd = vec3(
		abs(rd_l.x) > 1e-6 ? 1.0 / rd_l.x : 1e6,
		abs(rd_l.y) > 1e-6 ? 1.0 / rd_l.y : 1e6,
		abs(rd_l.z) > 1e-6 ? 1.0 / rd_l.z : 1e6
	);
	vec3 t0 = (vec3(-0.5) - cam_l) * inv_rd;
	vec3 t1 = (vec3(0.5) - cam_l) * inv_rd;
	vec3 tmn = min(t0, t1);
	vec3 tmx = max(t0, t1);
	float t_near = max(max(tmn.x, tmn.y), max(tmn.z, 0.0));
	float t_far = min(min(tmx.x, tmx.y), min(tmx.z, t_scene));
	if (t_far <= t_near) {
		discard;
	}

	vec3 scale_v = v_scale_v;
	vec3 O_m = cam_l * scale_v;
	vec3 D_raw = rd_l * scale_v;
	float d_len = length(D_raw);
	if (d_len < 1e-6) {
		discard;
	}
	vec3 D_m = D_raw / d_len;
	float t0_m = t_near * d_len;
	float t1_m = t_far * d_len;

	float pwr = clamp(power_load, 0.4, 2.0);
	float t_run = TIME + seed_v * 19.37;
	float t_a2 = t_run * 1.31 + 7.4;
	float t_a3 = t_run * 1.67 + 19.8;

	int segs = n64_fx_quality <= 0 ? 5 : (n64_fx_quality == 1 ? 8 : 11);
	float inv_segs = 1.0 / float(segs);
	vec3 p1_prev = vec3(0.0, 0.0, -0.5) * scale_v;
	vec3 p2_prev = p1_prev;
	vec3 p3_prev = p1_prev;
	float d1_m = 1e6;
	float d2_m = 1e6;
	float d3_m = 1e6;
	float s1_hit = 0.5;
	float s2_hit = 0.5;
	float s3_hit = 0.5;

	for (int k = 1; k <= segs; k++) {
		float s = float(k) * inv_segs;
		float env = pow(sin(s * 3.14159265), 0.78);
		float s_mid = s - 0.5 * inv_segs;
		vec2 w1_lr = cp_arc_off(s, t_run, seed_v, 0.34, 1.0);
		vec2 w1_rl = cp_arc_off(s, t_run * 1.09 + 5.1, seed_v + 9.7, 0.34, -1.0);
		vec3 p1_cur = vec3((w1_lr + w1_rl) * 0.25 * env, s - 0.5) * scale_v;
		vec3 p2_cur = vec3(cp_arc_off(s * 1.07 - 0.03, t_a2, seed_v + 17.3, 0.58, 1.0) * env * 0.5, s - 0.5) * scale_v;
		vec3 p3_cur = vec3(cp_arc_off(s * 1.15 - 0.07, t_a3, seed_v + 41.9, 0.52, -1.0) * env * 0.5, s - 0.5) * scale_v;

		float sd1 = cp_ray_seg_dist(O_m, D_m, t0_m, t1_m, p1_prev, p1_cur);
		if (sd1 < d1_m) { d1_m = sd1; s1_hit = s_mid; }
		float sd2 = cp_ray_seg_dist(O_m, D_m, t0_m, t1_m, p2_prev, p2_cur);
		if (sd2 < d2_m) { d2_m = sd2; s2_hit = s_mid; }
		float sd3 = cp_ray_seg_dist(O_m, D_m, t0_m, t1_m, p3_prev, p3_cur);
		if (sd3 < d3_m) { d3_m = sd3; s3_hit = s_mid; }

		p1_prev = p1_cur;
		p2_prev = p2_cur;
		p3_prev = p3_cur;
	}

	float d_ep = min(
		cp_ray_pt_dist(O_m, D_m, t0_m, t1_m, vec3(0.0, 0.0, -0.5) * scale_v),
		cp_ray_pt_dist(O_m, D_m, t0_m, t1_m, vec3(0.0, 0.0, 0.5) * scale_v)
	);

	float spk_core = 0.0;
	float spk_pink = 0.0;
	int spk_n = n64_fx_quality <= 0 ? 2 : (n64_fx_quality == 1 ? 4 : 6);
	for (int j = 0; j < spk_n; j++) {
		float fj = float(j);
		float s_dir = ((j & 1) == 0) ? 1.0 : -1.0;
		float spk_phase = fract(cp_hash1(seed_v * 3.7 + fj * 17.9) + s_dir * t_run * (1.45 + 0.32 * fj));
		float pulse_gate = pow(sin(spk_phase * 3.14159265), 0.55);
		if (pulse_gate > 0.20) {
			float us = mix(0.08, 0.92, spk_phase);
			float env_s = pow(sin(us * 3.14159265), 0.78);
			vec2 base_s = (cp_arc_off(us, t_run, seed_v, 0.34, 1.0) + cp_arc_off(us, t_run * 1.09 + 5.1, seed_v + 9.7, 0.34, -1.0)) * 0.5 * env_s;
			float jit_tick = floor(t_run * 16.0 + fj * 2.1);
			vec2 jit_s = vec2(
				cp_kink1(jit_tick + fj * 13.1, seed_v * 0.71),
				cp_kink1(jit_tick + fj * 23.7, seed_v * 1.13)
			) * 0.22;
			vec3 pt_m = vec3(clamp((base_s + jit_s) * 0.5, vec2(-0.34), vec2(0.34)), us - 0.5) * scale_v;
			float dp = cp_ray_pt_dist(O_m, D_m, t0_m, t1_m, pt_m);
			spk_core = max(spk_core, exp(-pow(dp / 0.0082, 2.0)) * pulse_gate);
			spk_pink = max(spk_pink, exp(-dp / 0.023) * pulse_gate);
		}
	}

	float c_w1 = 0.012 + 0.0035 * pwr;
	float s_w1 = 0.032 + 0.007 * pwr;
	float a_w1 = 0.044 + 0.008 * pwr;

	float bolt1_flick = 0.88 + 0.14 * cp_kink1(t_run * 9.0, seed_v * 0.31);
	float surge1_lr = pow(0.5 + 0.5 * cos((s1_hit - t_run * 2.20 + seed_v) * 6.2831853), 4.0);
	float surge1_rl = pow(0.5 + 0.5 * cos((s1_hit + t_run * 2.35 + seed_v * 1.7) * 6.2831853), 4.0);
	float surge_lr = pow(0.5 + 0.5 * cos((s2_hit - t_run * 2.60 + seed_v) * 6.2831853), 4.0);
	float surge_rl = pow(0.5 + 0.5 * cos((s3_hit + t_run * 2.75 + seed_v * 1.37) * 6.2831853), 4.0);
	float p1_bi = bolt1_flick * (0.88 + 0.34 * max(surge1_lr, surge1_rl));
	float p2 = (0.45 + 0.60 * (0.5 + 0.5 * cp_kink1(floor(t_run * 24.0) * 1.7 + 3.1, seed_v * 0.57))) * (0.78 + 0.52 * surge_lr);
	float p3 = (0.40 + 0.64 * (0.5 + 0.5 * cp_kink1(floor(t_run * 29.0) * 2.3 + 9.1, seed_v * 0.89))) * (0.78 + 0.52 * surge_rl);

	float core1 = exp(-pow(d1_m / c_w1, 2.0)) * p1_bi;
	float pink1 = exp(-d1_m / s_w1) * p1_bi;
	float aura1 = exp(-d1_m / a_w1);

	float core2 = exp(-pow(d2_m / (0.0082 + 0.0022 * pwr), 2.0)) * p2 * 0.78;
	float pink2 = exp(-d2_m / 0.022) * p2 * 0.84;
	float aura2 = exp(-d2_m / 0.038) * p2 * 0.48;

	float core3 = exp(-pow(d3_m / (0.0076 + 0.0020 * pwr), 2.0)) * p3 * 0.74;
	float pink3 = exp(-d3_m / 0.021) * p3 * 0.82;
	float aura3 = exp(-d3_m / 0.036) * p3 * 0.46;

	float ep_core = exp(-pow(d_ep / 0.013, 2.0)) * 0.82;
	float ep_pink = exp(-d_ep / 0.030) * 0.74;

	float core_i = max(max(core1, max(core2, core3)), max(spk_core, ep_core));
	float pink_i = max(max(pink1, max(pink2, pink3)), max(spk_pink, ep_pink));
	float aura_i = max(aura1, max(aura2, aura3));

	float load_gain = 0.76 + 0.20 * clamp(pwr, 0.4, 2.0);
	float a = clamp((core_i * 1.32 + pink_i * 0.78 + aura_i * 0.16) * load_gain * startup * dist_fade, 0.0, 0.88);
	if (a < 0.008) {
		discard;
	}

	vec3 c_aura = vec3(0.24, 0.003, 0.32);
	vec3 c_pink = vec3(0.76, 0.010, 0.58);
	vec3 c_core = vec3(1.0, 0.92, 1.0);
	vec3 col = mix(c_aura, c_pink, clamp(pink_i * 1.15, 0.0, 1.0));
	col = mix(col, c_core, clamp(pow(clamp(core_i, 0.0, 1.0), 0.78), 0.0, 1.0));
	float hdr_bloom = 1.0 + clamp(core_i * (0.58 + 0.42 * max(max(surge1_lr, surge1_rl), max(surge_lr, surge_rl))), 0.0, 0.92);

	ALBEDO = col * hdr_bloom;
	ALPHA = a;
}
"""

const VOLUMETRIC_CONTRAIL_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_front, shadows_disabled;
global uniform int n64_fx_quality;
uniform float dist_fade = 1.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec3 v_world_pos;
varying vec3 v_cam_w;
varying vec3 v_cam_l;
varying vec3 v_end_l;
varying float v_half_ratio;
varying float v_r0;
varying float v_r1;
varying float v_v_mid;
varying vec4 v_col;

float c_h31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float c_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n00 = mix(c_h31(i), c_h31(i + vec3(1, 0, 0)), f.x);
	float n10 = mix(c_h31(i + vec3(0, 1, 0)), c_h31(i + vec3(1, 1, 0)), f.x);
	float n01 = mix(c_h31(i + vec3(0, 0, 1)), c_h31(i + vec3(1, 0, 1)), f.x);
	float n11 = mix(c_h31(i + vec3(0, 1, 1)), c_h31(i + vec3(1, 1, 1)), f.x);
	return mix(mix(n00, n10, f.y), mix(n01, n11, f.y), f.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_w = INV_VIEW_MATRIX[3].xyz;
	v_cam_l = (inverse(MODEL_MATRIX) * vec4(v_cam_w, 1.0)).xyz;
	v_end_l = VERTEX;
	v_half_ratio = INSTANCE_CUSTOM.x;
	v_r0 = INSTANCE_CUSTOM.y;
	v_r1 = INSTANCE_CUSTOM.z;
	v_v_mid = INSTANCE_CUSTOM.w;
	v_col = COLOR;
}

void fragment() {
	if (dist_fade <= 0.005) {
		discard;
	}
	vec3 dir_w = v_world_pos - v_cam_w;
	float ray_len_w = length(dir_w);
	if (ray_len_w < 1e-4) {
		discard;
	}

	float u_scene = 1e6;
	float raw_d = texture(depth_tex, SCREEN_UV).x;
	if (raw_d > 0.00001) {
		vec4 vs = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
		vs.xyz /= vs.w;
		vec3 ws = (INV_VIEW_MATRIX * vec4(vs.xyz, 1.0)).xyz;
		u_scene = length(ws - v_cam_w) / ray_len_w;
	}

	vec3 dir_l = v_end_l - v_cam_l;
	vec3 inv_dl = vec3(
		abs(dir_l.x) > 1e-6 ? 1.0 / dir_l.x : 1e6,
		abs(dir_l.y) > 1e-6 ? 1.0 / dir_l.y : 1e6,
		abs(dir_l.z) > 1e-6 ? 1.0 / dir_l.z : 1e6
	);
	vec3 t0 = (vec3(-0.5) - v_cam_l) * inv_dl;
	vec3 t1 = (vec3(0.5) - v_cam_l) * inv_dl;
	vec3 tmn = min(t0, t1);
	vec3 tmx = max(t0, t1);
	float u_near = max(max(tmn.x, tmn.y), max(tmn.z, 0.0));
	float u_far = min(min(tmx.x, tmx.y), min(tmx.z, u_scene));
	if (u_far <= u_near) {
		discard;
	}

	int steps = n64_fx_quality <= 0 ? 4 : (n64_fx_quality == 1 ? 6 : 8);
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float du = (u_far - u_near) / float(steps);
	float world_scale_dt = du * ray_len_w;
	float path_dt = min(world_scale_dt, 0.14);
	vec3 accum = vec3(0.0);
	float trans = 1.0;

	vec3 cool_c = vec3(0.92, 0.93, 0.95);
	vec3 warm_c = vec3(0.32, 0.31, 0.31);
	vec3 soot_c = vec3(0.085, 0.082, 0.086);
	float v_head_in = smoothstep(0.0, 0.04, v_v_mid);
	float soot_fade = pow(clamp(1.0 - v_v_mid / 0.68, 0.0, 1.0), 1.45);
	float steam_fade = pow(clamp(1.0 - v_v_mid, 0.0, 1.0), 1.45);
	float v_tail_gate = smoothstep(0.95, 0.58, v_v_mid);
	float z_lo = v_v_mid < 0.05 ? -v_half_ratio * 1.02 : -v_half_ratio - 0.004;

	for (int i = 0; i < steps; i++) {
		if (trans < 0.04) {
			break;
		}
		float u = u_near + (float(i) + jitter) * du;
		vec3 pl = v_cam_l + dir_l * u;
		float cz = clamp(pl.z, -v_half_ratio, v_half_ratio);
		float end_cap = (pl.z >= z_lo && pl.z <= v_half_ratio + 0.004) ? 1.0 : 0.0;
		float s = clamp(0.5 * (pl.z / max(v_half_ratio, 0.01) + 1.0), 0.0, 1.0);
		float rad = mix(v_r0, v_r1, s);
		float cap_d = length(vec3(pl.xy * 2.0, (pl.z - cz) * 2.0)) / max(rad, 0.05);
		if (cap_d < 1.18 && end_cap > 0.5) {
			vec3 pw = v_cam_w + dir_w * u;
			float n1 = c_noise3(pw * 0.42 - vec3(0.0, TIME * 0.35, 0.0));
			float n2 = n64_fx_quality > 0 ? c_noise3(pw * 1.15 + vec3(4.2, -TIME * 0.70, 2.7)) : n1;
			float wisp = n1 * 0.68 + n2 * 0.32;
			float hot = mix(v_col.r, v_col.b, s);
			float base_a = mix(v_col.g, v_col.a, s);
			float soot_w = smoothstep(0.55, 0.92, hot);
			float radial = 1.0 - smoothstep(mix(0.18, 0.14, soot_w), mix(1.05, 1.02, soot_w), cap_d - (wisp - 0.5) * mix(0.28, 0.22, soot_w));
			float head_in = mix(v_head_in, 1.0, soot_w);
			float tail_out = mix(steam_fade, soot_fade, soot_w) * v_tail_gate;
			float widen_comp = 1.0 + v_v_mid * 1.65 * soot_w;
			float puff = mix(0.65 + 0.85 * wisp, 0.82 + 0.42 * smoothstep(0.15, 0.85, wisp), soot_w);
			float dens = radial * base_a * head_in * tail_out * puff;
			vec3 srgb = hot < 0.5
					? mix(cool_c, warm_c, clamp(hot * 2.0, 0.0, 1.0))
					: mix(warm_c, soot_c, clamp((hot - 0.5) * 2.0, 0.0, 1.0));
			float lit_top = clamp(0.76 + 0.24 * (n1 - 0.35), 0.45, 1.08);
			vec3 lin = pow(clamp(srgb, vec3(0.0), vec3(1.0)), vec3(2.2)) * lit_top;
			float step_s = (dens * mix(3.0, 4.15, soot_w) * max(path_dt, 0.08 * du)) / widen_comp;
			accum += trans * lin * (1.0 - exp(-step_s));
			trans *= exp(-step_s);
		}
	}

	float a = clamp((1.0 - trans) * dist_fade, 0.0, 1.0);
	if (a < 0.003) {
		discard;
	}
	ALBEDO = accum / max(1.0 - trans, 1e-4);
	ALPHA = a;
}
"""

const VOLUMETRIC_FIRE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled;
global uniform int n64_fx_quality;

uniform vec3 box_min = vec3(-1.0);
uniform vec3 box_max = vec3(1.0);
uniform int node_count = 0;
uniform int max_steps = 34;
uniform vec4 fire_nodes[16];
uniform vec4 fire_meta[16];
uniform vec3 flow_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 nozzle_right = vec3(1.0, 0.0, 0.0);
uniform vec3 nozzle_up = vec3(0.0, 1.0, 0.0);
uniform vec2 nozzle_aspect = vec2(1.0, 1.0);
uniform float burn_factor = 1.0;
uniform float smoke_factor = 1.0;
uniform float flame_reach = 0.42;
uniform float smoke_density = 1.85;
uniform float max_flame_m = 0.0;
uniform bool local_space = false;
uniform float noise_scale = 2.6;
uniform vec3 up_dir = vec3(0.0, 1.0, 0.0);
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

varying vec3 v_world_pos;
varying vec3 v_cam_w;
varying vec3 v_cam_l;
varying vec3 v_end_l;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3(vec3 p) {
	float v = 0.55 * noise3(p);
	p = p * 2.07 + vec3(13.1, 7.7, 5.3);
	v += 0.30 * noise3(p);
	p = p * 2.13 + vec3(3.9, 17.3, 11.1);
	v += 0.15 * noise3(p);
	return v;
}

vec3 blackbody(float t) {
	float h = clamp(t, 0.0, 1.25);
	vec3 c_red = vec3(1.35, 0.08, 0.005);
	vec3 c_org = vec3(3.40, 0.94, 0.06);
	vec3 c_yel = vec3(5.40, 3.65, 1.35);
	return h < 0.5 ? mix(c_red, c_org, h * 2.0) : mix(c_org, c_yel, clamp((h - 0.5) * 1.45, 0.0, 1.0));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_w = INV_VIEW_MATRIX[3].xyz;
	v_cam_l = (inverse(MODEL_MATRIX) * vec4(v_cam_w, 1.0)).xyz;
	v_end_l = VERTEX;
}

void fragment() {
	if (node_count < 2 || (burn_factor <= 0.005 && smoke_factor <= 0.005)) {
		discard;
	}
	vec3 dir_w = v_world_pos - v_cam_w;
	float ray_len_w = length(dir_w);
	if (ray_len_w < 1e-4) {
		discard;
	}
	vec3 b_sz = max(box_max - box_min, vec3(1e-4));
	vec3 cam_o = local_space ? (box_min + (v_cam_l + 0.5) * b_sz) : v_cam_w;
	vec3 end_p = local_space ? (box_min + (v_end_l + 0.5) * b_sz) : v_world_pos;
	vec3 rd_raw = end_p - cam_o;
	float rd_len = length(rd_raw);
	if (rd_len < 1e-4) {
		discard;
	}
	vec3 rd = rd_raw / rd_len;

	float raw_d = texture(depth_tex, SCREEN_UV).x;
	float t_scene = 1e6;
	if (raw_d > 0.00001) {
		vec4 view_s = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
		view_s.xyz /= view_s.w;
		vec3 world_s = (INV_VIEW_MATRIX * vec4(view_s.xyz, 1.0)).xyz;
		t_scene = (length(world_s - v_cam_w) / ray_len_w) * rd_len;
	}

	vec3 inv_rd = vec3(
		abs(rd.x) > 1e-6 ? 1.0 / rd.x : 1e6,
		abs(rd.y) > 1e-6 ? 1.0 / rd.y : 1e6,
		abs(rd.z) > 1e-6 ? 1.0 / rd.z : 1e6
	);
	vec3 t0 = (box_min - cam_o) * inv_rd;
	vec3 t1 = (box_max - cam_o) * inv_rd;
	vec3 tmin_v = min(t0, t1);
	vec3 tmax_v = max(t0, t1);
	float t_near = max(max(tmin_v.x, tmin_v.y), max(tmin_v.z, 0.05));
	float t_far = min(min(tmax_v.x, tmax_v.y), min(tmax_v.z, t_scene));
	if (t_far <= t_near) {
		discard;
	}

	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float t = min(t_far, t_near + 0.08 * jitter);

	vec3 accum = vec3(0.0);
	float trans = 1.0;
	int seg_n = min(node_count - 1, 15);
	float g_intensity = fire_meta[0].z;
	float wind_t = fire_meta[0].w;
	float max_aspect = max(nozzle_aspect.x, nozzle_aspect.y);
	int eff_max_steps = min(max_steps, n64_fx_quality <= 0 ? 14 : (n64_fx_quality == 1 ? 24 : 36));
	float min_substep = n64_fx_quality <= 0 ? 0.14 : (n64_fx_quality == 1 ? 0.09 : 0.06);
	float min_skip = n64_fx_quality <= 0 ? 0.24 : 0.16;

	for (int s = 0; s < 36; s++) {
		if (s >= eff_max_steps || t >= t_far || trans < 0.025) {
			break;
		}
		vec3 p = cam_o + rd * t;
		float best_d2 = 1e9;
		vec3 best_dp = vec3(0.0);
		float best_rad = 0.2;
		float best_temp = 0.0;
		float best_s = 1.0;
		vec3 best_tang = flow_dir;
		for (int i = 0; i < seg_n; i++) {
			vec3 a = fire_nodes[i].xyz;
			vec3 b = fire_nodes[i + 1].xyz;
			vec3 ab = b - a;
			float l2 = dot(ab, ab);
			float h = l2 > 1e-6 ? clamp(dot(p - a, ab) / l2, 0.0, 1.0) : 0.0;
			vec3 q = a + ab * h;
			vec3 dp = p - q;
			float d2 = dot(dp, dp);
			if (d2 < best_d2) {
				best_d2 = d2;
				best_dp = dp;
				best_rad = mix(fire_nodes[i].w, fire_nodes[i + 1].w, h);
				best_temp = mix(fire_meta[i].x, fire_meta[i + 1].x, h);
				best_s = mix(fire_meta[i].y, fire_meta[i + 1].y, h);
				best_tang = l2 > 1e-6 ? ab * inversesqrt(l2) : flow_dir;
			}
		}

		float dist = sqrt(best_d2);
		float outer_r = best_rad * mix(1.55 * max(max_aspect, 1.0), 1.55, smoothstep(0.05, 0.55, best_s));
		if (dist < outer_r) {
			float substep = min(clamp(best_rad * 0.32, min_substep, 0.24), max(t_far - t, 0.04));
			float u_r = dot(best_dp, nozzle_right) / max(nozzle_aspect.x * best_rad, 0.03);
			float v_r = dot(best_dp, nozzle_up) / max(nozzle_aspect.y * best_rad, 0.03);
			float nr_ellip = length(vec2(u_r, v_r));
			float nr_iso = dist / max(best_rad, 0.05);
			float nr = mix(nr_ellip, nr_iso, smoothstep(0.05, 0.50, best_s));
			float adv_spd = mix(4.5, 22.0, wind_t);
			vec3 np = p * noise_scale - best_tang * (TIME * adv_spd) - up_dir * (TIME * 2.6);
			float n = fbm3(np);
			float n_hi = n64_fx_quality > 0 ? noise3(np * 2.15 - best_tang * (TIME * adv_spd * 0.55)) : n;
			float turb = n * 0.66 + n_hi * 0.34;

			float phys_env = max_flame_m > 0.001 ? (1.0 - smoothstep(max_flame_m * 0.36, max_flame_m, length(p - fire_nodes[0].xyz))) : 1.0;
			float reach_env = (1.0 - smoothstep(flame_reach * 0.42, flame_reach, best_s)) * phys_env;
			float eff_temp = best_temp * burn_factor * reach_env;
			float flame_env = 1.0 - smoothstep(0.10, 0.90, nr - (turb - 0.46) * 0.78);
			float f_mask = eff_temp * flame_env * g_intensity;
			float f_dens = smoothstep(0.04, 0.58, f_mask);
			vec3 f_col = f_dens > 0.005 ? blackbody(f_mask * (1.28 + 0.55 * turb)) : vec3(0.0);

			// Tiny round incandescent embers swirling cleanly without cubic voxel squares.
			vec3 scell = floor(np * 4.3);
			vec3 sf = fract(np * 4.3);
			vec3 sj = vec3(hash31(scell + vec3(1.3, 4.1, 7.9)), hash31(scell + vec3(5.7, 2.3, 9.1)), hash31(scell + vec3(8.2, 6.4, 3.7)));
			float edist = length(sf - (vec3(0.22) + 0.56 * sj));
			float spk = smoothstep(0.15, 0.04, edist) * step(0.952, hash31(scell + 13.7))
					* smoothstep(0.16, 0.36, eff_temp) * (1.0 - smoothstep(0.75, 1.15, nr));
			f_col += vec3(5.2, 2.5, 0.55) * spk * g_intensity * burn_factor;

			float smoke_birth = mix(smoothstep(0.02, 0.22, best_s), smoothstep(0.0, 0.12, best_s), 1.0 - burn_factor);
			float smoke_die = 1.0 - smoothstep(0.68, 1.0, best_s);
			float soot_env = 1.0 - smoothstep(0.28, 1.24, nr - (turb - 0.44) * 0.68);
			float s_dens = soot_env * smoke_birth * smoke_die * (0.60 + 1.20 * turb) * g_intensity * smoke_factor * smoke_density;

			float inner_glow = exp(-nr * 2.0) * eff_temp * 1.55;
			float sky_top = clamp(0.65 + 0.35 * (turb - 0.35), 0.35, 1.0);
			vec3 soot_col = vec3(0.045, 0.045, 0.052) * sky_top + vec3(1.25, 0.38, 0.04) * inner_glow;

			float sigma_t = s_dens * 1.85 + f_dens * 1.25;
			vec3 step_em = f_col * (f_dens * 2.6 + spk * 0.70) + soot_col * (s_dens * 1.85);
			accum += trans * step_em * substep;
			trans *= exp(-sigma_t * substep);
			t += substep;
		} else {
			t += max(dist - outer_r * 0.85, min_skip);
		}
	}

	float a = clamp(1.0 - trans, 0.0, 1.0);
	if (a < 0.003) {
		discard;
	}
	ALBEDO = accum / max(a, 1e-4);
	ALPHA = a;
}
"""

const VOLUMETRIC_EXPLOSION_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled;
global uniform int n64_fx_quality;

uniform float age_t = 0.0;
uniform float seed_v = 1.0;
uniform float stretch = 0.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec3 v_world_pos;
varying vec3 v_cam_w;
varying vec3 v_cam_l;
varying vec3 v_end_l;
varying vec3 v_half_ext;

float ex_h31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float ex_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = ex_h31(i);
	float n100 = ex_h31(i + vec3(1, 0, 0));
	float n010 = ex_h31(i + vec3(0, 1, 0));
	float n110 = ex_h31(i + vec3(1, 1, 0));
	float n001 = ex_h31(i + vec3(0, 0, 1));
	float n101 = ex_h31(i + vec3(1, 0, 1));
	float n011 = ex_h31(i + vec3(0, 1, 1));
	float n111 = ex_h31(i + vec3(1, 1, 1));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float ex_fbm3(vec3 p) {
	float v = 0.56 * ex_noise3(p);
	p = p * 2.08 + vec3(11.3, 5.1, 9.7);
	v += 0.29 * ex_noise3(p);
	p = p * 2.11 + vec3(4.7, 15.9, 3.2);
	v += 0.15 * ex_noise3(p);
	return v;
}

float ex_smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

vec3 ex_blackbody(float t) {
	float h = clamp(t, 0.0, 1.45);
	vec3 c0 = vec3(0.48, 0.03, 0.003);
	vec3 c1 = vec3(1.90, 0.38, 0.015);
	vec3 c2 = vec3(3.15, 1.38, 0.14);
	return h < 0.5 ? mix(c0, c1, h * 2.0) : mix(c1, c2, clamp((h - 0.5) * 1.25, 0.0, 1.0));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_w = INV_VIEW_MATRIX[3].xyz;
	v_cam_l = (inverse(MODEL_MATRIX) * vec4(v_cam_w, 1.0)).xyz;
	v_end_l = VERTEX;
	v_half_ext = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	) * 0.5;
}

void fragment() {
	if (age_t >= 1.0) {
		discard;
	}
	vec3 dir_w = v_world_pos - v_cam_w;
	float ray_len_w = length(dir_w);
	if (ray_len_w < 1e-4) {
		discard;
	}
	vec3 cam_l = v_cam_l;
	vec3 dir_raw = v_end_l - cam_l;
	float ray_len = length(dir_raw);
	if (ray_len < 1e-4) {
		discard;
	}
	vec3 rd_l = dir_raw / ray_len;

	float t_scene = 1e6;
	float raw_d = texture(depth_tex, SCREEN_UV).x;
	if (raw_d > 0.00001) {
		vec4 vs = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
		vs.xyz /= vs.w;
		vec3 ws = (INV_VIEW_MATRIX * vec4(vs.xyz, 1.0)).xyz;
		t_scene = (length(ws - v_cam_w) / ray_len_w) * ray_len;
	}

	vec3 inv_rd = vec3(
		abs(rd_l.x) > 1e-6 ? 1.0 / rd_l.x : 1e6,
		abs(rd_l.y) > 1e-6 ? 1.0 / rd_l.y : 1e6,
		abs(rd_l.z) > 1e-6 ? 1.0 / rd_l.z : 1e6
	);
	vec3 t0 = (vec3(-0.5) - cam_l) * inv_rd;
	vec3 t1 = (vec3(0.5) - cam_l) * inv_rd;
	vec3 tmn = min(t0, t1);
	vec3 tmx = max(t0, t1);
	float t_near = max(max(tmn.x, tmn.y), max(tmn.z, 0.0));
	float t_far = min(min(tmx.x, tmx.y), min(tmx.z, t_scene));
	if (t_far <= t_near) {
		discard;
	}

	int steps = n64_fx_quality <= 0 ? 10 : (n64_fx_quality == 1 ? 16 : 24);
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float dt = (t_far - t_near) / float(steps);
	float w_dt = dt * (ray_len_w / ray_len);
	vec3 half_ext = v_half_ext;
	float ref_r = max(min(half_ext.x, half_ext.y), 0.15);

	vec3 accum = vec3(0.0);
	float trans = 1.0;
	float flash_fade = 1.0 - smoothstep(0.02, 0.22, age_t);
	float smoke_fade = 1.0 - smoothstep(0.58, 1.0, age_t);
	float st = clamp(stretch, 0.0, 1.0);

	// 3-lobe Hollywood fuel-air detonation: main core + leading crash-direction nose (-Z) + trailing crown (+Y/+Z)
	vec3 c_main = vec3(0.0, ref_r * (0.04 + 0.14 * age_t), -half_ext.z * 0.06 * st);
	float r_main = ref_r * 0.86;
	vec3 c_lead = vec3(0.07 * ref_r, ref_r * 0.04, -half_ext.z * (0.48 * st));
	float r_lead = ref_r * (0.58 + 0.10 * st);
	vec3 c_tail = vec3(-0.07 * ref_r, ref_r * (0.28 + 0.34 * age_t), half_ext.z * (0.36 * st));
	float r_tail = ref_r * (0.62 + 0.16 * age_t);

	for (int i = 0; i < steps; i++) {
		if (trans < 0.025) {
			break;
		}
		float t = t_near + (float(i) + jitter) * dt;
		vec3 p = cam_l + rd_l * t;
		vec3 pw = p * (half_ext * 2.0);
		float d0 = length(pw - c_main) / r_main;
		float d1 = length(pw - c_lead) / r_lead;
		float d2 = length(pw - c_tail) / r_tail;
		float r = ex_smin(ex_smin(d0, d1, 0.22), d2, 0.26);
		if (r < 1.22) {
			vec3 np = (pw / ref_r) * 2.55 + vec3(seed_v * 13.7, -age_t * 2.8, age_t * 1.6 * st + seed_v * 5.3);
			float n = ex_fbm3(np);
			float shell_r = r - (n - 0.44) * 0.82;
			float body = 1.0 - smoothstep(0.24, 0.96, shell_r);
			float core_hot = clamp(1.0 - r * 1.05, 0.0, 1.0);
			float fissure = clamp(1.0 - shell_r * 0.96, 0.0, 1.0) * smoothstep(0.40, 0.72, n);
			float temp = flash_fade * (1.25 * core_hot) + (1.0 - age_t * 0.78) * fissure * 1.25;
			float f_dens = body * smoothstep(0.20, 0.64, temp) * smoothstep(0.32, 0.72, n + 0.18 * flash_fade);
			vec3 f_col = f_dens > 0.004 ? ex_blackbody(temp * (0.92 + 0.58 * n)) : vec3(0.0);

			vec3 scell = floor(np * 3.8);
			vec3 sf = fract(np * 3.8);
			vec3 sj = vec3(ex_h31(scell + 1.1), ex_h31(scell + 4.7), ex_h31(scell + 8.3));
			float spk = smoothstep(0.16, 0.04, length(sf - (vec3(0.22) + 0.56 * sj)))
					* step(0.950, ex_h31(scell + 19.3)) * (1.0 - age_t) * body;
			f_col += vec3(3.6, 1.7, 0.35) * spk;

			float s_mask = clamp(1.0 - f_dens * 0.88, 0.12, 1.0);
			float s_dens = body * s_mask * smoke_fade * mix(0.35, 1.65, smoothstep(0.22, 0.78, n)) * (0.30 + 0.70 * smoothstep(0.04, 0.30, age_t));
			float sky_lit = clamp(0.62 + 0.38 * (p.y * 2.0), 0.20, 1.0);
			vec3 s_col = vec3(0.016, 0.014, 0.015) * sky_lit + vec3(0.24, 0.035, 0.003) * fissure * (1.0 - age_t) * 0.22;

			float sig_s = s_dens * 2.55;
			float sig_f = f_dens * 3.20;
			float sig_k = spk * 1.10;
			float sigma_t = sig_s + sig_f + sig_k;
			vec3 step_col = (f_col * (sig_f + sig_k * 1.40) + s_col * sig_s) / max(sigma_t, 1e-4);
			float step_a = 1.0 - exp(-sigma_t * w_dt);
			accum += trans * step_col * step_a;
			trans *= exp(-sigma_t * w_dt);
		}
	}

	float a = clamp(1.0 - trans, 0.0, 0.98);
	if (a < 0.003) {
		discard;
	}
	vec3 out_col = accum / max(a, 1e-4);
	out_col = out_col / (vec3(1.0) + out_col * 0.35);
	ALBEDO = out_col;
	ALPHA = a;
}
"""


class FirePlumeSim extends RefCounted:
	var pos := PackedVector3Array()
	var prev_pos := PackedVector3Array()
	var vel := PackedVector3Array()
	var temp := PackedFloat32Array()
	var rad := PackedFloat32Array()
	var s_frac := PackedFloat32Array()
	var count := 0
	var intensity := 0.0
	var step_acc := 0.0
	var flow_dir := Vector3.UP

	func _init() -> void:
		pos.resize(FIRE_VOL_NODES)
		prev_pos.resize(FIRE_VOL_NODES)
		vel.resize(FIRE_VOL_NODES)
		temp.resize(FIRE_VOL_NODES)
		rad.resize(FIRE_VOL_NODES)
		s_frac.resize(FIRE_VOL_NODES)

	func clear() -> void:
		count = 0
		intensity = 0.0
		step_acc = 0.0

	func _emit_parcel(p: Vector3, v: Vector3, r0: float, t0 := 0.96) -> void:
		var last := mini(count, FIRE_VOL_NODES - 1)
		for k in range(last, 1, -1):
			pos[k] = pos[k - 1]
			prev_pos[k] = prev_pos[k - 1]
			vel[k] = vel[k - 1]
			temp[k] = temp[k - 1]
			rad[k] = rad[k - 1]
		if count < FIRE_VOL_NODES:
			count += 1
		var w_idx := mini(1, count - 1)
		pos[w_idx] = p
		prev_pos[w_idx] = p
		vel[w_idx] = v
		temp[w_idx] = t0
		rad[w_idx] = r0

	func step_plume(dt: float, anchor: Vector3, launch_vel: Vector3, wind_target_vel: Vector3,
			buoy_scale: float, drag_rate: float, cool_rate: float, r0: float, r_max: float,
			burning: bool, rng: RandomNumberGenerator, clamp_fwd := Vector3.ZERO,
			max_fwd := 0.0, max_len := 0.0, grow_scale := 1.0, buoy_dir := Vector3.UP,
			crossflow_pow := 0.0) -> void:
		var dt_s := maxf(dt, 0.0)
		var has_clamp := clamp_fwd.length_squared() > 0.5
		var fwd_dir := clamp_fwd.normalized() if has_clamp else Vector3.ZERO
		var up_n := buoy_dir.normalized() if buoy_dir.length_squared() > 0.01 else Vector3.UP
		if launch_vel.length_squared() > 1e-4:
			flow_dir = launch_vel.normalized()
		if burning:
			intensity = minf(intensity + dt_s * 5.5, 1.0)
			if count == 0:
				pos[0] = anchor
				prev_pos[0] = anchor
				vel[0] = launch_vel
				temp[0] = 1.0
				rad[0] = r0
				count = 1
				var seed_base := launch_vel
				if has_clamp:
					var sb_f := seed_base.dot(fwd_dir)
					if sb_f > 0.0:
						seed_base -= fwd_dir * sb_f
				# Seed immediate downwind flame parcels on frame 1 so ignition is never empty.
				for s in range(3, 0, -1):
					var step_t := float(s) * 0.032
					var seed_dw := pow(clampf(0.14 * float(s), 0.0, 1.0), crossflow_pow) if crossflow_pow > 0.0 else 1.0
					var seed_v := seed_base.lerp(wind_target_vel, (1.0 - exp(-drag_rate * step_t)) * seed_dw) \
							+ up_n * (buoy_scale * step_t)
					var sp := anchor + seed_v * step_t
					if has_clamp:
						var fp_s := (sp - anchor).dot(fwd_dir)
						if fp_s > max_fwd:
							sp -= fwd_dir * (fp_s - max_fwd)
					_emit_parcel(sp, seed_v, minf(r_max, r0 + 0.04 * float(s) * grow_scale), 1.0 - 0.14 * float(s))
			pos[0] = anchor
			prev_pos[0] = anchor
			vel[0] = launch_vel
			temp[0] = 1.0
			rad[0] = r0
		else:
			intensity = maxf(intensity - dt_s * 1.4, 0.0)
			if intensity <= 0.01 or count < 2:
				clear()
				return

		var drag_k := 1.0 - exp(-drag_rate * dt_s)
		for k in range(1, count):
			prev_pos[k] = pos[k]
			var drag_w := pow(clampf(1.0 - temp[k], 0.0, 1.0), crossflow_pow) if crossflow_pow > 0.0 else 1.0
			vel[k] = vel[k].lerp(wind_target_vel, drag_k * drag_w)
			vel[k] += up_n * ((buoy_scale * temp[k] + 1.8 * (1.0 - temp[k])) * dt_s)
			pos[k] += vel[k] * dt_s
			if has_clamp:
				var fp := (pos[k] - anchor).dot(fwd_dir)
				if fp > max_fwd:
					pos[k] -= fwd_dir * (fp - max_fwd)
					var vf := vel[k].dot(fwd_dir)
					if vf > 0.0:
						vel[k] -= fwd_dir * vf
			if max_len > 0.0:
				var rel_l := pos[k] - anchor
				var dist_l := rel_l.length()
				if dist_l > max_len:
					pos[k] = anchor + rel_l * (max_len / dist_l)
					temp[k] = minf(temp[k], 0.05)
			temp[k] = maxf(0.0, temp[k] - cool_rate * dt_s)
			rad[k] = minf(r_max, rad[k] + dt_s * lerpf(0.75, 1.20, 1.0 - temp[k]) * grow_scale)

		if burning:
			step_acc += dt_s
			var far_enough := count >= 2 and pos[1].distance_squared_to(anchor) >= maxf(r0 * 0.55, 0.14) * maxf(r0 * 0.55, 0.14)
			if step_acc >= 0.024 or far_enough:
				step_acc = 0.0
				var j_lim := 0.45 if has_clamp else 0.9
				var j_vel := launch_vel + Vector3(rng.randf_range(-j_lim, j_lim), rng.randf_range(-0.35, 0.55 if has_clamp else 0.8), rng.randf_range(-j_lim, j_lim))
				if has_clamp:
					var jf := j_vel.dot(fwd_dir)
					if jf > 0.0:
						j_vel -= fwd_dir * jf
				_emit_parcel(anchor, j_vel, minf(r_max, r0 * 1.04), 0.97)
		var denom := float(maxi(count - 1, 1))
		for k in count:
			s_frac[k] = float(k) / denom


class ContrailTrack extends RefCounted:
	var pos := PackedVector3Array()
	var prev_pos := PackedVector3Array()
	var vel := PackedVector3Array()
	var age := PackedFloat32Array()
	var dur := PackedFloat32Array()
	var dist := PackedFloat32Array()
	var w0 := PackedFloat32Array()
	var w1 := PackedFloat32Array()
	var col := PackedColorArray()
	var start := 0
	var count := 0
	var step_age := 0.0
	var total_dist := 0.0
	var has_live := false
	var aspect := 1.0
	var local_anchor := Vector3.ZERO
	var live_pos := Vector3.ZERO
	var live_col := Color.WHITE
	var live_w0 := 0.4
	var live_w1 := 1.2
	var live_dur := 1.2
	var live_dist := 0.0

	func _init() -> void:
		pos.resize(CONTRAIL_MAX_PTS)
		prev_pos.resize(CONTRAIL_MAX_PTS)
		vel.resize(CONTRAIL_MAX_PTS)
		age.resize(CONTRAIL_MAX_PTS)
		dur.resize(CONTRAIL_MAX_PTS)
		dist.resize(CONTRAIL_MAX_PTS)
		w0.resize(CONTRAIL_MAX_PTS)
		w1.resize(CONTRAIL_MAX_PTS)
		col.resize(CONTRAIL_MAX_PTS)

	func clear() -> void:
		start = 0
		count = 0
		step_age = 0.0
		has_live = false

	func push_anchor(anchor: Vector3, v_emit: Vector3, c: Color, width0: float, width1: float, life: float,
			step_dist := CONTRAIL_STEP_DIST, step_time := CONTRAIL_STEP_TIME) -> void:
		if has_live and live_pos.distance_squared_to(anchor) > 35.0 * 35.0:
			clear()
		if not has_live:
			_append(anchor, v_emit, c, width0, width1, life, total_dist)
			live_pos = anchor
			live_col = c
			live_w0 = width0
			live_w1 = width1
			live_dur = life
			live_dist = total_dist
			has_live = true
			step_age = 0.0
			return
		var span := live_pos.distance_to(anchor)
		total_dist += span
		live_pos = anchor
		live_col = c
		live_w0 = width0
		live_w1 = width1
		live_dur = life
		live_dist = total_dist
		if count == 0:
			_append(anchor, v_emit, c, width0, width1, life, total_dist)
			step_age = 0.0
			return
		var newest := (start + count - 1) % CONTRAIL_MAX_PTS
		if pos[newest].distance_to(anchor) >= step_dist or step_age >= step_time:
			_append(anchor, v_emit, c, width0, width1, life, total_dist)
			step_age = 0.0

	func _append(p: Vector3, v_emit: Vector3, c: Color, width0: float, width1: float, life: float, dst: float) -> void:
		if count >= CONTRAIL_MAX_PTS:
			start = (start + 1) % CONTRAIL_MAX_PTS
			count -= 1
		var idx := (start + count) % CONTRAIL_MAX_PTS
		pos[idx] = p
		prev_pos[idx] = p
		vel[idx] = v_emit
		age[idx] = 0.0
		dur[idx] = life
		dist[idx] = dst
		w0[idx] = width0
		w1[idx] = width1
		col[idx] = c
		count += 1

	func step(dt: float) -> void:
		step_age += dt
		var drag := exp(-2.8 * dt)
		for k in count:
			var idx := (start + k) % CONTRAIL_MAX_PTS
			prev_pos[idx] = pos[idx]
			age[idx] += dt
			pos[idx] += vel[idx] * dt
			vel[idx] = vel[idx] * drag + Vector3.UP * (0.35 * dt)
		while count > 0 and age[start] >= dur[start]:
			start = (start + 1) % CONTRAIL_MAX_PTS
			count -= 1
		if count == 0:
			has_live = false


static var _pods := []                   # pod_data.json, same list as GameState.pods
static var _tube: ArrayMesh              # the PC cable, shared by all pods
static var _plasma_shader: Shader
static var _contrail_shader: Shader
static var _fire_vol_shader: Shader
static var _explosion_shader: Shader
static var _coupling_shader_shared: Shader
static var _fire_box_mesh: BoxMesh


static func prewarm_shaders() -> void:
	if _fire_box_mesh == null:
		_fire_box_mesh = BoxMesh.new()
		_fire_box_mesh.size = Vector3.ONE
	if _plasma_shader == null:
		_plasma_shader = Shader.new()
		_plasma_shader.code = VOLUMETRIC_EXHAUST_SHADER
	if _contrail_shader == null:
		_contrail_shader = Shader.new()
		_contrail_shader.code = VOLUMETRIC_CONTRAIL_SHADER
	if _fire_vol_shader == null:
		_fire_vol_shader = Shader.new()
		_fire_vol_shader.code = VOLUMETRIC_FIRE_SHADER
	if _explosion_shader == null:
		_explosion_shader = Shader.new()
		_explosion_shader.code = VOLUMETRIC_EXPLOSION_SHADER
	if _coupling_shader_shared == null:
		_coupling_shader_shared = Shader.new()
		_coupling_shader_shared.code = VOLUMETRIC_COUPLING_SHADER

var _lean := Node3D.new()                # carries the bank (tiltAngle)
var _origs: Array[OrigModel] = []       # pod model, cockpit model
var _turners: Array[Node3D] = []         # left engine, right engine, cockpit, second pair
var _pairs: Array = []                   # [second-pair turner, engine turner it follows]
var _pivots: Array[Vector3] = []         # part centre in _lean space
var _parent_xf: Array[Transform3D] = []  # turner parent space -> _lean space
var _parent_xf_inv: Array[Transform3D] = []
var _d: Array[Transform3D] = []          # this frame's motion per part, _lean space
var _exhausts: Array[Node3D] = []        # left, right (then R2, L2): light at the nozzle
var _ex_base: Array[Transform3D] = []
var _ex_parts: Array = []                # discs and cones: [node, OrigModel, index, side, cone, copies, mats, uv step]
var _side_p := Vector2.ZERO              # smoothed engine power L, R (0x330/0x334)
var _disc_mode := 0                      # 1 calm, 2 still (DISC_CALM / DISC_STILL)
var _rng := RandomNumberGenerator.new()  # the look's own: keeps the race's random sequence as it is
var _links: Array[Node3D] = []           # binder and cables, gone once an engine blows
var _cables: Array = []                  # [node, engine node, sx, sy, parent inverse, waving mesh]
var _binders: Array = []                 # [node, R-type engine, L-type engine, root to node parent]
var _binder_lights: Array[OmniLight3D] = []
var _coupling_shader: Shader
var _coupling_entries: Array[Dictionary] = []
var _cockpit_part: Node3D
var _ex_turner: Array[int] = []          # the turner each exhaust rides on
var _metal := StandardMaterial3D.new()
var _dark := StandardMaterial3D.new()
var _lights: Array[OmniLight3D] = []
var _light_side := PackedInt32Array()
var _ex_q: Array[float] = []
var _ex_rx: Array[float] = []
var _ex_ry: Array[float] = []
var _ex_shape: Array[Vector3] = []
var _ex_overhang: Array[float] = []
var _ex_cores: Array[MeshInstance3D] = []
var _ex_core_mats: Array[ShaderMaterial] = []
var _ex_core_entries: Array[Dictionary] = []
var _ex_has_custom_shape := false
var _trail_mi: MultiMeshInstance3D
var _trail_mat: ShaderMaterial
var _trails: Array[ContrailTrack] = []
var _fire_trails: Array[ContrailTrack] = []
var _trail_emit_cfg: Array[Dictionary] = []
var _fire_emit_cfg: Array[Dictionary] = []
var _trails_interp_driven := false
var _trail_buf := PackedFloat32Array()
var _trail_max_segs := 0
var _trail_active_tris := 0
var _last_trail_frame := -1
var _last_smoke_col := Color(0.92, 0.91, 0.89, 0.16)
var _tmp_pts := PackedVector3Array()
var _tmp_tang := PackedVector3Array()
var _tmp_hw := PackedFloat32Array()
var _tmp_v := PackedFloat32Array()
var _tmp_dist := PackedFloat32Array()
var _tmp_col := PackedColorArray()
var _fire_eng: Array[Node3D] = []        # left, right engine part (engineXfL, engineXfR)
var _eng_fx_mounts: Array[Node3D] = []   # orthonormal meter mounts following _d[side] with physics interpolation
var _scrape_eng: Array[Node3D] = []      # parts 1, 2: the edges the scrape sparks keep to
var _scrape_w := 2.0                     # race+0x1e64: shadow width ·0.0036
var _sparks: Array[OrigModel] = [null, null]   # parts 0x41 (wall), 0x42 (pod)
var _fire: Array = []                    # per side: legacy SMOK list (unused by _engine_fire)
var _fire_sims: Array[FirePlumeSim] = []
var _fire_boxes: Array[MeshInstance3D] = []
var _fire_mats: Array[ShaderMaterial] = []
var _fire_lights: Array[OmniLight3D] = []
var _hull_candidates: Array = [[], []]          # per side: Array of {pos, nrm, zone} in _eng_fx_mounts[side] space
var _hull_scales := PackedFloat32Array([0.95, 0.95])
var _hull_lens := PackedFloat32Array([3.2, 3.2])
var _hull_burn_mask := PackedInt32Array([0, 0])
var _hull_breaches: Array = [[], []]            # per side: Array of {zone, node, pos, nrm, sim, box, mat, active}
var _primary_fire_spots: Array = [{}, {}]         # per side: non-overlapping exterior hull anchor for primary engine fire
var _eng_cloned_mats: Array = [[], []]          # per side: lazy-cloned ShaderMaterials for localized hull Brandherde
var _flame: Dictionary = {}               # type-8 Smok from Sebulba's Taunt/Flamejet (metadata + SFX parity)
var _flame_sim: FirePlumeSim
var _flame_box: MeshInstance3D
var _flame_mat: ShaderMaterial
var _flame_light: OmniLight3D
var _flame_prev_pos := Vector3.ZERO
var _flame_has_prev := false
var _crash: Array = []                   # volumetric crash & trigger-203 fire+smoke plumes
var _explosions: Array = []              # active 3D volumetric explosion fireballs
var _last_live_vel := Vector3.ZERO       # last live world velocity (m/s) before respawn zeroing
var _was_dead := false
var _was_exploding := false
var _fireball: OrigModel                 # swrRace_SpawnEngineFireball 0x46e950 (model 318 hidden parity state)
var _fireball_slot := -1
var _fireball_basis := Basis.IDENTITY
var _fireball_pos := Vector3.ZERO
var _was_burning := PackedInt32Array([0, 0, 0, 0, 0, 0])
var _debris_emitted := PackedByteArray() # turner pieces already thrown since the last respawn
var _debris_was_dead := false
var _debris_bodies: Array[RigidBody3D] = []
var _debris_entries: Array[Dictionary] = []
var _hardcore_bodies: Array[RigidBody3D] = []
var _debris_burners: Array = []          # normal-mode burning debris controllers
var _hardcore_burners: Array = []        # Hardcore persistent wreckage + burn->smoke->extinguished controllers
var _fade := 1.0
var _t := 0.0
var _spin_ramp := 0.0
var _engine_angle := 0.0
var _cockpit_angle := 0.0
var _tilt_target := 0.0                  # tiltAngleTarget
var _tilt_rest := 0.0                    # rest of tiltAngle besides the target
var _engine_pitch := 0.0                 # 0x19b8
var _phase := Vector3.ZERO               # wobblePhase 0..2
var _amp := 1.0                          # 0x19ac
var _lag: Array[Basis] = []              # pod bases of the last frames (cockpit lag)
var _spring_pos := Vector3.ZERO          # 0x1e48, world, m
var _spring_vel := Vector3.ZERO          # 0x1e54
var _last_g := 0.0                       # 0x1e60
var _spring_on := false
var _slack := 2.5                        # cockpit swing limit, units
var _pilot := -1                         # code paths: a secret pod runs as its base racer
var _row := -1                           # the racer itself: pod_data, CABLE_ENDS, BINDER_END
var _puppet := -1                        # pilot model (pod_data 'puppet')
var _steer_v := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])  # spin, slots 0x2e, 0x2f, 0x20, 0x12, 0x23, 0x15
var _steer_nodes: Array = []             # [OrigModel, node index, angle, value, factor]
var eye: Node3D                          # cockpit camera position, moves with the cockpit
var rest_eye_local := Vector3.ZERO       # eye position in pod space at rest (Helmet-Cam anchor)
var _ego_hidden_meshes: Array[MeshInstance3D] = []
var _ego_hidden_active := false
var dust_half_w := 0.0
var dust_cockpit_z := -INF
var dust_bounds_cached := false
var _shadow_meshes: Array[GeometryInstance3D] = []
var _shadow_on := true
var _any_fire_trail_active := false
var _ex_parts_init := false
var _ex_parts_zeroed := false
var _trail_fire_grown := false
var _fire_nodes_tmp := []


func _ready() -> void:
	set_process(false)


func _sync_proc_active() -> void:
	var on := _hull_burn_mask[0] != 0 or _hull_burn_mask[1] != 0 \
			or _trails_interp_driven or _trail_active_tris > 0 or _any_fire_trail_active \
			or (_flame_box != null and _flame_box.visible)
	if not on:
		for fb: MeshInstance3D in _fire_boxes:
			if fb != null and fb.visible:
				on = true
				break
	if not on:
		for hb_list: Array in _hull_breaches:
			for b: Dictionary in hb_list:
				var bx := b.box as MeshInstance3D
				if bx != null and bx.visible:
					on = true
					break
			if on:
				break
	set_process(on)


func _init() -> void:
	add_child(_lean)
	_metal.albedo_color = METAL
	_metal.metallic = 0.0
	_metal.roughness = 1.0
	_metal.metallic_specular = 0.0
	_dark.albedo_color = DARK
	_dark.metallic = 0.0
	_dark.roughness = 1.0
	_dark.metallic_specular = 0.0


## Builds the pod of pilot i (index into PodStats.all() and GameState.pods).
func setup(i: int) -> void:
	if _pods.is_empty() and FileAccess.file_exists(DataPaths.path("pod_data.json")):
		_pods = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("pod_data.json")))
	var pd: Dictionary = _pods[i] if i >= 0 and i < _pods.size() else {}
	_row = i
	_pilot = int(pd.get("base", i))
	if _pilot >= 0 and _pilot < COCKPIT_Y.size():
		_slack = absf(COCKPIT_Y[_pilot]) * 0.5
	_puppet = int(pd.get("puppet", -1))
	if not _build_original(int(pd.get("pod", -1)), int(pd.get("alt", -1))):
		_build_placeholder()
	_debris_emitted.resize(_turners.size())
	_cache_perf_refs()


func _cache_perf_refs() -> void:
	var eng_max_x := 0.0
	for side_i in _fire_eng.size():
		var eng_node: Node3D = _fire_eng[side_i]
		if eng_node != null and eng_node.visible:
			var ebox := _box(eng_node, _lean)
			eng_max_x = maxf(eng_max_x, maxf(absf(ebox.position.x), absf(ebox.end.x)))
	dust_half_w = clampf(eng_max_x * 1.04, 1.35, 4.8) if eng_max_x > 0.6 else 0.0
	if _cockpit_part != null:
		var cbox := _box(_cockpit_part, _lean)
		dust_cockpit_z = cbox.get_center().z + cbox.size.z * 0.22
	else:
		dust_cockpit_z = -INF
	dust_bounds_cached = true
	_shadow_meshes.clear()
	_collect_shadow_meshes(self)
	_shadow_on = true


func _collect_shadow_meshes(n: Node) -> void:
	for child in n.get_children():
		if child is GeometryInstance3D:
			var gi := child as GeometryInstance3D
			if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				_shadow_meshes.append(gi)
		_collect_shadow_meshes(child)


static func _load(id: int) -> OrigModel:
	if not OrigModel.model_exists(id):
		return null
	var m := OrigModel.new()
	if m.load_model(id):
		return m
	m.free()
	return null


# Pod model (frame, cables) with the alt model's engines and cockpit grafted in.
func _build_original(id: int, alt: int) -> bool:
	var m := _load(id)
	if m == null or m.part(1) == null or m.part(2) == null:
		if m:
			m.free()
		return false
	for k in [62, 63, 64]:                 # baked shadows: the sun casts real ones
		if m.part(k):
			m.part(k).visible = false
	var holder := Node3D.new()
	_lean.add_child(holder)
	holder.add_child(m)
	_origs.append(m)
	var a_m := _load(alt)
	if a_m:
		m.graft(a_m)
		holder.add_child(a_m)            # stays in the tree: it animates the grafted nodes
		_origs.append(a_m)
	var cockpit: Node3D = m.part(5) if m.part(5) else Node3D.new()
	m.fill_shared_engines()
	# 1:1 as in the original: SpawnRacer puts the model root on the pod with no scale.
	var engines: Array[Node3D] = [m.part(1), m.part(2)]
	if _box(engines[0], self).get_center().x > _box(engines[1], self).get_center().x:
		engines.reverse()
	var a := _box(engines[0], self)
	var c := _box(engines[1], self)
	# the flames are the model's own cones; an engine without one has none, as in the original
	for i in 2:
		_flame_at(engines[i], i)
	for e in engines:
		_add_turner(e)
	_add_turner(cockpit)
	_add_eye(cockpit, _puppet)
	var quad: Array[Node3D] = []             # R, L, R2, L2 when there is a second pair
	if m.part(3) and m.part(4):
		quad = [m.part(1), m.part(2), m.part(3), m.part(4)]
		for k in 2:
			_pairs.append([_turners.size(), engines.find(quad[k])])
			_flame_at(quad[k + 2], _turners.size())
			_add_turner(quad[k + 2])
	_cockpit_part = m.part(5)
	_collect_exhaust(m)
	_hide_stray_exhaust_sprites()
	_fire_eng = [engines[0], engines[1]]
	_eng_fx_mounts.clear()
	for s_idx in 2:
		var mnt := Node3D.new()
		mnt.name = "EngineFxMount%d" % s_idx
		_lean.add_child(mnt)
		_eng_fx_mounts.append(mnt)
		_sample_engine_hull(s_idx, _fire_eng[s_idx])
	_scrape_eng = [m.part(1), m.part(2)]
	if _pilot == 14:
		_scrape_w = 3.0
	elif m.part(62):                         # 0x4762b5: the first shadow mesh's width
		var sm := m.part(62).find_children("*", "MeshInstance3D", true, false)
		if not sm.is_empty():
			_scrape_w = (sm[0] as MeshInstance3D).get_aabb().size.x * 0.0036
	for k in [10, 11, 12, 13]:
		var n := m.part(k)
		if n:
			if _pilot == ONE_PIECE:
				n.visible = false
				continue
			_links.append(n)
			# parts 10-13 hang between the cockpit and engine part k - 9 (R, L, R2, L2)
			if _cockpit_part and m.part(k - 9) and _row >= 0 and _row < CABLE_ENDS.size():
				var mi: MeshInstance3D = null
				if k < 12:
					mi = n.find_children("*", "MeshInstance3D", true, false).front()
					if mi:
						var mat := mi.mesh.surface_get_material(0)
						# The cabling uses an all-black source material; OrigModel marks such
						# materials unlit_white and would draw the race cables white. The
						# hangar already cleared this flag for its generated tubes.
						if mat is ShaderMaterial:
							(mat as ShaderMaterial).set_shader_parameter("unlit_white", false)
						mi.mesh = _cable_tube()
						mi.set_surface_override_material(0, mat)
				_cables.append([n, m.part(k - 9), 1.0 if k % 2 == 0 else -1.0, 1.0 if k < 12 else -1.0,
						_rel(n.get_parent(), m._root).affine_inverse(), mi])
	if _pilot >= 0 and _pilot < STEER_PARTS.size():
		# a grafted part (pilot 0's cockpit flaps 46/47) is driven by the model it came from
		for e: Array in STEER_PARTS[_pilot]:
			var n := m.part(e[0])
			for o in _origs:
				var j := o.nodes.find(n) if n else -1
				if j >= 0:
					_steer_nodes.append([o, j, e[1], e[2], e[3]])
					break
	if _pilot == ONE_PIECE:
		return true
	if _row >= 0 and _row < BINDER_END.size():
		# two engines: binder 1 R–L; four: binder 2 R–L2 and binder 1 R2–L, crossing (0x4717b3)
		var pairs := [[m.part(1), m.part(4)], [m.part(3), m.part(2)]] if not quad.is_empty() \
				else [[m.part(1), m.part(2)]]
		for p: Array in pairs:
			var b := Node3D.new()
			m.add_child(b)
			var beam := _binder_model(b)
			beam._root.transform = Transform3D.IDENTITY   # _place_binders works in original units
			for mi: GeometryInstance3D in beam.find_children("*", "GeometryInstance3D", true, false):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_links.append(b)
			_binders.append([b, p[0], p[1], _rel(m._root, m)])
		return true
	if not quad.is_empty():
		for p in [[quad[0], quad[3]], [quad[2], quad[1]]]:
			_links.append(_binder_between(_box(p[0], self), _box(p[1], self)))
		return true
	# our binder glow between the engine fronts
	var binder := BoxMesh.new()
	binder.size = Vector3(maxf(c.position.x - a.end.x, 0.2), 0.02, 0.13)
	var z := minf(a.position.z, c.position.z) + 0.25 * minf(a.size.z, c.size.z)
	_links.append(_binder(binder, Vector3((a.end.x + c.position.x) * 0.5, (a.get_center().y + c.get_center().y) * 0.5, z)))
	return true


func _build_placeholder() -> void:
	for side in [-1.0, 1.0]:
		var x: float = ENGINE_X * side
		var engine := Node3D.new()
		engine.position = Vector3(x, 0, ENGINE_Z)
		_lean.add_child(engine)
		var body := CylinderMesh.new()
		body.top_radius = 0.75
		body.bottom_radius = 0.6
		body.height = 6.0
		_part(engine, body, _metal, Vector3.ZERO, Vector3(-90, 0, 0))
		var intake := CylinderMesh.new()
		intake.top_radius = 0.9
		intake.bottom_radius = 0.75
		intake.height = 0.8
		_part(engine, intake, _dark, Vector3(0, 0, -3.2), Vector3(-90, 0, 0))
		var fin := BoxMesh.new()
		fin.size = Vector3(0.1, 1.4, 2.0)
		_part(engine, fin, _metal, Vector3(0, 0.9, 1.8), Vector3.ZERO)
		_add_exhaust(Transform3D(Basis.IDENTITY, Vector3(x, 0, ENGINE_Z + 3.0)), 1.0, 0 if side < 0.0 else 1)
		_add_turner(engine)

		# Control cable from engine to cockpit.
		var from := Vector3(x * 0.95, 0, ENGINE_Z + 3.0)
		var to := Vector3(0.6 * side, 0.1, 1.2)
		var cable := CylinderMesh.new()
		cable.top_radius = 0.05
		cable.bottom_radius = 0.05
		cable.height = from.distance_to(to)
		var c := MeshInstance3D.new()
		c.mesh = cable
		c.material_override = _dark
		_lean.add_child(c)
		c.transform = Transform3D(Basis.looking_at(to - from, Vector3.UP) * Basis(Vector3.RIGHT, PI / 2), (from + to) * 0.5)
		_links.append(c)

	var binder := BoxMesh.new()
	binder.size = Vector3(ENGINE_X * 2.0 - 1.4, 0.06, 0.5)
	_links.append(_binder(binder, Vector3(0, 0.1, ENGINE_Z - 0.5)))

	var cockpit_node := Node3D.new()
	cockpit_node.position = Vector3(0, 0, 2.0)
	_lean.add_child(cockpit_node)
	var cockpit := CapsuleMesh.new()
	cockpit.radius = 0.7
	cockpit.height = 3.2
	_part(cockpit_node, cockpit, _metal, Vector3(0, -0.1, 0), Vector3(-90, 0, 0))
	var seat := SphereMesh.new()
	seat.radius = 0.45
	seat.height = 0.7
	_part(cockpit_node, seat, _dark, Vector3(0, 0.45, 0.3), Vector3.ZERO)
	_add_turner(cockpit_node)
	eye = Node3D.new()
	eye.position = Vector3(0, 0.9, 0.3)
	_turners[2].add_child(eye)


# The original's flame per engine is the cone part 29 (L) or 43 (R) behind the nozzle disc 28
# or 42, driven by _exhaust. Measures exact 64-bin angular silhouettes per nozzle component.
func _flame_at(e: Node3D, turner: int) -> bool:
	var cone := e.find_child("part29", true, false) as Node3D
	if cone == null:
		cone = e.find_child("part43", true, false) as Node3D
	if cone == null:
		return false
	var disc := e.find_child("part28" if cone.name == "part29" else "part42", true, false) as Node3D
	var cx := _rel(cone, _lean)
	var cb := _box(cone, cone, true)
	var back := -cx.basis.y.normalized()
	var up := cx.basis.z.normalized()
	var right := up.cross(back).normalized()
	var origin := cx * Vector3(cb.get_center().x, cb.end.y, cb.get_center().z)
	var extra_cones: Array[MeshInstance3D] = []
	for node: Node in e.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null and mi.mesh != null and not _is_exhaust_node(mi) and _shown(mi, _lean) and _has_tex_id(mi, [116]):
			extra_cones.append(mi)
	var comps := _extract_nozzle_components(cone, _lean, origin, right, up, back, extra_cones)
	var rx := 0.14
	var ry := 0.14
	var noz_shape := Vector3(2.0, 0.24, 0.24)
	if not comps.is_empty():
		if comps.size() == 1 and float((comps[0].shape as Vector3).x) >= 3.5:
			var c0: Dictionary = comps[0]
			c0.shape = Vector3(6.0, 0.72, 0.68)
		var omin_x := INF
		var omax_x := -INF
		var omin_y := INF
		var omax_y := -INF
		for c: Dictionary in comps:
			var off: Vector3 = c.offset
			omin_x = minf(omin_x, off.x - float(c.rx))
			omax_x = maxf(omax_x, off.x + float(c.rx))
			omin_y = minf(omin_y, off.y - float(c.ry))
			omax_y = maxf(omax_y, off.y + float(c.ry))
			var sh: Vector3 = c.shape
			if comps.size() > 1 or float(c.star_mod) >= 0.25 or sh.x >= 2.8:
				_ex_has_custom_shape = true
		rx = clampf((omax_x - omin_x) * 0.5, 0.10, 2.80)
		ry = clampf((omax_y - omin_y) * 0.5, 0.10, 2.80)
		noz_shape = comps[0].shape
	else:
		var aperture := _measure_nozzle_bounds(cone, _lean, origin, right, up)
		if not aperture.valid:
			aperture = _measure_nozzle_bounds(disc, _lean, origin, right, up)
		rx = clampf(float(aperture.rx), 0.14, 1.35) if aperture.valid else maxf(cb.size.x * cx.basis.x.length() * 0.5, 0.14)
		ry = clampf(float(aperture.ry), 0.14, 1.35) if aperture.valid else maxf(cb.size.z * cx.basis.z.length() * 0.5, 0.14)
		noz_shape = aperture.shape if aperture.valid else Vector3(2.0, 0.24, 0.24)
	var r := sqrt(rx * ry)
	cone.visible = false   # kept out of the hitbox fit (Pod) and overhang measure; _exhaust shows it
	var overhang := _rear_overhang(e, origin, back)
	if comps.size() > 1:
		for c: Dictionary in comps:
			var c_off: Vector3 = c.offset
			var c_ctr := origin + right * c_off.x + up * c_off.y + back * c_off.z
			var r_cyl := maxf(float(c.rx), float(c.ry)) * 1.45
			var loc_ov := _comp_pipe_overhang(e, c_ctr, right, up, back, r_cyl)
			if loc_ov > 0.12:
				c.offset = c_off + Vector3(0.0, 0.0, loc_ov)
				c["overhang"] = 0.0
			else:
				c["overhang"] = loc_ov
	for c: Dictionary in comps:
		var sh: Vector3 = c.shape
		if sh.x < 3.5:
			var c_off: Vector3 = c.offset
			var c_ctr := origin + right * c_off.x + up * c_off.y + back * c_off.z
			var plug := _measure_nozzle_plug(e, c_ctr, right, up, back, float(c.rx), float(c.ry))
			c["ring_inner"] = float(plug.ring_inner)
			c["plug_len"] = float(plug.plug_len)
		else:
			c["ring_inner"] = 0.0
			c["plug_len"] = 0.0
	var q := clampf(r / 0.52, 0.1, 2.5)
	var light_z := clampf(maxf(minf(q, 1.6), overhang + 0.45), 0.35, 4.0)
	_add_exhaust(Transform3D(Basis(right, up, back), origin),
			q, 0 if cone.name == "part29" else 1, turner, light_z, overhang, rx, ry, noz_shape, comps)
	return true


static func _default_nozzle_prof() -> PackedFloat32Array:
	var prof := PackedFloat32Array()
	prof.resize(64)
	prof.fill(1.0)
	return prof


static func _extract_nozzle_components(cone: Node3D, lean_node: Node3D, origin: Vector3,
		right: Vector3, up: Vector3, back: Vector3, extra_cones: Array[MeshInstance3D] = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cone == null and extra_cones.is_empty():
		return out
	var all: Array[Node] = cone.find_children("*", "MeshInstance3D", true, false) if cone != null else []
	if cone is MeshInstance3D:
		all.append(cone)
	for ec: MeshInstance3D in extra_cones:
		if not all.has(ec):
			all.append(ec)
	var tris: Array = []
	for node: Node in all:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf := _rel(mi, lean_node)
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices_var = arrays[Mesh.ARRAY_INDEX]
			if indices_var is PackedInt32Array and not (indices_var as PackedInt32Array).is_empty():
				var idxs := indices_var as PackedInt32Array
				for t in range(0, idxs.size() - 2, 3):
					var tri: Array[Vector3] = []
					for j in 3:
						var dp := (xf * verts[idxs[t + j]]) - origin
						tri.append(Vector3(dp.dot(right), dp.dot(up), dp.dot(back)))
					tris.append(tri)
			else:
				for t in range(0, verts.size() - 2, 3):
					var tri: Array[Vector3] = []
					for j in 3:
						var dp := (xf * verts[t + j]) - origin
						tri.append(Vector3(dp.dot(right), dp.dot(up), dp.dot(back)))
					tris.append(tri)
	if tris.is_empty():
		return out
	var v2t := {}
	for ti in tris.size():
		var tri: Array = tris[ti]
		for v: Vector3 in tri:
			var qk := Vector3i(roundi(v.x * 200.0), roundi(v.y * 200.0), roundi(v.z * 200.0))
			if not v2t.has(qk):
				v2t[qk] = []
			(v2t[qk] as Array).append(ti)
	var seen := PackedByteArray()
	seen.resize(tris.size())
	var comps: Array = []
	for ti in tris.size():
		if seen[ti] != 0:
			continue
		var comp: Array[int] = []
		var stack: Array[int] = [ti]
		while not stack.is_empty():
			var cur: int = stack.pop_back()
			if seen[cur] != 0:
				continue
			seen[cur] = 1
			comp.append(cur)
			for v: Vector3 in (tris[cur] as Array):
				var qk := Vector3i(roundi(v.x * 200.0), roundi(v.y * 200.0), roundi(v.z * 200.0))
				for nb: int in (v2t[qk] as Array):
					if seen[nb] == 0:
						stack.append(nb)
		comps.append(comp)
	for comp_idx in comps:
		var comp_tris := comp_idx as Array[int]
		var min_z := INF
		var max_z := -INF
		for ti in comp_tris:
			for v: Vector3 in (tris[ti] as Array):
				min_z = minf(min_z, v.z)
				max_z = maxf(max_z, v.z)
		var comp_len := maxf(max_z - min_z, 0.22)
		var z_cut := min_z + maxf(comp_len * 0.08, 0.02)
		var mouth_pts := PackedVector2Array()
		for ti in comp_tris:
			for v: Vector3 in (tris[ti] as Array):
				if v.z <= z_cut:
					mouth_pts.append(Vector2(v.x, v.y))
		if mouth_pts.size() < 3:
			mouth_pts.clear()
			for ti in comp_tris:
				for v: Vector3 in (tris[ti] as Array):
					mouth_pts.append(Vector2(v.x, v.y))
		var min_x := INF
		var max_x := -INF
		var min_y := INF
		var max_y := -INF
		for mp: Vector2 in mouth_pts:
			min_x = minf(min_x, mp.x)
			max_x = maxf(max_x, mp.x)
			min_y = minf(min_y, mp.y)
			max_y = maxf(max_y, mp.y)
		var cx_l := (min_x + max_x) * 0.5
		var cy_l := (min_y + max_y) * 0.5
		var rx := maxf((max_x - min_x) * 0.5, 0.06)
		var ry := maxf((max_y - min_y) * 0.5, 0.06)
		var u_pts := PackedVector2Array()
		var min_mouth_r := 999.0
		for mp: Vector2 in mouth_pts:
			var uv := Vector2((mp.x - cx_l) / rx, (mp.y - cy_l) / ry)
			u_pts.append(uv)
			var ul := uv.length()
			if ul > 0.15:
				min_mouth_r = minf(min_mouth_r, ul)
		if min_mouth_r > 10.0:
			min_mouth_r = 0.85
		var edges: Array = []
		for ti in comp_tris:
			var in_m := PackedVector2Array()
			for v: Vector3 in (tris[ti] as Array):
				if v.z <= z_cut:
					in_m.append(Vector2((v.x - cx_l) / rx, (v.y - cy_l) / ry))
			if in_m.size() >= 2:
				var pair_idx := [[0, 1], [1, 2], [2, 0]] if in_m.size() == 3 else [[0, 1]]
				for pr: Array in pair_idx:
					var a := in_m[int(pr[0])]
					var b := in_m[int(pr[1])]
					if minf(a.length(), b.length()) > 0.15 and a.distance_to(b) > 0.02:
						edges.append([a, b])
		var prof := PackedFloat32Array()
		prof.resize(64)
		var bin_w := TAU / 64.0
		var pmin := INF
		var pmax := -INF
		for k in 64:
			var th := -PI + (float(k) + 0.5) * bin_w
			var best_t := -1.0
			for ray_off in [0.0, -0.35 * bin_w, 0.35 * bin_w]:
				var rth := th + float(ray_off)
				var dx := cos(rth)
				var dy := sin(rth)
				for ed: Array in edges:
					var a: Vector2 = ed[0]
					var b: Vector2 = ed[1]
					var ex_v := b.x - a.x
					var ey_v := b.y - a.y
					var denom := dx * ey_v - dy * ex_v
					if absf(denom) > 1e-6:
						var t_hit := (a.x * ey_v - a.y * ex_v) / denom
						var u_hit := (a.x * dy - a.y * dx) / denom
						if u_hit >= -0.02 and u_hit <= 1.02 and t_hit > 0.08:
							best_t = maxf(best_t, t_hit)
			for uv_pt: Vector2 in u_pts:
				var ul := uv_pt.length()
				if ul > 0.15 and absf(wrapf(uv_pt.angle() - th, -PI, PI)) <= bin_w * 0.55:
					if best_t > 0.0:
						best_t = maxf(best_t, ul)
			var val := clampf(best_t if best_t > 0.0 else clampf(min_mouth_r, 0.24, 0.92), 0.22, 1.48)
			prof[k] = val
			pmin = minf(pmin, val)
			pmax = maxf(pmax, val)
		var star_mod := 1.0 - pmin / maxf(pmax, 0.01)
		var asp := maxf(rx, ry) / maxf(minf(rx, ry), 0.02)
		var shape := Vector3(2.0, 0.24, 0.24)
		if asp >= 1.45 or pmax >= 1.24:
			shape = Vector3(4.6, 0.56 if rx >= ry else 0.34, 0.56 if ry > rx else 0.34)
		elif star_mod >= 0.25:
			shape = Vector3(2.0, 0.58, 0.58)
		out.append({
			offset = Vector3(cx_l, cy_l, min_z),
			rx = clampf(rx, 0.08, 2.80),
			ry = clampf(ry, 0.08, 2.80),
			len = comp_len,
			shape = shape,
			prof = prof,
			star_mod = star_mod,
		})
	return out


static func _measure_nozzle_bounds(src: Node3D, lean_node: Node3D, origin: Vector3, right: Vector3, up: Vector3) -> Dictionary:
	if src == null:
		return {valid = false, rx = 0.0, ry = 0.0, shape = Vector3(2.0, 0.24, 0.24)}
	var all: Array[Node] = src.find_children("*", "MeshInstance3D", true, false)
	if src is MeshInstance3D:
		all.append(src)
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	var pts := PackedVector2Array()
	for node: Node in all:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf := _rel(mi, lean_node)
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				var dp := (xf * v) - origin
				var px := dp.dot(right)
				var py := dp.dot(up)
				min_x = minf(min_x, px)
				max_x = maxf(max_x, px)
				min_y = minf(min_y, py)
				max_y = maxf(max_y, py)
				pts.append(Vector2(px, py))
	if max_x <= min_x or max_y <= min_y:
		return {valid = false, rx = 0.0, ry = 0.0, shape = Vector3(2.0, 0.24, 0.24)}
	var cx := (min_x + max_x) * 0.5
	var cy := (min_y + max_y) * 0.5
	var rx := (max_x - min_x) * 0.5
	var ry := (max_y - min_y) * 0.5
	var outer_n := 0
	var corner_n := 0
	for p: Vector2 in pts:
		var nx := absf(p.x - cx) / maxf(rx, 0.02)
		var ny := absf(p.y - cy) / maxf(ry, 0.02)
		if maxf(nx, ny) >= 0.55:
			outer_n += 1
			if nx >= 0.60 and ny >= 0.60:
				corner_n += 1
	var corner_ratio := float(corner_n) / float(maxi(outer_n, 1))
	var asp := maxf(rx, ry) / maxf(minf(rx, ry), 0.02)
	var shape := Vector3(2.0, 0.24, 0.24)
	if asp >= 1.45 or corner_ratio >= 0.16:
		var box_t := clampf((asp - 1.2) * 0.55 + corner_ratio * 1.4, 0.0, 1.0)
		var p_exp := lerpf(2.8, 5.2, box_t)
		var keep_w := lerpf(0.42, 0.60, clampf((asp - 1.25) * 0.45, 0.0, 1.0)) if rx >= ry else 0.40
		var keep_h := lerpf(0.42, 0.60, clampf((asp - 1.25) * 0.45, 0.0, 1.0)) if ry > rx else 0.40
		shape = Vector3(p_exp, keep_w, keep_h)
	return {valid = true, rx = rx, ry = ry, shape = shape}


func _rear_overhang(e: Node3D, origin: Vector3, back: Vector3) -> float:
	var max_proj := 0.0
	var all: Array[Node] = e.find_children("*", "MeshInstance3D", true, false)
	if e is MeshInstance3D:
		all.append(e)
	for mi: MeshInstance3D in all:
		if mi.mesh == null or _is_exhaust_mesh(mi) or not _shown(mi, _lean):
			continue
		var xf := _rel(mi, _lean)
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				max_proj = maxf(max_proj, ((xf * v) - origin).dot(back))
	return max_proj


func _comp_pipe_overhang(e: Node3D, c_center: Vector3, right: Vector3, up: Vector3, back: Vector3, r_cyl: float) -> float:
	var max_proj := 0.0
	var all: Array[Node] = e.find_children("*", "MeshInstance3D", true, false)
	if e is MeshInstance3D:
		all.append(e)
	for node: Node in all:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null or _is_exhaust_mesh(mi) or not _shown(mi, _lean):
			continue
		var xf := _rel(mi, _lean)
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				var dp := (xf * v) - c_center
				if Vector2(dp.dot(right), dp.dot(up)).length() <= r_cyl:
					max_proj = maxf(max_proj, dp.dot(back))
	return max_proj


static func _ray_max_z_at(tris: Array, px: float, py: float) -> float:
	var best_z := -999.0
	for tri: Array in tris:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var v0x := c.x - a.x
		var v0y := c.y - a.y
		var v1x := b.x - a.x
		var v1y := b.y - a.y
		var v2x := px - a.x
		var v2y := py - a.y
		var den := v0x * v1y - v1x * v0y
		if absf(den) < 1e-8:
			continue
		var u := (v2x * v1y - v1x * v2y) / den
		var v := (v0x * v2y - v2x * v0y) / den
		if u >= -1e-4 and v >= -1e-4 and (u + v) <= 1.0001:
			var zh := (1.0 - u - v) * a.z + v * b.z + u * c.z
			if zh > best_z:
				best_z = zh
	return best_z


func _measure_nozzle_plug(e: Node3D, c_center: Vector3, right: Vector3, up: Vector3, back: Vector3,
		rx: float, ry: float) -> Dictionary:
	var all: Array[Node] = e.find_children("*", "MeshInstance3D", true, false)
	if e is MeshInstance3D:
		all.append(e)
	var lim_x := rx * 1.15
	var lim_y := ry * 1.15
	var tris: Array = []
	for node: Node in all:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null or _is_exhaust_mesh(mi) or not _shown(mi, _lean):
			continue
		var xf := _rel(mi, _lean)
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx_var = arrays[Mesh.ARRAY_INDEX]
			var has_idx := idx_var is PackedInt32Array and not (idx_var as PackedInt32Array).is_empty()
			var tri_n := ((idx_var as PackedInt32Array).size() if has_idx else verts.size()) / 3
			for ti in tri_n:
				var i0 := (idx_var as PackedInt32Array)[ti * 3 + 0] if has_idx else (ti * 3 + 0)
				var i1 := (idx_var as PackedInt32Array)[ti * 3 + 1] if has_idx else (ti * 3 + 1)
				var i2 := (idx_var as PackedInt32Array)[ti * 3 + 2] if has_idx else (ti * 3 + 2)
				var d0 := (xf * verts[i0]) - c_center
				var d1 := (xf * verts[i1]) - c_center
				var d2 := (xf * verts[i2]) - c_center
				var p0 := Vector3(d0.dot(right), d0.dot(up), d0.dot(back))
				var p1 := Vector3(d1.dot(right), d1.dot(up), d1.dot(back))
				var p2 := Vector3(d2.dot(right), d2.dot(up), d2.dot(back))
				if maxf(p0.x, maxf(p1.x, p2.x)) < -lim_x or minf(p0.x, minf(p1.x, p2.x)) > lim_x:
					continue
				if maxf(p0.y, maxf(p1.y, p2.y)) < -lim_y or minf(p0.y, minf(p1.y, p2.y)) > lim_y:
					continue
				tris.append([p0, p1, p2])
	if tris.is_empty():
		return {ring_inner = 0.0, plug_len = 0.0}
	var z_tip := _ray_max_z_at(tris, 0.0, 0.0)
	if z_tip <= -0.10 or z_tip < -500.0:
		return {ring_inner = 0.0, plug_len = 0.0}
	var fracs := [0.20, 0.38, 0.54, 0.68, 0.82]
	var ring_z := PackedFloat32Array()
	ring_z.resize(fracs.size())
	for k in fracs.size():
		var fr := float(fracs[k])
		var sum_z := 0.0
		var hits := 0
		for a_i in 8:
			var ang := float(a_i) * (TAU / 8.0)
			var h := _ray_max_z_at(tris, cos(ang) * rx * fr, sin(ang) * ry * fr)
			if h > -500.0:
				sum_z += h
				hits += 1
		ring_z[k] = (sum_z / float(hits)) if hits > 0 else -999.0
	var z_rim := INF
	if ring_z[3] > -500.0:
		z_rim = minf(z_rim, ring_z[3])
	if ring_z[4] > -500.0:
		z_rim = minf(z_rim, ring_z[4])
	if z_rim == INF:
		z_rim = 0.0
	var plug_h := z_tip - z_rim
	if plug_h < 0.14:
		return {ring_inner = 0.0, plug_len = 0.0}
	var thresh := z_rim + plug_h * 0.22
	var ring_in := 0.38
	for k in range(fracs.size() - 1, -1, -1):
		if ring_z[k] > -500.0 and ring_z[k] >= thresh:
			ring_in = float(fracs[k])
			if k + 1 < fracs.size() and ring_z[k + 1] > -500.0 and ring_z[k] > ring_z[k + 1] + 1e-4:
				var frac_step := clampf((ring_z[k] - thresh) / (ring_z[k] - ring_z[k + 1]), 0.0, 1.0)
				ring_in = lerpf(float(fracs[k]), float(fracs[k + 1]), frac_step)
			break
	return {ring_inner = clampf(ring_in, 0.38, 0.74), plug_len = maxf(z_tip, 0.0)}


# Engine light at a nozzle (pod space, along at's +z), q = nozzle size against the placeholder's,
# side = the engine side whose power it follows (0 L, 1 R).
func _add_exhaust(at: Transform3D, q: float, side: int, turner := -1, light_z := -1.0, overhang := 0.0,
		rx := -1.0, ry := -1.0, shape := Vector3(2.0, 0.24, 0.24), comps: Array[Dictionary] = []) -> void:
	q = clampf(q, 0.1, 2.5)
	var ex_rx := rx if rx > 0.0 else clampf(q * 0.42, 0.14, 1.35)
	var ex_ry := ry if ry > 0.0 else clampf(q * 0.42, 0.14, 1.35)
	var ex_idx := _exhausts.size()
	var ex := Node3D.new()
	ex.transform = at
	_lean.add_child(ex)
	_ex_turner.append(turner if turner >= 0 else ex_idx)
	_exhausts.append(ex)
	_ex_base.append(ex.transform)
	_ex_q.append(q)
	_ex_rx.append(ex_rx)
	_ex_ry.append(ex_ry)
	_ex_shape.append(shape)
	_ex_overhang.append(overhang)
	var light := OmniLight3D.new()
	light.light_color = FLAME_COL
	light.omni_range = clampf(4.5 * minf(q, 1.4), 3.0, 7.0)
	light.omni_attenuation = 1.45
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 42.0
	light.distance_fade_length = 14.0
	light.position = Vector3(0.0, 0.0, light_z if light_z >= 0.0 else minf(q, 1.6))
	ex.add_child(light)
	_lights.append(light)
	_light_side.append(side)
	if _plasma_shader == null:
		_plasma_shader = Shader.new()
		_plasma_shader.code = VOLUMETRIC_EXHAUST_SHADER
	if _fire_box_mesh == null:
		_fire_box_mesh = BoxMesh.new()
		_fire_box_mesh.size = Vector3.ONE
	var spawn_comps: Array[Dictionary] = comps
	if spawn_comps.is_empty():
		spawn_comps = [{
			offset = Vector3.ZERO,
			rx = ex_rx,
			ry = ex_ry,
			len = maxf(q * 0.95, 0.28),
			shape = shape,
			prof = _default_nozzle_prof(),
			star_mod = 0.0,
		}]
	for comp: Dictionary in spawn_comps:
		var mat := ShaderMaterial.new()
		mat.shader = _plasma_shader
		mat.render_priority = 1
		mat.set_shader_parameter("nozzle_shape", comp.shape)
		mat.set_shader_parameter("nozzle_prof", comp.prof)
		mat.set_shader_parameter("box_pad", 1.20)
		mat.set_shader_parameter("ring_inner", float(comp.get("ring_inner", 0.0)))
		var core := MeshInstance3D.new()
		core.mesh = _fire_box_mesh
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		core.material_override = mat
		var c_len := maxf(float(comp.len), 0.25)
		core.scale = Vector3(float(comp.rx) * 2.28, float(comp.ry) * 2.28, c_len)
		core.position = (comp.offset as Vector3) + Vector3(0.0, 0.0, c_len * 0.5)
		core.visible = false
		ex.add_child(core)
		_ex_cores.append(core)
		_ex_core_mats.append(mat)
		_ex_core_entries.append({
			ex_idx = ex_idx,
			side = side,
			core = core,
			mat = mat,
			offset = comp.offset,
			rx = float(comp.rx),
			ry = float(comp.ry),
			len = c_len,
			shape = comp.shape,
			prof = comp.prof,
			star_mod = float(comp.star_mod),
			overhang = float(comp.get("overhang", -1.0)),
			ring_inner = float(comp.get("ring_inner", 0.0)),
			plug_len = float(comp.get("plug_len", 0.0)),
		})


# The discs and cones swrRace_UpdateEngineExhaust drives through the model's part slots; parts
# 3/4 draw the same nodes a second time, here as copies that follow them.
func _collect_exhaust(m: OrigModel) -> void:
	# 0x46f2f4 and switches0x46f968/0x46f990 use score->pilotId, not archive model IDs.
	# _pilot already maps the two secret pods to their original base pilot.
	_disc_mode = 1 if _pilot in DISC_CALM else (2 if _pilot in DISC_STILL else 0)
	for nm: String in ["part28", "part42", "part29", "part43"]:
		var found: Array[Node] = m.find_children(nm, "", true, false)
		var main: Node3D = null
		for n: Node in found:
			for o in _origs:
				var j := o.nodes.find(n)
				if j >= 0 and main == null:
					main = n
					_ex_parts.append([n, o, j, 0 if nm in ["part28", "part29"] else 1, nm in ["part29", "part43"]])
		if main == null:
			continue
		found.erase(main)
		var cone: bool = _ex_parts[-1][4]
		var mats: Array[ShaderMaterial] = []
		for grp: Node in ([main] + found):
			for mi: MeshInstance3D in grp.find_children("*", "MeshInstance3D", true, false):
				if mi.mesh == null:
					continue
				for s in mi.mesh.get_surface_count():
					var mat := mi.mesh.surface_get_material(s) as ShaderMaterial
					if mat and not mats.has(mat):
						mats.append(mat)
		var step := 0.0
		if cone and not mats.is_empty():
			mats[0].set_shader_parameter("prim", Vector4.ONE)
			var res: Vector2 = mats[0].get_meta("res", Vector2.ZERO)
			if res.x > 0.0:
				step = floorf(res.x * 0.11) / res.x
		_ex_parts[-1].append_array([found, mats, step])


## Hides stray static 2D exhaust sprite meshes outside part28/29/42/43 (e.g. Boles Roor's
## unindexed nozzle discs and Jinn Reeso's un-parted exhaust planes) without touching _ex_parts.
func _hide_stray_exhaust_sprites() -> void:
	for mi: MeshInstance3D in _lean.find_children("*", "MeshInstance3D", true, false):
		if _is_exhaust_node(mi) or mi.mesh == null:
			continue
		var all_ex := mi.mesh.get_surface_count() > 0
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s) as ShaderMaterial
			if mat != null and int(mat.get_meta("tex_id", -1)) in [116, 117]:
				mat.set_shader_parameter("opacity", 0.0)
				mat.set_shader_parameter("emission_boost", 0.0)
			else:
				all_ex = false
		if all_ex:
			mi.visible = false


# swrRace_UpdateEngineExhaust 0x46f2c0, once a frame (here a tick): power per side is the
# throttle, halved while sliding, a fifth on a side under repair, averaged with the last frame.
# Discs: 1–1.2 wide, times the power below 0.25, turning 30°/s. Cones: power × 1–1.25 long,
# 3.5–4.2 on boost; the texture runs 0.11 of its width per frame (whole texels).
func _exhaust(pod: Pod, cam: Camera3D = null, d2_cam := -1.0, behind_cam := false) -> void:
	# 46f2c0 has no race-state gate; on the grid the original's throttle is still 0 (its control
	# code does not run yet, ours sets the 0.1 idle), so the nozzles stay dark until 'Go'.
	if pod.locked:
		_ex_parts_init = false
		_ex_parts_zeroed = false
		_side_p = Vector2.ZERO
		for e: Array in _ex_parts:
			e[0].visible = false
			for c: Node3D in e[5]:
				c.visible = false
			for mat: ShaderMaterial in e[6]:
				mat.set_shader_parameter("emission_boost", 0.0)
		for core in _ex_cores:
			core.visible = false
		for l in _lights:
			l.light_energy = 0.0
		return
	var p := Vector2(pod.throttle, pod.throttle)
	if pod.sliding:
		p *= 0.5
	var st := pod.status
	if (st[0] | st[1] | st[2]) & 4:
		p.x *= 0.2
	if (st[3] | st[4] | st[5]) & 4:
		p.y *= 0.2
	_side_p = (p + _side_p) * 0.5
	var boost := pod.boosting or pod.start_boost
	var heat_t := clampf((100.0 - pod.heat) / 100.0, 0.0, 1.0)
	var col := Color(0.95, 0.36, 0.03)
	if pod.heat < 45.0:
		col = col.lerp(HOT_COL, clampf((45.0 - pod.heat) / 35.0, 0.0, 1.0))
	elif boost:
		col = Color(1.0, 0.58, 0.12)
	var cone_tint := Color(0.96, 0.54, 0.14)
	if boost:
		cone_tint = Color(1.0, 0.78, 0.34)
	elif pod.heat < 45.0:
		cone_tint = cone_tint.lerp(Color(1.0, 0.22, 0.10), clampf((45.0 - pod.heat) / 35.0, 0.0, 1.0))
	var q_fx := clampi(Controls.graphics_quality, 0, 2)
	var light_d := (30.0 if q_fx == 0 else (42.0 if q_fx == 1 else 55.0)) if pod.ai else (45.0 if q_fx == 0 else (60.0 if q_fx == 1 else 70.0))
	var ex_start := 45.0 if q_fx == 0 else (55.0 if q_fx == 1 else 65.0)
	var ex_span := 35.0 if q_fx == 0 else (40.0 if q_fx == 1 else 45.0)
	var light_cam := cam if d2_cam >= 0.0 else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var d2 := d2_cam if d2_cam >= 0.0 else (light_cam.global_position.distance_squared_to(pod.global_position) if light_cam != null else 0.0)
	var is_behind := behind_cam if d2_cam >= 0.0 else (pod.ai and light_cam != null and d2 > 20.0 * 20.0 and light_cam.is_position_behind(pod.global_position))
	var light_near := light_cam == null or (d2 <= light_d * light_d and (not pod.ai or d2 <= 20.0 * 20.0 or not is_behind))
	var ex_fade := 1.0 if light_cam == null else clampf(1.0 - (sqrt(d2) - ex_start) / ex_span, 0.0, 1.0)
	if ex_fade > 0.01 or not _ex_parts_init:
		_ex_parts_init = true
		var need_zero := not _ex_parts_zeroed
		_ex_parts_zeroed = true
		for e: Array in _ex_parts:
			var pw: float = _side_p[e[3]]
			var mats: Array[ShaderMaterial] = e[6]
			var b := Basis.IDENTITY
			if e[4]:
				b.y *= 3.5 + 0.7 * _rng.randf() if boost else pw * (1.0 + 0.25 * _rng.randf())
				if not mats.is_empty() and e[7] > 0.0:
					var off: Vector2 = mats[0].get_shader_parameter("uv_offset")
					off.x = fposmod(off.x + e[7], 1.0)
					mats[0].set_shader_parameter("uv_offset", off)
			else:
				var sc := 1.0 + 0.2 * _rng.randf()
				var rot := _t * 30.0
				var a := 1.0
				if pw < 0.25:
					sc *= pw
				if _disc_mode == 1:
					sc = 1.0
					rot = 0.0
					a = 0.9 + 0.1 * _rng.randf()
				elif _disc_mode == 2:
					rot = 0.0
				b = OrigModel.rd_rotation(0.0, 0.0, rot)
				b.x *= sc
				b.z *= sc
				for mat in mats:
					mat.set_shader_parameter("prim", Vector4(1.0, 1.0, 1.0, a))
			if need_zero:
				for mat in mats:
					mat.set_shader_parameter("emission_boost", 0.0)
					mat.set_shader_parameter("opacity", 0.0)
			for mat in mats:
				mat.set_shader_parameter("tint", Vector3(cone_tint.r, cone_tint.g, cone_tint.b))
			e[1].set_node_basis(e[2], b)
			var n: Node3D = e[0]
			n.visible = true
			for c: Node3D in e[5]:
				c.transform = n.transform
				c.visible = true
	var ex_outer := col
	var core_inner := Color(1.0, 0.84, 0.42).lerp(Color(1.0, 0.97, 0.84), 0.95 if boost else 0.0)
	if pod.heat < 45.0 and not boost:
		core_inner = core_inner.lerp(Color(1.0, 0.68, 0.28), clampf((45.0 - pod.heat) / 35.0, 0.0, 0.85))
	for i in _lights.size():
		var pw: float = _side_p[_light_side[i]]
		var l_vis := light_near and _exhausts[i].visible and not pod.dead and not pod.exploding
		_lights[i].visible = l_vis
		if l_vis:
			var l_dim := 0.24 if pw <= 0.14 and not boost else 1.0
			_lights[i].light_color = ex_outer
			_lights[i].light_energy = (0.20 + clampf(pw, 0.0, 1.35) * 0.46 + (0.42 if boost else 0.0)) * l_dim
		else:
			_lights[i].light_energy = 0.0
	for ent: Dictionary in _ex_core_entries:
		var idx: int = int(ent.ex_idx)
		var pw: float = _side_p[_light_side[idx]]
		var eff_pw := clampf(pw, 0.0, 1.0)
		if pw > 1.0:
			eff_pw += clampf((pw - 1.0) * 0.32, 0.0, 0.14)
		if not boost:
			if pod.boost_state >= 1 and pw > 0.65:
				eff_pw = clampf(eff_pw + 0.06 * maxf(pod.boost_charge, 0.35), 0.0, 1.20)
			elif pod.airborne and pod.pitch < -0.1:
				eff_pw *= clampf(1.0 + pod.pitch * 0.24, 0.76, 1.0)
		var core := ent.core as MeshInstance3D
		var active := ex_fade > 0.01 and not pod.dead and not pod.exploding and _exhausts[idx].visible
		core.visible = active
		if active:
			var box_pad := 1.12
			var is_box_nozzle := (ent.shape as Vector3).x >= 3.5
			var base_l := clampf(float(ent.len), 0.26, 2.4)
			var star_ext := 1.32 if float(ent.star_mod) >= 0.25 else 1.0
			var comp_ov := float(ent.get("overhang", -1.0))
			var ov := comp_ov if comp_ov >= 0.0 else (maxf(_ex_overhang[idx], 0.0) if idx < _ex_overhang.size() else 0.0)
			var r_noz := sqrt(maxf(float(ent.rx) * float(ent.ry), 0.008))
			var ring_in := float(ent.get("ring_inner", 0.0))
			var plug_l := float(ent.get("plug_len", 0.0))
			var is_gasgano_plug := _pilot == 11 and not is_box_nozzle and ov >= 0.45
			var min_clear := ov + (0.90 if is_box_nozzle else 0.24)
			var rad_l := clampf(r_noz * (3.75 if is_box_nozzle else 4.25), 0.56, 2.45)
			var full_l := clampf(ov + 0.44, 1.05, 1.18) if is_gasgano_plug \
					else clampf(maxf(lerpf(rad_l, base_l * 1.30 * star_ext, 0.18), min_clear), 0.56, 2.50)
			var throat_l := clampf(r_noz * 0.85, 0.14, 0.36)
			if is_gasgano_plug:
				throat_l = maxf(throat_l, ov + 0.06)
			var off_t := clampf((0.18 - eff_pw) / 0.14, 0.0, 1.0) if not boost else 0.0
			var plume_amt := 1.0 - off_t
			var boost_mul := (1.95 if is_gasgano_plug else 1.65) + 0.04 * _rng.randf()
			var jet_l := full_l * boost_mul if boost \
					else maxf(full_l * eff_pw * (0.98 + 0.04 * _rng.randf()), throat_l)
			jet_l = lerpf(jet_l, throat_l, off_t)
			var w_scale := (lerpf(0.84, 0.96, clampf(eff_pw, 0.0, 1.0)) * (0.98 if boost else 1.0)) if is_box_nozzle \
					else (lerpf(0.82, 0.96, clampf(eff_pw, 0.0, 1.0)) * (1.02 if boost else 1.0))
			if is_gasgano_plug:
				w_scale = lerpf(w_scale * 1.04, 1.04, off_t)
			var z_recess := lerpf(-minf(r_noz * 0.24, 0.14), -0.14 if is_gasgano_plug else -throat_l * 0.28, off_t)
			core.scale = Vector3(float(ent.rx) * 2.0 * box_pad * w_scale, float(ent.ry) * 2.0 * box_pad * w_scale, jet_l)
			core.position = (ent.offset as Vector3) + Vector3(0.0, 0.0, jet_l * 0.5 + z_recess)
			var cmat := ent.mat as ShaderMaterial
			var glow_outer := ex_outer.lerp(Color(0.95, 0.28, 0.02), off_t)
			var glow_core := core_inner.lerp(Color(1.0, 0.74, 0.24), off_t)
			cmat.set_shader_parameter("core_col", glow_core)
			cmat.set_shader_parameter("outer_col", glow_outer)
			var gas_pw_m := (0.84 if boost else 0.78) if is_gasgano_plug else 1.0
			var gas_em_m := (0.62 if boost else 0.72) if is_gasgano_plug else 1.0
			var pw_u := lerpf(clampf(0.52 + eff_pw * 0.46 + (0.42 if boost else 0.0), 0.38, 1.42 if boost else 1.18) * gas_pw_m, 0.62 if is_gasgano_plug else 0.55, off_t)
			var em_u := lerpf(clampf(0.45 + eff_pw * 0.38 + (0.86 if boost else 0.0) + heat_t * 0.10, 0.32, 1.72 if boost else 0.98) * gas_em_m, 0.70 if is_gasgano_plug else 0.68, off_t)
			cmat.set_shader_parameter("power", pw_u)
			cmat.set_shader_parameter("emission", em_u)
			cmat.set_shader_parameter("flicker_amount", 0.08 if boost else 0.26)
			cmat.set_shader_parameter("dist_fade", ex_fade)
			cmat.set_shader_parameter("idle_glow", lerpf(0.55, 1.0, off_t))
			cmat.set_shader_parameter("plume_amt", plume_amt)
			var eff_plug_l := ov if is_gasgano_plug else plug_l
			cmat.set_shader_parameter("plug_frac", clampf(eff_plug_l / maxf(jet_l, 0.01), 0.0, 0.78) if (is_gasgano_plug or (ring_in > 0.05 and plug_l > 0.08)) else 0.0)


## Physical 3D volumetric raymarched engine fire: fitted cleanly to each pod's nozzle mouth & aspect,
## rises vertically via thermal buoyancy when stationary and whips backward with slipstream velocity.
func _primary_exhaust_for_side(side: int) -> int:
	for i in _exhausts.size():
		if _ex_turner[i] == side:
			return i
	return -1


## Picks a well-separated exterior hull casing spot for the primary engine fire, away from
## rear exhaust tips/spikes and never overlapping active hull breach fires.
func _pick_primary_fire_spot(side: int) -> Dictionary:
	var cands: Array = _hull_candidates[side]
	var D := clampf(_hull_scales[side], 0.42, 3.20)
	if cands.is_empty():
		return {pos = Vector3(0.0, clampf(D * 0.35, 0.15, 0.8), -clampf(_hull_lens[side] * 0.08, 0.15, 0.8)), nrm = Vector3.UP, zone = 1, active = true}
	var existing: Array[Vector3] = []
	for br: Dictionary in _hull_breaches[side]:
		if bool(br.get("active", false)):
			existing.append(br.pos as Vector3)
	if existing.is_empty():
		for br: Dictionary in _hull_breaches[side]:
			existing.append(br.pos as Vector3)
	var ex_i := _primary_exhaust_for_side(side)
	var has_ex := ex_i >= 0 and ex_i < _ex_base.size()
	var ex_pos := _ex_base[ex_i].origin if has_ex else Vector3.ZERO
	var ex_back := _ex_base[ex_i].basis.z.normalized() if has_ex else Vector3.BACK
	var ov := maxf(_ex_overhang[ex_i], 0.0) if (has_ex and ex_i < _ex_overhang.size()) else 0.0
	var ex_tip := ex_pos + ex_back * clampf(ov * 0.75, 0.0, 0.8)
	var fwd_cands: Array = []
	var clear_cands: Array = []
	for c: Dictionary in cands:
		var cp := c.pos as Vector3
		if not has_ex or (cp.distance_to(ex_pos) >= maxf(D * 0.38, 0.30) and cp.distance_to(ex_tip) >= maxf(D * 0.38, 0.30)):
			clear_cands.append(c)
			if not has_ex or (cp - ex_pos).dot(ex_back) <= -0.10:
				fwd_cands.append(c)
	var pool: Array = fwd_cands if not fwd_cands.is_empty() else (clear_cands if not clear_cands.is_empty() else cands)
	var scored: Array = []
	for c: Dictionary in pool:
		var cp := c.pos as Vector3
		var min_d := INF
		for ep: Vector3 in existing:
			min_d = minf(min_d, cp.distance_to(ep))
		scored.append({c = c, min_d = min_d})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.min_d) > float(b.min_d))
	var min_sep := D * 0.45
	var top: Array = []
	for item: Dictionary in scored:
		if float(item.min_d) >= min_sep or top.size() < mini(3, scored.size()):
			top.append(item.c)
		if top.size() >= 4 and float(item.min_d) < min_sep:
			break
	var chosen: Dictionary = top[_rng.randi_range(0, top.size() - 1)]
	return {pos = chosen.pos, nrm = chosen.nrm, zone = chosen.zone, active = true}


func _engine_fire(pod: Pod, dt: float, cam: Camera3D = null, d2_cam := -1.0) -> void:
	var kill := pod.dead or pod.invincible or pod.exploding
	var pod_world_vel := pod.velocity_dir * Pod.UNIT
	var air_speed := pod_world_vel.length()
	var wind_t := clampf(air_speed / 55.0, 0.0, 1.0)
	var eff_cam := cam if d2_cam >= 0.0 else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var d2 := d2_cam if d2_cam >= 0.0 else (eff_cam.global_position.distance_squared_to(pod.global_position) if eff_cam != null else 0.0)
	var near_cam := eff_cam == null or d2 <= 180.0 * 180.0
	for side in 2:
		var burning := false
		for k in 3:
			burning = burning or (pod.status[side * 3 + k] & 8) != 0
		if burning and not kill:
			_ensure_fire_vols()
		if _fire_sims.size() <= side or side >= _eng_fx_mounts.size():
			continue
		var mnt := _eng_fx_mounts[side]
		var sim: FirePlumeSim = _fire_sims[side]
		if kill:
			sim.clear()
			_fire_boxes[side].visible = false
			_fire_lights[side].visible = false
			_primary_fire_spots[side] = {}
			_step_hull_breaches(side, dt, true, near_cam, pod.status, Vector3.BACK, Vector3.UP, wind_t)
			continue
		var mnt_inv_b := mnt.global_basis.orthonormalized().inverse()
		var local_up := (mnt_inv_b * Vector3.UP).normalized()
		var local_slip := (mnt_inv_b * (-pod_world_vel / air_speed)).normalized() if air_speed > 1.0 else Vector3(0.0, 0.0, 1.0)
		var hull_mid_local := _step_hull_breaches(side, dt, false, near_cam, pod.status, local_slip, local_up, wind_t)
		var pspot: Dictionary = _primary_fire_spots[side]
		if burning:
			if pspot.is_empty() or not bool(pspot.get("active", false)):
				pspot = _pick_primary_fire_spot(side)
				_primary_fire_spots[side] = pspot
				_clone_engine_mats(side)
				_sync_hull_fire_spots(side)
		elif not pspot.is_empty():
			pspot["active"] = false
		var D := clampf(_hull_scales[side], 0.42, 3.20)
		var r0 := clampf(D * 0.20, 0.10, 0.52)
		var r_max := clampf(r0 * 1.95, 0.20, 1.05)
		var max_flame_m := clampf(D * 1.05, 0.48, 2.35)
		var max_len := clampf(D * 1.95, 1.00, 3.90)
		var p_pos := (pspot.get("pos", Vector3(0.0, D * 0.35, -_hull_lens[side] * 0.08)) as Vector3)
		var p_nrm := (pspot.get("nrm", Vector3.UP) as Vector3).normalized()
		var base_pos := p_pos + p_nrm * (r0 * 0.25)
		var active_burn := burning and near_cam
		var flow_spd := lerpf(0.0, clampf(D * 6.5, 6.0, 15.0), wind_t)
		var launch_vel := p_nrm * clampf(D * 1.45, 1.1, 3.2) + local_slip * maxf(flow_spd * 0.90, 0.4) \
				+ local_up * lerpf(clampf(D * 3.8, 3.6, 6.8), clampf(D * 0.70, 0.55, 1.45), wind_t)
		var wind_target := local_slip * flow_spd + local_up * lerpf(clampf(D * 0.9, 0.8, 2.0), clampf(D * 0.25, 0.20, 0.55), wind_t)
		sim.step_plume(dt, base_pos, launch_vel, wind_target, clampf(D * 3.5, 3.4, 6.2), 4.6, lerpf(2.9, 2.3, wind_t),
				r0, r_max, active_burn, _rng, Vector3.FORWARD, r0 * 0.25, max_len, 0.50, local_up)
		var n_scale := clampf(0.95 / maxf(r0, 0.12), 1.35, 4.2)
		_upload_fire_vol(sim, _fire_boxes[side], _fire_mats[side], near_cam and sim.count >= 2 and sim.intensity > 0.02,
				wind_t, Vector3.RIGHT, Vector3.UP, Vector2.ONE, 1.0, 1.0, 26, 0.54, 0.55, max_flame_m, true, n_scale, local_up)
		var fl := _fire_lights[side]
		if active_burn:
			fl.position = hull_mid_local if hull_mid_local != Vector3.INF else (base_pos + p_nrm * (D * 0.30))
			fl.light_energy = clampf(D * 1.15, 0.95, 2.4) + _rng.randf_range(0.0, 0.45)
			fl.visible = true
		else:
			fl.visible = false


static func _is_exhaust_node(n: Node) -> bool:
	var cur := n
	while cur != null:
		if cur.name in ["part28", "part29", "part42", "part43"]:
			return true
		cur = cur.get_parent()
	return false


static func _has_tex_id(mi: MeshInstance3D, ids: Array[int]) -> bool:
	if mi == null or mi.mesh == null:
		return false
	for s in mi.mesh.get_surface_count():
		var mat := mi.mesh.surface_get_material(s) as ShaderMaterial
		if mat != null and int(mat.get_meta("tex_id", -1)) in ids:
			return true
	return false


static func _is_exhaust_mesh(mi: MeshInstance3D) -> bool:
	if mi == null:
		return false
	if _is_exhaust_node(mi):
		return true
	return _has_tex_id(mi, [116, 117])


## Samples outer-surface breach points & normals across each engine's actual 3D hull geometry
## in orthonormal meter rest space (_lean == _eng_fx_mounts[side]), partitioned front-mid / mid / rear-mid.
func _sample_engine_hull(side: int, eng: Node3D) -> void:
	_hull_candidates[side] = []
	if eng == null:
		return
	var all: Array[Node] = eng.find_children("*", "MeshInstance3D", true, false)
	if eng is MeshInstance3D:
		all.append(eng)
	var bounds := AABB()
	var first := true
	var raw_tris: Array = []
	for node: Node in all:
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null or _is_exhaust_mesh(mi):
			continue
		var xf := _rel(mi, _lean)
		for s in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for t in range(0, verts.size() - 2, 3):
				var p0 := xf * verts[t]
				var p1 := xf * verts[t + 1]
				var p2 := xf * verts[t + 2]
				var fn := (p1 - p0).cross(p2 - p0)
				if fn.length_squared() < 1e-6:
					continue
				var center := (p0 + p1 + p2) * (1.0 / 3.0)
				var b_tri := AABB(p0, Vector3.ZERO).expand(p1).expand(p2)
				bounds = b_tri if first else bounds.merge(b_tri)
				first = false
				raw_tris.append([center, fn.normalized()])
	if raw_tris.is_empty():
		return
	var h_center := bounds.get_center()
	var eng_sec := sqrt(maxf(bounds.size.x * bounds.size.y, 0.18))
	_hull_scales[side] = clampf(eng_sec, 0.42, 3.20)
	_hull_lens[side] = clampf(bounds.size.z, 1.4, 8.0)
	var min_z := bounds.position.z
	var span_z := maxf(bounds.size.z, 0.2)
	var per_zone := [[], [], []]
	var step := maxi(1, raw_tris.size() / 90)
	for i in range(0, raw_tris.size(), step):
		var c: Vector3 = raw_tris[i][0]
		var nrm: Vector3 = raw_tris[i][1]
		var radial := c - h_center
		if radial.length_squared() < 1e-5:
			continue
		if nrm.dot(radial) < 0.0:
			nrm = -nrm
		var out_dir := radial.normalized()
		if nrm.dot(out_dir) < 0.22 or out_dir.y < -0.05:
			continue
		var min_norm := 0.48 if _pilot == 0 else 0.14
		var norm_len := clampf((c.z - min_z) / span_z, 0.0, 0.999)
		if norm_len < min_norm or norm_len > 0.90 or (norm_len < 0.50 and nrm.z < -0.55):
			continue
		var zone := mini(int(((norm_len - min_norm) / maxf(0.90 - min_norm, 0.1)) * 3.0), 2)
		(per_zone[zone] as Array).append({pos = c, nrm = nrm, zone = zone})
	var out: Array = []
	for z in 3:
		var bucket: Array = per_zone[z]
		bucket.shuffle()
		for k in mini(bucket.size(), 12):
			out.append(bucket[k])
	if out.is_empty():
		out.append({pos = h_center + Vector3(0.0, bounds.size.y * 0.45, bounds.size.z * 0.15 if _pilot == 0 else 0.0), nrm = Vector3.UP, zone = 1})
	_hull_candidates[side] = out


func _clone_engine_mats(side: int) -> Array[ShaderMaterial]:
	if not (_eng_cloned_mats[side] as Array).is_empty():
		return _eng_cloned_mats[side]
	var list: Array[ShaderMaterial] = []
	var eng: Node3D = _fire_eng[side] if side < _fire_eng.size() else null
	if eng == null:
		return list
	var map_dup := {}
	var nodes_to_scan: Array[Node3D] = [eng]
	for pair: Array in _pairs:
		if int(pair[1]) == side and int(pair[0]) < _turners.size():
			nodes_to_scan.append(_turners[int(pair[0])])
	for root_n in nodes_to_scan:
		var all: Array[Node] = root_n.find_children("*", "MeshInstance3D", true, false)
		if root_n is MeshInstance3D:
			all.append(root_n)
		for node: Node in all:
			var mi := node as MeshInstance3D
			if mi == null or mi.mesh == null or _is_exhaust_mesh(mi):
				continue
			for s in mi.mesh.get_surface_count():
				var base := mi.get_active_material(s) as ShaderMaterial
				if base == null:
					continue
				if not map_dup.has(base):
					var dup := base.duplicate() as ShaderMaterial
					map_dup[base] = dup
					list.append(dup)
				mi.set_surface_override_material(s, map_dup[base])
	_eng_cloned_mats[side] = list
	return list


func _pick_hull_breach_spot(side: int, zone: int, existing: Array) -> Dictionary:
	var cands: Array = _hull_candidates[side]
	if cands.is_empty():
		return {pos = Vector3(0.0, 0.35, 0.0), nrm = Vector3.UP, zone = zone}
	var min_sep := _hull_scales[side] * 0.45
	var pool: Array = []
	for c: Dictionary in cands:
		if int(c.zone) == zone:
			pool.append(c)
	if pool.is_empty():
		pool = cands
	var best: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
	for _try in 12:
		var cand: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
		var ok := true
		for ex: Dictionary in existing:
			if (cand.pos as Vector3).distance_to(ex.pos as Vector3) < min_sep:
				ok = false
				break
		if ok:
			return cand
	return best


func _sync_hull_fire_spots(side: int) -> void:
	var mats: Array = _eng_cloned_mats[side]
	if mats.is_empty() or side >= _eng_fx_mounts.size():
		return
	var mnt := _eng_fx_mounts[side]
	var ixf := mnt.get_global_transform_interpolated() if mnt.is_inside_tree() else mnt.global_transform
	var D := clampf(_hull_scales[side], 0.42, 3.20)
	var spot_r := clampf(D * 0.24, 0.11, 0.56)
	var spots_u: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
	var spot_n := 0
	for b: Dictionary in _hull_breaches[side]:
		if not bool(b.active) or spot_n >= 4:
			continue
		var wp := ixf * (b.pos as Vector3)
		spots_u[spot_n] = Vector4(wp.x, wp.y, wp.z, spot_r)
		spot_n += 1
	var pspot: Dictionary = _primary_fire_spots[side]
	if not pspot.is_empty() and bool(pspot.get("active", false)) and spot_n < 4:
		var wp := ixf * (pspot.pos as Vector3)
		spots_u[spot_n] = Vector4(wp.x, wp.y, wp.z, spot_r * 1.15)
		spot_n += 1
	var flick := (0.88 + _rng.randf_range(0.0, 0.30)) if spot_n > 0 else 0.0
	for mat: ShaderMaterial in mats:
		mat.set_shader_parameter("fire_spot_count", spot_n)
		mat.set_shader_parameter("fire_spots", spots_u)
		mat.set_shader_parameter("fire_spot_intensity", flick)


func _process(delta: float) -> void:
	var has_burn := _hull_burn_mask[0] != 0 or _hull_burn_mask[1] != 0
	if has_burn:
		for side in 2:
			if _hull_burn_mask[side] != 0:
				_sync_hull_fire_spots(side)
	var any_fx := _trails_interp_driven or _trail_active_tris > 0 or _any_fire_trail_active \
			or (_flame_box != null and _flame_box.visible)
	if not any_fx:
		for fb: MeshInstance3D in _fire_boxes:
			if fb != null and fb.visible:
				any_fx = true
				break
	if not any_fx:
		for hb_list: Array in _hull_breaches:
			for b: Dictionary in hb_list:
				var bx := b.box as MeshInstance3D
				if bx != null and bx.visible:
					any_fx = true
					break
			if any_fx:
				break
	if any_fx:
		_sync_interpolated_fx(delta)
	elif not has_burn:
		set_process(false)


func _sync_interpolated_fx(delta: float) -> void:
	if not is_inside_tree() or not get_tree().physics_interpolation:
		return
	var frac := Engine.get_physics_interpolation_fraction()
	var dirty_trails := false
	if _trails_interp_driven:
		var step_dt := clampf(delta, 0.0, 0.05)
		for i in mini(_trails.size(), _exhausts.size()):
			var tr: ContrailTrack = _trails[i]
			tr.step(step_dt)
			var cfg: Dictionary = _trail_emit_cfg[i] if i < _trail_emit_cfg.size() else {}
			if bool(cfg.get("active", false)) and _exhausts[i].is_inside_tree():
				var local_a := cfg.local_anchor as Vector3
				var wp := _exhausts[i].get_global_transform_interpolated() * local_a
				tr.aspect = float(cfg.aspect)
				tr.local_anchor = local_a
				tr.push_anchor(wp, cfg.emit_vel as Vector3, cfg.col as Color, float(cfg.w0), float(cfg.w1),
						float(cfg.life), float(cfg.step_dist), float(cfg.step_time))
			else:
				tr.has_live = false
			if tr.has_live or tr.count >= 2:
				dirty_trails = true
		if _any_fire_trail_active:
			var any_ft := false
			for k in _fire_trails.size():
				var ft: ContrailTrack = _fire_trails[k]
				ft.step(step_dt)
				var cfg: Dictionary = _fire_emit_cfg[k] if k < _fire_emit_cfg.size() else {}
				var side := k / 4
				if bool(cfg.get("active", false)) and side < _eng_fx_mounts.size() and _eng_fx_mounts[side].is_inside_tree():
					var local_a := cfg.local_anchor as Vector3
					var wp := _eng_fx_mounts[side].get_global_transform_interpolated() * local_a
					ft.aspect = 1.0
					ft.local_anchor = local_a
					ft.push_anchor(wp, cfg.emit_vel as Vector3, cfg.col as Color, float(cfg.w0), float(cfg.w1),
							float(cfg.life), float(cfg.step_dist), float(cfg.step_time))
					any_ft = true
				else:
					ft.has_live = false
				if ft.has_live or ft.count >= 2:
					dirty_trails = true
					any_ft = true
			_any_fire_trail_active = any_ft
		if _trail_mi != null and (dirty_trails or _trail_active_tris > 0):
			_flush_trails(1.0)
	else:
		for i in mini(_trails.size(), _exhausts.size()):
			var tr: ContrailTrack = _trails[i]
			if tr.has_live and _exhausts[i].is_inside_tree():
				tr.live_pos = _exhausts[i].get_global_transform_interpolated() * tr.local_anchor
			if tr.has_live or tr.count >= 2:
				dirty_trails = true
		if _any_fire_trail_active:
			for k in _fire_trails.size():
				var ft: ContrailTrack = _fire_trails[k]
				var side := k / 4
				if ft.has_live and side < _eng_fx_mounts.size() and _eng_fx_mounts[side].is_inside_tree():
					ft.live_pos = _eng_fx_mounts[side].get_global_transform_interpolated() * ft.local_anchor
				if ft.has_live or ft.count >= 2:
					dirty_trails = true
		if dirty_trails and _trail_mi != null:
			_flush_trails(frac)
	for side in mini(_fire_sims.size(), _fire_boxes.size()):
		_sync_local_fire_box(_fire_sims[side], _fire_boxes[side], _fire_mats[side], frac)
	for side in _hull_breaches.size():
		for b: Dictionary in _hull_breaches[side]:
			_sync_local_fire_box(b.sim as FirePlumeSim, b.box as MeshInstance3D, b.mat as ShaderMaterial, frac)
	if _flame_sim != null and _flame_box != null and _flame_mat != null:
		_sync_local_fire_box(_flame_sim, _flame_box, _flame_mat, frac)


func _sync_local_fire_box(sim: FirePlumeSim, box: MeshInstance3D, mat: ShaderMaterial, frac: float) -> void:
	if sim == null or box == null or mat == null or not box.visible or sim.count < 2:
		return
	if _fire_nodes_tmp.size() != FIRE_VOL_NODES:
		_fire_nodes_tmp.resize(FIRE_VOL_NODES)
	for k in FIRE_VOL_NODES:
		if k < sim.count:
			var p: Vector3 = sim.prev_pos[k].lerp(sim.pos[k], frac)
			_fire_nodes_tmp[k] = Vector4(p.x, p.y, p.z, sim.rad[k])
		else:
			_fire_nodes_tmp[k] = Vector4(0.0, 0.0, 0.0, 0.0)
	mat.set_shader_parameter("fire_nodes", _fire_nodes_tmp)


func _step_hull_breaches(side: int, dt: float, kill: bool, near_cam: bool, status: PackedInt32Array,
		local_slip: Vector3, local_up: Vector3, wind_t: float) -> Vector3:
	var breaches: Array = _hull_breaches[side]
	if kill:
		_hull_burn_mask[side] = 0
		for b: Dictionary in breaches:
			(b.sim as FirePlumeSim).clear()
			(b.box as MeshInstance3D).visible = false
			b.active = false
		for mat: ShaderMaterial in _eng_cloned_mats[side]:
			mat.set_shader_parameter("fire_spot_count", 0)
			mat.set_shader_parameter("fire_spot_intensity", 0.0)
		return Vector3.INF
	var mask := 0
	for k in 3:
		if (status[side * 3 + k] & 8) != 0:
			mask |= 1 << k
	var eng: Node3D = _fire_eng[side] if side < _fire_eng.size() else null
	if eng == null or not eng.visible or side >= _eng_fx_mounts.size():
		return Vector3.INF
	var mnt := _eng_fx_mounts[side]
	if mask != _hull_burn_mask[side]:
		if mask != 0 and breaches.is_empty():
			for _slot in 3:
				var bundle := _create_vol_box("HullBreachFire_%d_%d" % [side, _slot], "HullBreachDummy_%d_%d" % [side, _slot], mnt, true)
				(bundle[3] as OmniLight3D).queue_free()
				var chosen := _pick_hull_breach_spot(side, _slot, breaches)
				breaches.append({
					zone = _slot, pos = chosen.pos, nrm = chosen.nrm,
					sim = bundle[0], box = bundle[1], mat = bundle[2], active = false,
				})
		for k in 3:
			var want := (mask & (1 << k)) != 0 or (mask != 0 and k == 1 and breaches.size() >= 2)
			if k < breaches.size():
				var rec: Dictionary = breaches[k]
				if want and not bool(rec.active):
					var picked := _pick_hull_breach_spot(side, k, breaches)
					rec.pos = picked.pos
					rec.nrm = picked.nrm
				rec.active = want
		_hull_burn_mask[side] = mask
	if breaches.is_empty():
		return Vector3.INF
	var D := clampf(_hull_scales[side], 0.42, 3.20)
	var b_r0 := clampf(D * 0.16, 0.08, 0.42)
	var b_rmax := clampf(D * 0.34, 0.17, 0.82)
	var b_max_flame := clampf(D * 0.85, 0.42, 1.85)
	var b_max_len := clampf(D * 1.55, 0.80, 3.20)
	var flow_spd := lerpf(0.0, clampf(D * 7.0, 6.0, 15.0), wind_t)
	var n_scale := clampf(0.85 / maxf(b_r0, 0.10), 1.45, 4.4)
	var light_sum := Vector3.ZERO
	var light_n := 0
	for b: Dictionary in breaches:
		var act := bool(b.active) and near_cam
		var b_pos := b.pos as Vector3
		var b_nrm := (b.nrm as Vector3).normalized()
		var anchor := b_pos + b_nrm * (b_r0 * 0.25)
		if act:
			light_sum += anchor + b_nrm * (D * 0.25)
			light_n += 1
		var launch_vel := b_nrm * clampf(D * 1.35, 1.1, 3.0) + local_slip * (flow_spd * 0.85) \
				+ local_up * lerpf(clampf(D * 3.5, 3.0, 6.2), clampf(D * 0.75, 0.6, 1.5), wind_t)
		var wind_tgt := local_slip * flow_spd + local_up * lerpf(clampf(D * 1.0, 0.8, 2.2), clampf(D * 0.3, 0.25, 0.6), wind_t)
		var sim: FirePlumeSim = b.sim
		sim.step_plume(dt, anchor, launch_vel, wind_tgt, clampf(D * 3.2, 3.0, 5.6), 4.8, lerpf(3.2, 2.5, wind_t),
				b_r0, b_rmax, act, _rng, Vector3(0.0, 0.0, -1.0), b_r0 * 0.25, b_max_len, 0.48, local_up)
		_upload_fire_vol(sim, b.box, b.mat, near_cam and sim.count >= 2 and sim.intensity > 0.02,
				wind_t, Vector3.RIGHT, Vector3.UP, Vector2.ONE, 1.0, 1.0, 18, 0.56, 0.50, b_max_flame, true, n_scale, local_up)
	if mask != 0 or not (_eng_cloned_mats[side] as Array).is_empty():
		if mask != 0:
			_clone_engine_mats(side)
		_sync_hull_fire_spots(side)
	return (light_sum / float(light_n)) if light_n > 0 else Vector3.INF


func _create_vol_box(box_name: String, light_name: String, parent_node: Node3D = null, is_local := false) -> Array:
	if _fire_vol_shader == null:
		_fire_vol_shader = Shader.new()
		_fire_vol_shader.code = VOLUMETRIC_FIRE_SHADER
	if _fire_box_mesh == null:
		_fire_box_mesh = BoxMesh.new()
		_fire_box_mesh.size = Vector3.ONE
	var mat := ShaderMaterial.new()
	mat.shader = _fire_vol_shader
	mat.render_priority = 4
	mat.set_shader_parameter("burn_factor", 1.0)
	mat.set_shader_parameter("smoke_factor", 1.0)
	mat.set_shader_parameter("nozzle_aspect", Vector2.ONE)
	mat.set_shader_parameter("local_space", is_local)
	mat.set_shader_parameter("noise_scale", 2.6)
	mat.set_shader_parameter("up_dir", Vector3.UP)
	var host := parent_node if (is_local and parent_node != null) else self
	var box := MeshInstance3D.new()
	box.name = box_name
	box.mesh = _fire_box_mesh
	box.material_override = mat
	box.top_level = not is_local
	box.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT if is_local else Node.PHYSICS_INTERPOLATION_MODE_OFF
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	box.extra_cull_margin = 16384.0
	box.visible = false
	host.add_child(box)
	var fl := OmniLight3D.new()
	fl.name = light_name
	fl.light_color = Color(1.0, 0.46, 0.14)
	fl.omni_range = 9.0
	fl.omni_attenuation = 1.35
	fl.shadow_enabled = false
	fl.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT if is_local else Node.PHYSICS_INTERPOLATION_MODE_OFF
	fl.visible = false
	host.add_child(fl)
	return [FirePlumeSim.new(), box, mat, fl]


func _ensure_fire_vols() -> void:
	if not _fire_sims.is_empty():
		return
	for s in 2:
		var mnt: Node3D = _eng_fx_mounts[s] if s < _eng_fx_mounts.size() else null
		var bundle := _create_vol_box("EngineFireVol%d" % s, "EngineFireLight%d" % s, mnt, mnt != null)
		var fl := bundle[3] as OmniLight3D
		fl.omni_range = clampf(_hull_scales[s] * 3.4, 3.2, 8.5)
		_fire_sims.append(bundle[0])
		_fire_boxes.append(bundle[1])
		_fire_mats.append(bundle[2])
		_fire_lights.append(fl)


func _ensure_flame_vol() -> void:
	if _flame_sim != null:
		return
	var mnt: Node3D = _eng_fx_mounts[1] if _eng_fx_mounts.size() > 1 and is_instance_valid(_eng_fx_mounts[1]) else null
	var bundle := _create_vol_box("FlameJetVol", "FlameJetLight", mnt, mnt != null)
	_flame_sim = bundle[0]
	_flame_box = bundle[1]
	_flame_mat = bundle[2]
	_flame_light = bundle[3]
	_flame_light.omni_range = 12.0


func _upload_fire_vol(sim: FirePlumeSim, box: MeshInstance3D, mat: ShaderMaterial, draw_on: bool, wind_t: float,
		noz_right := Vector3.RIGHT, noz_up := Vector3.UP, noz_aspect := Vector2.ONE,
		burn_f := 1.0, smoke_f := 1.0, steps := 34, reach_v := 0.42, smoke_d := 1.85,
		max_flame_m := 0.0, is_local := false, n_scale := 2.6, up_v := Vector3.UP) -> void:
	if not draw_on or sim.count < 2:
		box.visible = false
		return
	var bmin := Vector3.INF
	var bmax := -Vector3.INF
	var nodes_u := []
	var meta_u := []
	nodes_u.resize(FIRE_VOL_NODES)
	meta_u.resize(FIRE_VOL_NODES)
	var aspect_pad := maxf(maxf(noz_aspect.x, noz_aspect.y), 1.0)
	for k in FIRE_VOL_NODES:
		if k < sim.count:
			var p: Vector3 = sim.pos[k]
			var pp: Vector3 = sim.prev_pos[k]
			var r: float = sim.rad[k]
			var pad := Vector3.ONE * (r * 1.75 * aspect_pad + 0.18)
			bmin = bmin.min(p.min(pp) - pad)
			bmax = bmax.max(p.max(pp) + pad)
			nodes_u[k] = Vector4(p.x, p.y, p.z, r)
			meta_u[k] = Vector4(sim.temp[k], sim.s_frac[k], sim.intensity, wind_t)
		else:
			nodes_u[k] = Vector4(0.0, 0.0, 0.0, 0.0)
			meta_u[k] = Vector4(0.0, 1.0, sim.intensity, wind_t)
	var bsize := (bmax - bmin).max(Vector3.ONE * 0.25)
	var bcenter := (bmin + bmax) * 0.5
	var xf := Transform3D(Basis.from_scale(bsize), bcenter)
	if is_local:
		box.transform = xf
		box.reset_physics_interpolation()
	else:
		box.global_transform = xf
	mat.set_shader_parameter("box_min", bcenter - bsize * 0.5)
	mat.set_shader_parameter("box_max", bcenter + bsize * 0.5)
	mat.set_shader_parameter("node_count", sim.count)
	mat.set_shader_parameter("max_steps", steps)
	mat.set_shader_parameter("fire_nodes", nodes_u)
	mat.set_shader_parameter("fire_meta", meta_u)
	mat.set_shader_parameter("flow_dir", sim.flow_dir)
	mat.set_shader_parameter("nozzle_right", noz_right)
	mat.set_shader_parameter("nozzle_up", noz_up)
	mat.set_shader_parameter("nozzle_aspect", noz_aspect)
	mat.set_shader_parameter("burn_factor", burn_f)
	mat.set_shader_parameter("smoke_factor", smoke_f)
	mat.set_shader_parameter("flame_reach", reach_v)
	mat.set_shader_parameter("smoke_density", smoke_d)
	mat.set_shader_parameter("max_flame_m", max_flame_m)
	mat.set_shader_parameter("local_space", is_local)
	mat.set_shader_parameter("noise_scale", n_scale)
	mat.set_shader_parameter("up_dir", up_v)
	box.visible = true
	if is_inside_tree():
		set_process(true)


func fire_node_world_pos(side: int, sim: FirePlumeSim, k: int) -> Vector3:
	if sim == null or k < 0 or k >= sim.count:
		return Vector3.ZERO
	if side >= 0 and side < _eng_fx_mounts.size():
		return _eng_fx_mounts[side].global_transform * sim.pos[k]
	return sim.pos[k]


func active_fire_count(side := -1) -> int:
	var n := 0
	for s in _fire_sims.size():
		if side >= 0 and s != side:
			continue
		var sim := _fire_sims[s]
		if sim.intensity > 0.02 and sim.count > 1:
			n += sim.count
	return n


func mean_fire_world_offset(side: int) -> Vector3:
	if side < 0 or side >= _fire_eng.size() or side >= _fire_sims.size():
		return Vector3.ZERO
	var sim := _fire_sims[side]
	if sim.intensity <= 0.02 or sim.count < 2:
		return Vector3.ZERO
	var origin := fire_node_world_pos(side, sim, 0)
	var sum := Vector3.ZERO
	for k in range(1, sim.count):
		sum += fire_node_world_pos(side, sim, k) - origin
	return sum / float(sim.count - 1)


func flame_jet_offsets() -> Dictionary:
	if _flame_sim == null or _flame_sim.intensity <= 0.02 or _flame_sim.count < 3 or _fire_eng.size() < 2:
		return {count = 0, near_off = Vector3.ZERO, tail_off = Vector3.ZERO}
	var origin := _fire_eng[1].global_position
	var near_idx := mini(2, _flame_sim.count - 1)
	var tail_idx := _flame_sim.count - 1
	return {
		count = _flame_sim.count,
		near_off = fire_node_world_pos(1, _flame_sim, near_idx) - origin,
		tail_off = fire_node_world_pos(1, _flame_sim, tail_idx) - origin,
	}


func is_flame_firing() -> bool:
	return not _flame.is_empty() and bool(_flame.get("on", false)) and float(_flame.get("life", 0.0)) > 3.0


func flame_jet_points(pod: Pod) -> Array[Vector3]:
	if _flame_sim != null and _flame_sim.count >= 3 and _flame_sim.intensity > 0.02:
		var mid_idx := mini(_flame_sim.count / 2, _flame_sim.count - 1)
		var tail_idx := _flame_sim.count - 1
		return [
			fire_node_world_pos(1, _flame_sim, 0),
			fire_node_world_pos(1, _flame_sim, mid_idx),
			fire_node_world_pos(1, _flame_sim, tail_idx),
		]
	var right_dir := pod.global_basis.x.normalized()
	var back_dir := pod.global_basis.z.normalized()
	var p0 := pod.global_position + (-pod.global_basis.z + 5.0 * pod.global_basis.x) * Pod.UNIT
	var engine := _fire_eng[1] if _fire_eng.size() > 1 and is_instance_valid(_fire_eng[1]) else null
	if engine != null:
		var g := engine.global_transform
		right_dir = g.basis.x.normalized()
		back_dir = -g.basis.y.normalized()
		p0 = g.origin + 0.5 * g.basis.y + 1.65 * g.basis.x
	return [p0, p0 + right_dir * 4.5, p0 + right_dir * 5.2 + back_dir * 2.2]


## swrRace_SpawnFlameAttack (0x46ba30): Volumetric physical flamethrower from Sebulba's right engine.
## Preserves _flame lifetime & initial +right velocity metadata for gameplay & parity checks.
func start_flame_attack(_pod: Pod) -> void:
	_ensure_flame_vol()
	_flame = {on = true, life = 8.0, front = 0.0, tail = 0.0, pos = Vector3.ZERO, vel = Vector3.ZERO}
	_flame_has_prev = false
	if _flame_sim:
		_flame_sim.clear()


func flame_origin(pod: Pod) -> Vector3:
	var engine := _fire_eng[1] if _fire_eng.size() > 1 and is_instance_valid(_fire_eng[1]) else null
	if engine != null:
		var g := engine.global_transform
		var p := g.origin + 1.0 * g.basis.y + 12.0 * g.basis.x
		var v := 10.0 * g.basis.x
		return p + 0.5 * v
	var b := pod.global_basis
	var p := pod.global_position + (-b.z + 15.0 * b.x) * Pod.UNIT
	return p + 5.0 * b.x * Pod.UNIT


func _flame_fire(pod: Pod, dt: float, cam: Camera3D = null, d2_cam := -1.0) -> void:
	if _flame.is_empty() or not _flame.on:
		if _flame_box:
			_flame_box.visible = false
		if _flame_light:
			_flame_light.visible = false
		return
	if pod.dead or pod.exploding or pod.invincible:
		_flame.life = 0.0
	_flame.life = maxf(0.0, float(_flame.life) - maxf(dt, 0.0))
	if float(_flame.life) <= 0.0:
		_flame.on = false
		if _flame_sim:
			_flame_sim.clear()
		if _flame_box:
			_flame_box.visible = false
		if _flame_light:
			_flame_light.visible = false
		return
	_ensure_flame_vol()
	var engine := _fire_eng[1] if _fire_eng.size() > 1 and is_instance_valid(_fire_eng[1]) else null
	var mnt: Node3D = _eng_fx_mounts[1] if _eng_fx_mounts.size() > 1 and is_instance_valid(_eng_fx_mounts[1]) else null
	var pod_world_vel := pod.velocity_dir * Pod.UNIT
	var air_speed := pod_world_vel.length()
	var wind_t := clampf(air_speed / 28.0, 0.0, 1.0)
	var eff_cam := cam if d2_cam >= 0.0 else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var d2 := d2_cam if d2_cam >= 0.0 else (eff_cam.global_position.distance_squared_to(pod.global_position) if eff_cam != null else 0.0)
	var near_cam := eff_cam == null or d2 <= 180.0 * 180.0
	var right_dir := pod.global_basis.x.normalized()
	var eng_back := pod.global_basis.z.normalized()
	var nozzle_world := pod.global_position + (-pod.global_basis.z + 5.0 * pod.global_basis.x) * Pod.UNIT
	if engine != null:
		var g := engine.global_transform
		right_dir = g.basis.x.normalized()
		eng_back = -g.basis.y.normalized()
		nozzle_world = g.origin + 0.5 * g.basis.y + 1.65 * g.basis.x
	if float(_flame.life) > 3.0 or (_flame.vel as Vector3).length_squared() <= 1e-8:
		_flame.pos = nozzle_world
		_flame.vel = 10.0 * right_dir
	var slip_dir := (-pod_world_vel / air_speed) if air_speed > 1.0 else eng_back
	var firing := float(_flame.life) > 3.0 and near_cam
	if mnt != null:
		var mnt_inv := mnt.global_transform.affine_inverse()
		var mnt_inv_b := mnt.global_basis.orthonormalized().inverse()
		var local_nozzle := mnt_inv * nozzle_world
		var local_right := (mnt_inv_b * right_dir).normalized()
		var local_up := (mnt_inv_b * Vector3.UP).normalized()
		var local_slip := (mnt_inv_b * slip_dir).normalized()
		var launch_vel := local_right * 24.0 + local_up * 0.35
		var wind_target := local_slip * lerpf(2.0, 26.0, wind_t) + local_up * 1.6
		_flame_sim.step_plume(dt, local_nozzle, launch_vel, wind_target, 1.8, 8.4, 2.35, 0.13, 1.85, firing,
				_rng, Vector3.ZERO, 0.0, 0.0, 2.10, local_up, 1.08)
		_upload_fire_vol(_flame_sim, _flame_box, _flame_mat, near_cam and _flame_sim.count >= 2 and _flame_sim.intensity > 0.02,
				wind_t, local_slip, local_up, Vector2.ONE, 1.0, 1.0, 34, 0.92, 1.15, 0.0, true, 1.85, local_up)
		if firing and _flame_light:
			_flame_light.position = local_nozzle + local_right * 2.2
			_flame_light.light_energy = 2.8 + 0.35 * sin(_t * 28.0) + _rng.randf_range(0.0, 0.25)
			_flame_light.visible = true
		elif _flame_light:
			_flame_light.visible = false
	else:
		var launch_vel := right_dir * 24.0 + Vector3.UP * 0.35
		var wind_target := slip_dir * lerpf(2.0, 26.0, wind_t) + Vector3.UP * 1.6
		_flame_sim.step_plume(dt, nozzle_world, launch_vel, wind_target, 1.8, 8.4, 2.35, 0.13, 1.85, firing,
				_rng, Vector3.ZERO, 0.0, 0.0, 2.10, Vector3.UP, 1.08)
		_upload_fire_vol(_flame_sim, _flame_box, _flame_mat, near_cam and _flame_sim.count >= 2 and _flame_sim.intensity > 0.02,
				wind_t, slip_dir, Vector3.UP, Vector2.ONE, 1.0, 1.0, 34, 0.92, 1.15, 0.0, false, 1.85, Vector3.UP)
		if firing and _flame_light:
			_flame_light.global_position = nozzle_world + right_dir * 2.2
			_flame_light.light_energy = 2.8 + 0.35 * sin(_t * 28.0) + _rng.randf_range(0.0, 0.25)
			_flame_light.visible = true
		elif _flame_light:
			_flame_light.visible = false


# Crash flames, type-3 Smoks (Spawn case 2/3): like the engine fire, but width s→5s, length
# 10s→5s and rising at v = 10s straight up from where they were spawned. An engine blowout
# (0x4741d0) leaves two at that engine (life 2, s 1 and life 2.2, s 3); the death explosion
# (swrRace_HandleDeathExplosion 0x474970) one at the wreck (life 3.2, s 3).
func _crash_fire(pod: Pod, dt: float) -> void:
	var crash_v := _last_live_vel
	if pod.velocity_dir.length_squared() > 0.25:
		crash_v = pod.velocity_dir * Pod.UNIT
	if pod.exploding and not _was_exploding and pod.exploded_side > 0:
		var at := _fire_eng[pod.exploded_side - 1].global_position
		spawn_fireball(at, 0.3, pod.exploded_side - 1, crash_v)   # 0x4742f6
	if pod.dead and not _was_dead and pod.ai:   # PlaceOnTrack 0x4746b0: like a blowout
		spawn_fireball(pod.crash_position, 0.2, -1, crash_v)      # 0x4747e7
	elif pod.dead and not _was_dead:
		spawn_fireball(pod.crash_position, 0.2, -1, crash_v)      # 0x474b0b
	var prev_burn := [(_was_burning[0] | _was_burning[1] | _was_burning[2]) != 0, (_was_burning[3] | _was_burning[4] | _was_burning[5]) != 0]
	for i in 6:
		_was_burning[i] = int(pod.status[i]) & 8
	for side in 2:
		var base := side * 3
		var now_burn := (_was_burning[base] | _was_burning[base + 1] | _was_burning[base + 2]) != 0
		if now_burn and not prev_burn[side] and not pod.dead:
			var eng: Node3D = _fire_eng[side] if side < _fire_eng.size() and is_instance_valid(_fire_eng[side]) else null
			spawn_fireball(eng.global_position if eng != null else pod.global_position, 0.1, side, crash_v)   # 0x478a37
	_was_exploding = pod.exploding
	_was_dead = pod.dead
	if _fireball != null and _fireball.visible:
		if _fireball.fx_anims_done():
			_fireball.visible = false
			_fireball.animate = false
			_fireball_slot = -1
		else:
			if _fireball_slot >= 0 and _fireball_slot < _fire_eng.size() and is_instance_valid(_fire_eng[_fireball_slot]):
				_fireball_pos = _fire_eng[_fireball_slot].global_position
			_fireball.transform = Transform3D(_fireball_basis, _fireball_pos)
	for f: Dictionary in _crash:
		if not f.on:
			continue
		var life := float(f.life) - dt
		f.life = life
		var burning := life > 0.0
		var sim: FirePlumeSim = f.sim
		var s := float(f.s)
		var cvel: Vector3 = (f.get("vel", Vector3.ZERO) as Vector3) * exp(-3.2 * dt)
		f.vel = cvel
		f.pos = (f.pos as Vector3) + cvel * dt
		var r0 := clampf(0.28 + s * 0.12, 0.28, 0.85)
		var r_max := clampf(1.0 + s * 0.35, 1.0, 2.6)
		var launch_vel := cvel * 0.45 + Vector3.UP * (5.2 + s * 1.4)
		sim.step_plume(dt, f.pos, launch_vel, Vector3(0.0, 4.0, 0.0), 4.6, 2.2, 1.15, r0, r_max, burning, _rng)
		var still_vis := sim.count >= 2 and sim.intensity > 0.02
		var burn_f := clampf(life / 0.8, 0.0, 1.0) if life < 0.8 else 1.0
		_upload_fire_vol(sim, f.box, f.mat, still_vis, 0.15, Vector3.RIGHT, Vector3.UP, Vector2.ONE, burn_f, 1.0, 24)
		var fl: OmniLight3D = f.light
		if still_vis and burning:
			fl.global_position = f.pos + Vector3.UP * 0.8
			fl.light_energy = (2.8 + _rng.randf_range(0.0, 1.2)) * burn_f
			fl.visible = true
		else:
			fl.visible = false
		if not burning and not still_vis:
			f.on = false
			f.box.visible = false
			fl.visible = false


func _update_debris(pod: Pod) -> void:
	if pod.dead and not _debris_was_dead:
		for n in _links:
			n.visible = false
		for i in _turners.size():
			_spawn_debris(i, pod)
	_debris_was_dead = pod.dead
	var dt := get_physics_process_delta_time() if Engine.is_in_physics_frame() else get_process_delta_time()
	_step_debris_pieces(dt)
	_step_debris_burners(_debris_burners, dt)
	_step_debris_burners(_hardcore_burners, dt)


## Keeps the hull's actual triangles and textures, split into at most six pieces per part.
func _spawn_debris(index: int, pod: Pod) -> void:
	if index < 0 or index >= _turners.size() or _debris_emitted[index] != 0:
		return
	var source := _turners[index]
	if source.get_child_count() == 0:
		return
	var world := get_tree().current_scene as Node3D
	if world == null:
		return
	if pod.ai and not pod.no_respawn:
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam != null:
			var d2 := cam.global_position.distance_squared_to(pod.global_position)
			if d2 > 140.0 * 140.0 or (d2 > 30.0 * 30.0 and cam.is_position_behind(pod.global_position)):
				source.visible = false
				_debris_emitted[index] = 1
				for i in _exhausts.size():
					if _ex_turner[i] == index:
						_exhausts[i].visible = false
				return
	set_cockpit_ego_hidden(false)
	var mask := pod.track.collision_mask_for(pod.collision_toggles) if pod.track else 1
	var debris_vel := _last_live_vel if _last_live_vel.length_squared() > 0.25 else (pod.velocity_dir * Pod.UNIT)
	if debris_vel.length() > 26.0:
		debris_vel = debris_vel.normalized() * 26.0
	var parts := DEBRIS.build(source, debris_vel, mask, _rng)
	parts.sort_custom(func(a: RigidBody3D, b: RigidBody3D) -> bool:
		var sa := (a.get_child(0) as MeshInstance3D).get_aabb().size.length_squared()
		var sb := (b.get_child(0) as MeshInstance3D).get_aabb().size.length_squared()
		return sa > sb)
	var hardcore := pod.no_respawn
	if not hardcore and _debris_bodies.size() > 18:
		for prev_e: Dictionary in _debris_entries:
			if not bool(prev_e.permanent):
				prev_e.age = maxf(float(prev_e.age), DEBRIS.LIFE - DEBRIS.FADE_DURATION)
	var active_global := get_tree().get_nodes_in_group("burning_debris").size()
	var fire_budget := maxi(0, mini(2, 12 - active_global))
	for pi in parts.size():
		var body: RigidBody3D = parts[pi]
		body.transform = world.global_transform.affine_inverse() * body.transform
		if hardcore:
			_hardcore_bodies.append(body)
		else:
			_debris_bodies.append(body)
		_debris_entries.append({
			body = body,
			age = 0.0,
			life = DEBRIS.LIFE,
			permanent = hardcore,
			settled = false,
			blend_swapped = false,
		})
		world.call_deferred("add_child", body)
		if pi < fire_budget:
			_attach_debris_fire(world, body, hardcore, pi == 0)
	source.visible = false
	_debris_emitted[index] = 1
	for i in _exhausts.size():
		if _ex_turner[i] == index:
			_exhausts[i].visible = false


static func _set_debris_opacity(body: RigidBody3D, op: float, swap_blend: bool) -> void:
	if body.get_child_count() == 0:
		return
	var vis := body.get_child(0) as MeshInstance3D
	if vis == null or vis.mesh == null:
		return
	for s in vis.mesh.get_surface_count():
		var mat := vis.mesh.surface_get_material(s) as ShaderMaterial
		if mat == null:
			continue
		if swap_blend:
			var mat_lit := bool(mat.get_shader_parameter("lit"))
			var blend_sh := OrigModel._shader(true, true, false, mat_lit, 0, false, false, 0, false)
			if mat.shader != blend_sh:
				mat.shader = blend_sh
		mat.set_shader_parameter("opacity", op)


func _step_debris_pieces(dt: float) -> void:
	var step_dt := maxf(dt, 0.001)
	var fade_start := DEBRIS.LIFE - DEBRIS.FADE_DURATION
	for k in range(_debris_entries.size() - 1, -1, -1):
		var entry: Dictionary = _debris_entries[k]
		var body_v: Variant = entry.body
		if not is_instance_valid(body_v):
			_debris_entries.remove_at(k)
			continue
		var body := body_v as RigidBody3D
		if not body.is_inside_tree():
			continue
		var age := float(entry.age) + step_dt
		entry.age = age
		if not bool(entry.settled):
			if (age > 2.5 and body.linear_velocity.length_squared() < 0.09 and body.angular_velocity.length_squared() < 0.09) \
					or age > DEBRIS.SETTLE_TIME:
				entry.settled = true
				body.freeze = true
				body.collision_mask = 0
				body.collision_layer = 0
		if bool(entry.permanent):
			continue
		if age >= float(entry.life):
			body.collision_mask = 0
			body.queue_free()
			_debris_bodies.erase(body)
			_debris_entries.remove_at(k)
		elif age > fade_start:
			var op := clampf(1.0 - (age - fade_start) / DEBRIS.FADE_DURATION, 0.0, 1.0)
			_set_debris_opacity(body, op, not bool(entry.blend_swapped))
			entry.blend_swapped = true


func _attach_debris_fire(world: Node3D, body: RigidBody3D, hardcore: bool, add_light: bool) -> void:
	var bundle := _create_vol_box("DebrisFireVol", "DebrisFireLight")
	var box := bundle[1] as MeshInstance3D
	var light := bundle[3] as OmniLight3D
	if not add_light:
		light.queue_free()
		light = null
	else:
		light.omni_range = 7.5
		light.distance_fade_enabled = true
		light.distance_fade_begin = 55.0
		light.distance_fade_length = 20.0
	box.reparent(world, false)
	box.add_to_group("burning_debris")
	if light:
		light.reparent(world, false)
	var rec := {
		body = body,
		sim = bundle[0],
		box = box,
		mat = bundle[2],
		light = light,
		age = 0.0,
		hardcore = hardcore,
		settled = false,
		done = false,
	}
	if hardcore:
		_hardcore_burners.append(rec)
	else:
		_debris_burners.append(rec)


func _step_debris_burners(list: Array, dt: float) -> void:
	var step_dt := maxf(dt, 0.001)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	for k in range(list.size() - 1, -1, -1):
		var r: Dictionary = list[k]
		var body_v: Variant = r.body
		var box_v: Variant = r.box
		var light_v: Variant = r.light
		if not is_instance_valid(body_v):
			if is_instance_valid(box_v):
				(box_v as MeshInstance3D).queue_free()
			if is_instance_valid(light_v):
				(light_v as OmniLight3D).queue_free()
			list.remove_at(k)
			continue
		var body := body_v as RigidBody3D
		var box := box_v as MeshInstance3D
		var light := light_v as OmniLight3D
		if not body.is_inside_tree():
			continue
		r.age = float(r.age) + step_dt
		var age: float = float(r.age)
		var hardcore: bool = bool(r.hardcore)
		if not bool(r.settled):
			if (age > 4.0 and body.linear_velocity.length_squared() < 0.04 and body.angular_velocity.length_squared() < 0.04) or age > 10.0:
				r.settled = true
				body.freeze = true
				body.collision_mask = 0
				body.collision_layer = 0
		var max_smoke_t := 28.0 if hardcore else (DEBRIS.LIFE - DEBRIS.FADE_DURATION)
		if age >= max_smoke_t or bool(r.done):
			if is_instance_valid(box): box.queue_free()
			if is_instance_valid(light): light.queue_free()
			list.remove_at(k)
			continue
		var near_cam := cam == null or cam.global_position.distance_squared_to(body.global_position) <= 165.0 * 165.0
		var burn_f := 1.0
		var smoke_f := 1.0
		if age > 12.0:
			burn_f = 0.0
		elif age > 8.5:
			burn_f = clampf(1.0 - (age - 8.5) / 3.5, 0.0, 1.0)
		var smoke_fade_at := 22.0 if hardcore else 20.0
		var smoke_fade_len := maxf(max_smoke_t - smoke_fade_at, 1.0)
		if age > smoke_fade_at:
			smoke_f = clampf(1.0 - (age - smoke_fade_at) / smoke_fade_len, 0.0, 1.0)
		var burning := burn_f > 0.01 or smoke_f > 0.01
		var sim: FirePlumeSim = r.sim
		var vel := body.linear_velocity
		var spd := vel.length()
		var anchor := body.global_position + Vector3.UP * 0.12
		var launch_vel := (vel * 0.55 + Vector3.UP * lerpf(3.2, 1.8, clampf(spd / 20.0, 0.0, 1.0))) if spd > 1.0 else Vector3.UP * 3.4
		sim.step_plume(step_dt, anchor, launch_vel, Vector3.ZERO, 4.2, 3.0, 1.15 if burn_f > 0.0 else 0.75,
				0.24, 0.92, burning and near_cam, _rng)
		var vis := near_cam and sim.count >= 2 and sim.intensity > 0.02
		_upload_fire_vol(sim, box, r.mat, vis, clampf(spd / 25.0, 0.0, 1.0),
				Vector3.RIGHT, Vector3.UP, Vector2.ONE, burn_f, smoke_f, 18)
		if is_instance_valid(light):
			if vis and burn_f > 0.05:
				light.global_position = anchor + Vector3.UP * 0.35
				light.light_energy = (2.2 + _rng.randf_range(0.0, 0.8)) * burn_f
				light.visible = true
			else:
				light.visible = false


func _clear_debris() -> void:
	for body: RigidBody3D in _debris_bodies:
		if is_instance_valid(body):
			body.collision_mask = 0
			body.queue_free()
	_debris_bodies.clear()
	for k in range(_debris_entries.size() - 1, -1, -1):
		if not bool(_debris_entries[k].permanent):
			_debris_entries.remove_at(k)
	for r: Dictionary in _debris_burners:
		if is_instance_valid(r.box): (r.box as Node).queue_free()
		if is_instance_valid(r.light): (r.light as Node).queue_free()
	_debris_burners.clear()


func _exit_tree() -> void:
	_clear_debris()
	for body: RigidBody3D in _hardcore_bodies:
		if is_instance_valid(body):
			body.collision_mask = 0
			body.queue_free()
	_hardcore_bodies.clear()
	_debris_entries.clear()
	for r: Dictionary in _hardcore_burners:
		if is_instance_valid(r.box): (r.box as Node).queue_free()
		if is_instance_valid(r.light): (r.light as Node).queue_free()
	_hardcore_burners.clear()
	for s_list: Array in _hull_breaches:
		for b: Dictionary in s_list:
			if is_instance_valid(b.box): (b.box as Node).queue_free()
		s_list.clear()
	for ex: Dictionary in _explosions:
		if is_instance_valid(ex.box): (ex.box as Node).queue_free()
		if is_instance_valid(ex.light): (ex.light as Node).queue_free()
	_explosions.clear()
	_trails.clear()
	_fire_trails.clear()


func has_trail(idx: int) -> bool:
	return idx >= 0 and idx < _trails.size() and (_trails[idx].count > 0 or _trails[idx].has_live)


func trail_head_pos(idx: int) -> Vector3:
	if idx < 0 or idx >= _trails.size():
		return Vector3.ZERO
	var tr: ContrailTrack = _trails[idx]
	if tr.has_live:
		return tr.live_pos
	if tr.count > 0:
		return tr.pos[(tr.start + tr.count - 1) % CONTRAIL_MAX_PTS]
	return Vector3.ZERO


func _ensure_trail_mesh() -> void:
	if _trail_mi != null:
		return
	if _contrail_shader == null:
		_contrail_shader = Shader.new()
		_contrail_shader.code = VOLUMETRIC_CONTRAIL_SHADER
	if _fire_box_mesh == null:
		_fire_box_mesh = BoxMesh.new()
		_fire_box_mesh.size = Vector3.ONE
	_trail_mat = ShaderMaterial.new()
	_trail_mat.shader = _contrail_shader
	_trail_mat.render_priority = 2
	_trail_max_segs = maxi(_exhausts.size(), 2) * 64
	_trail_fire_grown = false
	_trail_buf.resize(_trail_max_segs * CONTRAIL_MM_STRIDE)
	_tmp_pts.resize(CONTRAIL_MAX_PTS + 1)
	_tmp_tang.resize(CONTRAIL_MAX_PTS + 1)
	_tmp_hw.resize(CONTRAIL_MAX_PTS + 1)
	_tmp_v.resize(CONTRAIL_MAX_PTS + 1)
	_tmp_dist.resize(CONTRAIL_MAX_PTS + 1)
	_tmp_col.resize(CONTRAIL_MAX_PTS + 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _fire_box_mesh
	mm.instance_count = _trail_max_segs
	mm.visible_instance_count = 0
	_trail_mi = MultiMeshInstance3D.new()
	_trail_mi.name = "ExhaustContrails"
	_trail_mi.top_level = true
	_trail_mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_trail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	_trail_mi.extra_cull_margin = 16384.0
	_trail_mi.multimesh = mm
	_trail_mi.material_override = _trail_mat
	add_child(_trail_mi)


func _grow_trail_mesh_for_fire() -> void:
	if _trail_fire_grown or _trail_mi == null or _trail_mi.multimesh == null:
		return
	_trail_fire_grown = true
	_trail_max_segs = (maxi(_exhausts.size(), 2) + 8) * CONTRAIL_MAX_PTS
	_trail_buf.resize(_trail_max_segs * CONTRAIL_MM_STRIDE)
	_trail_mi.multimesh.instance_count = _trail_max_segs


func _clear_trails() -> void:
	for tr: ContrailTrack in _trails:
		tr.clear()
	for ft: ContrailTrack in _fire_trails:
		ft.clear()
	for i in _trail_emit_cfg.size():
		_trail_emit_cfg[i] = {active = false}
	for i in _fire_emit_cfg.size():
		_fire_emit_cfg[i] = {active = false}
	if _trail_mi != null and _trail_mi.multimesh != null:
		_trail_mi.multimesh.visible_instance_count = 0
	_trail_active_tris = 0
	_trails_interp_driven = false
	_any_fire_trail_active = false


func _exhaust_smoke_color(pod: Pod, side: int) -> Dictionary:
	var side_dmg := pod.damage_left if side == 0 else pod.damage_right
	var heat_t := clampf((100.0 - pod.heat) / 100.0, 0.0, 1.0)
	var dmg_t := clampf((side_dmg - 0.10) / 0.80, 0.0, 1.0)
	var hotness := clampf(maxf(heat_t, dmg_t) + minf(heat_t, dmg_t) * 0.25, 0.0, 1.0)
	var side_burning := ((pod.status[side * 3] | pod.status[side * 3 + 1] | pod.status[side * 3 + 2]) & 8) != 0
	if side_burning:
		hotness = maxf(hotness, 0.94)
	var cool_col := Color(0.95, 0.96, 0.98, 0.075)
	var warm_col := Color(0.28, 0.28, 0.30, 0.58)
	var soot_col := Color(0.025, 0.025, 0.03, 0.96)
	var col := cool_col.lerp(warm_col, clampf(hotness * 2.0, 0.0, 1.0)) if hotness < 0.5 \
			else warm_col.lerp(soot_col, clampf((hotness - 0.5) * 2.0, 0.0, 1.0))
	return {col = col, hot = hotness, burning = side_burning}


func _exhaust_smoke(pod: Pod, dt: float, cam: Camera3D = null, d2_cam := -1.0) -> void:
	var q_fx := clampi(Controls.graphics_quality, 0, 2)
	var trail_start := 110.0 if q_fx == 0 else (165.0 if q_fx == 1 else 220.0)
	var trail_span := 70.0 if q_fx == 0 else (95.0 if q_fx == 1 else 120.0)
	var eff_cam := cam if d2_cam >= 0.0 else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var d2 := d2_cam if d2_cam >= 0.0 else (eff_cam.global_position.distance_squared_to(pod.global_position) if eff_cam != null else 0.0)
	var cam_dist := sqrt(d2) if eff_cam != null else 0.0
	var trail_fade := clampf(1.0 - (cam_dist - trail_start) / trail_span, 0.0, 1.0)
	var active := not pod.locked and not pod.dead and not pod.exploding and cam_dist <= (trail_start + trail_span + 20.0) and not _exhausts.is_empty()
	if _trails.size() != _exhausts.size():
		_trails.clear()
		_trail_emit_cfg.clear()
		for _i in _exhausts.size():
			_trails.append(ContrailTrack.new())
			_trail_emit_cfg.append({})
	if _trail_emit_cfg.size() != _exhausts.size():
		_trail_emit_cfg.resize(_exhausts.size())
	if _fire_trails.size() != 8:
		_fire_trails.clear()
		_fire_emit_cfg.clear()
		for _i in 8:
			_fire_trails.append(ContrailTrack.new())
			_fire_emit_cfg.append({})
	if not active:
		_clear_trails()
		return
	_ensure_trail_mesh()
	_trail_mat.set_shader_parameter("dist_fade", trail_fade)
	var interp_driven := (not pod.ai) and is_inside_tree() and get_tree().physics_interpolation and pod.is_physics_processing()
	_trails_interp_driven = interp_driven
	if interp_driven:
		set_process(true)
	var boost := pod.boosting or pod.start_boost
	var actual_speed := pod.velocity_dir.length()
	var spd_t := clampf(actual_speed / 250.0, 0.0, 1.0)
	for i in _exhausts.size():
		var tr: ContrailTrack = _trails[i]
		var ex := _exhausts[i]
		var side := _light_side[i]
		var pw: float = _side_p[side]
		var back := ex.global_basis.z.normalized()
		if not interp_driven:
			tr.step(dt)
		var st := _exhaust_smoke_color(pod, side)
		var hot: float = float(st.hot)
		if not ex.visible or (pw < 0.12 and hot < 0.08):
			_trail_emit_cfg[i] = {active = false}
			if not interp_driven:
				tr.has_live = false
			continue
		var q := _ex_q[i] if i < _ex_q.size() else 1.0
		var rx := _ex_rx[i] if i < _ex_rx.size() else q * 0.42
		var ry := _ex_ry[i] if i < _ex_ry.size() else q * 0.42
		var ov := _ex_overhang[i] if i < _ex_overhang.size() else 0.0
		var off_anchor_z := maxf(ov * 0.55 + 0.25, 0.42 * q) + (0.28 * q if boost else 0.0)
		var local_anchor := Vector3(0.0, 0.0, off_anchor_z)
		var is_burning := bool(st.burning)
		_last_smoke_col = st.col
		var aspect := clampf(ry / maxf(rx, 0.05), 0.35, 2.2)
		var w0 := clampf(rx * 1.65, 0.20, 1.45) * lerpf(0.74, 1.16, hot)
		var w1 := w0 * lerpf(1.45, 2.65, hot)
		var life := lerpf(0.28, 1.15, pow(hot, 0.85))
		var trail_a := float(st.col.a)
		if is_burning:
			trail_a = minf(trail_a, 0.14)
			w0 *= 0.65
			w1 = w0 * 1.8
			life = minf(life, 0.45)
		var step_dist := maxf(CONTRAIL_STEP_DIST, actual_speed * Pod.UNIT * 0.022)
		var packed_c := Color(hot, trail_a, 0.0, 1.0)
		var back_drift := lerpf(14.0, 4.5, spd_t) if pw >= 0.12 else lerpf(2.8, 2.0, spd_t)
		var up_drift := hot * lerpf(3.4, 0.35, spd_t)
		var emit_vel := back * back_drift + Vector3.UP * up_drift
		_trail_emit_cfg[i] = {
			active = true,
			local_anchor = local_anchor,
			emit_vel = emit_vel,
			col = packed_c,
			w0 = w0,
			w1 = w1,
			life = life,
			step_dist = step_dist,
			step_time = CONTRAIL_STEP_TIME,
			aspect = aspect,
		}
		if not interp_driven:
			tr.aspect = aspect
			tr.local_anchor = local_anchor
			var anchor := ex.global_position + back * off_anchor_z
			tr.push_anchor(anchor, emit_vel, packed_c, w0, w1, life, step_dist, CONTRAIL_STEP_TIME)
	_step_hull_fire_smoke(pod, dt, actual_speed, spd_t, interp_driven)
	if not interp_driven:
		var cur_frame := Engine.get_process_frames()
		if not pod.is_physics_processing() or not Engine.is_in_physics_frame() or cur_frame != _last_trail_frame or _trail_active_tris == 0:
			_last_trail_frame = cur_frame
			_flush_trails(1.0)


func _step_hull_fire_smoke(pod: Pod, dt: float, actual_speed: float, spd_t: float, interp_driven := false) -> void:
	var has_hull_fire := _any_fire_trail_active
	if not has_hull_fire:
		for s_idx in 2:
			if _hull_burn_mask[s_idx] != 0 or (_fire_sims.size() > s_idx and _fire_sims[s_idx].count >= 2):
				has_hull_fire = true
				break
			if _hull_breaches.size() > s_idx:
				for b: Dictionary in _hull_breaches[s_idx]:
					if bool(b.get("active", false)):
						has_hull_fire = true
						break
			if has_hull_fire:
				break
	if not has_hull_fire:
		return
	var pod_back := pod.global_basis.z.normalized()
	var pod_world_vel := pod.velocity_dir * Pod.UNIT
	var air_speed := pod_world_vel.length()
	var wind_t := clampf(air_speed / 55.0, 0.0, 1.0)
	var any_ft := false
	for side in 2:
		var mnt: Node3D = _eng_fx_mounts[side] if side < _eng_fx_mounts.size() else null
		var mnt_on := mnt != null and mnt.visible and not pod.dead and not pod.exploding and not pod.invincible
		var mnt_b := mnt.global_basis.orthonormalized() if mnt_on else Basis.IDENTITY
		var mnt_inv_b := mnt_b.inverse() if mnt_on else Basis.IDENTITY
		var local_up := (mnt_inv_b * Vector3.UP).normalized() if mnt_on else Vector3.UP
		var local_slip := (mnt_inv_b * (-pod_world_vel / air_speed)).normalized() if (mnt_on and air_speed > 1.0) else Vector3(0.0, 0.0, 1.0)
		var D := clampf(_hull_scales[side], 0.42, 3.20)
		var step_dist := maxf(CONTRAIL_STEP_DIST, actual_speed * Pod.UNIT * 0.022)
		for slot in 4:
			var cfg_idx := side * 4 + slot
			var ft: ContrailTrack = _fire_trails[cfg_idx]
			if not interp_driven:
				ft.step(dt)
			var is_active := false
			var sim: FirePlumeSim = null
			var base_pos := Vector3.ZERO
			var base_nrm := Vector3.UP
			if mnt_on:
				if slot == 0:
					var pspot: Dictionary = _primary_fire_spots[side]
					is_active = not pspot.is_empty() and bool(pspot.get("active", false))
					if is_active:
						base_pos = pspot.get("pos", Vector3(0.0, D * 0.35, 0.0)) as Vector3
						base_nrm = (pspot.get("nrm", Vector3.UP) as Vector3).normalized()
					if _fire_sims.size() > side:
						sim = _fire_sims[side]
				else:
					var breaches: Array = _hull_breaches[side]
					if slot - 1 < breaches.size():
						var b: Dictionary = breaches[slot - 1]
						is_active = bool(b.get("active", false))
						if is_active:
							base_pos = b.get("pos", Vector3.ZERO) as Vector3
							base_nrm = (b.get("nrm", Vector3.UP) as Vector3).normalized()
						sim = b.get("sim", null) as FirePlumeSim
			if is_active and sim != null and sim.count >= 2 and sim.intensity > 0.05:
				var fire_r0 := clampf(D * (0.20 if slot == 0 else 0.16), 0.10 if slot == 0 else 0.08, 0.52 if slot == 0 else 0.42)
				var local_anchor := base_pos \
						+ base_nrm * (fire_r0 * 1.15) \
						+ local_slip * clampf(fire_r0 * 1.15, 0.10, 0.36) \
						+ local_up * lerpf(clampf(fire_r0 * 1.05, 0.10, 0.38), clampf(fire_r0 * 0.20, 0.02, 0.10), wind_t)
				var w0 := clampf(fire_r0 * (2.55 if slot == 0 else 2.35), 0.38 if slot == 0 else 0.34, 0.76 if slot == 0 else 0.66)
				var w1 := w0 * lerpf(2.2, 3.0, spd_t)
				var life := lerpf(0.95, 1.42, spd_t)
				var packed_c := Color(0.98, 0.94 if slot == 0 else 0.90, 0.0, 1.0)
				var world_nrm := (mnt_b * base_nrm).normalized()
				var emit_vel := pod_back * lerpf(1.2, 4.2, spd_t) + Vector3.UP * lerpf(3.4, 0.55, spd_t) + world_nrm * lerpf(1.2, 0.35, spd_t)
				_fire_emit_cfg[cfg_idx] = {
					active = true,
					local_anchor = local_anchor,
					emit_vel = emit_vel,
					col = packed_c,
					w0 = w0,
					w1 = w1,
					life = life,
					step_dist = step_dist,
					step_time = 0.024,
				}
				any_ft = true
				if not interp_driven:
					ft.aspect = 1.0
					ft.local_anchor = local_anchor
					var world_anchor := mnt.global_transform * local_anchor
					ft.push_anchor(world_anchor, emit_vel, packed_c, w0, w1, life, step_dist, 0.024)
			else:
				_fire_emit_cfg[cfg_idx] = {active = false}
				if not interp_driven:
					ft.has_live = false
			if ft.has_live or ft.count >= 2:
				any_ft = true
	_any_fire_trail_active = any_ft
	if any_ft:
		_grow_trail_mesh_for_fire()


func _append_trail_track(tr: ContrailTrack, fallback_back: Vector3, segs: int, interp_frac := 1.0) -> int:
	var n := tr.count + (1 if tr.has_live else 0)
	if n < 2:
		return segs
	var k_out := 0
	var use_lerp := interp_frac < 0.9999
	if tr.has_live:
		_tmp_pts[0] = tr.live_pos
		_tmp_col[0] = tr.live_col
		_tmp_v[0] = 0.0
		_tmp_hw[0] = tr.live_w0 * 0.5
		_tmp_dist[0] = tr.live_dist
		k_out = 1
	for m in range(tr.count - 1, -1, -1):
		var idx := (tr.start + m) % CONTRAIL_MAX_PTS
		var v := clampf(tr.age[idx] / maxf(tr.dur[idx], 0.01), 0.0, 1.0)
		_tmp_pts[k_out] = tr.prev_pos[idx].lerp(tr.pos[idx], interp_frac) if use_lerp else tr.pos[idx]
		_tmp_col[k_out] = tr.col[idx]
		_tmp_v[k_out] = v
		_tmp_hw[k_out] = lerpf(tr.w0[idx], tr.w1[idx], v) * 0.5
		_tmp_dist[k_out] = tr.dist[idx]
		k_out += 1
	if k_out >= 3:
		var prev_sm := _tmp_pts[0]
		for j in range(1, k_out - 1):
			var cur := _tmp_pts[j]
			var next_p := _tmp_pts[j + 1]
			_tmp_pts[j] = prev_sm * 0.22 + cur * 0.56 + next_p * 0.22
			prev_sm = cur
	for j in k_out:
		var p_prev: Vector3 = _tmp_pts[maxi(j - 1, 0)]
		var p_next: Vector3 = _tmp_pts[mini(j + 1, k_out - 1)]
		var tang := p_next - p_prev
		_tmp_tang[j] = tang.normalized() if tang.length_squared() >= 1e-6 else fallback_back
	for j in k_out - 1:
		if segs >= _trail_max_segs:
			break
		var p0: Vector3 = _tmp_pts[j]
		var p1: Vector3 = _tmp_pts[j + 1]
		var seg: Vector3 = p1 - p0
		var seg_l := seg.length()
		if seg_l < 1e-4 or seg_l > 35.0:
			continue
		var dir := seg / seg_l
		var ref_up := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
		var side := ref_up.cross(dir).normalized()
		var up_b := dir.cross(side).normalized()
		var hw0: float = maxf(_tmp_hw[j], 0.08)
		var hw1: float = maxf(_tmp_hw[j + 1], 0.08)
		var r_box := maxf(hw0, hw1) * 1.45
		var v_mid := clampf((_tmp_v[j] + _tmp_v[j + 1]) * 0.5, 0.0, 1.0)
		var r_box_y := r_box * lerpf(tr.aspect, 1.0, v_mid * 0.65)
		var half_l := seg_l * 0.5
		var half_z := half_l + r_box
		var mid := (p0 + p1) * 0.5
		var bx := side * (r_box * 2.0)
		var by := up_b * (r_box_y * 2.0)
		var bz := dir * (half_z * 2.0)
		var c0: Color = _tmp_col[j]
		var c1: Color = _tmp_col[j + 1]
		var o := segs * CONTRAIL_MM_STRIDE
		_trail_buf[o + 0] = bx.x; _trail_buf[o + 1] = by.x; _trail_buf[o + 2] = bz.x; _trail_buf[o + 3] = mid.x
		_trail_buf[o + 4] = bx.y; _trail_buf[o + 5] = by.y; _trail_buf[o + 6] = bz.y; _trail_buf[o + 7] = mid.y
		_trail_buf[o + 8] = bx.z; _trail_buf[o + 9] = by.z; _trail_buf[o + 10] = bz.z; _trail_buf[o + 11] = mid.z
		_trail_buf[o + 12] = c0.r; _trail_buf[o + 13] = c0.g; _trail_buf[o + 14] = c1.r; _trail_buf[o + 15] = c1.g
		_trail_buf[o + 16] = clampf(half_l / maxf(half_z, 0.001) * 0.5, 0.005, 0.5)
		_trail_buf[o + 17] = clampf(hw0 / maxf(r_box, 0.01), 0.1, 1.0)
		_trail_buf[o + 18] = clampf(hw1 / maxf(r_box, 0.01), 0.1, 1.0)
		_trail_buf[o + 19] = v_mid
		segs += 1
	return segs


func _flush_trails(interp_frac := 1.0) -> void:
	if _trail_mi == null or _trail_mi.multimesh == null:
		return
	var mm := _trail_mi.multimesh
	var segs := 0
	for i in _trails.size():
		if segs >= _trail_max_segs:
			break
		var fallback_back := _exhausts[i].global_basis.z.normalized() if i < _exhausts.size() else Vector3.BACK
		segs = _append_trail_track(_trails[i], fallback_back, segs, interp_frac)
	var hull_back := _lean.global_basis.z.normalized()
	for ft: ContrailTrack in _fire_trails:
		if segs >= _trail_max_segs:
			break
		segs = _append_trail_track(ft, hull_back, segs, interp_frac)
	if segs > 0:
		mm.buffer = _trail_buf
	mm.visible_instance_count = segs
	_trail_active_tris = segs * 12


func _spawn_crash(at: Vector3, life: float, s: float, crash_vel := Vector3.ZERO) -> void:
	var f: Dictionary = {}
	for c: Dictionary in _crash:
		if not c.on:
			f = c
			break
	if f.is_empty():
		var bundle := _create_vol_box("CrashFireVol", "CrashFireLight")
		(bundle[3] as OmniLight3D).omni_range = 12.0
		f = {on = false, life = 0.0, pos = Vector3.ZERO, vel = Vector3.ZERO, s = 1.0,
				sim = bundle[0], box = bundle[1], mat = bundle[2], light = bundle[3]}
		_crash.append(f)
	var spd := crash_vel.length()
	var cvel := (crash_vel / spd) * minf(spd * 0.16, 16.0) if spd > 0.5 else Vector3.ZERO
	(f.sim as FirePlumeSim).clear()
	f.on = true
	f.life = life
	f.pos = at
	f.vel = cvel
	f.s = s


## swrRace_SpawnEngineFireball 0x46e950: preserves model 318 animation state silently while
## rendering a real 3D volumetric explosion fireball + black mushroom smoke + flash light.
func spawn_fireball(at: Vector3, scale_val: float, slot := -1, crash_vel := Vector3.ZERO) -> void:
	if _fireball == null:
		if not FileAccess.file_exists(DataPaths.path("models/318.json")):
			return
		_fireball = _load(318)
		if _fireball == null:
			return
		for mi: MeshInstance3D in _fireball.find_children("*", "MeshInstance3D", true, false):
			mi.visible = false
		_fireball.top_level = true
		_fireball.visible = false
		_fireball.animate = false
		add_child(_fireball)
	if not (_fireball.visible and not _fireball.fx_anims_done()) or scale_val >= 0.2:
		var r := Vector3(_rng.randf_range(0.01, 1.0) * (-1.0 if _rng.randf() < 0.5 else 1.0),
				_rng.randf_range(0.01, 1.0) * (-1.0 if _rng.randf() < 0.5 else 1.0),
				_rng.randf_range(0.01, 1.0) * (-1.0 if _rng.randf() < 0.5 else 1.0))
		var f := Vector3(_rng.randf_range(0.01, 1.0) * (-1.0 if _rng.randf() < 0.5 else 1.0),
				_rng.randf_range(0.01, 1.0) * (-1.0 if _rng.randf() < 0.5 else 1.0),
				_rng.randf_range(0.01, 1.0) * (-1.0 if _rng.randf() < 0.5 else 1.0))
		var u := r.cross(f)
		if u.length_squared() < 1e-6:
			u = Vector3.UP
		r = f.cross(u).normalized()
		f = f.normalized()
		u = u.normalized()
		_fireball_basis = Basis(
			r * _rng.randf_range(scale_val, 1.5 * scale_val),
			u * _rng.randf_range(scale_val, 1.5 * scale_val),
			f * _rng.randf_range(scale_val, 1.5 * scale_val))
		_fireball_slot = slot
		_fireball_pos = at
		_fireball.transform = Transform3D(_fireball_basis, _fireball_pos)
		_fireball.reset_fx_anims(3.0)
		_fireball.visible = true
		_fireball.animate = true
	_spawn_volumetric_explosion(at, scale_val, crash_vel)


func _spawn_volumetric_explosion(at: Vector3, scale_val: float, crash_vel := Vector3.ZERO) -> void:
	if _explosion_shader == null:
		_explosion_shader = Shader.new()
		_explosion_shader.code = VOLUMETRIC_EXPLOSION_SHADER
	if _fire_box_mesh == null:
		_fire_box_mesh = BoxMesh.new()
		_fire_box_mesh.size = Vector3.ONE
	var mat := ShaderMaterial.new()
	mat.shader = _explosion_shader
	mat.render_priority = 5
	mat.set_shader_parameter("age_t", 0.0)
	mat.set_shader_parameter("seed_v", _rng.randf_range(0.1, 9.5))
	var box := MeshInstance3D.new()
	box.name = "VolumetricExplosion"
	box.mesh = _fire_box_mesh
	box.material_override = mat
	box.top_level = true
	box.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	box.extra_cull_margin = 16384.0
	var is_ignition := scale_val <= 0.15
	var max_r := clampf(scale_val * 7.5, 0.55, 0.95) if is_ignition else clampf(scale_val * 22.0, 4.4, 8.2)
	var dur := 0.45 if is_ignition else 2.6
	var spd := crash_vel.length()
	var dir := (crash_vel / spd) if spd > 0.5 else Vector3.ZERO
	var cap_spd := (minf(spd * 0.10, 8.0) if is_ignition else minf(spd * 0.22, EXPLOSION_MAX_SPEED)) if spd > 0.5 else 0.0
	var init_vel := dir * cap_spd + Vector3.UP * clampf(2.4 + cap_spd * 0.10, 2.4, 4.8)
	var init_stretch := minf(cap_spd / EXPLOSION_MAX_SPEED, 0.25) if is_ignition else clampf(cap_spd / EXPLOSION_MAX_SPEED, 0.0, 1.0)
	var ex_basis := Basis.IDENTITY
	if dir.length_squared() > 0.25:
		var z_axis := -dir.normalized()
		var up_ref := Vector3.UP if absf(z_axis.y) < 0.92 else Vector3.RIGHT
		var x_axis := up_ref.cross(z_axis).normalized()
		var y_axis := z_axis.cross(x_axis).normalized()
		ex_basis = Basis(x_axis, y_axis, z_axis)
	mat.set_shader_parameter("stretch", init_stretch)
	var init_scale := Vector3(max_r * 0.45 * 2.1, max_r * 0.45 * 2.1, max_r * 0.45 * (2.1 + 2.5 * init_stretch))
	var parent_node: Node = get_tree().current_scene if (is_inside_tree() and get_tree().current_scene != null) else self
	if parent_node.is_inside_tree():
		parent_node.add_child(box)
		box.global_transform = Transform3D(ex_basis.scaled_local(init_scale), at)
	else:
		box.transform = Transform3D(ex_basis.scaled_local(init_scale), at)
		parent_node.add_child(box)
	var light := OmniLight3D.new()
	light.name = "ExplosionFlash"
	light.light_color = Color(1.0, 0.52, 0.12)
	light.omni_range = max_r * 4.5
	light.omni_attenuation = 1.25
	var base_energy := 8.0 if is_ignition else 26.0
	light.light_energy = base_energy
	light.shadow_enabled = false
	if parent_node.is_inside_tree():
		parent_node.add_child(light)
		light.global_position = at
	else:
		light.position = at
		parent_node.add_child(light)
	_explosions.append({
		box = box, mat = mat, light = light,
		pos = at, start_pos = at, vel = init_vel, dir = dir,
		init_stretch = init_stretch, basis = ex_basis,
		age = 0.0, dur = dur, max_r = max_r, base_energy = base_energy,
	})


func _update_explosions(dt: float) -> void:
	for k in range(_explosions.size() - 1, -1, -1):
		var ex: Dictionary = _explosions[k]
		var age: float = float(ex.age) + dt
		var dur: float = float(ex.dur)
		ex.age = age
		var box: MeshInstance3D = ex.box
		var light: OmniLight3D = ex.light
		if age >= dur or not is_instance_valid(box):
			if is_instance_valid(box): box.queue_free()
			if is_instance_valid(light): light.queue_free()
			_explosions.remove_at(k)
			continue
		var vel: Vector3 = (ex.get("vel", Vector3.ZERO) as Vector3) * exp(-EXPLOSION_DRAG * dt)
		vel += Vector3.UP * (1.25 * dt)
		ex.vel = vel
		var pos: Vector3 = (ex.pos as Vector3) + vel * dt
		ex.pos = pos
		var t := clampf(age / dur, 0.0, 1.0)
		var grow := 1.0 - pow(1.0 - minf(age / (dur * 0.28), 1.0), 3.2)
		var cur_r := float(ex.max_r) * (0.28 + 0.72 * grow)
		var cur_stretch := float(ex.get("init_stretch", 0.0)) * exp(-1.6 * age)
		var ex_basis: Basis = ex.get("basis", Basis.IDENTITY)
		var box_scale := Vector3(cur_r * 2.1, cur_r * (2.1 + 0.30 * t), cur_r * (2.1 + 2.5 * cur_stretch))
		box.global_transform = Transform3D(ex_basis.scaled_local(box_scale), pos)
		var mat := ex.mat as ShaderMaterial
		mat.set_shader_parameter("age_t", t)
		mat.set_shader_parameter("stretch", cur_stretch)
		if is_instance_valid(light):
			var l_t := clampf(1.0 - age / (dur * 0.28), 0.0, 1.0)
			light.global_position = pos
			light.light_energy = float(ex.get("base_energy", 26.0)) * l_t * l_t
			light.visible = light.light_energy > 0.05


# Cockpit camera eye under the cockpit turner, on top of the pilot's head for every pod.
# Pilot geometry and any cockpit parts protruding above Anakin-height are split cleanly
# along a segment edge so cockpit ego mode hides only the obstructing upper shell.
func _add_eye(cockpit: Node3D, puppet: int) -> void:
	var b := _box(cockpit, _lean)
	# the pilot figure: textures from the pilot's own puppet model (pod_data 'puppet') or part59
	var skin := []
	var skin_ids := {}
	if FileAccess.file_exists(DataPaths.path("models/%d.json" % puppet)):
		var info = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("models/%d.json" % puppet)))
		for mi: Dictionary in info.materials:
			var tid := int(mi.get("tex", -1))
			if tid >= 0:
				skin_ids[tid] = true
				if OrigModel._textures.has(tid):
					skin.append(OrigModel._textures[tid])
	var head := Vector3(b.get_center().x, b.end.y, b.get_center().z)
	var tops := [-INF, -INF]                 # pilot, centre strip (no pilot found)
	var heads := [head, head]
	var all: Array[Node] = cockpit.find_children("*", "MeshInstance3D", true, false)
	for mi: MeshInstance3D in all:
		if mi.mesh == null or not _shown(mi, _lean):
			continue
		var xf := _rel(mi, _lean)
		var is_p59 := _has_ancestor_named(mi, cockpit, "part59")
		for si in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(si) as ShaderMaterial
			var tid := int(mat.get_meta("tex_id", -1)) if mat != null else -1
			var is_pilot: bool = is_p59 or (tid >= 0 and skin_ids.has(tid)) or (mat != null and mat.get_shader_parameter("tex") in skin)
			var k := 0 if is_pilot else 1
			for v: Vector3 in mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
				var p := xf * v
				if p.y > tops[k] and (k == 0 or absf(p.x - b.get_center().x) < EYE_STRIP * b.size.x):
					tops[k] = p.y
					heads[k] = p
	head = heads[0] if tops[0] > -INF else heads[1]
	# Underslung cockpits (e.g. Clegg Holdfast) hang the pilot below the entire painted fuselage;
	# seating the ego eye above the hull keeps the nose boom, canards, and cabin roof visible.
	var fwd_hull_total := 0
	var fwd_hull_above := 0
	if tops[0] > -INF and tops[1] > head.y + 1.0 * Pod.UNIT:
		for mi: MeshInstance3D in all:
			if mi.mesh == null or not _shown(mi, _lean):
				continue
			var xf := _rel(mi, _lean)
			var is_p59 := _has_ancestor_named(mi, cockpit, "part59")
			for si in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(si) as ShaderMaterial
				var tid := int(mat.get_meta("tex_id", -1)) if mat != null else -1
				var is_pilot: bool = is_p59 or (tid >= 0 and skin_ids.has(tid)) or (mat != null and mat.get_shader_parameter("tex") in skin)
				if is_pilot:
					continue
				for v: Vector3 in mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
					var p := xf * v
					if p.z < head.z - 0.1 * Pod.UNIT:
						fwd_hull_total += 1
						if p.y > head.y + 0.1 * Pod.UNIT:
							fwd_hull_above += 1
	var underslung := fwd_hull_total > 0 and float(fwd_hull_above) / float(fwd_hull_total) > 0.65
	eye = Node3D.new()
	_turners[2].add_child(eye)
	if underslung:
		rest_eye_local = Vector3(b.get_center().x, tops[1] + 0.35 * Pod.UNIT, head.z + 0.40 * Pod.UNIT)
	else:
		rest_eye_local = Vector3(head.x, head.y + EYE_HEAD * Pod.UNIT, head.z)
	eye.transform = _parent_xf_inv[2] * Transform3D(Basis.IDENTITY, rest_eye_local)
	var enclosed: bool = not underslung and float(tops[0]) > -INF and float(tops[1]) > head.y + 0.5 * Pod.UNIT
	_prepare_cockpit_ego_clip(cockpit, skin, skin_ids, rest_eye_local, EGO_CLIP_SLOPE_CANOPY if enclosed else EGO_CLIP_SLOPE)


static func _has_ancestor_named(node: Node, stop_at: Node, target_name: String) -> bool:
	var cur: Node = node
	while cur != null:
		if cur.name == target_name:
			return true
		if cur == stop_at:
			break
		cur = cur.get_parent()
	return false


static func _interp_attr(a: Variant, b: Variant, t: float, is_normal := false) -> Variant:
	if a is Vector3:
		var v: Vector3 = (a as Vector3).lerp(b as Vector3, t)
		return v.normalized() if is_normal and v.length_squared() > 1e-8 else v
	if a is Vector2:
		return (a as Vector2).lerp(b as Vector2, t)
	if a is Color:
		return (a as Color).lerp(b as Color, t)
	return a


static func _append_tri_to_buf(buf: Dictionary, verts: Array, norms: Array, cols: Array, uvs: Array, uv2s: Array,
		has_n: bool, has_c: bool, has_uv: bool, has_uv2: bool, idx_a: int, idx_b: int, idx_c: int) -> void:
	var p: PackedVector3Array = buf.pos
	p.append(verts[idx_a]); p.append(verts[idx_b]); p.append(verts[idx_c])
	if has_n:
		var n: PackedVector3Array = buf.nrm
		n.append(norms[idx_a]); n.append(norms[idx_b]); n.append(norms[idx_c])
	if has_c:
		var c: PackedColorArray = buf.col
		c.append(cols[idx_a]); c.append(cols[idx_b]); c.append(cols[idx_c])
	if has_uv:
		var u: PackedVector2Array = buf.uv
		u.append(uvs[idx_a]); u.append(uvs[idx_b]); u.append(uvs[idx_c])
	if has_uv2:
		var u2: PackedVector2Array = buf.uv2
		u2.append(uv2s[idx_a]); u2.append(uv2s[idx_b]); u2.append(uv2s[idx_c])


static func _build_buf_dict(has_n: bool, has_c: bool, has_uv: bool, has_uv2: bool) -> Dictionary:
	return {
		pos = PackedVector3Array(),
		nrm = PackedVector3Array() if has_n else null,
		col = PackedColorArray() if has_c else null,
		uv = PackedVector2Array() if has_uv else null,
		uv2 = PackedVector2Array() if has_uv2 else null,
	}


static func _commit_buf_surface(mesh: ArrayMesh, buf: Dictionary, mat: Material) -> void:
	var pos: PackedVector3Array = buf.pos
	if pos.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	if buf.nrm != null:
		arr[Mesh.ARRAY_NORMAL] = buf.nrm
	if buf.col != null:
		arr[Mesh.ARRAY_COLOR] = buf.col
	if buf.uv != null:
		arr[Mesh.ARRAY_TEX_UV] = buf.uv
	if buf.uv2 != null:
		arr[Mesh.ARRAY_TEX_UV2] = buf.uv2
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if mat != null:
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)


func _prepare_cockpit_ego_clip(cockpit: Node3D, skin: Array, skin_ids: Dictionary, eye_lean: Vector3, clip_slope := EGO_CLIP_SLOPE) -> void:
	_ego_hidden_meshes.clear()
	var min_clr := -0.04 * Pod.UNIT
	var all: Array[Node] = cockpit.find_children("*", "MeshInstance3D", true, false)
	for n: Node in all:
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or mi.name.ends_with("_EgoUpper"):
			continue
		var xf := _rel(mi, _lean)
		var is_p59 := _has_ancestor_named(mi, cockpit, "part59")
		var lower_mesh := ArrayMesh.new()
		var upper_mesh := ArrayMesh.new()
		var changed := false
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mi.mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				var raw := mi.mesh.surface_get_arrays(s)
				lower_mesh.add_surface_from_arrays(mi.mesh.surface_get_primitive_type(s), raw)
				if mat != null:
					lower_mesh.surface_set_material(lower_mesh.get_surface_count() - 1, mat)
				continue
			var tid := int(mat.get_meta("tex_id", -1)) if mat != null else -1
			var is_pilot: bool = is_p59 or (tid >= 0 and skin_ids.has(tid)) \
					or (mat is ShaderMaterial and (mat as ShaderMaterial).get_shader_parameter("tex") in skin)
			var a := mi.mesh.surface_get_arrays(s)
			var pts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			if pts.is_empty():
				continue
			if is_pilot:
				changed = true
				upper_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
				if mat != null:
					upper_mesh.surface_set_material(upper_mesh.get_surface_count() - 1, mat)
				continue
			var above_cnt := 0
			var below_cnt := 0
			var dists := PackedFloat32Array()
			dists.resize(pts.size())
			for vi in pts.size():
				var p := xf * pts[vi]
				var dxz := Vector2(p.x - eye_lean.x, p.z - eye_lean.z).length()
				var y_lim := eye_lean.y + minf(min_clr, clip_slope * dxz)
				var d := p.y - y_lim
				dists[vi] = d
				if d > 1e-4:
					above_cnt += 1
				elif d < -1e-4:
					below_cnt += 1
			if above_cnt == 0:
				lower_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
				if mat != null:
					lower_mesh.surface_set_material(lower_mesh.get_surface_count() - 1, mat)
				continue
			if below_cnt == 0:
				changed = true
				upper_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
				if mat != null:
					upper_mesh.surface_set_material(upper_mesh.get_surface_count() - 1, mat)
				continue
			# Surface crosses the Anakin-height boundary: split triangles along d = 0 for a clean edge.
			changed = true
			var has_n: bool = a[Mesh.ARRAY_NORMAL] != null and not (a[Mesh.ARRAY_NORMAL] as PackedVector3Array).is_empty()
			var has_c: bool = a[Mesh.ARRAY_COLOR] != null and not (a[Mesh.ARRAY_COLOR] as PackedColorArray).is_empty()
			var has_uv: bool = a[Mesh.ARRAY_TEX_UV] != null and not (a[Mesh.ARRAY_TEX_UV] as PackedVector2Array).is_empty()
			var has_uv2: bool = a[Mesh.ARRAY_TEX_UV2] != null and not (a[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).is_empty()
			var norms: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if has_n else PackedVector3Array()
			var cols: PackedColorArray = a[Mesh.ARRAY_COLOR] if has_c else PackedColorArray()
			var uvs: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if has_uv else PackedVector2Array()
			var uv2s: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2] if has_uv2 else PackedVector2Array()
			var idxs := PackedInt32Array()
			if a[Mesh.ARRAY_INDEX] != null and not (a[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
				idxs = a[Mesh.ARRAY_INDEX]
			else:
				idxs.resize(pts.size())
				for vi in pts.size():
					idxs[vi] = vi
			var lo_buf := _build_buf_dict(has_n, has_c, has_uv, has_uv2)
			var hi_buf := _build_buf_dict(has_n, has_c, has_uv, has_uv2)
			for t in range(0, idxs.size() - 2, 3):
				var i0 := idxs[t]
				var i1 := idxs[t + 1]
				var i2 := idxs[t + 2]
				var d0 := dists[i0]
				var d1 := dists[i1]
				var d2 := dists[i2]
				var a0 := d0 > 1e-4
				var a1 := d1 > 1e-4
				var a2 := d2 > 1e-4
				if not a0 and not a1 and not a2:
					_append_tri_to_buf(lo_buf, Array(pts), Array(norms), Array(cols), Array(uvs), Array(uv2s),
							has_n, has_c, has_uv, has_uv2, i0, i1, i2)
					continue
				if a0 and a1 and a2:
					_append_tri_to_buf(hi_buf, Array(pts), Array(norms), Array(cols), Array(uvs), Array(uv2s),
							has_n, has_c, has_uv, has_uv2, i0, i1, i2)
					continue
				# Cyclically order so either 1 vertex is above (split into 1 upper, 2 lower) or 2 above.
				var tri_i := [i0, i1, i2]
				var tri_d := [d0, d1, d2]
				var tri_a := [a0, a1, a2]
				var acnt := int(a0) + int(a1) + int(a2)
				var lone_above := acnt == 1
				var rot := 0
				for k in 3:
					if (lone_above and tri_a[k]) or (not lone_above and not tri_a[k]):
						rot = k
						break
				var ia: int = tri_i[rot]
				var ib: int = tri_i[(rot + 1) % 3]
				var ic: int = tri_i[(rot + 2) % 3]
				var da: float = tri_d[rot]
				var db: float = tri_d[(rot + 1) % 3]
				var dc: float = tri_d[(rot + 2) % 3]
				var tab := clampf(da / (da - db), 0.0, 1.0) if absf(da - db) > 1e-7 else 0.5
				var tac := clampf(da / (da - dc), 0.0, 1.0) if absf(da - dc) > 1e-7 else 0.5
				var pv := [pts[ia], pts[ib], pts[ic], pts[ia].lerp(pts[ib], tab), pts[ia].lerp(pts[ic], tac)]
				var nv := [norms[ia], norms[ib], norms[ic], _interp_attr(norms[ia], norms[ib], tab, true), _interp_attr(norms[ia], norms[ic], tac, true)] if has_n else []
				var cv := [cols[ia], cols[ib], cols[ic], _interp_attr(cols[ia], cols[ib], tab), _interp_attr(cols[ia], cols[ic], tac)] if has_c else []
				var uvv := [uvs[ia], uvs[ib], uvs[ic], _interp_attr(uvs[ia], uvs[ib], tab), _interp_attr(uvs[ia], uvs[ic], tac)] if has_uv else []
				var uv2v := [uv2s[ia], uv2s[ib], uv2s[ic], _interp_attr(uv2s[ia], uv2s[ib], tab), _interp_attr(uv2s[ia], uv2s[ic], tac)] if has_uv2 else []
				var lone_buf := hi_buf if lone_above else lo_buf
				var pair_buf := lo_buf if lone_above else hi_buf
				_append_tri_to_buf(lone_buf, pv, nv, cv, uvv, uv2v, has_n, has_c, has_uv, has_uv2, 0, 3, 4)
				_append_tri_to_buf(pair_buf, pv, nv, cv, uvv, uv2v, has_n, has_c, has_uv, has_uv2, 3, 1, 2)
				_append_tri_to_buf(pair_buf, pv, nv, cv, uvv, uv2v, has_n, has_c, has_uv, has_uv2, 3, 2, 4)
			_commit_buf_surface(lower_mesh, lo_buf, mat)
			_commit_buf_surface(upper_mesh, hi_buf, mat)
		if not changed:
			continue
		if lower_mesh.get_surface_count() == 0:
			_ego_hidden_meshes.append(mi)
		else:
			mi.mesh = lower_mesh
			if upper_mesh.get_surface_count() > 0:
				var upper_mi := MeshInstance3D.new()
				upper_mi.name = "%s_EgoUpper" % mi.name
				upper_mi.mesh = upper_mesh
				upper_mi.transform = mi.transform
				upper_mi.cast_shadow = mi.cast_shadow
				mi.get_parent().add_child(upper_mi)
				_ego_hidden_meshes.append(upper_mi)


func set_cockpit_ego_hidden(hide: bool) -> void:
	if _ego_hidden_active == hide:
		return
	_ego_hidden_active = hide
	var normal_shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if OrigModel.shaded else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi: MeshInstance3D in _ego_hidden_meshes:
		if not is_instance_valid(mi):
			continue
		if hide:
			if OrigModel.shaded:
				mi.visible = true
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			else:
				mi.visible = false
		else:
			mi.visible = true
			mi.cast_shadow = normal_shadow


## Debug: the cockpit's box and the eye in pod space, m.
func eye_state() -> String:
	var b := _box(_turners[2], _lean)
	var e := _rel(eye, _lean).origin
	return "box %s..%s eye %s" % [b.position, b.end, e]


# Puts n under a turner node that moves it in _lean space (race animations, spin-out).
func _add_turner(n: Node3D) -> void:
	var parent := n.get_parent() as Node3D
	if parent == null:
		parent = _lean
	else:
		parent.remove_child(n)
	var w := Node3D.new()
	parent.add_child(w)
	w.add_child(n)
	_turners.append(w)
	_pivots.append(_box(n, _lean).get_center())
	var pxf := _rel(parent, _lean)
	_parent_xf.append(pxf)
	_parent_xf_inv.append(pxf.affine_inverse())
	_d.append(Transform3D.IDENTITY)


# The game's beam model along x, mesh.size.x long, at full width (see _place_binders).
func _binder(mesh: BoxMesh, at: Vector3) -> Node3D:
	var b := Node3D.new()
	b.position = at
	_lean.add_child(b)
	var beam := _binder_model(b)
	beam._root.transform = Transform3D(Basis(Vector3.UP * 0.2 * Pod.UNIT, Vector3.BACK * Pod.UNIT,
			Vector3.RIGHT * mesh.size.x * 0.05), Vector3.ZERO)
	for ent: Dictionary in _coupling_entries:
		if ent.parent == b:
			var box := ent.box as MeshInstance3D
			var mat := ent.mat as ShaderMaterial
			box.transform = Transform3D(Basis(Vector3.UP * (1.8 * Pod.UNIT), Vector3.BACK * (1.8 * Pod.UNIT),
					Vector3.RIGHT * maxf(mesh.size.x, 0.2)), Vector3.ZERO)
			mat.set_shader_parameter("arc_span", maxf(mesh.size.x, 0.4))
	for mi: GeometryInstance3D in beam.find_children("*", "GeometryInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return b


## Model 146 node 2 is the broad texture-1411 pink halo; strip meshes are hidden while keeping
## OrigModel frames animating for state parity, and replaced by a non-repeating 3D volumetric
## plasma-lightning shader + hull omni light.
func _binder_model(parent: Node3D) -> OrigModel:
	var beam := OrigModel.create(BINDER_MODEL)
	beam.animate = false
	if beam.nodes.size() > 2:
		beam.nodes[2].visible = false
	for mi: MeshInstance3D in beam.find_children("*", "MeshInstance3D", true, false):
		mi.visible = false
	beam.set_emission_boost(2.4)
	parent.add_child(beam)
	if _coupling_shader_shared == null:
		_coupling_shader_shared = Shader.new()
		_coupling_shader_shared.code = VOLUMETRIC_COUPLING_SHADER
	_coupling_shader = _coupling_shader_shared
	if _fire_box_mesh == null:
		_fire_box_mesh = BoxMesh.new()
		_fire_box_mesh.size = Vector3.ONE
	var cmat := ShaderMaterial.new()
	cmat.shader = _coupling_shader
	cmat.render_priority = 3
	var seed_v := _rng.randf_range(0.5, 40.0)
	cmat.set_shader_parameter("arc_span", 2.0)
	cmat.set_shader_parameter("power_load", 1.0)
	cmat.set_shader_parameter("startup", 1.0)
	cmat.set_shader_parameter("seed_v", seed_v)
	cmat.set_shader_parameter("dist_fade", 1.0)
	var vol_box := MeshInstance3D.new()
	vol_box.name = "CouplingVol"
	vol_box.mesh = _fire_box_mesh
	vol_box.material_override = cmat
	vol_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vol_box.extra_cull_margin = 16384.0
	vol_box.scale = Vector3(9.0, 1.8, 20.0)
	parent.add_child(vol_box)
	var light := OmniLight3D.new()
	light.name = "CouplingLight"
	light.top_level = true
	light.light_color = _binder_colour()
	light.light_energy = 1.2
	light.omni_range = 6.0
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 50.0
	light.distance_fade_length = 15.0
	parent.add_child(light)
	_binder_lights.append(light)
	_coupling_entries.append({
		parent = parent,
		box = vol_box,
		mat = cmat,
		light = light,
		seed = seed_v,
	})
	return beam


static func _binder_colour() -> Color:
	var texture := OrigModel._texture(815)  # actual first frame of both strip animations
	if texture == null:
		return Color.WHITE
	var image := texture.get_image()
	var sum := Vector3.ZERO
	var weight := 0.0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			if c.a < 0.2 or c.r + c.g + c.b < 1.5:
				continue
			sum += Vector3(c.r, c.g, c.b) * c.a
			weight += c.a
	return Color(sum.x / weight, sum.y / weight, sum.z / weight) if weight > 0.0 else Color.WHITE


# Binder between the facing sides of two engine boxes, a quarter back from their fronts.
func _binder_between(a: AABB, c: AABB) -> Node3D:
	if a.get_center().x > c.get_center().x:
		var t := a
		a = c
		c = t
	var z := minf(a.position.z, c.position.z) + 0.25 * minf(a.size.z, c.size.z)
	var p := Vector3(a.end.x, a.get_center().y, z)
	var q := Vector3(c.position.x, c.get_center().y, z)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(maxf(p.distance_to(q), 0.2), 0.02, 0.13)
	var b := _binder(mesh, (p + q) * 0.5)
	b.basis = Basis(Quaternion(Vector3.RIGHT, (q - p).normalized()))
	return b


# swrModel_DeformPoddConnectionMesh 0x481c30 rebuilds cables 10/11 as a three-sided tube of nine
# rings from the cockpit (y 0) to the engine (y −100): cross-section 0x4c7c30, colours 0x4c7c78
# (grey ridge, black underside). The inner rings crowd the quarter points and sag by
# −100·A·sin(64ths of a turn); blend shape 0 is that sag at A = 1 (the original rounds to units).
static func _cable_tube() -> ArrayMesh:
	if _tube:
		return _tube
	const RING := [Vector3(0, 0, 0), Vector3(20, 0, -20), Vector3(-20, 0, -20)]
	const FACES := [0, 2, 5, 5, 3, 0, 3, 4, 1, 1, 0, 3, 2, 1, 4, 4, 5, 2]   # per segment, stride 3
	var shapes := [PackedVector3Array(), PackedVector3Array()]          # straight, full sag
	for i in 9:
		var t := i * 0.125
		if t > 0.1 and t < 0.4:
			t = (t - 0.25) * 0.75 + 0.25
		elif t > 0.6 and t < 0.99:
			t = (t - 0.75) * 0.75 + 0.75
		var y := float(int(-100.0 * t))
		var dz := -100.0 * sin(int(64.0 * t + 0.5) * TAU / 64.0)
		for v: Vector3 in RING:
			shapes[0].append(Vector3(v.x, y, v.z))
			shapes[1].append(Vector3(v.x, y, v.z + dz))
	var out := []
	for src: PackedVector3Array in shapes:
		var pos := PackedVector3Array()
		var nrm := PackedVector3Array()
		for s in 8:
			for f in 6:
				var a := src[s * 3 + FACES[f * 3]]
				var b := src[s * 3 + FACES[f * 3 + 1]]
				var c := src[s * 3 + FACES[f * 3 + 2]]
				var n := (b - a).cross(c - a).normalized()
				pos.append_array([a, c, b])               # Godot's front faces wind the other way
				nrm.append_array([n, n, n])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = pos
		arr[Mesh.ARRAY_NORMAL] = nrm
		out.append(arr)
	var col := PackedColorArray()
	for s in 8:
		for f in 6:
			for k in [0, 2, 1]:
				col.append(Color8(128, 128, 128) if FACES[f * 3 + k] % 3 == 0 else Color.BLACK)
	out[0][Mesh.ARRAY_COLOR] = col
	var uv := PackedVector2Array()
	uv.resize(col.size())
	out[0][Mesh.ARRAY_TEX_UV] = uv
	_tube = ArrayMesh.new()
	_tube.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	var base_pos: PackedVector3Array = out[0][Mesh.ARRAY_VERTEX]
	var base_nrm: PackedVector3Array = out[0][Mesh.ARRAY_NORMAL]
	var sag_pos: PackedVector3Array = out[1][Mesh.ARRAY_VERTEX]
	var sag_nrm: PackedVector3Array = out[1][Mesh.ARRAY_NORMAL]
	var delta_pos := PackedVector3Array()
	var delta_nrm := PackedVector3Array()
	delta_pos.resize(base_pos.size())
	delta_nrm.resize(base_nrm.size())
	for k in base_pos.size():
		delta_pos[k] = sag_pos[k] - base_pos[k]
		delta_nrm[k] = sag_nrm[k] - base_nrm[k]
	out[1][Mesh.ARRAY_VERTEX] = delta_pos
	out[1][Mesh.ARRAY_NORMAL] = delta_nrm
	_tube.add_blend_shape("sag")
	_tube.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out[0], [out[1]])
	return _tube


func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


# Transform of n relative to its ancestor anc (works before the pod is in the tree).
static func _rel(n: Node, anc: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	while n and n != anc:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


static func _shown(n: Node, anc: Node) -> bool:
	while n and n != anc:
		if n is Node3D and not (n as Node3D).visible:
			return false
		n = n.get_parent()
	return true


# Bounds of the shown meshes under n, in the space of anc.
static func _box(n: Node3D, anc: Node, hidden := false) -> AABB:
	var box := AABB()
	var first := true
	var all: Array[Node] = n.find_children("*", "MeshInstance3D", true, false)
	if n is MeshInstance3D:
		all.append(n)
	for mi: MeshInstance3D in all:
		if mi.mesh == null or not (hidden or _shown(mi, anc)):
			continue
		var b: AABB = _rel(mi, anc) * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func animate(pod: Pod, dt: float) -> void:
	_t += dt
	var q_fx := clampi(Controls.graphics_quality, 0, 2)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var d2_cam := cam.global_position.distance_squared_to(pod.global_position) if cam != null else 0.0
	var behind_cam := pod.ai and cam != null and d2_cam > 25.0 * 25.0 and cam.is_position_behind(pod.global_position)
	var far_off := pod.ai and cam != null and (d2_cam > 180.0 * 180.0 or (d2_cam > 28.0 * 28.0 and behind_cam))
	var shadow_d := (39.0 if _shadow_on else 35.0) if q_fx == 0 else ((59.0 if _shadow_on else 55.0) if q_fx == 1 else (79.0 if _shadow_on else 75.0))
	var want_shadow := (not pod.ai) or cam == null or (d2_cam <= shadow_d * shadow_d and not behind_cam)
	if want_shadow != _shadow_on:
		_shadow_on = want_shadow
		var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for gi: GeometryInstance3D in _shadow_meshes:
			if is_instance_valid(gi):
				gi.cast_shadow = mode
	if not pod.dead:
		var live_v := pod.velocity_dir * Pod.UNIT
		if live_v.length_squared() < 0.25 and absf(pod.speed_value) > 1.0:
			live_v = -pod.global_basis.z * (pod.speed_value * Pod.UNIT)
		_last_live_vel = live_v if live_v.length_squared() >= 0.25 else Vector3.ZERO
	var skip_rig := far_off and not pod.dead and not pod.exploding and pod.exploded_side == 0 and not _debris_was_dead
	if not skip_rig:
		for i in _d.size():
			_d[i] = Transform3D.IDENTITY
		_bank(pod, dt)
		_engines(pod, dt)
		_cockpit(pod, dt)
	else:
		_spring_on = false
	var steer_d := 45.0 if q_fx == 0 else (80.0 if q_fx == 1 else 130.0)
	if not far_off and (not pod.ai or cam == null or d2_cam <= steer_d * steer_d):
		_steer(pod, dt)
	if not far_off:
		_exhaust(pod, cam, d2_cam, behind_cam)
	else:
		for core in _ex_cores:
			if core.visible:
				core.visible = false
		for l in _lights:
			if l.visible:
				l.visible = false
				l.light_energy = 0.0

	# Dead or invincible: the pod's lighting runs a 4 Hz sawtooth from bright to black.
	var k := 1.0
	if pod.dead or pod.invincible:
		var x := pod.invinc_timer * 4.0
		k = x - floorf(x)
	if k != _fade:
		_fade = k
		_metal.albedo_color = METAL * k
		_dark.albedo_color = DARK * k
		for o in _origs:
			o.set_fade(k)
		for s_list: Array in _eng_cloned_mats:
			for cmat: ShaderMaterial in s_list:
				cmat.set_shader_parameter("fade", k)
	_spin_out(pod, pod.exploded_side, dt)
	_update_debris(pod)
	if not skip_rig:
		# second pair: the same turn as its engine, about its own centre, and the same shift
		for p: Array in _pairs:
			var e: Transform3D = _d[p[1]]
			var shift := e.origin - (_pivots[p[1]] - e.basis * _pivots[p[1]])
			_d[p[0]] = Transform3D(e.basis, _pivots[p[0]] - e.basis * _pivots[p[0]] + shift)
			_turners[p[0]].visible = _turners[p[1]].visible
		for i in _turners.size():
			_turners[i].transform = _parent_xf_inv[i] * _d[i] * _parent_xf[i]
		for i in _exhausts.size():
			_exhausts[i].transform = _d[_ex_turner[i]] * _ex_base[i]
			if i >= 2:
				_exhausts[i].visible = _turners[_ex_turner[i]].visible
		for s_idx in mini(_eng_fx_mounts.size(), _d.size()):
			_eng_fx_mounts[s_idx].transform = _d[s_idx]
			if s_idx < _turners.size():
				_eng_fx_mounts[s_idx].visible = _turners[s_idx].visible
	if not far_off:
		if not _fire_eng.is_empty():
			_engine_fire(pod, dt, cam, d2_cam)
		_exhaust_smoke(pod, dt, cam, d2_cam)
		var cable_d := 65.0 if q_fx == 0 else (100.0 if q_fx == 1 else 140.0)
		if not _cables.is_empty() and (not pod.ai or cam == null or d2_cam <= cable_d * cable_d):
			_stretch_cables(pod, cam, d2_cam)
		if not _binders.is_empty():
			_place_binders(pod, cam, d2_cam, behind_cam)
		for light: OmniLight3D in _binder_lights:
			if light.visible:
				light.global_position = (light.get_parent() as Node3D).global_position
		if not _fire_eng.is_empty():
			_flame_fire(pod, dt, cam, d2_cam)
			_crash_fire(pod, dt)
			_scrape_sparks(pod)
	else:
		_clear_trails()
		for ent: Dictionary in _coupling_entries:
			var bx := ent.box as MeshInstance3D
			if bx.visible:
				bx.visible = false
		for bd: Array in _binders:
			for mi: Node3D in (bd[0] as Node3D).get_children():
				if mi.visible:
					mi.visible = false
		for light: OmniLight3D in _binder_lights:
			if light.visible:
				light.visible = false
				light.light_energy = 0.0
	_update_explosions(dt)
	_sync_proc_active()


## Scrape sparks, model 49 (pod parts 0x41/0x42). swrRace_SetupScrapeSpray 0x477850 lays
## them on the hit with BuildBasisFromDirection 0x481100: y against the spray, x along the
## pod (world up when the spray runs along it), scaled (s, s2, s2) with s2 = min(s, 0.2), half
## the time both by 0.25..0.75. swrRace_UpdateScrapeSparks 0x46ee20 shows them for that
## frame only, wall sparks ×3, bump sparks ×2, kept inside the engines' outer edges
## (ApplyEngineProximityPush 0x46ecd0). Their sound (tag 0x3c) waits for the sound step.
func _scrape_sparks(pod: Pod) -> void:
	for side in 2:
		var q = pod.scrape_spray[side]
		pod.scrape_spray[side] = null
		var mdl := _sparks[side]
		if q == null or pod.dead or pod.exploding:
			if mdl:
				mdl.visible = false
			continue
		if mdl == null:
			mdl = OrigModel.create(SPARK_MODEL)
			mdl.set_emission_boost(2.6)
			for mi in mdl.find_children("*", "MeshInstance3D", true, false):
				(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mdl.top_level = true
			mdl.visible = false
			add_child(mdl)
			_sparks[side] = mdl
		var s: float = q.s
		var s2 := minf(s, 0.2)
		if _rng.randf() < 0.5:
			var r := 0.25 + _rng.randf() * 0.5
			s *= r
			s2 *= r
		var dir: Vector3 = q.dir
		var p: Vector3 = q.pos + dir * float(q.len)
		var ref := -pod.global_basis.z.normalized()
		var dd := dir.dot(ref)
		var r0 := ref if dd > -0.95 and dd < 0.95 else Vector3.UP
		var r1 := -dir
		var r2 := r0.cross(r1).normalized()
		r0 = r1.cross(r2).normalized()
		if _pilot != 14:
			p = _edge_push(p)
		var k := (3.0 if side == 0 else 2.0) * Pod.UNIT
		r0 *= s * k
		r1 *= s2 * k
		r2 *= s2 * k
		var was := mdl.visible
		mdl.global_transform = Transform3D(Basis(r0, r2, -r1), p * Pod.UNIT)
		mdl.visible = true
		if not was:
			mdl.reset_physics_interpolation()


## 0x46ecd0: past the outer side of the nearer engine (half the width), back onto it.
func _edge_push(p: Vector3) -> Vector3:
	var e1 := _scrape_eng[0].global_transform
	var e2 := _scrape_eng[1].global_transform
	var x1 := e1.basis.x.normalized()
	var x2 := e2.basis.x.normalized()
	var d1 := (p - e1.origin / Pod.UNIT).dot(x1)
	var d2 := (p - e2.origin / Pod.UNIT).dot(x2)
	if d2 * d2 > d1 * d1:
		var t := 0.5 * _scrape_w - d1
		if t < 0.0:
			p += x1 * t
	else:
		var t := -d2 - 0.5 * _scrape_w
		if t > 0.0:
			p += x2 * t
	return p


# swrRace_UpdateEnergyBinder 0x472750: the beam model sits midway between its two engine ends,
# its z along d (L to R end) scaled to |d|·0.05 (the mesh is 20 long), y = d × up (level),
# x = d × y scaled 0.2. It lights s = G² after the start (hidden below 0.01), runs out to full
# length by 8s and to full width by 0.1s. The original's G counts from the pre-race sweep,
# staggered 0.1 s per racer; here the model's own clock.
func _place_binders(pod: Pod = null, cam_in: Camera3D = null, d2_in := -1.0, behind_in := false) -> void:
	var q_fx := clampi(Controls.graphics_quality, 0, 2)
	var binder_start := 45.0 if q_fx == 0 else (65.0 if q_fx == 1 else 75.0)
	var binder_span := 30.0 if q_fx == 0 else (40.0 if q_fx == 1 else 50.0)
	var binder_light_d2 := (900.0 if q_fx == 0 else (1600.0 if q_fx == 1 else 2500.0)) if (pod != null and pod.ai) else (1600.0 if q_fx == 0 else (3025.0 if q_fx == 1 else 4900.0))
	var cam := cam_in if d2_in >= 0.0 else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var d2_cam := d2_in if d2_in >= 0.0 else (cam.global_position.distance_squared_to(global_position) if cam != null else 0.0)
	var d_cam := sqrt(d2_cam) if cam != null else 0.0
	var dist_fade := 1.0 if cam == null else clampf(1.0 - (d_cam - binder_start) / binder_span, 0.0, 1.0)
	var is_behind := behind_in if d2_in >= 0.0 else (pod != null and pod.ai and cam != null and d2_cam > 20.0 * 20.0 and cam.is_position_behind(global_position))
	var light_near := cam == null or (d2_cam <= binder_light_d2 and (pod == null or not pod.ai or d2_cam <= 20.0 * 20.0 or not is_behind))
	if dist_fade <= 0.01 and cam != null:
		for ent: Dictionary in _coupling_entries:
			(ent.box as MeshInstance3D).visible = false
			var bl := ent.light as OmniLight3D
			bl.visible = false
			bl.light_energy = 0.0
		for bd: Array in _binders:
			for mi: Node3D in (bd[0] as Node3D).get_children():
				mi.visible = false
		return
	var root := _origs[0]._root
	var up := (root.global_basis.inverse() * Vector3.UP).normalized() if is_inside_tree() else Vector3.BACK
	var e: Array = BINDER_END[_row]
	var s := _t * _t
	var w := minf(8.0 * s, 1.0)
	var h := minf(0.1 * s, 1.0)
	var load := 1.0
	if pod != null:
		var pwr := clampf(pod.throttle, 0.0, 1.0)
		var boost := 0.45 if (pod.boosting or pod.start_boost) else 0.0
		var dmg := maxf(pod.damage_left, pod.damage_right) * 0.35
		load = 0.60 + pwr * 0.50 + boost + dmg
	var startup := clampf(minf(w, h), 0.0, 1.0)
	for bd: Array in _binders:
		var b: Node3D = bd[0]
		if not b.visible:
			continue
		for mi: Node3D in b.get_children():
			mi.visible = s >= 0.01
		var pa := _rel(bd[1], root) * Vector3(-e[0], e[1], e[2])
		var pb := _rel(bd[2], root) * Vector3(e[0], e[1], e[2])
		var d := pa - pb
		var z := d.normalized()
		var y := z.cross(up).normalized()
		var base_xf := bd[3] as Transform3D
		b.transform = base_xf * Transform3D(Basis(z.cross(y) * 0.2 * h, y * h, d * 0.05 * w), (pa + pb) * 0.5)
		var world_span := (base_xf.basis * d).length() * w
		for ent: Dictionary in _coupling_entries:
			if ent.parent == b:
				var vol_box := ent.box as MeshInstance3D
				var cmat := ent.mat as ShaderMaterial
				var light := ent.light as OmniLight3D
				var seed_v := float(ent.seed)
				vol_box.scale = Vector3(9.0, 1.8, 20.0)
				cmat.set_shader_parameter("arc_span", maxf(world_span, 0.4))
				cmat.set_shader_parameter("power_load", load)
				cmat.set_shader_parameter("startup", startup)
				cmat.set_shader_parameter("dist_fade", dist_fade)
				light.visible = s >= 0.01 and light_near
				if light.visible:
					light.light_energy = clampf((1.05 + 0.34 * load) * (0.86 + 0.28 * sin(_t * 47.0 + seed_v * 11.0)), 0.60, 2.1)
				else:
					light.light_energy = 0.0


# swrRace_BuildStretchedQuad 0x46f0e0: each cable runs from its point on the cockpit to its point
# on the engine; x = y × world up, unnormalized, so a steep cable thins; z = x × y. The original
# hides them beyond 75 units from the camera, here they stay.
func _stretch_cables(pod: Pod, cam_in: Camera3D = null, d2_in := -1.0) -> void:
	var root := _origs[0]._root
	var up := (root.global_basis.inverse() * Vector3.UP).normalized()
	var ce: Array = CABLE_ENDS[_row]
	var cxf := _rel(_cockpit_part, root)
	# DeformPoddConnectionMesh: the sag fades out with the camera distance (racer +0x1998, units)
	var cam := cam_in if d2_in >= 0.0 else (get_viewport().get_camera_3d() if is_inside_tree() else null)
	var d_m := sqrt(d2_in) if d2_in >= 0.0 else (cam.global_position.distance_to(global_position) if cam != null else 1e9)
	var dist := float(int(d_m / Pod.UNIT)) if cam != null else 1e9
	var near := 1.0 - (dist / 50.0) ** 2 if dist < 50.0 else 0.0
	for c: Array in _cables:
		var n: Node3D = c[0]
		if not n.visible:
			continue
		var p0 := cxf * Vector3(ce[0] * c[2], ce[1], ce[2])
		var p1 := _rel(c[1], root) * Vector3(ce[3] * c[2], ce[4], ce[5] * c[3])
		var y := (p0 - p1).normalized()
		var x := y.cross(up)
		n.transform = c[4] * Transform3D(Basis(x * 0.004, (p0 - p1) * 0.01, x.cross(y) * 0.004), p0)
		if c[5]:
			# 0.3, more on the side the pod turns toward, at most 1
			var v: float = pod.turn_rate * (-0.03 if c[2] > 0.0 else 0.03)
			(c[5] as MeshInstance3D).set_blend_shape_value(0, minf(0.3 * v if v > 1.0 else 0.3, 1.0) * near if near >= 0.1 else 0.0)


# swrRace_CalculateTiltFromTurn 0x477ad0: the bank eases toward −turnRate/maxTurnRate · 70 deg
# (AI 300, both capped at 80) at 5/s; the change kicks the rest of the tilt by −0.2·Δ. In the
# original AlignToSurface pulls that rest back; here it decays at 5/s (approximation).
func _bank(pod: Pod, dt: float) -> void:
	if pod.zon or pod.zoff:
		var decay := exp(-10.0 * dt)
		_tilt_target *= decay
		_tilt_rest *= decay
		_lean.rotation.z = -deg_to_rad(_tilt_target + _tilt_rest)
		return
	var max_angle := 70.0 if pod.controller is PodController.Player else 300.0
	var prev := _tilt_target
	var t := clampf(-pod.turn_rate / maxf(pod.stats.max_turn_rate, 0.001) * max_angle, -80.0, 80.0)
	_tilt_target += (t - _tilt_target) * dt * 5.0
	_tilt_rest = (_tilt_rest - (_tilt_target - prev) * 0.2) * exp(-5.0 * dt)
	# the roll buttons pull the whole tilt toward ±80 by |tiltManualMult| (not on magnet ground)
	var m := pod.tilt_manual
	if m != 0.0 and not pod.magnet:
		var z := _tilt_target + _tilt_rest
		_tilt_rest += (m * 80.0 - z) * absf(m)
	_lean.rotation.z = -deg_to_rad(_tilt_target + _tilt_rest)


# PoddAnimateEngines 0x470ae0, AnimateEngineWobble 0x46e2c0, TiltEngines 0x46dcd0.
func _engines(pod: Pod, dt: float) -> void:
	if _turners.size() < 3 or _pilot == ONE_PIECE:
		return
	var tilt := _tilt_target + _tilt_rest
	# engines hang half back against the bank
	for i in 2:
		_turn(i, Vector3.BACK, tilt * 0.5)
	# nose up: both engines tip up a further 15 deg per unit pitch, the outer one more
	var a := -15.0 * pod.pitch if pod.pitch < 0.0 and pod.speed_value >= 100.0 else 0.0
	_engine_pitch += (a - _engine_pitch) * (1.0 - pow(0.9, dt * Pod.FRAME_RATE))
	var tt := tilt / 45.0
	var tri := func(x: float) -> float: return x if x >= 0.0 and x <= 1.0 else (2.0 - x if x > 1.0 and x <= 2.0 else 0.0)
	_turn(0, Vector3.RIGHT, (1.0 + tri.call(tt) * 0.5) * _engine_pitch)
	_turn(1, Vector3.RIGHT, (1.0 + tri.call(-tt) * 0.5) * _engine_pitch)
	# wobble: own phase per part, calmer above 200
	_phase += Vector3.ONE * dt
	_amp = clampf(_amp + (-0.5 if pod.speed_value > 200.0 else 0.5) * dt, 0.4, 1.0)
	var up := (_engine_pitch * 0.01) * Pod.UNIT
	_d[0].origin.y += up + sin(deg_to_rad(_phase.x * 72.0)) * _amp * 0.4 * Pod.UNIT
	_d[1].origin.y += up + sin(deg_to_rad(_phase.y * 79.2)) * _amp * 0.4 * Pod.UNIT
	_d[2].origin.y += sin(deg_to_rad(_phase.z * 86.4)) * _amp * 0.2 * Pod.UNIT
	# a hit shoves the impacted engine inward toward the other engine, up to one unit
	var v := pod.global_basis.inverse() * (pod.velocity_collision + pod.velocity_collision_op)
	var l := v.length_squared()
	if l > 0.5:
		var push := v.normalized() * l / (l + 30.0) * Pod.UNIT
		_d[1 if v.x < 0.0 else 0].origin += push


# PoddAnimateEngines 0x470ae0: the cockpit's turn lags ~5 frames (lagged basis + 0.2 current),
# its position hangs on a spring (k 20, Decelerator 10) that a change of gravity along the pod's
# up axis jerks; the spring's vertical speed pitches it (−2 deg per unit/s, ±50).
func _cockpit(pod: Pod, dt: float) -> void:
	if _turners.size() < 3 or dt <= 0.0 or _pilot == ONE_PIECE:
		return
	var cur := _lean.global_basis.orthonormalized()
	_lag.append(cur)
	var lag_frames := maxi(roundi(5.0 / maxf(dt * Pod.FRAME_RATE, 0.1)), 1) + 1
	while _lag.size() > lag_frames:
		_lag.pop_front()
	var calm_ego := _ego_hidden_active and Controls.cockpit_comfort
	var b := _lag[0]
	var mix := Basis(b.x * 0.25 + cur.x * 0.75, b.y * 0.25 + cur.y * 0.75, b.z * 0.25 + cur.z * 0.75).orthonormalized() \
			if calm_ego else Basis(b.x + cur.x * 0.2, b.y + cur.y * 0.2, b.z + cur.z * 0.2).orthonormalized()
	var r := cur.inverse() * mix
	_d[2] = Transform3D(r, _pivots[2] - r * _pivots[2]) * _d[2]
	var rel := cur * _pivots[2]
	var grav_dir := -pod.global_basis.y.normalized() if pod.zon else Vector3.DOWN
	var g := cur.y.dot(grav_dir)
	if not _spring_on:
		_spring_on = true
		_spring_pos = rel
		_spring_vel = Vector3.ZERO
		_last_g = g
	rel += cur.y * (g - _last_g) * 50.0 * Pod.UNIT
	_last_g = g
	var d := rel - _spring_pos
	if d.length() > 5.0:                     # respawn or a hard snap: start over
		_spring_pos = rel
		_spring_vel = Vector3.ZERO
		d = Vector3.ZERO
	_spring_vel += d * dt * 20.0
	_spring_vel *= Pod._decel(10.0, dt)
	_spring_pos += _spring_vel * dt
	var off := cur.inverse() * (_spring_pos - cur * _pivots[2])
	_d[2].origin += off.limit_length(_slack * Pod.UNIT)
	var p := clampf(-2.0 * (_spring_vel / Pod.UNIT).dot(grav_dir), -50.0, 50.0)
	if calm_ego:
		p = clampf(p * 0.15, -4.5, 4.5)
	elif _ego_hidden_active:
		p = clampf(p * 0.35, -10.0, 10.0)
	_turn(2, Vector3.RIGHT, p)
	if calm_ego:
		_turn(2, Vector3.BACK, (_tilt_target + _tilt_rest) * 0.75)
	elif _ego_hidden_active:
		_turn(2, Vector3.BACK, (_tilt_target + _tilt_rest) * 0.55)
	# 0x47143c: the slower the pod, the further the cockpit sinks toward the ground under the
	# pod's centre (shadow point 0, pod+0x12c8; −100000 without ground): t = 1 − speed·0.005,
	# 0.5·clamp(Δz·t², ±12) units, kept in pod+0x19b4 for the camera height.
	var t := 0.0 if (pod.zon or pod.zoff) else clampf(1.0 - pod.speed_value * 0.005, 0.0, 1.0)
	var sag := 0.0
	if t > 0.0:
		var cy := (_lean.global_transform * (_d[2] * _pivots[2])).y / Pod.UNIT
		var gy := -Pod.NO_GROUND
		if pod.ground_dist < Pod.NO_GROUND:
			var down := -pod.up if pod.magnet else Vector3.DOWN
			gy = pod.global_position.y / Pod.UNIT + down.y * pod.ground_dist
		sag = clampf((gy - cy) * t * t, -12.0, 12.0) * 0.5
		_d[2].origin += _lean.global_basis.inverse() * Vector3(0.0, sag * Pod.UNIT, 0.0)
	pod.cockpit_sag = sag


# swrRace_PoddAnimateSteeringParts 0x472a50: flaps and scoops follow the steer target and open
# on braking; some pods spin a part with speed. The original skips it beyond lodDistance 75.
func _steer(pod: Pod, dt: float) -> void:
	if _steer_nodes.is_empty():
		return
	var x := clampf(pod.turn_rate_target * -0.05, -1.0, 1.0)
	_steer_step(pod, 1, 40.0 * x, 0.0, 75.0, 75.0, -40.0, 40.0, dt)
	_steer_step(pod, 2, 0.0, 45.0, 20.0, 50.0, 0.0, 30.0, dt)
	_steer_step(pod, 3, 30.0 * x, 45.0, 20.0, 50.0, 0.0, 30.0, dt)
	_steer_step(pod, 4, -30.0 * x, 45.0, 20.0, 50.0, 0.0, 30.0, dt)
	_steer_step(pod, 5, 30.0 * x, 45.0, 80.0, 80.0, 0.0, 30.0, dt)
	_steer_step(pod, 6, -30.0 * x, 45.0, 80.0, 80.0, 0.0, 30.0, dt)
	_steer_v[0] = wrapf(_steer_v[0] + clampf(pod.speed_value * 2.0, 100.0, 700.0) * dt, -180.0, 180.0)
	for s: Array in _steer_nodes:
		var a := Vector3.ZERO
		a[s[2]] = _steer_v[s[3]] * s[4]
		(s[0] as OrigModel).set_node_basis(s[1], OrigModel.rd_rotation(a.x, a.y, a.z))


# swrRace_SmoothEngineExhaustSize 0x470510, a per-part smoother: moves toward the target by at most
# down/up per second within lo..hi. Boost halves the target, braking swaps in `brake` and doubles
# the up rate; after the finish the result is averaged with the last value.
func _steer_step(pod: Pod, i: int, target: float, brake: float, down: float, up: float, lo: float, hi: float, dt: float) -> void:
	var old := _steer_v[i]
	if pod.boosting:
		target *= 0.5
	if pod.braking:
		target = brake
		up *= 2.0
	var v := clampf(clampf(target, old - down * dt, old + up * dt), lo, hi)
	_steer_v[i] = (v + old) * 0.5 if pod.finished else v


## For race.gd --anim: model kind, bank, engine pitch, per-part offset (cm) and turn (deg).
func anim_state() -> String:
	var s := "%s bank %6.1f epitch %5.1f amp %.2f" % ["orig" if _origs.size() > 0 else "ph",
			rad_to_deg(-_lean.rotation.z), _engine_pitch, _amp]
	for i in _d.size():
		var o := _d[i].origin - (_pivots[i] - _d[i].basis * _pivots[i])
		s += " | %d off %4.0f %4.0f %4.0f rot %4.1f" % [i, o.x * 100, o.y * 100, o.z * 100,
				rad_to_deg(_d[i].basis.get_rotation_quaternion().get_angle())]
	if not _steer_nodes.is_empty():
		s += " | steer %d parts %s" % [_steer_nodes.size(), str(Array(_steer_v).map(func(v): return snappedf(v, 0.1)))]
	return s


# Part i about axis (_lean space) by a degrees around its own centre, on top of this frame's motion.
func _turn(i: int, axis: Vector3, a: float) -> void:
	var r := Basis(axis.normalized(), deg_to_rad(a))
	_d[i] = Transform3D(r, _pivots[i] - r * _pivots[i]) * _d[i]


# The blown engine breaks away, the binder disappears, the other engine rolls at 360 deg/s,
# and the cockpit tumbles at 600 deg/s, both ramping up over 2 s (0x46dea0 / 0x46e150).
func _spin_out(pod: Pod, side: int, dt: float) -> void:
	if side == 0:
		if pod.dead:
			return
		var reset := _spin_ramp > 0.0 or _debris_was_dead
		for e in _debris_emitted:
			if e != 0:
				reset = true
				break
		if reset:
			# Keep non-hardcore debris burning on the track for ~30 s and fade cleanly instead of
			# deleting it on respawn; only restore the respawned pod's own parts.
			_spin_ramp = 0.0
			_engine_angle = 0.0
			_cockpit_angle = 0.0
			for t in _turners:
				t.visible = true
			for ex in _exhausts:
				ex.visible = true
			for n in _links:
				n.visible = true
			_debris_emitted.fill(0)
		return
	var dir := 1.0 if side == 1 else -1.0
	var first_blowout := _spin_ramp <= 0.0
	_spin_ramp = minf(_spin_ramp + 0.5 * dt, 1.0)
	_engine_angle += 360.0 * dir * dt * _spin_ramp
	_cockpit_angle += 600.0 * dir * dt * _spin_ramp
	var blown := 0 if side == 1 else 1
	if first_blowout:
		_spawn_debris(blown, pod)
		for pair: Array in _pairs:
			if int(pair[1]) == blown:
				_spawn_debris(int(pair[0]), pod)
	_turners[blown].visible = false
	for i in _exhausts.size():
		if _ex_turner[i] == blown:
			_exhausts[i].visible = false
	for n in _links:
		n.visible = false
	_turn(1 - blown, Vector3.FORWARD, _engine_angle)
	if _turners.size() > 2:
		_turn(2, Vector3(0.5 * dir, 0.0, -1.0), _cockpit_angle)
