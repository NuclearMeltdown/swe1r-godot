class_name Dust
extends Node3D
## Volumetric continuous ground sand ribbons + lightweight rising billow accents kicked up
## strictly behind hovering engines. Keeps PAD, _kick, _colour and 0x45 splash audio intact.

const MAX_PUFFS := 560
const PUFF_EMIT_INTERVAL := 0.025
const PUFF_MAX_CAM_DIST := 130.0
const PUFF_MIN_LIFE := 0.9
const PUFF_MAX_LIFE := 1.45

const MAX_RIBBONS := 48
const RIBBON_PTS := 40
const MAX_RIBBON_SEGS := MAX_RIBBONS * (RIBBON_PTS - 1)
const RIBBON_STEP_DIST := 2.0
const RIBBON_STEP_TIME := 0.035
const RIBBON_MIN_LIFE := 1.65
const RIBBON_MAX_LIFE := 2.05
const RIBBON_MAX_CAM_DIST := 185.0
const MM_STRIDE := 20

## PodVisualData +0x0c (0x4c7088 + i·0x6c): the right hover pad, orig axes and units; the left
## one is mirrored (swrRace_UpdateHoverPads 0x476740). Secret pods 23/24: rows 8/22 as patched.
const PAD := [
	Vector3(2.32, 5.22, -0.44), Vector3(3.5, 5.64, 0.0), Vector3(3.0, 5.0, 0.0), Vector3(2.53, 5.0, 0.0),
	Vector3(4.5, 6.4, -0.6), Vector3(2.76, 3.66, 0.0), Vector3(3.5, 5.0, -0.98), Vector3(3.5, 5.0, 0.0),
	Vector3(5.27, 7.32, 0.4), Vector3(2.24, 5.0, 0.0), Vector3(2.58, 5.0, 0.0), Vector3(3.15, 5.0, 0.0),
	Vector3(3.55, 8.74, 0.0), Vector3(3.89, 3.18, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(2.75, 5.0, 0.0),
	Vector3(3.81, 5.0, 0.0), Vector3(3.55, 7.06, 0.0), Vector3(4.77, 5.96, 0.0), Vector3(2.75, 7.68, -2.22),
	Vector3(3.57, 5.96, 0.0), Vector3(2.31, 4.98, 0.08), Vector3(2.07, 5.3, 0.08),
	Vector3(4.43, 7.32, 0.4), Vector3(2.07, 5.3, 0.08),
]

const PUFF_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled;
global uniform int n64_fx_quality;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec3 v_world_pos;
varying vec3 v_cam_w;
varying vec3 v_cam_l;
varying vec3 v_end_l;
varying float v_seed;
varying float v_t;
varying float v_kind;
varying float v_ember;

float d_h31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float d_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n00 = mix(d_h31(i), d_h31(i + vec3(1, 0, 0)), f.x);
	float n10 = mix(d_h31(i + vec3(0, 1, 0)), d_h31(i + vec3(1, 1, 0)), f.x);
	float n01 = mix(d_h31(i + vec3(0, 0, 1)), d_h31(i + vec3(1, 0, 1)), f.x);
	float n11 = mix(d_h31(i + vec3(0, 1, 1)), d_h31(i + vec3(1, 1, 1)), f.x);
	return mix(mix(n00, n10, f.y), mix(n01, n11, f.y), f.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_w = INV_VIEW_MATRIX[3].xyz;
	v_cam_l = (inverse(MODEL_MATRIX) * vec4(v_cam_w, 1.0)).xyz;
	v_end_l = VERTEX;
	v_seed = INSTANCE_CUSTOM.x;
	v_t = INSTANCE_CUSTOM.y;
	v_kind = INSTANCE_CUSTOM.z;
	v_ember = INSTANCE_CUSTOM.w;
}

void fragment() {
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
	float w_dt = du * ray_len_w;
	vec3 accum = vec3(0.0);
	float trans = 1.0;

	vec3 base_lin = pow(clamp(COLOR.rgb, vec3(0.0), vec3(1.0)), vec3(2.2));
	float erosion = smoothstep(0.22, 1.0, v_t) * 0.45;
	int kind = int(v_kind + 0.5);

	for (int i = 0; i < steps; i++) {
		if (trans < 0.04) {
			break;
		}
		float u = u_near + (float(i) + jitter) * du;
		vec3 pl = v_cam_l + dir_l * u;
		float r = length(pl * 2.0);
		if (r < 1.12) {
			vec3 pw = v_cam_w + dir_w * u;
			float n1 = d_noise3(pw * (kind == 3 ? 4.2 : 1.85) + vec3(v_seed, -TIME * 0.35, v_seed * 0.7));
			float n2 = n1;
			if (n64_fx_quality > 0 || kind == 3) {
				n2 = d_noise3(pw * 3.8 + vec3(3.1, TIME * 0.55, 7.4));
			}
			float n = n1 * 0.65 + n2 * 0.35;
			float shape = 1.0 - smoothstep(0.30, 0.92, r - (n - 0.44) * (kind == 2 ? 0.82 : 0.74) + erosion);
			float top_shade = clamp(0.78 + 0.32 * (pl.y * 2.0) + 0.14 * (n1 - 0.5), 0.52, 1.18);
			vec3 col = base_lin * top_shade;
			if (kind == 2) {
				// Aerated sunlit water spray droplets
				col *= (1.14 + 0.25 * smoothstep(0.50, 0.90, n));
			} else if (kind == 3) {
				// Sheer ice: crisp sparkling crystal mist & shards
				float glint = smoothstep(0.76, 0.94, n2) * 0.85;
				col = col * 1.18 + vec3(0.75, 0.92, 1.0) * glint;
			} else if (kind == 1) {
				col *= 1.08;
			} else if (v_ember > 0.05) {
				vec3 sc = floor(pw * 4.5);
				vec3 sf = fract(pw * 4.5);
				vec3 sj = vec3(d_h31(sc + 1.3), d_h31(sc + 5.7), d_h31(sc + 9.2));
				float spk = smoothstep(0.16, 0.04, length(sf - (0.22 + 0.56 * sj))) * step(0.955, d_h31(sc + 13.7));
				col = mix(col, vec3(2.8, 0.85, 0.12), clamp(v_ember * (0.35 + spk * 0.9), 0.0, 0.92));
			}
			float dens = shape * COLOR.a * (0.55 + 0.95 * n);
			float step_s = dens * 0.95 * w_dt;
			accum += trans * col * (1.0 - exp(-step_s));
			trans *= exp(-step_s);
		}
	}

	float a = clamp(1.0 - trans, 0.0, 1.0);
	if (a < 0.003) {
		discard;
	}
	ALBEDO = accum / max(a, 1e-4);
	ALPHA = clamp(a, 0.0, 0.58);
}
"""

const SAND_RIBBON_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, depth_test_disabled, depth_draw_never, blend_mix, shadows_disabled;
global uniform int n64_fx_quality;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec3 v_world_pos;
varying vec3 v_cam_w;
varying vec3 v_cam_l;
varying vec3 v_end_l;
varying float v_half_ratio;
varying float v_r0;
varying float v_r1;
varying float v_t_mid;

float r_h31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float r_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n00 = mix(r_h31(i), r_h31(i + vec3(1, 0, 0)), f.x);
	float n10 = mix(r_h31(i + vec3(0, 1, 0)), r_h31(i + vec3(1, 1, 0)), f.x);
	float n01 = mix(r_h31(i + vec3(0, 0, 1)), r_h31(i + vec3(1, 0, 1)), f.x);
	float n11 = mix(r_h31(i + vec3(0, 1, 1)), r_h31(i + vec3(1, 1, 1)), f.x);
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
	v_t_mid = INSTANCE_CUSTOM.w;
}

void fragment() {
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

	int steps = n64_fx_quality <= 0 ? 3 : (n64_fx_quality == 1 ? 4 : 6);
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float du = (u_far - u_near) / float(steps);
	float w_dt = du * ray_len_w;
	vec3 accum = vec3(0.0);
	float trans = 1.0;

	vec3 base_lin = pow(clamp(COLOR.rgb, vec3(0.0), vec3(1.0)), vec3(2.2));
	float head_in = smoothstep(0.0, 0.06, v_t_mid);
	float tail_out = 1.0 - smoothstep(0.55, 1.0, v_t_mid);

	for (int i = 0; i < steps; i++) {
		if (trans < 0.04) {
			break;
		}
		float u = u_near + (float(i) + jitter) * du;
		vec3 pl = v_cam_l + dir_l * u;
		float cz = clamp(pl.z, -v_half_ratio, v_half_ratio);
		float s = clamp(0.5 * (pl.z / max(v_half_ratio, 0.01) + 1.0), 0.0, 1.0);
		float rad = mix(v_r0, v_r1, s);
		float cap_d = length(vec3(pl.x * 2.0 / max(rad, 0.08), pl.y * 2.0, (pl.z - cz) * 2.0 / max(rad, 0.08)));
		if (cap_d < 1.15) {
			vec3 pw = v_cam_w + dir_w * u;
			float n1 = r_noise3(pw * 1.35 - vec3(0.0, TIME * 0.35, 0.0));
			float n2 = n64_fx_quality > 0 ? r_noise3(pw * 2.9 + vec3(2.1, -TIME * 0.5, 4.7)) : n1;
			float billow = n1 * 0.62 + n2 * 0.38;
			float radial = 1.0 - smoothstep(0.26, 0.92, cap_d - (billow - 0.44) * 0.82);
			float dens = radial * COLOR.a * head_in * tail_out * (0.55 + 0.95 * billow);
			float lit_top = clamp(0.84 + 0.24 * (pl.y * 2.0) + 0.12 * (n1 - 0.45), 0.58, 1.16);
			vec3 col = base_lin * lit_top;
			float step_s = dens * 0.82 * w_dt;
			accum += trans * col * (1.0 - exp(-step_s));
			trans *= exp(-step_s);
		}
	}

	float a = clamp(1.0 - trans, 0.0, 1.0);
	if (a < 0.003) {
		discard;
	}
	ALBEDO = accum / max(a, 1e-4);
	ALPHA = clamp(a, 0.0, 0.48);
}
"""


class SandRibbon extends RefCounted:
	var pos := PackedVector3Array()
	var right := PackedVector3Array()
	var vel := PackedVector3Array()
	var age := PackedFloat32Array()
	var dur := PackedFloat32Array()
	var dist := PackedFloat32Array()
	var hw0 := PackedFloat32Array()
	var hw1 := PackedFloat32Array()
	var col := PackedColorArray()
	var start := 0
	var count := 0
	var step_age := 0.0
	var total_dist := 0.0
	var has_live := false
	var live_pos := Vector3.ZERO
	var live_right := Vector3.RIGHT
	var live_dist := 0.0
	var live_hw0 := 0.52
	var live_hw1 := 2.15
	var live_dur := 1.65
	var live_col := Color(0.68, 0.50, 0.33, 0.68)

	func _init() -> void:
		pos.resize(RIBBON_PTS)
		right.resize(RIBBON_PTS)
		vel.resize(RIBBON_PTS)
		age.resize(RIBBON_PTS)
		dur.resize(RIBBON_PTS)
		dist.resize(RIBBON_PTS)
		hw0.resize(RIBBON_PTS)
		hw1.resize(RIBBON_PTS)
		col.resize(RIBBON_PTS)

	func clear() -> void:
		start = 0
		count = 0
		step_age = 0.0
		has_live = false

	func push(p: Vector3, rvec: Vector3, v: Vector3, w0: float, w1: float, c: Color, d: float) -> void:
		if has_live and live_pos.distance_squared_to(p) > 35.0 * 35.0:
			clear()
		if not has_live:
			_append(p, rvec, v, w0, w1, c, d, total_dist)
			live_pos = p
			live_right = rvec
			live_dist = total_dist
			live_hw0 = w0
			live_hw1 = w1
			live_col = c
			live_dur = d
			has_live = true
			step_age = 0.0
			return
		var span := live_pos.distance_to(p)
		total_dist += span
		live_pos = p
		live_right = rvec
		live_dist = total_dist
		live_hw0 = w0
		live_hw1 = w1
		live_col = c
		live_dur = d
		if count == 0:
			_append(p, rvec, v, w0, w1, c, d, total_dist)
			step_age = 0.0
			return
		var newest := (start + count - 1) % RIBBON_PTS
		var committed_span := pos[newest].distance_to(p)
		if committed_span >= RIBBON_STEP_DIST or step_age >= RIBBON_STEP_TIME:
			_append(p, rvec, v, w0, w1, c, d, total_dist)
			step_age = 0.0

	func _append(p: Vector3, rvec: Vector3, v: Vector3, w0: float, w1: float, c: Color, d: float, dst: float) -> void:
		if count >= RIBBON_PTS:
			start = (start + 1) % RIBBON_PTS
			count -= 1
		var idx := (start + count) % RIBBON_PTS
		pos[idx] = p
		right[idx] = rvec
		vel[idx] = v
		age[idx] = 0.0
		dur[idx] = d
		dist[idx] = dst
		hw0[idx] = w0
		hw1[idx] = w1
		col[idx] = c
		count += 1

	func step(dt: float) -> void:
		step_age += dt
		var drag := exp(-2.2 * dt)
		for k in count:
			var idx := (start + k) % RIBBON_PTS
			age[idx] += dt
			pos[idx] += vel[idx] * dt
			vel[idx] = vel[idx] * drag + Vector3.UP * (0.28 * dt)
		while count > 0 and age[start] >= dur[start]:
			start = (start + 1) % RIBBON_PTS
			count -= 1
		if count == 0:
			has_live = false


static var _puff_tex: ImageTexture
static var _sand_noise_tex: ImageTexture
static var _puff_shader: Shader
static var _ribbon_shader: Shader
static var _box_mesh: BoxMesh

var planet := -1
var track: Track
var pods: Array[Pod] = []

var _state := {}
var _p_pos := PackedVector3Array()
var _p_vel := PackedVector3Array()
var _p_age := PackedFloat32Array()
var _p_dur := PackedFloat32Array()
var _p_rot := PackedFloat32Array()
var _p_spin := PackedFloat32Array()
var _p_s0 := PackedFloat32Array()
var _p_s1 := PackedFloat32Array()
var _p_ember := PackedFloat32Array()
var _p_col := PackedColorArray()
var _p_kind := PackedByteArray()
var _puff_count := 0
var _puff_overwrite := 0
var _puff_buf := PackedFloat32Array()
var _mm: MultiMeshInstance3D
var _step_acc := 0.0
var _ribbons: Array[SandRibbon] = []
var _rib_buf := PackedFloat32Array()
var _ribbon_mi: MultiMeshInstance3D
var _rtmp_pts := PackedVector3Array()
var _rtmp_tang := PackedVector3Array()
var _rtmp_t := PackedFloat32Array()
var _rtmp_d := PackedFloat32Array()
var _rtmp_hw := PackedFloat32Array()
var _rtmp_col := PackedColorArray()
var _rng := RandomNumberGenerator.new()


static func puff_texture() -> ImageTexture:
	if _puff_tex != null:
		return _puff_tex
	const SIZE := 128
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	noise.fractal_lacunarity = 2.15
	noise.fractal_gain = 0.55
	noise.frequency = 0.075
	noise.seed = 1337
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var half := float(SIZE) * 0.5
	for y in SIZE:
		var dy := (float(y) + 0.5) / half - 1.0
		for x in SIZE:
			var dx := (float(x) + 0.5) / half - 1.0
			var r := sqrt(dx * dx + dy * dy)
			var edge := clampf(1.0 - r, 0.0, 1.0)
			var radial := edge * edge * (3.0 - 2.0 * edge)
			var n := clampf((noise.get_noise_2d(float(x), float(y)) + 1.0) * 0.5, 0.0, 1.0)
			var a := pow(radial, 1.45) * lerpf(0.56, 1.0, n)
			var shade := clampf(0.80 + 0.20 * n - 0.10 * dy, 0.60, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade, a))
	img.generate_mipmaps()
	_puff_tex = ImageTexture.create_from_image(img)
	return _puff_tex


