shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_back, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 · 39x5 调色板零噪斑查表 + 全墙位动态窗户天光漫射 GI / 真实 4 格窗影 + 4x4 Bayer 有序透明 + 多居民 X-Ray 镂空透视

uniform sampler2D palette_tex : source_color, filter_nearest, repeat_disable;
uniform float emissive_strength : hint_range(0.0, 4.0) = 0.0;
uniform bool wind_sway = false;
uniform float wind_speed = 1.5;
uniform float wind_amp = 0.032;
uniform float time_of_day_shade_bias : hint_range(-1.0, 2.0) = 0.0;
uniform float shadow_floor : hint_range(0.20, 0.85) = 0.35;
uniform vec3 night_tint : source_color = vec3(1.0, 1.0, 1.0);
// Material-level deep-woods border atmospheric recession (strictly zero instance uniforms for WebGL2 parity)
uniform float border_recede = 0.0;
// Material-level lower-trunk ground-albedo bounce & tier-independent root crevice anchor (alpha=0 on non-trees -> zero side effects)
uniform vec4 ground_bounce = vec4(0.0, 0.0, 0.0, 0.0);

uniform vec4 remap_src = vec4(-1.0, -1.0, -1.0, -1.0);
uniform vec4 remap_dst = vec4(-1.0, -1.0, -1.0, -1.0);
uniform vec3 ghost_tint : source_color = vec3(0.72, 0.96, 0.82);
uniform float ghost_mix : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_dither : hint_range(0.0, 1.0) = 1.0;
// Optional per-rig pixel lock. Shared world materials leave this disabled.
// Critter rigs enable it on local material copies so their articulated parts
// share one screen-pixel translation instead of crawling independently.
uniform bool snap_to_pixel_grid = false;
uniform vec3 rig_world_origin = vec3(0.0);
// Procedural critters use a stable palette step. World surfaces keep the
// subtle Bayer lighting variation at the default strength of 1.0.
uniform float pixel_dither_strength : hint_range(0.0, 1.0) = 1.0;

// 室内无灯态空间光影层次场: 全墙位 4 格窗棂直射阳斑 + 窗户天光漫射 GI + 顶梁/深墙角故事书渐变暗角
uniform bool indoor_gi_active = false;
uniform vec3 indoor_room_extent = vec3(9.3, 5.85, 5.7); // x: hx, y: wall_h, z: hz
uniform float indoor_door_x = 0.0;
uniform vec3 indoor_sun_ray = vec3(-0.38, 0.68, -0.62);
uniform float indoor_sun_vis = -1.0; // >= 0.0 uses explicit outdoor solar visibility; < 0.0 falls back safely
uniform int indoor_win_count = 0;
uniform vec4 indoor_win_pos_rot[16];
uniform vec4 indoor_win_size[16];

// 近景高柜/隔断墙/屏风/树冠/前墙 4 阶渐进 2x2 Bayer 硬像素棋盘格镂空透视 (支持最多 4 名同室居民同时聚焦)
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

varying flat int v_ramp_row;
varying flat int v_paper;
varying float v_paper_tint;

// Pixel repeats are anchored to the room, independent of camera yaw and window placement.
float wallpaper_tint(int motif, vec2 wall) {
	vec2 px = floor(wall * vec2(16.0, 14.0));
	if (motif == 1) {
		float x = mod(px.x, 10.0);
		return x < 1.0 ? 0.63 : (x < 4.0 ? 0.86 : 1.0);
	}
	if (motif >= 3) px.x += 7.0 * mod(floor(px.y / 14.0), 2.0);
	vec2 p = mod(px, 14.0) - 7.0;
	vec2 a = abs(p);
	if (motif == 2) {
		float d = a.x + a.y;
		return d == 7.0 ? 0.69 : (d < 2.0 ? 0.54 : 1.0);
	}
	if (motif == 3) {
		bool stem = p.x == 0.0 && p.y >= -4.0 && p.y <= 3.0;
		float row = p.y + (p.x > 0.0 ? 2.0 : 0.0);
		bool leaf = a.x >= 1.0 && a.x <= 3.0 && row >= 1.0 && row <= 3.0 && abs(row - a.x) <= 1.0;
		bool bud = a.x + abs(p.y - 4.0) <= 1.0;
		return stem || bud ? 0.60 : (leaf ? 0.69 : 1.0);
	}
	bool petal = (a.x <= 1.0 && a.y == 2.0) || (a.y <= 1.0 && a.x == 2.0);
	return a.x + a.y < 1.0 ? 0.48 : (petal ? 0.71 : 1.0);
}
varying float v_local_y;
varying float v_world_y;
varying flat float v_tier_y;
varying vec3 v_world_pos;

