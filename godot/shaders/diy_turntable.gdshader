shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Each thumbnail uses a 2x supersampled model and a one-pixel ink silhouette.
vec4 sample_cell(sampler2D atlas, vec2 uv, vec2 step_px) {
	vec2 d = step_px * 0.5;
	return texture(atlas, uv - d) + texture(atlas, uv + d)
		+ texture(atlas, uv + vec2(d.x, -d.y)) + texture(atlas, uv + vec2(-d.x, d.y));
}

void fragment() {
	vec4 pixel = sample_cell(TEXTURE, UV, TEXTURE_PIXEL_SIZE);
	if (pixel.a >= 1.0) {
		COLOR = vec4(pixel.rgb / pixel.a, 1.0);
	} else {
		vec2 step_x = vec2(2.0 * TEXTURE_PIXEL_SIZE.x, 0.0);
		vec2 step_y = vec2(0.0, 2.0 * TEXTURE_PIXEL_SIZE.y);
		float edge = max(max(sample_cell(TEXTURE, UV + step_x, TEXTURE_PIXEL_SIZE).a,
			sample_cell(TEXTURE, UV - step_x, TEXTURE_PIXEL_SIZE).a),
			max(sample_cell(TEXTURE, UV + step_y, TEXTURE_PIXEL_SIZE).a,
			sample_cell(TEXTURE, UV - step_y, TEXTURE_PIXEL_SIZE).a));
		COLOR = vec4(vec3(66.0, 42.0, 45.0) / 255.0, step(1.0, edge));
	}
}
