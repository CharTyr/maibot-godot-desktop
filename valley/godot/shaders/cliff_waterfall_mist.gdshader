shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

// MaiValley M7 · Cliff Waterfall Rising Mist & Parabolic Droplets (glsl-studies pixel-quantized FBM)
uniform vec3 mist_bright : source_color = vec3(0.965, 0.988, 0.980); // #F6FCFA
uniform vec3 mist_tint   : source_color = vec3(0.790, 0.925, 0.965); // #C9ECF6
uniform float night_dim  : hint_range(0.0, 1.0) = 0.0;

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

void fragment() {
	vec2 grid = vec2(30.0, 14.0);
	vec2 cell = floor(UV * grid);
	vec2 puv  = (cell + 0.5) / grid;

	// UV.y: 0.0 = top dissipation edge, 1.0 = plunge pool surface
	float rise_h = 1.0 - puv.y;

	vec2 flow_uv = vec2(puv.x * 4.2 + sin(rise_h * 4.0 - TIME * 1.8) * 0.22, rise_h * 2.8 - TIME * 0.95);
	float cloud = fbm2(flow_uv) * 0.68 + vnoise(flow_uv * 2.3 + vec2(-TIME * 0.6, TIME * 1.1)) * 0.32;
	float env_x = smoothstep(0.0, 0.16, puv.x) * smoothstep(1.0, 0.84, puv.x);
	float env_y = (1.0 - smoothstep(0.32, 0.96, rise_h)) * smoothstep(0.0, 0.12, rise_h);
	float puff_val = cloud * env_x * env_y;

	// Discrete parabolic splash droplets (1x1 crisp pixel beads)
	float col_seed = hash21(vec2(cell.x, 31.7));
	float epoch = floor(TIME * (1.8 + col_seed * 0.9) + col_seed * 11.0);
	float ph = fract(TIME * (1.8 + col_seed * 0.9) + col_seed * 11.0);
	float drop_peak = 0.38 + 0.48 * hash21(vec2(cell.x, epoch));
	float drop_y = 4.0 * ph * (1.0 - ph) * drop_peak;
	float is_droplet = (abs(rise_h - drop_y) < (1.0 / grid.y) * 0.85 && env_x > 0.25 && hash21(vec2(epoch, cell.x)) > 0.42) ? 1.0 : 0.0;

	float stepped_a = step(0.24, puff_val) * 0.32 + step(0.38, puff_val) * 0.28 + is_droplet * 0.82;
	if (stepped_a < 0.05) {
		discard;
	}
	vec3 base_c = mix(mist_tint, mist_bright, max(step(0.38, puff_val), is_droplet));
	ALBEDO = mix(base_c, base_c * vec3(0.62, 0.74, 0.90), night_dim * 0.65);
	ALPHA = clamp(stepped_a, 0.0, 0.86);
}
