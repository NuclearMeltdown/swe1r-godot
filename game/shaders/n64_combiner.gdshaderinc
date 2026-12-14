// Material of an original model (OrigModel): the N64 two-cycle colour combiner
// (a - b) * c + d with the original's combine modes, per-axis texture wrap
// (repeat, mirror, clamp) and the vertex lighting of lit materials.
// All mixing happens on the stored (gamma) values like on the original; the result
// is converted to linear at the end. The shader using this sets render_mode.

uniform sampler2D tex : filter_linear_mipmap_anisotropic, repeat_enable;   // supports pixelated, smooth & sharp modes
uniform bool has_tex = false;
uniform ivec2 wrap = ivec2(0);              // per axis: 0 repeat, 1 mirror, 2 clamp
uniform vec2 tex_size = vec2(32.0);
uniform vec2 uv_offset = vec2(0.0);         // in texture periods (uv scroll animations)
uniform vec4 prim = vec4(1.0);
uniform vec4 env = vec4(1.0);
uniform vec3 tint = vec3(1.0);
uniform ivec4 cc_c1 = ivec4(1, 31, 4, 31);  // colour a, b, c, d of cycle 1
uniform ivec4 cc_a1 = ivec4(7, 7, 7, 1);
uniform ivec4 cc_c2 = ivec4(0, 31, 31, 31);
uniform ivec4 cc_a2 = ivec4(7, 7, 7, 0);
uniform bool lit = false;
uniform bool unlit_white = false;            // unlit mesh without vertex colours: colour 1.0
uniform bool alpha_cut = false;
uniform float fade = 1.0;                   // race pods: the dead/invincible light pulse
uniform float opacity = 1.0;                // optional transparency override for blended scene effects
uniform float emission_boost = 0.0;         // HDR bloom boost for emissive flames, binders and sparks
uniform vec3 emissive_grade_inv = vec3(1.0); // counter-tint so self-lit lights resist planet color grading
uniform float reflect_roughness = 0.30;     // roughness for water and sheer ice (never mirror-smooth)
uniform float ssr_strength = 0.0;           // screen-space reflection strength (0 disables on Low)
uniform int reflect_kind = 0;               // 0 none, 1 water (rippled), 2 sheer ice (frosted)
uniform int fire_spot_count = 0;
uniform vec4 fire_spots[4];                 // xyz: world breach point, w: radius (m)
uniform float fire_spot_intensity = 0.0;

// Scene light for lit materials, on Godot axes (OrigModel.set_light)
global uniform vec3 n64_light_dir;
global uniform vec3 n64_light_col;
global uniform vec3 n64_ambient;
global uniform int n64_tex_filter;           // 0 PIXELATED, 1 SMOOTH, 2 SHARP

varying vec4 shade;
varying vec3 v_view_nrm;
varying vec3 v_world_pos;
#ifdef N64_REFLECTIVE_BLEND
uniform sampler2D ssr_screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D ssr_depth_tex : hint_depth_texture, filter_nearest;
#endif

void vertex() {
	shade = COLOR;
	if (unlit_white) {
		shade.rgb = vec3(1.0);              // 0x432ba3: renderer default before any colour source
	}
	mat3 m3 = mat3(MODEL_MATRIX);
	float m_scale = max(max(length(m3[0]), length(m3[1])), max(length(m3[2]), 1e-6));
	mat3 m3_unit = mat3(m3[0] / m_scale, m3[1] / m_scale, m3[2] / m_scale);
	float m_det = determinant(m3_unit);
	vec3 world_n_raw = abs(m_det) > 1e-6 ? (transpose(inverse(m3_unit)) * NORMAL) : (m3_unit * NORMAL);
	float wn_len2 = dot(world_n_raw, world_n_raw);
	vec3 world_n = wn_len2 > 1e-8 ? world_n_raw * inversesqrt(wn_len2) : vec3(0.0, 1.0, 0.0);
#ifndef N64_SKY
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
#endif
#if defined(N64_SHADED) || defined(N64_TRACK_SHADED)
	v_view_nrm = (VIEW_MATRIX * vec4(world_n, 0.0)).xyz;
#ifdef N64_SHADED
	if (lit) {
		shade.rgb = vec3(1.0);              // Godot's lights shade it instead
	}
#endif
#else
	if (lit) {
		shade.rgb = min(n64_ambient + n64_light_col * max(dot(world_n, -n64_light_dir), 0.0), vec3(1.0));
	}
#endif
#ifdef N64_SKY
	// follow_model_position: centred on the camera, turned only; on the far plane (reverse Z)
	vec3 v = mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * VERTEX);
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
	POSITION.z = 0.0;
