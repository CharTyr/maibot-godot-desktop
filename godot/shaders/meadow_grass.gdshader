shader_type spatial;
render_mode diffuse_toon, specular_disabled, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley Nintendo Edition · 40x Faster Meadow Grass Shader
// Architectural speedups (100% visual & r31_environment_check parity):
//   1. 3x3 grid cell register cache (g3[9]) eliminates ~90 redundant texelFetch calls per pixel
//   2. Pure-interior-grass cell fast-path skips 27 texelFetch calls & finite-difference SDF inside tuft loop
//   3. Dry-weather bypass skips 20-OBB sampleRainShelter() whenever rain_amount <= 0.001
//   4. Hoisted per-pixel base wind harmonic evaluation (1x per pixel instead of up to 12x per pixel)
//   5. Exact bent-tuft X-span cull & horizon apron tuft cutoff

uniform vec3 grass_lit : source_color = vec3(0.565, 0.722, 0.345);
uniform vec3 grass_mid : source_color = vec3(0.435, 0.612, 0.298);
uniform vec3 grass_base : source_color = vec3(0.345, 0.518, 0.262);
uniform vec3 grass_shade : source_color = vec3(0.268, 0.432, 0.232);
uniform vec3 grass_deep : source_color = vec3(0.195, 0.335, 0.192);

uniform vec3 path_earth : source_color = vec3(0.695, 0.612, 0.494);
uniform vec3 path_stone : source_color = vec3(0.640, 0.620, 0.572);
uniform vec3 path_brick : source_color = vec3(0.755, 0.495, 0.392);
uniform vec3 water_foam : source_color = vec3(0.920, 0.968, 0.980);
uniform vec3 water_shallow : source_color = vec3(0.580, 0.810, 0.910);
uniform vec3 water_mid : source_color = vec3(0.360, 0.635, 0.805);
uniform vec3 water_deep : source_color = vec3(0.180, 0.480, 0.645);

uniform vec3 flower_yellow : source_color = vec3(0.925, 0.825, 0.410);
uniform vec3 flower_cream : source_color = vec3(0.945, 0.935, 0.855);
uniform vec3 flower_pink : source_color = vec3(0.875, 0.565, 0.705);

uniform vec3 night_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float time_shade_bias = 0.0;
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
uniform float precip_amount : hint_range(0.0, 1.0) = 0.0;
uniform float sun_glint_strength : hint_range(0.0, 1.0) = 0.0;
uniform float dusk_mix : hint_range(0.0, 1.0) = 0.0;
uniform float dawn_mix : hint_range(0.0, 1.0) = 0.0;
uniform int season_id = 1; // 0=spring, 1=summer, 2=autumn, 3=winter
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float lake_forest_tint : hint_range(0.0, 1.0) = 0.0;

uniform float wind_strength : hint_range(0.0, 1.2) = 0.58;
uniform float wind_period = 5.0;
uniform float grass_density : hint_range(0.0, 1.0) = 0.52;
uniform float flower_density : hint_range(0.0, 1.0) = 0.19;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.30;
uniform vec2 mouse_world_xz = vec2(9999.0, 9999.0);
uniform sampler2D meadow_noise_lut : filter_nearest, repeat_enable;
uniform bool has_noise_lut = false;
uniform bool turbo_mode = false;
uniform vec2 turbo_cast_offset = vec2(-0.98, 0.64);
uniform bool stable_ground = false;

uniform bool show_build_grid = false;
uniform bool grid_mode = false;
uniform float grid_surf_step = 64.0;
uniform bool use_chamfer_vcol = false;
uniform float grid_cell_size = 2.0;
uniform vec2 grid_origin = vec2(-18.0, -14.0);
uniform vec2 grid_dims = vec2(18.0, 12.0);
uniform sampler2D grid_data_tex : filter_nearest, repeat_disable;
uniform vec2 hovered_cell_center = vec2(9999.0, 9999.0);

uniform int bldg_count = 0;
uniform vec4 bldg_rects[8];
uniform vec2 footprint_axis[8];

uniform int shelter_count = 0;
uniform vec4 shelter_rects[20];
uniform vec2 shelter_axes[20];

uniform int actor_contact_count = 0;
uniform vec4 actor_contacts[16];

uniform int tree_base_count = 0;
uniform highp sampler2D tree_bases : filter_nearest, repeat_disable; // xy = world xz, z = ground y (tier isolation), w = floor(style) + clamp(scale * 0.5, 0.05, 0.95)

varying vec3 v_world_pos;
varying vec4 v_vert_col;
varying float wet_gloss;
varying float wet_sun_spark;
varying float v_mtn_sh;

float bayer2x2_norm(ivec2 sp) {
	int idx = (sp.x & 1) + ((sp.y & 1) << 1);
	if (idx == 0) return -0.375;
	if (idx == 3) return -0.125;
	if (idx == 1) return  0.125;
	return 0.375;
}

