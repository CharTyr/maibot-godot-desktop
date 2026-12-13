shader_type spatial;
render_mode diffuse_toon, specular_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 (r31) · 呼吸感静谧草海 × 连续湿地蒸发与雨后碎阳返光 × 屋檐/店篷干爽遮蔽 × 多居民高程隔离踏草拨开与回弹
// r31 核心升级:
//   1. 彻底消除 shadeV2TerracottaPlaza / Cobblestone / EarthPath 跨 0.02 阈值跳色，全部平滑绑定局部地表湿度 (localWet = rain_amount * (1 - eaveShelter))
//   2. 风场响应解耦地表残余湿度，实时跟随当前风势 (mv_climate.y) 与降水强度 (precip_amount)
//   3. 雨停云散后湿地水膜与微凹浅水洼呈现跟随太阳时间、云量及 3D 阴影遮挡的碎金/晴空微返光 (屋檐下保持干爽，夜间严格无日照返光)
//   4. 接入多居民实时三维坐标与高程 + 阻尼弹簧残迹，走过时像素草叶向两侧拨开、离开后柔顺回弹，跨层绝不误压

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
// rain_amount 保持承载地表湿度 (wetness 0..1)，100% 兼容既有 landscape_check 断言
uniform float rain_amount : hint_range(0.0, 1.0) = 0.0;
// precip_amount 承载当前实时降雨量 (rain 0..1)，sun_glint_strength 承载日照×晴空返光权重 (夜间严格为 0)
uniform float precip_amount : hint_range(0.0, 1.0) = 0.0;
uniform float sun_glint_strength : hint_range(0.0, 1.0) = 0.0;
uniform float dusk_mix : hint_range(0.0, 1.0) = 0.0;

uniform float wind_strength : hint_range(0.0, 1.2) = 0.58;
uniform float wind_period = 5.0;
uniform float grass_density : hint_range(0.0, 1.0) = 0.52;
uniform float flower_density : hint_range(0.0, 1.0) = 0.19;
uniform float cloud_shadow_strength : hint_range(0.0, 1.0) = 0.30;
uniform vec2 mouse_world_xz = vec2(9999.0, 9999.0);

uniform bool show_build_grid = false;
uniform bool grid_mode = false;
uniform float grid_cell_size = 2.0;
uniform vec2 grid_origin = vec2(-18.0, -14.0);
uniform vec2 grid_dims = vec2(18.0, 12.0);
uniform sampler2D grid_data_tex : filter_nearest, repeat_disable;
uniform vec2 hovered_cell_center = vec2(9999.0, 9999.0);

uniform int bldg_count = 0;
uniform vec4 bldg_rects[8];
uniform vec2 footprint_axis[8];

// r31 · 完整屋檐 + L/T 侧翼 + 法式店篷/市集摊棚/桌伞/古井顶避雨干区包络
uniform int shelter_count = 0;
uniform vec4 shelter_rects[20];
uniform vec2 shelter_axes[20];

// r31 · 居民实时脚部接触与弹性回弹残迹 (xyz = 世界坐标, w = 带符号弯曲强度)
uniform int actor_contact_count = 0;
uniform vec4 actor_contacts[16];

varying vec3 v_world_pos;
varying vec4 v_vert_col;
varying float wet_gloss;
varying float wet_sun_spark;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.03 + vec2(19.1, 7.7);
		a *= 0.5;
	}
	return v;
}

float windSpringHarmonic(float phase, float n) {
	float ratio = n / 3.35;
	float realPart = 1.0 - ratio * ratio;
	float loss = 2.0 * 0.24 * ratio;
	return (realPart * cos(n * phase) + loss * sin(n * phase))
		/ max(realPart * realPart + loss * loss, 0.0001);
}

vec3 windResponse(float seconds, float period, float intensity, float flutterPhase) {
	float strength = clamp(intensity, 0.0, 1.2);
	if (strength <= 0.001 || period <= 0.01) {
		return vec3(0.0);
	}
	float phase = 6.2831853 * (mod(seconds, period) / period);
	float gust = 0.5 - 0.5 * cos(phase);
	gust *= gust;
	gust *= gust;
	float bend = (35.0
		- 56.0 * windSpringHarmonic(phase, 1.0)
		+ 28.0 * windSpringHarmonic(phase, 2.0)
		-  8.0 * windSpringHarmonic(phase, 3.0)
		+        windSpringHarmonic(phase, 4.0)) / 128.0;
	float load = strength * gust;
	float flutter = smoothstep(0.16, 0.75, load);
	return vec3(
		strength * bend,
		0.16 * load + 0.42 * flutter * sin(8.0 * phase + flutterPhase - 0.55),
		flutter
	);
}

float windTrait(uint id, uint stream) {
	uint x = id * 747796405u + stream * 2891336453u + 1u;
	x ^= x >> 16u;
	x *= 2246822519u;
	x ^= x >> 13u;
	x *= 3266489917u;
	x ^= x >> 16u;
	return float(x >> 8u) / 16777216.0;
}