static func sand_noise_texture() -> ImageTexture:
	if _sand_noise_tex != null:
		return _sand_noise_tex
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.fractal_lacunarity = 2.1
	noise.fractal_gain = 0.52
	noise.frequency = 0.032
	noise.seed = 4242
	var img := noise.get_seamless_image(256, 256, false, false, 0.25)
	img.generate_mipmaps()
	_sand_noise_tex = ImageTexture.create_from_image(img)
	return _sand_noise_tex


static func _vol_box_mesh() -> BoxMesh:
	if _box_mesh == null:
		_box_mesh = BoxMesh.new()
		_box_mesh.size = Vector3.ONE
	return _box_mesh


static func smoke_material() -> ShaderMaterial:
	if _puff_shader == null:
		_puff_shader = Shader.new()
		_puff_shader.code = PUFF_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _puff_shader
	return mat


static func ribbon_material() -> ShaderMaterial:
	if _ribbon_shader == null:
		_ribbon_shader = Shader.new()
		_ribbon_shader.code = SAND_RIBBON_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _ribbon_shader
	return mat


func _ready() -> void:
	top_level = true
	_ensure_multimesh()


func _ensure_multimesh() -> void:
	var cap := _max_puffs_cap()
	if _mm == null:
		_puff_buf.resize(cap * MM_STRIDE)
		_p_pos.resize(cap)
		_p_vel.resize(cap)
		_p_age.resize(cap)
		_p_dur.resize(cap)
		_p_rot.resize(cap)
		_p_spin.resize(cap)
		_p_s0.resize(cap)
		_p_s1.resize(cap)
		_p_ember.resize(cap)
		_p_col.resize(cap)
		_p_kind.resize(cap)
		_mm = MultiMeshInstance3D.new()
		_mm.name = "DustCloudPool"
		_mm.top_level = true
		_mm.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mm.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
		_mm.extra_cull_margin = 16384.0
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = _vol_box_mesh()
		mm.instance_count = cap
		mm.visible_instance_count = 0
		_mm.multimesh = mm
		_mm.material_override = smoke_material()
		add_child(_mm)
	elif _mm.multimesh.instance_count != cap:
		_puff_count = mini(_puff_count, cap)
		_puff_overwrite %= cap
		_puff_buf.resize(cap * MM_STRIDE)
		_p_pos.resize(cap)
		_p_vel.resize(cap)
		_p_age.resize(cap)
		_p_dur.resize(cap)
		_p_rot.resize(cap)
		_p_spin.resize(cap)
		_p_s0.resize(cap)
		_p_s1.resize(cap)
		_p_ember.resize(cap)
		_p_col.resize(cap)
		_p_kind.resize(cap)
		_mm.multimesh.instance_count = cap
	if _ribbon_mi == null:
		_rib_buf.resize(MAX_RIBBON_SEGS * MM_STRIDE)
		_rtmp_pts.resize(RIBBON_PTS + 1)
		_rtmp_tang.resize(RIBBON_PTS + 1)
		_rtmp_t.resize(RIBBON_PTS + 1)
		_rtmp_d.resize(RIBBON_PTS + 1)
		_rtmp_hw.resize(RIBBON_PTS + 1)
		_rtmp_col.resize(RIBBON_PTS + 1)
		_ribbon_mi = MultiMeshInstance3D.new()
		_ribbon_mi.name = "DustSandRibbons"
		_ribbon_mi.top_level = true
		_ribbon_mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_ribbon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ribbon_mi.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
		_ribbon_mi.extra_cull_margin = 16384.0
		var rmm := MultiMesh.new()
		rmm.transform_format = MultiMesh.TRANSFORM_3D
		rmm.use_colors = true
		rmm.use_custom_data = true
		rmm.mesh = _vol_box_mesh()
		rmm.instance_count = MAX_RIBBON_SEGS
		rmm.visible_instance_count = 0
		_ribbon_mi.multimesh = rmm
		_ribbon_mi.material_override = ribbon_material()
		add_child(_ribbon_mi)


