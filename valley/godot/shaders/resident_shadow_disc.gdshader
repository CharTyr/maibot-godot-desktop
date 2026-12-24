shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 (r13) · 角色脚底像素量化双层椭圆接地接触 AO 柔影 (blend_mul 严格变暗不发紫光，双渲染器亮度对齐)

uniform vec4 shadow_color : source_color = vec4(0.165, 0.185, 0.265, 0.30);
uniform float opacity_scale : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	if (opacity_scale <= 0.004 || shadow_color.a <= 0.004) {
		discard;
	}
	// 量化到 16x10 像素格呈现手绘像素椭圆阶梯边缘
	vec2 q_uv = (floor(UV * vec2(16.0, 10.0)) + 0.5) / vec2(16.0, 10.0);
	vec2 d = (q_uv - vec2(0.5)) * 2.0;
	float r2 = dot(d, d);
	if (r2 > 1.0) {
		discard;
	}
	float tier = (r2 < 0.42) ? 1.0 : 0.58;
	float w = clamp(shadow_color.a * tier * opacity_scale, 0.0, 0.88);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 mul_lin = mix(vec3(1.0), mv_srgb_to_lin(shadow_color.rgb), w);
	vec3 mul_col = mv_lin_to_srgb(mul_lin);
#else
	vec3 mul_col = mix(vec3(1.0), shadow_color.rgb, w);
#endif
	ALBEDO = mul_col;
	ALPHA = 1.0;
}
