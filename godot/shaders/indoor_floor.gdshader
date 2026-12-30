shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_back, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 (r21) · 1:1 像素锁定室内精雕拼花/错缝木地板 + 多房间局部地板分区混刷 + 朝向门控四格窗影与午夜归零 GI 着色器

uniform int floor_pattern = 0; // 0: 错缝宽木板, 1: 法式人字拼花, 2: 书斋席纹拼花, 3: 倒角暖石方砖, 4: 双色棋盘, 5: 菱形嵌花
uniform vec3 wood_primary : source_color = vec3(0.765, 0.576, 0.380);
uniform vec3 wood_secondary : source_color = vec3(0.718, 0.514, 0.345);
uniform vec3 wood_border : source_color = vec3(0.478, 0.337, 0.282);
uniform vec3 wood_inlay : source_color = vec3(0.886, 0.745, 0.525);
uniform vec3 wood_groove : source_color = vec3(0.396, 0.275, 0.243);

// r22 · 无上限 0.25m R8 室内地板分区索引贴图 (0=房间默认主材, 1..8=8大工艺主题，O(1) 像素级采样 + 0 额外 Draw Call)
uniform bool zone_map_active = false;
uniform sampler2D zone_map_tex : filter_nearest, repeat_disable;
uniform vec4 front_wing_rect = vec4(0.0, 0.0, 0.0, 0.0); // x: min_x, y: max_x, z: hz(start_z), w: hz+depth_m(end_z)
uniform int theme_patterns[8];
uniform vec3 theme_primary[8];
uniform vec3 theme_secondary[8];
uniform vec3 theme_border[8];
uniform vec3 theme_inlay[8];
uniform vec3 theme_groove[8];

// r21 · 室内装修涂刷光标高亮预览
uniform bool brush_hover_active = false;
uniform vec4 brush_hover_rect = vec4(0.0, 0.0, 1.0, 1.0); // xy: center_xz, zw: half_size_xz

uniform vec2 room_half_xz = vec2(9.3, 5.7);
uniform float door_x = 0.0;
uniform bool has_front_exit = true;
uniform float time_of_day_shade_bias : hint_range(-1.0, 2.0) = 0.0;
uniform vec3 night_tint : source_color = vec3(1.0, 1.0, 1.0);

uniform vec3 indoor_sun_ray = vec3(-0.38, 0.68, -0.62);
uniform float indoor_sun_vis = -1.0; // >= 0.0 uses explicit outdoor solar visibility; < 0.0 falls back safely
uniform int indoor_win_count = 0;
uniform vec4 indoor_win_pos_rot[16]; // xyz: 窗户世界中心, w: 朝内法线 yaw (弧度)
uniform vec4 indoor_win_size[16];    // x: 开孔半宽, y: 开孔半高, z: 是否带十字窗棂(>0.5), w: 天光权重

varying vec3 v_world_pos;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float bayer2x2(ivec2 sp) {
	int idx = (sp.x & 1) + ((sp.y & 1) << 1);
	if (idx == 0) return -0.375;
	if (idx == 3) return -0.125;
	if (idx == 1) return  0.125;
	return 0.375;
}

bool hasFrontWing() {
	return (front_wing_rect.y > front_wing_rect.x + 0.05) && (front_wing_rect.w > front_wing_rect.z + 0.05);
}

// Distance to the back, sides, front and the two cut-out corners. Use the
// same outline in metres for tile seams and in screen pixels for the inlay.
float floorMargin(vec2 p, vec2 units, bool door_gap) {
	float d = min((room_half_xz.x - abs(p.x)) * units.x, (p.y + room_half_xz.y) * units.y);
	float front = room_half_xz.y;
	if (hasFrontWing()) {
		front = front_wing_rect.w;
		float setback = (room_half_xz.y - p.y) * units.y;
		if (front_wing_rect.x > -room_half_xz.x + 0.04) {
			d = min(d, max((p.x - front_wing_rect.x) * units.x, setback));
		}
		if (front_wing_rect.y < room_half_xz.x - 0.04) {
			d = min(d, max((front_wing_rect.y - p.x) * units.x, setback));
		}
	}
	return door_gap ? d : min(d, (front - p.y) * units.y);
}

