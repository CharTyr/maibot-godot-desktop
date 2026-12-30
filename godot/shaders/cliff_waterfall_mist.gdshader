shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// MaiValley M7 · Cliff Waterfall Rising Mist & Parabolic Droplets (glsl-studies pixel-quantized FBM)
uniform vec3 mist_bright : source_color = vec3(0.965, 0.988, 0.980); // #F6FCFA
uniform vec3 mist_tint   : source_color = vec3(0.790, 0.925, 0.965); // #C9ECF6
uniform float night_dim  : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_world_pos;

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

float fbm2(vec2 p) {
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	return 0.65 * vnoise(p) + 0.35 * vnoise(rot * p * 2.1 + vec2(11.3, 5.7));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 grid = vec2(30.0, 14.0);
	vec2 cell = floor(UV * grid);
	vec2 puv  = (cell + 0.5) / grid;

	// UV.y: 0.0 = top dissipation edge, 1.0 = plunge pool surface
	float rise_h = 1.0 - puv.y;
	float env_x = smoothstep(0.0, 0.16, puv.x) * smoothstep(1.0, 0.84, puv.x);
	float env_y = (1.0 - smoothstep(0.32, 0.96, rise_h)) * smoothstep(0.0, 0.12, rise_h);
	float env = env_x * env_y;
	if (env <= 0.01 && env_x <= 0.25) {
		discard;
	}

	// Per-waterfall world-space hash phase offset breaks global lockstep across multiple falls while staying continuous along multi-tile falls
	float cell_phase = hash21(floor(v_world_pos.xz * 0.5) + vec2(7.1, 13.7)) * 17.3;
	float t_loc = TIME + cell_phase;
	float world_u = (v_world_pos.x * 0.37 + v_world_pos.z * 0.53);

	float puff_val = 0.0;
	if (env > 0.08) {
		vec2 flow_uv = vec2(puv.x * 4.2 + world_u + sin(rise_h * 4.0 - t_loc * 1.8) * 0.22, rise_h * 2.8 - t_loc * 0.95);
		float cloud = fbm2(flow_uv) * 0.68 + vnoise(flow_uv * 2.3 + vec2(-t_loc * 0.6, t_loc * 1.1)) * 0.32;
		puff_val = cloud * env;
	}

	// Discrete parabolic splash droplets snapped to exact integer pixel rows (zero 1x2 flickering bar aliasing!)
	float col_world = floor(v_world_pos.x * 15.0 + v_world_pos.z * 11.0);
	float col_seed = hash21(vec2(col_world + cell.x, 31.7));
	float drop_t = t_loc * (1.8 + col_seed * 0.9) + col_seed * 11.0;
	float epoch = floor(drop_t);
	float ph = fract(drop_t);
	float drop_peak = 0.38 + 0.48 * hash21(vec2(col_world + cell.x, epoch));
	float drop_y = 4.0 * ph * (1.0 - ph) * drop_peak;
	float cur_row = (grid.y - 1.0) - cell.y;
	float drop_row = floor(drop_y * grid.y);
	float is_droplet = (abs(cur_row - drop_row) < 0.5 && env_x > 0.25 && hash21(vec2(epoch, col_world + cell.x)) > 0.42) ? 1.0 : 0.0;

	float stepped_a = step(0.24, puff_val) * 0.32 + step(0.38, puff_val) * 0.28 + is_droplet * 0.82;
	if (stepped_a < 0.05) {
		discard;
	}
	vec3 base_c = mix(mist_tint, mist_bright, max(step(0.38, puff_val), is_droplet));
	vec3 night_mul = mv_srgb_lit(vec3(0.54, 0.66, 0.86));
	ALBEDO = mix(base_c, base_c * night_mul, night_dim * 0.78);
	ALPHA = clamp(stepped_a, 0.0, 0.86);
}
