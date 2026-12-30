shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley Nintendo Edition · Optimized Water Shader + Interactive Player Stone/Bobber 3D Ripples
// Skips deep-water Voronoi foamBubbleWalls() and deep-water rain-ripple bank_distance() texelFetches,
// and renders live concentric 3D pixel water ripples when clicking water or casting a fishing line!

uniform vec3 water_foam : source_color = vec3(0.955, 0.980, 0.965);
uniform vec3 water_shallow : source_color = vec3(0.545, 0.825, 0.925);
uniform vec3 water_mid : source_color = vec3(0.285, 0.635, 0.815);
uniform vec3 water_deep : source_color = vec3(0.145, 0.475, 0.645);

uniform vec3 night_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float time_shade_bias = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float rainbow_mix : hint_range(0.0, 1.0) = 0.0;
uniform float meteor_mix : hint_range(0.0, 1.0) = 0.0;
uniform float tide_level = 0.0;
uniform float moon_glow_mix = 0.0;
uniform bool lake_mode = false;
uniform bool lake_lily_enabled = false;

// Interactive toybox water ripples (xy = world_xz, z = progress 0..1, w = max_radius_m)
uniform int player_ripple_count = 0;
uniform vec4 player_ripples[4];

// M5 Diving & Underwater Caustics (`gokayfem/glsl-studies` dual-layer Voronoi pixel caustics + 3-tier sea bubbles)
uniform float dive_submerge_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec4 dive_splash_ring = vec4(0.0, 0.0, 1.0, 1.35);
uniform int dive_bubble_count = 0;
uniform vec4 dive_bubbles[12]; // xy=world_xz, z=speed_tier(0=static,1=slow,2=fast), w=phase_seed

varying vec3 v_world_pos;
varying vec3 v_world_nrm;
varying vec4 v_col;
varying vec2 v_uv;
varying float v_mtn_sh;

float sq(float x) {
	return x * x;
}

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

float bayer2x2_norm(ivec2 sp) {
	int idx = (sp.x & 1) + ((sp.y & 1) << 1);
	if (idx == 0) return -0.375;
	if (idx == 3) return -0.125;
	if (idx == 1) return  0.125;
	return 0.375;
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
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

// `gokayfem/glsl-studies` inspired 2x2 domain-warped dual Voronoi pixel caustics web
float voronoiCaustic2x2(vec2 p, float t) {
	vec2 n = floor(p);
	vec2 f = p - n;
	vec2 quad = step(vec2(0.5), f) - 1.0;
	float d1 = 4.0;
	float d2 = 4.0;
	for (int j = 0; j <= 1; j++) {
		for (int i = 0; i <= 1; i++) {
			vec2 off = quad + vec2(float(i), float(j));
			vec2 h = hash22(n + off);
			vec2 pt = off + 0.5 + 0.38 * sin(t * 1.15 + 6.2831853 * h);
			vec2 dv = pt - f;
			float d = dot(dv, dv);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else {
				d2 = min(d2, d);
			}
		}
	}
	float ridge = sqrt(max(d2, 0.0)) - sqrt(max(d1, 0.0));
	return 1.0 - smoothstep(0.035, 0.21, ridge);
}

float evalPixelVoronoiCaustics(vec2 bed_px, vec2 slope_v, float t, float submerge_w) {
	vec2 uv_a = (bed_px + slope_v * 3.2) * 0.082 + vec2(t * 0.13, -t * 0.08);
	vec2 uv_b = (bed_px * vec2(0.92, -1.04) - slope_v * 2.4) * 0.112 + vec2(-t * 0.10, t * 0.12);
	float ca = voronoiCaustic2x2(uv_a, t);
	float cb = voronoiCaustic2x2(uv_b, t * 0.86 + 2.17);
	float web = max(ca * 0.78, cb * 0.62) + ca * cb * 0.46;
	return (step(0.46, web) * 0.46 + step(0.76, web) * 0.54) * mix(1.0, 1.48, submerge_w);
}

float foamBubbleWalls(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = p - cell;
	float d1 = 4.0;
	float d2 = 4.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 id = vec2(float(i), float(j));
			vec2 q = id + 0.15 + 0.70 * hash22(cell + id) - f;
			float d = dot(q, q);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else {
				d2 = min(d2, d);
			}
		}
	}
	return sqrt(max(d2, 0.0)) - sqrt(max(d1, 0.0));
}

uniform vec4 fish_lanes[4];
uniform int lane_count = 0;
uniform vec4 crowns[8];
uniform int crown_count = 0;
uniform bool autumn_pond = false;
uniform bool chamfer_banks = false;
uniform float chamfer_cut_m = 0.78;
uniform float fillet_cut_m = 0.72;
uniform sampler2D land_cells : filter_nearest, repeat_disable;
uniform sampler2D water_depth_tex : filter_linear, repeat_disable;
uniform bool has_water_depth_tex = false;
uniform sampler2D water_bank_mask_tex : filter_nearest, repeat_disable;
uniform bool has_water_bank_mask_tex = false;
uniform vec2 land_origin;
uniform float land_step = 2.0;
uniform float land_surf_step = 28.0;

vec4 fetch_land_clamped(ivec2 cell, ivec2 extent) {
	ivec2 clamped = clamp(cell, ivec2(0), max(extent - ivec2(1), ivec2(0)));
	return texelFetch(land_cells, clamped, 0);
}

bool solid_bank_ext(ivec2 cell, ivec2 extent) {
	return fetch_land_clamped(cell, extent).g < 0.5;
}

bool raw_is_beach(vec4 raw) {
	if (raw.g >= 0.5) return false;
	int surf = int(round(raw.r * 255.0 / max(land_surf_step, 1.0)));
	return surf == 5;
}

bool is_beach_cell_ext(ivec2 cell, ivec2 extent) {
	if (any(lessThan(cell, ivec2(0))) || any(greaterThanEqual(cell, extent))) return false;
	return raw_is_beach(texelFetch(land_cells, cell, 0));
}

bool is_drop_near_bank(vec2 xz, ivec2 extent) {
	vec2 grid = (xz - land_origin) / land_step;
	ivec2 c = ivec2(floor(grid));
	if (has_water_bank_mask_tex) {
		ivec2 cc = clamp(c, ivec2(0), max(extent - ivec2(1), ivec2(0)));
		vec4 mk = texelFetch(water_bank_mask_tex, cc, 0);
		int cf = int(round(mk.b * 255.0));
		if ((cf & 1) != 0) return true;
		int sm = int(round(mk.r * 255.0));
		if (sm == 0) return false;
		vec2 f = fract(grid);
		if (f.x < 0.14 && (sm & 1) != 0) return true;
		if (f.x > 0.86 && (sm & 2) != 0) return true;
		if (f.y < 0.14 && (sm & 4) != 0) return true;
		if (f.y > 0.86 && (sm & 8) != 0) return true;
		return false;
	}
	if (solid_bank_ext(c, extent)) return true;
	vec2 f = fract(grid);
	if (f.x < 0.14 && solid_bank_ext(c + ivec2(-1, 0), extent)) return true;
	if (f.x > 0.86 && solid_bank_ext(c + ivec2( 1, 0), extent)) return true;
	if (f.y < 0.14 && solid_bank_ext(c + ivec2( 0,-1), extent)) return true;
	if (f.y > 0.86 && solid_bank_ext(c + ivec2( 0, 1), extent)) return true;
	return false;
}

float _dist_to_chamfered_quad(vec2 aq, float c_u) {
	float cut = max(0.0, 0.5 - c_u);
	float d_top = length(aq - vec2(clamp(aq.x, 0.0, cut), 0.5));
	float d_right = length(aq - vec2(0.5, clamp(aq.y, 0.0, cut)));
	float t = clamp(((aq.x - cut) - (aq.y - 0.5)) / max(2.0 * c_u, 0.001), 0.0, 1.0);
	vec2 p_diag = mix(vec2(cut, 0.5), vec2(0.5, cut), t);
	float d_diag = length(aq - p_diag);
	return min(min(d_top, d_right), d_diag);
}

