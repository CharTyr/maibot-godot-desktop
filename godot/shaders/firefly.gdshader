shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
#include "res://shaders/nature.gdshaderinc"

void fragment() {
	vec2 d = (UV - vec2(0.5)) * 2.0;
	float r2 = dot(d, d);
	if (r2 > 1.0) {
		discard;
	}
	float radius = sqrt(r2);
	float core = 1.0 - smoothstep(0.14, 0.28, radius);
	float h = max(0.0, 1.0 - radius);
	float halo = h * h;
	vec3 glow_outer = mv_srgb_lit(vec3(0.58, 0.91, 0.08));
	vec3 glow_core = mv_srgb_lit(vec3(1.0, 1.0, 0.45));
	ALBEDO = mix(glow_outer, glow_core, core);
	ALPHA = min(1.0, core + 0.43 * halo);
}