func _process(dt: float) -> void:
	if planet < 0 or planet == 3 or track == null:
		if _mm and _mm.multimesh:
			_mm.multimesh.visible_instance_count = 0
		if _ribbon_mi and _ribbon_mi.multimesh:
			_ribbon_mi.multimesh.visible_instance_count = 0
		return
	_ensure_multimesh()
	_step_acc += dt
	if _step_acc < 1.0 / 60.0:
		return
	var step := minf(_step_acc, 0.05)
	_step_acc = 0.0
	var cam := get_viewport().get_camera_3d()
	var q := clampi(Controls.graphics_quality, 0, 2)
	var puff_dist := 65.0 if q == 0 else (100.0 if q == 1 else PUFF_MAX_CAM_DIST)
	var ribbon_dist := 95.0 if q == 0 else (145.0 if q == 1 else RIBBON_MAX_CAM_DIST)
	var ai_puff_int := 0.070 if q == 0 else (0.050 if q == 1 else 0.045)
	var puff_d2 := puff_dist * puff_dist
	var ribbon_d2 := ribbon_dist * ribbon_dist
	for pod in pods:
		if not is_instance_valid(pod):
			continue
		var d2 := cam.global_position.distance_squared_to(pod.global_position) if cam != null else 0.0
		var st: Dictionary = _state.get_or_add(pod, {slots = []})
		if d2 > ribbon_d2 or (pod.ai and cam != null and d2 > 28.0 * 28.0 and cam.is_position_behind(pod.global_position)):
			for r: SandRibbon in st.get("ribbons", []):
				r.has_live = false
			continue
		st["near_puffs"] = d2 <= puff_d2
		st["puff_interval"] = PUFF_EMIT_INTERVAL if (not pod.ai or d2 <= 75.0 * 75.0) else ai_puff_int
		_kick(pod, st, step)
	_tick_ribbons(step)
	_tick_puffs(step)


