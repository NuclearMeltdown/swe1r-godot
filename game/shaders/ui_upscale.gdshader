shader_type canvas_item;
// Upscaler for the menu and HUD layers (sharp bilinear): every texel stays a crisp block at any
// window scale, only the step between two texels is smoothed over one screen pixel, so edges
// neither stair-step unevenly at odd scales nor melt into rounded blobs. Evaluated per screen
// pixel, nothing upscaled is ever stored. Works premultiplied: transparent texels never bleed
// the colour hidden under alpha 0 into an edge.

global uniform int n64_tex_filter;           // 0 PIXELATED, 1 SMOOTH, 2 SHARP

varying vec4 v_col;


void vertex() {
	v_col = COLOR;
}


void fragment() {
	ivec2 size = textureSize(TEXTURE, 0);
	vec2 pos = UV * vec2(size) - 0.5;                    // texel centres on whole numbers
	vec2 deriv = fwidth(pos);
	float ds = max(deriv.x, deriv.y);
	if (ds > 0.9) {
		// HD fonts / HD sprites downscaled: mipmapped linear filtering preserves thin strokes cleanly.
		COLOR = textureLod(TEXTURE, UV, clamp(log2(ds) * 0.75, 0.0, 2.0)) * v_col;
	} else {
		ivec2 hi = size - 1;
		if (n64_tex_filter == 0) {
			ivec2 pi = clamp(ivec2(floor(UV * vec2(size))), ivec2(0), hi);
			COLOR = texelFetch(TEXTURE, pi, 0) * v_col;
		} else {
			vec2 w = clamp(deriv, vec2(1e-3), vec2(1.0));     // texels per screen pixel
			vec2 p0 = floor(pos);
			vec2 f = n64_tex_filter == 1
					? clamp(pos - p0, 0.0, 1.0)
					: clamp((pos - p0 - 0.5) / w + 0.5, 0.0, 1.0);
			ivec2 p = ivec2(p0);
			vec4 c00 = texelFetch(TEXTURE, clamp(p, ivec2(0), hi), 0);
			vec4 c10 = texelFetch(TEXTURE, clamp(p + ivec2(1, 0), ivec2(0), hi), 0);
			vec4 c01 = texelFetch(TEXTURE, clamp(p + ivec2(0, 1), ivec2(0), hi), 0);
			vec4 c11 = texelFetch(TEXTURE, clamp(p + ivec2(1, 1), ivec2(0), hi), 0);
			c00.rgb *= c00.a;
			c10.rgb *= c10.a;
			c01.rgb *= c01.a;
			c11.rgb *= c11.a;
			vec4 a = mix(c00, c10, f.x);
			vec4 b = mix(c01, c11, f.x);
			vec4 res = mix(a, b, f.y);
			COLOR = vec4(res.rgb / max(res.a, 1e-5), res.a) * v_col;
		}
	}
}
