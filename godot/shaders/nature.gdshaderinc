// x: storm cover, y: gust strength, z: outdoor daylight, w: continuous time
global uniform vec4 mv_climate;
// xyz: unit vector pointing toward sun, w: Lake District alpine mountain shadow strength (0.0 on Ocean Island / indoors / night)
global uniform vec4 mv_lake_shadow;

// Stable procedural cell seeds for mobile grass roots and river features.
// Quantize the decimal offsets before mixing so small differences in floating
// point evaluation never get amplified by fract() of a large product.
vec2 mv_cell_noise(vec2 p) {
	ivec2 cell = ivec2(floor(p * 10.0 + 0.5));
	uint seed = uint(cell.x) * 374761393u + uint(cell.y) * 668265263u + 1013904223u;
	seed = (seed ^ (seed >> 13u)) * 1274126177u;
	seed = seed ^ (seed >> 16u);
	return vec2(float(seed & 65535u), float(seed >> 16u)) * (1.0 / 65536.0);
}

vec3 mv_srgb_to_lin(vec3 c) {
	vec3 cl = max(c, vec3(0.0));
	return mix(cl / 12.92, pow((cl + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), cl));
}

vec3 mv_lin_to_srgb(vec3 c) {
	vec3 cl = max(c, vec3(0.0));
	return mix(cl * 12.92, 1.055 * pow(max(cl, vec3(1e-6)), vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), cl));
}

// Converts an sRGB color constant/uniform into ALBEDO's shading space:
// Linear on Forward+/Mobile, raw sRGB on gl_compatibility (which auto-converts ALBEDO).
vec3 mv_srgb_lit(vec3 c) {
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	return mv_srgb_to_lin(c);
#else
	return c;
#endif
}

// Compensates gl_compatibility's per-OmniLight3D separate sRGB encode + GL_ONE additive blend
// so WebGL2 / OpenGL3 point lights match Forward+ single-pass linear accumulation & 3-band toon falloff.
vec3 mv_compat_point_radiance(vec3 base_lin, vec3 add_lin) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 b = max(base_lin, vec3(0.02));
	vec3 delta_srgb = max(mv_lin_to_srgb(b + max(add_lin, vec3(0.0))) - mv_lin_to_srgb(b), vec3(0.0));
	return mv_srgb_to_lin(delta_srgb);
#else
	return add_lin;
#endif
}

float mv_bayer4x4_unit(ivec2 sp) {
	int x = sp.x & 3;
	int y = sp.y & 3;
	int x0 = x & 1;
	int x1 = (x >> 1) & 1;
	int y0 = y & 1;
	int y1 = (y >> 1) & 1;
	int idx = ((((x0 ^ y0) << 1) | y0) << 2) | (((x1 ^ y1) << 1) | y1);
	return (float(idx) + 0.5) / 16.0;
}

float mv_bayer4x4_norm(ivec2 sp) {
	return mv_bayer4x4_unit(sp) - 0.5;
}


float mv_fast_sin(float x) {
	float u = fract(x * 0.15915494 + 0.25);
	float tri = 1.0 - abs(u * 4.0 - 2.0);
	return tri * (1.5 - 0.5 * tri * tri);
}

float mv_fast_cos(float x) {
	float u = fract(x * 0.15915494 + 0.5);
	float tri = 1.0 - abs(u * 4.0 - 2.0);
	return tri * (1.5 - 0.5 * tri * tri);
}

float valley_gust(vec2 p) {
	float phase = mv_climate.w * 1.04 - dot(p, vec2(0.48, 0.19));
	float wave = smoothstep(0.08, 0.98, mv_fast_sin(phase + 0.25 * mv_fast_sin(p.y * 0.93)));
	return wave * (0.80 + 0.20 * mv_fast_sin(phase * 0.5)) * (1.0 + mv_climate.y);
}

float valley_cloud(vec2 p) {
	if (mv_climate.z <= 0.004) {
		return 0.0;
	}
	vec2 q = p - vec2(0.81, 0.33) * mv_climate.w;
	float s = mv_fast_sin(q.x * 0.29 + mv_fast_sin(q.y * 0.53)) + 0.68 * mv_fast_cos(q.y * 0.42 + q.x * 0.18);
	s += 0.23 * mv_fast_sin(q.y * 1.23 - q.x * 0.55);
	float edge = smoothstep(0.49, 1.33, s);
	return mix(edge * 0.55, 1.0, mv_climate.x) * mv_climate.z;
}