## 0x46fd60 + Galactic-Racer-style long continuous ground sand wake behind engine nozzles.
func _kick(pod: Pod, st: Dictionary, _dt: float) -> void:
	if pod.dead or pod.invincible or pod.respawn_pending or pod.out or pod.slide > 0.5:
		for r: SandRibbon in st.get("ribbons", []):
			r.has_live = false
		return
	var m := pod.terrain_mesh
	if m < 0 or m >= track.mesh_reaction.size() or pod.ground_dist >= Pod.NO_GROUND:
		for r: SandRibbon in st.get("ribbons", []):
			r.has_live = false
		return
	var re := int(track.mesh_reaction[m])
	if maxi(int(track.mesh_unk1[m]), 0) & 0x20 or re & 0x4000:
		for r: SandRibbon in st.get("ribbons", []):
			r.has_live = false
		return
	var k := minf(1.0, (pod.speed_value - 180.0) * 0.0045)
	if k <= 0.0:
		for r: SandRibbon in st.get("ribbons", []):
			r.has_live = false
		return
	var c := _colour(re)
	var is_sheer_ice := planet == 1 and (re & 0x1000) != 0 and (re & 0x100) == 0
	var a := clampi(int(c.a * k), 1, 254)
	if a < 16 and not is_sheer_ice:       # no visible dust/snow on stone or metal
		for r: SandRibbon in st.get("ribbons", []):
			r.has_live = false
		return
	var u := Pod.UNIT
	var use_interp := pod.is_inside_tree() and get_tree().physics_interpolation
	var pod_ixf := pod.get_global_transform_interpolated() if use_interp else pod.global_transform
	var pod_pos := pod_ixf.origin
	var down := -pod.up if pod.magnet else Vector3.DOWN
	var g0 := pod_pos / u + down * pod.ground_dist     # ground under the pod, units
	var n := pod.up.normalized()
	if absf(n.y) < 0.05 or n.y <= 0.8:
		for r: SandRibbon in st.get("ribbons", []):
			r.has_live = false
		return
	var b := pod_ixf.basis
	var fwd := -b.z
	var right := fwd.cross(n).normalized()
	var front := n.cross(right).normalized()
	var off := Vector3(PAD[clampi(pod.pilot, 0, PAD.size() - 1)])
	var col := Color(0.84, 0.96, 1.0, clampf(0.30 * k, 0.0, 0.30)) if is_sheer_ice else _cloud_color(c, re, a / 255.0)
	var is_snow := (planet == 1) and not is_sheer_ice
	var is_water := (re & 0x100) != 0 and planet in [0, 2, 4, 7]
	var rib_col := Color(col.r, col.g, col.b, clampf((a / 255.0) * (0.62 if is_snow else (0.58 if is_water else 0.54)), 0.0, 0.58))
	var ember := -3.0 if is_sheer_ice else (-2.0 if is_water else (-1.0 if is_snow else (0.85 if (planet == 4 and (re & 0x2000) != 0) else 0.0)))
	var pod_slip := pod.velocity_dir * u * (0.18 if is_snow else (0.12 if is_water else (0.08 if is_sheer_ice else 0.14)))
	var moving := pod.velocity_dir.length_squared() >= 10.0
	var sources: Array = []
	var rear_ref_z := off.y * u
	var pod_half_w := clampf(off.x * u, 1.35, 4.4)
	var eng_z_sum := 0.0
	var eng_n := 0
	var eng_max_x := 0.0
	if pod._model != null and not pod._model._exhausts.is_empty():
		var inv_b := b.inverse()
		for i in pod._model._exhausts.size():
			var ex := pod._model._exhausts[i]
			if not ex.visible:
				continue
			var q_ex := pod._model._ex_q[i] if i < pod._model._ex_q.size() else 1.0
			var ov := pod._model._ex_overhang[i] if i < pod._model._ex_overhang.size() else 0.0
			var ex_ixf := ex.get_global_transform_interpolated() if (use_interp and ex.is_inside_tree()) else ex.global_transform
			var ex_back := ex_ixf.basis.z.normalized()
			var tail_world := ex_ixf.origin + ex_back * (maxf(ov * 0.65, 0.40 * q_ex) + 0.55)
			var tail_local := inv_b * (tail_world - pod_pos)
			eng_z_sum += tail_local.z
			eng_n += 1
		if pod._model.dust_bounds_cached:
			if pod._model.dust_half_w > 0.0:
				pod_half_w = pod._model.dust_half_w
		else:
			for side_i in pod._model._fire_eng.size():
				var eng_node: Node3D = pod._model._fire_eng[side_i]
				if eng_node != null and eng_node.visible:
					var ebox := PodModel._box(eng_node, pod._model._lean)
					eng_max_x = maxf(eng_max_x, maxf(absf(ebox.position.x), absf(ebox.end.x)))
			if eng_max_x > 0.6:
				pod_half_w = clampf(eng_max_x * 1.04, 1.35, 4.8)
	if eng_n > 0:
		rear_ref_z = eng_z_sum / float(eng_n)
	else:
		rear_ref_z = (absf(off.y) + 1.0) * u
	var cockpit_z := rear_ref_z + 0.55
	if pod._model != null:
		if pod._model.dust_bounds_cached:
			if is_finite(pod._model.dust_cockpit_z):
				cockpit_z = maxf(rear_ref_z + 0.25, pod._model.dust_cockpit_z)
		elif pod._model._cockpit_part != null:
			var cbox := PodModel._box(pod._model._cockpit_part, pod._model._lean)
			cockpit_z = maxf(rear_ref_z + 0.25, cbox.get_center().z + cbox.size.z * 0.22)
	var spd_t := clampf((pod.speed_value - 180.0) / 380.0, 0.0, 1.0)
	var wake_z := lerpf(rear_ref_z + 0.15, cockpit_z, spd_t)
	var center_p := pod_pos / u + (b.z * wake_z) / u
	var c_qy := (n.dot(g0) - n.x * center_p.x - n.z * center_p.z) / n.y
	if center_p.y - c_qy > 0.0:
		sources.append([Vector3(center_p.x, c_qy, center_p.z) * u, 0.0])

	var pod_ribs: Array = st.get("ribbons", [])
	while not is_sheer_ice and pod_ribs.size() < sources.size() and _ribbons.size() < MAX_RIBBONS:
		var nr := SandRibbon.new()
		_ribbons.append(nr)
		pod_ribs.append(nr)
	st["ribbons"] = pod_ribs

	var p_int := float(st.get("puff_interval", PUFF_EMIT_INTERVAL))
	var pacc: float = float(st.get("puff_acc", p_int)) + maxf(_dt, 0.0)
	var emit_puffs := bool(st.get("near_puffs", true)) and pacc >= p_int
	if emit_puffs:
		pacc = fmod(pacc, p_int)
	st["puff_acc"] = pacc

	var spawned := false
	var rib_dur := lerpf(0.85 if is_water else RIBBON_MIN_LIFE, 1.25 if is_water else RIBBON_MAX_LIFE, k)
	var apex_hw0 := lerpf(pod_half_w * 0.72, clampf(pod_half_w * 0.24, 0.34, 0.72), spd_t)
	var hw0 := apex_hw0 * lerpf(0.95, 1.15, k)
	var hw1 := pod_half_w * lerpf(1.32, 1.74, spd_t) * (1.12 if (is_snow or is_water) else 1.0)
	var puff_anchor_z := maxf(wake_z, rear_ref_z + 0.20)
	var puff_p := pod_pos / u + (b.z * puff_anchor_z) / u
	var p_qy := (n.dot(g0) - n.x * puff_p.x - n.z * puff_p.z) / n.y
	var puff_base := Vector3(puff_p.x, p_qy, puff_p.z) * u
	for idx in sources.size():
		var src: Array = sources[idx]
		var gpos: Vector3 = src[0]
		if is_sheer_ice:
			if idx < pod_ribs.size():
				pod_ribs[idx].has_live = false
		elif idx < pod_ribs.size():
			var rib: SandRibbon = pod_ribs[idx]
			var rvel := pod_slip + n * (0.30 if is_water else (0.22 if is_snow else 0.16)) - front * 2.0
			rib.push(gpos + n * 0.08, right, rvel, hw0, hw1, rib_col, rib_dur)
			spawned = true
		if emit_puffs:
			for s_side: float in [-1.0, 1.0]:
				var lat := lerpf(hw0 * 0.5, pod_half_w * 0.92, _rng.randf()) * s_side
				var world_pos := puff_base + n * _rng.randf_range(0.10, 0.30 if (is_snow or is_water) else 0.22) \
						+ right * lat - front * _rng.randf_range(0.35, 1.15)
				var back_kick := _rng.randf_range(2.4, 5.2) if moving else _rng.randf_range(5.0, 9.0)
				var up_loft := _rng.randf_range(1.2, 2.4) if is_water else (_rng.randf_range(0.35, 0.85) if is_sheer_ice else (_rng.randf_range(0.45, 1.05) if is_snow else _rng.randf_range(0.30, 0.78)))
				var side_kick := _rng.randf_range(1.1, 2.4) if is_water else (_rng.randf_range(0.65, 1.65) if is_sheer_ice else (_rng.randf_range(0.55, 1.45) if is_snow else _rng.randf_range(0.45, 1.20)))
				var vel := pod_slip + right * s_side * side_kick + n * up_loft - front * back_kick
				var pcol := Color(col.r, col.g, col.b, minf(col.a, 0.46 if is_water else (0.32 if is_sheer_ice else (0.38 if is_snow else 0.34))))
				if _spawn_puff(world_pos, vel, pcol, ember, lerpf(0.65, 1.0, k)):
					spawned = true
	if spawned and (re & 0x500) != 0 and not pod.ai and not pod.get_meta("remote_audio", false):
		# swrRace_SpawnGroundDustKick 0x4704a4..0x4704de: water/mud splash loop for local player.
		Sfx.keep(0x45, 7, k * 0.1 * 0.25, 1.0)


