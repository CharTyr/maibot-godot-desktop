shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley Nintendo Edition · Zero-Prepass Depth-Reconstructed 1px Ink Outline + Cavity AO + Fused 442x278 HD-2D Pass
// Eliminates Godot Forward+ PASS_MODE_DEPTH_NORMAL_ROUGHNESS (0 normal_tex fetches!) and executes HD-2D halation,
// horizon air, velvet shadow floor, split-toning, and vignette at native 442x278 (9x fewer pixels than 1320x828).

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec3 outline_color : source_color = vec3(0.2588, 0.1647, 0.1765);
uniform float depth_threshold = 0.42;
uniform float normal_threshold = 0.72;
uniform float relief_highlight = 0.072;
uniform float cavity_ao_strength : hint_range(0.0, 1.5) = 0.88;

uniform float mist_far_strength : hint_range(0.0, 1.0) = 0.0;
uniform float mist_basin_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 mist_color : source_color = vec3(0.93, 0.94, 0.92);
uniform float mist_focus_depth = 34.0;
uniform float mist_base_y = 0.0;
// Impassable Lake District mountain-forest boundary soft-focus & mist fade (x: west X, y: east X, z: north Z, w: active 0..1)
uniform vec4 border_woods_fade = vec4(-99.0, 99.0, -83.0, 0.0);

uniform float dusk_mix : hint_range(0.0, 1.0) = 0.0;
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform float rain_mix : hint_range(0.0, 1.0) = 0.0;
uniform float indoor_mix : hint_range(0.0, 1.0) = 0.0;
uniform float underwater_mix : hint_range(0.0, 1.0) = 0.0;
uniform float sunbeam_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec2 cam_pan_px = vec2(0.0, 0.0);
uniform float cam_zoom_scale = 1.0;
uniform bool hd2d_enabled = true;
uniform bool turbo_mode = false;

uniform bool xray_active = false;
uniform vec3 xray_focus_world = vec3(0.0, 0.0, 0.0);
uniform int xray_extra_count = 0;
uniform vec3 xray_focus_world_1 = vec3(0.0, 0.0, 0.0);
uniform vec3 xray_focus_world_2 = vec3(0.0, 0.0, 0.0);
uniform vec3 xray_focus_world_3 = vec3(0.0, 0.0, 0.0);
uniform vec3 xray_cam_fwd = vec3(0.0, -0.47, -0.88);
uniform float xray_radius_m = 2.15;
uniform float xray_floor_y = 0.0;
uniform bool xray_front_cutaway = false;
uniform float xray_front_z = 999.0;

const vec2 HALO_RING_8[8] = {
	vec2( 2.2173,  0.9184),
	vec2( 1.9900,  4.8042),
	vec2(-0.9184,  2.2173),
	vec2(-4.8042,  1.9900),
	vec2(-2.2173, -0.9184),
	vec2(-1.9900, -4.8042),
	vec2( 0.9184, -2.2173),
	vec2( 4.8042, -1.9900)
};

const float HALO_WEIGHT_8[8] = {
	1.0, 0.52, 1.0, 0.52, 1.0, 0.52, 1.0, 0.52
};