float bayer2x2_norm(ivec2 sp) {
	int idx = (sp.x & 1) + ((sp.y & 1) << 1);
	if (idx == 0) return -0.375;
	if (idx == 3) return -0.125;
	if (idx == 1) return  0.125;
	return 0.375;
}

int eval_xray_focus_rank(vec3 world_p, vec3 focus_p, vec3 cam_f) {
	vec3 rel = world_p - focus_p;
	float depth_ahead = -dot(rel, cam_f);
	if (depth_ahead <= 0.44) {
		return 0;
	}
	vec3 ortho_v = rel + cam_f * depth_ahead;
	float radial_m = length(vec3(ortho_v.x, ortho_v.y * 0.82, ortho_v.z));
	if (radial_m < xray_radius_m * 0.46 && depth_ahead > 0.58) {
		return 4;
	} else if (radial_m < xray_radius_m * 0.72 && depth_ahead > 0.52) {
		return 3;
	} else if (radial_m < xray_radius_m * 0.94) {
		return 2;
	} else if (radial_m < xray_radius_m * 1.06) {
		return 1;
	}
	return 0;
}

vec2 evalIndoorFurnitureDaylight(vec3 world_p, bool need_direct_sun) {
	vec3 s_up = normalize(vec3(indoor_sun_ray.x, max(indoor_sun_ray.y, 0.26), indoor_sun_ray.z));
	vec2 sun_into_room_xz = normalize(vec2(-s_up.x, max(abs(s_up.z), 0.001)));
	float throw_scale = clamp(1.08 / max(s_up.y, 0.34), 0.88, 1.95);
	float hd_scale = clamp(throw_scale * 0.74, 0.88, 1.48);
	float direct_sun = 0.0;
	float sky_gi = 0.0;

	int win_n = min(indoor_win_count, 16);
	for (int i = 0; i < 16; i++) {
		if (i >= win_n) {
			break;
		}
		vec3 wp = indoor_win_pos_rot[i].xyz;
		float wyaw = indoor_win_pos_rot[i].w;
		vec2 wn_xz = vec2(mv_fast_sin(wyaw), mv_fast_cos(wyaw));
		vec2 wt_xz = vec2(wn_xz.y, -wn_xz.x);
		vec4 wsz = indoor_win_size[i];

		vec2 to_xz = world_p.xz - wp.xz;
		float forward_d = max(0.0, dot(to_xz, wn_xz));
		float lateral_d = abs(dot(to_xz, wt_xz));
		float gi_ellip = length(vec2(lateral_d / max(wsz.x * 2.55, 1.3), forward_d / 6.4));
		sky_gi = max(sky_gi, (1.0 - smoothstep(0.10, 1.22, gi_ellip)) * wsz.w);

		// 全墙位向量化 3D 窗框光线投射: 仅朝向太阳来光一侧的窗户向室内家具与隔断投射 4 格十字窗框光斑
		if (need_direct_sun && wsz.y > 0.08 && s_up.y > 0.16 && world_p.y < wp.y + wsz.y + 0.35) {
			float win_facing = smoothstep(0.0, 0.22, dot(sun_into_room_xz, wn_xz));
			if (win_facing > 0.001) {
				float sun_lat = -dot(vec2(s_up.x, s_up.z), wt_xz);
				float h_factor = clamp((wp.y - world_p.y) / max(wp.y - 0.05, 0.6), 0.15, 1.25);
				vec2 raw_c = wp.xz + wn_xz * (1.92 * throw_scale * h_factor) + wt_xz * (sun_lat * 2.15 * h_factor);
				vec2 patch_c = vec2(
					clamp(raw_c.x, -indoor_room_extent.x + 0.55, indoor_room_extent.x - 0.55),
					clamp(raw_c.y, -indoor_room_extent.z + 0.25, indoor_room_extent.z - 0.45)
				);
				vec2 rel = world_p.xz - patch_c;
				float skew_v = dot(rel, wn_xz);
				float skew_u = dot(rel, wt_xz) - skew_v * (sun_lat * 0.38);
				float hw = wsz.x * 1.02;
				float hd = wsz.y * hd_scale;
				if (abs(skew_u) < hw && abs(skew_v) < hd) {
					bool blocked_by_muntin = (wsz.z > 0.5) && (abs(skew_u) < 0.12 || abs(skew_v) < 0.11);
					if (!blocked_by_muntin) {
						direct_sun = max(direct_sun, win_facing);
					}
				}
			}
		}
	}

	vec2 door_p = vec2(indoor_door_x, indoor_room_extent.z - 0.55);
	float door_gi = 1.0 - smoothstep(0.35, 4.4, length((world_p.xz - door_p) * vec2(0.72, 0.95)));
	sky_gi = max(sky_gi, door_gi * 0.58);
	return vec2(direct_sun, clamp(sky_gi, 0.0, 1.0));
}