func _max_puffs_cap() -> int:
	var q := clampi(Controls.graphics_quality, 0, 2)
	return 180 if q == 0 else (360 if q == 1 else MAX_PUFFS)


func clear_puffs() -> void:
	_puff_count = 0
	_puff_overwrite = 0
	if _mm != null and _mm.multimesh != null:
		_mm.multimesh.visible_instance_count = 0


func _spawn_puff(pos: Vector3, vel: Vector3, col: Color, ember: float, intensity: float) -> bool:
	_ensure_multimesh()
	var cap := _max_puffs_cap()
	var idx := 0
	if _puff_count < cap:
		idx = _puff_count
		_puff_count += 1
	else:
		idx = _puff_overwrite % cap
		_puff_overwrite = (idx + 1) % cap
	var is_ice := ember < -2.5
	var is_water := ember < -1.5 and not is_ice
	var is_snow := ember < -0.5 and not is_ice and not is_water
	var dur := _rng.randf_range(0.32, 0.56) if is_ice else (_rng.randf_range(0.48, 0.88) if is_water else _rng.randf_range(PUFF_MIN_LIFE, PUFF_MAX_LIFE))
	_p_pos[idx] = pos
	_p_vel[idx] = vel
	_p_age[idx] = 0.0
	_p_dur[idx] = dur
	_p_rot[idx] = _rng.randf_range(0.0, TAU)
	_p_spin[idx] = _rng.randf_range(-2.0, 2.0)
	var s0 := 0.0
	var s1 := 0.0
	if is_ice:
		s0 = _rng.randf_range(0.22, 0.36) * lerpf(0.85, 1.15, intensity)
		s1 = s0 + _rng.randf_range(0.26, 0.48)
	else:
		s0 = _rng.randf_range(0.34, 0.56) * lerpf(0.85, 1.15, intensity)
		s1 = s0 + (_rng.randf_range(0.80, 1.35) if is_water else _rng.randf_range(0.70, 1.25)) * lerpf(0.8, 1.2, intensity)
	_p_s0[idx] = s0
	_p_s1[idx] = s1
	_p_col[idx] = col
	_p_ember[idx] = ember
	_p_kind[idx] = 3 if is_ice else (2 if is_water else (1 if is_snow else (4 if ember > 0.1 else 0)))
	return true


