shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// Mai Valley v3 (r13) · 角色脚底像素量化双层椭圆接地接触 AO 柔影 (严格零 #000000，让 2D 立绘稳稳扎根于 3D 地板/青石/草甸)

uniform vec4 shadow_color : source_color = vec4(0.165, 0.185, 0.265, 0.30);
uniform float opacity_scale : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	// 量化到 16x10 像素格呈现手绘像素椭圆阶梯边缘
	vec2 q_uv = (floor(UV * vec2(16.0, 10.0)) + 0.5) / vec2(16.0, 10.0);
	vec2 d = (q_uv - vec2(0.5)) * 2.0;
	float r2 = dot(d, d);
	if (r2 > 1.0) {
		discard;
	}
	float tier = (r2 < 0.42) ? 1.0 : 0.58;
	ALBEDO = shadow_color.rgb;
	ALPHA = shadow_color.a * tier * opacity_scale;
}
