shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 (r19) · 绑定真实 3D 窗户坐标的像素对齐丁达尔体积光锥着色器

uniform vec3 beam_color : source_color = vec3(1.00, 0.91, 0.68);
uniform float beam_energy : hint_range(0.0, 1.0) = 0.16;
uniform float dust_shimmer : hint_range(0.0, 1.0) = 0.35;

varying vec2 v_uv;
varying vec3 v_world_pos;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	if (beam_energy <= 0.004) {
		VERTEX = vec3(0.0);
		v_uv = vec2(0.0);
		v_world_pos = vec3(0.0);
	} else {
		v_uv = UV;
		v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}
}

void fragment() {
	if (beam_energy <= 0.004) {
		discard;
	}
	float edge_x = smoothstep(0.0, 0.18, v_uv.x) * (1.0 - smoothstep(0.82, 1.0, v_uv.x));
	float fade_y = (1.0 - smoothstep(0.08, 1.0, v_uv.y) * 0.82) * smoothstep(0.0, 0.08, v_uv.y);
	float pane_split = 0.72 + 0.28 * smoothstep(0.04, 0.13, abs(v_uv.x - 0.5));

	// Include local/world Z axis so East/West YZ-plane window quads get crisp 1px dust motes instead of horizontal stripes,
	// and drive animation off pause-aware mv_climate.w (falling back to TIME if clock hasn't ticked yet).
	float clk = (mv_climate.w > 0.001) ? mv_climate.w : TIME;
	vec2 dust_xy = vec2(v_world_pos.x + v_world_pos.z * 1.13, v_world_pos.y);
	vec2 wp_px = floor(dust_xy * 16.0 + vec2(clk * 1.4, -clk * 0.9));
	float mote = (hash21(wp_px) > 0.94) ? (0.30 * dust_shimmer) : 0.0;

	float raw_w = edge_x * fade_y * pane_split;
	// True 4x4 ordered Bayer dithering (replaces degenerate 2-row (sp.x + sp.y * 2) % 4)
	float bayer = mv_bayer4x4_norm(ivec2(FRAGCOORD.xy)) * 0.11;
	float qw = raw_w + bayer;

	float tier = 0.0;
	if (qw > 0.66) {
		tier = 1.0;
	} else if (qw > 0.38) {
		tier = 0.62;
	} else if (qw > 0.16) {
		tier = 0.28;
	} else {
		discard;
	}

	float energy = (1.0 - mv_climate.x * 0.86) * (beam_energy * tier + mote * beam_energy);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = min(beam_color * (energy * 1.38), vec3(1.0));
#else
	ALBEDO = beam_color * energy;
#endif
}
