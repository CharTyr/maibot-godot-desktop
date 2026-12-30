shader_type canvas_item;
render_mode unshaded;

// Mai Valley Desktop Pet · Exact Integer Nearest Upscaler + 1-Virtual-Pixel Warm Chromatic Silhouette Outline
// - Maps every virtual pixel from the low-res 16 px/m SubViewport onto strict phys_scale x phys_scale
//   physical pixel blocks (zero blur, zero mixels, zero transparent fringe halos).
// - Draws a 4-connected 1-virtual-pixel warm dark umber (#422A2D, subtly tinted by adjacent character color)
//   around the opaque silhouette while leaving empty space strictly alpha=0 and enforcing M1 warm dark floor.

uniform vec2 trim_margin_uv = vec2(0.0, 0.0);
uniform vec2 active_span_uv = vec2(1.0, 1.0);
uniform vec2 vp_res = vec2(60.0, 76.0);
uniform bool outline_enabled = true;
uniform vec3 outline_color : source_color = vec3(0.2588, 0.1647, 0.1765);
uniform float outline_tint_mix : hint_range(0.0, 1.0) = 0.34;

void fragment() {
	vec2 safe_vp = max(vp_res, vec2(1.0));
	vec2 sample_uv = trim_margin_uv + UV * active_span_uv;
	if (sample_uv.x < 0.0 || sample_uv.x > 1.0 || sample_uv.y < 0.0 || sample_uv.y > 1.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		vec2 tex_idx = clamp(floor(sample_uv * safe_vp), vec2(0.0), safe_vp - vec2(1.0));
		vec2 snapped_uv = (tex_idx + 0.5) / safe_vp;
		vec4 center = texture(TEXTURE, snapped_uv);
		if (center.a >= 0.5) {
			COLOR = vec4(max(center.rgb, vec3(0.045, 0.035, 0.032)), 1.0);
		} else if (outline_enabled) {
			vec3 acc_rgb = vec3(0.0);
			float hits = 0.0;
			if (tex_idx.x > 0.5) {
				vec4 nl = texture(TEXTURE, (tex_idx + vec2(-1.0, 0.0) + 0.5) / safe_vp);
				if (nl.a >= 0.5) {
					acc_rgb += nl.rgb;
					hits += 1.0;
				}
			}
			if (tex_idx.x < safe_vp.x - 1.5) {
				vec4 nr = texture(TEXTURE, (tex_idx + vec2(1.0, 0.0) + 0.5) / safe_vp);
				if (nr.a >= 0.5) {
					acc_rgb += nr.rgb;
					hits += 1.0;
				}
			}
			if (tex_idx.y > 0.5) {
				vec4 nu = texture(TEXTURE, (tex_idx + vec2(0.0, -1.0) + 0.5) / safe_vp);
				if (nu.a >= 0.5) {
					acc_rgb += nu.rgb;
					hits += 1.0;
				}
			}
			if (tex_idx.y < safe_vp.y - 1.5) {
				vec4 nd = texture(TEXTURE, (tex_idx + vec2(0.0, 1.0) + 0.5) / safe_vp);
				if (nd.a >= 0.5) {
					acc_rgb += nd.rgb;
					hits += 1.0;
				}
			}
			if (hits > 0.5) {
				vec3 avg_col = acc_rgb / hits;
				vec3 tinted = mix(outline_color, avg_col * 0.38 + outline_color * 0.50, outline_tint_mix);
				COLOR = vec4(max(tinted, vec3(0.045, 0.035, 0.032)), 1.0);
			} else {
				COLOR = vec4(0.0, 0.0, 0.0, 0.0);
			}
		} else {
			COLOR = vec4(0.0, 0.0, 0.0, 0.0);
		}
	}
}