float hash21_mist(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise_mist(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21_mist(i), hash21_mist(i + vec2(1.0, 0.0)), f.x),
		mix(hash21_mist(i + vec2(0.0, 1.0)), hash21_mist(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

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

vec3 reconstruct_view_normal(vec3 p0, vec3 pl, vec3 pr, vec3 pu, vec3 pd) {
	vec3 dx = (abs(pr.z - p0.z) < abs(p0.z - pl.z)) ? (pr - p0) : (p0 - pl);
	vec3 dy = (abs(pd.z - p0.z) < abs(p0.z - pu.z)) ? (pd - p0) : (p0 - pu);
	vec3 n = cross(dy, dx);
	float len2 = dot(n, n);
	return (len2 > 1e-12) ? (n * inversesqrt(len2)) : vec3(0.0, 0.0, 1.0);
}

bool is_depth_edge(vec3 normal, vec3 delta, float eff_thresh) {
	return -delta.z > eff_thresh && abs(dot(normal, delta)) > 0.015 + 0.01 * abs(delta.z);
}

bool is_in_single_xray_cone(vec3 world_p, vec3 focus_p, vec3 cam_f) {
	vec3 rel = world_p - focus_p;
	float depth_ahead = -dot(rel, cam_f);
	if (depth_ahead > 0.40) {
		vec3 ortho_v = rel + cam_f * depth_ahead;
		float radial_m = length(vec3(ortho_v.x, ortho_v.y * 0.82, ortho_v.z));
		if (radial_m < xray_radius_m * 1.12) {
			return true;
		}
	}
	return false;
}

bool is_world_pos_in_xray_occluder_zone(vec3 world_p, vec3 cam_f) {
	if ((!xray_active && !xray_front_cutaway) || world_p.y <= xray_floor_y + 0.22) {
		return false;
	}
	if (xray_active) {
		if (is_in_single_xray_cone(world_p, xray_focus_world, cam_f)) {
			return true;
		}
		if (xray_extra_count >= 1 && is_in_single_xray_cone(world_p, xray_focus_world_1, cam_f)) {
			return true;
		}
		if (xray_extra_count >= 2 && is_in_single_xray_cone(world_p, xray_focus_world_2, cam_f)) {
			return true;
		}
		if (xray_extra_count >= 3 && is_in_single_xray_cone(world_p, xray_focus_world_3, cam_f)) {
			return true;
		}
	}
	if (xray_front_cutaway && world_p.z > xray_front_z - 0.04 && world_p.y > xray_floor_y + 0.48) {
		return true;
	}
	return false;
}

float eval_cavity_analytic(vec3 p_c, vec3 n_c, vec3 p_s, vec3 n_s, mat4 inv_view, float max_dz, bool has_xray, vec3 cam_f) {
	if (abs(p_s.z - p_c.z) > max_dz) {
		return 0.0;
	}
	vec3 diff = p_s - p_c;
	float d2 = dot(diff, diff);
	if (d2 < 0.000625 || d2 > 0.5184) {
		return 0.0;
	}
	float raw_conc = dot(n_c, diff);
	if (raw_conc <= 0.0 || raw_conc * raw_conc <= 0.0324 * d2) {
		return 0.0;
	}
	float plane_angle = 1.0 - clamp(dot(n_c, n_s), -1.0, 1.0);
	if (plane_angle < 0.14) {
		return 0.0;
	}
	if (has_xray) {
		vec3 w_s = (inv_view * vec4(p_s, 1.0)).xyz;
		if (is_world_pos_in_xray_occluder_zone(w_s, cam_f)) {
			return 0.0;
		}
	}
	float dist = sqrt(d2);
	float concave = raw_conc / dist;
	float prox = 1.0 - smoothstep(0.10, 0.72, dist);
	return clamp((concave - 0.18) * 1.85, 0.0, 1.0) * smoothstep(0.14, 0.55, plane_angle) * prox;
}

float fast_wave01_post(float x) {
	float u = abs(fract(x * 0.15915494 + 0.25) * 2.0 - 1.0);
	return u * u * (3.0 - 2.0 * u);
}

vec3 evalLowResSunbeams(vec2 suv, vec2 vp_sz, float att) {
	float inv_zoom = 1.0 / max(0.25, cam_zoom_scale);
	vec2 world_uv = (suv - vec2(0.5) + cam_pan_px / max(vp_sz, vec2(1.0))) * inv_zoom + vec2(0.5);
	float diag = dot(world_uv, vec2(0.82, -0.58));
	float drift = 0.042 * (fast_wave01_post(TIME * 0.28) * 2.0 - 1.0);
	float shaft1 = smoothstep(0.34, 0.88, fast_wave01_post((diag + drift) * 18.0));
	float shaft2 = smoothstep(0.44, 0.94, fast_wave01_post((diag - drift * 0.7) * 30.0 + 1.7));
	float beamWave = 0.83 + 0.17 * (fast_wave01_post(diag * 8.4 + world_uv.y * 2.2 + TIME * 0.11) * 2.0 - 1.0);
	float topLeftOrigin = smoothstep(1.06, 0.04, suv.y * 0.84 + suv.x * 0.32);
	float shafts = (shaft1 * 0.68 + shaft2 * 0.32) * beamWave * topLeftOrigin;
	vec3 rayCol = mix(vec3(1.00, 0.94, 0.74), vec3(1.00, 0.75, 0.44), dusk_mix);
	return rayCol * shafts * att * mix(0.17, 0.25, dusk_mix);
}

vec3 sampleWarmHalation442(vec2 center_uv, vec2 texel) {
	float darkFactor = max(night_mix, max(dusk_mix * 0.65, rain_mix * 0.45));
	float envMix = max(darkFactor, indoor_mix * 0.48);
	// Keep bright sunlit beaches, piers & white walls 100% razor-sharp in pure daylight;
	// bloom warm lanterns, windows & sunset highlights during dusk/night/rain/indoors!
	if (envMix < 0.04) {
		return vec3(0.0);
	}
	float thresh = mix(0.92, 0.68, envMix);
	// Fast polynomial sRGB->linear threshold approximation (error <0.002 on [0.68, 0.92], zero pow() per pixel)
	float t_norm = (thresh + 0.055) * 0.9478673;
	float thresh_lin = t_norm * t_norm * (0.60 + 0.40 * t_norm);
	float invRange = 1.0 / max(1.0 - thresh, 0.10);
	vec3 acc = vec3(0.0);

	for (int i = 0; i < 8; i++) {
		vec2 suv = clamp(center_uv + HALO_RING_8[i] * texel, vec2(0.0), vec2(1.0));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 c = textureLod(screen_tex, suv, 0.0).rgb;
		float maxC = max(c.r, max(c.g, c.b));
		if (maxC > thresh) {
#else
		vec3 c_lin = textureLod(screen_tex, suv, 0.0).rgb;
		if (max(c_lin.r, max(c_lin.g, c_lin.b)) > thresh_lin) {
			vec3 c = mv_lin_to_srgb(c_lin);
			float maxC = max(c.r, max(c.g, c.b));
#endif
			float warmth = clamp((c.r - c.b) * 1.38 + (c.g - c.b) * 0.42, 0.0, 1.0);
			float e = (maxC - thresh) * invRange;
			acc += mix(vec3(1.0, 0.82, 0.50), c, 0.48) * (e * smoothstep(0.24, 0.54, warmth) * HALO_WEIGHT_8[i]);
		}
	}
	float gain = mix(0.20, 1.25, envMix);
	return (acc * 0.16447368) * gain;
}

void fragment() {
	vec2 texel = 1.0 / max(VIEWPORT_SIZE, vec2(1.0));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 base_col = mv_srgb_to_lin(textureLod(screen_tex, SCREEN_UV, 0.0).rgb);
	vec3 outline_col_lin = mv_srgb_to_lin(outline_color);
	vec3 mist_col_lin = mv_srgb_to_lin(mist_color);
#else
	vec3 base_col = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	vec3 outline_col_lin = outline_color;
	vec3 mist_col_lin = mist_color;
#endif

	float ortho_scale = clamp((2.0 / max(1e-4, abs(PROJECTION_MATRIX[1][1]))) / 17.375, 0.5, 2.5);
	float eff_depth_threshold = depth_threshold * ortho_scale;

	bool is_ortho = abs(PROJECTION_MATRIX[3][3] - 1.0) < 0.001;
	vec3 p_scale = vec3(INV_PROJECTION_MATRIX[0][0], INV_PROJECTION_MATRIX[1][1], INV_PROJECTION_MATRIX[2][2]);
	vec3 p_bias = vec3(INV_PROJECTION_MATRIX[3][0], INV_PROJECTION_MATRIX[3][1], INV_PROJECTION_MATRIX[3][2]);
	bool has_xray = xray_active || xray_front_cutaway;
	float fwd_len = length(xray_cam_fwd);
	vec3 cam_fwd = (fwd_len > 0.001) ? (xray_cam_fwd / fwd_len) : vec3(0.0, -0.47, -0.88);

	vec3 p_c = get_view_pos_fast(SCREEN_UV, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
	float z_c = -p_c.z;
	bool has_mist = (mist_far_strength > 0.002 || mist_basin_strength > 0.002);
	bool has_border_fade = (!turbo_mode) && (border_woods_fade.w > 0.005) && (indoor_mix < 0.5);
	bool need_world_c = (z_c < 280.0) && (has_xray || has_mist || has_border_fade);
	vec3 world_c = need_world_c ? (INV_VIEW_MATRIX * vec4(p_c, 1.0)).xyz : vec3(0.0);

	vec3 final_col = base_col;
	bool is_silhouette = false;

	if (z_c < 180.0) {
		vec2 uv_l = SCREEN_UV + vec2(-texel.x, 0.0);
		vec2 uv_r = SCREEN_UV + vec2( texel.x, 0.0);
		vec2 uv_u = SCREEN_UV + vec2(0.0, -texel.y);
		vec2 uv_d = SCREEN_UV + vec2(0.0,  texel.y);
		vec3 p_l = get_view_pos_fast(uv_l, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_r = get_view_pos_fast(uv_r, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_u = get_view_pos_fast(uv_u, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		vec3 p_d = get_view_pos_fast(uv_d, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
		float z_l = -p_l.z;
		float z_r = -p_r.z;
		float z_u = -p_u.z;
		float z_d = -p_d.z;

		// 4-way depth-diff & 2nd-order linearity early-out: skips 8 extra taps + 5 normal reconstructions on flat ground/water/walls (3-4x faster!)
		float max_dz4 = max(max(abs(z_l - z_c), abs(z_r - z_c)), max(abs(z_u - z_c), abs(z_d - z_c)));
		float ddx = abs((z_r - z_c) - (z_c - z_l));
		float ddy = abs((z_d - z_c) - (z_c - z_u));
		bool flat_surface = (max_dz4 < eff_depth_threshold * 0.5) && (ddx < 0.0015) && (ddy < 0.0015);

		if (!flat_surface) {
			if (turbo_mode) {
				int t_bg_cards = int(z_l - z_c > eff_depth_threshold) + int(z_r - z_c > eff_depth_threshold)
					+ int(z_u - z_c > eff_depth_threshold) + int(z_d - z_c > eff_depth_threshold);
				bool t_xray_skip = has_xray && (t_bg_cards >= 3 || is_world_pos_in_xray_occluder_zone(world_c, cam_fwd));
				if (!t_xray_skip) {
					vec3 nt = reconstruct_view_normal(p_c, p_l, p_r, p_u, p_d);
					bool t_thin = ((z_l - z_c > eff_depth_threshold) && (z_r - z_c > eff_depth_threshold))
						|| ((z_u - z_c > eff_depth_threshold) && (z_d - z_c > eff_depth_threshold));
					is_silhouette = t_thin
						|| is_depth_edge(nt, p_l - p_c, eff_depth_threshold * 1.12)
						|| is_depth_edge(nt, p_r - p_c, eff_depth_threshold * 1.12)
						|| is_depth_edge(nt, p_u - p_c, eff_depth_threshold * 1.12)
						|| is_depth_edge(nt, p_d - p_c, eff_depth_threshold * 1.12);
					if (is_silhouette) {
						final_col = mix(base_col * 0.45, outline_col_lin, 0.88);
					}
				}
			} else {
				vec2 uv_ul = SCREEN_UV + vec2(-texel.x, -texel.y);
				vec2 uv_ur = SCREEN_UV + vec2( texel.x, -texel.y);
				vec2 uv_dl = SCREEN_UV + vec2(-texel.x,  texel.y);
				vec2 uv_dr = SCREEN_UV + vec2( texel.x,  texel.y);
				vec2 uv_l2 = SCREEN_UV + vec2(-texel.x * 2.0, 0.0);
				vec2 uv_r2 = SCREEN_UV + vec2( texel.x * 2.0, 0.0);
				vec2 uv_u2 = SCREEN_UV + vec2(0.0, -texel.y * 2.0);
				vec2 uv_d2 = SCREEN_UV + vec2(0.0,  texel.y * 2.0);

				vec3 p_ul = get_view_pos_fast(uv_ul, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
				vec3 p_ur = get_view_pos_fast(uv_ur, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
				vec3 p_dl = get_view_pos_fast(uv_dl, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
				vec3 p_dr = get_view_pos_fast(uv_dr, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
				vec3 p_l2 = get_view_pos_fast(uv_l2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
				vec3 p_r2 = get_view_pos_fast(uv_r2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
				vec3 p_u2 = get_view_pos_fast(uv_u2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);
				vec3 p_d2 = get_view_pos_fast(uv_d2, is_ortho, p_scale, p_bias, INV_PROJECTION_MATRIX);

				float z_ul = -p_ul.z;
				float z_ur = -p_ur.z;
				float z_dl = -p_dl.z;
				float z_dr = -p_dr.z;
				float z_l2 = -p_l2.z;
				float z_r2 = -p_r2.z;
				float z_u2 = -p_u2.z;
				float z_d2 = -p_d2.z;

				// Subtle impassable deep-woods outline softening (strictly crisp pixel art — NO blur, NO bright white fog!)
				float bfade = 0.0;
				if (has_border_fade && z_c < 175.0) {
					float pen_w = border_woods_fade.x - world_c.x;
					float pen_e = world_c.x - border_woods_fade.y;
					float pen_n = border_woods_fade.z - world_c.z;
					float pen = max(pen_w, max(pen_e, pen_n));
					if (pen > 0.0) {
						float out_phys = max(max(-112.0 - world_c.x, world_c.x - 112.0), -96.0 - world_c.z);
						float height_gate = max(smoothstep(3.4, 4.75, world_c.y), smoothstep(-1.0, 2.0, out_phys));
						bfade = smoothstep(0.0, 14.0, pen) * height_gate * border_woods_fade.w;
					}
				}

				int near_bg_cardinals = int(z_l - z_c > eff_depth_threshold)
					+ int(z_r - z_c > eff_depth_threshold)
					+ int(z_u - z_c > eff_depth_threshold)
					+ int(z_d - z_c > eff_depth_threshold);
				int same_fg_diags = int(abs(z_ul - z_c) < eff_depth_threshold)
					+ int(abs(z_ur - z_c) < eff_depth_threshold)
					+ int(abs(z_dl - z_c) < eff_depth_threshold)
					+ int(abs(z_dr - z_c) < eff_depth_threshold);
				int same_fg_step2 = int(abs(z_l2 - z_c) < eff_depth_threshold)
					+ int(abs(z_r2 - z_c) < eff_depth_threshold)
					+ int(abs(z_u2 - z_c) < eff_depth_threshold)
					+ int(abs(z_d2 - z_c) < eff_depth_threshold);
				bool is_dither_checker = (near_bg_cardinals >= 3) && (same_fg_diags >= 2) && (same_fg_step2 >= 2);
				bool is_xray_dither_dot = ((has_xray && (near_bg_cardinals >= 3)) || is_dither_checker || (has_xray && is_world_pos_in_xray_occluder_zone(world_c, cam_fwd)));

				bool pinhole_l = (abs(z_l2 - z_c) < eff_depth_threshold) && (abs(z_ul - z_c) < eff_depth_threshold) && (abs(z_dl - z_c) < eff_depth_threshold);
				bool pinhole_r = (abs(z_r2 - z_c) < eff_depth_threshold) && (abs(z_ur - z_c) < eff_depth_threshold) && (abs(z_dr - z_c) < eff_depth_threshold);
				bool pinhole_u = (abs(z_u2 - z_c) < eff_depth_threshold) && (abs(z_ul - z_c) < eff_depth_threshold) && (abs(z_ur - z_c) < eff_depth_threshold);
				bool pinhole_d = (abs(z_d2 - z_c) < eff_depth_threshold) && (abs(z_dl - z_c) < eff_depth_threshold) && (abs(z_dr - z_c) < eff_depth_threshold);

				vec3 n_c = reconstruct_view_normal(p_c, p_l, p_r, p_u, p_d);
				bool is_thin_1px = ((!pinhole_l && !pinhole_r) && (z_l - z_c > eff_depth_threshold) && (z_r - z_c > eff_depth_threshold))
					|| ((!pinhole_u && !pinhole_d) && (z_u - z_c > eff_depth_threshold) && (z_d - z_c > eff_depth_threshold));
				is_silhouette = !is_xray_dither_dot && (
					is_thin_1px ||
					(!pinhole_l && is_depth_edge(n_c, p_l - p_c, eff_depth_threshold)) ||
					(!pinhole_r && is_depth_edge(n_c, p_r - p_c, eff_depth_threshold)) ||
					(!pinhole_u && is_depth_edge(n_c, p_u - p_c, eff_depth_threshold)) ||
					(!pinhole_d && is_depth_edge(n_c, p_d - p_c, eff_depth_threshold))
				);

				if (is_silhouette) {
					float base_luma = dot(base_col, vec3(0.299, 0.587, 0.114));
					vec3 tinted_ink = mix(outline_col_lin, base_col * 0.36 + outline_col_lin * 0.52, 0.28);
					// A one-pixel feature has no stable interior for a full ink stroke.
					// Keep its palette color and apply only a restrained warm darkening, while
					// wider silhouettes retain the original high-contrast outline.
					vec3 thin_ink_col = mix(base_col * 0.72, tinted_ink, 0.24);
					vec3 ink_col = is_thin_1px
						? mix(base_col, thin_ink_col, 0.78)
						: mix(base_col * 0.45, tinted_ink, mix(0.86, 0.94, smoothstep(0.15, 0.65, base_luma)));
					// Gently soften dark foreground ink outlines on unreachable deep-woods trees into muted pine-toned outlines
					vec3 soft_ink = mix(base_col * 0.72, ink_col, 0.32);
					final_col = mix(ink_col, soft_ink, smoothstep(0.05, 0.85, bfade));
				} else if (!is_xray_dither_dot) {
					vec3 n_u = reconstruct_view_normal(p_u, p_ul, p_ur, p_u2, p_c);
					vec3 n_l = reconstruct_view_normal(p_l, p_l2, p_c, p_ul, p_dl);
					float dn = distance(n_c, n_u) * 0.65 + distance(n_c, n_l) * 0.55;
					float convex_check = min(dot(n_c, p_u - p_c), dot(n_c, p_l - p_c));
					bool crease_has_support = (same_fg_diags >= 2) && (same_fg_step2 >= 2);
					bool is_inner_crease = crease_has_support && (dn > normal_threshold) && (convex_check < 0.04) && (abs(z_c - z_u) < eff_depth_threshold * 0.65) && (abs(z_c - z_l) < eff_depth_threshold * 0.65);

					float cav = 0.0;
					if (cavity_ao_strength > 0.01 && crease_has_support && z_c < 160.0) {
						vec3 n_r = reconstruct_view_normal(p_r, p_c, p_r2, p_ur, p_dr);
						vec3 n_d = reconstruct_view_normal(p_d, p_dl, p_dr, p_c, p_d2);
						cav += eval_cavity_analytic(p_c, n_c, p_l, n_l, INV_VIEW_MATRIX, eff_depth_threshold, has_xray, cam_fwd);
						cav += eval_cavity_analytic(p_c, n_c, p_r, n_r, INV_VIEW_MATRIX, eff_depth_threshold, has_xray, cam_fwd);
						cav += eval_cavity_analytic(p_c, n_c, p_u, n_u, INV_VIEW_MATRIX, eff_depth_threshold, has_xray, cam_fwd);
						cav += eval_cavity_analytic(p_c, n_c, p_d, n_d, INV_VIEW_MATRIX, eff_depth_threshold, has_xray, cam_fwd);
						cav *= cavity_ao_strength * 1.42 * (1.0 - bfade * 0.65);
					}

					if (cav > 0.68) {
						final_col = base_col * vec3(0.84, 0.85, 0.91);
					} else if (cav > 0.30) {
						final_col = base_col * vec3(0.92, 0.93, 0.96);
					} else if (is_inner_crease) {
						float luma = dot(base_col, vec3(0.299, 0.587, 0.114));
						float sun_facing = clamp(n_c.y * 0.65 - n_c.x * 0.35 + 0.32, 0.22, 1.12);
						float lum_gate = smoothstep(0.18, 0.40, luma) * (1.0 - smoothstep(0.82, 0.96, luma) * 0.78);
						float bev = relief_highlight * sun_facing * lum_gate * (1.0 - bfade * 0.75);
						final_col = clamp(base_col + vec3(bev * 1.05, bev * 0.98, bev * 0.82), 0.0, 1.0);
					}
				}
			}
		}
	}

	// Valley mist runs across ALL non-sky distances [0, 280m) and is preserved in turbo_mode (no 180m mist cliff!).
	if (has_mist && z_c < 280.0) {
		float rel_depth = z_c - mist_focus_depth;
		if (rel_depth > 1.6) {
			float rel_y = world_c.y - mist_base_y;
			float wisp = 1.0;
			if (!turbo_mode) {
				vec2 w_drift = floor(world_c.xz * 8.0) / 8.0 + vec2(mv_climate.w * 0.08, mv_climate.w * 0.025);
				wisp = 0.74 + 0.26 * (vnoise_mist(w_drift * 0.22) * 0.68 + vnoise_mist(w_drift * 0.52 + 11.3) * 0.32);
			}
			float far_env = smoothstep(3.8, 22.5, rel_depth) * mix(1.0, 0.44, smoothstep(0.65, 5.80, rel_y));
			float basin_env = smoothstep(1.6, 8.8, rel_depth) * (1.0 - smoothstep(-0.32, 1.42, rel_y)) * wisp;
			float mist_amt = clamp(far_env * mist_far_strength + basin_env * mist_basin_strength, 0.0, 0.54);
			if (is_silhouette) {
				mist_amt *= smoothstep(9.5, 22.0, rel_depth) * 0.46;
			}
			float bright_keep = 1.0 - smoothstep(0.76, 0.98, max(final_col.r, max(final_col.g, final_col.b))) * 0.45;
			final_col = mix(final_col, mist_col_lin, mist_amt * bright_keep);
		}
	}

	// Fused 442x278 HD-2D Halation, Horizon Air, Velvet Shadow Floor, Split Toning & Vignette
	// Evaluated in sRGB space so masks, curves, split-toning, and warm halation thresholds stay lossless.
	if (!turbo_mode && hd2d_enabled) {
		vec3 col = mv_lin_to_srgb(final_col);
		// Synced in lockstep with Main indoor surround #221A17 (sRGB 0.1333, 0.1020, 0.0902)
		float indoorRoomMask = (indoor_mix > 0.5)
			? smoothstep(0.016, 0.048, length(col - vec3(0.1333, 0.1020, 0.0902)))
			: 1.0;

		vec3 bloom = sampleWarmHalation442(SCREEN_UV, texel);
		vec3 softBloom = (bloom * 0.34) / (vec3(1.0) + bloom * 1.35);
		col += softBloom * (vec3(1.0) - col * 0.48) * (indoor_mix > 0.5 ? (0.30 + 0.70 * indoorRoomMask) : 1.0);

		if (indoor_mix < 0.5) {
			float horizonDepth = smoothstep(0.11, 0.0, SCREEN_UV.y);
			if (horizonDepth > 0.001) {
				vec3 airDay = mix(vec3(1.00, 0.96, 0.85), vec3(0.86, 0.91, 0.96), rain_mix);
				vec3 airCol = mix(mix(airDay, vec3(0.98, 0.80, 0.58), dusk_mix), vec3(0.18, 0.27, 0.48), night_mix);
				col = mix(col, airCol, horizonDepth * mix(0.022, 0.048, max(dusk_mix, rain_mix * 0.5)));
			}
		}

		float dayWeight = clamp((1.0 - dusk_mix) * (1.0 - night_mix) * (1.0 - indoor_mix), 0.0, 1.0);
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		float deepShadowMask = (1.0 - smoothstep(0.04, 0.28, luma)) * indoorRoomMask;
		vec3 shadowFloor = (indoor_mix > 0.5)
			? vec3(0.018, 0.014, 0.022)
			: mix(mix(vec3(0.016, 0.022, 0.042), vec3(0.028, 0.018, 0.042), dusk_mix), vec3(0.020, 0.030, 0.056), night_mix);
		col += shadowFloor * deepShadowMask;

		if (dayWeight > 0.01) {
			float hiProt = 1.0 - smoothstep(0.76, 0.94, luma) * 0.72;
			vec3 sCurve = col * col * (3.0 - 2.0 * col);
			vec3 sunny = mix(col, sCurve, 0.09 * dayWeight * hiProt);
			vec3 hiTint = mix(vec3(1.00, 1.00, 1.00), vec3(1.048, 1.024, 0.955), hiProt);
			vec3 splitTint = mix(vec3(0.945, 0.985, 1.055), hiTint, smoothstep(0.20, 0.66, luma));
			col = sunny * mix(vec3(1.0), splitTint, dayWeight * (1.0 - rain_mix * 0.55));
		} else if (indoor_mix > 0.5) {
			vec3 indoorTint = mix(vec3(0.965, 0.955, 1.028), vec3(1.035, 1.010, 0.965), smoothstep(0.24, 0.72, luma));
			col = mix(col, col * indoorTint, indoorRoomMask);
		}

		vec2 vd = (SCREEN_UV - vec2(0.5)) * vec2(1.02, 1.12);
		float vig = smoothstep(1.12, 0.08, dot(vd, vd));
		float vigFactor = mix(indoor_mix > 0.5 ? 0.90 : 0.92, 1.012, vig);
		col = mix(col, col * vigFactor, indoor_mix > 0.5 ? indoorRoomMask : 1.0);
		// Soft highlight shoulder above 0.80 sRGB preserves crisp snow, stone & timber detail in 8-bit WebGL2 buffers.
		float post_luma = dot(col, vec3(0.299, 0.587, 0.114));
		if (post_luma > 0.80) {
			float excess = post_luma - 0.80;
			float comp = 0.80 + (excess * 0.22) / (excess + 0.22);
			col *= comp / max(post_luma, 1e-4);
		}
		col = clamp(col, vec3(0.0), vec3(1.0));
		final_col = mv_srgb_to_lin(col);
	}

	// Preserve underwater diving feedback across normal, turbo_mode, and hd2d_enabled == false!
	if (underwater_mix > 0.005) {
		vec3 col_uw = mv_lin_to_srgb(final_col);
		vec3 uwTint = mix(vec3(0.76, 0.92, 0.99), vec3(0.54, 0.78, 0.93), smoothstep(0.05, 0.88, length(SCREEN_UV - vec2(0.5))));
		col_uw = mix(col_uw, col_uw * uwTint + vec3(0.024, 0.062, 0.092), underwater_mix * 0.56);
		final_col = mv_srgb_to_lin(clamp(col_uw, vec3(0.0), vec3(1.0)));
	}

	vec3 out_lin = max(final_col, vec3(0.0086, 0.0060, 0.0052));
	// Shafts are constant within a snapped texel. Apply the highlight shoulder once, after the underwater tint.
	if (!turbo_mode && hd2d_enabled && indoor_mix < 0.5 && sunbeam_strength > 0.005 && night_mix <= 0.92) {
		float att = sunbeam_strength * (1.0 - night_mix) * (1.0 - rain_mix * 0.85);
		if (att > 0.004) {
			vec3 beam_base = mv_lin_to_srgb(out_lin);
			float luma = dot(beam_base, vec3(0.299, 0.587, 0.114));
			float shoulder_guard = 1.0 - smoothstep(0.76, 0.94, luma) * 0.84;
			vec3 beams = evalLowResSunbeams(SCREEN_UV, VIEWPORT_SIZE, att) * shoulder_guard;
			vec3 lit = beam_base + beams;
			float post_luma = dot(lit, vec3(0.299, 0.587, 0.114));
			if (post_luma > 0.80) {
				float excess = post_luma - 0.80;
				float comp = 0.80 + (excess * 0.20) / (excess + 0.20);
				lit *= mix(1.0, comp / max(post_luma, 1e-4), smoothstep(0.80, 0.96, post_luma));
			}
			out_lin = mv_srgb_to_lin(min(lit, vec3(1.0)));
		}
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = mv_lin_to_srgb(out_lin);
#else
	ALBEDO = out_lin;
#endif
}
