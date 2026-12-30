shader_type canvas_item;

// One fetch per display pixel. The scene pass shades each source texel once.
uniform vec2 subpixel_offset_uv = vec2(0.0, 0.0);
uniform vec2 trim_margin_uv = vec2(0.00226244, 0.00359712);
uniform vec2 active_span_uv = vec2(0.99547511, 0.99280576);

uniform vec2 vp_res = vec2(442.0, 278.0);

void fragment() {
	vec2 safe_vp = max(vp_res, vec2(1.0));
	vec2 sample_uv = clamp(trim_margin_uv + UV * active_span_uv + subpixel_offset_uv, vec2(0.0), vec2(1.0));
	vec2 tex_idx = clamp(floor(sample_uv * safe_vp), vec2(0.0), safe_vp - vec2(1.0));
	vec2 snapped_uv = (tex_idx + 0.5) / safe_vp;
	vec3 col = texture(TEXTURE, snapped_uv).rgb;

	COLOR = vec4(max(col, vec3(0.045, 0.035, 0.032)), 1.0);
}