// Keep the ordered pattern attached to the map. Fade each dot in/out as
// the cloud crosses it, so a moving edge cannot toggle a full color step.
float mv_cloud_dots(float cloud, float bayer) {
	return smoothstep(0.33, 0.55, cloud + bayer * 0.15);
}

float mv_coast_pulse(vec2 wp, float t) {
	return sin(t * 0.78 + wp.x * 0.032 + wp.y * 0.048);
}

// Synchronized Ocean Island beach wave run-up & receding wet-sand memory (shared by acnh_water & meadow_grass!).
// Returns vec3(surge01, wet_trail01, primary_cycle01).
vec3 eval_beach_swash(vec2 q_xz, float t) {
	float along = mv_fast_sin(q_xz.x * 0.13 + q_xz.y * 0.11) * 0.26
		+ mv_fast_sin(q_xz.x * 0.29 - q_xz.y * 0.24 + 1.3) * 0.11;
	float cyc1 = fract(t * 0.20 + along);
	float cyc2 = fract(cyc1 + 0.50);

	// Asymmetric physical swash: brisk energetic surge up the sloped beach -> brief frothy apex -> graceful lacy recession!
	float s1 = 0.0;
	if (cyc1 < 0.34) {
		s1 = sin((cyc1 / 0.34) * 1.5707963);
	} else if (cyc1 < 0.45) {
		s1 = 1.0 - 0.05 * ((cyc1 - 0.34) / 0.11);
	} else {
		float r1 = (cyc1 - 0.45) / 0.55;
		s1 = 0.95 * (1.0 - r1) * (1.0 - r1 * 0.32);
	}
	float s2 = 0.0;
	if (cyc2 < 0.34) {
		s2 = sin((cyc2 / 0.34) * 1.5707963);
	} else {
		float r2 = (cyc2 - 0.34) / 0.66;
		s2 = (1.0 - r2) * (1.0 - r2 * 0.35);
	}
	float surge = max(s1, s2 * 0.46);

	// Wet-sand memory lags behind peak run-up so darkening lingers on the sand after each receding wave
	float wet_c = fract(cyc1 - 0.14);
	float wet_trail = (wet_c < 0.48) ? smoothstep(0.0, 0.20, wet_c) : (1.0 - smoothstep(0.48, 1.0, wet_c) * 0.72);
	return vec3(clamp(surge, 0.0, 1.0), clamp(max(surge, wet_trail * 0.92), 0.0, 1.0), cyc1);
}