#endif
}

float wrap_axis(float u, int mode, float size) {
	if (mode == 1) {
		float m = mod(u, 2.0);
		u = m > 1.0 ? 2.0 - m : m;
	} else if (mode != 2) {
		return fract(u);
	}
	return clamp(u, 0.5 / size, 1.0 - 0.5 / size);
}

vec2 wrap_uv(vec2 u) {
	vec2 ts = max(tex_size, vec2(1.0));
	return vec2(wrap_axis(u.x, wrap.x, ts.x), wrap_axis(u.y, wrap.y, ts.y));
}

vec4 sample_n64_tex(vec2 uv) {
	vec2 ts = max(tex_size, vec2(1.0));
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if (n64_tex_filter == 0) {
		float foot = min(length(dx * ts), length(dy * ts));
		vec2 suv = (floor(uv * ts) + 0.5) / ts;
		vec4 near_s = textureGrad(tex, wrap_uv(suv), dx * 0.001, dy * 0.001);
		vec4 lin_s = textureGrad(tex, wrap_uv(uv), dx, dy);
		return mix(near_s, lin_s, smoothstep(0.65, 1.25, foot));
	}
	if (n64_tex_filter == 1) {
		return textureGrad(tex, wrap_uv(uv), dx, dy);
	}
#ifdef N64_SKY
	return textureGrad(tex, wrap_uv(uv), dx, dy);
#endif
	float foot = min(length(dx * ts), length(dy * ts));
	vec4 c = textureGrad(tex, wrap_uv(uv), dx, dy);
	if (foot > 1.8) {
		return c;
	}
	float detail = clamp(1.35 - foot * 0.40, 0.30, 1.0);
	vec2 texel = 1.0 / ts;
	vec2 step_uv = clamp(max(texel * 0.92, (abs(dx) + abs(dy)) * 0.55), texel * 0.75, texel * 2.2);
	vec3 nn = textureGrad(tex, wrap_uv(uv + vec2(0.0, step_uv.y)), dx, dy).rgb;
	vec3 ss = textureGrad(tex, wrap_uv(uv - vec2(0.0, step_uv.y)), dx, dy).rgb;
	vec3 ee = textureGrad(tex, wrap_uv(uv + vec2(step_uv.x, 0.0)), dx, dy).rgb;
	vec3 ww = textureGrad(tex, wrap_uv(uv - vec2(step_uv.x, 0.0)), dx, dy).rgb;
	vec3 mn = min(c.rgb, min(min(nn, ss), min(ee, ww)));
	vec3 mx = max(c.rgb, max(max(nn, ss), max(ee, ww)));
	vec3 amp = clamp(sqrt(clamp(min(mn, 1.0 - mx) / max(mx, vec3(1e-4)), vec3(0.0), vec3(1.0))), vec3(0.28), vec3(1.0));
	vec3 cas_w = amp * (-0.215 * detail);
	c.rgb = clamp((c.rgb + (nn + ss + ee + ww) * cas_w) / max(vec3(1.0) + 4.0 * cas_w, vec3(0.08)), mn, mx);
	return c;
}