vec3 sampleMeadowWind(vec2 worldRoot, uint tuftID) {
	// r31 · 风力跟随实时风势 (mv_climate.y) 与当前降水 (precip_amount)，雨停风息后即便地面尚湿草叶亦恢复轻柔呼吸
	float effStrength = clamp(wind_strength * (1.0 + mv_climate.y * 0.46 + precip_amount * 0.22), 0.0, 1.18);
	if (effStrength <= 0.001) {
		return vec3(0.0);
	}
	vec2 waveVec = vec2(0.78, 0.42) / 135.0;
	float cycles = mod(TIME, 3.0 * wind_period) / wind_period - dot(worldRoot, waveVec);
	float envelope = 0.82 + 0.18 * cos(2.0943951 * cycles);
	float lag = 0.045 * (windTrait(tuftID, 0u) - 0.5);
	float flutterPhase = 6.2831853 * windTrait(tuftID, 1u);
	float breeze = 0.20 * effStrength * sin(TIME * 1.55 - dot(worldRoot, vec2(0.028, 0.019)) + flutterPhase * 0.4);
	vec3 resp = windResponse((cycles - lag) * wind_period, wind_period, effStrength * envelope, flutterPhase);
	resp.x = resp.x * mix(0.82, 1.20, windTrait(tuftID, 2u)) + breeze;
	float swell = valley_gust(worldRoot / vec2(16.0, 8.0));
	resp.x = resp.x * 0.72 + effStrength * 0.68 * swell;
	resp.z += 0.22 * swell;
	return resp;
}

vec2 sampleBuildingChemistry(vec2 world_xz) {
	float chem = 0.0;
	float inside = 0.0;
	for (int i = 0; i < 8; i++) {
		if (i >= bldg_count) {
			break;
		}
		vec4 br = bldg_rects[i];
		vec2 delta = world_xz - br.xy;
		vec2 axis = footprint_axis[i];
		vec2 q = abs(vec2(dot(delta,axis),dot(delta,vec2(-axis.y,axis.x)))) - br.zw;
		float box_d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
		if (box_d < 0.05) {
			inside = 1.0;
		}
		chem = max(chem, 1.0 - smoothstep(-0.1, 1.45, box_d));
	}
	return vec2(chem, inside);
}

