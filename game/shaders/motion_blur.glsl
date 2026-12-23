#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D color_tex;
layout(set = 0, binding = 1) uniform sampler2D vel_tex;
layout(set = 0, binding = 2) uniform sampler2D depth_tex;
layout(set = 0, binding = 3, rgba16f) uniform writeonly image2D out_img;
layout(set = 0, binding = 4) uniform sampler2D fg_tex;

layout(push_constant, std430) uniform Params {
	vec2 inv_size;
	float shutter_scale;
	float max_uv;
	int tap_count;
	int pass_mode;         // 0 = blur, 1 = copy_only, 2 = fg_dilate
	int store_blend_alpha; // 1 = store blend in .a (for MSAA blit), 0 = store center_col.a
	int pad0;
} pc;

shared vec2 s_dv[12][12];

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = imageSize(out_img);

	// Pre-pass 2 must run barrier() across all workgroup threads before bounds return.
	if (pc.pass_mode == 2) {
		ivec2 base = ivec2(gl_WorkGroupID.xy) * 8 - ivec2(2);
		ivec2 sz_max = sz - ivec2(1);
		for (uint idx = gl_LocalInvocationIndex; idx < 144u; idx += 64u) {
			int lx = int(idx % 12u);
			int ly = int(idx / 12u);
			ivec2 p = clamp(base + ivec2(lx, ly), ivec2(0), sz_max);
			float d = texelFetch(depth_tex, p, 0).r * 100.0;
			float v = length(texelFetch(vel_tex, p, 0).rg * pc.shutter_scale);
			s_dv[ly][lx] = vec2(d, v);
		}
		barrier();
		if (px.x >= sz.x || px.y >= sz.y) {
			return;
		}
		ivec2 lc = ivec2(gl_LocalInvocationID.xy) + ivec2(2);
		float d3 = -1.0;
		float v3 = 1e9;
		float d5 = -1.0;
		float v5 = 1e9;
		for (int dy = -2; dy <= 2; dy++) {
			for (int dx = -2; dx <= 2; dx++) {
				vec2 dv = s_dv[lc.y + dy][lc.x + dx];
				if (dv.x > d5 + 0.0005 || (abs(dv.x - d5) <= 0.0005 && dv.y < v5)) {
					d5 = dv.x;
					v5 = dv.y;
				}
				if (abs(dx) <= 1 && abs(dy) <= 1) {
					if (dv.x > d3 + 0.0005 || (abs(dv.x - d3) <= 0.0005 && dv.y < v3)) {
						d3 = dv.x;
						v3 = dv.y;
					}
				}
			}
		}
		imageStore(out_img, px, vec4(d3, v3, d5, v5));
		return;
	}

	if (px.x >= sz.x || px.y >= sz.y) {
		return;
	}
	if (pc.pass_mode == 1) {
		imageStore(out_img, px, texelFetch(color_tex, px, 0));
		return;
	}

	vec2 uv = (vec2(px) + 0.5) * pc.inv_size;
	vec4 center_col = texelFetch(color_tex, px, 0);
	vec4 unblurred = vec4(center_col.rgb, pc.store_blend_alpha != 0 ? 0.0 : center_col.a);
	if (pc.shutter_scale <= 0.0001 || pc.tap_count <= 1) {
		imageStore(out_img, px, unblurred);
		return;
	}

	vec2 vel = texelFetch(vel_tex, px, 0).rg * pc.shutter_scale;
	float len = length(vel);
	float min_uv = length(pc.inv_size) * 0.45;
	if (len <= min_uv) {
		imageStore(out_img, px, unblurred);
		return;
	}

	float center_d = texelFetch(depth_tex, px, 0).r * 100.0;
	vec4 c_fg = texelFetch(fg_tex, px, 0);
	if (c_fg.x > center_d * 1.12 + 0.004 && c_fg.y < len * 0.55) {
		imageStore(out_img, px, unblurred);
		return;
	}

	if (len > pc.max_uv) {
		vel *= pc.max_uv / len;
		len = pc.max_uv;
	}

	float jitter = fract(52.9829189 * fract(dot(vec2(px), vec2(0.06711056, 0.00583715)))) - 0.5;
	vec3 acc = center_col.rgb;
	float w_sum = 1.0;
	vec2 uv_lo = pc.inv_size * 0.5;
	vec2 uv_hi = vec2(1.0) - uv_lo;

	for (int i = 0; i < pc.tap_count; i++) {
		float t = (float(i) + 0.5 + jitter * 0.75) / float(pc.tap_count) - 0.5;
		vec2 suv = clamp(uv + vel * t, uv_lo, uv_hi);
		vec4 t_fg = textureLod(fg_tex, suv, 0.0);
		bool fg_static = (t_fg.z > center_d * 1.10 + 0.004) && (t_fg.w < len * 0.65);
		bool bg_behind = (center_d > t_fg.x * 1.12 + 0.004) && (len < 0.012 || len < t_fg.y * 0.65);
		float w = (fg_static || bg_behind) ? 0.0 : 1.0;
		acc += textureLod(color_tex, suv, 0.0).rgb * w;
		w_sum += w;
	}

	float blend = (w_sum > 1.001) ? smoothstep(min_uv, min_uv * 2.0, len) : 0.0;
	vec3 blurred_rgb = acc / max(w_sum, 1.0);
	if (pc.store_blend_alpha != 0) {
		imageStore(out_img, px, vec4(blurred_rgb, blend));
	} else {
		imageStore(out_img, px, vec4(mix(center_col.rgb, blurred_rgb, blend), center_col.a));
	}
}