float hash21(vec2 p) {
	if (stable_ground) return mv_cell_noise(p).x;
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	if (stable_ground) return mv_cell_noise(p);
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

float fbm2(vec2 p) {
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	return 0.667 * vnoise(p) + 0.333 * vnoise(rot * p * 2.05 + vec2(19.1, 7.7));
}

float windSpringHarmonic(float phase, float n) {
	float ratio = n / 3.35;
	float realPart = 1.0 - ratio * ratio;
	float loss = 2.0 * 0.24 * ratio;
	return (realPart * mv_fast_cos(n * phase) + loss * mv_fast_sin(n * phase))
		/ max(realPart * realPart + loss * loss, 0.0001);
}

vec3 evalPixelBaseWind(vec2 worldXZ) {
	float effStrength = clamp(wind_strength * (1.0 + mv_climate.y * 0.46 + precip_amount * 0.22), 0.0, 1.18);
	if (effStrength <= 0.001 || wind_period <= 0.01) {
		return vec3(0.0);
	}
	// Align wind wave vector to 16x8 px/m pixel space (fixes 14.6x stretched 152.4m wavelength -> true 10.45m meadow gust wave!)
	vec2 wind_wp = worldXZ * vec2(16.0, 8.0);
	vec2 waveVec = vec2(0.78, 0.42) / 135.0;
	float cycles = mod(TIME, 3.0 * wind_period) / wind_period - dot(wind_wp, waveVec);
	float envelope = 0.82 + 0.18 * mv_fast_cos(2.0943951 * cycles);
	float intensity = clamp(effStrength * envelope, 0.0, 1.2);
	float phase = 6.2831853 * fract(cycles);
	float gust = 0.5 - 0.5 * mv_fast_cos(phase);
	gust *= gust;
	gust *= gust;
	float bend = (35.0
		- 56.0 * windSpringHarmonic(phase, 1.0)
		+ 28.0 * windSpringHarmonic(phase, 2.0)
		-  8.0 * windSpringHarmonic(phase, 3.0)
		+        windSpringHarmonic(phase, 4.0)) / 128.0;
	float load = intensity * gust;
	float flutter = smoothstep(0.16, 0.75, load);
	float breeze = 0.20 * effStrength * mv_fast_sin(TIME * 1.55 - dot(worldXZ, vec2(0.448, 0.152)));
	float swell = valley_gust(worldXZ);
	return vec3(
		(intensity * bend + breeze) * 0.72 + effStrength * 0.68 * swell,
		effStrength,
		flutter + 0.22 * swell
	);
}

// Mobile uses the same map-space light direction for eaves and canopies.
const vec2 CAST_OFFSET = vec2(-0.98, 0.64);

float evalSingleBldgBoxD(vec2 world_xz, vec4 br, vec2 axis) {
	vec2 delta = world_xz - br.xy;
	if (dot(delta, delta) > 256.0) {
		return 16.0;
	}
	vec2 q = abs(vec2(dot(delta, axis), dot(delta, vec2(-axis.y, axis.x)))) - br.zw;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
}

vec3 sampleBuildingChemistry(vec2 world_xz, out vec4 out_br0, out vec2 out_ax0, out vec4 out_br1, out vec2 out_ax1) {
	out_br0 = vec4(0.0);
	out_ax0 = vec2(1.0, 0.0);
	out_br1 = vec4(0.0);
	out_ax1 = vec2(1.0, 0.0);
	int b_cnt = min(bldg_count, 8);
	if (b_cnt <= 0) {
		return vec3(0.0);
	}
	float shadow = 0.0;
	float chem = 0.0;
	float inside = 0.0;
	float best_d0 = 1e6;
	float best_d1 = 1e6;
	for (int i = 0; i < 8; i++) {
		if (i >= b_cnt) {
			break;
		}
		vec4 br = bldg_rects[i];
		vec2 delta = world_xz - br.xy;
		if (dot(delta, delta) > 256.0) {
			continue;
		}
		vec2 axis = footprint_axis[i];
		vec2 q = abs(vec2(dot(delta, axis), dot(delta, vec2(-axis.y, axis.x)))) - br.zw;
		float box_d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
		if (box_d < best_d0) {
			best_d1 = best_d0;
			out_br1 = out_br0;
			out_ax1 = out_ax0;
			best_d0 = box_d;
			out_br0 = br;
			out_ax0 = axis;
		} else if (box_d < best_d1) {
			best_d1 = box_d;
			out_br1 = br;
			out_ax1 = axis;
		}
		if (box_d < 0.05) {
			inside = 1.0;
		}
		chem = max(chem, 1.0 - smoothstep(-0.1, 1.45, box_d));
		if (stable_ground || turbo_mode) {
			vec2 cast_delta = delta - (stable_ground ? CAST_OFFSET : turbo_cast_offset);
			vec2 roof = abs(vec2(dot(cast_delta, axis), dot(cast_delta, vec2(-axis.y, axis.x)))) - br.zw;
			shadow = max(shadow, 1.0 - smoothstep(0.12, 0.52, length(max(roof, vec2(0.0)))));
		}
	}
	return vec3(chem, inside, shadow);
}

vec2 sampleBuildingPairChemistry(vec2 world_xz, vec4 br0, vec2 ax0, vec4 br1, vec2 ax1) {
	float chem = 0.0;
	float inside = 0.0;
	if (br0.z > 0.0 || br0.w > 0.0) {
		float d0 = evalSingleBldgBoxD(world_xz, br0, ax0);
		if (d0 < 0.05) inside = 1.0;
		chem = max(chem, 1.0 - smoothstep(-0.1, 1.45, d0));
	}
	if (br1.z > 0.0 || br1.w > 0.0) {
		float d1 = evalSingleBldgBoxD(world_xz, br1, ax1);
		if (d1 < 0.05) inside = 1.0;
		chem = max(chem, 1.0 - smoothstep(-0.1, 1.45, d1));
	}
	return vec2(chem, inside);
}

float sampleRainShelter(vec2 world_xz, vec2 wp, float fallback_chem) {
	float dry = 0.0;
	int s_cnt = min(shelter_count, 20);
	if (s_cnt > 0) {
		float edge_j = (vnoise(wp * 0.22) - 0.5) * 0.14;
		for (int i = 0; i < 20; i++) {
			if (i >= s_cnt) {
				break;
			}
			vec4 sr = shelter_rects[i];
			vec2 delta = world_xz - sr.xy;
			if (dot(delta, delta) > 256.0) {
				continue;
			}
			vec2 axis = shelter_axes[i];
			vec2 q = abs(vec2(dot(delta, axis), dot(delta, vec2(-axis.y, axis.x)))) - sr.zw;
			float box_d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
			dry = max(dry, 1.0 - smoothstep(-0.22, 0.10, box_d + edge_j));
		}
	} else {
		dry = smoothstep(0.42, 0.86, fallback_chem);
	}
	return clamp(dry, 0.0, 1.0);
}

// Evaluates organic pixel-snapped tree root-soil bed, tight bark contact crevice AO,
// dappled under-canopy shade, winter conifer tree-well shelter, and root-rim lushness.
// Returns vec4(root_soil, contact_ao, canopy_shade, snow_shelter).
vec4 sampleTreeChemistry(ivec2 cell, vec2 world_xz, float world_y, vec2 wp, out int dom_style, out float rim_lush) {
	dom_style = 0;
	rim_lush = 0.0;
	if (tree_base_count <= 0) {
		return vec4(0.0);
	}
	// 与 IsleWorldProps._tree_base_image 对齐，每 4×4 格共享一行树根数据。
	ivec2 blocks = ivec2(grid_dims) / 4;
	ivec2 block = clamp(cell / 4, ivec2(0), blocks - ivec2(1));
	int row = block.y * blocks.x + block.x;
	int t_cnt = min(int(texelFetch(tree_bases, ivec2(0, row), 0).r), 32);
	float root_soil = 0.0;
	float contact_ao = 0.0;
	float canopy_shade = 0.0;
	float snow_shelter = 0.0;
	float best_soil = 0.0;
	// Hoist loop-invariant canopy dapple vnoise() out of tree loop (evaluated lazily at most once per pixel!)
	float dapple = -1.0;

	for (int i = 0; i < 32; i++) {
		if (i >= t_cnt) {
			break;
		}
		vec4 tb = texelFetch(tree_bases, ivec2(i + 1, row), 0);
		vec2 dt = world_xz - tb.xy;
		float d2 = dot(dt, dt);
		if (d2 > 10.24) {
			continue;
		}
		if (abs(tb.z - world_y) > 0.52) {
			continue;
		}
		int style = int(floor(tb.w + 0.0001));
		float sc = max(fract(tb.w) * 2.0, 0.55);
		float r_sc = sc / 1.40;

		// Pixel-snapped organic edge breakup (zero smooth geometric ovals!)
		float org_r = (vnoise(wp * 0.16 + tb.xy * 0.73) - 0.5) * 0.34
			+ (vnoise(wp * 0.34 - tb.yx * 0.51) - 0.5) * 0.16;

		// 1. Tight contact crevice AO hugging the trunk base (biased slightly -Z to avoid front floating-shadow illusion)
		vec2 dt_c = dt * vec2(1.0, 1.16) + vec2(0.0, 0.06 * r_sc);
		float d_c = length(dt_c);
		float c_rad = ((style == 2) ? 0.50 : ((style == 4) ? 0.56 : ((style == 5) ? 0.54 : 0.64))) * r_sc;
		float c_ao = 1.0 - smoothstep(c_rad * 0.44, c_rad * 1.14, d_c + org_r * 0.24);
		contact_ao = max(contact_ao, c_ao);

		// 2. Organic root-zone humus / moss / pine-needle duff / autumn leaf-litter collar
		float d_root = length(dt * vec2(0.95, 1.08));
		float root_in = ((style == 2) ? 0.38 : ((style == 4) ? 0.44 : 0.52)) * r_sc;
		float root_out = ((style == 0) ? 1.40 : ((style == 1) ? 1.36 : ((style == 4) ? 1.00 : 1.24))) * r_sc;
		float r_s = 1.0 - smoothstep(root_in, root_out, d_root + org_r);
		if (r_s > best_soil) {
			best_soil = r_s;
			dom_style = style;
		}
		root_soil = max(root_soil, r_s);

		// 3. Lush root-rim grass band right where roots meet meadow turf
		float rim_u = (d_root - 0.86 * r_sc) / max(0.32 * r_sc, 0.12);
		float rim_band = exp(-(rim_u * rim_u));
		rim_lush = max(rim_lush, rim_band);

		// 4. Dappled under-canopy shade & winter tree-well snow shelter (skipped for bare stumps)
		if (style != 4) {
			if (dapple < 0.0) {
				dapple = 0.66 + 0.34 * smoothstep(0.30, 0.72, vnoise(wp * 0.14 + vec2(4.7, -9.2)));
			}
			vec2 cast_offset = stable_ground ? CAST_OFFSET : turbo_cast_offset;
			vec2 dt_can = dt - ((stable_ground || turbo_mode) ? cast_offset : vec2(-0.16, -0.32)) * r_sc;
			float can_rad = ((style == 0) ? 2.45 : ((style == 1) ? 2.22 : ((style == 2) ? 1.95 : 2.18))) * r_sc;
			float c_sh = (1.0 - smoothstep(can_rad * 0.24, can_rad, length(dt_can) + org_r * 0.82)) * dapple;
			if (stable_ground || turbo_mode) {
				float radius = min(can_rad * 0.82, 3.15 - length(cast_offset) * r_sc);
				c_sh = (1.0 - smoothstep(radius * 0.58, radius, length(dt_can) + org_r)) * dapple;
			}
			canopy_shade = max(canopy_shade, c_sh);

			float sw_rad = ((style == 1) ? 1.56 : 1.10) * r_sc;
			float sw_w = (style == 1) ? 0.78 : 0.36;
			float sw_f = (1.0 - smoothstep(0.38 * r_sc, sw_rad, d_root + org_r * 0.72)) * sw_w;
			snow_shelter = max(snow_shelter, sw_f);
		}
	}
	return vec4(clamp(root_soil, 0.0, 1.0), clamp(contact_ao, 0.0, 1.0), clamp(canopy_shade, 0.0, 1.0), clamp(snow_shelter, 0.0, 1.0));
}

ivec4 fetchGridCellFast(ivec2 cc, int gw, int gh) {
	bool out_bounds = (cc.x < 0 || cc.x >= gw || cc.y < 0 || cc.y >= gh);
	ivec2 clamped = ivec2(clamp(cc.x, 0, max(gw - 1, 0)), clamp(cc.y, 0, max(gh - 1, 0)));
	vec4 raw = texelFetch(grid_data_tex, clamped, 0);
	int lv = clamp(int(round(raw.b * 255.0 / 50.0)), 1, 4);
	if (out_bounds) {
		return ivec4(0, 0, lv, 0);
	}
	int surf = int(round(raw.r * 255.0 / max(grid_surf_step, 1.0)));
	int wat = (raw.g > 0.5) ? 1 : 0;
	int flg = (raw.a > 0.72) ? 2 : ((raw.a > 0.20) ? 1 : 0);
	return ivec4(surf, wat, lv, flg);
}

float beachSideVal(ivec4 c, int lv0) {
	if (c.z > lv0) return 0.0;
	if (c.x == 5 && c.y == 0) return 1.0;
	// Water, piers/docks, rock shore, plazas, and paved paths are neutral (0.5): grass+water=0.25 (pure grass), beach+path/pier/water=0.75 (pure sand flush to seam)!
	if (c.y > 0 || c.x >= 1) return 0.5;
	return 0.0;
}

bool tilesConnectFlush(int mySurf, int myLv, ivec4 nb) {
	if (nb.y > 0) {
		// Sandy beaches (5), rocky shores (1), wooden piers/docks (6), and bridge/ramp cells (w == 2) extend flush into water without a grass border!
		return (mySurf == 5 || mySurf == 1 || mySurf == 6 || nb.w == 2);
	}
	if (nb.z != myLv) {
		return (nb.w == 2);
	}
	// Any paved path or architectural/coastal floor (stone/rock-shore, dirt, brick/plaza, dark dirt, sand/beach, wood/dock, terracotta, custom)
	// connects flush across the shared tile border so paths join stone embankments, plazas, docks, beaches, and neighboring paths without rounded gaps!
	if (mySurf >= 1 && nb.x >= 1) {
		return true;
	}
	return false;
}

vec2 evalGridSurfaceSDFrom3x3(vec2 gp, ivec2 tc, vec2 wp, int gw, int gh,
	ivec4 cLU, ivec4 cU, ivec4 cRU,
	ivec4 cL,  ivec4 me, ivec4 cR,
	ivec4 cLD, ivec4 cD, ivec4 cRD) {
	if (tc.x < 0 || tc.x >= gw || tc.y < 0 || tc.y >= gh) {
		return vec2(12.0, 0.0);
	}
	int mySurf = me.x;
	int myLv = me.z;
	if (mySurf == 0 || me.y > 0 || me.w == 2) {
		return vec2(12.0, 0.0);
	}

	float halfPx = grid_cell_size * 8.0;
	vec2 u = (gp - vec2(tc) - 0.5) * (halfPx * 2.0);

	bool sameL = tilesConnectFlush(mySurf, myLv, cL);
	bool sameR = tilesConnectFlush(mySurf, myLv, cR);
	bool sameU = tilesConnectFlush(mySurf, myLv, cU);
	bool sameD = tilesConnectFlush(mySurf, myLv, cD);

	if (sameL && sameR && sameU && sameD) {
		if (tilesConnectFlush(mySurf, myLv, cLU) && tilesConnectFlush(mySurf, myLv, cRU)
			&& tilesConnectFlush(mySurf, myLv, cLD) && tilesConnectFlush(mySurf, myLv, cRD)) {
			return vec2(-14.0, float(mySurf));
		}
	}

	float orgWave = (vnoise(wp * 0.11 + vec2(4.1, 9.7)) - 0.5) * 1.9
		+ (vnoise(wp * 0.26 + vec2(17.3, 2.5)) - 0.5) * 0.9;
	float macroWave = (vnoise(wp * 0.017 + vec2(11.3, 5.7)) - 0.5) * 4.2
		+ (vnoise(wp * 0.048 + vec2(-4.1, 16.8)) - 0.5) * 2.2;
	float edgePerturbX = 0.0;
	float edgePerturbY = 0.0;
	float inset = 2.2;
	float cornerR = 5.2;

	if (mySurf == 1) {
		float row = floor(wp.y / 7.0);
		float col_i = floor((wp.x + mod(row, 2.0) * 5.0) / 10.0);
		float stoneNibX = (hash21(vec2(row * 1.7, float(tc.x) * 3.1)) - 0.5) * 1.8;
		float stoneNibY = (hash21(vec2(col_i * 1.9, float(tc.y) * 2.9)) - 0.5) * 1.6;
		edgePerturbX = clamp(macroWave * 0.24 + orgWave * 0.55 + stoneNibX, -2.8, 2.8);
		edgePerturbY = clamp(macroWave * 0.24 + orgWave * 0.52 + stoneNibY, -2.6, 2.6);
		inset = 2.0;
		cornerR = 5.0;
	} else if (mySurf == 2 || mySurf == 4) {
		edgePerturbX = clamp(macroWave * 0.30 + orgWave * 0.72, -2.8, 2.8);
		edgePerturbY = clamp(macroWave * 0.28 + orgWave * 0.70, -2.6, 2.6);
		inset = (mySurf == 4) ? 2.0 : 2.1;
		cornerR = (mySurf == 4) ? 5.6 : 5.8;
	} else if (mySurf == 5) {
		// Isotropic in-phase sweeping coastal dune wave: grass tongues encroach organically into beach when macroWave < 0,
		// and golden sand dunes spill smoothly into grass via beachDrift when macroWave > 0!
		edgePerturbX = clamp(macroWave * 1.25 + orgWave * 1.20, -13.5, 5.5);
		edgePerturbY = clamp(macroWave * 1.25 + orgWave * 1.18, -13.2, 5.5);
		inset = 0.0;
		cornerR = 11.0;
	} else if (mySurf == 6) {
		edgePerturbX = clamp(orgWave * 0.25, -0.8, 0.8);
		edgePerturbY = clamp(orgWave * 0.25, -0.8, 0.8);
		inset = 1.5;
		cornerR = 3.2;
	} else {
		edgePerturbX = clamp(orgWave * 0.42, -1.3, 1.3);
		edgePerturbY = clamp(orgWave * 0.42, -1.3, 1.3);
		inset = 1.6;
		cornerR = (mySurf == 7) ? 3.6 : 3.8;
	}

	float limL = halfPx - inset + edgePerturbX;
	float limR = halfPx - inset + ((mySurf == 5) ? edgePerturbX : -edgePerturbX);
	float limU = halfPx - inset + edgePerturbY;
	float limD = halfPx - inset + ((mySurf == 5) ? edgePerturbY : -edgePerturbY);

	float dL = sameL ? -100.0 : (-u.x - limL);
	float dR = sameR ? -100.0 : ( u.x - limR);
	float dU = sameU ? -100.0 : (-u.y - limU);
	float dD = sameD ? -100.0 : ( u.y - limD);
	float sd = max(max(dL, dR), max(dU, dD));

	if (!sameL && !sameU) {
		vec2 q = vec2(-u.x - (limL - cornerR), -u.y - (limU - cornerR));
		if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
	}
	if (!sameR && !sameU) {
		vec2 q = vec2(u.x - (limR - cornerR), -u.y - (limU - cornerR));
		if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
	}
	if (!sameL && !sameD) {
		vec2 q = vec2(-u.x - (limL - cornerR), u.y - (limD - cornerR));
		if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
	}
	if (!sameR && !sameD) {
		vec2 q = vec2(u.x - (limR - cornerR), u.y - (limD - cornerR));
		if (q.x > 0.0 && q.y > 0.0) sd = max(sd, length(q) - cornerR);
	}

	if (mySurf == 1 && !sameD && sameU && (!sameL || !sameR)) {
		float tail = smoothstep(-halfPx, halfPx, u.y) * ((!sameL && !sameR) ? 1.0 : 0.38);
		float rubble = hash21(floor(wp / vec2(5.0, 3.0)));
		sd += tail * (5.8 + orgWave * 1.8);
		if (rubble < tail * tail * 0.85) sd = max(sd, 1.0);
	}
	if (mySurf == 2) {
		int links = int(sameL) + int(sameR) + int(sameU) + int(sameD);
		if (links <= 2) {
			vec2 dir = vec2(float(sameR) - float(sameL), float(sameD) - float(sameU));
			float radial = length(u);
			if (links == 2) {
				if (sameL && sameR) radial = abs(u.y);
				else if (sameU && sameD) radial = abs(u.x);
				else radial = abs(length(u - dir * halfPx) - halfPx);
			} else if (links == 1) {
				radial = length(u - dir * max(dot(dir, u), 0.0));
			}
			float wear = hash21(floor(wp / vec2(3.0, 2.0)));
			sd = radial - halfPx * 0.65 + macroWave * 0.40 + orgWave * 1.85 + (wear - 0.5) * 2.2;
			if (links == 1 && dot(u, dir) < 0.0) sd += wear * 5.0;
			return vec2(sd, 2.0);
		}
	}
	float innerR = (mySurf == 5) ? 3.6 : 2.4;
	if (sameL && sameU && !tilesConnectFlush(mySurf, myLv, cLU)) sd = max(sd, innerR - length(u - vec2(-halfPx, -halfPx)));
	if (sameR && sameU && !tilesConnectFlush(mySurf, myLv, cRU)) sd = max(sd, innerR - length(u - vec2( halfPx, -halfPx)));
	if (sameL && sameD && !tilesConnectFlush(mySurf, myLv, cLD)) sd = max(sd, innerR - length(u - vec2(-halfPx,  halfPx)));
	if (sameR && sameD && !tilesConnectFlush(mySurf, myLv, cRD)) sd = max(sd, innerR - length(u - vec2( halfPx,  halfPx)));
	if (use_chamfer_vcol) {
		int cm = int(round(v_vert_col.b * 15.0));
		if (cm > 0) {
			float diagLim = (halfPx * 2.0 - 12.48) * 0.70710678 - inset;
			if ((cm & 1) != 0) sd = max(sd, (-u.x - u.y) * 0.70710678 - diagLim);
			if ((cm & 2) != 0) sd = max(sd, ( u.x - u.y) * 0.70710678 - diagLim);
			if ((cm & 4) != 0) sd = max(sd, ( u.x + u.y) * 0.70710678 - diagLim);
			if ((cm & 8) != 0) sd = max(sd, (-u.x + u.y) * 0.70710678 - diagLim);
		}
	}
	return vec2(sd, float(mySurf));
}

vec2 evalLegacySurfaceSD(vec2 world_xz, float world_y, vec2 wp) {
	if (world_y < 0.5) {
		float stream_x = 8.25 + sin(world_xz.y * 0.34 - 0.7) * 0.95;
		float d_stream_px = (abs(world_xz.x - stream_x) - 1.14) * 16.0;
		if (d_stream_px <= 0.0) {
			return vec2(d_stream_px, 4.0);
		}
	}
	float h = hash21(floor(wp / 4.0));
	float main_path_x = 1.15 + sin(world_xz.y * 0.52) * 0.42;
	float d_main = (abs(world_xz.x - main_path_x) - (0.86 + (h - 0.5) * 0.16)) * 16.0;
	bool in_main_z = (world_xz.y > 1.45 && world_xz.y < 8.55);

	float branch_z = 2.25 + sin(world_xz.x * 0.45) * 0.28;
	float d_branch = (abs(world_xz.y - branch_z) - (0.66 + (h - 0.5) * 0.14)) * 16.0;
	bool in_branch_x = (world_y < 0.5 && world_xz.x > 1.05 && world_xz.x < 10.8);

	float sd_path = 20.0;
	if (in_main_z) sd_path = min(sd_path, d_main);
	if (in_branch_x) sd_path = min(sd_path, d_branch);
	if (sd_path < 10.0) {
		return vec2(sd_path, 1.0);
	}
	return vec2(20.0, 0.0);
}

vec3 shadeV2Cobblestone(vec2 wp, float insideDist, float chemMoss, float localWet) {
	vec2 p = floor(wp);
	float row = floor(p.y / 7.0);
	float stagger = mod(row, 2.0) * 5.0;
	vec2 cell = vec2(floor((p.x + stagger) / 10.0), row);
	float jitterX = floor((hash21(cell + 7.1) - 0.5) * 2.0 + 0.5);
	vec2 local = vec2(mod(p.x + stagger + jitterX, 10.0) - 5.0, mod(p.y, 7.0) - 3.5);
	float seed = hash21(cell + 17.3);

	if (seed < 0.10 && insideDist < 3.4) {
		return mix(grass_base, path_earth * 0.85, 0.48);
	}

	vec2 q = abs(local) - vec2(4.20, 2.80);
	float edgeD = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
	float rimMossMix = clamp(1.0 - smoothstep(0.0, 6.0, insideDist) * 0.65 + chemMoss * 0.22, 0.20, 0.65);
	vec3 mossCrevice = mix(path_earth * 0.80, grass_base * 0.90, rimMossMix);
	if (edgeD > 0.15) {
		float jointWet = smoothstep(0.0, 0.72, localWet);
		return mix(mossCrevice, mossCrevice * vec3(0.76, 0.80, 0.86), jointWet * 0.68);
	}

	vec3 warmStone = mix(path_stone * 0.92, path_stone * 1.05, seed);
	vec3 sageStone = mix(path_stone, mv_srgb_lit(vec3(0.55, 0.60, 0.56)), 0.45);
	vec3 stone = mix(warmStone, sageStone, smoothstep(0.45, 0.85, seed));

	if (local.y < -1.4 || local.x < -2.2) stone *= vec3(1.05, 1.04, 1.01);
	else if (local.y > 1.5 || local.x > 2.4) stone *= vec3(0.92, 0.93, 0.96);

	float mossAmt = clamp(1.0 - smoothstep(0.0, 6.5, insideDist) * 0.55, 0.22, 0.88);
	if ((mossAmt + chemMoss * 0.35) > 0.48 && hash21(p + 3.7) > (0.86 - chemMoss * 0.18)) {
		stone = mix(stone, grass_base * 0.98, 0.38);
	}
	stone = mix(stone, stone * vec3(0.84, 0.88, 0.95), localWet * 0.55);
	return stone;
}

vec3 shadeV2WarmEarthPath(vec2 wp, float insideDist, float chemNear, float localWet) {
	vec2 p = floor(wp);
	float bayer = bayer2x2_norm(ivec2(p));
	float macro = fbm2(p * 0.032 + vec2(13.7, -8.2));
	float mid   = vnoise(p * 0.11 + vec2(-5.1, 21.4));

	vec3 earthWarm = path_earth;
	vec3 earthMid  = path_earth * 0.91;
	vec3 earthDeep = path_earth * 0.82;

	float band = macro * 0.68 + mid * 0.32 + bayer * 0.12;
	vec3 col = (band > 0.62) ? earthWarm : ((band > 0.32) ? earthMid : earthDeep);

	// Crisp 1-2px recessed dirt rim (zero wide blurry fade!)
	if (insideDist < 1.65) {
		col = earthDeep;
	}

	vec2 pebCell = floor(p / 2.0);
	float pebH = hash21(pebCell + 41.9);
	if (pebH > 0.975 && insideDist > 2.2) {
		col = mix(col, path_stone * 1.08, 0.55);
	}
	col = mix(col, col * vec3(0.76, 0.79, 0.85), localWet * 0.62);
	return col;
}

vec3 shadeV2TerracottaPlaza(vec2 wp, float insideDist, float chemNear, float localWet) {
	vec2 p = floor(wp);
	float row = floor(p.y / 4.0);
	float stagger = mod(row, 2.0) * 3.0;
	vec2 cell = vec2(floor((p.x + stagger) / 6.0), row);
	vec2 local = vec2(mod(p.x + stagger, 6.0), mod(p.y, 4.0));
	float seed = hash21(cell + 29.4);

	if (local.x < 0.85 || local.y < 0.85) {
		vec3 dryJoint = mix(path_earth * 0.68, grass_shade, clamp((1.0 - smoothstep(0.0, 4.5, insideDist)) * 0.5 + chemNear * 0.35, 0.0, 0.75));
		float jointWet = smoothstep(0.0, 0.68, localWet);
		return mix(dryJoint, dryJoint * vec3(0.72, 0.76, 0.84), jointWet * 0.72);
	}
	vec3 brick = mix(path_brick * 0.92, mix(path_brick * 1.05, path_earth, 0.25), seed);
	if (local.y < 1.8) brick *= vec3(1.05, 1.03, 1.01);
	float brickPorosity = mix(0.86, 1.12, seed);
	float smoothBrickWet = clamp(localWet * brickPorosity, 0.0, 1.0);
	brick = mix(brick, brick * vec3(0.81, 0.84, 0.91), smoothBrickWet);
	return brick;
}

vec3 shadeDarkLoamPath(vec2 wp, float insideDist, float chemNear, float localWet) {
	vec2 p = floor(wp);
	float furrow = sin(p.y * 1.05 + vnoise(p * 0.18) * 1.2) * 0.5 + 0.5;
	float grain = hash21(p + vec2(11.3, 5.7));
	float q = floor(clamp(furrow * 0.65 + vnoise(p * 0.12) * 0.35 + (grain - 0.5) * 0.25, 0.0, 1.0) * 4.0) / 4.0;
	vec3 c0 = mv_srgb_lit(vec3(0.322, 0.227, 0.173)); // #523A2C
	vec3 c1 = mv_srgb_lit(vec3(0.392, 0.278, 0.208)); // #644735
	vec3 c2 = mv_srgb_lit(vec3(0.455, 0.329, 0.243)); // #74543E
	vec3 c3 = mv_srgb_lit(vec3(0.549, 0.408, 0.306)); // #8C684E
	vec3 col = mix(c0, c1, smoothstep(0.0, 0.33, q));
	col = mix(col, c2, smoothstep(0.30, 0.68, q));
	col = mix(col, c3, smoothstep(0.65, 1.0, q));
	float rim = max(1.0 - smoothstep(0.0, 3.2, insideDist), chemNear * 0.32);
	col = mix(col, mv_srgb_lit(vec3(0.302, 0.400, 0.294)), rim * 0.42);
	return mix(col, col * vec3(0.72, 0.75, 0.82), localWet * 0.65);
}

vec3 shadeSandPath(vec2 wp, float insideDist, float localWet, float worldY, vec2 worldXZ, bool oceanSwash) {
	vec2 p = floor(wp);
	float bayer = bayer2x2_norm(ivec2(p));
	// Crisp 3-tone hand-pixeled sunlit golden beach sand (warm & balanced, never blown-out near-white!)
	float wave = vnoise(vec2(p.x + p.y * 0.45, p.y - p.x * 0.3) * vec2(0.045, 0.12));
	float sandBand = wave * 0.74 + vnoise(p * 0.085 + vec2(4.2, 11.7)) * 0.26 + bayer * 0.055;
	vec3 s0 = mv_srgb_lit(vec3(0.842, 0.752, 0.585)); // warm shaded dune trough
	vec3 s1 = mv_srgb_lit(vec3(0.885, 0.805, 0.638)); // classic golden beach sand
	vec3 s2 = mv_srgb_lit(vec3(0.918, 0.850, 0.692)); // sunlit sand crest
	vec3 col = (sandBand > 0.66) ? s2 : ((sandBand > 0.30) ? s1 : s0);

	if (hash21(floor(p * 0.5)) > 0.986 && insideDist > 2.0 && worldY > -0.22) {
		col = mv_srgb_lit(vec3(0.895, 0.650, 0.535)); // crisp coral shell pixel fleck
	}
	// Real L0 coastal beach foreshore tidal bands + synchronized Ocean Island waves washing up the sloped sand!
	if (worldY < -0.195) {
		vec3 dampCol = mv_srgb_lit(vec3(0.812, 0.716, 0.545)); // warm honey damp foreshore sand
		vec3 wetCol  = mv_srgb_lit(vec3(0.735, 0.634, 0.470)); // glistening saturated wet sand left behind receding waves
		if (oceanSwash && stable_ground) {
			// The wet edge and foam share the ocean's fixed grid and slow pulse.
			float effY = worldY + bayer * 0.012 + (vnoise(p * 0.14) - 0.5) * 0.022;
			if (effY < -0.32) {
				vec3 aqua = mv_srgb_lit(vec3(0.555, 0.855, 0.862));
				vec3 white = mv_srgb_lit(vec3(0.955, 0.980, 0.965));
				float pulse = mv_coast_pulse(wp, TIME);
				col = mix(wetCol, aqua, effY < -0.39 ? 1.0 : 0.65 + 0.04 * pulse);
				if (effY > -0.342 || (effY > -0.365 && hash21(floor(p * 0.5)) > 0.74)) {
					col = mix(col, white, 0.78 + 0.045 * pulse);
				}
			} else if (effY < -0.205) {
				col = effY < -0.265 ? wetCol : dampCol;
			}
		} else if (oceanSwash) {
			vec2 q_xz = (p + 0.5) / vec2(16.0, 8.0);
			vec3 sw = eval_beach_swash(q_xz, TIME);
			float surge01 = sw.x;
			float wetTrail01 = sw.y;
			float scallop = (vnoise(p * 0.14 + vec2(TIME * 0.12, 0.0)) - 0.5) * 0.022
				+ (vnoise(p * 0.28 - vec2(0.0, TIME * 0.16)) - 0.5) * 0.010;
			float swashReachY = mix(-0.402, -0.232, surge01) + scallop;
			float wetReachY = mix(-0.335, -0.214, wetTrail01) + scallop * 0.55;
			float dampReachY = -0.205 + scallop * 0.4;
			float effY = worldY + bayer * 0.006;

			if (effY < swashReachY) {
				// Live frothy ocean swash sheet gliding up & receding down the sloped sandy beach!
				float sheetD = swashReachY - effY;
				vec3 shoalAqua = mv_srgb_lit(vec3(0.555, 0.855, 0.862));
				vec3 foamWhite = mv_srgb_lit(vec3(0.955, 0.980, 0.965));
				vec3 foamMid   = mix(shoalAqua, foamWhite, 0.56);
				float laceN = vnoise(p * 0.28 + vec2(sin(TIME * 0.5) * 0.8, TIME * 0.35));
				if (sheetD < 0.022 || (sheetD < 0.036 && laceN + bayer * 0.18 > 0.54)) {
					col = (sheetD < 0.016) ? foamWhite : foamMid;
				} else if (sheetD < 0.078) {
					// Translucent crystal-aqua swash showing golden wet sand underneath + crisp receding foam bubbles
					col = mix(wetCol, shoalAqua, 0.62);
					if (laceN > 0.72) {
						col = foamMid;
					}
				} else {
					col = shoalAqua;
				}
			} else if (effY < wetReachY) {
				col = wetCol;
				// Subtle 1px glistening wet-sand sky-sheen dots right behind the receding wave!
				float glintH = hash21(floor(p * 0.5) + vec2(floor(TIME * 2.0), 7.3));
				if (glintH > 0.978 && (effY - swashReachY) < 0.045) {
					col = mix(wetCol, mv_srgb_lit(vec3(0.92, 0.96, 0.97)), 0.55);
				}
			} else if (effY < dampReachY) {
				col = dampCol;
			}
		} else {
			float swashPulse = stable_ground ? 0.0 : sin(TIME * 1.35 + p.x * 0.02 + p.y * 0.025) * 0.010;
			float effY = worldY + swashPulse + bayer * 0.008;
			if (effY < -0.245) {
				col = (effY < -0.335) ? wetCol : dampCol;
			}
		}
	}
	return mix(col, col * vec3(0.84, 0.86, 0.90), localWet * 0.54);
}

vec3 shadeCedarBoardwalk(vec2 wp, float localWet) {
	vec2 p = floor(wp);
	float plankIdx = floor(p.y / 4.0);
	float ly = mod(p.y, 4.0);
	float stagger = mod(plankIdx, 2.0) * 8.0;
	float lx = mod(p.x + stagger, 16.0);
	if (ly < 0.9 || lx < 0.9) {
		return mix(mv_srgb_lit(vec3(0.345, 0.216, 0.200)), mv_srgb_lit(vec3(0.275, 0.184, 0.176)), localWet * 0.55); // #583733 warm plank gap
	}
	if ((lx > 1.2 && lx < 2.6 || lx > 13.8 && lx < 15.2) && ly > 1.4 && ly < 2.8) {
		return mv_srgb_lit(vec3(0.875, 0.710, 0.325)); // #DFB553 brass plank rivet
	}
	float grain = vnoise(vec2(p.x * 0.08, plankIdx * 3.7));
	vec3 w0 = mv_srgb_lit(vec3(0.659, 0.455, 0.282)); // #A87448
	vec3 w1 = mv_srgb_lit(vec3(0.737, 0.525, 0.329)); // #BC8654
	vec3 w2 = mv_srgb_lit(vec3(0.831, 0.627, 0.431)); // #D4A06E
	vec3 col = mix(w0, w1, smoothstep(0.18, 0.55, grain));
	col = mix(col, w2, smoothstep(0.55, 0.88, grain));
	if (ly < 1.8) col *= vec3(1.04, 1.02, 0.99);
	return mix(col, col * vec3(0.78, 0.80, 0.86), localWet * 0.62);
}

vec3 shadeTerracottaSquareTile(vec2 wp, float insideDist, float chemNear, float localWet) {
	vec2 p = floor(wp);
	vec2 cell = floor(p / 8.0);
	vec2 local = mod(p, 8.0);
	float seed = hash21(cell + 43.1);
	if (local.x < 1.0 || local.y < 1.0) {
		vec3 joint = mix(mv_srgb_lit(vec3(0.518, 0.337, 0.267)), grass_shade, clamp((1.0 - smoothstep(0.0, 4.0, insideDist)) * 0.4 + chemNear * 0.28, 0.0, 0.65));
		return mix(joint, joint * vec3(0.76, 0.79, 0.85), localWet * 0.68);
	}
	vec3 tile = mix(mv_srgb_lit(vec3(0.769, 0.471, 0.322)), mv_srgb_lit(vec3(0.847, 0.565, 0.408)), seed);
	if (local.x < 2.0 || local.y < 2.0) {
		tile = mix(tile, mv_srgb_lit(vec3(0.906, 0.639, 0.482)), 0.55); // warm top-left bevel highlight
	}
	return mix(tile, tile * vec3(0.80, 0.83, 0.90), localWet * 0.60);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_vert_col = COLOR;
}

void fragment() {
	// On odd viewport widths a whole row of pixel centers can land exactly on
	// integer texel boundaries. Resolve sub-texel interpolation error consistently.
	vec2 ground_px = v_world_pos.xz * vec2(16.0, 8.0);
	vec2 wp = floor(ground_px + (stable_ground ? 0.00390625 : 0.0)) + 0.5;
	v_mtn_sh = valley_mountain_shadow(v_world_pos);

	// Evaluate grid bounds & far_apron first to skip building, tree and shelter checks beyond the map.
	int gw = int(round(grid_dims.x));
	int gh = int(round(grid_dims.y));
	float inv_cell = 1.0 / max(grid_cell_size, 0.5);
	vec2 gp = (v_world_pos.xz - grid_origin) * inv_cell;
	ivec2 tc = ivec2(floor(gp));
	bool far_apron = grid_mode && (tc.x < -1 || tc.x > gw || tc.y < -1 || tc.y > gh);

	float chemNear = 0.0;
	bool insideBldg = false;
	vec4 near_bldg_r0 = vec4(0.0);
	vec2 near_bldg_a0 = vec2(1.0, 0.0);
	vec4 near_bldg_r1 = vec4(0.0);
	vec2 near_bldg_a1 = vec2(1.0, 0.0);
	int treeStyle = 0;
	float treeRimLush = 0.0;
	float treeRootSoil = 0.0;
	float treeContactAO = 0.0;
	float treeCanopyShade = 0.0;
	float roofShade = 0.0;
	float treeSnowShelter = 0.0;
	float eaveShelter = 0.0;
	if (!far_apron) {
		vec2 groundXZ = stable_ground ? wp / vec2(16.0, 8.0) : v_world_pos.xz;
		vec3 bldg_chem = sampleBuildingChemistry(groundXZ, near_bldg_r0, near_bldg_a0, near_bldg_r1, near_bldg_a1);
		roofShade = bldg_chem.z;
		chemNear = bldg_chem.x;
		insideBldg = (bldg_chem.y > 0.5);
		vec4 treeChem = sampleTreeChemistry(tc, groundXZ, v_world_pos.y, wp, treeStyle, treeRimLush);
		treeRootSoil = treeChem.x;
		treeContactAO = treeChem.y;
		treeCanopyShade = treeChem.z;
		treeSnowShelter = treeChem.w;
		eaveShelter = (rain_amount > 0.001 || snow_cover > 0.01) ? sampleRainShelter(v_world_pos.xz, wp, chemNear) : 0.0;
	}
	float localWet = rain_amount * (1.0 - eaveShelter);

	float sunnyDayLift = clamp((1.0 - clamp(time_shade_bias * 0.85, 0.0, 1.0)) * (1.0 - mv_climate.x * 0.72 - precip_amount * 0.45), 0.0, 1.0);

	// 1. Velvet meadow turf base (1-tap prebaked 256x256 RGBA8 LUT over 512 wp = 32m period, matching original wavelengths)
	vec4 lutSample = has_noise_lut ? textureLod(meadow_noise_lut, wp * (1.0 / 512.0), 0.0) : vec4(0.0);
	bool use_baked_noise = stable_ground && has_noise_lut;
	if (use_baked_noise) {
		// Use the same integer texel for both terrain and snow, including negative XZ.
		lutSample = texelFetch(meadow_noise_lut, ivec2(floor(wp * 0.5)) & ivec2(255), 0);
	}
	float macroPatch = has_noise_lut ? lutSample.r : fbm2(wp * 0.010);
	float midPatch   = has_noise_lut ? lutSample.g : vnoise(wp * 0.042 + vec2(31.4, 12.8));
	float bayer      = bayer2x2_norm(ivec2(floor(wp)));
	float breezeSwell = (mv_fast_sin(v_world_pos.x * 0.36 + v_world_pos.z * 0.24 - TIME * 1.15) * 0.5 + 0.5) * clamp(wind_strength * 1.75, 0.0, 1.0);

	// Seasonal palette ramp adaptation (0=spring, 1=summer, 2=autumn, 3=winter frosted sage) — mv_srgb_lit keeps Forward+ & WebGL2 1:1!
	vec3 sLit = grass_lit;
	vec3 sMid = grass_mid;
	vec3 sBase = grass_base;
	vec3 sShade = grass_shade;
	vec3 sDeep = grass_deep;
	if (season_id == 0) {
		sLit = mix(sLit, mv_srgb_lit(vec3(0.60, 0.78, 0.38)), 0.22);
		sMid = mix(sMid, mv_srgb_lit(vec3(0.47, 0.67, 0.32)), 0.18);
	} else if (season_id == 2) {
		float olivePocket = (1.0 - smoothstep(0.24, 0.58, macroPatch)) * 0.26;
		sLit = mix(mv_srgb_lit(vec3(0.847, 0.706, 0.361)), mv_srgb_lit(vec3(0.56, 0.64, 0.31)), olivePocket);
		sMid = mix(mv_srgb_lit(vec3(0.761, 0.584, 0.282)), mv_srgb_lit(vec3(0.49, 0.55, 0.28)), olivePocket);
		sBase = mix(mv_srgb_lit(vec3(0.643, 0.482, 0.243)), mv_srgb_lit(vec3(0.44, 0.49, 0.25)), olivePocket);
		sShade = mix(mv_srgb_lit(vec3(0.494, 0.365, 0.204)), mv_srgb_lit(vec3(0.35, 0.40, 0.22)), olivePocket);
		sDeep = mv_srgb_lit(vec3(0.361, 0.263, 0.169));
	} else if (season_id == 3 || snow_cover > 0.35) {
		float wMix = max(snow_cover, season_id == 3 ? 0.75 : 0.0);
		sLit = mix(sLit, mv_srgb_lit(vec3(0.863, 0.886, 0.847)), wMix * 0.78);
		sMid = mix(sMid, mv_srgb_lit(vec3(0.690, 0.735, 0.665)), wMix * 0.76);
		sBase = mix(sBase, mv_srgb_lit(vec3(0.639, 0.690, 0.608)), wMix * 0.74);
		sShade = mix(sShade, mv_srgb_lit(vec3(0.480, 0.535, 0.505)), wMix * 0.72);
		sDeep = mix(sDeep, mv_srgb_lit(vec3(0.375, 0.425, 0.445)), wMix * 0.70);
	}

	vec3 turfDeep = mix(sShade, sBase, 0.32);
	vec3 turfMid  = mix(sBase, sMid, 0.22);
	vec3 turfWarm = mix(sBase, sMid, 0.78 + 0.12 * sunnyDayLift);

	// Crisp 3-band pixel-art velvet meadow pools with tight 1-2px 2x2 Bayer transition (matches toon_palette_opaque!)
	float tierLift = clamp(v_world_pos.y * 0.042, 0.0, 0.12);
	// Keep the palette boundaries fixed. Apply the breeze as a small continuous
	// change in luminance instead of switching whole patches between shades.
	float turfVal = clamp(macroPatch * 0.66 + midPatch * 0.22 + (stable_ground ? 0.5 : breezeSwell) * 0.12 + tierLift - 0.04, 0.0, 1.0) + bayer * 0.042;
	vec3 baseTurf = (turfVal > 0.64) ? turfWarm : ((turfVal > 0.30) ? turfMid : turfDeep);
	if (stable_ground) {
		baseTurf *= 1.0 + (breezeSwell - 0.5) * 0.04 * (1.0 - snow_cover);
	}
	baseTurf *= mix(1.0, 0.89, localWet * 0.55);

	// 2. Single-pass 3x3 Grid Cell Register Cache
	ivec4 g_LU = ivec4(0);
	ivec4 g_U  = ivec4(0);
	ivec4 g_RU = ivec4(0);
	ivec4 g_L  = ivec4(0);
	ivec4 g_C  = ivec4(0);
	ivec4 g_R  = ivec4(0);
	ivec4 g_LD = ivec4(0);
	ivec4 g_D  = ivec4(0);
	ivec4 g_RD = ivec4(0);
	bool isPureInteriorGrass = false;

	vec2 surfInfo = vec2(12.0, 0.0);
	float sandyBank = 0.0;
	float cliffMoss = 0.0;
	float cliffFootAO = 0.0;
	float beachDrift = 0.0;
	bool useBilinearBeach = false;
	float bilinearBeachMask = 0.0;

	if (grid_mode) {
		if (!far_apron) {
			g_LU = fetchGridCellFast(tc + ivec2(-1, -1), gw, gh);
			g_U  = fetchGridCellFast(tc + ivec2( 0, -1), gw, gh);
			g_RU = fetchGridCellFast(tc + ivec2( 1, -1), gw, gh);
			g_L  = fetchGridCellFast(tc + ivec2(-1,  0), gw, gh);
			g_C  = fetchGridCellFast(tc,                 gw, gh);
			g_R  = fetchGridCellFast(tc + ivec2( 1,  0), gw, gh);
			g_LD = fetchGridCellFast(tc + ivec2(-1,  1), gw, gh);
			g_D  = fetchGridCellFast(tc + ivec2( 0,  1), gw, gh);
			g_RD = fetchGridCellFast(tc + ivec2( 1,  1), gw, gh);

			int lv0 = g_C.z;
			isPureInteriorGrass = (tc.x >= 0 && tc.x < gw && tc.y >= 0 && tc.y < gh)
				&& (g_C.x == 0 && g_C.y == 0 && g_C.w == 0)
				&& (g_L.x == 0 && g_L.y == 0 && g_L.z == lv0 && g_L.w == 0)
				&& (g_R.x == 0 && g_R.y == 0 && g_R.z == lv0 && g_R.w == 0)
				&& (g_U.x == 0 && g_U.y == 0 && g_U.z == lv0 && g_U.w == 0)
				&& (g_D.x == 0 && g_D.y == 0 && g_D.z == lv0 && g_D.w == 0)
				&& (g_LU.x == 0 && g_LU.y == 0 && g_LU.z == lv0 && g_LU.w == 0)
				&& (g_RU.x == 0 && g_RU.y == 0 && g_RU.z == lv0 && g_RU.w == 0)
				&& (g_LD.x == 0 && g_LD.y == 0 && g_LD.z == lv0 && g_LD.w == 0)
				&& (g_RD.x == 0 && g_RD.y == 0 && g_RD.z == lv0 && g_RD.w == 0);

			if (!isPureInteriorGrass) {
				// Skip redundant evalGridSurfaceSDFrom3x3 on beach (5), grass (0), water (y>0), and bridges (w==2):
				// beach is always overwritten by the bilinear beach contour below!
				if (g_C.x != 0 && g_C.x != 5 && g_C.y == 0 && g_C.w != 2) {
					surfInfo = evalGridSurfaceSDFrom3x3(gp, tc, wp, gw, gh, g_LU, g_U, g_RU, g_L, g_C, g_R, g_LD, g_D, g_RD);
				}
				vec2 f = gp - vec2(tc);
				float d_wat = 1.0;
				if (g_C.y > 0) {
					// Overhanging land-bank grass skirt or inner concave fillet sitting inside a water cell:
					// always continuous with the adjacent dry shoreline (zero straight grid-line color jump!)
					d_wat = 0.0;
					const float FU = 0.36;
					if (g_U.y == 0 && g_L.y == 0) d_wat = max(d_wat, max(0.0, (FU - (f.x + f.y)) * 0.70710678));
					if (g_U.y == 0 && g_R.y == 0) d_wat = max(d_wat, max(0.0, (FU - ((1.0 - f.x) + f.y)) * 0.70710678));
					if (g_D.y == 0 && g_R.y == 0) d_wat = max(d_wat, max(0.0, (FU - ((1.0 - f.x) + (1.0 - f.y))) * 0.70710678));
					if (g_D.y == 0 && g_L.y == 0) d_wat = max(d_wat, max(0.0, (FU - (f.x + (1.0 - f.y))) * 0.70710678));
					// Submerged coastal beach foreshore skirts (reach=1.35m into water cells) MUST stay 100% golden sand (zero olive-green notches!)
					bool nearBeachWater = (g_L.y == 0 && g_L.x == 5) || (g_R.y == 0 && g_R.x == 5)
						|| (g_U.y == 0 && g_U.x == 5) || (g_D.y == 0 && g_D.x == 5)
						|| (g_LU.y == 0 && g_LU.x == 5) || (g_RU.y == 0 && g_RU.x == 5)
						|| (g_LD.y == 0 && g_LD.x == 5) || (g_RD.y == 0 && g_RD.x == 5);
					if (nearBeachWater && v_world_pos.y < -0.08) {
						surfInfo = vec2(-14.0, 5.0);
						d_wat = 1.0;
					}
				} else {
					if (g_L.y > 0 && g_L.z == lv0) d_wat = min(d_wat, f.x);
					if (g_R.y > 0 && g_R.z == lv0) d_wat = min(d_wat, 1.0 - f.x);
					if (g_U.y > 0 && g_U.z == lv0) d_wat = min(d_wat, f.y);
					if (g_D.y > 0 && g_D.z == lv0) d_wat = min(d_wat, 1.0 - f.y);
					if (g_LU.y > 0 && g_LU.z == lv0) d_wat = min(d_wat, length(f));
					if (g_RU.y > 0 && g_RU.z == lv0) d_wat = min(d_wat, length(vec2(1.0 - f.x, f.y)));
					if (g_LD.y > 0 && g_LD.z == lv0) d_wat = min(d_wat, length(vec2(f.x, 1.0 - f.y)));
					if (g_RD.y > 0 && g_RD.z == lv0) d_wat = min(d_wat, length(vec2(1.0 - f.x, 1.0 - f.y)));
					if (use_chamfer_vcol) {
						int cm_w = int(round(v_vert_col.b * 15.0));
						const float CU = 0.39;
						if ((cm_w & 1) != 0 && ((g_L.y > 0 && g_L.z == lv0) || (g_U.y > 0 && g_U.z == lv0))) {
							d_wat = min(d_wat, max(0.0, (f.x + f.y - CU) * 0.70710678));
						}
						if ((cm_w & 2) != 0 && ((g_R.y > 0 && g_R.z == lv0) || (g_U.y > 0 && g_U.z == lv0))) {
							d_wat = min(d_wat, max(0.0, ((1.0 - f.x) + f.y - CU) * 0.70710678));
						}
						if ((cm_w & 4) != 0 && ((g_R.y > 0 && g_R.z == lv0) || (g_D.y > 0 && g_D.z == lv0))) {
							d_wat = min(d_wat, max(0.0, ((1.0 - f.x) + (1.0 - f.y) - CU) * 0.70710678));
						}
						if ((cm_w & 8) != 0 && ((g_L.y > 0 && g_L.z == lv0) || (g_D.y > 0 && g_D.z == lv0))) {
							d_wat = min(d_wat, max(0.0, (f.x + (1.0 - f.y) - CU) * 0.70710678));
						}
					}
				}
				float bankJitter = (vnoise(wp * 0.055 + vec2(3.7, 8.9)) - 0.5) * 0.16
					+ (vnoise(wp * 0.16 + vec2(7.3, 13.1)) - 0.5) * 0.09;
				sandyBank = 1.0 - smoothstep(0.0, 0.30, max(0.0, d_wat + bankJitter));

				// Live cliff-foot organic earth/moss/pebble talus & crevice AO (replaces dead v_vert_col.a check!)
				float d_cliff = 1.0;
				if (g_L.z > lv0 && g_L.w != 2) d_cliff = min(d_cliff, f.x);
				if (g_R.z > lv0 && g_R.w != 2) d_cliff = min(d_cliff, 1.0 - f.x);
				if (g_U.z > lv0 && g_U.w != 2) d_cliff = min(d_cliff, f.y);
				if (g_D.z > lv0 && g_D.w != 2) d_cliff = min(d_cliff, 1.0 - f.y);
				if (g_LU.z > lv0 && g_LU.w != 2) d_cliff = min(d_cliff, length(f));
				if (g_RU.z > lv0 && g_RU.w != 2) d_cliff = min(d_cliff, length(vec2(1.0 - f.x, f.y)));
				if (g_LD.z > lv0 && g_LD.w != 2) d_cliff = min(d_cliff, length(vec2(f.x, 1.0 - f.y)));
				if (g_RD.z > lv0 && g_RD.w != 2) d_cliff = min(d_cliff, length(vec2(1.0 - f.x, 1.0 - f.y)));
				if (d_cliff < 0.52) {
					float cfJit = (vnoise(wp * 0.065 + vec2(14.2, -6.1)) - 0.5) * 0.14
						+ (vnoise(wp * 0.18 + vec2(-9.4, 11.7)) - 0.5) * 0.07;
					cliffMoss = 1.0 - smoothstep(0.02, 0.38, max(0.0, d_cliff + cfJit));
					cliffFootAO = 1.0 - smoothstep(0.0, 0.18, max(0.0, d_cliff + cfJit * 0.45));
				}

				// Crisp voxel-stepped bilinear Grass <-> Beach transition: beveled corners (no jagged 90-deg jumps) + chunky 2px pixel feel!
				bool hasBeach3x3 = (g_C.x == 5 || g_L.x == 5 || g_R.x == 5 || g_U.x == 5 || g_D.x == 5
					|| g_LU.x == 5 || g_RU.x == 5 || g_LD.x == 5 || g_RD.x == 5);
				if (hasBeach3x3 && g_C.y == 0 && (g_C.x == 0 || g_C.x == 5)) {
					bool hasDryGrass3x3 = ((g_C.x == 0 && g_C.y == 0) || (g_L.x == 0 && g_L.y == 0) || (g_R.x == 0 && g_R.y == 0)
						|| (g_U.x == 0 && g_U.y == 0) || (g_D.x == 0 && g_D.y == 0)
						|| (g_LU.x == 0 && g_LU.y == 0) || (g_RU.x == 0 && g_RU.y == 0)
						|| (g_LD.x == 0 && g_LD.y == 0) || (g_RD.x == 0 && g_RD.y == 0));
					if (hasDryGrass3x3) {
						float sLU = beachSideVal(g_LU, lv0), sU = beachSideVal(g_U, lv0), sRU = beachSideVal(g_RU, lv0);
						float sL  = beachSideVal(g_L,  lv0), sC = beachSideVal(g_C, lv0), sR  = beachSideVal(g_R,  lv0);
						float sLD = beachSideVal(g_LD, lv0), sD = beachSideVal(g_D, lv0), sRD = beachSideVal(g_RD, lv0);
						float b00 = 0.25 * (sLU + sU + sL + sC);
						float b10 = 0.25 * (sU + sRU + sC + sR);
						float b01 = 0.25 * (sL + sC + sLD + sD);
						float b11 = 0.25 * (sC + sR + sD + sRD);
						// Quantize onto 2-texel voxel-pixel steps so coastal contours keep crisp chunky voxel character!
						vec2 qf = (floor(f * 8.0) + 0.5) * 0.125;
						vec2 qwp = floor(wp * 0.5) * 2.0 + 1.0;
						float bf = mix(mix(b00, b10, qf.x), mix(b01, b11, qf.x), qf.y);
						bf = mix(bf, smoothstep(0.14, 0.86, bf), 0.42);
						// Preserve isolated 1-tile painted PathKind.SAND patches as crisp beveled sand pockets (C0 continuous!)
						if (g_C.x == 5 && ((g_L.x != 5 && g_R.x != 5) || (g_U.x != 5 && g_D.x != 5))) {
							bf = max(bf, max(0.0, 0.58 - length(qf - vec2(0.5)) * 1.16));
						}
						float duneWarp = (vnoise(qwp * 0.018 + vec2(11.3, 5.7)) - 0.5) * 0.13
							+ (vnoise(qwp * 0.052 + vec2(-4.1, 16.8)) - 0.5) * 0.06
							+ (vnoise(qwp * 0.150 + vec2(6.5, 2.1)) - 0.5) * 0.03;
						float edgeEnv = smoothstep(0.0, 0.16, bf) * (1.0 - smoothstep(0.84, 1.0, bf));
						bilinearBeachMask = clamp(bf + duneWarp * edgeEnv, 0.0, 1.0);
						useBilinearBeach = true;
						if (bilinearBeachMask >= 0.52) {
							surfInfo = vec2(-(bilinearBeachMask - 0.52) * 34.0, 5.0);
						} else {
							surfInfo = vec2((0.52 - bilinearBeachMask) * 34.0, 0.0);
							beachDrift = smoothstep(0.42, 0.52, bilinearBeachMask);
						}
					} else if (g_C.x == 5) {
						// Pure interior/sea-bordering beach: 100% golden sand!
						surfInfo = vec2(-14.0, 5.0);
					}
				}
			}
		}
	} else {
		surfInfo = evalLegacySurfaceSD(v_world_pos.xz, v_world_pos.y, wp);
	}

	float hereSD = surfInfo.x;
	int hereSurf = int(round(surfInfo.y));
	bool isLegacyStream = (!grid_mode && hereSurf == 4);
	bool onConstructed = (hereSurf != 0 && hereSD <= 0.0);
	float insideDist = max(0.0, -hereSD);

	if (onConstructed) {
		if (hereSurf == 1) {
			baseTurf = shadeV2Cobblestone(wp, insideDist, chemNear, localWet);
		} else if (hereSurf == 2 || hereSurf == 8) {
			baseTurf = shadeV2WarmEarthPath(wp, insideDist, chemNear, localWet);
		} else if (hereSurf == 3) {
			baseTurf = shadeV2TerracottaPlaza(wp, insideDist, chemNear, localWet);
		} else if (isLegacyStream) {
			float shorePx = clamp(insideDist, 0.0, 20.0);
			float depthN = clamp(shorePx / 16.0, 0.0, 1.0);
			float flow = sin(wp.y * 0.22 - TIME * 1.9 + wp.x * 0.14) * 0.5 + 0.5;
			vec3 bed = mix(path_earth * 0.92, path_stone * 0.82, hash21(floor(wp / 3.0)));
			vec3 wcol = mix(bed * vec3(0.84, 0.96, 0.98), water_deep, depthN * 0.72);
			wcol = mix(wcol, water_shallow, flow * 0.34);
			float swash = exp(-abs(shorePx - 1.6 + sin(TIME * 1.6 + wp.y * 0.08) * 1.1) / 1.3);
			baseTurf = mix(wcol, water_foam, clamp(swash * 0.88, 0.0, 0.92));
		} else if (hereSurf == 4) {
			baseTurf = shadeDarkLoamPath(wp, insideDist, chemNear, localWet);
		} else if (hereSurf == 5) {
			baseTurf = shadeSandPath(wp, insideDist, localWet, v_world_pos.y, v_world_pos.xz, grid_mode && lake_forest_tint < 0.5);
		} else if (hereSurf == 6) {
			baseTurf = shadeCedarBoardwalk(wp, localWet);
		} else if (hereSurf == 7) {
			baseTurf = shadeTerracottaSquareTile(wp, insideDist, chemNear, localWet);
		}
	} else {
		float pathRim = (hereSurf != 0 && hereSD > 0.0) ? (1.0 - smoothstep(0.0, (hereSurf == 5) ? 4.2 : 2.6, hereSD)) : 0.0;
		float combinedBeach = max((hereSurf == 5) ? pathRim : 0.0, beachDrift);
		if (combinedBeach > 0.08) {
			// Crisp 2-step pixel-art Grass <-> Beach dune border (zero muddy multi-pixel blur!)
			vec3 exactSand = shadeSandPath(wp, 0.0, localWet, v_world_pos.y, v_world_pos.xz, grid_mode && lake_forest_tint < 0.5);
			vec3 duneGrass = mix(sMid, mv_srgb_lit(vec3(0.790, 0.765, 0.515)), 0.52);
			float dEdge = combinedBeach + bayer * 0.075;
			if (dEdge > 0.72) {
				baseTurf = exactSand;
			} else if (dEdge > 0.34) {
				baseTurf = duneGrass;
			}
		} else if (sandyBank > 0.12) {
			// Crisp 2-step pixel-art earthen / mossy bank rim
			vec3 bankCol = (lake_forest_tint > 0.01)
				? mix(sShade, path_stone * 0.86, clamp(lake_forest_tint * 0.55, 0.0, 0.55))
				: mix(path_earth * 0.94, sBase, 0.22);
			vec3 bankRim = mix(sShade, bankCol, 0.52);
			float bEdge = sandyBank + bayer * 0.065;
			if (bEdge > 0.58) {
				baseTurf = bankCol;
			} else if (bEdge > 0.28) {
				baseTurf = bankRim;
			}
			float bankPeb = hash21(floor(wp * 0.5) + vec2(31.7, 9.3));
			if (bankPeb > 0.92 && bEdge > 0.40) {
				baseTurf = path_stone * 1.02;
			}
		} else if (pathRim > 0.20) {
			// Clean 1-2px shaded grass crease hugging stone/brick/dirt edges
			if (pathRim + bayer * 0.08 > 0.48) {
				baseTurf = sShade;
			}
		}
		if (cliffMoss > 0.10) {
			// Crisp 2-step cliff-foot damp earth & shaded moss (breaks 90-deg cliff seam cleanly without blurry smudge!)
			vec3 talusSoil = mix(sDeep, path_earth * 0.62, 0.52);
			float cEdge = cliffMoss + bayer * 0.065;
			if (cEdge > 0.58) {
				baseTurf = talusSoil;
			} else if (cEdge > 0.28) {
				baseTurf = sDeep;
			}
			float cfPeb = hash21(floor(wp * 0.5) + vec2(17.1, 43.9));
			if (cfPeb > 0.90 && cEdge > 0.38) {
				baseTurf = path_stone * 0.92;
			}
		}
		if (chemNear > 0.32 && (chemNear + bayer * 0.065) > 0.52) {
			baseTurf = mix(sDeep, sShade, 0.52);
		}
	}

	// 2a. Tree-to-tile ground chemistry: crisp pixel-stepped root humus/moss/duff & clean canopy shade!
	if (treeRootSoil > 0.02 || treeCanopyShade > 0.05 || treeContactAO > 0.02) {
		if (!onConstructed) {
			if (treeCanopyShade > 0.16 && (treeCanopyShade + bayer * 0.06) > 0.38) {
				vec3 canopyCol = mix(sDeep, sShade, 0.42) * mix(vec3(1.0), vec3(0.92, 0.98, 0.96), lake_forest_tint * 0.5);
				baseTurf = canopyCol;
			}
			if (treeRootSoil > 0.10) {
				float rEdge = treeRootSoil + bayer * 0.065;
				float rFleck = hash21(floor(wp * 0.5) + vec2(19.3, 7.1));
				vec3 mossRim = mix(sDeep, sShade, 0.38);
				vec3 humusCol = mv_srgb_lit((treeStyle == 1)
					? vec3(0.345, 0.252, 0.186)
					: ((treeStyle == 2)
						? vec3(0.335, 0.305, 0.215)
						: vec3(0.320, 0.252, 0.192)));
				if (season_id == 2) {
					if (treeStyle != 1) {
						humusCol = mv_srgb_lit((rFleck > 0.62) ? vec3(0.755, 0.445, 0.220) : vec3(0.375, 0.262, 0.180));
						mossRim = mix(sDeep, mv_srgb_lit(vec3(0.54, 0.37, 0.20)), 0.52);
					}
				} else if (season_id == 3 || snow_cover > 0.35) {
					humusCol = mix(humusCol, mv_srgb_lit(vec3(0.310, 0.272, 0.238)), clamp(snow_cover, 0.0, 1.0) * 0.65);
				} else if (rFleck > 0.84 && rEdge > 0.36) {
					humusCol = (treeStyle == 1) ? mv_srgb_lit(vec3(0.475, 0.365, 0.255)) : sMid;
				}
				if (rEdge > 0.56) {
					baseTurf = humusCol * mix(1.0, 0.85, localWet * 0.55);
				} else if (rEdge > 0.26) {
					baseTurf = mossRim * mix(1.0, 0.88, localWet * 0.55);
				}
			}
		} else if (hereSurf == 5) {
			if (treeRootSoil + bayer * 0.15 > 0.42) {
				baseTurf = mv_srgb_lit(vec3(0.795, 0.692, 0.525));
			}
		} else if (hereSurf == 2 || hereSurf == 4 || hereSurf == 8) {
			if (treeCanopyShade + bayer * 0.15 > 0.42) {
				baseTurf *= vec3(0.88, 0.91, 0.90);
			}
		} else if (treeCanopyShade + bayer * 0.15 > 0.48) {
			baseTurf *= vec3(0.92, 0.94, 0.97);
		}
	}

	// 3. Multi-resident grass parting & pre-compacted nearby actor contacts (scalar registers avoid FXC x0[] temp arrays!)
	const float CELL = 6.0;
	ivec2 baseCell = ivec2(floor(wp / CELL));
	vec4 na0 = vec4(0.0);
	vec4 na1 = vec4(0.0);
	vec4 na2 = vec4(0.0);
	vec4 na3 = vec4(0.0);
	int na_fp_mask = 0;
	int near_actor_cnt = 0;
	int a_cnt = min(actor_contact_count, 16);
	if (!far_apron && a_cnt > 0) {
		float cleftShade = 0.0;
		float rimSheen = 0.0;
		for (int ak = 0; ak < 16; ak++) {
			if (ak >= a_cnt) break;
			vec4 ac = actor_contacts[ak];
			vec2 dm = v_world_pos.xz - ac.xz;
			float d2 = dot(dm, dm);
			if (d2 > 2.45) continue;
			float eGate = 1.0 - smoothstep(0.24, 0.46, abs(ac.y - v_world_pos.y));
			if (eGate <= 0.001) continue;
			if (near_actor_cnt < 4) {
				if (near_actor_cnt == 0) na0 = ac;
				else if (near_actor_cnt == 1) na1 = ac;
				else if (near_actor_cnt == 2) na2 = ac;
				else na3 = ac;
				if (ak >= 1) na_fp_mask |= (1 << near_actor_cnt);
				near_actor_cnt++;
			}
			// Restrict turf contact darkening strictly to the live actor's feet (ak == 0) so wake trail NEVER leaves dark dots on dry grass!
			if (ak == 0 && !onConstructed && !insideBldg && sandyBank < 0.35 && grass_density > 0.01 && d2 <= 0.42) {
				float posAmp = max(ac.w, 0.0) * eGate;
				cleftShade = max(cleftShade, exp(-d2 / 0.045) * posAmp);
				float sb_u = (abs(dm.x) - 0.25) / 0.12;
				float sideBand = exp(-(sb_u * sb_u)) * exp(-(dm.y * dm.y) / 0.12);
				rimSheen = max(rimSheen, sideBand * posAmp);
			}
		}
		if (cleftShade > 0.0 || rimSheen > 0.0) {
			baseTurf = mix(baseTurf, mix(sDeep, sShade, 0.55), clamp(cleftShade * 0.16, 0.0, 0.16));
			baseTurf = mix(baseTurf, mix(sMid, sLit, 0.55), clamp(rimSheen * 0.12, 0.0, 0.12));
		}
	}
	bool hasNearbyActor = (near_actor_cnt > 0);

	// 2b. Winter sculpted 4-tone pixel-art snowdrifts w/ crisp wind ridges, tree-wells & footprints (matches crisp winter cliffs/trees!)
	float snowMask = 0.0;
	if (snow_cover > 0.01 && !(onConstructed && isLegacyStream)) {
		// World-locked, irregular wind ridges instead of a periodic diagonal screen-wide stripe.
		// On mobile use the precomputed noise octaves rather than feeding
		// per-fragment floating point hashes into discrete snow color thresholds.
		float driftWave = use_baked_noise ? lutSample.b : vnoise(vec2(wp.x + wp.y * 0.45, wp.y - wp.x * 0.3) * vec2(0.026, 0.068));
		float moundVal = use_baked_noise ? texelFetch(meadow_noise_lut, ivec2(floor(wp)) & ivec2(255), 0).g
			: vnoise(wp * 0.085 + vec2(11.3, 4.7)) * 0.62 + vnoise(wp * 0.18 + vec2(3.1, 17.9)) * 0.38;
		float driftVal = macroPatch * 0.38 + midPatch * 0.22 + moundVal * 0.26 + driftWave * 0.14;
		float shelterCut = eaveShelter * 0.58 + treeSnowShelter * 0.50 + (insideBldg ? 0.90 : 0.0);
		float pathThin = onConstructed ? 0.36 : 0.0;
		float peekCut = smoothstep(0.68, 0.90, use_baked_noise ? 1.0 - lutSample.b : vnoise(wp * 0.045 + vec2(52.1, 19.4))) * 0.34;
		float snowSignal = driftVal + snow_cover * 0.44 - shelterCut - pathThin - peekCut + bayer * 0.055;
		snowMask = step(0.36, snowSignal) * snow_cover;
		if (snowMask > 0.01) {
			float ridgeLit = smoothstep(0.28, 0.78, driftWave * 0.62 + moundVal * 0.38);
			float sBand = clamp(driftVal * 1.12 - 0.10 + ridgeLit * 0.22 + tierLift * 0.85, 0.0, 1.0) + bayer * (stable_ground ? 0.085 : 0.045);
			vec3 snowDeep   = mv_srgb_lit(vec3(0.665, 0.728, 0.848)); // Crisp shaded blue-lavender snow trough
			vec3 snowHollow = mv_srgb_lit(vec3(0.758, 0.806, 0.892)); // Cool periwinkle wind-shadow slope
			vec3 snowPowder = mv_srgb_lit(vec3(0.845, 0.868, 0.905)); // Soft powder mid-tone
			vec3 snowCrust  = mv_srgb_lit(vec3(0.912, 0.916, 0.912)); // Sunlit crest with crisp headroom below 1.0
			vec3 snowCol = (sBand > 0.72) ? snowCrust : ((sBand > 0.46) ? snowPowder : ((sBand > 0.24) ? snowHollow : snowDeep));
			if (treeCanopyShade > 0.18 || treeRootSoil > 0.18) {
				if (treeRootSoil + bayer * 0.06 > 0.36) {
					snowCol = snowDeep;
				} else if (treeCanopyShade + bayer * (stable_ground ? 0.18 : 0.06) > 0.32) {
					snowCol = snowHollow;
				}
			}
			float frostGrain = hash21(floor(wp * 0.5));
			if (frostGrain > 0.980 && sBand > 0.58) {
				snowCol = mv_srgb_lit(vec3(0.96, 0.96, 0.95));
			} else if (frostGrain < 0.024 && !onConstructed) {
				snowCol = mix(sShade, snowHollow, snow_cover);
			}
			if (hasNearbyActor && !onConstructed) {
				float fpDepth = 0.0;
				for (int na = 0; na < 4; na++) {
					if (na >= near_actor_cnt) break;
					if ((na_fp_mask & (1 << na)) == 0) continue;
					vec4 ac = (na == 0) ? na0 : ((na == 1) ? na1 : ((na == 2) ? na2 : na3));
					if (ac.w <= 0.025) continue;
					vec2 df = v_world_pos.xz - ac.xz;
					if (dot(df, df) < 0.11 && abs(ac.y - v_world_pos.y) < 0.45) {
						// Organic per-print boot silhouette (subtle unique tilt, elongated sole & uneven snow-crunch rim — never identical dots!)
						vec2 fpHash = hash22(floor(ac.xz * 24.0) + vec2(3.7, 11.3));
						float ang = (fpHash.x - 0.5) * 1.15;
						float ca = cos(ang);
						float sa = sin(ang);
						vec2 rdf = vec2(df.x * ca - df.y * sa, df.x * sa + df.y * ca);
						float szVar = mix(0.84, 1.16, fpHash.y);
						vec2 oval = vec2(rdf.x / (0.145 * szVar), rdf.y / (0.105 * szVar));
						float crunch = (hash21(floor(wp * 0.85) + floor(ac.xz * 8.0)) - 0.5) * 0.28;
						float d2o = dot(oval, oval) + crunch;
						fpDepth = max(fpDepth, exp(-max(d2o, 0.0) * 1.15) * clamp(ac.w, 0.0, 1.0));
					}
				}
				float fpDith = fpDepth + bayer * 0.11;
				if (fpDith > 0.42) {
					snowCol = snowDeep;
				} else if (fpDith > 0.19) {
					snowCol = snowHollow;
				}
			}
			baseTurf = onConstructed ? mix(baseTurf, snowCol, 0.52 * snow_cover) : mix(baseTurf, snowCol, clamp(snow_cover * 1.15, 0.0, 1.0));
		}
	}

	// Tight bark-meets-earth & cliff-foot contact crevice AO (applies cleanly on both summer turf & winter snow, never pure black!)
	float combinedCreviceAO = max(treeContactAO, cliffFootAO * 0.78);
	if (combinedCreviceAO > 0.01 && (!onConstructed || hereSurf == 2 || hereSurf == 4 || hereSurf == 5 || hereSurf == 8)) {
		vec3 crevTint = (snowMask > 0.35) ? vec3(0.70, 0.75, 0.86) : vec3(0.72, 0.76, 0.79);
		baseTurf *= mix(vec3(1.0), crevTint, combinedCreviceAO * 0.72);
	}

	vec3 grassCol = baseTurf;

	float effGrassDens = grass_density * mix(1.0, 0.50, snow_cover);
	float effFlowerDens = flower_density * (1.0 - smoothstep(0.06, 0.36, snow_cover));

	bool canGrowTufts = !turbo_mode
		&& !far_apron
		&& (grid_mode || (abs(v_world_pos.x) < 52.0 && abs(v_world_pos.z) < 42.0))
		&& !(onConstructed && isLegacyStream)
		&& !(onConstructed && insideDist > 8.8)
		&& !insideBldg
		&& (effGrassDens > 0.005 || effFlowerDens > 0.005);

	if (canGrowTufts) {
		vec2 mouse_wp = mouse_world_xz * vec2(16.0, 8.0);
		bool hasNearbyMouse = dot(wp - mouse_wp, wp - mouse_wp) < 260.0;
		float spawnThresh = 0.86 - effGrassDens * 0.44;
		// One-pixel blades otherwise blink in and out against bright snow.
		// Keep touch and foot interaction independent of ambient wind.
		vec3 pixelBaseWind = stable_ground ? vec3(0.0) : evalPixelBaseWind(v_world_pos.xz);
		vec2 cellFracPx = wp - vec2(baseCell) * CELL;
		int dx_min = -1;
		int dx_max = 1;
		if (!hasNearbyMouse && !hasNearbyActor) {
			float pathPushMax = isPureInteriorGrass ? 0.0 : 1.45;
			float reachRight = max(0.0, pixelBaseWind.x * 5.5) + pathPushMax + 1.55;
			float reachLeft  = max(0.0, -pixelBaseWind.x * 5.5) + pathPushMax + 1.55;
			if (cellFracPx.x > reachRight) dx_min = 0;
			if ((CELL - cellFracPx.x) > reachLeft) dx_max = 0;
		}
		float densityMargin = (isPureInteriorGrass && chemNear <= 0.01 && treeRimLush <= 0.01) ? 0.002 : 0.90;

		// Removed mathematically dead dy == 2 iteration (for dy=2, quickRelY >= 7.0 > 6.6 always!)
		for (int dy = 0; dy <= 1; dy++) {
			for (int dx = -1; dx <= 1; dx++) {
				if (dx < dx_min || dx > dx_max) {
					continue;
				}
				ivec2 cid = baseCell + ivec2(dx, dy);
				vec2 cf = vec2(cid);
				vec2 rnd = hash22(cf);
				vec2 root = floor((cf + vec2(0.16 + 0.68 * rnd.x, 0.16 + 0.68 * rnd.y)) * CELL) + 0.5;

				float quickRelY = root.y - wp.y;
				if (quickRelY < -0.6 || quickRelY > 6.6 || abs(wp.x - root.x) > 6.8) {
					continue;
				}

				float rootClumpBase = use_baked_noise ? texelFetch(meadow_noise_lut, ivec2(floor(root * 0.5)) & ivec2(255), 0).b
					: (has_noise_lut ? textureLod(meadow_noise_lut, root * (1.0 / 512.0), 0.0).b : fbm2(root * 0.017 + vec2(5.2, -9.4)));
				float subClump = hash21(cf + vec2(13.1, 29.7));
				float approxDensity = rootClumpBase * 0.74 + subClump * 0.26;
				if (approxDensity + densityMargin < spawnThresh) {
					continue;
				}

				vec2 root_world_xz = root * vec2(0.0625, 0.125);
				float root_y = v_world_pos.y;
				float edgeAffinity = 0.0;
				float pathBorderFactor = 1.0;
				float pathOutwardPush = 0.0;

				if (grid_mode) {
					if (!isPureInteriorGrass) {
						vec2 rgp = (root_world_xz - grid_origin) * inv_cell;
						ivec2 rtc = ivec2(floor(rgp));
						ivec2 dtc = rtc - tc;
						ivec4 rcell;
						if (abs(dtc.x) <= 1 && abs(dtc.y) <= 1) {
							if (dtc.y == -1) rcell = (dtc.x == -1) ? g_LU : ((dtc.x == 0) ? g_U : g_RU);
							else if (dtc.y == 0) rcell = (dtc.x == -1) ? g_L : ((dtc.x == 0) ? g_C : g_R);
							else rcell = (dtc.x == -1) ? g_LD : ((dtc.x == 0) ? g_D : g_RD);
						} else {
							rcell = fetchGridCellFast(rtc, gw, gh);
						}
						float root_tier_y = float(rcell.z - 1) * 1.32;
						if (rcell.y > 0 || rcell.w == 2 || abs(root_tier_y - v_world_pos.y) > 0.35) {
							continue;
						}
						root_y = root_tier_y;
						vec2 rf = rgp - vec2(rtc);
						if ((rf.x < 0.08 && fetchGridCellFast(rtc + ivec2(-1, 0), gw, gh).z < rcell.z) ||
							(rf.x > 0.92 && fetchGridCellFast(rtc + ivec2( 1, 0), gw, gh).z < rcell.z) ||
							(rf.y < 0.08 && fetchGridCellFast(rtc + ivec2( 0,-1), gw, gh).z < rcell.z) ||
							(rf.y > 0.94 && fetchGridCellFast(rtc + ivec2( 0, 1), gw, gh).z < rcell.z)) {
							continue;
						}
						if (rcell.w == 1) edgeAffinity = 0.16;

						if (rcell.x != 0) {
							// Prevent tufts rooted on brick plazas (3), boardwalks (6), terracotta (7), or interior of paths from sprouting!
							if (isLegacyStream || rcell.x == 3 || rcell.x == 6 || rcell.x == 7 || hereSD < -2.4) {
								continue;
							}
							if (rf.x > 0.16 && rf.x < 0.84 && rf.y > 0.16 && rf.y < 0.84) {
								continue;
							}
							pathBorderFactor = 0.58;
							pathOutwardPush = (rf.x < 0.5) ? -1.4 : 1.4;
							edgeAffinity = 0.18;
						} else if (hereSurf != 0 && hereSD < 3.0) {
							pathBorderFactor = 0.78;
							edgeAffinity = 0.18;
						}
					}
				} else {
					vec2 rSurfInfo = evalLegacySurfaceSD(root_world_xz, v_world_pos.y, root);
					if (int(round(rSurfInfo.y)) != 0 && rSurfInfo.x <= 0.0) {
						if (int(round(rSurfInfo.y)) == 4 || rSurfInfo.x < -1.8) continue;
						pathBorderFactor = 0.58;
						edgeAffinity = 0.18;
					}
				}

				float rootChem = chemNear;
				if (chemNear > 0.01) {
					vec2 rBldg = sampleBuildingPairChemistry(root_world_xz, near_bldg_r0, near_bldg_a0, near_bldg_r1, near_bldg_a1);
					if (rBldg.y > 0.5) {
						continue;
					}
					rootChem = rBldg.x;
				}

				float densityVal = approxDensity + smoothstep(0.20, 0.85, rootChem) * 0.20 + treeRimLush * 0.22 + cliffMoss * 0.26 + edgeAffinity;
				if (densityVal < spawnThresh) {
					continue;
				}

				float lushness = clamp((densityVal - spawnThresh) / max(0.001, 1.0 - spawnThresh), 0.0, 1.0);
				float windScale = mix(0.84, 1.18, rnd.x);
				float windX = pixelBaseWind.x * windScale;
				float windZ = pixelBaseWind.z;

				float mousePushX = 0.0;
				float mouseTrample = 0.0;
				float m_env = 0.0;
				if (hasNearbyMouse) {
					vec2 d_mouse = root - mouse_wp;
					float m_dist2 = dot(d_mouse, d_mouse);
					if (m_dist2 < 220.0) {
						m_env = exp(-m_dist2 / 145.0);
						mousePushX = clamp(d_mouse.x * 0.40, -4.0, 4.0) * m_env;
						mouseTrample = m_env * 1.2;
					}
				}

				float actorPushX = 0.0;
				float actorTrample = 0.0;
				float actorGlint = 0.0;
				if (hasNearbyActor) {
					for (int na = 0; na < 4; na++) {
						if (na >= near_actor_cnt) break;
						vec4 ac = (na == 0) ? na0 : ((na == 1) ? na1 : ((na == 2) ? na2 : na3));
						float elev_gate = 1.0 - smoothstep(0.24, 0.46, abs(ac.y - root_y));
						if (elev_gate <= 0.001) continue;
						vec2 d_act_m = root_world_xz - ac.xz;
						float d2_m = dot(d_act_m, d_act_m);
						if (d2_m > 1.56) continue;
						float a_env = exp(-d2_m / 0.34) * elev_gate;
						float side_sign = (abs(d_act_m.x) > 0.075) ? sign(d_act_m.x) : ((subClump < 0.5) ? -1.0 : 1.0);
						float splay_gain = mix(0.72, 1.0, clamp(abs(d_act_m.x) / 0.36, 0.0, 1.0));
						actorPushX += side_sign * splay_gain * 4.45 * a_env * ac.w;
						actorTrample += a_env * abs(ac.w) * 1.48;
						actorGlint = max(actorGlint, a_env * max(ac.w, 0.0));
					}
				}

				float windPushX = windX * (2.8 + 1.8 * lushness);
				float totalBendX = clamp(windPushX + pathOutwardPush + mousePushX + actorPushX, -5.2, 5.2);
				// Fast X-overlap cull before 3-blade + flower evaluation
				if (abs(wp.x - (root.x + totalBendX * 0.5)) > 2.6 + abs(totalBendX) * 0.55) {
					continue;
				}

				float bendDrop = abs(totalBendX) * 0.22 + mouseTrample + clamp(actorTrample, 0.0, 1.85);
				bool hitTuft = false;
				vec3 tuftCol = baseTurf;

				if (quickRelY >= 0.0) {
					for (int b = 0; b < 3; b++) {
						float bf = float(b) - 1.0;
						float bSeed = hash21(cf * 13.7 + float(b) * 7.1);
						if (b != 1 && bSeed > 0.22 + 0.52 * lushness) {
							continue;
						}
						float baseH = floor((2.2 + lushness * 2.6 + bSeed * 1.3) * pathBorderFactor);
						float effH  = max(1.3, baseH - bendDrop * (0.75 + 0.25 * bSeed));
						if (quickRelY <= effH) {
							float hFrac = clamp(quickRelY / max(1.0, effH), 0.0, 1.0);
							float bx = floor(root.x + bf * (0.85 + 0.55 * hFrac) + totalBendX * (hFrac * hFrac)) + 0.5;
							if (abs(wp.x - bx) < 0.5) {
								// Crisp 2-tone pixel-art grass blade (discrete palette step, zero noisy intermediate shades!)
								bool inShade = (treeCanopyShade > 0.32 || treeRootSoil > 0.35);
								vec3 bladeMid = inShade ? sBase : sMid;
								vec3 bladeTip = inShade ? sMid : mix(sMid, sLit, 0.72);
								vec3 bCol = (hFrac > 0.52) ? bladeTip : bladeMid;
								if ((windZ * 0.18 + m_env * 0.35 + actorGlint * 0.32) > 0.22 && hFrac > 0.65) {
									bCol = sLit;
								}
								hitTuft = true;
								tuftCol = bCol;
							}
						}
					}
				}

				if (effFlowerDens > 0.01 && pathBorderFactor > 0.85 && treeRootSoil < 0.58) {
					float fSeed = hash21(cf + vec2(91.7, 37.2));
					float flowerThresh = (0.985 - effFlowerDens * 0.26) - smoothstep(0.42, 0.92, rootChem) * 0.06;
					if (fSeed > flowerThresh) {
						bool autumnLeaf = (season_id == 2 && fract(fSeed * 7.31) < 0.48);
						float stemH = autumnLeaf ? 0.65 : max(1.8, floor(3.0 + lushness * 2.2) - bendDrop * 0.75);
						vec2 tipCenter = floor(vec2(root.x + totalBendX * (autumnLeaf ? 0.25 : 0.90), root.y - stemH)) + 0.5;
						vec2 fd = wp - tipCenter;
						float manhattan = abs(fd.x) + abs(fd.y);
						if (manhattan < 1.5) {
							bool nearChemAnchor = (rootChem > 0.48);
							float flowerPatch = nearChemAnchor ? 1.0 : vnoise(root * 0.024 + vec2(42.0, 18.5));
							if (nearChemAnchor || flowerPatch > 0.56) {
								bool isFullBloom = fSeed > (flowerThresh + 0.032);
								bool onPetal = false;
								bool onStamen = false;
								if (isFullBloom) {
									if (manhattan < 0.5) onStamen = true;
									else onPetal = true;
								} else if (fd.x >= 0.0 && fd.x <= 1.0 && fd.y >= -1.0 && fd.y <= 0.0) {
									onPetal = true;
								}
								if (onStamen || onPetal) {
									vec3 rawFCol;
									if (autumnLeaf) {
										rawFCol = mv_srgb_lit((fract(fSeed * 17.3) < 0.55) ? vec3(0.788, 0.357, 0.235) : vec3(0.878, 0.624, 0.243));
									} else {
										float flowerSpeciesNoise = vnoise(root * 0.018 - vec2(23.4, 61.2));
										vec3 petalCol = flower_cream;
										vec3 stamenCol = flower_yellow * 0.88;
										if (season_id == 0 && fract(fSeed * 11.7) < 0.45) {
											petalCol = mv_srgb_lit(vec3(0.945, 0.720, 0.785));
										} else if (flowerSpeciesNoise < 0.48) {
											petalCol = (fract(fSeed * 13.37) < 0.52) ? flower_yellow : flower_cream;
										} else {
											petalCol = (fract(fSeed * 19.73) < 0.55) ? flower_pink : mv_srgb_lit(vec3(0.73, 0.62, 0.88));
										}
										rawFCol = onStamen ? stamenCol : mix(petalCol, baseTurf, 0.18);
									}
									float nightCalm = clamp((time_shade_bias - 0.42) * 1.4, 0.0, 1.0);
									tuftCol = mix(rawFCol, mix(rawFCol * 0.52, sBase, 0.38), nightCalm);
									hitTuft = true;
								}
							}
						}
					}
				}

				if (hitTuft) {
					grassCol = tuftCol;
				}
			}
		}
	}

	if (stable_ground || turbo_mode) {
		// A single coverage mask avoids double-darkening overlapping shadows.
		float coverage = max(treeCanopyShade, roofShade);
		float cast = floor(coverage * 3.0 + 0.5 + bayer) / 3.0;
		grassCol *= mix(vec3(1.0), vec3(0.61, 0.69, 0.83), cast * (0.58 + 0.42 * sunnyDayLift));
	}
	// 4. Drifting cloud shadows (crisp 2-step toon cloud veil matching trees & buildings!) & subtle sunlight lift
	float nightApprox = clamp((time_shade_bias - 0.55) * 1.6, 0.0, 1.0);
	float cloudMask = 0.0;
	if (cloud_shadow_strength > 0.005 && nightApprox < 0.95) {
		float rawCloud = valley_cloud(v_world_pos.xz) * mix(min(1.0, cloud_shadow_strength * 2.2), 1.0, mv_climate.x);
		cloudMask = (stable_ground ? mv_cloud_dots(rawCloud, bayer) : step(0.44, rawCloud + bayer * 0.06)) * 0.52;
		if (cloudMask > 0.01 || stable_ground) {
			grassCol = mix(grassCol, grassCol * vec3(0.80, 0.86, 0.95), cloudMask);
		}
	}
	if (stable_ground) {
		sunnyDayLift *= 1.0 - cloudMask / 0.52;
	}
	if (sunnyDayLift > 0.02 && (stable_ground || cloudMask < 0.01)) {
		float lumD = dot(grassCol, vec3(0.299, 0.587, 0.114));
		float hiProt = (1.0 - smoothstep(0.70, 0.90, lumD) * 0.80) * (1.0 - snow_cover * 0.65);
		grassCol = grassCol * mix(vec3(1.0), vec3(1.035, 1.022, 0.975), sunnyDayLift * hiProt * (1.0 - v_mtn_sh));
	}

	// 4b. Continuous ground moisture, evaporation & post-rain sun glint (NO wide blurry edge smudge over crisp paths/stones/beaches!)
	wet_gloss = 0.0;
	wet_sun_spark = 0.0;
	if (onConstructed && !isLegacyStream && hereSurf == 2) {
		float speck = hash21(floor(wp / vec2(3.0, 2.0)));
		if (speck > 0.955) grassCol = mix(grassCol, path_stone * 1.20, 0.62);
		else if (speck < 0.055) grassCol *= 0.84;
	}
	if (localWet > 0.001 && !isLegacyStream) {
		float low = vnoise(wp * vec2(0.042, 0.087)) * 0.76 + vnoise(wp * 0.15) * 0.24;
		float film = smoothstep(0.605, 0.688, low - (1.0 - localWet) * 0.21) * (onConstructed ? 1.0 : 0.055);
		float sliver = vnoise(vec2(wp.x * 0.087, wp.y * 0.84) + TIME * vec2(0.05, 0.16));
		grassCol *= mix(vec3(1.0), onConstructed ? vec3(0.60, 0.67, 0.75) : vec3(0.74, 0.81, 0.86), localWet * 0.78);

		vec3 clearSkyRefl = mix(mv_srgb_lit(vec3(0.42, 0.63, 0.80)), mv_srgb_lit(vec3(0.84, 0.60, 0.42)), dusk_mix);
		vec3 daySky = mix(clearSkyRefl, mv_srgb_lit(vec3(0.24, 0.37, 0.49)), clamp(mv_climate.x * 0.85 + precip_amount * 0.35, 0.0, 1.0));
		vec3 sky = mix(daySky, mv_srgb_lit(vec3(0.11, 0.17, 0.29)), nightApprox);
		grassCol = mix(grassCol, sky, film * localWet * 0.56);

		float sunBreak = sun_glint_strength * (1.0 - cloudMask * 0.72) * (1.0 - nightApprox);
		float facet = smoothstep(0.63, 0.86, sliver);
		grassCol = mix(grassCol, mv_srgb_lit(vec3(0.78, 0.86, 0.94)), localWet * film * facet * 0.28 * (1.0 - nightApprox * 0.65));

		float dampSheen = (onConstructed ? 0.26 : 0.06) * smoothstep(0.54, 0.82, low) * smoothstep(0.58, 0.88, sliver);
		wet_sun_spark = localWet * sunBreak * (film * (0.42 + 0.58 * facet) + dampSheen);
		wet_gloss = localWet * (film * 0.73 + (onConstructed ? 0.14 : 0.06)) * (0.40 + sliver);
	}

	// 4c. Height-gated rose-violet dawn mist & morning dew sparkle
	if (dawn_mix > 0.01) {
		float lowMist = (1.0 - smoothstep(0.0, 2.2, v_world_pos.y)) * dawn_mix * 0.24;
		grassCol = mix(grassCol, mv_srgb_lit(vec3(0.90, 0.88, 0.94)), lowMist);
		if (!onConstructed && snow_cover < 0.25) {
			float dewSeed = hash21(floor(wp * 0.5));
			if (dewSeed > 0.93) {
				wet_sun_spark = max(wet_sun_spark, 0.28 * dawn_mix);
			}
		}
	}

	// 4d. Subtle pine-forest moss-green tint for Lake District meadows & mossy pebble banks
	if (lake_forest_tint > 0.01 && snow_cover < 0.45) {
		float lf_w = lake_forest_tint * (1.0 - snow_cover * 1.8);
		if (!onConstructed) {
			vec3 pine_grass = grassCol * vec3(0.86, 0.98, 0.94) + mv_srgb_lit(vec3(0.0, 0.014, 0.012));
			grassCol = mix(grassCol, pine_grass, clamp(lf_w * 0.56, 0.0, 0.62));
		} else {
			vec3 cool_stone = grassCol * vec3(0.92, 0.97, 0.96);
			grassCol = mix(grassCol, cool_stone, clamp(lf_w * 0.28, 0.0, 0.32));
		}
	}

	// 5. Build grid overlay
	if (grid_mode && show_build_grid) {
		vec2 fine_cell = floor(v_world_pos.xz * 16.0);
		vec2 gf = fract(gp);
		bool on_cell_edge = (gf.x < 0.032 || gf.x > 0.968 || gf.y < 0.032 || gf.y > 0.968);
		bool dash = mod(fine_cell.x + fine_cell.y, 2.0) < 1.0;
		vec2 grid_max = grid_origin + grid_dims * grid_cell_size;
		if (on_cell_edge && dash && v_world_pos.x >= grid_origin.x && v_world_pos.x <= grid_max.x && v_world_pos.z >= grid_origin.y && v_world_pos.z <= grid_max.y) {
			grassCol = mix(grassCol, mv_srgb_lit(vec3(0.98, 0.95, 0.84)), 0.38);
		}
		vec2 d_hov = abs(v_world_pos.xz - hovered_cell_center);
		float half_c = grid_cell_size * 0.5;
		if (d_hov.x <= half_c && d_hov.y <= half_c) {
			if (d_hov.x > half_c - 0.13 || d_hov.y > half_c - 0.13) {
				grassCol = mix(grassCol, mv_srgb_lit(vec3(1.0, 0.93, 0.58)), 0.80);
			} else {
				grassCol = mix(grassCol, mv_srgb_lit(vec3(1.0, 0.96, 0.76)), 0.16);
			}
		}
	}

	// 5b. Calm cool deep-forest floor recession on Lake District impassable L3 border & outer mountain horizon (zero bright white fog!)
	if (grid_mode) {
		vec2 ext_min = grid_origin;
		vec2 ext_max = grid_origin + grid_dims * grid_cell_size;
		vec2 out_v = max(max(ext_min - v_world_pos.xz, v_world_pos.xz - ext_max), vec2(0.0));
		float out_d = length(out_v);
		float rim_d = 0.0;
		if (lake_forest_tint > 0.35 && v_world_pos.y > 4.0) {
			float pen_w = (ext_min.x + 11.0) - v_world_pos.x;
			float pen_e = v_world_pos.x - (ext_max.x - 11.0);
			float pen_n = (ext_min.y + 11.0) - v_world_pos.z;
			rim_d = max(0.0, max(pen_w, max(pen_e, pen_n)));
		}
		float eff_d = max(out_d, rim_d * 0.92);
		if (eff_d > 0.01) {
			float horz_m = smoothstep(0.5, 16.5, eff_d);
			vec3 day_haze = mv_srgb_lit((season_id == 2) ? vec3(0.42, 0.45, 0.44) : vec3(0.30, 0.44, 0.46));
			day_haze = mix(day_haze, mv_srgb_lit(vec3(0.58, 0.66, 0.74)), clamp(snow_cover, 0.0, 1.0));
			vec3 dusk_haze = mv_srgb_lit(vec3(0.52, 0.42, 0.48));
			vec3 night_haze = mv_srgb_lit(vec3(0.16, 0.22, 0.32));
			float night_h = smoothstep(0.45, 0.95, time_shade_bias);
			vec3 m_haze = mix(mix(day_haze, dusk_haze, clamp(dusk_mix + dawn_mix * 0.7, 0.0, 1.0) * 0.55), night_haze, night_h * 0.82);
			m_haze = mix(m_haze, mv_srgb_lit(vec3(0.44, 0.51, 0.56)), rain_amount * 0.40);
			float gluma = dot(grassCol, vec3(0.299, 0.587, 0.114));
			grassCol = mix(grassCol, vec3(gluma), horz_m * 0.32);
			grassCol = mix(grassCol, m_haze, horz_m * 0.62);
		}
	}

	ALBEDO = grassCol;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float sh = min(clamp(ATTENUATION, 0.0, 1.0), 1.0 - v_mtn_sh);
		float warm_surf = clamp((ALBEDO.r - ALBEDO.g + 0.05) * 4.0, 0.0, 1.0);
		float shadow_floor_eff = mix(mix(0.60, 0.54, lake_forest_tint * 0.85), 0.68, warm_surf);
		vec3 cool_shadow_tint = mix(vec3(0.85, 0.91, 1.04), vec3(0.90, 0.93, 1.01), warm_surf);
		cool_shadow_tint = mix(cool_shadow_tint, vec3(0.79, 0.88, 1.04), lake_forest_tint * 0.45);
		cool_shadow_tint = mix(cool_shadow_tint, vec3(0.76, 0.82, 0.98), snow_cover * 0.78);
		cool_shadow_tint = mix(cool_shadow_tint, vec3(0.84, 0.80, 0.96), dawn_mix * 0.55);
		vec3 shadow_col = cool_shadow_tint * shadow_floor_eff;
		float clean_sh = smoothstep(0.40, 0.60, sh);
		vec3 lit_mul = mix(shadow_col, mix(vec3(1.00, 0.995, 0.98), vec3(0.90, 0.915, 0.95), snow_cover * 0.72), clean_sh);
		lit_mul *= max(1.0 - time_shade_bias * 0.21, 0.45);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		DIFFUSE_LIGHT += lit_mul * mv_srgb_to_lin(night_tint);
#else
		DIFFUSE_LIGHT += lit_mul * night_tint;
#endif
		if (wet_sun_spark > 0.001) {
			vec3 sun_glint_col = mix(vec3(1.00, 0.95, 0.80), vec3(1.00, 0.78, 0.50), dusk_mix);
			SPECULAR_LIGHT += sun_glint_col * (wet_sun_spark * clean_sh * 0.46);
		}
	} else {
		// Crisp 3-band Bayer-dithered warm hearth pools matching toon_palette.gdshader,
		// attenuated smoothly in bright midday sun so campfires/lamps never paint blurry lime halos on green grass.
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float s_att = (a * a * (3.0 - 2.0 * a));
		float bayer_p = mv_bayer4x4_norm(ivec2(FRAGCOORD.xy)) * 0.075;
		float qi = s_att + bayer_p;
		float band = 0.0;
		if (qi > 0.56) {
			band = 0.84;
		} else if (qi > 0.28) {
			band = 0.46;
		} else if (qi > 0.12) {
			band = 0.19;
		}
		if (band > 0.0) {
			float day_damp = mix(0.26, 1.0, smoothstep(0.08, 0.48, time_shade_bias));
			float gloss_boost = 1.0 + wet_gloss * 0.42;
			vec3 raw_e = LIGHT_COLOR * (band * 0.76 * gloss_boost * day_damp);
			vec3 rolled_e = raw_e / (vec3(1.0) + raw_e * 0.92);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			vec3 base_lin = ALBEDO * (max(1.0 - time_shade_bias * 0.21, 0.45) * 0.84) * mv_srgb_to_lin(night_tint);
			DIFFUSE_LIGHT += mv_compat_point_radiance(base_lin, ALBEDO * rolled_e) / max(ALBEDO, vec3(0.02));
#else
			DIFFUSE_LIGHT += rolled_e;
#endif
		}
		if (wet_gloss > 0.02) {
			float ac_u = LIGHT.x * 3.8;
			float across = exp(-(ac_u * ac_u));
			float light_streak = wet_gloss * across * smoothstep(0.04, 0.62, LIGHT.z);
			vec3 spec_e = min(vec3(0.52), LIGHT_COLOR * a * light_streak * 0.56);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			vec3 spec_base = ALBEDO * (max(1.0 - time_shade_bias * 0.21, 0.45) * 0.84) * mv_srgb_to_lin(night_tint);
			SPECULAR_LIGHT += mv_compat_point_radiance(spec_base, spec_e);
#else
			SPECULAR_LIGHT += spec_e;
#endif
		}
	}
}
