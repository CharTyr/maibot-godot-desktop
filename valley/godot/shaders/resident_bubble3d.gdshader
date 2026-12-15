shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled;

// Mai Valley v3 (r32-p2) · 连续正交缩放整数像素吸附 3D 对话与情绪气泡着色器
// 顶点级锁定 SubViewport 整数像素边界，1.0x 默认视野下 k == 1.0，缩放时平滑跟随角色身高并保持整数像素边缘。

uniform sampler2D bubble_tex : source_color, filter_nearest, repeat_disable;
uniform vec3 ambient_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float tail_offset_px = 0.0;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	vec3 quad_up_vs = (MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 quad_n_vs = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	if (quad_n_vs.z > 0.999 && abs(quad_up_vs.x) < 0.001 && PROJECTION_MATRIX[3][3] > 0.5) {
		ivec2 ts = textureSize(bubble_tex, 0);
		vec2 tex_px = vec2(ts);
		if (tex_px.x > 1.0 && tex_px.y > 1.0) {
			vec4 clip_bc = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(0.0, 0.0, VERTEX.z, 1.0));
			vec4 clip_dx = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(1.0, 0.0, VERTEX.z, 1.0));
			vec4 clip_dy = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(0.0, 1.0, VERTEX.z, 1.0));
			vec2 bc_px = (clip_bc.xy / clip_bc.w * 0.5 + 0.5) * VIEWPORT_SIZE;
			float px_per_m_x = ((clip_dx.x / clip_dx.w - clip_bc.x / clip_bc.w) * 0.5) * VIEWPORT_SIZE.x;
			float px_per_m_y = ((clip_dy.y / clip_dy.w - clip_bc.y / clip_bc.w) * 0.5) * VIEWPORT_SIZE.y;
			float k = max(0.5, abs(px_per_m_y) / 16.0);
			float w_px = round(float(ts.x) * k);
			float h_px = round(float(ts.y) * k);
			vec2 quad_px_sz = vec2(w_px, h_px);
			float sx = sign(px_per_m_x);
			float sy = sign(px_per_m_y);
			float left_px = round(bc_px.x - sx * quad_px_sz.x * 0.5);
			float bot_px = round(bc_px.y);
			float target_px_x = left_px + sx * UV.x * quad_px_sz.x;
			float target_px_y = bot_px + sy * (1.0 - UV.y) * quad_px_sz.y;
			VERTEX.x = (target_px_x - bc_px.x) / px_per_m_x;
			VERTEX.y = (target_px_y - bc_px.y) / px_per_m_y;
		}
	}
}

void fragment() {
	vec2 size = vec2(textureSize(bubble_tex, 0));
	vec2 px = floor(UV * size);
	vec2 uv = UV;
	if (px.y >= size.y - 4.0) {
		uv.x -= tail_offset_px / size.x;
	} else if (px.y == size.y - 5.0 && px.x >= 2.0 && px.x < size.x - 2.0) {
		float dx = px.x - size.x * 0.5 - tail_offset_px;
		uv.x = (size.x * 0.5 + ((dx == -1.0 || dx == 0.0) ? 0.5 : 3.5)) / size.x;
	}
	vec4 tex = texture(bubble_tex, uv);
	if (tex.a < 0.5 || opacity < 0.05) {
		discard;
	}
	ALBEDO = max(tex.rgb * ambient_tint, vec3(0.08, 0.06, 0.06));
	ALPHA = opacity;
}