void vertex() {
	if (!IN_SHADOW_PASS && snap_to_pixel_grid && PROJECTION_MATRIX[3][3] > 0.5 && VIEWPORT_SIZE.x > 1.0 && VIEWPORT_SIZE.y > 1.0 && VIEWPORT_SIZE.x < 1024.0) {
		vec3 cam_horiz = INV_VIEW_MATRIX[2].xyz;
		cam_horiz.y = 0.0;
		float ch_len = length(cam_horiz);
		vec3 face_ref_ws = rig_world_origin + ((ch_len > 0.001) ? (cam_horiz / ch_len) * 0.50 : vec3(0.0, 0.0, 0.50));
		vec4 orig_clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(face_ref_ws, 1.0));
		vec2 orig_px = (orig_clip.xy / max(abs(orig_clip.w), 0.0001) * 0.5 + 0.5) * VIEWPORT_SIZE;
		vec2 snap_delta_px = round(orig_px) - orig_px;
		vec3 delta_vs = vec3(
			snap_delta_px.x * 2.0 * INV_PROJECTION_MATRIX[0][0] / VIEWPORT_SIZE.x,
			snap_delta_px.y * 2.0 * INV_PROJECTION_MATRIX[1][1] / VIEWPORT_SIZE.y,
			0.0
		);
		mat3 mv3 = mat3(MODELVIEW_MATRIX);
		vec3 inv_scale2 = vec3(
			1.0 / max(dot(mv3[0], mv3[0]), 1e-6),
			1.0 / max(dot(mv3[1], mv3[1]), 1e-6),
			1.0 / max(dot(mv3[2], mv3[2]), 1e-6)
		);
		VERTEX += (transpose(mv3) * delta_vs) * inv_scale2;
	}
	v_paper = UV2.y == 8.0 ? int(UV2.x) : (UV2.y == 9.0 ? -int(UV2.x) : 0);
	int raw_row = clamp(int(floor(UV.y * 64.0)), 0, 63);
	if (remap_src.x >= 0.0 && raw_row == int(round(remap_src.x))) {
		raw_row = int(round(remap_dst.x));
	} else if (remap_src.y >= 0.0 && raw_row == int(round(remap_src.y))) {
		raw_row = int(round(remap_dst.y));
	} else if (remap_src.z >= 0.0 && raw_row == int(round(remap_src.z))) {
		raw_row = int(round(remap_dst.z));
	} else if (remap_src.w >= 0.0 && raw_row == int(round(remap_src.w))) {
		raw_row = int(round(remap_dst.w));
	}
	v_ramp_row = clamp(raw_row, 0, 63);
	v_local_y = VERTEX.y;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_y = world_pos.y;
	v_world_pos = world_pos;
	float base_y = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).y;
	if (base_y < -0.08) {
		v_tier_y = -0.18;
	} else if (base_y < 0.66) {
		v_tier_y = 0.0;
	} else if (base_y < 3.10) {
		v_tier_y = round(base_y / 1.32) * 1.32;
	} else if (abs(base_y - 3.28) < 0.24) {
		v_tier_y = 3.28;
	} else if (abs(base_y - 4.88) < 0.30 || abs(base_y - 6.20) < 0.30 || abs(base_y - 7.52) < 0.30) {
		v_tier_y = round((base_y - 4.88) / 1.32) * 1.32 + 4.88;
	} else if (abs(base_y - 8.16) < 0.30 || abs(base_y - 9.48) < 0.30) {
		v_tier_y = round((base_y - 8.16) / 1.32) * 1.32 + 8.16;
	} else {
		v_tier_y = -999.0;
	}

	if (wind_sway) {
		float clk = mv_climate.w;
		float gust_env = 0.74 + 0.26 * mv_fast_sin(clk * 0.82 - (world_pos.x * 0.14 + world_pos.z * 0.09));
		float phase = clk * wind_speed + world_pos.x * 1.45 + world_pos.z * 1.15;
		float mask = smoothstep(0.0, 0.75, VERTEX.y) + smoothstep(1.0, 4.2, VERTEX.y);
		vec3 push = vec3(1.0, -0.06, 0.39) * valley_gust(world_pos.xz) * wind_amp * 1.32;
		mat3 m3 = mat3(MODEL_MATRIX);
		float inv_s2 = 1.0 / max(dot(m3[0], m3[0]), 0.0001);
		VERTEX += (transpose(m3) * push) * (inv_s2 * mask);
		VERTEX.x += (mv_fast_sin(phase) + 0.32 * mv_fast_sin(phase * 2.1 - 0.6)) * wind_amp * gust_env * mask;
		VERTEX.z += mv_fast_cos(phase * 0.83) * wind_amp * 0.56 * gust_env * mask;
	}
}

