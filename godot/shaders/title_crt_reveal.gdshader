shader_type canvas_item;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform vec2 screen_px = vec2(460.0, 260.0);

float bayer4(vec2 p) {
	int bx = int(mod(p.x, 4.0));
	int by = int(mod(p.y, 4.0));
	int idx = by * 4 + bx;
	if (idx == 0) return 0.0 / 16.0;
	if (idx == 1) return 8.0 / 16.0;
	if (idx == 2) return 2.0 / 16.0;
	if (idx == 3) return 10.0 / 16.0;
	if (idx == 4) return 12.0 / 16.0;
	if (idx == 5) return 4.0 / 16.0;
	if (idx == 6) return 14.0 / 16.0;
	if (idx == 7) return 6.0 / 16.0;
	if (idx == 8) return 3.0 / 16.0;
	if (idx == 9) return 11.0 / 16.0;
	if (idx == 10) return 1.0 / 16.0;
	if (idx == 11) return 9.0 / 16.0;
	if (idx == 12) return 15.0 / 16.0;
	if (idx == 13) return 7.0 / 16.0;
	if (idx == 14) return 13.0 / 16.0;
	return 5.0 / 16.0;
}

float cell_hash(vec2 c) {
	return fract(sin(dot(c, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 sz = max(screen_px, vec2(16.0));
	vec2 px = floor(UV * sz);

	// Warm charcoal terminal screen + subtle 2px horizontal scanlines (strictly > pure black!)
	vec3 bg_dark = vec3(0.176, 0.161, 0.141);
	vec3 bg_scan = vec3(0.204, 0.184, 0.161);
	float scan_odd = step(0.5, mod(floor(px.y * 0.5), 2.0));
	vec3 base_col = mix(bg_dark, bg_scan, scan_odd);

	// Phosphor terminal glyph/dot matrix (4x4 pixel micro-cells in mint / teal / warm amber)
	vec2 cell = floor(px * 0.25);
	vec2 sub = mod(px, 4.0);
	float h0 = cell_hash(cell);
	float h1 = cell_hash(cell + vec2(19.3, 7.7));
	float tick = floor(time_s * 10.0 + h0 * 9.0);
	float h_anim = cell_hash(cell + vec2(tick * 0.73, h1 * 13.0));

	float matrix_in = smoothstep(0.0, 0.24, progress);
	float glyph_mask = step(sub.x, 2.5) * step(sub.y, 2.5);
	float glyph_bit = step(0.38, fract(h_anim * 7.13 + sub.x * 0.37 + sub.y * 0.53));
	float cell_lit = step(0.32, h_anim) * matrix_in * glyph_mask * glyph_bit;

	vec3 c_mint = vec3(0.310, 0.816, 0.478);
	vec3 c_teal = vec3(0.318, 0.690, 0.686);
	vec3 c_amber = vec3(0.902, 0.722, 0.298);
	vec3 glyph_col = mix(c_mint, c_teal, step(0.58, h1));
	glyph_col = mix(glyph_col, c_amber, step(0.84, h1));
	vec3 screen_col = mix(base_col, glyph_col, cell_lit * 0.72);

	// Top-to-bottom horizontal raster scan beam with ordered 4x4 Bayer dither reveal
	float sweep_t = clamp((progress - 0.14) / 0.86, 0.0, 1.0);
	float inv_t = 1.0 - sweep_t;
	float ease_sweep = mix(sweep_t, 1.0 - inv_t * inv_t * inv_t, 0.35);
	float scan_y = mix(-0.12, 1.14, ease_sweep);
	float band_h = 0.115;
	float dist = UV.y - scan_y;

	float b_thr = bayer4(floor(px * 0.5));
	float alpha = 1.0;
	vec3 out_rgb = screen_col;

	if (sweep_t > 0.001) {
		if (dist < -band_h) {
			alpha = 0.0;
		} else if (dist <= band_h) {
			float t_band = clamp((dist + band_h) / (2.0 * band_h), 0.0, 1.0);
			if (t_band < b_thr) {
				alpha = 0.0;
			} else {
				float near_beam = 1.0 - clamp(abs(dist) / band_h, 0.0, 1.0);
				vec3 beam_glow = vec3(0.486, 0.910, 0.635);
				out_rgb = mix(screen_col, beam_glow, near_beam * 0.82);
				alpha = 1.0;
			}
		}

		// Crisp luminous horizontal raster scanline core
		float beam_half = 0.013;
		if (abs(dist) < beam_half && sweep_t < 0.992) {
			float core = 1.0 - clamp(abs(dist) / beam_half, 0.0, 1.0);
			vec3 beam_hi = mix(vec3(0.486, 0.910, 0.635), vec3(0.820, 0.985, 0.875), core);
			out_rgb = mix(out_rgb, beam_hi, 0.88);
			alpha = max(alpha, 0.92 * core + 0.28);
		}
	}

	out_rgb = max(out_rgb, vec3(0.14, 0.125, 0.11));
	COLOR = vec4(out_rgb, clamp(alpha, 0.0, 1.0));
}
