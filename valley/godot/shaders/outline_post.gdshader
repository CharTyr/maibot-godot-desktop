shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 (r31) · 1px #422A2D 自适应手绘墨线外轮廓 + 正交缩放深度阈值 + 多居民 X-Ray 与 Bayer 抖动孔洞过滤 + 三维晨雾

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;

uniform vec3 outline_color : source_color = vec3(0.2588, 0.1647, 0.1765);
uniform float depth_threshold = 0.42;
uniform float normal_threshold = 0.56;
uniform float relief_highlight = 0.082;
uniform float cavity_ao_strength : hint_range(0.0, 1.5) = 1.0;

// r31 · Forward+ 3D 深度与世界坐标低处/远景轻雾参数 (室内严格为 0，近景角色与 1px 描边保持锐利清晰)
uniform float mist_far_strength : hint_range(0.0, 1.0) = 0.0;
uniform float mist_basin_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 mist_color : source_color = vec3(0.93, 0.94, 0.92);
uniform float mist_focus_depth = 34.0;
uniform float mist_base_y = 0.0;

// 与 toon_palette.gdshader 1:1 同步的世界空间多居民 X-Ray 遮罩参数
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

vec3 get_view_pos(vec2 uv, mat4 inv_proj) {
	float raw_d = textureLod(depth_tex, uv, 0.0).r;
	vec3 ndc = vec3(uv * 2.0 - 1.0, raw_d);
	vec4 view_p = inv_proj * vec4(ndc, 1.0);
	return view_p.xyz / max(view_p.w, 0.0001);
}

vec3 get_view_normal(vec2 uv) {
	return normalize(textureLod(normal_tex, uv, 0.0).xyz * 2.0 - 1.0);
}

// At grazing angles, a single pixel can span metres along the same wall.
// Reject tangential steps, allowing for quantisation of the view-space normal.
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

