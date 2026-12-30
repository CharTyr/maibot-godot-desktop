shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled;

// Mai Valley Desktop Pet · Transparent-Safe Internal Depth Crease + Cavity AO + Relief Pass
// Runs at native 16.0 px/m low-res SubViewport resolution inside IsleDesktopPetMode:
// - Discards empty background pixels (z >= bg_depth_cutoff) so window transparency stays exact alpha=0.
// - Applies subtle warm-ink internal overlap creases, analytic cavity AO, and sunlit inner bevel relief
//   strictly between foreground pixels (outer 1px chromatic silhouette outline is drawn cleanly in 2D upscale).
// - Preserves Forward+ (Reverse-Z linear) and GL Compatibility (NDC sRGB) parity and M1 warm dark floor.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

uniform vec3 outline_color : source_color = vec3(0.2588, 0.1647, 0.1765);
uniform float depth_threshold = 0.24;
uniform float normal_threshold = 0.74;
uniform float relief_highlight = 0.064;
uniform float cavity_ao_strength : hint_range(0.0, 1.5) = 0.78;
uniform float bg_depth_cutoff = 35.0;
uniform bool turbo_mode = false;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

vec3 get_view_pos_fast(vec2 uv, bool is_ortho, vec3 p_scale, vec3 p_bias, mat4 inv_proj) {
	float raw_d = textureLod(depth_tex, uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float ndc_z = raw_d * 2.0 - 1.0;
#else
	float ndc_z = raw_d;
#endif
	if (is_ortho) {
		vec2 ndc_xy = uv * 2.0 - 1.0;
		return vec3(ndc_xy * p_scale.xy + p_bias.xy, ndc_z * p_scale.z + p_bias.z);
	}
	vec3 ndc = vec3(uv * 2.0 - 1.0, ndc_z);
	vec4 view_p = inv_proj * vec4(ndc, 1.0);
	return view_p.xyz / max(view_p.w, 0.0001);
}

vec3 reconstruct_view_normal_fg(
	vec3 p0, vec3 pl, vec3 pr, vec3 pu, vec3 pd,
	bool fg_l, bool fg_r, bool fg_u, bool fg_d
) {
	vec3 dx = vec3(1.0, 0.0, 0.0);
	if (fg_l && fg_r) {
		dx = (abs(pr.z - p0.z) < abs(p0.z - pl.z)) ? (pr - p0) : (p0 - pl);
	} else if (fg_r) {
		dx = pr - p0;
	} else if (fg_l) {
		dx = p0 - pl;
	}

	vec3 dy = vec3(0.0, 1.0, 0.0);
	if (fg_u && fg_d) {
		dy = (abs(pd.z - p0.z) < abs(p0.z - pu.z)) ? (pd - p0) : (p0 - pu);
	} else if (fg_d) {
		dy = pd - p0;
	} else if (fg_u) {
		dy = p0 - pu;
	}

	vec3 n = cross(dy, dx);
	float len2 = dot(n, n);
	return (len2 > 1e-12) ? (n * inversesqrt(len2)) : vec3(0.0, 0.0, 1.0);
}

bool is_internal_depth_edge(vec3 normal, vec3 delta, float eff_thresh) {
	return -delta.z > eff_thresh && abs(dot(normal, delta)) > 0.02 + 0.01 * abs(delta.z);
}

float eval_cavity_fg(vec3 p_c, vec3 n_c, vec3 p_s, vec3 n_s, float max_dz) {
	if (abs(p_s.z - p_c.z) > max_dz) {
		return 0.0;
	}
	vec3 diff = p_s - p_c;
	float d2 = dot(diff, diff);
	if (d2 < 0.000625 || d2 > 0.4225) {
		return 0.0;
	}
	float raw_conc = dot(n_c, diff);
	if (raw_conc <= 0.0 || raw_conc * raw_conc <= 0.0324 * d2) {
		return 0.0;
	}
	float plane_angle = 1.0 - clamp(dot(n_c, n_s), -1.0, 1.0);
	if (plane_angle < 0.16) {
		return 0.0;
	}
	float dist = sqrt(d2);
	float concave = raw_conc / dist;
	float prox = 1.0 - smoothstep(0.08, 0.62, dist);
	return clamp((concave - 0.18) * 1.85, 0.0, 1.0) * smoothstep(0.16, 0.56, plane_angle) * prox;
}

vec3 lin_to_srgb(vec3 c) {
	vec3 cl = max(c, vec3(0.0));
	return mix(cl * 12.92, 1.055 * pow(cl, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), cl));
}