func _tick_ribbons(dt: float) -> void:
	if _ribbon_mi == null or _ribbon_mi.multimesh == null:
		return
	var rmm := _ribbon_mi.multimesh
	var segs := 0
	for rib: SandRibbon in _ribbons:
		rib.step(dt)
		var total_pts := rib.count + (1 if rib.has_live else 0)
		if total_pts < 2:
			continue
		var k_out := 0
		if rib.has_live:
			_rtmp_pts[0] = rib.live_pos
			_rtmp_col[0] = rib.live_col
			_rtmp_t[0] = 0.0
			_rtmp_hw[0] = rib.live_hw0
			_rtmp_d[0] = rib.live_dist
			k_out = 1
		for m in range(rib.count - 1, -1, -1):
			var idx := (rib.start + m) % RIBBON_PTS
			var frac := float(k_out) / float(total_pts - 1)
			var age_t := clampf(rib.age[idx] / maxf(rib.dur[idx], 0.01), 0.0, 1.0)
			var t := maxf(frac, age_t)
			_rtmp_pts[k_out] = rib.pos[idx]
			_rtmp_col[k_out] = rib.col[idx]
			_rtmp_t[k_out] = t
			_rtmp_hw[k_out] = lerpf(rib.hw0[idx], rib.hw1[idx], pow(t, 0.65))
			_rtmp_d[k_out] = rib.dist[idx]
			k_out += 1
		for j in k_out:
			var p_prev: Vector3 = _rtmp_pts[maxi(j - 1, 0)]
			var p_next: Vector3 = _rtmp_pts[mini(j + 1, k_out - 1)]
			var tang := p_next - p_prev
			_rtmp_tang[j] = tang.normalized() if tang.length_squared() >= 1e-6 else Vector3.BACK
		for j in k_out - 1:
			if segs >= MAX_RIBBON_SEGS:
				break
			var p0: Vector3 = _rtmp_pts[j]
			var p1: Vector3 = _rtmp_pts[j + 1]
			var seg: Vector3 = p1 - p0
			var seg_l := seg.length()
			if seg_l > 35.0 or seg_l < 1e-4:
				continue
			var dir := seg / seg_l
			var ref_up := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
			var side := ref_up.cross(dir).normalized()
			var up_b := dir.cross(side).normalized()
			var hw0 := maxf(_rtmp_hw[j], 0.14)
			var hw1 := maxf(_rtmp_hw[j + 1], 0.14)
			var r_box := maxf(hw0, hw1) * 1.15
			var h_box := clampf(r_box * 0.24, 0.18, 0.48)
			var half_l := seg_l * 0.5
			var half_z := half_l + r_box * 0.4
			var mid := (p0 + p1) * 0.5 + up_b * (h_box * 0.32)
			var bx := side * (r_box * 2.0)
			var by := up_b * (h_box * 2.0)
			var bz := dir * (half_z * 2.0)
			var c: Color = _rtmp_col[j].lerp(_rtmp_col[j + 1], 0.5)
			var t_mid := clampf((_rtmp_t[j] + _rtmp_t[j + 1]) * 0.5, 0.0, 1.0)
			var o := segs * MM_STRIDE
			_rib_buf[o + 0] = bx.x; _rib_buf[o + 1] = by.x; _rib_buf[o + 2] = bz.x; _rib_buf[o + 3] = mid.x
			_rib_buf[o + 4] = bx.y; _rib_buf[o + 5] = by.y; _rib_buf[o + 6] = bz.y; _rib_buf[o + 7] = mid.y
			_rib_buf[o + 8] = bx.z; _rib_buf[o + 9] = by.z; _rib_buf[o + 10] = bz.z; _rib_buf[o + 11] = mid.z
			_rib_buf[o + 12] = c.r; _rib_buf[o + 13] = c.g; _rib_buf[o + 14] = c.b; _rib_buf[o + 15] = c.a
			_rib_buf[o + 16] = clampf(half_l / maxf(half_z, 0.001) * 0.5, 0.01, 0.5)
			_rib_buf[o + 17] = clampf(hw0 / maxf(r_box, 0.01), 0.1, 1.0)
			_rib_buf[o + 18] = clampf(hw1 / maxf(r_box, 0.01), 0.1, 1.0)
			_rib_buf[o + 19] = t_mid
			segs += 1
		if segs >= MAX_RIBBON_SEGS:
			break
	if segs > 0:
		rmm.buffer = _rib_buf
	rmm.visible_instance_count = segs