bool is_world_pos_in_xray_occluder_zone(vec3 world_p) {
	if ((!xray_active && !xray_front_cutaway) || world_p.y <= xray_floor_y + 0.22) {
		return false;
	}
	if (xray_active) {
		vec3 cam_f = normalize(xray_cam_fwd);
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

float eval_cavity_pair(vec3 p_c, vec3 n_c, vec2 suv, mat4 inv_proj, mat4 inv_view, float max_dz) {
	vec3 p_s = get_view_pos(suv, inv_proj);
	if (abs((-p_s.z) - (-p_c.z)) > max_dz) {
		return 0.0;
	}
	vec3 w_s = (inv_view * vec4(p_s, 1.0)).xyz;
	if (is_world_pos_in_xray_occluder_zone(w_s)) {
		return 0.0;
	}
	vec3 diff = p_s - p_c;
	float dist = length(diff);
	if (dist < 0.025 || dist > 0.72) {
		return 0.0;
	}
	vec3 n_s = get_view_normal(suv);
	float plane_angle = 1.0 - clamp(dot(n_c, n_s), -1.0, 1.0);
	if (plane_angle < 0.14) {
		return 0.0;
	}
	float concave = dot(n_c, diff / dist);
	if (concave <= 0.18) {
		return 0.0;
	}
	float prox = 1.0 - smoothstep(0.10, 0.72, dist);
	return clamp((concave - 0.18) * 1.85, 0.0, 1.0) * smoothstep(0.14, 0.55, plane_angle) * prox;
}

void fragment() {
	vec2 texel = 1.0 / VIEWPORT_SIZE;
	vec3 base_col = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;

	float ortho_scale = clamp((2.0 / max(1e-4, abs(PROJECTION_MATRIX[1][1]))) / 17.375, 0.5, 2.5);
	float eff_depth_threshold = depth_threshold * ortho_scale;

	vec3 p_c = get_view_pos(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec3 p_l = get_view_pos(SCREEN_UV + vec2(-texel.x, 0.0), INV_PROJECTION_MATRIX);
	vec3 p_r = get_view_pos(SCREEN_UV + vec2( texel.x, 0.0), INV_PROJECTION_MATRIX);
	vec3 p_u = get_view_pos(SCREEN_UV + vec2(0.0, -texel.y), INV_PROJECTION_MATRIX);
	vec3 p_d = get_view_pos(SCREEN_UV + vec2(0.0,  texel.y), INV_PROJECTION_MATRIX);

	vec3 p_ul = get_view_pos(SCREEN_UV + vec2(-texel.x, -texel.y), INV_PROJECTION_MATRIX);
	vec3 p_ur = get_view_pos(SCREEN_UV + vec2( texel.x, -texel.y), INV_PROJECTION_MATRIX);
	vec3 p_dl = get_view_pos(SCREEN_UV + vec2(-texel.x,  texel.y), INV_PROJECTION_MATRIX);
	vec3 p_dr = get_view_pos(SCREEN_UV + vec2( texel.x,  texel.y), INV_PROJECTION_MATRIX);

	vec3 p_l2 = get_view_pos(SCREEN_UV + vec2(-texel.x * 2.0, 0.0), INV_PROJECTION_MATRIX);
	vec3 p_r2 = get_view_pos(SCREEN_UV + vec2( texel.x * 2.0, 0.0), INV_PROJECTION_MATRIX);
	vec3 p_u2 = get_view_pos(SCREEN_UV + vec2(0.0, -texel.y * 2.0), INV_PROJECTION_MATRIX);
	vec3 p_d2 = get_view_pos(SCREEN_UV + vec2(0.0,  texel.y * 2.0), INV_PROJECTION_MATRIX);

	float z_c = -p_c.z;
	float z_l = -p_l.z;
	float z_r = -p_r.z;
	float z_u = -p_u.z;
	float z_d = -p_d.z;

	float z_ul = -p_ul.z;
	float z_ur = -p_ur.z;
	float z_dl = -p_dl.z;
	float z_dr = -p_dr.z;

	float z_l2 = -p_l2.z;
	float z_r2 = -p_r2.z;
	float z_u2 = -p_u2.z;
	float z_d2 = -p_d2.z;

	vec3 world_c = (INV_VIEW_MATRIX * vec4(p_c, 1.0)).xyz;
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
	bool is_xray_dither_dot = (((xray_active || xray_front_cutaway) && (near_bg_cardinals >= 3)) || is_dither_checker || is_world_pos_in_xray_occluder_zone(world_c));

	bool pinhole_l = (abs(z_l2 - z_c) < eff_depth_threshold) && (abs(z_ul - z_c) < eff_depth_threshold) && (abs(z_dl - z_c) < eff_depth_threshold);
	bool pinhole_r = (abs(z_r2 - z_c) < eff_depth_threshold) && (abs(z_ur - z_c) < eff_depth_threshold) && (abs(z_dr - z_c) < eff_depth_threshold);
	bool pinhole_u = (abs(z_u2 - z_c) < eff_depth_threshold) && (abs(z_ul - z_c) < eff_depth_threshold) && (abs(z_ur - z_c) < eff_depth_threshold);
	bool pinhole_d = (abs(z_d2 - z_c) < eff_depth_threshold) && (abs(z_dl - z_c) < eff_depth_threshold) && (abs(z_dr - z_c) < eff_depth_threshold);

	vec3 n_c = get_view_normal(SCREEN_UV);
	bool is_silhouette = !is_xray_dither_dot && z_c < 180.0 && (
		(!pinhole_l && is_depth_edge(n_c, p_l - p_c, eff_depth_threshold)) ||
		(!pinhole_r && is_depth_edge(n_c, p_r - p_c, eff_depth_threshold)) ||
		(!pinhole_u && is_depth_edge(n_c, p_u - p_c, eff_depth_threshold)) ||
		(!pinhole_d && is_depth_edge(n_c, p_d - p_c, eff_depth_threshold))
	);
	vec3 n_u = get_view_normal(SCREEN_UV + vec2(0.0, -texel.y));
	vec3 n_l = get_view_normal(SCREEN_UV + vec2(-texel.x, 0.0));
	float dn = distance(n_c, n_u) * 0.65 + distance(n_c, n_l) * 0.55;
	float convex_check = min(dot(n_c, p_u - p_c), dot(n_c, p_l - p_c));
	bool is_inner_crease = (!is_silhouette) && (!is_xray_dither_dot) && (dn > normal_threshold) && (convex_check < 0.04) && (abs(z_c - z_u) < eff_depth_threshold * 0.65) && (abs(z_c - z_l) < eff_depth_threshold * 0.65) && (z_c < 180.0);

	vec3 final_col = base_col;
	if (is_silhouette) {
		float base_luma = dot(base_col, vec3(0.299, 0.587, 0.114));
		vec3 tinted_ink = mix(outline_color, base_col * 0.36 + outline_color * 0.52, 0.28);
		final_col = mix(base_col * 0.45, tinted_ink, mix(0.86, 0.94, smoothstep(0.15, 0.65, base_luma)));
	} else if (!is_xray_dither_dot) {
		float cav = 0.0;
		if (cavity_ao_strength > 0.01 && z_c < 160.0) {
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2(-texel.x, 0.0), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold);
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2( texel.x, 0.0), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold);
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2(0.0, -texel.y), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold);
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2(0.0,  texel.y), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold);
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2(-texel.x, -texel.y), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold) * 0.75;
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2( texel.x, -texel.y), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold) * 0.75;
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2(-texel.x * 2.0, 0.0), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold) * 0.55;
			cav += eval_cavity_pair(p_c, n_c, SCREEN_UV + vec2(0.0,  texel.y * 2.0), INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, eff_depth_threshold) * 0.55;
			cav *= cavity_ao_strength;
		}

		if (cav > 0.58) {
			final_col = base_col * vec3(0.79, 0.80, 0.88);
		} else if (cav > 0.22) {
			final_col = base_col * vec3(0.89, 0.90, 0.95);
		} else if (is_inner_crease) {
			float luma = dot(base_col, vec3(0.299, 0.587, 0.114));
			float sun_facing = clamp(n_c.y * 0.65 - n_c.x * 0.35 + 0.32, 0.22, 1.12);
			float lum_gate = smoothstep(0.18, 0.40, luma) * (1.0 - smoothstep(0.82, 0.96, luma) * 0.78);
			float bev = relief_highlight * sun_facing * lum_gate;
			final_col = clamp(base_col + vec3(bev * 1.05, bev * 0.98, bev * 0.82), 0.0, 1.0);
		}
	}

	// r31 · Forward+ 深度 + 世界坐标重构低洼与远景薄雾 (使用 mv_climate.w 时钟确保暂停帧 100% 确定性，近景人物与描边保持锐利)
	if ((mist_far_strength > 0.002 || mist_basin_strength > 0.002) && z_c < 175.0) {
		float rel_depth = z_c - mist_focus_depth;
		float rel_y = world_c.y - mist_base_y;
		vec2 w_drift = floor(world_c.xz * 8.0) / 8.0 + vec2(mv_climate.w * 0.08, mv_climate.w * 0.025);
		float wisp = 0.74 + 0.26 * (vnoise_mist(w_drift * 0.22) * 0.68 + vnoise_mist(w_drift * 0.52 + 11.3) * 0.32);

		// 远景大气薄雾：仅在相机焦点平面后方 >3.8m 渐入，高屋顶/树梢雾气较山谷底更清透
		float far_env = smoothstep(3.8, 22.5, rel_depth) * mix(1.0, 0.44, smoothstep(0.65, 5.80, rel_y));
		// 低洼溪谷/池塘轻雾：贴近水洼与低地 (-0.35m .. 1.35m)，且避开最前景人物立足区 (rel_depth > 1.6m 渐入)
		float basin_env = smoothstep(1.6, 8.8, rel_depth) * (1.0 - smoothstep(-0.32, 1.42, rel_y)) * wisp;

		float mist_amt = clamp(far_env * mist_far_strength + basin_env * mist_basin_strength, 0.0, 0.54);
		// 保护近中景 #422A2D 1px 描边清晰度，仅对极远景轮廓轻微柔化融入天际
		if (is_silhouette) {
			mist_amt *= smoothstep(9.5, 22.0, rel_depth) * 0.46;
		}
		// 保护夜间暖窗/灯笼高亮核心不被薄雾发灰遮暗
		float bright_keep = 1.0 - smoothstep(0.76, 0.98, max(final_col.r, max(final_col.g, final_col.b))) * 0.45;
		final_col = mix(final_col, mist_color, mist_amt * bright_keep);
	}

	ALBEDO = max(final_col, vec3(0.045, 0.035, 0.032));
}