int sampleFloorZoneUv(vec2 uv) {
	return int(round(textureLod(zone_map_tex, uv, 0.0).r * 255.0));
}

// 返回 vec2(4格窗棂直射阳光 [0..1], 窗户+玄关天光半球漫反射 GI [0..1])
vec2 evalIndoorDaylightField(vec3 world_p, bool need_direct_sun) {
	vec3 s_up = normalize(vec3(indoor_sun_ray.x, max(indoor_sun_ray.y, 0.26), indoor_sun_ray.z));
	// dir_to_sun.x < 0 (morning east/left) -> incoming sun travels +X into left wall (wn_xz = +1, 0);
	// dir_to_sun.x > 0 (afternoon west/right) -> incoming sun travels -X into right wall (wn_xz = -1, 0);
	// back wall (wn_xz = 0, +1) receives daylight across both z sign conventions.
	vec2 sun_into_room_xz = normalize(vec2(-s_up.x, max(abs(s_up.z), 0.001)));
	float throw_scale = clamp(1.08 / max(s_up.y, 0.34), 0.88, 1.95);
	float hd_scale = clamp(throw_scale * 0.74, 0.88, 1.48);
	float direct_sun = 0.0;
	float sky_gi = 0.0;

	int win_n = min(indoor_win_count, 16);
	for (int i = 0; i < 16; i++) {
		if (i >= win_n) {
			break;
		}
		vec3 wp = indoor_win_pos_rot[i].xyz;
		float wyaw = indoor_win_pos_rot[i].w;
		vec2 wn_xz = vec2(mv_fast_sin(wyaw), mv_fast_cos(wyaw));
		vec2 wt_xz = vec2(wn_xz.y, -wn_xz.x);
		vec4 wsz = indoor_win_size[i];

		// 天光半球漫射池 (后墙/左墙/右墙全方向向量化)
		vec2 to_xz = world_p.xz - wp.xz;
		float forward_d = max(0.0, dot(to_xz, wn_xz));
		float lateral_d = abs(dot(to_xz, wt_xz));
		float gi_ellip = length(vec2(lateral_d / max(wsz.x * 2.45, 1.2), (forward_d - 0.55) / 6.2));
		float win_gi = (1.0 - smoothstep(0.12, 1.18, gi_ellip)) * wsz.w;
		sky_gi = max(sky_gi, win_gi);

		// 3D 窗框光线投射: 仅朝向太阳来光一侧的真实开窗沿朝内法线投射 4 格十字窗棂暖阳斑，消除背光墙对冲假阳斑
		if (need_direct_sun && wsz.y > 0.08 && s_up.y > 0.16) {
			float wall_inward_facing = smoothstep(0.0, 0.22, dot(sun_into_room_xz, wn_xz));
			if (wall_inward_facing > 0.001) {
				float sun_lat = -dot(vec2(s_up.x, s_up.z), wt_xz);
				float lat_throw = sun_lat * 2.15;
				vec2 raw_c = wp.xz + wn_xz * (1.92 * throw_scale) + wt_xz * lat_throw;
				vec2 patch_c = vec2(
					clamp(raw_c.x, -room_half_xz.x + 0.95, room_half_xz.x - 0.95),
					clamp(raw_c.y, -room_half_xz.y + 0.78, room_half_xz.y - 0.68)
				);
				vec2 rel = world_p.xz - patch_c;
				float skew_v = dot(rel, wn_xz);
				float skew_u = dot(rel, wt_xz) - skew_v * (sun_lat * 0.38);
				float hw = wsz.x * 1.02;
				float hd = wsz.y * hd_scale;

				if (abs(skew_u) < hw && abs(skew_v) < hd) {
					bool blocked_by_muntin = (wsz.z > 0.5) && (abs(skew_u) < 0.12 || abs(skew_v) < 0.11);
					if (!blocked_by_muntin) {
						float edge_soft = min(hw - abs(skew_u), hd - abs(skew_v));
						direct_sun = max(direct_sun, smoothstep(0.0, 0.13, edge_soft) * wall_inward_facing);
					}
				}
			}
		}
	}

	if (has_front_exit) {
		// 前景玄关门洞迎宾漫射天光与浅暖阳斑 (支持前伸翼房随门洞外移)
		bool has_wing = hasFrontWing();
		float eff_front_z = has_wing ? front_wing_rect.w : room_half_xz.y;

		vec2 door_p = vec2(door_x, eff_front_z - 0.55);
		float door_gi = 1.0 - smoothstep(0.35, 4.2, length((world_p.xz - door_p) * vec2(0.72, 0.95)));
		sky_gi = max(sky_gi, door_gi * 0.62);

		if (need_direct_sun) {
			float porch_lo_x = has_wing ? (front_wing_rect.x + 1.4) : (-room_half_xz.x + 1.4);
			float porch_hi_x = has_wing ? (front_wing_rect.y - 1.4) : (room_half_xz.x - 1.4);
			float porch_min_x = min(porch_lo_x, porch_hi_x);
			float porch_max_x = max(porch_lo_x, porch_hi_x);
			vec2 porch_c = vec2(clamp(door_x - s_up.x * 1.05, porch_min_x, porch_max_x), eff_front_z - 1.02);
			vec2 pd = abs(world_p.xz - porch_c);
			if (pd.x < 1.12 && pd.y < 0.78) {
				direct_sun = max(direct_sun, smoothstep(0.0, 0.16, min(1.12 - pd.x, 0.78 - pd.y)) * 0.82);
			}
		}
	}

	return vec2(direct_sun, clamp(sky_gi, 0.0, 1.0));
}