void fragment() {
	if (alpha_dither < 0.999) {
		float bayer_val = mv_bayer4x4_unit(ivec2(FRAGCOORD.xy));
		if (bayer_val >= alpha_dither) {
			discard;
		}
	}

	v_paper_tint = 1.0;
	if (v_paper != 0) {
		vec2 wall = v_paper > 0 ? v_world_pos.xy : v_world_pos.zy;
		v_paper_tint = wallpaper_tint(abs(v_paper), wall);
	}
	int xray_rank = 0;
	if ((xray_active || xray_front_cutaway) && ghost_mix < 0.01 && v_world_pos.y > xray_floor_y + 0.24) {
		float fwd_len = length(xray_cam_fwd);
		vec3 cam_f = (fwd_len > 0.001) ? (xray_cam_fwd / fwd_len) : vec3(0.0, -0.47, -0.88);
		vec3 view_fwd = normalize(-INV_VIEW_MATRIX[2].xyz);
		if (dot(view_fwd, cam_f) > 0.995) {
			if (xray_active) {
				xray_rank = eval_xray_focus_rank(v_world_pos, xray_focus_world, cam_f);
				if (xray_extra_count >= 1) {
					xray_rank = max(xray_rank, eval_xray_focus_rank(v_world_pos, xray_focus_world_1, cam_f));
				}
				if (xray_extra_count >= 2) {
					xray_rank = max(xray_rank, eval_xray_focus_rank(v_world_pos, xray_focus_world_2, cam_f));
				}
				if (xray_extra_count >= 3) {
					xray_rank = max(xray_rank, eval_xray_focus_rank(v_world_pos, xray_focus_world_3, cam_f));
				}
			}
			if (xray_front_cutaway && v_world_pos.z > xray_front_z && v_world_pos.y > xray_floor_y + 0.52) {
				xray_rank = max(xray_rank, 2);
			}

			if (xray_rank == 4) {
				discard;
			} else if (xray_rank > 0) {
				ivec2 bxy = ivec2(FRAGCOORD.xy) & ivec2(1, 1);
				if (xray_rank == 3) {
					if (bxy.x != 0 || bxy.y != 0) {
						discard;
					}
				} else if (xray_rank == 2) {
					if (((bxy.x + bxy.y) & 1) == 1) {
						discard;
					}
				} else if (xray_rank == 1) {
					if (bxy.x == 1 && bxy.y == 1) {
						discard;
					}
				}
			}
		}
	}

	int base_col_step = (xray_rank > 0) ? 1 : 2;
	vec3 base_col = texelFetch(palette_tex, ivec2(base_col_step, v_ramp_row), 0).rgb;
	base_col = mix(base_col, ghost_tint, ghost_mix);
	ALBEDO = base_col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	if (emissive_strength > 0.01 || ghost_mix > 0.01) {
		vec3 lit_col = texelFetch(palette_tex, ivec2(0, v_ramp_row), 0).rgb;
		EMISSION = lit_col * emissive_strength + ghost_tint * (ghost_mix * 0.34);
	}
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
		float clean_att = smoothstep(0.22, 0.84, clamp(ATTENUATION, 0.0, 1.0));
		float lit_score = 0.0;

		ivec3 w_cell = ivec3(floor(v_world_pos * 16.0 + 0.001));
		ivec2 w_bayer = ivec2(w_cell.x ^ w_cell.z, w_cell.y ^ w_cell.z) & ivec2(1, 1);
		if (indoor_gi_active) {
			float sun_vis = (indoor_sun_vis >= 0.0)
				? clamp(indoor_sun_vis, 0.0, 1.0)
				: ((indoor_win_count > 0)
					? ((1.0 - smoothstep(0.32, 0.56, time_of_day_shade_bias)) * smoothstep(0.02, 0.16, indoor_sun_ray.y))
					: 0.0);
			sun_vis *= (1.0 - mv_climate.x * 0.84);
			vec2 dl = evalIndoorFurnitureDaylight(v_world_pos, sun_vis > 0.01);
			float win_sun = dl.x * clean_att;
			float sky_gi = dl.y;

			float ceil_prox = smoothstep(indoor_room_extent.y * 0.76, indoor_room_extent.y * 0.98, v_world_y);
			float corner_x = smoothstep(indoor_room_extent.x * 0.68, indoor_room_extent.x * 0.99, abs(v_world_pos.x));
			float corner_z = smoothstep(indoor_room_extent.z * 0.52, indoor_room_extent.z * 0.98, -v_world_pos.z);
			float room_vignette = clamp(ceil_prox * 0.52 + corner_x * corner_z * 0.48 + corner_x * 0.14, 0.0, 0.92);

			float bayer_gi = bayer2x2_norm(w_bayer) * 0.026;

			float base_unshadowed = 0.77 + sky_gi * 0.08 - room_vignette * 0.14 + bayer_gi;
			float shadow_f = mix(0.46 - room_vignette * 0.06, base_unshadowed, clean_att);
			float sun_lift = win_sun * 0.28 * sun_vis;
			lit_score = ndl * shadow_f + sun_lift - time_of_day_shade_bias * 0.19;
		} else {
			float mtn_sh = valley_mountain_shadow(v_world_pos);
			float eff_att = min(clean_att, 1.0 - mtn_sh);
			float shadow_f = mix(shadow_floor, 1.0, eff_att);
			float crown_bias = wind_sway ? (smoothstep(1.8, 5.0, v_local_y) * 0.045) : 0.0;
			float bayer_toon = bayer2x2_norm(w_bayer) * 0.022 * pixel_dither_strength;
			lit_score = ndl * shadow_f + crown_bias + bayer_toon - time_of_day_shade_bias * 0.21;
		}

		int step_idx = 2;
		if (lit_score > 0.82) {
			step_idx = 0;
		} else if (lit_score > 0.59) {
			step_idx = 1;
		} else if (lit_score > 0.38) {
			step_idx = 2;
		} else if (lit_score > 0.20) {
			step_idx = 3;
		} else {
			step_idx = 4;
		}

		vec3 ramp_col = texelFetch(palette_tex, ivec2(step_idx, v_ramp_row), 0).rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		ramp_col = mv_srgb_to_lin(ramp_col);
#endif
		if (ghost_mix < 0.01 && emissive_strength < 0.05 && ground_bounce.a > 0.001 && v_local_y < 0.68) {
			float loc_h = max(v_local_y, 0.0);
			float crevice = (1.0 - smoothstep(0.0, 0.20, loc_h)) * ground_bounce.a;
			float bounce = (1.0 - smoothstep(0.02, 0.64, loc_h)) * ground_bounce.a;
			vec3 gb_lin = mv_srgb_to_lin(ground_bounce.rgb);
			ramp_col *= mix(vec3(1.0), vec3(0.76, 0.79, 0.84), crevice * 0.64);
			ramp_col = mix(ramp_col, ramp_col * 0.62 + gb_lin * 0.46, bounce * 0.50);
		} else if (ghost_mix < 0.01 && emissive_strength < 0.05 && v_local_y < 0.22 && v_tier_y > -100.0) {
			// Elevation-independent 1-2px contact crevice AO across Beach (-0.18m), L1 (0.0m), L2 (1.32m), L3 (2.64m),
			// and flat-parapet rooftops (3.28m / 4.88m..9.48m) using vertex-computed MODEL_MATRIX[3].y tier floor.
			float h_tier = v_world_y - v_tier_y;
			if (h_tier >= -0.04 && h_tier < 0.20) {
				float ground_anchor = 1.0 - smoothstep(0.0, 0.20, max(h_tier, 0.0));
				ramp_col *= mix(vec3(1.0), vec3(0.82, 0.84, 0.90), ground_anchor * 0.52);
			}
		}
		if (!indoor_gi_active && emissive_strength < 0.05) {
			ramp_col *= mix(vec3(1.0), vec3(0.70, 0.80, 0.94), valley_cloud(v_world_pos.xz));
			if (border_recede > 0.005) {
				float rec = clamp(border_recede, 0.0, 1.0);
				vec3 mid_pal = texelFetch(palette_tex, ivec2(2, v_ramp_row), 0).rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
				mid_pal = mv_srgb_to_lin(mid_pal);
#endif
				ramp_col = mix(ramp_col, mid_pal * 0.86, rec * 0.42);
				float rluma = dot(ramp_col, vec3(0.299, 0.587, 0.114));
				ramp_col = mix(ramp_col, vec3(rluma), rec * 0.34);
				ramp_col = mix(ramp_col, vec3(0.16, 0.25, 0.27), rec * 0.48);
			}
		}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		ramp_col = mix(ramp_col * v_paper_tint, mv_srgb_to_lin(ghost_tint), ghost_mix);
		DIFFUSE_LIGHT += (ramp_col / max(ALBEDO, vec3(0.02))) * mv_srgb_to_lin(night_tint);
#else
		ramp_col = mix(ramp_col * v_paper_tint, ghost_tint, ghost_mix);
		DIFFUSE_LIGHT += (ramp_col / max(ALBEDO, vec3(0.02))) * night_tint;
#endif
	} else {
		float ndl = 0.30 + 0.70 * max(dot(NORMAL, LIGHT), 0.0);
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float raw_i = (a * a * (3.0 - 2.0 * a)) * ndl;
		float bayer = mv_bayer4x4_norm(ivec2(FRAGCOORD.xy)) * 0.075 * pixel_dither_strength;
		float qi = raw_i + bayer;

		float band = 0.0;
		int lit_step = 1;
		if (qi > 0.58) {
			band = 0.84;
			lit_step = 0;
		} else if (qi > 0.30) {
			band = 0.48;
			lit_step = 0;
		} else if (qi > 0.11) {
			band = 0.21;
			lit_step = 1;
		}

		if (band > 0.0) {
			vec3 warm_pal = texelFetch(palette_tex, ivec2(lit_step, v_ramp_row), 0).rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			warm_pal = mv_srgb_to_lin(warm_pal);
			// Apply soft-knee Reinhard in reflected radiance BEFORE dividing by ALBEDO so dark palette rows never shift blue/magenta!
			vec3 rad = warm_pal * v_paper_tint * LIGHT_COLOR * (band * 0.76);
			vec3 rolled = rad / (vec3(1.0) + rad * 0.88);
			vec3 base_pal = mv_srgb_to_lin(texelFetch(palette_tex, ivec2(1, v_ramp_row), 0).rgb) * v_paper_tint * mv_srgb_to_lin(night_tint);
			DIFFUSE_LIGHT += mv_compat_point_radiance(base_pal, rolled) / max(ALBEDO, vec3(0.02));
#else
			// Apply soft-knee Reinhard in reflected radiance BEFORE dividing by ALBEDO so dark palette rows never shift blue/magenta!
			vec3 rad = warm_pal * v_paper_tint * LIGHT_COLOR * (band * 0.76);
			vec3 rolled = rad / (vec3(1.0) + rad * 0.88);
			DIFFUSE_LIGHT += rolled / max(ALBEDO, vec3(0.02));
#endif
		}
	}
}
