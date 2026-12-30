shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
#include "res://shaders/nature.gdshaderinc"

// MaiValley M8 · Authentic Ballistic Pixel-Art Hanabi & Custom-Design Firework Projector
// Zero depth write (never triggers HD-2D dark outlines), pure luminous additive sparks!
// Hoisted scalar drag exp() (6 evals/px vs 134/px) + tight radial & per-streamer AABB early-outs!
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

void fragment() {
	float t = clamp(progress, 0.0, 1.0);
	if (t <= 0.001 || t >= 0.999) {
		discard;
	}

	// Crisp 72x72 pixel-art grid so every spark bead & comet tail snaps onto pixel cells
	vec2 grid = vec2(72.0, 72.0);
	vec2 cell = floor(UV * grid);
	vec2 puv  = (cell + 0.5) / grid;
	// Quad UV: y=0 top, y=1 bottom -> +y is downward gravity!
	vec2 p    = (puv - vec2(0.5, 0.46)) * 2.0;

	float t2 = t * t;
	float drag0 = 1.0 - exp(-3.4 * t);
	float r_center = length(p - vec2(0.0, 0.18 * t2));

	// Tight bounding-disk early-out before particle streamer loops (discards outer margins immediately!)
	float max_env_r = 0.98 * drag0 + 0.14 * t2 + 0.22;
	if (length(p - vec2(0.0, 0.34 * t2)) > max_env_r && r_center > 0.90) {
		discard;
	}

	float env_fade = (1.0 - smoothstep(0.62, 1.0, t)) * smoothstep(0.0, 0.06, t);
	float pix_twink = 0.72 + 0.28 * step(0.32, fract(hash21(cell + burst_seed * 7.3) + TIME * 6.5));

	vec3 acc_rgb = vec3(0.0);

	// Soft atmospheric sky glow around burst center (zero pow() UB)
	float sb = max(0.0, 1.0 - r_center * 1.15);
	float sky_bloom = (sb * sb * sb) * (0.28 * (1.0 - t * 0.75)) * env_fade;
	acc_rgb += mix(col_primary, col_accent, 0.45) * sky_bloom;

	if (burst_mode == 1) {
		// Custom IsleDesigns pixel-art firework: glowing discrete spark dots (keyed background, zero sticker box!)
		float expand = 0.24 + 0.64 * (1.0 - exp(-3.2 * t));
		vec2 droop = vec2(0.0, 0.26 * t2);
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
				float dh = max(0.0, 1.0 - dist_c * 1.75);
				float dot_halo = dh * dh * 0.55;
				float cell_tw = 0.75 + 0.25 * step(0.35, fract(hash21(tc + burst_seed) + TIME * 5.2));
				vec3 spark_col = mix(samp.rgb * 1.15, col_core, 0.16 * dot_core);
				float rad_mask = 1.0 - smoothstep(0.72, 1.02, length(duv - vec2(0.5)) * 2.0);
				acc_rgb += spark_col * (dot_core + dot_halo * 0.72) * cell_tw * env_fade * rad_mask;
			}
		}
		// 14 delicate golden framing willow sparks orbiting outside the motif (hoisted drag + per-spark AABB!)
		float tw1 = max(0.0, t - 0.06);
		float tw1_2 = tw1 * tw1;
		float drag_w1 = 1.0 - exp(-3.4 * tw1);
		for (int i = 0; i < 14; i++) {
			float fi = float(i);
			float ang = (fi + (hash11(fi * 17.1 + burst_seed) - 0.5) * 0.45) * (6.2831853 / 14.0);
			vec2 dir = vec2(mv_fast_cos(ang), mv_fast_sin(ang));
			float spd = 0.72 + 0.22 * hash11(fi * 31.7 + burst_seed * 2.1);
			vec2 tip = dir * (spd * drag0) + vec2(0.0, 0.34 * t2);
			vec2 tail1 = dir * (spd * drag_w1) + vec2(0.0, 0.34 * tw1_2);
			if (p.x < min(tip.x, tail1.x) - 0.125 || p.x > max(tip.x, tail1.x) + 0.125) continue;
			if (p.y < min(tip.y, tail1.y) - 0.125 || p.y > max(tip.y, tail1.y) + 0.125) continue;
			vec2 dt0 = p - tip;
			float d_tip2 = dot(dt0, dt0);
			if (d_tip2 < 0.0156) {
				float d_tip = sqrt(d_tip2);
				float bead = 1.0 - smoothstep(0.018, 0.048, d_tip);
				float h0 = max(0.0, 1.0 - d_tip * 8.5);
				float halo = h0 * h0 * 0.45;
				acc_rgb += mix(col_accent, col_core, bead) * (bead + halo) * env_fade * pix_twink;
			}
			vec2 dt1 = p - tail1;
			float d1_2 = dot(dt1, dt1);
			if (d1_2 < 0.0013) {
				float b1 = 1.0 - smoothstep(0.014, 0.036, sqrt(d1_2));
				acc_rgb += col_primary * b1 * 0.55 * env_fade;
			}
		}
	} else {
		// Precompute all 5 scalar drag values ONCE per pixel (replaces 134 exp() calls/px!)
		float tk1 = max(0.0, t - 0.052);
		float tk2 = max(0.0, t - 0.104);
		float tk3 = max(0.0, t - 0.156);
		float tk4 = max(0.0, t - 0.208);
		float tail_t[4] = float[](tk1, tk2, tk3, tk4);
		float tail_t2[4] = float[](tk1 * tk1, tk2 * tk2, tk3 * tk3, tk4 * tk4);
		float tail_drag[4] = float[](
			1.0 - exp(-3.4 * tk1),
			1.0 - exp(-3.4 * tk2),
			1.0 - exp(-3.4 * tk3),
			1.0 - exp(-3.4 * tk4)
		);
		const float TAIL_FALLOFF[4] = float[](0.7565933, 0.5279989, 0.3183043, 0.1337481);

		// Double-Shell Hanabi:
		// 1) Outer Chrysanthemum Shell — 22 organic ballistic streamers with hot white tips + 4-bead curved ember tails!
		for (int i = 0; i < 22; i++) {
			float fi = float(i);
			float j_ang = (hash11(fi * 13.7 + burst_seed * 5.3) - 0.5) * 0.38;
			float ang = (fi + j_ang) * (6.2831853 / 22.0);
			vec2 dir = vec2(mv_fast_cos(ang), mv_fast_sin(ang));
			float spd = 0.68 + 0.28 * hash11(fi * 29.3 + burst_seed * 3.1);
			float grav_k = 0.34 + 0.08 * hash11(fi * 7.9 + burst_seed);

			// Tight exact AABB over head + all 4 trailing beads (culls ~90% of streamers before sqrt/tail loop!)
			float dx_end = dir.x * (spd * drag0);
			float dy_end = dir.y * (spd * drag0);
			if (p.x < min(0.0, dx_end) - 0.125 || p.x > max(0.0, dx_end) + 0.125) continue;
			if (p.y < min(0.0, dy_end) - 0.125 || p.y > max(0.0, dy_end) + grav_k * t2 + 0.125) continue;

			// Leading hot incandescent spark head (vivid primary color + tiny white-hot center!)
			vec2 tip = vec2(dx_end, dy_end + grav_k * t2);
			vec2 dv0 = p - tip;
			float d0_2 = dot(dv0, dv0);
			if (d0_2 < 0.0156) {
				float d0 = sqrt(d0_2);
				float head = 1.0 - smoothstep(0.016, 0.042, d0);
				float g0 = max(0.0, 1.0 - d0 * 8.5);
				float glow = g0 * g0 * 0.54;
				float tip_tw = 0.78 + 0.22 * step(0.25, fract(hash11(fi * 19.1 + burst_seed) + TIME * 8.0));
				acc_rgb += mix(col_primary, col_core, head * 0.45) * (head * 1.15 + glow) * tip_tw * env_fade;
			}

			// 4 trailing discrete ember beads curving along the exact ballistic arc
			for (int k = 0; k < 4; k++) {
				if (tail_t[k] > 0.01) {
					vec2 bpos = dir * (spd * tail_drag[k]) + vec2(0.0, grav_k * tail_t2[k]);
					vec2 dvk = p - bpos;
					float fk = float(k + 1);
					float rad = mix(0.034, 0.018, fk * 0.25);
					float dk2 = dot(dvk, dvk);
					if (dk2 < rad * rad) {
						float dk = sqrt(dk2);
						float bead = 1.0 - smoothstep(rad * 0.40, rad, dk);
						float falloff = TAIL_FALLOFF[k];
						vec3 tcol = mix(col_primary, col_accent, float(k) / 3.5);
						acc_rgb += tcol * bead * falloff * 0.90 * env_fade * pix_twink;
					}
				}
			}
		}

		// 2) Inner Pistil Shell — 12 shorter contrasting accent streamers (skipped outside inner radius!)
		float in_env_r = 0.52 * drag0 + 0.14 * t2 + 0.14;
		if (length(p - vec2(0.0, 0.26 * t2)) <= in_env_r) {
			float tin = max(0.0, t - 0.055);
			float tin2 = tin * tin;
			float drag_in = 1.0 - exp(-3.4 * tin);
			for (int j = 0; j < 12; j++) {
				float fj = float(j);
				float ang2 = (fj + 0.5 + (hash11(fj * 41.3 + burst_seed) - 0.5) * 0.35) * (6.2831853 / 12.0);
				vec2 dir2 = vec2(mv_fast_cos(ang2), mv_fast_sin(ang2));
				float spd2 = 0.36 + 0.14 * hash11(fj * 11.7 + burst_seed * 4.7);
				vec2 tip2 = dir2 * (spd2 * drag0) + vec2(0.0, 0.26 * t2);
				vec2 tail2 = dir2 * (spd2 * drag_in) + vec2(0.0, 0.26 * tin2);
				if (p.x < min(tip2.x, tail2.x) - 0.105 || p.x > max(tip2.x, tail2.x) + 0.105) continue;
				if (p.y < min(tip2.y, tail2.y) - 0.105 || p.y > max(tip2.y, tail2.y) + 0.105) continue;
				vec2 dv2 = p - tip2;
				float d2_sq = dot(dv2, dv2);
				if (d2_sq < 0.010) {
					float d2 = sqrt(d2_sq);
					float head2 = 1.0 - smoothstep(0.016, 0.040, d2);
					float g2 = max(0.0, 1.0 - d2 * 10.5);
					float glow2 = g2 * g2 * 0.42;
					acc_rgb += mix(col_accent, col_core, head2 * 0.75) * (head2 + glow2) * env_fade * pix_twink;
				}
				vec2 dvt2 = p - tail2;
				float dt2_sq = dot(dvt2, dvt2);
				if (dt2_sq < 0.00095) {
					float b2 = 1.0 - smoothstep(0.012, 0.030, sqrt(dt2_sq));
					acc_rgb += col_accent * b2 * 0.58 * env_fade;
				}
			}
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
	// Neutral warm floor avoids linear blue-channel bias skewing coral fireworks magenta on Forward+
	vec3 fw_floor = mv_srgb_lit(vec3(0.08, 0.06, 0.06));
	ALBEDO = clamp(acc_rgb / max(0.06, lum), fw_floor, vec3(1.0));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALPHA = clamp(lum * 1.42, 0.0, 1.0);
#else
	ALPHA = clamp(lum, 0.0, 1.0);
#endif
}