// 1. 错缝木榫宽橡木地板
vec3 evalRunningBondPlanks(vec2 p, vec3 c_pri, vec3 c_sec, vec3 c_inl, vec3 c_grv) {
	float plankH = 6.0;
	float plankW = 30.0;
	float row = floor(p.y / plankH);
	float ly = mod(p.y, plankH);
	float stagger = mod(row * 13.0 + floor(row * 0.5) * 7.0, plankW);
	float sx = p.x + stagger;
	float col = floor(sx / plankW);
	float lx = mod(sx, plankW);

	vec2 bid = vec2(col, row);
	float seed = hash21(bid + vec2(17.3, 41.9));
	float tone = hash21(bid * 1.7 + vec2(5.1, 13.7));

	vec3 plank = mix(c_pri, c_sec, smoothstep(0.15, 0.85, seed) * 0.55);
	plank *= (0.958 + 0.084 * tone);

	float grainWave = hash21(vec2(floor(lx * 0.25) + col * 11.0, ly + row * 7.0));
	if (ly >= 2.0 && ly <= 4.0 && grainWave > 0.84) {
		plank *= 0.962;
	} else if (ly == 1.0) {
		plank = mix(plank, c_inl, 0.11);
	}

	if ((lx == 2.0 || lx == plankW - 2.0) && (ly == 2.0 || ly == 4.0) && seed > 0.35) {
		plank = mix(plank, c_grv, 0.52);
	}

	if (ly < 1.0) {
		return mix(plank, c_grv, 0.44);
	}
	if (lx < 1.0) {
		return mix(plank, c_grv, 0.52);
	}
	return plank;
}

