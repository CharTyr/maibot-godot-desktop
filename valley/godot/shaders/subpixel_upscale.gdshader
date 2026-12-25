shader_type canvas_item;

// Mai Valley Nintendo Edition · 1-Tap Zero-Blur Subpixel Upscaler + Zero-Trig Sunbeam Pass
// Heavy HD-2D halation, split-toning & vignette are fused into 442x278 outline_post.gdshader (9x fewer pixels),
// leaving display-res upscaling at 1 texture fetch + lightweight cubic light shafts + M1 warm dark floor.

uniform vec2 subpixel_offset_uv = vec2(0.0, 0.0);
uniform vec2 trim_margin_uv = vec2(0.00226244, 0.00359712);
uniform vec2 active_span_uv = vec2(0.99547511, 0.99280576);

uniform vec2 vp_res = vec2(442.0, 278.0);
uniform vec2 cam_pan_px = vec2(0.0, 0.0);
uniform float cam_zoom_scale = 1.0;
uniform float dusk_mix : hint_range(0.0, 1.0) = 0.0;
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform float rain_mix : hint_range(0.0, 1.0) = 0.0;
uniform float indoor_mix : hint_range(0.0, 1.0) = 0.0;
uniform float sunbeam_strength : hint_range(0.0, 1.0) = 0.0;
uniform bool hd2d_enabled = true;

float fast_wave01(float x) {
	float u = abs(fract(x * 0.15915494 + 0.25) * 2.0 - 1.0);
	return u * u * (3.0 - 2.0 * u);
}

vec3 evalDiagonalSunbeamsFast(vec2 snapped_uv, vec2 safe_vp, float att) {
	float inv_zoom = 1.0 / max(0.25, cam_zoom_scale);
	vec2 world_uv = (snapped_uv - vec2(0.5) + cam_pan_px / safe_vp) * inv_zoom + vec2(0.5);
	float diag = dot(world_uv, vec2(0.82, -0.58));
	float drift = 0.042 * (fast_wave01(TIME * 0.28) * 2.0 - 1.0);
	float shaft1 = smoothstep(0.34, 0.88, fast_wave01((diag + drift) * 18.0));
	float shaft2 = smoothstep(0.44, 0.94, fast_wave01((diag - drift * 0.7) * 30.0 + 1.7));
	float beamWave = 0.83 + 0.17 * (fast_wave01(diag * 8.4 + world_uv.y * 2.2 + TIME * 0.11) * 2.0 - 1.0);
	float topLeftOrigin = smoothstep(1.06, 0.04, snapped_uv.y * 0.84 + snapped_uv.x * 0.32);
	float shafts = (shaft1 * 0.68 + shaft2 * 0.32) * beamWave * topLeftOrigin;

	vec3 rayCol = mix(vec3(1.00, 0.94, 0.74), vec3(1.00, 0.75, 0.44), dusk_mix);
	return rayCol * shafts * att * mix(0.17, 0.25, dusk_mix);
}

void fragment() {
	vec2 safe_vp = max(vp_res, vec2(1.0));
	vec2 sample_uv = clamp(trim_margin_uv + UV * active_span_uv + subpixel_offset_uv, vec2(0.0), vec2(1.0));
	vec2 tex_idx = clamp(floor(sample_uv * safe_vp), vec2(0.0), safe_vp - vec2(1.0));
	vec2 snapped_uv = (tex_idx + 0.5) / safe_vp;
	vec3 col = texture(TEXTURE, snapped_uv).rgb;

	if (hd2d_enabled && indoor_mix < 0.5 && sunbeam_strength > 0.005 && night_mix <= 0.92) {
		float att = sunbeam_strength * (1.0 - night_mix) * (1.0 - rain_mix * 0.85);
		if (att > 0.004) {
			float luma = dot(col, vec3(0.299, 0.587, 0.114));
			float shoulder_guard = 1.0 - smoothstep(0.76, 0.94, luma) * 0.84;
			vec3 beams = evalDiagonalSunbeamsFast(snapped_uv, safe_vp, att) * shoulder_guard;
			col += beams;
			float post_luma = dot(col, vec3(0.299, 0.587, 0.114));
			if (post_luma > 0.80) {
				float excess = post_luma - 0.80;
				float comp = 0.80 + (excess * 0.20) / (excess + 0.20);
				col *= mix(1.0, comp / max(post_luma, 1e-4), smoothstep(0.80, 0.96, post_luma));
			}
			col = min(col, vec3(1.0));
		}
	}

	COLOR = vec4(max(col, vec3(0.045, 0.035, 0.032)), 1.0);
}