vec3 col_in(int i, vec4 comb, vec4 t, vec4 sh) {
	if (i == 0) return comb.rgb;
	if (i == 1 || i == 2) return t.rgb;
	if (i == 3) return prim.rgb;
	if (i == 4) return sh.rgb;
	if (i == 5) return env.rgb;
	return vec3(0.0);
}

// a: 6 = one; b: no one; c: 7..12 alphas; d: 6 = one
vec3 col_a(int i, vec4 comb, vec4 t, vec4 sh) { return i == 6 ? vec3(1.0) : col_in(i, comb, t, sh); }
vec3 col_b(int i, vec4 comb, vec4 t, vec4 sh) { return i >= 6 ? vec3(0.0) : col_in(i, comb, t, sh); }
vec3 col_c(int i, vec4 comb, vec4 t, vec4 sh) {
	if (i == 7) return vec3(comb.a);
	if (i == 8 || i == 9) return vec3(t.a);
	if (i == 10) return vec3(prim.a);
	if (i == 11) return vec3(sh.a);
	if (i == 12) return vec3(env.a);
	return i >= 6 ? vec3(0.0) : col_in(i, comb, t, sh);
}

float alpha_in(int i, vec4 comb, vec4 t, vec4 sh, bool c) {
	if (i == 0) return c ? 0.0 : comb.a;   // c: LOD fraction
	if (i == 1 || i == 2) return t.a;
	if (i == 3) return prim.a;
	if (i == 4) return sh.a;
	if (i == 5) return env.a;
	if (i == 6) return c ? 0.0 : 1.0;      // c: primitive LOD fraction
	return 0.0;
}

vec4 cycle(ivec4 cc, ivec4 ac, vec4 comb, vec4 t, vec4 sh) {
	vec3 rgb = (col_a(cc.x, comb, t, sh) - col_b(cc.y, comb, t, sh)) * col_c(cc.z, comb, t, sh)
			+ (cc.w == 6 ? vec3(1.0) : col_in(cc.w, comb, t, sh));
	float a = (alpha_in(ac.x, comb, t, sh, false) - alpha_in(ac.y, comb, t, sh, false))
			* alpha_in(ac.z, comb, t, sh, true) + alpha_in(ac.w, comb, t, sh, false);
	return clamp(vec4(rgb, a), 0.0, 1.0);
}

