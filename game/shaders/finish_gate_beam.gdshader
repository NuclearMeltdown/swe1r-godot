shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, blend_add, shadows_disabled;

uniform vec4 beam_color = vec4(0.08, 1.0, 0.22, 0.90);
uniform float scroll_speed = 3.2;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

varying vec3 v_world_pos;

float fg_hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float fg_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = fg_hash31(i);
	float n100 = fg_hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = fg_hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = fg_hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = fg_hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = fg_hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = fg_hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = fg_hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fg_fbm(vec3 p) {
	float v = 0.62 * fg_noise3(p);
	v += 0.38 * fg_noise3(p * 2.13 + vec3(7.1, 3.3, 11.7));
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (beam_color.a <= 0.005) {
		discard;
	}
	mat4 inv_model = inverse(MODEL_MATRIX);
	vec3 cam_w = INV_VIEW_MATRIX[3].xyz;
	vec3 cam_l = (inv_model * vec4(cam_w, 1.0)).xyz;
	vec3 end_l = (inv_model * vec4(v_world_pos, 1.0)).xyz;
	vec3 dir_raw = end_l - cam_l;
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
		vec3 ls = (inv_model * vec4(ws, 1.0)).xyz;
		t_scene = length(ls - cam_l);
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

	const int STEPS = 20;
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float dt = (t_far - t_near) / float(STEPS);
	float world_step = dt * length((MODEL_MATRIX * vec4(rd_l, 0.0)).xyz);

	vec3 accum = vec3(0.0);
	float trans = 1.0;
	vec3 tint_lin = mix(pow((beam_color.rgb + 0.055) / 1.055, vec3(2.4)), beam_color.rgb / 12.92,
			lessThan(beam_color.rgb, vec3(0.04045)));

	for (int i = 0; i < STEPS; i++) {
		if (trans < 0.03) {
			break;
		}
		float t = t_near + (float(i) + jitter) * dt;
		vec3 p = cam_l + rd_l * t;
		float ax = abs(p.x);
		float end_fade = smoothstep(0.50, 0.43, ax);
		float socket = 1.0 - 0.30 * smoothstep(0.30, 0.50, ax);
		float ryz = length(vec2(p.y * 2.15, p.z * 2.05)) / max(socket, 0.25);
		if (ryz < 1.02 && end_fade > 0.001) {
			float n = fg_fbm(vec3(p.x * 8.0 - TIME * scroll_speed, p.y * 5.0, p.z * 5.0));
			float helix = 0.5 + 0.5 * sin(p.x * 26.0 - TIME * (scroll_speed * 2.4) + atan(p.z, p.y) * 2.0);
			float core = exp(-ryz * ryz * 11.5);
			float shell = 1.0 - smoothstep(0.18, 0.98, ryz - (n - 0.5) * 0.16);
			float wave = 0.62 + 0.38 * mix(n, helix, 0.45);
			float dens = shell * end_fade * wave * beam_color.a;
			vec3 col = tint_lin * (1.45 * wave + 1.15 * core) + vec3(0.95, 0.98, 1.0) * (core * 1.35 * wave);
			float step_a = 1.0 - exp(-dens * world_step * 0.85);
			accum += trans * col * step_a;
			trans *= (1.0 - step_a);
		}
	}

	float a = clamp(1.0 - trans, 0.0, 1.0);
	if (a < 0.003) {
		discard;
	}
	ALBEDO = accum;
	ALPHA = a;
}