float smin_surf(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / max(k, 0.001), 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

float bank_distance(vec2 xz, ivec2 extent) {
	vec2 grid = (xz - land_origin) / land_step;
	float step_px = land_step * 16.0;
	// O(1) open-water early-out: water_depth_tex stores d_tiles / 10.0 (max plunge-adjacent boosted value is 1.414 + 2.2 = 3.614 -> 0.361)
	if (has_water_depth_tex) {
		vec2 cell_dims = max(vec2(extent), vec2(1.0));
		if (grid.x < -1.5 || grid.y < -1.5 || grid.x > cell_dims.x + 1.5 || grid.y > cell_dims.y + 1.5) {
			return step_px;
		}
		float raw_d = textureLod(water_depth_tex, clamp(grid / cell_dims, vec2(0.0), vec2(1.0)), 0.0).r;
		if (raw_d > 0.38) {
			return step_px;
		}
	}

	ivec2 c = ivec2(floor(grid));
	vec2 f = fract(grid) - 0.5;
	float c_u = clamp(chamfer_cut_m / max(land_step, 0.001), 0.0, 0.49);
	float f_u = clamp(fillet_cut_m / max(land_step, 0.001), 0.0, 0.49);

	bool c_in = !any(lessThan(c, ivec2(0))) && !any(greaterThanEqual(c, extent));
	vec4 raw_c = fetch_land_clamped(c, extent);
	if (raw_c.g < 0.5) {
		if (c_in && raw_is_beach(raw_c)) {
			// Ocean swash apron overlapping a sloped coastal beach cell -> smooth continuous negative shore distance
			bool w_w = !solid_bank_ext(c + ivec2(-1, 0), extent);
			bool w_e = !solid_bank_ext(c + ivec2(1, 0), extent);
			bool w_n = !solid_bank_ext(c + ivec2(0, -1), extent);
			bool w_s = !solid_bank_ext(c + ivec2(0, 1), extent);
			float dx_w = w_w ? (0.5 + f.x) : 2.0;
			float dx_e = w_e ? (0.5 - f.x) : 2.0;
			float dz_n = w_n ? (0.5 + f.y) : 2.0;
			float dz_s = w_s ? (0.5 - f.y) : 2.0;
			float in_beach_d = smin_surf(min(dx_w, dx_e), min(dz_n, dz_s), 0.36);
			if (!solid_bank_ext(c + ivec2(-1, -1), extent)) in_beach_d = min(in_beach_d, length(vec2(0.5 + f.x, 0.5 + f.y)));
			if (!solid_bank_ext(c + ivec2(1, -1), extent))  in_beach_d = min(in_beach_d, length(vec2(0.5 - f.x, 0.5 + f.y)));
			if (!solid_bank_ext(c + ivec2(-1, 1), extent))  in_beach_d = min(in_beach_d, length(vec2(0.5 + f.x, 0.5 - f.y)));
			if (!solid_bank_ext(c + ivec2(1, 1), extent))   in_beach_d = min(in_beach_d, length(vec2(0.5 - f.x, 0.5 - f.y)));
			if (in_beach_d < 1.9) {
				return -max(in_beach_d, 0.0) * step_px;
			}
		}
		if (chamfer_banks) {
			// Water triangle filling a 45-degree chamfered peninsula corner: matches exterior chamfer distance with 0 jump!
			float d_ch = max(0.0, ((abs(f.x) + abs(f.y)) - (1.0 - c_u)) * 0.70710678);
			return d_ch * step_px;
		}
		return 0.0;
	}

	// Cache 4 cardinal neighbors once (reused for both 3x3 Euclidean bank distance and concave beach/grass fillets!)
	vec4 raw_w = fetch_land_clamped(c + ivec2(-1,  0), extent);
	vec4 raw_e = fetch_land_clamped(c + ivec2( 1,  0), extent);
	vec4 raw_n = fetch_land_clamped(c + ivec2( 0, -1), extent);
	vec4 raw_s = fetch_land_clamped(c + ivec2( 0,  1), extent);
	bool sol_w = raw_w.g < 0.5;
	bool sol_e = raw_e.g < 0.5;
	bool sol_n = raw_n.g < 0.5;
	bool sol_s = raw_s.g < 0.5;
	bool b_w = (c.x - 1 >= 0 && c.x - 1 < extent.x && c.y >= 0 && c.y < extent.y) && raw_is_beach(raw_w);
	bool b_e = (c.x + 1 >= 0 && c.x + 1 < extent.x && c.y >= 0 && c.y < extent.y) && raw_is_beach(raw_e);
	bool b_n = (c.x >= 0 && c.x < extent.x && c.y - 1 >= 0 && c.y - 1 < extent.y) && raw_is_beach(raw_n);
	bool b_s = (c.x >= 0 && c.x < extent.x && c.y + 1 >= 0 && c.y + 1 < extent.y) && raw_is_beach(raw_s);

	// Continuous 3x3 Euclidean bank distance (capped cleanly at 1.0 tile = step_px -> guaranteed C0 continuous across ALL cell edges & midlines!)
	float min_d = 1.0;
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			if (dx == 0 && dy == 0) continue;
			ivec2 nb = c + ivec2(dx, dy);
			bool nb_solid = false;
			bool nb_beach = false;
			if (dy == 0 && dx == -1) { nb_solid = sol_w; nb_beach = b_w; }
			else if (dy == 0 && dx == 1) { nb_solid = sol_e; nb_beach = b_e; }
			else if (dx == 0 && dy == -1) { nb_solid = sol_n; nb_beach = b_n; }
			else if (dx == 0 && dy == 1) { nb_solid = sol_s; nb_beach = b_s; }
			else {
				vec4 r_nb = fetch_land_clamped(nb, extent);
				nb_solid = r_nb.g < 0.5;
				if (nb_solid && !any(lessThan(nb, ivec2(0))) && !any(greaterThanEqual(nb, extent))) {
					nb_beach = raw_is_beach(r_nb);
				}
			}
			if (!nb_solid) continue;
			vec2 q = grid - (vec2(nb) + 0.5);
			vec2 aq = abs(q);
			float bd = length(max(aq - vec2(0.5), vec2(0.0)));
			if (chamfer_banks && !nb_beach) {
				int sx = (q.x >= 0.0) ? 1 : -1;
				int sz = (q.y >= 0.0) ? 1 : -1;
				if (!solid_bank_ext(nb + ivec2(sx, 0), extent) && !solid_bank_ext(nb + ivec2(0, sz), extent)) {
					bd = _dist_to_chamfered_quad(aq, c_u);
				}
			}
			min_d = min(min_d, bd);
		}
	}

	if (chamfer_banks) {
		// Smooth concave coastal beach cove corners so ocean surf waves round gently instead of sharp 90-degree L-angles!
		float d_w = 0.5 + f.x;
		float d_e = 0.5 - f.x;
		float d_n = 0.5 + f.y;
		float d_s = 0.5 - f.y;
		if ((b_w || b_e) && (b_n || b_s)) {
			float bx = min(b_w ? d_w : 2.0, b_e ? d_e : 2.0);
			float bz = min(b_n ? d_n : 2.0, b_s ? d_s : 2.0);
			min_d = min(min_d, max(0.0, smin_surf(bx, bz, 0.42)));
		}
		// Inner 45-degree concave grass fillets inside this water cell (matches _emit_water_cell)
		bool s_w = sol_w && !b_w;
		bool s_e = sol_e && !b_e;
		bool s_n = sol_n && !b_n;
		bool s_s = sol_s && !b_s;
		if (s_n && s_w) {
			if (d_w + d_n <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_w - d_n + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_w, d_n) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
		if (s_n && s_e) {
			if (d_e + d_n <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_e - d_n + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_e, d_n) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
		if (s_s && s_e) {
			if (d_e + d_s <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_e - d_s + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_e, d_s) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
		if (s_s && s_w) {
			if (d_w + d_s <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_w - d_s + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_w, d_s) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
	}

	return min_d * step_px;
}

float bank_distance_fast(vec2 xz, ivec2 extent, out bool out_in_beach) {
	// 1-fetch coastal bank distance via packed 112x96 RGBA8 water_bank_mask_tex (bit-exact parity with 21-27 fetch path).
	vec2 grid = (xz - land_origin) / land_step;
	float step_px = land_step * 16.0;
	ivec2 c = ivec2(floor(grid));
	bool c_in = !any(lessThan(c, ivec2(0))) && !any(greaterThanEqual(c, extent));
	if (!c_in) {
		out_in_beach = false;
		if (c.x < -1 || c.y < -1 || c.x > extent.x || c.y > extent.y) {
			return step_px;
		}
		return bank_distance(xz, extent);
	}
	vec4 mk = texelFetch(water_bank_mask_tex, c, 0);
	int sm = int(round(mk.r * 255.0));
	int bm = int(round(mk.g * 255.0));
	int cf = int(round(mk.b * 255.0));
	bool c_solid = (cf & 1) != 0;
	out_in_beach = (cf & 2) != 0;
	if ((cf & 4) != 0) {
		return step_px;
	}
	vec2 f = fract(grid) - 0.5;
	float c_u = clamp(chamfer_cut_m / max(land_step, 0.001), 0.0, 0.49);
	float f_u = clamp(fillet_cut_m / max(land_step, 0.001), 0.0, 0.49);
	bool sol_w = (sm & 1) != 0;
	bool sol_e = (sm & 2) != 0;
	bool sol_n = (sm & 4) != 0;
	bool sol_s = (sm & 8) != 0;
	bool sol_nw = (sm & 16) != 0;
	bool sol_ne = (sm & 32) != 0;
	bool sol_sw = (sm & 64) != 0;
	bool sol_se = (sm & 128) != 0;

	if (c_solid) {
		if (out_in_beach) {
			float dx_w = (!sol_w) ? (0.5 + f.x) : 2.0;
			float dx_e = (!sol_e) ? (0.5 - f.x) : 2.0;
			float dz_n = (!sol_n) ? (0.5 + f.y) : 2.0;
			float dz_s = (!sol_s) ? (0.5 - f.y) : 2.0;
			float in_beach_d = smin_surf(min(dx_w, dx_e), min(dz_n, dz_s), 0.36);
			if (!sol_nw) in_beach_d = min(in_beach_d, length(vec2(0.5 + f.x, 0.5 + f.y)));
			if (!sol_ne) in_beach_d = min(in_beach_d, length(vec2(0.5 - f.x, 0.5 + f.y)));
			if (!sol_sw) in_beach_d = min(in_beach_d, length(vec2(0.5 + f.x, 0.5 - f.y)));
			if (!sol_se) in_beach_d = min(in_beach_d, length(vec2(0.5 - f.x, 0.5 - f.y)));
			if (in_beach_d < 1.9) {
				return -max(in_beach_d, 0.0) * step_px;
			}
		}
		if (chamfer_banks) {
			float d_ch = max(0.0, ((abs(f.x) + abs(f.y)) - (1.0 - c_u)) * 0.70710678);
			return d_ch * step_px;
		}
		return 0.0;
	}

	bool b_w = (bm & 1) != 0;
	bool b_e = (bm & 2) != 0;
	bool b_n = (bm & 4) != 0;
	bool b_s = (bm & 8) != 0;
	float min_d = 1.0;

	// 4 cardinal neighbors (all chamfer-corner tests resolve strictly inside the 8-bit solid mask sm!)
	if (sol_w) {
		vec2 aq = vec2(f.x + 1.0, abs(f.y));
		float bd = f.x + 0.5;
		if (chamfer_banks && !b_w && !((f.y >= 0.0) ? sol_sw : sol_nw)) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}
	if (sol_e) {
		vec2 aq = vec2(1.0 - f.x, abs(f.y));
		float bd = 0.5 - f.x;
		if (chamfer_banks && !b_e && !((f.y >= 0.0) ? sol_se : sol_ne)) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}
	if (sol_n) {
		vec2 aq = vec2(abs(f.x), f.y + 1.0);
		float bd = f.y + 0.5;
		if (chamfer_banks && !b_n && !((f.x >= 0.0) ? sol_ne : sol_nw)) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}
	if (sol_s) {
		vec2 aq = vec2(abs(f.x), 1.0 - f.y);
		float bd = 0.5 - f.y;
		if (chamfer_banks && !b_s && !((f.x >= 0.0) ? sol_se : sol_sw)) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}
	// 4 diagonal neighbors
	if (sol_nw) {
		vec2 aq = vec2(f.x + 1.0, f.y + 1.0);
		float bd = length(vec2(f.x + 0.5, f.y + 0.5));
		if (chamfer_banks && ((bm & 16) == 0) && !sol_n && !sol_w) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}
	if (sol_ne) {
		vec2 aq = vec2(1.0 - f.x, f.y + 1.0);
		float bd = length(vec2(0.5 - f.x, f.y + 0.5));
		if (chamfer_banks && ((bm & 32) == 0) && !sol_n && !sol_e) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}
	if (sol_sw) {
		vec2 aq = vec2(f.x + 1.0, 1.0 - f.y);
		float bd = length(vec2(f.x + 0.5, 0.5 - f.y));
		if (chamfer_banks && ((bm & 64) == 0) && !sol_s && !sol_w) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}
	if (sol_se) {
		vec2 aq = vec2(1.0 - f.x, 1.0 - f.y);
		float bd = length(vec2(0.5 - f.x, 0.5 - f.y));
		if (chamfer_banks && ((bm & 128) == 0) && !sol_s && !sol_e) bd = _dist_to_chamfered_quad(aq, c_u);
		min_d = min(min_d, bd);
	}

	if (chamfer_banks) {
		float d_w = 0.5 + f.x;
		float d_e = 0.5 - f.x;
		float d_n = 0.5 + f.y;
		float d_s = 0.5 - f.y;
		if ((b_w || b_e) && (b_n || b_s)) {
			float bx = min(b_w ? d_w : 2.0, b_e ? d_e : 2.0);
			float bz = min(b_n ? d_n : 2.0, b_s ? d_s : 2.0);
			min_d = min(min_d, max(0.0, smin_surf(bx, bz, 0.42)));
		}
		bool s_w = sol_w && !b_w;
		bool s_e = sol_e && !b_e;
		bool s_n = sol_n && !b_n;
		bool s_s = sol_s && !b_s;
		if (s_n && s_w) {
			if (d_w + d_n <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_w - d_n + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_w, d_n) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
		if (s_n && s_e) {
			if (d_e + d_n <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_e - d_n + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_e, d_n) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
		if (s_s && s_e) {
			if (d_e + d_s <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_e - d_s + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_e, d_s) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
		if (s_s && s_w) {
			if (d_w + d_s <= f_u) min_d = 0.0;
			else {
				float tf = clamp((d_w - d_s + f_u) / max(2.0 * f_u, 0.001), 0.0, 1.0);
				min_d = min(min_d, length(vec2(d_w, d_s) - vec2(f_u * tf, f_u * (1.0 - tf))));
			}
		}
	}
	return min_d * step_px;
}

vec2 evalWaterRainRipples(vec2 world_xz, float rain_amt, float shore_px, float t_sec, ivec2 extent) {
	if (rain_amt <= 0.004 || shore_px <= 0.85) {
		return vec2(0.0);
	}
	vec2 q_xz = (floor(world_xz * 16.0) + 0.5) / 16.0;
	float shore_gate = smoothstep(0.85, 3.10, shore_px);
	float master_fade = smoothstep(0.0, 0.11, rain_amt) * shore_gate;
	float hi = 0.0;
	float tr = 0.0;
	bool deep_open_water = (shore_px > 29.0);

	for (int layer = 0; layer < 2; layer++) {
		float cell_m = (layer == 0) ? 1.12 : 1.56;
		vec2 layer_off = (layer == 0) ? vec2(0.0, 0.0) : vec2(0.59, 0.41);
		vec2 base_cid = floor((q_xz + layer_off) / cell_m);
		float active_prob = clamp(rain_amt * ((layer == 0) ? 0.92 : 0.78), 0.0, 0.94);

		for (int dy = -1; dy <= 1; dy++) {
			for (int dx = -1; dx <= 1; dx++) {
				vec2 cid = base_cid + vec2(float(dx), float(dy));
				vec2 h_cell = hash22(cid + float(layer) * 37.1);
				float rate = mix(0.82, 1.36, h_cell.x) * mix(0.86, 1.15, rain_amt);
				float timeline = t_sec * rate + h_cell.y * 7.0;
				float epoch = floor(timeline);
				float ph = fract(timeline);

				float spawn_p = hash21(cid * 1.37 + vec2(epoch * 13.7, float(layer) * 29.3));
				if (spawn_p >= active_prob) {
					continue;
				}
				vec2 jitter = 0.18 + 0.64 * hash22(cid + vec2(epoch * 5.9, float(layer) * 11.3));
				vec2 drop_xz = (cid + jitter) * cell_m - layer_off;
				float max_r = mix(0.38, 0.62, fract(spawn_p * 7.13)) * mix(0.78, 1.05, rain_amt);
				float cur_r = mix(0.045, max_r, pow(max(ph, 1e-5), 0.76));
				vec2 dv = q_xz - drop_xz;
				float r2 = dot(dv, dv);
				float lim = cur_r + 0.095;
				if (r2 > lim * lim) {
					continue;
				}
				if (!deep_open_water && is_drop_near_bank(drop_xz, extent)) {
					continue;
				}
				float r = sqrt(r2);
				float env = (1.0 - ph);
				env *= env;
				float outer_ring = (1.0 - smoothstep(0.022, 0.068, abs(r - cur_r))) * env;
				float trough_ring = (1.0 - smoothstep(0.022, 0.068, abs(r - max(0.0, cur_r - 0.066)))) * env * 0.68;
				float inner_ring = 0.0;
				if (ph > 0.20) {
					float inner_r = cur_r * 0.54;
					inner_ring = (1.0 - smoothstep(0.020, 0.062, abs(r - inner_r))) * env * 0.48;
				}
				float splash = 0.0;
				if (ph < 0.10) {
					splash = (1.0 - smoothstep(0.018, 0.066, r)) * (1.0 - ph * 9.5) * 0.96;
				}
				hi = max(hi, max(outer_ring + inner_ring, splash));
				tr = max(tr, trough_ring);
			}
		}
	}
	return vec2(hi, tr) * master_fade;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_col = COLOR;
	v_uv = UV;
}

void fragment() {
	vec3 col = water_mid;
	float dusk_approx = clamp(time_shade_bias * 1.4, 0.0, 1.0) * (1.0 - clamp((time_shade_bias - 0.55) * 2.0, 0.0, 1.0));
	float night_approx = clamp((time_shade_bias - 0.55) * 1.8, 0.0, 1.0);
	ivec2 land_ext = textureSize(land_cells, 0);
	bool in_mtn_bounds = (abs(v_world_pos.x) < 126.0 && abs(v_world_pos.z) < 116.0);
	v_mtn_sh = in_mtn_bounds ? valley_mountain_shadow(v_world_pos) : 0.0;

	if (v_col.r >= 0.5) {
		// M7 glsl-studies pixel-quantized multi-speed waterfall curtain + Voronoi plunge pool apron
		vec2 grid_res = (v_col.r > 0.88) ? vec2(32.0, 24.0) : vec2(32.0, 12.0);
		vec2 puv = (floor(v_uv * grid_res) + 0.5) / grid_res;
		// Quantization-safe 2-bit integer decoding for join_code = (join_l ? 0.5 : 0.0) + (join_r ? 0.25 : 0.0)
		// Immune to uint8 0.5 -> 127/255 = 0.498 wrap bug in fract(v_col.b * 2.0)!
		int join_bits = int(round(v_col.b * 4.0));
		bool join_l = (join_bits & 2) != 0;
		bool join_r = (join_bits & 1) != 0;

		if (v_col.r <= 0.88) {
			float apron_t = clamp((v_uv.y - 0.78) / 0.22, 0.0, 1.0);
			float cells = foamBubbleWalls(vec2(puv.x * 7.5, apron_t * 3.2 - TIME * 2.4));
			float bubble_wall = 1.0 - step(0.22, cells);
			float pulse = step(0.46, fract(apron_t * 2.2 - TIME * 2.1 + vnoise(vec2(puv.x * 9.0, TIME)) * 0.35));
			float mask = clamp(bubble_wall * (1.0 - apron_t * 0.65) + (1.0 - apron_t) * 0.62 + pulse * 0.28 * (1.0 - apron_t), 0.0, 1.0);
			col = mix(water_shallow, water_foam, step(0.38, mask) * 0.55 + step(0.66, mask) * 0.45);
		} else {
			float col_id = floor(v_uv.x * 32.0);
			float h_col = hash21(vec2(col_id, 7.3));
			float h_col2 = hash21(vec2(floor(v_uv.x * 16.0), 19.1));
			float speed1 = 2.35 + h_col * 0.95;
			float speed2 = 3.10 + h_col2 * 0.70;

			float warp = (vnoise(vec2(puv.x * 10.0, puv.y * 5.0 - TIME * 2.2)) - 0.5) * 0.14;
			float streak_a = fract(puv.y * 1.15 - TIME * speed1 + h_col + warp);
			float streak_b = fract(puv.y * 1.85 - TIME * speed2 + h_col2 - warp * 0.7);

			float crest_n = vnoise(vec2(puv.x * 12.0, TIME * 3.8));
			float crest_band = (0.18 - puv.y) * 4.8 + crest_n * 0.55;

			float dist_l = join_l ? 1.0 : puv.x;
			float dist_r = join_r ? 1.0 : (1.0 - puv.x);
			float side_froth = (1.0 - smoothstep(0.02, 0.13, min(dist_l, dist_r))) * (0.65 + 0.35 * crest_n);

			float foot_t = clamp((puv.y - 0.76) / 0.24, 0.0, 1.0);
			float foot_cells = foamBubbleWalls(vec2(puv.x * 8.5, foot_t * 3.4 - TIME * 2.6));
			float foot_foam = foot_t * (0.62 + 0.38 * (1.0 - step(0.24, foot_cells)));

			vec3 wf_core    = mv_srgb_lit(vec3(0.215, 0.555, 0.745)); // #378DBE zero-black azure core
			vec3 wf_sheet   = water_shallow;
			vec3 wf_aerated = mv_srgb_lit(vec3(0.775, 0.935, 0.965)); // #C6EEF6 aerated streak
			vec3 wf_foam    = water_foam;

			col = wf_core;
			if (streak_a < 0.56) col = wf_sheet;
			if (streak_a < 0.22 || streak_b < 0.16) col = wf_aerated;
			if (crest_band > 0.62 || side_froth > 0.52 || foot_foam > 0.48) {
				col = (crest_band > 0.84 || foot_foam > 0.72) ? wf_foam : mix(wf_aerated, wf_foam, 0.65);
			}
		}
	} else {
		bool is_ocean = (v_col.g < 0.40);
		bool is_ocean_surf = is_ocean && !lake_mode;
		// Rich 5-tier jewel-toned pixel-art bathymetry palettes (mv_srgb_lit ensures exact Forward+ vs WebGL2 parity!)
		vec3 shoalCol    = mv_srgb_lit(lake_mode ? vec3(0.455, 0.745, 0.678) : vec3(0.555, 0.855, 0.862));
		vec3 eff_shallow = mv_srgb_lit(lake_mode ? vec3(0.305, 0.635, 0.595) : vec3(0.335, 0.735, 0.818));
		vec3 eff_mid     = mv_srgb_lit(lake_mode ? vec3(0.185, 0.495, 0.505) : vec3(0.198, 0.578, 0.745));
		vec3 eff_deep    = mv_srgb_lit(lake_mode ? vec3(0.112, 0.372, 0.422) : vec3(0.128, 0.442, 0.658));
		vec3 eff_abyss   = mv_srgb_lit(lake_mode ? vec3(0.074, 0.282, 0.358) : vec3(0.088, 0.332, 0.562));
		vec3 eff_foam    = lake_mode ? mv_srgb_lit(vec3(0.918, 0.968, 0.945)) : water_foam;
		// Lock water strictly to the exact 16x8 px/m world pixel grid (matches meadow_grass & 442x278 viewport 1:1!)
		vec2 wp = floor(v_world_pos.xz * vec2(16.0, 8.0)) + 0.5;
		vec2 q_xz = wp / vec2(16.0, 8.0);
		float bayer = bayer2x2_norm(ivec2(floor(wp)));
		vec2 grid_pos = (q_xz - land_origin) / land_step;
		float coastWavePx = is_ocean_surf
			? (sin(q_xz.x * 0.44 + q_xz.y * 0.32) * 1.15 + sin(q_xz.x * 1.05 - q_xz.y * 0.80 + 1.5) * 0.45)
			: ((sin(q_xz.x * 0.36 - q_xz.y * 0.29 + 0.5) * 0.30 + cos(q_xz.x * 0.22 + q_xz.y * 0.41 + 1.7) * 0.20) * 1.2);
		vec3 swash = is_ocean_surf ? eval_beach_swash(q_xz, TIME) : vec3(0.0);
		bool in_beach_tile = false;
		float baseBankPx = has_water_bank_mask_tex
			? bank_distance_fast(q_xz, land_ext, in_beach_tile)
			: bank_distance(q_xz, land_ext);
		if (!has_water_bank_mask_tex) {
			in_beach_tile = is_beach_cell_ext(ivec2(floor(grid_pos)), land_ext);
		}
		float rawBankPx = baseBankPx + coastWavePx;
		float tideShiftPx = clamp(tide_level, -1.0, 1.0) * 2.2;
		// On Ocean Island, shorePx advances smoothly landward with swash.x (0..+4.2px) + horizontal semidiurnal tide (±2.2px, WATER_SURFACE_Y invariant)!
		float shorePx = is_ocean_surf
			? (rawBankPx + 2.8 + tideShiftPx + swash.x * 4.2)
			: (in_beach_tile ? (rawBankPx + 3.2) : (rawBankPx - 0.65));

		// Pixel-snapped beach surf & river-mouth clip: landward of the crisp wave lip, reveal the real sloped wet beach mesh underneath!
		// Guarantees ZERO depth-clip stencil masks, ZERO white river-mouth bars, and smoothly beveled cove arcs!
		if ((is_ocean_surf || in_beach_tile) && shorePx < 0.0) {
			discard;
		}

		// True multi-tile bathymetry (0..20m+ from land) + organic seabed sandbars/shoals + gentle tidal swell!
		vec2 cell_dims = max(vec2(land_ext), vec2(1.0));
		vec2 out_m_v = max(max(land_origin - q_xz, q_xz - (land_origin + cell_dims * land_step)), vec2(0.0));
		float out_m_d = length(out_m_v);
		float bathy = clamp(shorePx / 32.0, 0.0, 1.0) * 0.14;
		if (has_water_depth_tex) {
			vec2 bathy_uv = clamp(grid_pos / cell_dims, vec2(0.0), vec2(1.0));
			float rawBathy = textureLod(water_depth_tex, bathy_uv, 0.0).r;
			bathy = max(bathy, rawBathy);
			if (out_m_d > 0.01) {
				bathy = clamp(bathy + smoothstep(0.0, 22.0, out_m_d) * 0.48, 0.0, 1.0);
			}
		} else {
			bathy = clamp(shorePx / (is_ocean_surf ? 26.0 : 18.0), 0.0, 1.0);
		}
		// Unified C1-continuous non-linear bathymetry curve (zero seam at river mouths! Narrow rivers reach Tier 2-3 while open sea/lake reach Tier 4!)
		float localShore = clamp(shorePx / (is_ocean_surf ? 26.0 : (lake_mode ? 22.0 : 18.0)), 0.0, 1.0);
		float bathyCurve = pow(max(clamp(bathy * (lake_mode ? 1.50 : 1.38), 0.0, 1.0), 1e-5), 0.70);
		float rawDepth = mix(localShore * 0.30, bathyCurve, smoothstep(0.12, 0.86, localShore));

		// Broad organic submerged sandbars, reefs & lake-bed shoal pools (eliminates flat uniform monochrome water!)
		float bedMacro = vnoise(q_xz * 0.105 + vec2(3.7, -5.2)) * 0.62 + vnoise(q_xz * 0.235 - vec2(8.1, 4.3)) * 0.38;
		float bedShift = (bedMacro - 0.5) * (is_ocean ? 0.36 : (lake_mode ? 0.32 : 0.26));
		float swellWave = sin(q_xz.x * 0.32 + q_xz.y * 0.44 - TIME * (lake_mode ? 0.38 : 0.58) + bedMacro * 2.4) * 0.048;
		// Subtle C1-smooth cool shade along south-facing north banks/cliffs (uses linear water_depth_tex gradient — zero grid seams!)
		float northBathy = has_water_depth_tex
			? textureLod(water_depth_tex, clamp((grid_pos + vec2(0.0, -0.85)) / cell_dims, vec2(0.0), vec2(1.0)), 0.0).r
			: bathy;
		float bankShade = (!is_ocean_surf && shorePx > 1.5 && shorePx < 16.0)
			? (clamp((bathy - northBathy) * 1.6, 0.0, 0.14) * (1.0 - smoothstep(4.0, 16.0, shorePx)))
			: 0.0;
		float depthNorm = clamp(rawDepth + bedShift * smoothstep(0.06, 0.32, localShore) + swellWave + bankShade, 0.0, 1.0);

		vec2 pW = wp * 0.095;
		float flowT = TIME * (lake_mode ? 0.58 : 0.96);
		float h0 = (sin(pW.y * 2.2 - flowT + 1.15 * vnoise(pW * 0.8 - vec2(0.0, flowT * 0.32))) * 0.55
			+ sin(pW.x * 1.8 - pW.y * 1.2 + flowT * 1.30) * 0.30
			+ sin((pW.x + pW.y) * 2.8 - flowT * 1.70) * 0.15) * (lake_mode ? 0.65 : 1.0);
		vec2 slope = vec2(cos(pW.x * 1.8 + flowT), cos(pW.y * 2.2 - flowT)) * (lake_mode ? 0.26 : 0.38);

		// Crisp 5-band pixel-art water depth ramp with clean 1-2px Bayer dither step (matches toon_palette_opaque crispness!)
		float dBand = depthNorm + bayer * 0.042 - h0 * 0.028;
		vec3 water = eff_abyss;
		if (dBand < 0.68) water = eff_deep;
		if (dBand < 0.42) water = eff_mid;
		if (dBand < 0.20) water = eff_shallow;
		if (dBand < 0.08) water = shoalCol;

		// Delicate sunlit pixel Voronoi caustics gated strictly inside shallow dry-weather branch (skips 18-cell Voronoi on >85% of pixels!)
		float mtn_sh_f = v_mtn_sh;
		if ((dBand < 0.26 || dive_submerge_mix > 0.05) && night_approx < 0.72 && rain_amount < 0.55 && mtn_sh_f < 0.65) {
			vec2 bedPos = wp - slope * (1.2 + 1.6 * depthNorm);
			float voroCaustic = evalPixelVoronoiCaustics(bedPos, slope, TIME, dive_submerge_mix);
			if (voroCaustic > 0.52) {
				vec3 caustCol = mix(shoalCol, eff_foam, 0.38);
				float caustA = mix(voroCaustic > 0.82 ? 0.17 : 0.09, voroCaustic > 0.82 ? 0.42 : 0.24, dive_submerge_mix);
				water = mix(water, caustCol, caustA * (1.0 - night_approx * 0.65) * (1.0 - mtn_sh_f * 0.85));
			}
		}

		// Authentic 1px-tall horizontal pixel-art wave crest dashes + subtle deep-water wave-trough shadow dashes
		float driftX = floor(TIME * (lake_mode ? 1.6 : 2.4));
		vec2 dashCoord = vec2(wp.x + driftX, wp.y);
		vec2 dashCell = floor(dashCoord / vec2(12.0, 5.0));
		float dashSeed = hash21(dashCell + vec2(3.1, 17.4));
		vec2 dashLoc = mod(dashCoord, vec2(12.0, 5.0));
		float dashLen = 2.0 + floor(dashSeed * 3.0);
		float dashX0 = floor(fract(dashSeed * 9.3) * (10.0 - dashLen));
		float dashY0 = floor(fract(dashSeed * 5.7) * 4.0);
		bool onWaveDash = (dashSeed > (lake_mode ? 0.70 : 0.64))
			&& (abs(dashLoc.y - (dashY0 + 0.5)) < 0.5)
			&& (dashLoc.x >= dashX0 && dashLoc.x < dashX0 + dashLen)
			&& (h0 > -0.18) && (depthNorm > 0.12) && (night_approx < 0.78);
		if (onWaveDash) {
			water = mix(water, mix(eff_shallow, eff_foam, 0.58), lake_mode ? 0.32 : 0.40);
		} else if (dBand > 0.34 && dashSeed < 0.24 && (abs(dashLoc.y - (dashY0 + 0.5)) < 0.5) && (dashLoc.x >= dashX0 && dashLoc.x < dashX0 + dashLen)) {
			// Crisp 1px darker swell trough dash in mid/deep water for tactile pixel-art wave rhythm
			water = mix(water, eff_abyss * 0.84, 0.38);
		}
		if (dusk_approx > 0.05) {
			water = mix(water, water * vec3(1.06, 0.94, 0.88) + mv_srgb_lit(vec3(0.05, 0.02, 0.01)), dusk_approx * 0.45);
		}
		if (night_approx > 0.05) {
			water = mix(water, water * vec3(0.58, 0.68, 0.86), night_approx * 0.65);
		}
		water *= mix(1.0, 0.80, rain_amount);

		if (lake_mode && !autumn_pond && shorePx > 1.5 && shorePx < 22.0) {
			// Crisp quantized evergreen shoreline canopy reflection band unique to Lake District waters
			vec2 lref_uv = wp * vec2(0.042, 0.072) + vec2(h0 * 0.18, 0.0);
			float pine_canopy = vnoise(lref_uv) * 0.70 + vnoise(lref_uv * 2.2) * 0.30;
			float pine_gate = pine_canopy * smoothstep(1.5, 4.0, shorePx) * (1.0 - smoothstep(12.0, 22.0, shorePx));
			if (pine_gate + bayer * 0.08 > 0.50) {
				water = mix(water, mv_srgb_lit(vec3(0.085, 0.275, 0.228)), 0.36 * (1.0 - 0.5 * rain_amount));
			}
		}
		if (autumn_pond) {
			vec2 ref_uv = wp * vec2(0.048, 0.078) + vec2(h0 * 0.20, 0.0);
			float canopy = vnoise(ref_uv) * 0.72 + vnoise(ref_uv * 2.4) * 0.28;
			float ochre = smoothstep(0.48, 0.66, canopy) * (1.0 - smoothstep(5.0, 22.0, shorePx));
			if (ochre + bayer * 0.08 > 0.40) {
				water = mix(water, mv_srgb_lit(vec3(0.74, 0.41, 0.085)), 0.52);
			}
			vec2 id = floor(wp / vec2(6.0, 4.0));
			if (hash21(id) > 0.78 && shorePx < 16.0 && length(mod(wp, vec2(6, 4)) - vec2(3, 2)) < 1.28) {
				water = mix(mv_srgb_lit(vec3(0.70, 0.16, 0.025)), mv_srgb_lit(vec3(1.0, 0.63, 0.12)), hash21(id + 2.4));
			}
		}
		float peb_max_d = lake_mode ? 13.0 : 8.5;
		if (!is_ocean_surf && shorePx > 1.0 && shorePx < peb_max_d) {
			vec2 rock = floor(wp / vec2(7.0, 5.0));
			float seed = hash21(rock);
			vec2 local = mod(wp, vec2(7.0, 5.0)) - vec2(3.5, 2.5);
			if (seed > (lake_mode ? 0.56 : 0.62) && length(local * vec2(0.85, 1.25)) < 1.55 + seed * 0.65) {
				vec3 pebble = mv_srgb_lit(lake_mode
					? ((seed > 0.78) ? vec3(0.45, 0.50, 0.44) : vec3(0.24, 0.34, 0.32))
					: ((seed > 0.80) ? vec3(0.58, 0.53, 0.39) : vec3(0.24, 0.33, 0.34)));
				water = mix(water, pebble, 0.52);
			}
		}
		vec2 surface = q_xz;
		int c_cnt = min(crown_count, 8);
		if (c_cnt > 0) {
			vec2 view_axis = normalize(vec2(INV_VIEW_MATRIX[2].xz) + vec2(0.00001));
			vec2 across = vec2(view_axis.y, -view_axis.x);
			float shimmer = h0 * 0.33 + sin(wp.y * 5.1 + TIME * 3.0) * 0.14;
			vec3 reflection = mv_srgb_lit(autumn_pond ? vec3(0.39, 0.151, 0.04) : (lake_mode ? vec3(0.032, 0.158, 0.125) : vec3(0.019, 0.112, 0.095)));
			for (int i = 0; i < 8; i++) {
				if (i >= c_cnt) break;
				vec4 tree = crowns[i];
				vec2 d = surface - tree.xy;
				if (dot(d, d) > 36.0) continue;
				vec2 mirror = vec2(dot(d, across) + shimmer, dot(d, view_axis) - tree.z + h0 * 0.28);
				float shade = 1.0 - smoothstep(0.76, 1.04, length(mirror * vec2(1.0, 0.58)) / max(tree.w, 0.1));
				water = mix(water, reflection, shade * ((lake_mode ? 0.54 : 0.44) - h0 * 0.22) * (1.0 - 0.5 * rain_amount));
			}
		}
		float cloud_w = valley_cloud(surface);
		if (cloud_w + bayer * 0.10 > 0.45) {
			water *= vec3(0.84, 0.90, 0.96);
		}
		int l_cnt = min(lane_count, 4);
		for (int i = 0; i < 4; i++) {
			if (i >= l_cnt) break;
			vec4 lane = fish_lanes[i];
			vec2 lane_span = lane.zw - lane.xy;
			if (dot(lane_span, lane_span) < 0.000001) continue;
			vec2 axis = normalize(lane_span);
			vec2 side = vec2(axis.y, -axis.x);
			float a = TIME * (0.66 + float(i) * 0.069) + float(i) * 2.31;
			vec2 fish = mix(lane.xy, lane.zw, 0.5 - 0.51 * cos(a)) + side * 0.30 * sin(a);
			vec2 d = surface - fish;
			if (dot(d, d) < 0.41) {
				vec2 heading = normalize(axis * sin(a) + side * 0.29 * cos(a));
				vec2 q = vec2(dot(d, heading), dot(d, vec2(heading.y, -heading.x)));
				q.y += 0.06 * sin(a * 12.0 + q.x * 6.0) * smoothstep(0.0, 0.4, -q.x);
				float body = 1.0 - smoothstep(0.76, 1.1, length((q - vec2(0.046, 0.0)) * vec2(2.92, 7.7)));
				float tail = float(q.x < -0.18 && q.x > -0.47 && abs(q.y) < -0.042 - q.x * 0.39);
				water *= 1.0 - max(body, tail) * (0.51 + 0.14 * cos(a * 2.0)) * (1.0 - 0.5 * rain_amount);
			}
		}
		bool on_float_flora = false;
		if (autumn_pond && shorePx > 1.0) {
			vec2 drift = wp - vec2(TIME * 1.65, TIME * 0.79 + sin(TIME * 0.77 + wp.x * 0.06) * 1.7);
			float leaf = hash21(floor(drift / vec2(43.0, 27.0)));
			vec2 q = mod(drift, vec2(43.0, 27.0)) - vec2(21.0, 13.0);
			q.y += q.x * (leaf - 0.52);
			if (leaf > 0.31 && abs(q.x) * 0.46 + abs(q.y) < 1.86) {
				water = mix(mv_srgb_lit(vec3(0.73, 0.15, 0.025)), mv_srgb_lit(vec3(1.0, 0.67, 0.11)), leaf);
				if (q.y > 0.6) water *= 0.6;
				on_float_flora = true;
			}
		}
		if ((autumn_pond || lake_lily_enabled) && shorePx > 3.5 && (!lake_mode || shorePx < 36.0)) {
			vec2 span = lake_mode ? vec2(21.0, 15.0) : vec2(17.0, 12.0);
			vec2 pad_id = floor(wp / span);
			float seed = hash21(pad_id + vec2(1.0, 7.4));
			float pad_thresh = lake_mode ? 0.77 : 0.72;
			// Early-out seed > pad_thresh & bounding disk BEFORE calling bank_distance() (skips 96%+ of fetches!)
			if (seed > pad_thresh) {
				vec2 centre = floor((pad_id + 0.40 + hash22(pad_id) * 0.20) * span);
				vec2 local = wp - centre;
				if (dot(local, local) < 64.0) {
					float bank_min = lake_mode ? 7.0 : 10.0;
					// Reuse current shorePx when far from threshold; only fetch exact pad-center bank_distance near band edges
					float c_bank = (shorePx > bank_min + 6.0 && (!lake_mode || shorePx < 24.0))
						? shorePx
						: bank_distance(centre / vec2(16.0, 8.0), land_ext);
					bool pad_in_band = (c_bank > bank_min) && (!lake_mode || c_bank < 30.5 || seed > 0.93);
					if (pad_in_band) {
						vec2 uv = local * vec2(1.0, 1.55);
						float r = length(uv);
						float size = 4.4 + 1.8 * hash21(pad_id);
						if (r < size + 0.7 && uv.y > 0.0) water *= 0.55;
						if (r < size && !(uv.x > 0.0 && abs(uv.y) < uv.x * 0.36)) {
							water = mv_srgb_lit(uv.y < -size + 1.6 ? vec3(0.52, 0.68, 0.26) : vec3(0.145, 0.34, 0.145));
							on_float_flora = true;
						}
						if (seed > 0.89) {
							vec2 petal = abs(local + vec2(1.0, 2.0));
							if (petal.x + petal.y < 4.0) {
								water = mv_srgb_lit(vec3(0.95, 0.62, 0.64));
								on_float_flora = true;
							}
							if (max(petal.x, petal.y) < 2.0) {
								water = mv_srgb_lit(vec3(1.0, 0.93, 0.70));
								on_float_flora = true;
							}
						}
					}
				}
			}
		}

		// Rain ripples
		if (v_world_nrm.y > 0.72 && !on_float_flora && rain_amount > 0.004) {
			vec2 rip = evalWaterRainRipples(v_world_pos.xz, rain_amount, shorePx, TIME, land_ext);
			water *= (1.0 - rip.y * 0.25);
			vec3 ring_col = mix(mix(water_shallow, water_foam, 0.72), mv_srgb_lit(vec3(0.68, 0.82, 0.96)), night_approx * 0.45);
			water = mix(water, ring_col, clamp(rip.x * 0.78, 0.0, 0.84));
		}

		// Interactive player click / bobber concentric 3D water ripples
		if (player_ripple_count > 0 && v_world_nrm.y > 0.72 && !on_float_flora && shorePx > 0.4) {
			vec2 pq_xz = (floor(v_world_pos.xz * 16.0) + 0.5) / 16.0;
			float p_hi = 0.0;
			float p_tr = 0.0;
			int pr_cnt = min(player_ripple_count, 4);
			for (int ri = 0; ri < 4; ri++) {
				if (ri >= pr_cnt) break;
				vec4 pr = player_ripples[ri];
				float ph = clamp(pr.z, 0.0, 1.0);
				if (ph >= 0.999) continue;
				float max_r = max(0.45, pr.w);
				float cur_r = mix(0.06, max_r, pow(max(ph, 1e-5), 0.72));
				float d_r = length(pq_xz - pr.xy);
				if (d_r > cur_r + 0.14) continue;
				float env = (1.0 - ph) * (1.0 - ph);
				float r1 = (1.0 - smoothstep(0.025, 0.085, abs(d_r - cur_r))) * env;
				float r2 = (ph > 0.16) ? ((1.0 - smoothstep(0.025, 0.075, abs(d_r - cur_r * 0.56))) * env * 0.65) : 0.0;
				float splash_c = (ph < 0.12) ? ((1.0 - smoothstep(0.02, 0.09, d_r)) * (1.0 - ph * 8.0)) : 0.0;
				p_hi = max(p_hi, max(r1 + r2, splash_c));
				p_tr = max(p_tr, (1.0 - smoothstep(0.025, 0.085, abs(d_r - max(0.0, cur_r - 0.08)))) * env * 0.55);
			}
			water *= (1.0 - p_tr * 0.26);
			water = mix(water, water_foam, clamp(p_hi * 0.88, 0.0, 0.92));
		}

		// M5 Deep-Sea Creature Shadows (5 sizes), 4-Pattern Desynchronized Rising Bubbles & Dive Plunge Ring
		if (v_world_nrm.y > 0.72 && !on_float_flora && shorePx > 0.4) {
			vec2 dq_xz = (floor(v_world_pos.xz * 16.0) + 0.5) / 16.0;
			int db_cnt = min(dive_bubble_count, 12);
			if (db_cnt > 0) {
				vec3 sea_shadow_col = mv_srgb_lit(vec3(0.149, 0.231, 0.302));
				vec3 pearl_glint_col = mv_srgb_lit(vec3(1.0, 0.96, 0.80));
				for (int bi = 0; bi < 12; bi++) {
					if (bi >= db_cnt) break;
					vec4 db = dive_bubbles[bi];
					vec2 d = dq_xz - db.xy;
					float d2 = dot(d, d);
					if (d2 > 0.92) continue;
					float dist = sqrt(d2);
					// Unpack shadow_size [1..5], bubble_pattern [0=slow,1=pulse,2=burst,3=glint], and fractional phase seed!
					// Handles both legacy integer upload (z=shadow[1..5], w=bubble_pat[0..3]) and packed (z=shadow+pat*0.1, w=phase in [0.0,1.0)).
					float raw_z = max(db.z, 0.0);
					float shadow_sz = clamp(floor(raw_z + 0.02), 1.0, 5.0);
					float frac_z = fract(raw_z + 0.02);
					bool is_packed = (frac_z > 0.06) || (abs(db.w - round(db.w)) > 0.0005);
					int bubble_pat = is_packed
						? clamp(int(floor(frac_z * 10.0 + 0.05)), 0, 3)
						: clamp(int(round(db.w)), 0, 3);
					float phase_seed = is_packed
						? fract(db.w)
						: hash11(float(bi) * 17.3 + shadow_sz * 5.1 + float(bubble_pat) * 11.7);

					float r_sh = mix(0.22, 0.62, (shadow_sz - 1.0) * 0.25);
					float sh_a = mix(0.20, 0.74, dive_submerge_mix) * (1.0 - smoothstep(r_sh * 0.68, r_sh, dist));
					water = mix(water, sea_shadow_col, sh_a);

					float rate = (bubble_pat == 0) ? 0.65 : ((bubble_pat == 1) ? 1.35 : ((bubble_pat == 2) ? 2.35 : 1.85));
					float max_br = (bubble_pat == 0) ? 0.18 : ((bubble_pat == 1) ? 0.26 : ((bubble_pat == 2) ? 0.34 : 0.28));
					float ph = fract(TIME * rate + phase_seed);
					float cur_br = mix(0.05, max_br, ph);
					float ring_a = (1.0 - smoothstep(0.018, 0.055, abs(dist - cur_br))) * (1.0 - ph);
					if (bubble_pat == 2) {
						// Burst: rapid overlapping double-ring bubble trail
						float ph2 = fract(ph + 0.45);
						float cur_br2 = mix(0.05, max_br * 0.78, ph2);
						ring_a = max(ring_a, (1.0 - smoothstep(0.018, 0.05, abs(dist - cur_br2))) * (1.0 - ph2) * 0.85);
					} else if (bubble_pat == 3) {
						// Glint (Natural Pearl): sparkling golden pearl-core shimmer + ring
						float glint_tw = 0.55 + 0.45 * sin(TIME * 6.5 + phase_seed * 25.13);
						float core_glint = (1.0 - smoothstep(0.03, 0.13, dist)) * glint_tw;
						water = mix(water, pearl_glint_col, clamp(core_glint * 0.88, 0.0, 0.88));
					}
					vec3 bub_col = (bubble_pat == 3) ? mix(water_foam, pearl_glint_col, 0.55) : water_foam;
					water = mix(water, bub_col, clamp(ring_a * 0.90, 0.0, 0.90));
				}
			}
			float sp_ph = clamp(dive_splash_ring.z, 0.0, 1.0);
			if (sp_ph < 0.995) {
				float sd_r = length(dq_xz - dive_splash_ring.xy);
				float s_max = max(0.5, dive_splash_ring.w);
				float sr1 = mix(0.08, s_max, pow(max(sp_ph, 1e-5), 0.70));
				float sr2 = sr1 * 0.58;
				float env_s = (1.0 - sp_ph) * (1.0 - sp_ph);
				float sa = max(1.0 - smoothstep(0.03, 0.095, abs(sd_r - sr1)), (1.0 - smoothstep(0.025, 0.08, abs(sd_r - sr2))) * 0.72) * env_s;
				water = mix(water, water_foam, clamp(sa * 0.94, 0.0, 0.94));
			}
		}

		// View-space sky-reflected rainbow prism & meteor-shower star streaks (works across the entire 224x192m island!)
		if (v_world_nrm.y > 0.72 && !on_float_flora && shorePx > 1.2) {
			float openGate = smoothstep(1.2, 4.8, shorePx);
			if (rainbow_mix > 0.01) {
				float rippleShift = sin(wp.y * 0.28 - TIME * 1.8) * 0.012 + h0 * 0.010;
				vec2 rb_uv = (SCREEN_UV - vec2(0.52, 0.84)) * vec2(1.45, 1.05);
				float rbR = length(rb_uv) + rippleShift;
				float bandPos = (rbR - 0.36) / 0.026;
				if (bandPos >= 0.0 && bandPos < 7.0) {
					int bi = int(floor(bandPos));
					vec3 rbCol = vec3(0.953, 0.690, 0.690);
					if (bi == 1) rbCol = vec3(0.965, 0.785, 0.635);
					else if (bi == 2) rbCol = vec3(0.965, 0.910, 0.640);
					else if (bi == 3) rbCol = vec3(0.755, 0.898, 0.715);
					else if (bi == 4) rbCol = vec3(0.675, 0.865, 0.920);
					else if (bi == 5) rbCol = vec3(0.730, 0.765, 0.930);
					else if (bi == 6) rbCol = vec3(0.855, 0.725, 0.935);
					float arcFade = smoothstep(0.0, 0.75, bandPos) * (1.0 - smoothstep(6.2, 7.0, bandPos));
					water = mix(water, mv_srgb_lit(rbCol), 0.52 * rainbow_mix * openGate * arcFade);
				}
			}
			if (meteor_mix > 0.01) {
				// Reflected night stars twinkling across all water + view-space staggered shooting-star reflections
				vec2 starCell = floor(wp / vec2(4.0, 3.0));
				float starH = hash21(starCell + vec2(41.7, 19.3));
				if (starH > 0.945) {
					float tw = 0.55 + 0.45 * sin(TIME * 3.1 + starH * 43.0);
					water = mix(water, mv_srgb_lit(vec3(0.98, 0.95, 0.84)), tw * 0.74 * meteor_mix * openGate);
				}
				vec2 suv_rip = SCREEN_UV + vec2(h0 * 0.004, sin(wp.x * 0.24 - TIME * 1.6) * 0.003);
				vec2 m_dir = normalize(vec2(-0.88, 0.48));
				for (int mi = 0; mi < 2; mi++) {
					float period = 2.8;
					float tShift = TIME + float(mi) * 1.4;
					float tCycle = fract(tShift / period);
					float epoch = floor(tShift / period);
					if (tCycle < 0.74) {
						float u = tCycle / 0.74;
						vec2 seedP = hash22(vec2(epoch * 7.3 + float(mi) * 19.1, 13.7));
						vec2 baseUV = vec2(mix(0.24, 0.84, seedP.x), mix(0.18, 0.72, seedP.y));
						vec2 headUV = baseUV + m_dir * (u * 0.26 - 0.08);
						vec2 rel = (suv_rip - headUV) * vec2(1.45, 1.0);
						float along = dot(rel, -m_dir);
						float perp = abs(rel.x * m_dir.y - rel.y * m_dir.x);
						if (along >= -0.012 && along <= 0.22 && perp < 0.018) {
							float tailFade = max(1.0 - clamp(along / 0.22, 0.0, 1.0), 1e-5);
							float coreFade = 1.0 - smoothstep(0.003, 0.014, perp);
							float env = (0.35 + 0.65 * sin(u * PI)) * coreFade;
							vec3 stCol = mix(mv_srgb_lit(vec3(0.62, 0.86, 0.95)), mv_srgb_lit(vec3(1.00, 0.976, 0.894)), pow(tailFade, 1.35));
							water = mix(water, stCol, clamp(env * tailFade * 0.96 * meteor_mix * openGate, 0.0, 0.96));
						}
					}
				}
			}
			float moon_m = clamp(moon_glow_mix, 0.0, 1.0);
			if (moon_m > 0.01) {
				// Analytic lunar sheen & pixel-snapped moon-path sparkles (gl_compatibility safe, zero signed pow)
				float moonWave = sin(wp.y * 0.24 - TIME * 1.45) * 0.014 + h0 * 0.012;
				float pathDx = abs((SCREEN_UV.x + moonWave) - 0.52);
				float pathMask = (1.0 - smoothstep(0.06, 0.24, pathDx)) * smoothstep(0.08, 0.42, 1.0 - SCREEN_UV.y);
				vec2 moonCell = floor(wp / vec2(4.0, 2.0));
				float moonH = hash21(moonCell + vec2(73.1, 29.7));
				float moonTw = 0.5 + 0.5 * sin(TIME * 2.6 + moonH * 31.41 + wp.y * 0.19);
				vec3 moonCol = mv_srgb_lit(lake_mode ? vec3(0.84, 0.93, 0.96) : vec3(0.88, 0.94, 1.00));
				float sheenA = (0.14 + 0.22 * pathMask) * moon_m * openGate * (1.0 - rain_amount * 0.65);
				water = mix(water, moonCol, clamp(sheenA, 0.0, 0.42));
				if (moonH > 0.87 && moonTw > 0.72 && pathMask > 0.12 && rain_amount < 0.55) {
					float spA = clamp((0.52 + 0.36 * pathMask) * moon_m * openGate, 0.0, 0.85);
					water = mix(water, mv_srgb_lit(vec3(0.96, 0.98, 1.00)), spA);
				}
			}
		}

		vec2 sparkCell = floor(wp / vec2(3.0, 2.0));
		float sparkSeed = hash21(sparkCell);
		float sparkBlink = 0.5 + 0.5 * sin(TIME * 3.4 + sparkSeed * 25.13 + wp.x * 0.17);
		if (sparkSeed > 0.91 && sparkBlink > 0.82 && h0 > 0.15 && depthNorm > 0.18 && rain_amount < 0.45 && !on_float_flora && mtn_sh_f < 0.45) {
			vec3 glintCol = mv_srgb_lit(mix(mix(vec3(1.0, 0.99, 0.92), vec3(1.0, 0.86, 0.58), dusk_approx), vec3(0.76, 0.88, 1.0), night_approx));
			water = mix(water, glintCol, 0.86 * (1.0 - mtn_sh_f));
		}

		if (is_ocean_surf) {
			// Synchronized Living Ocean Beach Surf: incoming wave rollers crash at shore and surge onto the sloped beach sand!
			float tWave1 = swash.z;
			float tWave2 = fract(swash.z + 0.50);
			float d1 = mix(24.0, 0.6, pow(max(tWave1, 1e-5), 0.76));
			float d2 = mix(24.0, 0.6, pow(max(tWave2, 1e-5), 0.76));
			float env1 = sin(tWave1 * 3.14159265);
			float env2 = sin(tWave2 * 3.14159265);
			float waveJit = (vnoise(wp * 0.14 + vec2(TIME * 0.18, 0.0)) - 0.5) * 1.55;
			float jd = shorePx + waveJit;

			vec3 foamMid = mix(shoalCol, eff_foam, 0.56);
			col = water;
			// Leading frothy surf lip widens slightly during energetic surge and breaks into lacy foam on retreat
			float lipWidth = 1.65 + swash.x * 1.15;
			bool onShoreLip = (shorePx < lipWidth) || (shorePx < (lipWidth + 1.5) && (waveJit + bayer * 0.85) > 0.10);
			bool onCrest1 = (env1 > 0.24) && (abs(jd - d1) < (0.85 + 0.55 * env1));
			bool onCrest2 = (env2 > 0.28) && (abs(jd - d2) < (0.75 + 0.45 * env2));
			bool onLace = false;
			if (shorePx < (10.5 + swash.x * 3.5) && shorePx >= lipWidth * 0.85) {
				float cells = foamBubbleWalls(wp * 0.20 + vec2(sin(TIME * 0.55) * 0.35, TIME * 0.24));
				onLace = (cells < (0.21 + swash.x * 0.05 - shorePx * 0.012));
			}
			if (onLace) {
				col = foamMid;
			}
			if (onCrest1 || onCrest2) {
				col = ((abs(jd - d1) < 0.70 && env1 > 0.40) || (abs(jd - d2) < 0.65 && env2 > 0.45)) ? eff_foam : foamMid;
			}
			if (onShoreLip) {
				col = (shorePx < (1.25 + swash.x * 0.65)) ? eff_foam : foamMid;
			}
		} else {
			// Crisp Inland River & Lake Shoreline: clean 1px animated foam-lip shimmer + crystal shallow shelf (zero blurry glow!)
			float swashPhase = TIME * 1.35 + sin(wp.x * 0.05 + wp.y * 0.05) * 0.9;
			float excursion = -0.35 * cos(swashPhase) * 1.1;
			float swashD = shorePx + excursion + (vnoise(wp * 0.16) - 0.5) * 1.05;
			col = water;
			vec3 rimSoft = mix(shoalCol, eff_foam, lake_mode ? 0.38 : 0.52);
			if (swashD < 1.35) {
				col = (autumn_pond || lake_mode) ? rimSoft : eff_foam;
			} else if (swashD < 2.65 && (vnoise(wp * 0.22 + vec2(TIME * 0.20, 0.0)) + bayer * 0.18 > 0.54)) {
				col = rimSoft;
			}
		}
	}

	// Soft far-horizon atmospheric blend strictly outside playable map bounds (0.0 everywhere inside map!)
	vec2 ext_min = land_origin;
	vec2 ext_max = land_origin + vec2(land_ext) * land_step;
	vec2 out_v = max(max(ext_min - v_world_pos.xz, v_world_pos.xz - ext_max), vec2(0.0));
	float out_d = length(out_v);
	if (out_d > 0.01) {
		float horz_w = smoothstep(3.0, 48.0, out_d);
		float dusk_h = clamp(time_shade_bias * 1.45, 0.0, 1.0) * (1.0 - smoothstep(0.55, 0.90, time_shade_bias));
		float night_h = smoothstep(0.45, 0.95, time_shade_bias);
		vec3 day_horz = mv_srgb_lit(lake_mode ? vec3(0.46, 0.62, 0.62) : vec3(0.42, 0.66, 0.78));
		vec3 dusk_horz = mv_srgb_lit(vec3(0.68, 0.56, 0.58));
		vec3 night_horz = mv_srgb_lit(vec3(0.18, 0.27, 0.39));
		vec3 horz_col = mix(mix(day_horz, dusk_horz, dusk_h * 0.65), night_horz, night_h * 0.85);
		horz_col = mix(horz_col, mv_srgb_lit(vec3(0.52, 0.60, 0.66)), rain_amount * 0.45);
		col = mix(col, horz_col, horz_w * 0.58);
	}

	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float eff_att = min(clamp(ATTENUATION, 0.0, 1.0), 1.0 - v_mtn_sh);
		float sh = smoothstep(0.38, 0.62, eff_att);
		vec3 sh_tint = lake_mode ? vec3(0.54, 0.68, 0.86) : vec3(0.64, 0.74, 0.90);
		vec3 lit_mul = mix(sh_tint, vec3(1.0, 0.99, 0.97), sh);
		lit_mul *= max(1.0 - time_shade_bias * 0.20, 0.48);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		DIFFUSE_LIGHT += lit_mul * mv_srgb_to_lin(night_tint);
#else
		DIFFUSE_LIGHT += lit_mul * night_tint;
#endif
	} else {
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float raw_i = a * a * (3.0 - 2.0 * a);
		float day_damp = mix(0.26, 1.0, smoothstep(0.08, 0.48, time_shade_bias));
		float bayer = mv_bayer4x4_norm(ivec2(FRAGCOORD.xy)) * 0.085;
		float qi = raw_i + bayer;
		float band = 0.0;
		if (qi > 0.56) {
			band = 0.82;
		} else if (qi > 0.28) {
			band = 0.45;
		} else if (qi > 0.12) {
			band = 0.19;
		}
		if (band > 0.0) {
			vec3 raw_e = LIGHT_COLOR * (band * 0.82 * day_damp);
			DIFFUSE_LIGHT += raw_e / (vec3(1.0) + raw_e * 0.95);
		}
	}
}