func _tick_puffs(dt: float) -> void:
	if _mm == null or _mm.multimesh == null:
		return
	var mm := _mm.multimesh
	var drag := exp(-2.8 * dt)
	var shown := 0
	var i := 0
	while i < _puff_count:
		var dur := _p_dur[i]
		var age := _p_age[i] + dt
		if dur <= 0.0 or age >= dur:
			_puff_count -= 1
			if i < _puff_count:
				_p_pos[i] = _p_pos[_puff_count]
				_p_vel[i] = _p_vel[_puff_count]
				_p_age[i] = _p_age[_puff_count]
				_p_dur[i] = _p_dur[_puff_count]
				_p_rot[i] = _p_rot[_puff_count]
				_p_spin[i] = _p_spin[_puff_count]
				_p_s0[i] = _p_s0[_puff_count]
				_p_s1[i] = _p_s1[_puff_count]
				_p_ember[i] = _p_ember[_puff_count]
				_p_col[i] = _p_col[_puff_count]
				_p_kind[i] = _p_kind[_puff_count]
			continue
		_p_age[i] = age
		var t := clampf(age / dur, 0.0, 1.0)
		var pos := _p_pos[i] + _p_vel[i] * dt
		_p_pos[i] = pos
		var kind := int(_p_kind[i])
		var is_ice := kind == 3
		var is_water := kind == 2
		var vert_accel := -5.6 if is_water else (-3.2 if is_ice else 0.42)
		_p_vel[i] = _p_vel[i] * drag + Vector3.UP * (vert_accel * dt)
		var grow := 1.0 - pow(1.0 - t, 2.2)
		var sz := lerpf(_p_s0[i], _p_s1[i], grow)
		var sy := sz * (0.48 if is_ice else (0.72 if is_water else 0.52))
		var fade_in := smoothstep(0.0, 0.03, t)
		var fade_out := 1.0 - smoothstep(0.28, 1.0, t)
		var col := _p_col[i]
		var a := clampf(col.a * fade_in * fade_out, 0.0, 1.0)
		var o := shown * MM_STRIDE
		_puff_buf[o + 0] = sz;  _puff_buf[o + 1] = 0.0; _puff_buf[o + 2] = 0.0; _puff_buf[o + 3] = pos.x
		_puff_buf[o + 4] = 0.0; _puff_buf[o + 5] = sy;  _puff_buf[o + 6] = 0.0; _puff_buf[o + 7] = pos.y
		_puff_buf[o + 8] = 0.0; _puff_buf[o + 9] = 0.0; _puff_buf[o + 10] = sz; _puff_buf[o + 11] = pos.z
		_puff_buf[o + 12] = col.r; _puff_buf[o + 13] = col.g; _puff_buf[o + 14] = col.b; _puff_buf[o + 15] = a
		_puff_buf[o + 16] = _p_rot[i]; _puff_buf[o + 17] = t; _puff_buf[o + 18] = float(kind); _puff_buf[o + 19] = maxf(_p_ember[i], 0.0) * (1.0 - t)
		shown += 1
		i += 1
	if shown > 0:
		mm.buffer = _puff_buf
	mm.visible_instance_count = shown