// 2. 法式人字斜纹拼花木地板
vec3 evalChevronParquet(vec2 p, vec3 c_pri, vec3 c_sec, vec3 c_inl, vec3 c_grv) {
	float colW = 11.0;
	float slatH = 5.0;
	float col = floor(p.x / colW);
	float lx = mod(p.x, colW);
	bool rightLean = (mod(col, 2.0) < 0.5);

	float diagU = rightLean ? (p.y + lx * 0.5) : (p.y + (colW - 1.0 - lx) * 0.5);
	float slatIdx = floor(diagU / slatH);
	float su = mod(diagU, slatH);

	vec2 bid = vec2(col, slatIdx);
	float seed = hash21(bid + vec2(29.1, 63.7));

	vec3 base = mix(c_pri, c_sec, seed * 0.48);
	base *= (rightLean ? 1.036 : 0.966) * (0.975 + 0.05 * hash21(bid + 9.2));

	if (su >= 1.0 && su < 2.0) {
		base = mix(base, c_inl, 0.09);
	}
	if (lx < 1.0) {
		return mix(base, c_grv, 0.42);
	}
	if (su < 1.0) {
		return mix(base, c_grv, 0.36);
	}
	return base;
}

// 3. 经典书斋席纹方格木拼花
vec3 evalBasketweaveParquet(vec2 p, vec3 c_pri, vec3 c_sec, vec3 c_grv) {
	float tileSz = 9.0;
	vec2 tile = floor(p / tileSz);
	vec2 lt = mod(p, tileSz);
	bool horiz = (mod(tile.x + tile.y, 2.0) < 0.5);

	float subIdx = horiz ? floor(lt.y / 3.0) : floor(lt.x / 3.0);
	float subRem = horiz ? mod(lt.y, 3.0) : mod(lt.x, 3.0);
	float seed = hash21(tile * 3.1 + subIdx * 7.7);

	vec3 base = mix(c_pri, c_sec, seed * 0.50);
	base *= (horiz ? 1.032 : 0.968) * (0.975 + 0.05 * seed);

	if (lt.x < 1.0 || lt.y < 1.0) {
		return mix(base, c_grv, 0.46);
	}
	if (subRem < 1.0) {
		return mix(base, c_grv, 0.25);
	}
	return base;
}

// 4. 手作倒角红陶暖石方砖
vec3 evalArtisanStoneTile(vec2 p, vec3 c_pri, vec3 c_sec, vec3 c_inl, vec3 c_grv) {
	float tw = 12.0;
	float th = 8.0;
	float row = floor(p.y / th);
	float stag = mod(row, 2.0) * (tw * 0.5);
	vec2 cell = vec2(floor((p.x + stag) / tw), row);
	vec2 lc = vec2(mod(p.x + stag, tw), mod(p.y, th));
	float seed = hash21(cell + vec2(43.2, 11.8));

	vec3 tile = mix(c_pri, c_sec, smoothstep(0.2, 0.8, seed) * 0.62);
	tile *= (0.962 + 0.075 * hash21(cell * 2.3 + 5.0));

	if ((lc.x == 1.0 && lc.y > 1.0) || (lc.y == 1.0 && lc.x > 1.0)) {
		tile = mix(tile, c_inl, 0.14);
	}
	bool cornerChamfer = (lc.x <= 1.0 && lc.y <= 1.0) || (lc.x >= tw - 1.0 && lc.y <= 1.0);
	if (lc.x < 1.0 || lc.y < 1.0 || cornerChamfer) {
		return mix(tile, c_grv, 0.48);
	}
	return tile;
}