// Sine-free FP16-safe hash (avoids mobile WebGL2 mediump sin(127.1*n)*43758 overflow & eliminates 32-64 sin()/px!)
float mv_hash1(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

// Non-periodic smooth 1D terrain octave (irregular hillside & forest-crown contour — never circular, never spiky!)
float mv_noise1(float x, float seed) {
	float i = floor(x);
	float f = fract(x);
	float u = f * f * (3.0 - 2.0 * f);
	return mix(mv_hash1(i + seed * 57.0), mv_hash1(i + 1.0 + seed * 57.0), u);
}

// Broad weathered mountain massif with a blunt rocky crest & asymmetric flanks (no geometric domes, no pointy shark-fins!)
float alpine_massif_1d(float u, float center, float w_neg, float w_pos, float h) {
	float d = u - center;
	float t = (d < 0.0) ? (-d / w_neg) : (d / w_pos);
	float base = clamp((1.0 - t) / 0.74, 0.0, 1.0);
	float ease = base * base * (3.0 - 2.0 * base);
	return mix(base, ease, 0.55) * h;
}

// Natural 4-octave irregular forested mountain-ridge silhouette (broad shoulders + rocky outcrops + pine treeline clusters)
// Tightly bounded early-reject / early-accept avoids all 4 noise octaves unless ray_y sits near the silhouette crest band!
float alpine_ridge_over(float u, float seed, float base_h, float ray_y) {
	if (base_h <= 0.5) {
		return -10.0;
	}
	// Sum of half-amplitudes: (16.5 + 10.5 + 5.2 + 2.2) * 0.5 = 17.2m
	if (base_h + 17.3 < ray_y - 0.10) {
		return -10.0;
	}
	if (base_h - 17.3 > ray_y + 0.10) {
		return 1.0;
	}
	float shoulder = (mv_noise1(u * 0.044, seed) - 0.5) * 16.5;
	float outcrop  = (mv_noise1(u * 0.105 + 7.3, seed + 3.1) - 0.5) * 10.5;
	float grove    = (mv_noise1(u * 0.235 - 4.1, seed + 8.7) - 0.5) * 5.2;
	float crown    = (mv_noise1(u * 0.490 + 2.9, seed + 14.3) - 0.5) * 2.2;
	float flank_w  = smoothstep(1.0, 10.0, base_h);
	float ridge_h  = max(0.0, base_h + (shoulder + outcrop + grove + crown) * flank_w);
	return ridge_h - ray_y;
}

// Exact organic forested mountain-ridge silhouette profiles encircling Lake District's valley
// Placed cleanly behind the outer horizon pine forest (±126m/±146m, +112m/+130m) so NO straight shadow cutoff ever enters border camera views!
float lake_west_ridge_over(float z, bool back_layer, float ray_y) {
	if (ray_y > (back_layer ? 116.0 : 98.0)) {
		return -10.0;
	}
	float h = 0.0;
	if (!back_layer) {
		h = max(h, alpine_massif_1d(z, -60.0, 34.0, 30.0, 72.0));
		h = max(h, alpine_massif_1d(z, -8.0,  30.0, 36.0, 78.0));
		h = max(h, alpine_massif_1d(z,  42.0, 34.0, 28.0, 80.0));
		h = max(h, alpine_massif_1d(z,  90.0, 30.0, 32.0, 74.0));
		return alpine_ridge_over(z, 1.1, h, ray_y);
	}
	h = max(h, alpine_massif_1d(z, -34.0, 36.0, 42.0, 92.0));
	h = max(h, alpine_massif_1d(z,  22.0, 32.0, 40.0, 98.0));
	h = max(h, alpine_massif_1d(z,  72.0, 38.0, 32.0, 94.0));
	return alpine_ridge_over(z, 2.3, h, ray_y);
}

float lake_east_ridge_over(float z, bool back_layer, float ray_y) {
	if (ray_y > (back_layer ? 122.0 : 106.0)) {
		return -10.0;
	}
	float h = 0.0;
	if (!back_layer) {
		h = max(h, alpine_massif_1d(z, -54.0, 32.0, 34.0, 76.0));
		h = max(h, alpine_massif_1d(z, -4.0,  36.0, 28.0, 84.0));
		h = max(h, alpine_massif_1d(z,  46.0, 30.0, 36.0, 88.0));
		h = max(h, alpine_massif_1d(z,  92.0, 34.0, 30.0, 82.0));
		return alpine_ridge_over(z, 3.7, h, ray_y);
	}
	h = max(h, alpine_massif_1d(z, -28.0, 40.0, 34.0, 98.0));
	h = max(h, alpine_massif_1d(z,  26.0, 38.0, 32.0, 104.0));
	h = max(h, alpine_massif_1d(z,  76.0, 32.0, 38.0, 100.0));
	return alpine_ridge_over(z, 4.9, h, ray_y);
}

float lake_south_ridge_over(float x, bool back_layer, float ray_y) {
	if (ray_y > (back_layer ? 110.0 : 98.0)) {
		return -10.0;
	}
	float h = 0.0;
	if (!back_layer) {
		// SW & SE fjord massifs with gentler undulating hillsides framing the sunlit central ferry pass (x in [-20, +20] open!)
		h = max(h, alpine_massif_1d(x, -96.0, 32.0, 36.0, 76.0));
		h = max(h, alpine_massif_1d(x, -50.0, 36.0, 28.0, 72.0));
		h = max(h, alpine_massif_1d(x,  48.0, 28.0, 34.0, 74.0));
		h = max(h, alpine_massif_1d(x,  94.0, 36.0, 32.0, 80.0));
		return alpine_ridge_over(x, 6.2, h, ray_y);
	}
	h = max(h, alpine_massif_1d(x, -76.0, 40.0, 36.0, 90.0));
	h = max(h, alpine_massif_1d(x, -42.0, 26.0, 22.0, 74.0));
	h = max(h, alpine_massif_1d(x,  44.0, 24.0, 28.0, 78.0));
	h = max(h, alpine_massif_1d(x,  78.0, 34.0, 40.0, 92.0));
	return alpine_ridge_over(x, 7.8, h, ray_y);
}

// Analytical multi-layer ridge-plane intersection casting crisp, organic forested mountain shadows (0.0 cost elsewhere!).
float valley_mountain_shadow(vec3 world_pos) {
	float str = mv_lake_shadow.w;
	if (str <= 0.005) {
		return 0.0;
	}
	vec3 sdir = normalize(vec3(mv_lake_shadow.x, max(mv_lake_shadow.y, 0.14), mv_lake_shadow.z));
	vec3 qpos = vec3((floor(world_pos.x * 16.0) + 0.5) * 0.0625, world_pos.y, (floor(world_pos.z * 8.0) + 0.5) * 0.125);
	float max_over = -10.0;

	// 1. West sierra (active whenever sun is in western sky; planes sit beyond outer horizon pines!)
	if (sdir.x < -0.025) {
		float inv_sx = 1.0 / sdir.x;
		if (qpos.x > -126.0) {
			float t1 = (-126.0 - qpos.x) * inv_sx;
			float rz1 = qpos.z + sdir.z * t1;
			if (rz1 > -130.0 && rz1 < 135.0) {
				max_over = max(max_over, lake_west_ridge_over(rz1, false, qpos.y + sdir.y * t1));
				if (max_over >= 0.08) return str;
			}
		}
		if (qpos.x > -146.0) {
			float t2 = (-146.0 - qpos.x) * inv_sx;
			float rz2 = qpos.z + sdir.z * t2;
			if (rz2 > -135.0 && rz2 < 140.0) {
				max_over = max(max_over, lake_west_ridge_over(rz2, true, qpos.y + sdir.y * t2));
				if (max_over >= 0.08) return str;
			}
		}
	}

	// 2. East massif (active whenever sun is in eastern sky; planes sit beyond outer horizon pines!)
	if (sdir.x > 0.025) {
		float inv_sx = 1.0 / sdir.x;
		if (qpos.x < 126.0) {
			float t1 = (126.0 - qpos.x) * inv_sx;
			float rz1 = qpos.z + sdir.z * t1;
			if (rz1 > -130.0 && rz1 < 135.0) {
				max_over = max(max_over, lake_east_ridge_over(rz1, false, qpos.y + sdir.y * t1));
				if (max_over >= 0.08) return str;
			}
		}
		if (qpos.x < 146.0) {
			float t2 = (146.0 - qpos.x) * inv_sx;
			float rz2 = qpos.z + sdir.z * t2;
			if (rz2 > -135.0 && rz2 < 140.0) {
				max_over = max(max_over, lake_east_ridge_over(rz2, true, qpos.y + sdir.y * t2));
				if (max_over >= 0.08) return str;
			}
		}
	}

	// 3. South fjord flanking massifs (active across daytime since southern sun sweeps SW -> S -> SE)
	if (sdir.z > 0.025) {
		float inv_sz = 1.0 / sdir.z;
		if (qpos.z < 112.0) {
			float t1 = (112.0 - qpos.z) * inv_sz;
			float rx1 = qpos.x + sdir.x * t1;
			if (rx1 > -140.0 && rx1 < 140.0) {
				max_over = max(max_over, lake_south_ridge_over(rx1, false, qpos.y + sdir.y * t1));
				if (max_over >= 0.08) return str;
			}
		}
		if (qpos.z < 130.0) {
			float t2 = (130.0 - qpos.z) * inv_sz;
			float rx2 = qpos.x + sdir.x * t2;
			if (rx2 > -145.0 && rx2 < 145.0) {
				max_over = max(max_over, lake_south_ridge_over(rx2, true, qpos.y + sdir.y * t2));
			}
		}
	}

	// Crisp pixel-art shadow cutoff (zero soft blurred gradient halo!)
	return smoothstep(-0.08, 0.08, max_over) * str;
}