vec3 srgb_to_lin(vec3 c) {
	vec3 cl = max(c, vec3(0.0));
	return mix(cl / 12.92, pow((cl + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), cl));
}

void fragment() {
	bool is_ortho = abs(PROJECTION_MATRIX[3][3] - 1.0) < 0.001;
	vec3 p_scale = vec3(INV_PROJECTION_MATRIX[0][0], INV_PROJECTION_MATRIX[1][1], INV_PROJECTION_MATRIX[2][2]);
	vec3 p_bias = vec3(INV_PROJECTION_MATRIX[3][0], INV_PROJECTION_MATRIX[3][1], INV_PROJECTION_MATRIX[3][2]);

	vec3 p_c = get_view_pos_fast(SCREEN_UV, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
	float z_c = -p_c.z;
	if (z_c >= bg_depth_cutoff) {
		discard;
	}

	vec2 texel = 1.0 / VIEWPORT_SIZE;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 base_col = srgb_to_lin(textureLod(screen_tex, SCREEN_UV, 0.0).rgb);
	vec3 outline_col_lin = srgb_to_lin(outline_color);
#else
	vec3 base_col = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	vec3 outline_col_lin = outline_color;
#endif

	vec2 uv_l = clamp(SCREEN_UV + vec2(-texel.x, 0.0), vec2(0.0), vec2(1.0));
	vec2 uv_r = clamp(SCREEN_UV + vec2( texel.x, 0.0), vec2(0.0), vec2(1.0));
	vec2 uv_u = clamp(SCREEN_UV + vec2(0.0, -texel.y), vec2(0.0), vec2(1.0));
	vec2 uv_d = clamp(SCREEN_UV + vec2(0.0,  texel.y), vec2(0.0), vec2(1.0));

	vec3 p_l = get_view_pos_fast(uv_l, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
	vec3 p_r = get_view_pos_fast(uv_r, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
	vec3 p_u = get_view_pos_fast(uv_u, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
	vec3 p_d = get_view_pos_fast(uv_d, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);

	bool fg_l = (-p_l.z) < bg_depth_cutoff;
	bool fg_r = (-p_r.z) < bg_depth_cutoff;
	bool fg_u = (-p_u.z) < bg_depth_cutoff;
	bool fg_d = (-p_d.z) < bg_depth_cutoff;

	vec3 n_c = reconstruct_view_normal_fg(p_c, p_l, p_r, p_u, p_d, fg_l, fg_r, fg_u, fg_d);
	bool is_inner_sil =
		(fg_l && is_internal_depth_edge(n_c, p_l - p_c, depth_threshold)) ||
		(fg_r && is_internal_depth_edge(n_c, p_r - p_c, depth_threshold)) ||
		(fg_u && is_internal_depth_edge(n_c, p_u - p_c, depth_threshold)) ||
		(fg_d && is_internal_depth_edge(n_c, p_d - p_c, depth_threshold));

	vec3 final_col = base_col;
	if (is_inner_sil) {
		float base_luma = dot(base_col, vec3(0.299, 0.587, 0.114));
		vec3 tinted_ink = mix(outline_col_lin, base_col * 0.42 + outline_col_lin * 0.48, 0.34);
		final_col = mix(base_col * 0.56, tinted_ink, mix(0.68, 0.80, smoothstep(0.15, 0.65, base_luma)));
	} else if (!turbo_mode && fg_l && fg_r && fg_u && fg_d) {
		vec2 uv_ul = clamp(SCREEN_UV + vec2(-texel.x, -texel.y), vec2(0.0), vec2(1.0));
		vec2 uv_ur = clamp(SCREEN_UV + vec2( texel.x, -texel.y), vec2(0.0), vec2(1.0));
		vec2 uv_dl = clamp(SCREEN_UV + vec2(-texel.x,  texel.y), vec2(0.0), vec2(1.0));
		vec2 uv_dr = clamp(SCREEN_UV + vec2( texel.x,  texel.y), vec2(0.0), vec2(1.0));
		vec2 uv_l2 = clamp(SCREEN_UV + vec2(-texel.x * 2.0, 0.0), vec2(0.0), vec2(1.0));
		vec2 uv_r2 = clamp(SCREEN_UV + vec2( texel.x * 2.0, 0.0), vec2(0.0), vec2(1.0));
		vec2 uv_u2 = clamp(SCREEN_UV + vec2(0.0, -texel.y * 2.0), vec2(0.0), vec2(1.0));
		vec2 uv_d2 = clamp(SCREEN_UV + vec2(0.0,  texel.y * 2.0), vec2(0.0), vec2(1.0));

		vec3 p_ul = get_view_pos_fast(uv_ul, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_ur = get_view_pos_fast(uv_ur, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_dl = get_view_pos_fast(uv_dl, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_dr = get_view_pos_fast(uv_dr, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_l2 = get_view_pos_fast(uv_l2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_r2 = get_view_pos_fast(uv_r2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_u2 = get_view_pos_fast(uv_u2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_d2 = get_view_pos_fast(uv_d2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);

		bool fg_ul = (-p_ul.z) < bg_depth_cutoff;
		bool fg_ur = (-p_ur.z) < bg_depth_cutoff;
		bool fg_dl = (-p_dl.z) < bg_depth_cutoff;
		bool fg_dr = (-p_dr.z) < bg_depth_cutoff;
		bool fg_l2 = (-p_l2.z) < bg_depth_cutoff;
		bool fg_r2 = (-p_r2.z) < bg_depth_cutoff;
		bool fg_u2 = (-p_u2.z) < bg_depth_cutoff;
		bool fg_d2 = (-p_d2.z) < bg_depth_cutoff;

		vec3 n_u = reconstruct_view_normal_fg(p_u, p_ul, p_ur, p_u2, p_c, fg_ul, fg_ur, fg_u2, true);
		vec3 n_l = reconstruct_view_normal_fg(p_l, p_l2, p_c, p_ul, p_dl, fg_l2, true, fg_ul, fg_dl);
		float dn = distance(n_c, n_u) * 0.65 + distance(n_c, n_l) * 0.55;
		float convex_check = min(dot(n_c, p_u - p_c), dot(n_c, p_l - p_c));
		bool is_inner_crease = (dn > normal_threshold) && (convex_check < 0.04)
			&& (abs(p_c.z - p_u.z) < depth_threshold * 0.65)
			&& (abs(p_c.z - p_l.z) < depth_threshold * 0.65);

		float cav = 0.0;
		if (cavity_ao_strength > 0.01) {
			vec3 n_r = reconstruct_view_normal_fg(p_r, p_c, p_r2, p_ur, p_dr, true, fg_r2, fg_ur, fg_dr);
			vec3 n_d = reconstruct_view_normal_fg(p_d, p_dl, p_dr, p_c, p_d2, fg_dl, fg_dr, true, fg_d2);
			cav += eval_cavity_fg(p_c, n_c, p_l, n_l, depth_threshold);
			cav += eval_cavity_fg(p_c, n_c, p_r, n_r, depth_threshold);
			cav += eval_cavity_fg(p_c, n_c, p_u, n_u, depth_threshold);
			cav += eval_cavity_fg(p_c, n_c, p_d, n_d, depth_threshold);
			cav *= cavity_ao_strength * 1.32;
		}

		if (cav > 0.68) {
			final_col = base_col * vec3(0.85, 0.86, 0.92);
		} else if (cav > 0.30) {
			final_col = base_col * vec3(0.92, 0.93, 0.96);
		} else if (is_inner_crease) {
			float luma = dot(base_col, vec3(0.299, 0.587, 0.114));
			float sun_facing = clamp(n_c.y * 0.65 - n_c.x * 0.35 + 0.32, 0.22, 1.12);
			float lum_gate = smoothstep(0.18, 0.40, luma) * (1.0 - smoothstep(0.82, 0.96, luma) * 0.78);
			float bev = relief_highlight * sun_facing * lum_gate;
			final_col = clamp(base_col + vec3(bev * 1.05, bev * 0.98, bev * 0.82), vec3(0.0086, 0.0060, 0.0052), vec3(1.0));
		}
	}

	vec3 out_lin = max(final_col, vec3(0.0086, 0.0060, 0.0052));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = lin_to_srgb(out_lin);
#else
	ALBEDO = out_lin;
#endif
	ALPHA = 1.0;
}