vec3 evalPatternDispatch(int pat, vec2 p, vec3 c_pri, vec3 c_sec, vec3 c_inl, vec3 c_grv) {
	if (pat == 4 || pat == 5) {
		vec2 grid = vec2(p.x, p.y * 2.0);
		if (pat == 5) grid = vec2(grid.x + grid.y, grid.x - grid.y);
		vec2 tile = floor(grid / 16.0);
		vec2 edge = mod(grid, 16.0);
		float odd = mod(tile.x + tile.y, 2.0);
		vec3 body = mix(c_pri, mix(c_sec, c_inl, 0.58), odd);
		if (pat == 5 && length(edge - 8.0) < 2.2) body = c_inl;
		if (edge.x < 1.0 || edge.y < 1.0) body = mix(body, c_grv, 0.55);
		return body * (0.96 + 0.08 * hash21(tile));
	}
	if (pat == 1) {
		return evalChevronParquet(p, c_pri, c_sec, c_inl, c_grv);
	} else if (pat == 2) {
		return evalBasketweaveParquet(p, c_pri, c_sec, c_grv);
	} else if (pat == 3) {
		return evalArtisanStoneTile(p, c_pri, c_sec, c_inl, c_grv);
	}
	return evalRunningBondPlanks(p, c_pri, c_sec, c_inl, c_grv);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// 严格对齐 442x278 室内 -30° 正交相机 1:1 屏幕纹素晶格 (1m = 16px X, 8px Z)
	vec2 p = floor(v_world_pos.xz * vec2(16.0, 8.0));

	int act_pat = floor_pattern;
	vec3 act_pri = wood_primary;
	vec3 act_sec = wood_secondary;
	vec3 act_brd = wood_border;
	vec3 act_inl = wood_inlay;
	vec3 act_grv = wood_groove;
	int cur_z_id = 0;
	int zone_border_tier = 0; // 0: 内部, 1: 1px胡桃木收口线, 2: 2px暖铜嵌条

	bool has_wing = hasFrontWing();
	float eff_front_z = has_wing ? front_wing_rect.w : room_half_xz.y;
	float wall_margin_m = floorMargin(v_world_pos.xz, vec2(1.0), false);

	if (zone_map_active) {
		vec2 inv_zone_span = vec2(1.0 / max(2.0 * room_half_xz.x, 0.001), 1.0 / max(room_half_xz.y + eff_front_z, 0.001));
		vec2 zone_uv = (v_world_pos.xz + room_half_xz) * inv_zone_span;
		cur_z_id = sampleFloorZoneUv(zone_uv);
		if (cur_z_id >= 1 && cur_z_id <= 8) {
			int tidx = cur_z_id - 1;
			act_pat = theme_patterns[tidx];
			act_pri = mv_srgb_lit(theme_primary[tidx]);
			act_sec = mv_srgb_lit(theme_secondary[tidx]);
			act_brd = mv_srgb_lit(theme_border[tidx]);
			act_inl = mv_srgb_lit(theme_inlay[tidx]);
			act_grv = mv_srgb_lit(theme_groove[tidx]);
		}
		// 仅在远离四周外墙框的内侧检测 1px/2px 邻域索引变化，自动绘制 1:1 像素对齐双线门槛压边条
		if (wall_margin_m > 0.28) {
			vec2 step1_x = vec2(inv_zone_span.x * 0.0625, 0.0);
			vec2 step1_z = vec2(0.0, inv_zone_span.y * 0.125);
			int nx_l = sampleFloorZoneUv(zone_uv - step1_x);
			int nx_r = sampleFloorZoneUv(zone_uv + step1_x);
			int nz_u = sampleFloorZoneUv(zone_uv - step1_z);
			int nz_d = sampleFloorZoneUv(zone_uv + step1_z);
			if (nx_l != cur_z_id || nx_r != cur_z_id || nz_u != cur_z_id || nz_d != cur_z_id) {
				zone_border_tier = 1;
			} else if (cur_z_id > 0) {
				vec2 step2_x = step1_x * 2.0;
				vec2 step2_z = step1_z * 2.0;
				int nx2_l = sampleFloorZoneUv(zone_uv - step2_x);
				int nx2_r = sampleFloorZoneUv(zone_uv + step2_x);
				int nz2_u = sampleFloorZoneUv(zone_uv - step2_z);
				int nz2_d = sampleFloorZoneUv(zone_uv + step2_z);
				if (nx2_l != cur_z_id || nx2_r != cur_z_id || nz2_u != cur_z_id || nz2_d != cur_z_id) {
					zone_border_tier = 2;
				}
			}
		}
	}

	vec3 col = evalPatternDispatch(act_pat, p, act_pri, act_sec, act_inl, act_grv);

	// 子房间分区内侧胡桃木+黄铜门槛收口嵌条
	if (zone_border_tier == 1) {
		col = mix(act_brd, wood_border, 0.5);
	} else if (zone_border_tier == 2) {
		col = mix(col, act_inl, 0.76);
	}

	// 四周胡桃木 + 暖金细嵌线双层压边画框 (前玄关门洞处自然开口衔接迎宾垫；支持翼房折线外轮廓与内转角 90° 企口收边)
	bool in_door_gap = has_front_exit && (abs(v_world_pos.x - door_x) < 1.42) && (v_world_pos.z > eff_front_z - 1.15);
	float border_px = floorMargin(v_world_pos.xz, vec2(16.0, 8.0), in_door_gap);

	if (border_px < 4.5) {
		float b_grain = hash21(vec2(floor(p.x * 0.25), floor(p.y * 0.25)));
		col = act_brd * (0.96 + 0.08 * b_grain);
	} else if (border_px < 5.6) {
		col = mix(col, act_inl, 0.72);
	} else if (border_px < 6.6) {
		col = mix(col, act_grv, 0.52);
	}

	// r21 · 室内装修分区涂刷悬浮像素准星框 (removed brittle VIEWPORT_SIZE.y < 900.0 guard so 1080p/1440p/4K show brush cursor!)
	if (brush_hover_active) {
		vec2 hd = abs(v_world_pos.xz - brush_hover_rect.xy);
		if (hd.x <= brush_hover_rect.z && hd.y <= brush_hover_rect.w) {
			float rem_x = (brush_hover_rect.z - hd.x) * 16.0;
			float rem_z = (brush_hover_rect.w - hd.y) * 8.0;
			if (min(rem_x, rem_z) < 1.35) {
				col = mix(col, mv_srgb_lit(vec3(1.0, 0.92, 0.58)), 0.78);
			} else {
				col = mix(col, mv_srgb_lit(vec3(1.0, 0.96, 0.80)), 0.14);
			}
		}
	}

	// 墙根踢脚线与四角柔和像素量化暗角 (有翼房时避免原 +hz 处出现截断暗带)
	ivec2 bxy = ivec2(FRAGCOORD.xy) & ivec2(1, 1);
	float dither = bayer2x2(bxy) * 0.12;

	float wall_prox = 1.0 - smoothstep(0.0, 1.15, min(room_half_xz.x - abs(v_world_pos.x), v_world_pos.z + room_half_xz.y));
	vec2 norm_room = v_world_pos.xz / max(room_half_xz, vec2(1.0));
	if (has_wing) {
		if (v_world_pos.z > 0.0) {
			float in_wing_x = smoothstep(front_wing_rect.x - 1.2, front_wing_rect.x + 0.4, v_world_pos.x)
				* (1.0 - smoothstep(front_wing_rect.y - 0.4, front_wing_rect.y + 1.2, v_world_pos.x));
			float z_denom = mix(room_half_xz.y, front_wing_rect.w, in_wing_x);
			norm_room.y = v_world_pos.z / max(z_denom, 1.0);
		}
		if (v_world_pos.z > room_half_xz.y - 0.4) {
			float tall_fade = 1.0 - smoothstep(room_half_xz.y - 0.4, room_half_xz.y + 0.75, v_world_pos.z);
			float wing_side_d = min(v_world_pos.x - front_wing_rect.x, front_wing_rect.y - v_world_pos.x);
			float wing_side_ao = (1.0 - smoothstep(0.0, 0.52, wing_side_d)) * 0.42;
			wall_prox = max(wall_prox * tall_fade, wing_side_ao * smoothstep(room_half_xz.y - 0.25, room_half_xz.y + 0.35, v_world_pos.z));
		}
	}
	float deep_corner = smoothstep(0.58, 1.24, length(norm_room * vec2(0.92, 0.96) - vec2(0.0, 0.14)));
	float cozy_ao_raw = clamp(wall_prox * 0.56 + deep_corner * 0.48 + dither, 0.0, 1.0);

	if (cozy_ao_raw > 0.66) {
		col *= vec3(0.82, 0.81, 0.89);
	} else if (cozy_ao_raw > 0.34) {
		col *= vec3(0.91, 0.90, 0.95);
	}

	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float furn_att = smoothstep(0.22, 0.82, clamp(ATTENUATION, 0.0, 1.0));
		// Explicit indoor_sun_vis decouples outdoor sun patches from ceiling-light time_of_day_shade_bias!
		float sun_vis = (indoor_sun_vis >= 0.0)
			? clamp(indoor_sun_vis, 0.0, 1.0)
			: ((indoor_win_count > 0)
				? ((1.0 - smoothstep(0.32, 0.56, time_of_day_shade_bias)) * smoothstep(0.02, 0.16, indoor_sun_ray.y))
				: 0.0);
		sun_vis *= (1.0 - mv_climate.x * 0.84);

		vec2 dl = evalIndoorDaylightField(v_world_pos, sun_vis > 0.01);
		float win_sun = dl.x * furn_att;
		float sky_gi = dl.y;

		ivec2 bxy = ivec2(FRAGCOORD.xy) & ivec2(1, 1);
		float dither = bayer2x2(bxy);

		float gi_q = sky_gi + dither * 0.16;
		vec3 ambient_tier = vec3(0.84, 0.83, 0.91);
		if (gi_q > 0.56) {
			ambient_tier = vec3(1.02, 1.00, 0.98);
		} else if (gi_q > 0.24) {
			ambient_tier = vec3(0.93, 0.92, 0.96);
		}

		vec3 furn_shadow_tint = vec3(0.67, 0.68, 0.80);
		vec3 lit_mul = mix(furn_shadow_tint, ambient_tier, furn_att);

		float halo = smoothstep(0.32, 0.99, sky_gi) * sun_vis;
		lit_mul *= vec3(1.0) + vec3(0.14, 0.086, 0.038) * halo;
		if (sun_vis > 0.04 && win_sun + dither * 0.14 > 0.46) {
			vec3 warm_sun_boost = vec3(1.25, 1.18, 1.02);
			lit_mul = mix(lit_mul, warm_sun_boost, sun_vis * 0.92);
		}

		lit_mul *= max(1.0 - time_of_day_shade_bias * 0.20, 0.50);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		DIFFUSE_LIGHT += lit_mul * mv_srgb_to_lin(night_tint);
#else
		DIFFUSE_LIGHT += lit_mul * night_tint;
#endif
	} else {
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float ndl = 0.38 + 0.62 * max(dot(NORMAL, LIGHT), 0.0);
		float raw_i = (a * a * (3.0 - 2.0 * a)) * ndl;
		ivec2 bxy = ivec2(FRAGCOORD.xy) & ivec2(1, 1);
		float qi = raw_i + bayer2x2(bxy) * 0.075;

		float band = 0.0;
		if (qi > 0.54) {
			band = 0.88;
		} else if (qi > 0.26) {
			band = 0.50;
		} else if (qi > 0.09) {
			band = 0.21;
		}
		if (band > 0.0) {
			vec3 raw_e = LIGHT_COLOR * (band * 0.82);
			vec3 rolled_e = raw_e / (vec3(1.0) + raw_e * 0.92);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
			vec3 base_lin = ALBEDO * (max(1.0 - time_of_day_shade_bias * 0.20, 0.50) * 0.88) * mv_srgb_to_lin(night_tint);
			DIFFUSE_LIGHT += mv_compat_point_radiance(base_lin, ALBEDO * rolled_e) / max(ALBEDO, vec3(0.02));
#else
			DIFFUSE_LIGHT += rolled_e;
#endif
		}
	}
}
