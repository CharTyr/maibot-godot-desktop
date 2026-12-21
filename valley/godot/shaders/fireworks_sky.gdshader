shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

// MaiValley M8 · Authentic Ballistic Pixel-Art Hanabi & Custom-Design Firework Projector
// Zero depth write (never triggers HD-2D dark outlines), pure luminous additive sparks!
uniform int burst_mode = 0; // 0 = double-shell ballistic hanabi, 1 = custom IsleDesigns pixel spark burst
uniform sampler2D design_tex : source_color, filter_nearest;
uniform float design_dim = 16.0;
uniform float progress : hint_range(0.0, 1.0) = 0.35;
uniform float burst_seed = 1.0;
uniform vec3 col_primary : source_color = vec3(0.96, 0.44, 0.36); // warm coral-crimson
uniform vec3 col_accent  : source_color = vec3(1.00, 0.84, 0.38); // starlight gold
uniform vec3 col_core    : source_color = vec3(1.00, 0.97, 0.90); // incandescent cream-white

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 ballistic_pos(vec2 dir, float speed, float t, float grav_k) {
	float drag = 1.0 - exp(-3.4 * max(0.0, t));
	return dir * (speed * drag) + vec2(0.0, grav_k * t * t);
}

void fragment() {
	// Crisp 72x72 pixel-art grid so every spark bead & comet tail snaps onto pixel cells
	vec2 grid = vec2(72.0, 72.0);
	vec2 cell = floor(UV * grid);
	vec2 puv  = (cell + 0.5) / grid;
	// Quad UV: y=0 top, y=1 bottom -> +y is downward gravity!
	vec2 p    = (puv - vec2(0.5, 0.46)) * 2.0;

	float t = clamp(progress, 0.0, 1.0);
	float env_fade = (1.0 - smoothstep(0.62, 1.0, t)) * smoothstep(0.0, 0.06, t);
	float pix_twink = 0.72 + 0.28 * step(0.32, fract(hash21(cell + burst_seed * 7.3) + TIME * 6.5));

	vec3 acc_rgb = vec3(0.0);

	// Soft atmospheric sky glow around burst center (gentle, no harsh circle)
	float r_center = length(p - vec2(0.0, 0.18 * t * t));
	float sky_bloom = pow(max(0.0, 1.0 - r_center * 1.15), 2.8) * (0.28 * (1.0 - t * 0.75)) * env_fade;
	acc_rgb += mix(col_primary, col_accent, 0.45) * sky_bloom;

	if (burst_mode == 1) {
		// Custom IsleDesigns pixel-art firework: glowing discrete spark dots (keyed background, zero sticker box!)
		float expand = 0.24 + 0.64 * (1.0 - exp(-3.2 * t));
		vec2 droop = vec2(0.0, 0.26 * t * t);
		vec2 duv = ((p - droop) / max(0.22, expand)) * 0.5 + vec2(0.5);
		if (duv.x >= 0.0 && duv.x <= 1.0 && duv.y >= 0.0 && duv.y <= 1.0) {
			vec2 tc = floor(duv * design_dim);
			vec2 sub = fract(duv * design_dim) - vec2(0.5);
			vec4 samp = texture(design_tex, (tc + 0.5) / design_dim);
			vec3 bg_ref = texture(design_tex, vec2(1.5 / max(4.0, design_dim), 1.5 / max(4.0, design_dim))).rgb;
			float fg = step(0.11, length(samp.rgb - bg_ref));
			if (fg > 0.5 && samp.a > 0.5) {
				float dist_c = length(sub);
				float dot_core = 1.0 - smoothstep(0.14, 0.34, dist_c);
				float dot_halo = pow(max(0.0, 1.0 - dist_c * 1.75), 2.0) * 0.55;
				float cell_tw = 0.75 + 0.25 * step(0.35, fract(hash21(tc + burst_seed) + TIME * 5.2));
				vec3 spark_col = mix(samp.rgb * 1.15, col_core, 0.16 * dot_core);
				float rad_mask = 1.0 - smoothstep(0.72, 1.02, length(duv - vec2(0.5)) * 2.0);
				acc_rgb += spark_col * (dot_core + dot_halo * 0.72) * cell_tw * env_fade * rad_mask;
			}
		}
		// 14 delicate golden framing willow sparks orbiting outside the motif
		for (int i = 0; i < 14; i++) {
			float fi = float(i);
			float ang = (fi + (hash11(fi * 17.1 + burst_seed) - 0.5) * 0.45) * (6.2831853 / 14.0);
			vec2 dir = vec2(cos(ang), sin(ang));
			float spd = 0.72 + 0.22 * hash11(fi * 31.7 + burst_seed * 2.1);
			vec2 tip = ballistic_pos(dir, spd, t, 0.34);
			float d_tip = length(p - tip);
			float bead = 1.0 - smoothstep(0.018, 0.048, d_tip);
			float halo = pow(max(0.0, 1.0 - d_tip * 8.5), 2.2) * 0.45;
			acc_rgb += mix(col_accent, col_core, bead) * (bead + halo) * env_fade * pix_twink;
			vec2 tail1 = ballistic_pos(dir, spd, t - 0.06, 0.34);
			float b1 = 1.0 - smoothstep(0.014, 0.036, length(p - tail1));
			acc_rgb += col_primary * b1 * 0.55 * env_fade;
		}
	} else {
		// Double-Shell Japanese Hanabi:
		// 1) Outer Chrysanthemum Shell — 22 organic ballistic streamers with hot white tips + 4-bead curved ember tails!
		for (int i = 0; i < 22; i++) {
			float fi = float(i);
			float j_ang = (hash11(fi * 13.7 + burst_seed * 5.3) - 0.5) * 0.38;
			float ang = (fi + j_ang) * (6.2831853 / 22.0);
			vec2 dir = vec2(cos(ang), sin(ang));
			float spd = 0.68 + 0.28 * hash11(fi * 29.3 + burst_seed * 3.1);
			float grav_k = 0.34 + 0.08 * hash11(fi * 7.9 + burst_seed);

			// Leading hot incandescent spark head (vivid primary color + tiny white-hot center!)
			vec2 tip = ballistic_pos(dir, spd, t, grav_k);
			float d0 = length(p - tip);
			float head = 1.0 - smoothstep(0.016, 0.042, d0);
			float glow = pow(max(0.0, 1.0 - d0 * 8.5), 2.2) * 0.54;
			float tip_tw = 0.78 + 0.22 * step(0.25, fract(hash11(fi * 19.1 + burst_seed) + TIME * 8.0));
			acc_rgb += mix(col_primary, col_core, head * 0.45) * (head * 1.15 + glow) * tip_tw * env_fade;

			// 4 trailing discrete ember beads curving along the exact ballistic arc
			const float TAIL_FALLOFF[4] = float[](0.7565933, 0.5279989, 0.3183043, 0.1337481);
			for (int k = 1; k <= 4; k++) {
				float fk = float(k);
				float tk = t - fk * 0.052;
				if (tk > 0.01) {
					vec2 bpos = ballistic_pos(dir, spd, tk, grav_k);
					float dk = length(p - bpos);
					float rad = mix(0.034, 0.018, fk / 4.0);
					float bead = 1.0 - smoothstep(rad * 0.40, rad, dk);
					float falloff = TAIL_FALLOFF[k - 1];
					vec3 tcol = mix(col_primary, col_accent, (fk - 1.0) / 3.5);
					acc_rgb += tcol * bead * falloff * 0.90 * env_fade * pix_twink;
				}
			}
		}

		// 2) Inner Pistil Shell — 12 shorter contrasting accent streamers!
		for (int j = 0; j < 12; j++) {
			float fj = float(j);
			float ang2 = (fj + 0.5 + (hash11(fj * 41.3 + burst_seed) - 0.5) * 0.35) * (6.2831853 / 12.0);
			vec2 dir2 = vec2(cos(ang2), sin(ang2));
			float spd2 = 0.36 + 0.14 * hash11(fj * 11.7 + burst_seed * 4.7);
			vec2 tip2 = ballistic_pos(dir2, spd2, t, 0.26);
			float d2 = length(p - tip2);
			float head2 = 1.0 - smoothstep(0.016, 0.040, d2);
			float glow2 = pow(max(0.0, 1.0 - d2 * 10.5), 2.2) * 0.42;
			acc_rgb += mix(col_accent, col_core, head2 * 0.75) * (head2 + glow2) * env_fade * pix_twink;
			vec2 tail2 = ballistic_pos(dir2, spd2, t - 0.055, 0.26);
			float b2 = 1.0 - smoothstep(0.012, 0.030, length(p - tail2));
			acc_rgb += col_accent * b2 * 0.58 * env_fade;
		}

		// 3) Brief core ignition flash + late-phase kamuro glitter dust
		float flash = (1.0 - smoothstep(0.0, 0.20, r_center)) * (1.0 - smoothstep(0.05, 0.32, t));
		acc_rgb += col_core * flash * 0.95;

		if (t > 0.38) {
			float glitter_cell = hash21(cell + floor(TIME * 6.0) * 0.37 + burst_seed);
			float in_shell = smoothstep(0.32, 0.55, r_center) * (1.0 - smoothstep(0.75, 1.02, r_center));
			float glit = step(0.975, glitter_cell) * in_shell * smoothstep(0.38, 0.55, t) * env_fade;
			acc_rgb += col_core * glit * 1.15;
		}
	}

	float lum = max(acc_rgb.r, max(acc_rgb.g, acc_rgb.b));
	if (lum < 0.03) {
		discard;
	}
	ALBEDO = clamp(acc_rgb / max(0.06, lum), vec3(0.102, 0.102, 0.180), vec3(1.28));
	ALPHA = clamp(lum, 0.0, 1.0);
}
