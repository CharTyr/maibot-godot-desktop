shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 · 46px 2D 居民立绘严格整数像素栅格吸附 + 3D 光影 + 竖直深度校正着色器
// 核心保证:
//   1. 严格整数倍率 k = max(1.0, round(abs(px_per_m_y) / 16.0)) + 顶点级 SubViewport 整数像素边界吸附:
//      全链路锁定 16.0 px/m (k == 1.0) 杜绝任何分数缩放与 mixel 像素撕裂，四角严格落于整数像素格点。
//   2. 正交竖直深度重建: v_upright_y 在顶点重映射至 [0, h_m] 后赋值，片元深度与真实渲染高度严格一致。
//   3. ROUGHNESS = 0.5 标记角色立绘法线粗糙度缓冲，供 resident_occlusion 排除同伴立绘假遮挡；晴昼冷紫蓝柔影与夜间防过曝双面暖光保持不变。

uniform sampler2D sprite_tex : source_color, filter_nearest, repeat_disable;
uniform vec3 night_ambient_floor : source_color = vec3(0.96, 0.96, 0.98);
uniform float swim_waterline_uv : hint_range(0.0, 1.0) = 1.0;
uniform float swim_submerge_mix : hint_range(0.0, 1.0) = 0.0;
uniform float max_upright_height_m = 4.0;

varying float v_upright_y;
varying float v_tan_pitch;
varying vec3 v_world_pos;

void vertex() {
	vec3 quad_up_vs = (MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 quad_n_vs = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	if (quad_n_vs.z > 0.992 && abs(quad_up_vs.x) < 0.012 && PROJECTION_MATRIX[3][3] > 0.5 && VIEWPORT_SIZE.x > 1.0 && VIEWPORT_SIZE.y > 1.0) {
		ivec2 ts = textureSize(sprite_tex, 0);
		vec2 tex_px = vec2(ts);
		if (tex_px.x > 1.0 && tex_px.y > 1.0) {
			vec2 local_bc = VERTEX.xy - vec2((UV.x - 0.5) * (tex_px.x / 16.0), (1.0 - UV.y) * (tex_px.y / 16.0));
			vec4 clip_bc = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc, VERTEX.z, 1.0));
			vec4 clip_dx = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc + vec2(1.0, 0.0), VERTEX.z, 1.0));
			vec4 clip_dy = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc + vec2(0.0, 1.0), VERTEX.z, 1.0));
			if (abs(clip_bc.w) > 1e-5 && abs(clip_dx.w) > 1e-5 && abs(clip_dy.w) > 1e-5) {
				vec2 bc_px = (clip_bc.xy / clip_bc.w * 0.5 + 0.5) * VIEWPORT_SIZE;
				float px_per_m_x = ((clip_dx.x / clip_dx.w - clip_bc.x / clip_bc.w) * 0.5) * VIEWPORT_SIZE.x;
				float px_per_m_y = ((clip_dy.y / clip_dy.w - clip_bc.y / clip_bc.w) * 0.5) * VIEWPORT_SIZE.y;
				if (abs(px_per_m_x) > 1e-4 && abs(px_per_m_y) > 1e-4) {
					float k = max(1.0, round(abs(px_per_m_y) / 16.0));
					vec2 quad_px_sz = tex_px * k;
					float half_w_px = 0.5 * quad_px_sz.x;
					float sx = (px_per_m_x >= 0.0) ? 1.0 : -1.0;
					float sy = (px_per_m_y >= 0.0) ? 1.0 : -1.0;
					float left_px = round(bc_px.x - sx * half_w_px);
					float bot_px = round(bc_px.y);
					float target_px_x = left_px + sx * UV.x * quad_px_sz.x;
					float target_px_y = bot_px + sy * (1.0 - UV.y) * quad_px_sz.y;
					VERTEX.x = local_bc.x + (target_px_x - bc_px.x) / px_per_m_x;
					VERTEX.y = local_bc.y + (target_px_y - bc_px.y) / px_per_m_y;
				}
			}
		}
	}

	float qn_len = length(quad_n_vs);
	float qn_z = (qn_len > 1e-5) ? (quad_n_vs.z / qn_len) : 0.0;
	if (qn_z > 0.98) {
		vec3 world_up_vs = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
		v_tan_pitch = max(0.0, world_up_vs.z) / max(world_up_vs.y, 0.25);
	} else {
		v_tan_pitch = 0.0;
	}
	v_upright_y = VERTEX.y;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 sample_uv = UV;
	if (swim_waterline_uv < 0.99 && UV.y > swim_waterline_uv && swim_submerge_mix < 0.5) {
		float tex_w = max(float(textureSize(sprite_tex, 0).x), 1.0);
		float wave_px = floor(sin(TIME * 4.5 + UV.y * 28.0) * 1.4) / tex_w;
		sample_uv.x = clamp(sample_uv.x + wave_px, 0.0, 1.0);
	}
	vec4 tex = texture(sprite_tex, sample_uv);
	if (tex.a < 0.5) {
		discard;
	}
	vec3 rgb = tex.rgb;
	if (swim_submerge_mix > 0.01) {
		rgb = mix(rgb, rgb * vec3(0.64, 0.86, 0.97) + mv_srgb_lit(vec3(0.04, 0.11, 0.17)), swim_submerge_mix);
	} else if (swim_waterline_uv < 0.99) {
		if (abs(UV.y - swim_waterline_uv) < 0.025) {
			rgb = mix(rgb, mv_srgb_lit(vec3(0.922, 0.976, 0.969)), 0.78);
		} else if (UV.y > swim_waterline_uv) {
			rgb = mix(rgb, mv_srgb_lit(vec3(0.24, 0.58, 0.76)), 0.68);
		}
	}
	ALBEDO = rgb;
	ROUGHNESS = 0.5;
	SPECULAR = 0.0;

	float view_z = VERTEX.z + clamp(v_upright_y, 0.0, max_upright_height_m) * v_tan_pitch;
	vec4 clip_p = PROJECTION_MATRIX * vec4(VERTEX.xy, view_z, 1.0);
	float ndc_z = clip_p.z / max(abs(clip_p.w), 1e-5);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	DEPTH = ndc_z * 0.5 + 0.5;
#else
	DEPTH = ndc_z;
#endif
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float mtn_sh = valley_mountain_shadow(v_world_pos);
		float sh = min(clamp(ATTENUATION, 0.0, 1.0), 1.0 - mtn_sh * 0.88);
		vec3 sh_tint = mix(vec3(0.74, 0.78, 0.90), vec3(1.0, 1.0, 1.0), sh);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		DIFFUSE_LIGHT += mv_srgb_to_lin(night_ambient_floor) * sh_tint;
#else
		DIFFUSE_LIGHT += night_ambient_floor * sh_tint;
#endif
	} else {
		float wrap = abs(dot(NORMAL, LIGHT)) * 0.45 + 0.55;
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float smooth_a = (a * a * (3.0 - 2.0 * a)) * wrap;
		vec3 raw_e = LIGHT_COLOR * smooth_a * 0.42;
		vec3 rolled_e = raw_e / (vec3(1.0) + raw_e * 1.65);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 base_lin = ALBEDO * mv_srgb_to_lin(night_ambient_floor) * 0.86;
		DIFFUSE_LIGHT += mv_compat_point_radiance(base_lin, ALBEDO * rolled_e) / max(ALBEDO, vec3(0.02));
#else
		DIFFUSE_LIGHT += rolled_e;
#endif
	}
}