void fragment() {
	vec4 t = vec4(1.0);
	if (has_tex) {
		t = sample_n64_tex(UV + uv_offset);
	}
	vec4 c = cycle(cc_c1, cc_a1, vec4(0.0), t, shade);
	c = cycle(cc_c2, cc_a2, c, t, shade);
	if (alpha_cut && c.a < 0.5) {
		discard;
	}
	vec3 linear_col = mix(pow((c.rgb + 0.055) / 1.055, vec3(2.4)), c.rgb / 12.92, lessThan(c.rgb, vec3(0.04045))) * fade * tint;
#ifdef N64_SKY
	ALBEDO = linear_col;
	ALPHA = 1.0;                            // opaque layers in the blended pass
#else
	float hull_scorch = 0.0;
	vec3 hull_fire_em = vec3(0.0);
	if (fire_spot_count > 0 && fire_spot_intensity > 0.01) {
		float n_sp = 0.5 + 0.5 * sin(v_world_pos.x * 19.0 + TIME * 9.0 + sin(v_world_pos.z * 17.0 - TIME * 7.0))
				* cos(v_world_pos.y * 23.0 + TIME * 13.0);
		for (int fi = 0; fi < 4; fi++) {
			if (fi >= fire_spot_count) {
				break;
			}
			float r_sp = max(fire_spots[fi].w, 0.05);
			float fd = length(v_world_pos - fire_spots[fi].xyz) / r_sp;
			if (fd < 2.2) {
				float n_mod = fd - (n_sp - 0.5) * 0.42;
				float ring = 1.0 - smoothstep(0.60, 1.95, n_mod);
				hull_scorch = max(hull_scorch, ring * 0.88 * fire_spot_intensity);
				float ember_g = 1.0 - smoothstep(0.15, 1.12, n_mod);
				float crack = pow(clamp(1.0 - fd * 0.68, 0.0, 1.0), 1.55) * (0.55 + 0.85 * n_sp);
				vec3 col_b = mix(vec3(2.6, 0.30, 0.02), vec3(6.6, 2.7, 0.38), clamp(crack, 0.0, 1.0));
				hull_fire_em += col_b * ember_g * (0.65 + 0.75 * n_sp) * fire_spot_intensity;
			}
		}
		linear_col *= (1.0 - hull_scorch * 0.82);
	}
#ifdef N64_BLEND
	if (opacity <= 0.001) {
		discard;
	}
	ALPHA = c.a * opacity;
#endif
#if defined(N64_SHADED) || defined(N64_TRACK_SHADED)
	ALBEDO = linear_col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	// N64/SWE1R triangles wind CCW outward, so Godot's !FRONT_FACING flip would invert
	// unmirrored pods and roads. Restore the outward view-space normal directly.
	float nrm_len2 = dot(v_view_nrm, v_view_nrm);
	vec3 tn = nrm_len2 > 1e-8 ? v_view_nrm * inversesqrt(nrm_len2) : vec3(0.0, 0.0, 1.0);
#if defined(N64_TRACK_SHADED) && defined(N64_TWOSIDED)
	if (!FRONT_FACING) {
		tn = -tn;
	}
#endif
#if defined(N64_REFLECTIVE) || defined(N64_REFLECTIVE_BLEND)
	float w_var = 0.0;
	if (reflect_kind == 1) {
		float rx = sin(v_world_pos.x * 0.42 + TIME * 1.9 + cos(v_world_pos.z * 0.31 - TIME * 1.1));
		float rz = cos(v_world_pos.z * 0.39 - TIME * 1.6 + sin(v_world_pos.x * 0.27 + TIME * 0.9));
		vec3 w_pert = (VIEW_MATRIX * vec4(rx * 0.055, 0.0, rz * 0.055, 0.0)).xyz;
		tn = normalize(tn + w_pert);
		w_var = 0.5 + 0.5 * (rx * 0.5 + rz * 0.5);
	} else if (reflect_kind == 2) {
		float fx = sin(v_world_pos.x * 0.85 + cos(v_world_pos.z * 0.72));
		float fz = cos(v_world_pos.z * 0.78 - sin(v_world_pos.x * 0.64));
		vec3 f_pert = (VIEW_MATRIX * vec4(fx * 0.045, 0.0, fz * 0.045, 0.0)).xyz;
		tn = normalize(tn + f_pert);
		w_var = 0.5 + 0.5 * (fx * 0.5 + fz * 0.5);
	}
	float r_eff = clamp(reflect_roughness + w_var * 0.09, 0.24, 0.44);
	ROUGHNESS = r_eff;
	METALLIC = 0.0;
	SPECULAR = 0.62;
#endif
	NORMAL = tn;
	if (emission_boost > 0.0) {
		EMISSION = linear_col * emission_boost * emissive_grade_inv;
	}
	if (fire_spot_count > 0) {
		EMISSION += hull_fire_em;
	}
#ifdef N64_REFLECTIVE_BLEND
	if (ssr_strength > 0.01) {
		vec3 rdir = normalize(reflect(-VIEW, tn));
		float ndv = clamp(dot(tn, VIEW), 0.0, 1.0);
		float fresnel = clamp(0.05 + 0.55 * pow(1.0 - ndv, 3.0), 0.05, 0.60);
		if (rdir.z < 0.72) {
			vec2 hit_uv = vec2(-1.0);
			for (int si = 1; si <= 8; si++) {
				float frac = float(si) / 8.0;
				float step_d = mix(1.8, 48.0, frac * frac);
				vec3 sp = VERTEX + rdir * step_d;
				vec4 clip = PROJECTION_MATRIX * vec4(sp, 1.0);
				if (clip.w <= 0.01) {
					break;
				}
				vec2 suv = (clip.xy / clip.w) * 0.5 + 0.5;
				if (suv.x <= 0.02 || suv.x >= 0.98 || suv.y <= 0.02 || suv.y >= 0.98) {
					break;
				}
				float raw_d = texture(ssr_depth_tex, suv).x;
				if (raw_d > 0.0001) {
					vec4 vh = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, raw_d, 1.0);
					vh.xyz /= vh.w;
					float dz = vh.z - sp.z;
					if (dz > 0.08 && dz < max(2.6, step_d * 0.45)) {
						hit_uv = suv;
						break;
					}
				}
				if (si == 8 && raw_d <= 0.0001) {
					hit_uv = suv;
				}
			}
			if (hit_uv.x > 0.0) {
				float edge = clamp(min(hit_uv.x, 1.0 - hit_uv.x) * 7.0, 0.0, 1.0)
						* clamp(min(hit_uv.y, 1.0 - hit_uv.y) * 7.0, 0.0, 1.0);
				float blur_lod = reflect_kind == 2 ? 3.2 : 2.6;
				vec3 ssr_col = textureLod(ssr_screen_tex, hit_uv, blur_lod).rgb;
				float weight = fresnel * ssr_strength * edge * (1.0 - r_eff * 0.65);
				EMISSION += ssr_col * weight * 0.85;
				ALPHA = clamp(c.a * opacity + weight * 0.22, 0.0, 0.90);
			}
		}
	}