func _cloud_color(c: Color, re: int, alpha_01: float) -> Color:
	var tint := Color(c.r / 255.0, c.g / 255.0, c.b / 255.0, 1.0)
	var max_a := 0.34
	match planet:
		0:
			# Sunlit Sahara sand-tan contrast (Galactic Racer wake tone)
			tint = Color(0.82, 0.69, 0.50) if (re & 0x200) == 0 else Color(0.72, 0.59, 0.43)
		1:
			# Cold swirling snow powder (bright crisp white-ice on deep snow, glacier blue tint on packed snow)
			tint = Color(0.95, 0.98, 1.0) if (re & 0x80) != 0 else Color(0.85, 0.94, 1.0)
			max_a = 0.40
		2:
			if (re & 0x100) != 0:
				tint = Color(0.88, 0.96, 1.0)
				max_a = 0.46
			else:
				tint = Color(0.74, 0.86, 0.94)
		4:
			if (re & 0x100) != 0:
				tint = Color(0.84, 0.96, 0.93)
				max_a = 0.44
			elif (re & 0x2000) != 0:
				tint = Color(0.32, 0.24, 0.22)
		5:
			tint = Color(0.88, 0.52, 0.26)
		6:
			tint = Color(0.72, 0.70, 0.68)
		7:
			if (re & 0x100) != 0:
				tint = Color(0.48, 0.85, 0.42)
				max_a = 0.42
			else:
				tint = Color(0.62, 0.62, 0.72)
	var a := clampf(alpha_01 * max_a, 0.0, max_a)
	return Color(tint.r, tint.g, tint.b, a)


## Colour and base alpha by planet and the ground's vehicle reaction (jump table 0x4704f0).
## Surfaces without loose dust/snow/water/ash (metal decks, pure ice 0x1000, dry indoor stone 0x8000,
## smooth stone/pavement 0x0 on non-desert tracks) return alpha = 0 so wakes only rise where physical.
## Note: Aquilaris water is 0x1100 (carries bit 0x1000 + 0x100) and Baroonda water is 0x1100/0x8308.
func _colour(re: int) -> Color:
	var f40 := re & 0x40 != 0
	var f80 := re & 0x80 != 0
	var f100 := re & 0x100 != 0
	var f200 := re & 0x200 != 0
	var f400 := re & 0x400 != 0
	if (re & 0x1000) != 0 and not f100:
		return Color(0, 0, 0, 0)
	if (re & 0x8000) != 0 and not f100 and (re & 0x2000) == 0:
		return Color(0, 0, 0, 0)
	match planet:
		0:
			if f40 or (not f200 and f400):
				return Color(200, 170, 120, 255)
			if f200:
				return Color(150, 120, 100, 255)
			return Color(182, 164, 136, 195 if (re & 0x800) == 0 else 0)
		1:
			# Ando Prime: only true snow surfaces kick snow powder (f80 deep powder, f40 packed snow).
			if f80:
				return Color(238, 250, 255, 255)
			if f40:
				return Color(216, 244, 255, 190)
			return Color(220, 250, 255, 0)
		2:
			if f100:
				return Color(210, 240, 255, 255)
			if f40:
				return Color(175, 220, 245, 160)
			return Color(120, 150, 180, 0)
		4:
			if f100:
				return Color(195, 238, 230, 255)
			if re & 0x2000:
				return Color(255, 100, 30, 255)
			if f40:
				return Color(190, 150, 110, 255)
			if f200:
				return Color(175, 135, 85, 255)
			if f400:
				return Color(75, 70, 50, 255)
			return Color(110, 90, 80, 0)
		5:
			if f40:
				return Color(210, 130, 60, 210)
			if f200:
				return Color(210, 130, 60, 255)
			return Color(210, 130, 60, 0)
		6:
			if f40:
				return Color(186, 179, 170, 165)
			if f200:
				return Color(137, 122, 104, 235)
			return Color(203, 203, 204, 0)
		7:
			if f100:
				return Color(80, 230, 110, 255)
			if f200:
				return Color(150, 150, 210, 220)
			return Color(150, 150, 210, 0)
	return Color(0, 0, 0, 0)