float sampleRainShelter(vec2 world_xz, vec2 wp, float fallback_chem) {
	float dry = 0.0;
	float edge_j = (vnoise(wp * 0.22) - 0.5) * 0.14;
	if (shelter_count > 0) {
		for (int i = 0; i < 20; i++) {
			if (i >= shelter_count) {
				break;
			}
			vec4 sr = shelter_rects[i];
			vec2 delta = world_xz - sr.xy;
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

ivec4 fetchGridCell(ivec2 cc) {
	int gw = int(round(grid_dims.x));
	int gh = int(round(grid_dims.y));
	bool out_bounds = (cc.x < 0 || cc.x >= gw || cc.y < 0 || cc.y >= gh);
	ivec2 clamped = ivec2(clamp(cc.x, 0, max(gw - 1, 0)), clamp(cc.y, 0, max(gh - 1, 0)));
	vec4 raw = texelFetch(grid_data_tex, clamped, 0);
	int lv = clamp(int(round(raw.b * 255.0 / 50.0)), 1, 4);
	if (out_bounds) {
		return ivec4(0, 0, lv, 0);
	}
	int surf = int(round(raw.r * 255.0 / 64.0));
	int wat = (raw.g > 0.5) ? 1 : 0;
	int flg = (raw.a > 0.72) ? 2 : ((raw.a > 0.20) ? 1 : 0);
	return ivec4(surf, wat, lv, flg);
}

bool tilesConnectFlush(int mySurf, int myLv, ivec4 nb) {
	if (nb.z != myLv || nb.y > 0) {
		return (nb.w == 2);
	}
	if (nb.x == mySurf) {
		return true;
	}
	if (mySurf >= 1 && nb.x >= 1) {
		return true;
	}
	return false;
}

vec2 evalGridSurfaceSD(vec2 world_xz, vec2 wp) {
	vec2 gp = (world_xz - grid_origin) / max(grid_cell_size, 0.5);
	ivec2 tc = ivec2(floor(gp));
	int gw = int(round(grid_dims.x));
	int gh = int(round(grid_dims.y));
	if (tc.x < 0 || tc.x >= gw || tc.y < 0 || tc.y >= gh) {
		return vec2(12.0, 0.0);
	}
	ivec4 me = fetchGridCell(tc);
	int mySurf = me.x;
	int myLv = me.z;
	if (mySurf == 0 || me.y > 0 || me.w == 2) {
		return vec2(12.0, 0.0);
	}

	float halfPx = grid_cell_size * 8.0;
	vec2 u = (gp - vec2(tc) - 0.5) * (halfPx * 2.0);

	ivec4 cL  = fetchGridCell(tc + ivec2(-1,  0));
	ivec4 cR  = fetchGridCell(tc + ivec2( 1,  0));
	ivec4 cU  = fetchGridCell(tc + ivec2( 0, -1));
	ivec4 cD  = fetchGridCell(tc + ivec2( 0,  1));
	ivec4 cLU = fetchGridCell(tc + ivec2(-1, -1));
	ivec4 cRU = fetchGridCell(tc + ivec2( 1, -1));
	ivec4 cLD = fetchGridCell(tc + ivec2(-1,  1));
	ivec4 cRD = fetchGridCell(tc + ivec2( 1,  1));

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

	float orgWave = (vnoise(wp * 0.12 + vec2(4.1, 9.7)) - 0.5) * 2.6
		+ (vnoise(wp * 0.28 + vec2(17.3, 2.5)) - 0.5) * 1.1;
	float edgePerturbX = 0.0;
	float edgePerturbY = 0.0;
	float inset = 2.2;
	float cornerR = 5.2;

	if (mySurf == 1) {
		float row = floor(wp.y / 7.0);
		float col_i = floor((wp.x + mod(row, 2.0) * 5.0) / 10.0);
		float stoneNibX = (hash21(vec2(row * 1.7, float(tc.x) * 3.1)) - 0.5) * 2.3;
		float stoneNibY = (hash21(vec2(col_i * 1.9, float(tc.y) * 2.9)) - 0.5) * 2.1;
		edgePerturbX = clamp(orgWave * 0.55 + stoneNibX, -2.2, 2.2);
		edgePerturbY = clamp(orgWave * 0.50 + stoneNibY, -2.1, 2.1);
		inset = 2.0;
		cornerR = 5.2;
	} else if (mySurf == 2) {
		edgePerturbX = clamp(orgWave * 0.95, -2.4, 2.4);
		edgePerturbY = clamp(orgWave * 0.90, -2.3, 2.3);
		inset = 2.3;
		cornerR = 6.0;
	} else {
		edgePerturbX = clamp(orgWave * 0.42, -1.3, 1.3);
		edgePerturbY = clamp(orgWave * 0.42, -1.3, 1.3);
		inset = 1.6;
		cornerR = 3.8;
	}

	float limL = halfPx - inset + edgePerturbX;
	float limR = halfPx - inset - edgePerturbX;
	float limU = halfPx - inset + edgePerturbY;
	float limD = halfPx - inset - edgePerturbY;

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

	// Broken outer stones at the open end of a lane.
	if (mySurf == 1 && !sameD && sameU && (!sameL || !sameR)) {
		float tail = smoothstep(-halfPx, halfPx, u.y) * ((!sameL && !sameR) ? 1.0 : 0.38);
		float rubble = hash21(floor(wp / vec2(5.0,3.0)));
		sd += tail * (5.8 + orgWave * 1.8);
		if (rubble < tail * tail * 0.85) sd = max(sd, 1.0);
	}
	// A single-cell dirt trail follows the centres of the connecting edges.
	// A pair of perpendicular neighbours describes a quarter-circle turn.
	if (mySurf == 2) {
		int links = int(sameL) + int(sameR) + int(sameU) + int(sameD);
		if (links <= 2) {
			vec2 dir = vec2(float(sameR)-float(sameL),float(sameD)-float(sameU));
			float radial = length(u);
			if (links == 2) {
				if (sameL && sameR) radial = abs(u.y);
				else if (sameU && sameD) radial = abs(u.x);
				else radial = abs(length(u - dir * halfPx) - halfPx);
			} else if (links == 1) {
				radial = length(u - dir * max(dot(dir,u), 0.0));
			}
			float wear = hash21(floor(wp / vec2(3.0,2.0)));
			sd = radial - halfPx * 0.65 + orgWave * 1.8 + (wear - 0.5) * 2.0;
			if (links == 1 && dot(u,dir) < 0.0) sd += wear * 5.0;
			return vec2(sd, 2.0);
		}
	}
	float innerR = 2.4;
	if (sameL && sameU && !tilesConnectFlush(mySurf, myLv, cLU)) {
		sd = max(sd, innerR - length(u - vec2(-halfPx, -halfPx)));
	}
	if (sameR && sameU && !tilesConnectFlush(mySurf, myLv, cRU)) {
		sd = max(sd, innerR - length(u - vec2(halfPx, -halfPx)));
	}
	if (sameL && sameD && !tilesConnectFlush(mySurf, myLv, cLD)) {
		sd = max(sd, innerR - length(u - vec2(-halfPx, halfPx)));
	}
	if (sameR && sameD && !tilesConnectFlush(mySurf, myLv, cRD)) {
		sd = max(sd, innerR - length(u - vec2(halfPx, halfPx)));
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

vec2 evalUnifiedSurface(vec2 world_xz, float world_y, vec2 wp) {
	if (grid_mode) {
		return evalGridSurfaceSD(world_xz, wp);
	}
	return evalLegacySurfaceSD(world_xz, world_y, wp);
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
		// 石缝比石面吸湿更快、干得稍慢，全程连续过渡无硬跳变
		float jointWet = smoothstep(0.0, 0.72, localWet);
		return mix(mossCrevice, mossCrevice * vec3(0.76, 0.80, 0.86), jointWet * 0.68);
	}

	vec3 warmStone = mix(path_stone * 0.92, path_stone * 1.05, seed);
	vec3 sageStone = mix(path_stone, vec3(0.55, 0.60, 0.56), 0.45);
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
	float macro = fbm(p * 0.035 + vec2(13.7, -8.2));
	float mid   = vnoise(p * 0.14 + vec2(-5.1, 21.4));
	float grain = hash21(p + vec2(7.3, 19.1));

	vec3 earthWarm = path_earth;
	vec3 earthMid  = path_earth * 0.91;
	vec3 earthDeep = path_earth * 0.82;

	float q = floor(clamp(macro * 0.65 + mid * 0.35, 0.0, 1.0) * 4.0 + (grain - 0.5) * 0.35) / 4.0;
	vec3 col = mix(earthDeep, earthMid, clamp(q * 1.6, 0.0, 1.0));
	col = mix(col, earthWarm, clamp((q - 0.42) * 1.7, 0.0, 1.0));

	float rimFactor = max(1.0 - smoothstep(0.0, 3.4, insideDist), smoothstep(0.38, 0.92, chemNear) * 0.38);
	vec3 rimMoss = mix(grass_base * 0.94, earthDeep * 0.96, mid);
	col = mix(col, rimMoss, rimFactor * 0.50);

	vec2 pebCell = floor(p / 2.0);
	float pebH = hash21(pebCell + 41.9);
	if (pebH > 0.972 && insideDist > 2.2) {
		col = mix(col, path_stone * 1.08, 0.50);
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
		// 砖缝随地表湿度连续润深，干燥尾期不留突变断层
		float jointWet = smoothstep(0.0, 0.68, localWet);
		return mix(dryJoint, dryJoint * vec3(0.72, 0.76, 0.84), jointWet * 0.72);
	}
	vec3 brick = mix(path_brick * 0.92, mix(path_brick * 1.05, path_earth, 0.25), seed);
	if (local.y < 1.8) brick *= vec3(1.05, 1.03, 1.01);
	// r31 · 消除旧版 if (rain_amount > 0.02) 固定乘暗色跳变：按每块红陶砖轻微孔隙率差异与连续 localWet 柔和润湿与蒸发!
	float brickPorosity = mix(0.86, 1.12, seed);
	float smoothBrickWet = clamp(localWet * brickPorosity, 0.0, 1.0);
	brick = mix(brick, brick * vec3(0.81, 0.84, 0.91), smoothBrickWet);
	return brick;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_vert_col = COLOR;
}

void fragment() {
	vec2 wp = floor(v_world_pos.xz * vec2(16.0, 8.0)) + 0.5;
	vec2 bldg_chem = sampleBuildingChemistry(v_world_pos.xz);
	float chemNear = bldg_chem.x;
	bool insideBldg = (bldg_chem.y > 0.5);
	float eaveShelter = sampleRainShelter(v_world_pos.xz, wp, chemNear);
	float localWet = rain_amount * (1.0 - eaveShelter);

	float sunnyDayLift = clamp((1.0 - clamp(time_shade_bias * 0.85, 0.0, 1.0)) * (1.0 - mv_climate.x * 0.72 - precip_amount * 0.45), 0.0, 1.0);

	// 1. 静谧温润的低反差丝绒草甸底毯
	float macroPatch = fbm(wp * 0.010);
	float midPatch   = vnoise(wp * 0.042 + vec2(31.4, 12.8));
	float microGrain = hash21(wp);
	float breezeSwell = (sin(v_world_pos.x * 0.36 + v_world_pos.z * 0.24 - TIME * 1.15) * 0.5 + 0.5) * clamp(wind_strength * 1.75, 0.0, 1.0);

	vec3 turfDeep = mix(grass_shade, grass_base, 0.24);
	vec3 turfMid  = mix(grass_base, grass_mid, 0.18);
	vec3 turfWarm = mix(grass_base, grass_mid, 0.72 + 0.18 * sunnyDayLift);

	float turfMix = clamp(macroPatch * 0.62 + midPatch * 0.24 + breezeSwell * 0.16 - 0.04, 0.0, 1.0);
	float qTurf = floor(turfMix * 4.0 + (microGrain - 0.5) * 0.24) / 4.0;
	float tierLift = clamp(v_world_pos.y * 0.045, 0.0, 0.14);
	vec3 baseTurf = mix(turfDeep, turfMid, clamp(qTurf * 1.5, 0.0, 1.0));
	baseTurf = mix(baseTurf, turfWarm, clamp((qTurf - 0.44) * 1.5 + tierLift, 0.0, 1.0));
	baseTurf *= mix(1.0, 0.89, localWet * 0.55);

	// 2. 评估有机圆角道路、河岸湿沙带与崖根青苔过渡
	vec2 surfInfo = evalUnifiedSurface(v_world_pos.xz, v_world_pos.y, wp);
	float hereSD = surfInfo.x;
	int hereSurf = int(round(surfInfo.y));
	bool onConstructed = (hereSurf != 0 && hereSD <= 0.0);
	float insideDist = max(0.0, -hereSD);

	float sandyBank = 0.0;
	float cliffMoss = 0.0;
	if (grid_mode) {
		vec2 gp = (v_world_pos.xz - grid_origin) / max(grid_cell_size, 0.5);
		ivec2 tc = ivec2(floor(gp));
		vec2 f = gp - vec2(tc);
		ivec4 me = fetchGridCell(tc);
		ivec4 nbL = fetchGridCell(tc + ivec2(-1, 0));
		ivec4 nbR = fetchGridCell(tc + ivec2( 1, 0));
		ivec4 nbU = fetchGridCell(tc + ivec2( 0,-1));
		ivec4 nbD = fetchGridCell(tc + ivec2( 0, 1));
		if (nbL.y > 0 && nbL.z == me.z) sandyBank = max(sandyBank, 1.0 - smoothstep(0.0, 0.22, f.x));
		if (nbR.y > 0 && nbR.z == me.z) sandyBank = max(sandyBank, 1.0 - smoothstep(0.0, 0.22, 1.0 - f.x));
		if (nbU.y > 0 && nbU.z == me.z) sandyBank = max(sandyBank, 1.0 - smoothstep(0.0, 0.22, f.y));
		if (nbD.y > 0 && nbD.z == me.z) sandyBank = max(sandyBank, 1.0 - smoothstep(0.0, 0.22, 1.0 - f.y));
		if (v_vert_col.a < 0.88 || me.w == 1) {
			cliffMoss = max(cliffMoss, clamp((0.92 - v_vert_col.a) * 1.2, 0.0, 0.55));
		}
	}

	if (onConstructed) {
		if (hereSurf == 1) {
			baseTurf = shadeV2Cobblestone(wp, insideDist, chemNear, localWet);
		} else if (hereSurf == 2) {
			baseTurf = shadeV2WarmEarthPath(wp, insideDist, chemNear, localWet);
		} else if (hereSurf == 3) {
			baseTurf = shadeV2TerracottaPlaza(wp, insideDist, chemNear, localWet);
		} else if (hereSurf == 4) {
			float shorePx = clamp(insideDist, 0.0, 20.0);
			float depthN = clamp(shorePx / 16.0, 0.0, 1.0);
			float flow = sin(wp.y * 0.22 - TIME * 1.9 + wp.x * 0.14) * 0.5 + 0.5;
			vec3 bed = mix(path_earth * 0.92, path_stone * 0.82, hash21(floor(wp / 3.0)));
			vec3 wcol = mix(bed * vec3(0.84, 0.96, 0.98), water_deep, depthN * 0.72);
			wcol = mix(wcol, water_shallow, flow * 0.34);
			float swash = exp(-abs(shorePx - 1.6 + sin(TIME * 1.6 + wp.y * 0.08) * 1.1) / 1.3);
			baseTurf = mix(wcol, water_foam, clamp(swash * 0.88, 0.0, 0.92));
		}
	} else {
		float pathRim = (hereSurf != 0 && hereSD > 0.0) ? (1.0 - smoothstep(0.0, 3.2, hereSD)) : 0.0;
		sandyBank = clamp(sandyBank * (0.68 + midPatch) + min(0.0, microGrain - 0.4) * 0.26, 0.0, 1.0);
		if (sandyBank > 0.02) {
			vec3 drySand = mix(path_earth * 0.94, path_earth * 1.08, vnoise(wp * 0.28));
			vec3 wetSand = drySand * vec3(0.78, 0.82, 0.85);
			baseTurf = mix(baseTurf, mix(drySand, wetSand, smoothstep(0.35, 0.95, sandyBank)), sandyBank * 0.82);
		} else if (pathRim > 0.02) {
			vec3 rimCol = mix(grass_shade, path_earth * 0.62, vnoise(wp * 0.35));
			baseTurf = mix(baseTurf, rimCol, pathRim * 0.36);
		}
		float totalMoss = max(chemNear, cliffMoss);
		if (totalMoss > 0.15) {
			baseTurf = mix(baseTurf, mix(grass_deep, grass_shade, 0.55), smoothstep(0.15, 0.88, totalMoss) * 0.34);
		}
	}

	// 3. 呼吸感自然聚落风吹草簇 + 多居民高程隔离踏草拨开与弹性回弹
	const float CELL = 4.5;
	ivec2 baseCell = ivec2(floor(wp / CELL));
	if (!onConstructed && !insideBldg && sandyBank < 0.35 && grass_density > 0.01 && actor_contact_count > 0) {
		float cleftShade = 0.0;
		float rimSheen = 0.0;
		for (int ak = 0; ak < 16; ak++) {
			if (ak >= actor_contact_count) break;
			vec4 ac = actor_contacts[ak];
			float eGate = 1.0 - smoothstep(0.24, 0.46, abs(ac.y - v_world_pos.y));
			if (eGate <= 0.001) continue;
			vec2 dm = v_world_pos.xz - ac.xz;
			float d2 = dot(dm, dm);
			if (d2 > 0.85) continue;
			float posAmp = max(ac.w, 0.0) * eGate;
			cleftShade = max(cleftShade, exp(-d2 / 0.095) * posAmp);
			float sideBand = exp(-pow(( abs(dm.x) - 0.34 ) / 0.16, 2.0)) * exp(-(dm.y * dm.y) / 0.20);
			rimSheen = max(rimSheen, sideBand * posAmp);
		}
		baseTurf = mix(baseTurf, mix(grass_deep, grass_shade, 0.45), clamp(cleftShade * 0.46, 0.0, 0.46));
		baseTurf = mix(baseTurf, mix(grass_mid, grass_lit, 0.58), clamp(rimSheen * 0.30, 0.0, 0.30));
	}
	vec3 grassCol = baseTurf;

	bool canGrowTufts = !(onConstructed && hereSurf == 4)
		&& !(onConstructed && insideDist > 8.8)
		&& !insideBldg
		&& (grass_density > 0.005 || flower_density > 0.005);

	if (canGrowTufts) {
		vec2 mouse_wp = mouse_world_xz * vec2(16.0, 8.0);
		float spawnThresh = 0.82 - grass_density * 0.48;

		for (int dy = -1; dy <= 2; dy++) {
			for (int dx = -1; dx <= 1; dx++) {
				ivec2 cid = baseCell + ivec2(dx, dy);
				vec2 cf = vec2(cid);
				vec2 rnd = hash22(cf);
				vec2 root = floor((cf + vec2(0.16 + 0.68 * rnd.x, 0.16 + 0.68 * rnd.y)) * CELL) + 0.5;

				// O(1) 几何可达域精确包络过滤 (草叶与野花花瓣最大延伸绝不超过 [-1.6..7.0] × [-7.0..7.0] px)
				float quickRelY = root.y - wp.y;
				if (quickRelY < -1.6 || quickRelY > 7.0 || abs(wp.x - root.x) > 7.0) {
					continue;
				}

				vec2 root_world_xz = root / vec2(16.0, 8.0);
				float root_y = v_world_pos.y;
				float edgeAffinity = 0.0;
				if (grid_mode) {
					vec2 rgp = (root_world_xz - grid_origin) / max(grid_cell_size, 0.5);
					ivec2 rtc = ivec2(floor(rgp));
					ivec4 rcell = fetchGridCell(rtc);
					float root_tier_y = float(rcell.z - 1) * 1.32;
					if (rcell.y > 0 || rcell.w == 2 || abs(root_tier_y - v_world_pos.y) > 0.35) {
						continue;
					}
					root_y = root_tier_y;
					vec2 rf = rgp - vec2(rtc);
					if ((rf.x < 0.08 && fetchGridCell(rtc + ivec2(-1, 0)).z < rcell.z) ||
						(rf.x > 0.92 && fetchGridCell(rtc + ivec2( 1, 0)).z < rcell.z) ||
						(rf.y < 0.08 && fetchGridCell(rtc + ivec2(0, -1)).z < rcell.z) ||
						(rf.y > 0.94 && fetchGridCell(rtc + ivec2(0,  1)).z < rcell.z)) {
						continue;
					}
					if (rcell.w == 1) edgeAffinity = 0.16;
				}

				vec2 rBldg = sampleBuildingChemistry(root_world_xz);
				if (rBldg.y > 0.5) {
					continue;
				}

				vec2 rSurfInfo = evalUnifiedSurface(root_world_xz, v_world_pos.y, root);
				float rootSD = rSurfInfo.x;
				int rootSurf = int(round(rSurfInfo.y));
				bool rootOnSurf = (rootSurf != 0 && rootSD <= 0.0);
				if (rootOnSurf && (rootSurf == 4 || rootSD < -1.8)) {
					continue;
				}

				float pathBorderFactor = 1.0;
				float pathOutwardPush = 0.0;
				if (rootOnSurf) {
					vec2 sL = evalUnifiedSurface(root_world_xz + vec2(-0.20, 0.0), v_world_pos.y, root + vec2(-3.2, 0.0));
					vec2 sR = evalUnifiedSurface(root_world_xz + vec2( 0.20, 0.0), v_world_pos.y, root + vec2( 3.2, 0.0));
					bool inL = (int(round(sL.y)) != 0 && sL.x <= 0.0);
					bool inR = (int(round(sR.y)) != 0 && sR.x <= 0.0);
					pathBorderFactor = 0.58;
					pathOutwardPush = (!inL ? -1.8 : 0.0) + (!inR ? 1.8 : 0.0);
					edgeAffinity = 0.18;
				} else if (rootSurf != 0 && rootSD < 3.0) {
					pathBorderFactor = 0.78;
					edgeAffinity = 0.18;
				}

				float rootChem = rBldg.x;
				float clumpNoise = fbm(root * 0.017 + vec2(5.2, -9.4));
				float subClump   = hash21(cf + vec2(13.1, 29.7));
				float densityVal = clumpNoise * 0.74 + subClump * 0.26 + smoothstep(0.20, 0.85, rootChem) * 0.20 + edgeAffinity;

				if (densityVal < spawnThresh) {
					continue;
				}

				float lushness = clamp((densityVal - spawnThresh) / max(0.001, 1.0 - spawnThresh), 0.0, 1.0);
				uint tuftID = uint(cid.x + 4096) * 198491317u + uint(cid.y + 4096) * 6542989u;
				vec3 wind = sampleMeadowWind(root, tuftID);

				vec2 d_mouse = root - mouse_wp;
				float m_dist2 = dot(d_mouse, d_mouse);
				float m_env = exp(-m_dist2 / 145.0);
				float mousePushX = clamp(d_mouse.x * 0.40, -4.0, 4.0) * m_env;
				float mouseTrample = m_env * 1.2;

				// r31 · 多居民脚部拨草与阻尼回弹 (严格校验 root_y 高差避免跨悬崖/桥面隔层影响)
				float actorPushX = 0.0;
				float actorTrample = 0.0;
				float actorGlint = 0.0;
				for (int ak = 0; ak < 16; ak++) {
					if (ak >= actor_contact_count) {
						break;
					}
					vec4 ac = actor_contacts[ak];
					float elev_gate = 1.0 - smoothstep(0.24, 0.46, abs(ac.y - root_y));
					if (elev_gate <= 0.001) {
						continue;
					}
					vec2 d_act_m = root_world_xz - ac.xz;
					float d2_m = dot(d_act_m, d_act_m);
					if (d2_m > 1.56) {
						continue;
					}
					float a_env = exp(-d2_m / 0.34) * elev_gate;
					float side_sign = (abs(d_act_m.x) > 0.075) ? sign(d_act_m.x) : ((subClump < 0.5) ? -1.0 : 1.0);
					float splay_gain = mix(0.72, 1.0, clamp(abs(d_act_m.x) / 0.36, 0.0, 1.0));
					actorPushX += side_sign * splay_gain * 4.45 * a_env * ac.w;
					actorTrample += a_env * abs(ac.w) * 1.48;
					actorGlint = max(actorGlint, a_env * max(ac.w, 0.0));
				}

				float windPushX = wind.x * (2.8 + 1.8 * lushness);
				float totalBendX = clamp(windPushX + pathOutwardPush + mousePushX + actorPushX, -5.2, 5.2);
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
							float curve = hFrac * hFrac;
							float bladeSplay = bf * (0.85 + 0.55 * hFrac);
							float bx = floor(root.x + bladeSplay + totalBendX * curve) + 0.5;

							if (abs(wp.x - bx) < 0.5) {
								vec3 softTip = mix(grass_mid, grass_lit, 0.52 + 0.28 * sunnyDayLift);
								vec3 bCol = mix(baseTurf * 0.96, softTip, smoothstep(0.08, 1.0, hFrac) * 0.78);
								float glint = (wind.z * 0.12 + m_env * 0.24 + actorGlint * 0.22) * hFrac;
								bCol += grass_lit * 0.18 * glint;

								hitTuft = true;
								tuftCol = bCol;
							}
						}
					}
				}

				// 先以 O(1) fSeed > flowerThresh 过滤掉 ~96% 无花草簇，仅在命中候选花簇且命中花瓣像素时才求取物种 FBM!
				if (flower_density > 0.01 && pathBorderFactor > 0.85) {
					float fSeed = hash21(cf + vec2(91.7, 37.2));
					float flowerThresh = (0.985 - flower_density * 0.26) - smoothstep(0.42, 0.92, rootChem) * 0.06;
					if (fSeed > flowerThresh) {
						bool nearChemAnchor = (rootChem > 0.48);
						float flowerPatch = nearChemAnchor ? 1.0 : fbm(root * 0.013 + vec2(42.0, 18.5));
						if (nearChemAnchor || flowerPatch > 0.63) {
							float stemH = max(1.8, floor(3.0 + lushness * 2.2) - bendDrop * 0.75);
							vec2 tipCenter = floor(vec2(root.x + totalBendX * 0.90, root.y - stemH)) + 0.5;
							vec2 fd = wp - tipCenter;
							float manhattan = abs(fd.x) + abs(fd.y);

							bool isFullBloom = fSeed > (flowerThresh + 0.032);
							bool onPetal = false;
							bool onStamen = false;

							if (isFullBloom) {
								if (manhattan < 0.5) onStamen = true;
								else if (manhattan < 1.5) onPetal = true;
							} else {
								if (fd.x >= 0.0 && fd.x <= 1.0 && fd.y >= -1.0 && fd.y <= 0.0 && (fd.x + abs(fd.y) < 1.5)) {
									onPetal = true;
								}
							}

							if (onStamen || onPetal) {
								float flowerSpeciesNoise = fbm(root * 0.011 - vec2(23.4, 61.2));
								vec3 petalCol = flower_cream;
								vec3 stamenCol = flower_yellow * 0.88;
								if (flowerSpeciesNoise < 0.48) {
									petalCol = (fract(fSeed * 13.37) < 0.52) ? flower_yellow : flower_cream;
								} else {
									petalCol = (fract(fSeed * 19.73) < 0.55) ? flower_pink : vec3(0.73, 0.62, 0.88);
								}
								vec3 rawFCol = onStamen ? stamenCol : mix(petalCol, baseTurf, 0.18);
								float nightCalm = clamp((time_shade_bias - 0.42) * 1.4, 0.0, 1.0);
								tuftCol = mix(rawFCol, mix(rawFCol * 0.52, grass_base, 0.38), nightCalm);
								hitTuft = true;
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

	// 4. 舒缓飘移云影与柔和晴阳暖区
	float nightApprox = clamp((time_shade_bias - 0.55) * 1.6, 0.0, 1.0);
	float cloudMask = 0.0;
	if (cloud_shadow_strength > 0.005 && nightApprox < 0.95) {
		cloudMask = valley_cloud(v_world_pos.xz) * mix(min(1.0, cloud_shadow_strength * 2.2), 1.0, mv_climate.x);
		grassCol = mix(grassCol, grassCol * vec3(0.76, 0.83, 0.94), cloudMask);
	}
	if (sunnyDayLift > 0.02) {
		float sunDirect = sunnyDayLift * (1.0 - cloudMask * 0.90);
		float lumD = dot(grassCol, vec3(0.299, 0.587, 0.114));
		float hiProt = 1.0 - smoothstep(0.72, 0.94, lumD) * 0.72;
		grassCol = grassCol * mix(vec3(1.0), vec3(1.055, 1.035, 0.965), sunDirect * hiProt);
	}

	// 4b. r31 · 连续地表湿度、浅洼蒸发收缩与雨后晴空/碎阳微返光 (屋檐下保持干爽，夜间严格无日照返光)
	wet_gloss = 0.0;
	wet_sun_spark = 0.0;
	if (onConstructed && hereSurf <= 3) {
		if (hereSurf == 2) {
			float speck = hash21(floor(wp / vec2(3.0,2.0)));
			if (speck > 0.944) grassCol = mix(grassCol, path_stone * 1.26, 0.66);
			else if (speck < 0.072) grassCol *= 0.80;
		}
		float crumbled = (1.0 - smoothstep(0.1, hereSurf == 2 ? 7.8 : 4.2, insideDist));
		grassCol = mix(grassCol, mix(turfMid, path_earth, midPatch), crumbled * (0.40 + 0.58 * microGrain));
	}
	if (localWet > 0.001 && hereSurf != 4) {
		float low = vnoise(wp * vec2(0.042, 0.087)) * 0.76 + vnoise(wp * 0.15) * 0.24;
		// 浅水膜随 localWet 干燥由外缘向低洼中心平滑收缩，零阶跃消失
		float film = smoothstep(0.605, 0.688, low - (1.0 - localWet) * 0.21) * (onConstructed ? 1.0 : 0.055);
		float sliver = vnoise(vec2(wp.x * 0.087, wp.y * 0.84) + TIME * vec2(0.05, 0.16));
		grassCol *= mix(vec3(1.0), onConstructed ? vec3(0.60, 0.67, 0.75) : vec3(0.74, 0.81, 0.86), localWet * 0.78);

		// 天光反射色随阴云、晚霞与夜晚连续变化
		vec3 clearSkyRefl = mix(vec3(0.42, 0.63, 0.80), vec3(0.84, 0.60, 0.42), dusk_mix);
		vec3 stormSkyRefl = vec3(0.24, 0.37, 0.49);
		vec3 daySky = mix(clearSkyRefl, stormSkyRefl, clamp(mv_climate.x * 0.85 + precip_amount * 0.35, 0.0, 1.0));
		vec3 sky = mix(daySky, vec3(0.11, 0.17, 0.29), nightApprox);
		grassCol = mix(grassCol, sky, film * localWet * 0.56);

		// 雨中微光 + 雨停云开后的日照碎光 (sun_glint_strength 在夜间严格为 0，且在 light() 内受 3D 方向光阴影遮挡!)
		float sunBreak = sun_glint_strength * (1.0 - cloudMask * 0.72) * (1.0 - nightApprox);
		float facet = smoothstep(0.63, 0.86, sliver);
		grassCol += vec3(0.11, 0.15, 0.19) * localWet * film * facet * (1.0 - nightApprox * 0.65);

		float dampSheen = (onConstructed ? 0.26 : 0.06) * smoothstep(0.54, 0.82, low) * smoothstep(0.58, 0.88, sliver);
		wet_sun_spark = localWet * sunBreak * (film * (0.42 + 0.58 * facet) + dampSheen);
		wet_gloss = localWet * (film * 0.73 + (onConstructed ? 0.14 : 0.06)) * (0.40 + sliver);
	}

	// 5. 岛建地形工作台开启时的 2.0m×2.0m 像素虚线网格与金色高亮框
	if (grid_mode && show_build_grid) {
		vec2 fine_cell = floor(v_world_pos.xz * 16.0);
		vec2 gf = fract((v_world_pos.xz - grid_origin) / max(grid_cell_size, 0.5));
		bool on_cell_edge = (gf.x < 0.032 || gf.x > 0.968 || gf.y < 0.032 || gf.y > 0.968);
		bool dash = mod(fine_cell.x + fine_cell.y, 2.0) < 1.0;
		vec2 grid_max = grid_origin + grid_dims * grid_cell_size;
		if (on_cell_edge && dash && v_world_pos.x >= grid_origin.x && v_world_pos.x <= grid_max.x && v_world_pos.z >= grid_origin.y && v_world_pos.z <= grid_max.y) {
			grassCol = mix(grassCol, vec3(0.98, 0.95, 0.84), 0.38);
		}
		vec2 d_hov = abs(v_world_pos.xz - hovered_cell_center);
		float half_c = grid_cell_size * 0.5;
		if (d_hov.x <= half_c && d_hov.y <= half_c) {
			if (d_hov.x > half_c - 0.13 || d_hov.y > half_c - 0.13) {
				grassCol = mix(grassCol, vec3(1.0, 0.93, 0.58), 0.80);
			} else {
				grassCol = mix(grassCol, vec3(1.0, 0.96, 0.76), 0.16);
			}
		}
	}

	ALBEDO = grassCol;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float sh = clamp(ATTENUATION, 0.0, 1.0);
		float warm_surf = clamp((ALBEDO.r - ALBEDO.g + 0.05) * 4.0, 0.0, 1.0);
		vec3 shadow_mul = mix(vec3(0.56, 0.65, 0.83), vec3(0.58, 0.65, 0.84), warm_surf);
		vec3 lit_mul = mix(shadow_mul, vec3(0.99, 0.98, 0.95), sh);
		lit_mul *= max(1.0 - time_shade_bias * 0.22, 0.46);
		DIFFUSE_LIGHT += lit_mul * night_tint;
		// r31 · 雨后湿地日照返光：仅在受光面 (sh > 0) 与白昼/黄昏生效，夜晚 wet_sun_spark == 0 严格零日照返光
		if (wet_sun_spark > 0.001 && sh > 0.05) {
			vec3 sun_glint_col = mix(vec3(0.96, 0.98, 1.00), vec3(1.00, 0.80, 0.52), dusk_mix);
			SPECULAR_LIGHT += sun_glint_col * (wet_sun_spark * sh * 0.46);
		}
	} else {
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float ndl = 0.40 + 0.60 * max(dot(NORMAL, LIGHT), 0.0);
		float smooth_pool = pow(a, 1.30) * ndl;
		// Let actual lamp positions, colours, occlusion and dimmers drive glints.
		float across = 1.0 - smoothstep(0.065,0.36,abs(LIGHT.x));
		float light_streak = wet_gloss * across * smoothstep(0.04,0.62,LIGHT.z);
		vec3 e = LIGHT_COLOR * (smooth_pool * 0.94 + light_streak * a * 6.0);
		DIFFUSE_LIGHT += e / (vec3(1.0) + e * 0.78);
		SPECULAR_LIGHT += min(vec3(0.52), LIGHT_COLOR * a * light_streak * 0.56);
	}
}
