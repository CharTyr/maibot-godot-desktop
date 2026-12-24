shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
#include "res://shaders/nature.gdshaderinc"

// MaiValley M7 · Hot Coffee Pixel Steam Wisps (glsl-studies dual-strand convective domain warp)
uniform vec3 steam_core : source_color = vec3(0.996, 0.984, 0.953); // #FEFBF3 warm oat milk core
uniform vec3 steam_soft : source_color = vec3(0.933, 0.894, 0.835); // #EEE4D5 roasted mist edge
uniform float steam_intensity : hint_range(0.0, 1.0) = 1.0;

varying float v_phase_off;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	vec3 orig = MODEL_MATRIX[3].xyz;
	v_phase_off = hash21(floor(orig.xz * 2.0) + vec2(3.7, 11.9)) * 13.7;
}

void fragment() {
	if (steam_intensity <= 0.01) {
		discard;
	}
	vec2 grid = vec2(20.0, 32.0);
	vec2 puv  = (floor(UV * grid) + 0.5) / grid;

	// h: 0.0 = cup rim, 1.0 = upper fadeout
	float h = 1.0 - puv.y;
	float cx = (puv.x - 0.5) * 2.0;

	float clk = (mv_climate.w > 0.001) ? mv_climate.w : TIME;
	float t = (clk + v_phase_off) * 1.45;
	float curl = (vnoise(vec2(h * 3.4 - t * 0.85, puv.x * 2.5)) - 0.5) * 0.42 * h;
	float sway_a = sin(h * 7.2 - t * 2.3) * (0.14 + 0.24 * h) + curl;
	float sway_b = cos(h * 5.6 - t * 1.85 + 1.7) * (0.10 + 0.20 * h) - curl * 0.7;

	float width_a = mix(0.16, 0.44, h);
	float width_b = mix(0.12, 0.36, h);
	float wisp_a = 1.0 - smoothstep(width_a * 0.35, width_a, abs(cx - sway_a));
	float wisp_b = (1.0 - smoothstep(width_b * 0.35, width_b, abs(cx - sway_b))) * 0.76;

	float break_n = vnoise(vec2(cx * 2.2, h * 5.0 - t * 1.6));
	float env = smoothstep(0.02, 0.18, h) * (1.0 - smoothstep(0.54, 0.98, h));
	float density = max(wisp_a, wisp_b) * (0.62 + 0.38 * break_n) * env * steam_intensity;

	float a_band = step(0.24, density) * 0.26 + step(0.46, density) * 0.26 + step(0.68, density) * 0.22;
	if (a_band < 0.05) {
		discard;
	}
	ALBEDO = mix(steam_soft, steam_core, step(0.52, density));
	ALPHA  = a_band;
}
