shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 · 严格整数像素栅格吸附 3D 对话与情绪气泡着色器
// 顶点级锁定 SubViewport 整数像素边界，全链路 k == 1.0 (16.0 px/m)，零 mixel 与零像素撕裂。

uniform sampler2D bubble_tex : source_color, filter_nearest, repeat_disable;
uniform vec3 ambient_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float tail_offset_px = 0.0;
uniform bool has_speech_tail = true;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	vec3 quad_up_vs = (MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 quad_n_vs = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	if (quad_n_vs.z > 0.999 && abs(quad_up_vs.x) < 0.001 && PROJECTION_MATRIX[3][3] > 0.5 && VIEWPORT_SIZE.x > 1.0 && VIEWPORT_SIZE.y > 1.0) {
		ivec2 ts = textureSize(bubble_tex, 0);
		vec2 tex_px = vec2(ts);
		if (tex_px.x > 1.0 && tex_px.y > 1.0) {
			vec4 clip_bc = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(0.0, 0.0, VERTEX.z, 1.0));
			vec4 clip_dx = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(1.0, 0.0, VERTEX.z, 1.0));
			vec4 clip_dy = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(0.0, 1.0, VERTEX.z, 1.0));
			if (abs(clip_bc.w) > 1e-5 && abs(clip_dx.w) > 1e-5 && abs(clip_dy.w) > 1e-5) {
				vec2 bc_px = (clip_bc.xy / clip_bc.w * 0.5 + 0.5) * VIEWPORT_SIZE;
				float px_per_m_x = ((clip_dx.x / clip_dx.w - clip_bc.x / clip_bc.w) * 0.5) * VIEWPORT_SIZE.x;
				float px_per_m_y = ((clip_dy.y / clip_dy.w - clip_bc.y / clip_bc.w) * 0.5) * VIEWPORT_SIZE.y;
				if (abs(px_per_m_x) > 1e-4 && abs(px_per_m_y) > 1e-4) {
					float k = max(1.0, round(abs(px_per_m_y) / 16.0));
					vec2 quad_px_sz = tex_px * k;
					float sx = (px_per_m_x >= 0.0) ? 1.0 : -1.0;
					float sy = (px_per_m_y >= 0.0) ? 1.0 : -1.0;
					float left_px = round(bc_px.x - sx * quad_px_sz.x * 0.5);
					float bot_px = round(bc_px.y);
					float target_px_x = left_px + sx * UV.x * quad_px_sz.x;
					float target_px_y = bot_px + sy * (1.0 - UV.y) * quad_px_sz.y;
					VERTEX.x = (target_px_x - bc_px.x) / px_per_m_x;
					VERTEX.y = (target_px_y - bc_px.y) / px_per_m_y;
				}
			}
		}
	}
}

void fragment() {
	if (opacity < 0.05) {
		discard;
	}
	vec2 size = max(vec2(textureSize(bubble_tex, 0)), vec2(1.0));
	vec2 uv = UV;
	if (has_speech_tail && abs(tail_offset_px) > 0.5 && size.y >= 12.0) {
		vec2 px = floor(UV * size);
		if (px.y >= size.y - 4.0) {
			uv.x -= tail_offset_px / size.x;
		} else if (px.y == size.y - 5.0 && px.x >= 2.0 && px.x < size.x - 2.0) {
			float dx = px.x - size.x * 0.5 - tail_offset_px;
			uv.x = (size.x * 0.5 + ((dx == -1.0 || dx == 0.0) ? 0.5 : 3.5)) / size.x;
		}
	}
	vec4 tex = texture(bubble_tex, uv);
	if (tex.a < 0.5) {
		discard;
	}
	vec3 ink_floor = mv_srgb_lit(vec3(0.08, 0.06, 0.06));
	ALBEDO = max(tex.rgb * ambient_tint, ink_floor);
	ALPHA = opacity;
}