#endif
#else
	ALBEDO = linear_col * (1.0 + emission_boost) * mix(vec3(1.0), emissive_grade_inv, step(0.01, emission_boost)) + hull_fire_em;
#endif
#endif
}

#ifdef N64_TRACK_SHADED
void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
		float sun_wrap = mix(0.30, 1.0, pow(ndl, 0.75));
		DIFFUSE_LIGHT += sun_wrap * 0.52 * ATTENUATION * LIGHT_COLOR / PI;
	} else if (ATTENUATION > 0.005) {
		float wrap_ndl = clamp(dot(NORMAL, LIGHT) * 0.72 + 0.28, 0.0, 1.0) * smoothstep(-0.20, 0.02, dot(NORMAL, LIGHT));
		vec3 l_term = wrap_ndl * ATTENUATION * LIGHT_COLOR / PI;
		DIFFUSE_LIGHT += l_term;
#if !defined(N64_REFLECTIVE) && !defined(N64_REFLECTIVE_BLEND)
		vec3 raw_t = vec3(0.45);
		if (has_tex) {
			vec2 uv = UV + uv_offset;
			raw_t = texture(tex, vec2(wrap_axis(uv.x, wrap.x, tex_size.x), wrap_axis(uv.y, wrap.y, tex_size.y))).rgb;
		}
		vec3 tex_lin = mix(pow((raw_t + 0.055) / 1.055, vec3(2.4)), raw_t / 12.92, lessThan(raw_t, vec3(0.04045))) * fade * tint;
		vec3 extra_albedo = max(tex_lin * 0.65 - ALBEDO, vec3(0.0));
		SPECULAR_LIGHT += l_term * extra_albedo;
#endif
	}
#if defined(N64_REFLECTIVE) || defined(N64_REFLECTIVE_BLEND)
	if (ATTENUATION > 0.005) {
		vec3 h_vec = normalize(LIGHT + VIEW);
		float shininess = mix(18.0, 56.0, clamp(1.0 - ROUGHNESS, 0.0, 1.0));
		float spec = pow(max(dot(NORMAL, h_vec), 0.0), shininess);
		SPECULAR_LIGHT += spec * 0.26 * ATTENUATION * LIGHT_COLOR;
	}
#endif
}
#endif
