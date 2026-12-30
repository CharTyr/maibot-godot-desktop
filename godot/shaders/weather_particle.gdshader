shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_disabled, depth_draw_never, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 · 100% GPU 顶点闭式模拟像素天气粒子与雨滴涟漪着色器 (昼夜/街灯自然受光调制 + 暂停帧时钟确定性)
// weather_mode:
//   0 = indoor_motes   (室内阳光浮尘)
//   1 = clear_pollen   (室外晴午花粉绒毛)
//   2 = falling_leaves (3D 翻滚菱形落叶/花瓣)
//   3 = summer_rain    (斜织风吹像素雨丝)
//   4 = soft_snow      (静谧冬日初雪)
//   5 = ground_ripples (地面/水面扩散像素雨滴涟漪环)

uniform float intensity = 1.0;
uniform int weather_mode = 1;
uniform vec2 cam_angles = vec2(-0.49, 0.0);
uniform vec3 focus_origin = vec3(0.0);
uniform float sim_time_offset = 4.2;
uniform int pal_count = 3;
uniform vec3 pal_col_0 : source_color = vec3(1.0, 0.976, 0.839);
uniform vec3 pal_col_1 : source_color = vec3(0.980, 0.957, 0.902);
uniform vec3 pal_col_2 : source_color = vec3(0.965, 0.863, 0.549);
uniform vec3 pal_col_3 : source_color = vec3(0.890, 0.560, 0.690);
uniform vec3 pal_col_4 : source_color = vec3(0.850, 0.480, 0.240);

varying vec4 v_col;
varying vec2 v_uv;

vec3 pick_palette(int idx) {
	int m = idx % max(pal_count, 1);
	if (m == 0) return pal_col_0;
	if (m == 1) return pal_col_1;
	if (m == 2) return pal_col_2;
	if (m == 3) return pal_col_3;
	return pal_col_4;
}

vec3 transform_euler_yxz_scale(vec3 v, vec3 euler_xyz, vec3 sc) {
	vec3 p = v * sc;
	float cz = cos(euler_xyz.z);
	float sz = sin(euler_xyz.z);
	p = vec3(p.x * cz - p.y * sz, p.x * sz + p.y * cz, p.z);

	float cx = cos(euler_xyz.x);
	float sx = sin(euler_xyz.x);
	p = vec3(p.x, p.y * cx - p.z * sx, p.y * sx + p.z * cx);

	float cy = cos(euler_xyz.y);
	float sy = sin(euler_xyz.y);
	return vec3(p.x * cy + p.z * sy, p.y, -p.x * sy + p.z * cy);
}

float wrap_pos(float val, float span) {
	return mod(mod(val, span) + span, span);
}

float wrap_around(float world_coord, float center, float half_span) {
	float span = half_span * 2.0;
	float lo = center - half_span;
	return lo + fract((world_coord - lo) / span) * span;
}

void vertex() {
	v_uv = UV;
	NORMAL = vec3(0.0, 1.0, 0.0);
	if (intensity <= 0.001) {
		VERTEX = vec3(0.0);
		v_col = vec4(0.0);
	} else {
		float t = mv_climate.w + sim_time_offset;

		if (weather_mode == 5) {
		// 地面/高台/水面扩散雨滴涟漪环: INSTANCE_CUSTOM = (phase, speed, runoff, 0), MODEL_MATRIX.origin = (rx, ry, rz)
		float ph = fract(INSTANCE_CUSTOM.x + t * INSTANCE_CUSTOM.y);
		float rad_sc = (0.28 + ph * 0.64) * mix(0.78, 1.03, INSTANCE_CUSTOM.z);
		vec3 v_loc = VERTEX * vec3(rad_sc, 1.0, rad_sc);
		if (INSTANCE_CUSTOM.z < 0.5 && dot(focus_origin.xz, focus_origin.xz) > 0.0001) {
			vec3 inst_orig = MODEL_MATRIX[3].xyz;
			float wx = wrap_around(inst_orig.x, focus_origin.x, 22.0);
			float wz = wrap_around(inst_orig.z, focus_origin.z, 16.0);
			float dx = wx - inst_orig.x;
			float dz = wz - inst_orig.z;
			if (abs(dx) > 0.001 || abs(dz) > 0.001) {
				v_loc += vec3(dx, (focus_origin.y + 0.05) - inst_orig.y, dz);
			}
		}
		VERTEX = v_loc;
		v_col = vec4(mv_srgb_lit(vec3(0.86, 0.95, 1.0)), 1.05 + ph * 0.90);
	} else {
		float h1 = INSTANCE_CUSTOM.x;
		float h2 = INSTANCE_CUSTOM.y;
		float h3 = INSTANCE_CUSTOM.z;
		int col_idx = int(round(INSTANCE_CUSTOM.w));
		vec3 col = pick_palette(col_idx);

		vec3 pos = vec3(0.0);
		vec3 eul = vec3(cam_angles.x, cam_angles.y, 0.0);
		vec3 sc = vec3(0.09);
		float alpha = 0.85;
		const float TAU_F = 6.2831853;
		const float HALF_X = 22.0;
		const float HALF_Z = 16.0;
		const float SPAN_X = 44.0;
		const float SPAN_Z = 32.0;

		if (weather_mode == 0) {
			pos.x = focus_origin.x - 5.2 + h1 * 10.4 + sin(t * 0.55 + h2 * TAU_F) * 0.45;
			pos.y = focus_origin.y + 0.55 + wrap_pos(h2 * 3.4 + t * 0.14, 3.4);
			pos.z = focus_origin.z - 3.2 + h3 * 5.8 + cos(t * 0.48 + h1 * TAU_F) * 0.35;
			float sc_m = 0.088 + h1 * 0.032;
			sc = vec3(sc_m);
			alpha = 0.72;
		} else if (weather_mode == 1) {
			float raw_x = -HALF_X + h1 * SPAN_X + t * (0.38 + h3 * 0.25);
			float raw_z = -HALF_Z + h3 * SPAN_Z + cos(t * 0.7 + h2 * TAU_F) * 0.42;
			pos.x = wrap_around(raw_x, focus_origin.x, HALF_X);
			pos.y = focus_origin.y + 0.55 + h2 * 6.8 + sin(t * 0.9 + h1 * TAU_F) * 0.38;
			pos.z = wrap_around(raw_z, focus_origin.z, HALF_Z);
			float sc_p = 0.092 + h1 * 0.034;
			sc = vec3(sc_p);
			eul.z = 0.78;
			alpha = 0.76;
		} else if (weather_mode == 2) {
			float cycle = fract(h2 + t * (0.095 + h3 * 0.045));
			pos.y = focus_origin.y + 9.2 * (1.0 - cycle) + 0.18;
			float drift_x = -HALF_X + h1 * SPAN_X + cycle * 4.6 + sin(t * 1.6 + h1 * TAU_F) * 0.72;
			float drift_z = -HALF_Z + h3 * SPAN_Z + cos(t * 1.3 + h2 * TAU_F) * 0.45;
			pos.x = wrap_around(drift_x, focus_origin.x, HALF_X);
			pos.z = wrap_around(drift_z, focus_origin.z, HALF_Z);
			float sc_l = 0.85 + h3 * 0.35;
			eul = vec3(
				-0.38 + sin(t * 2.1 + h1 * TAU_F) * 0.55,
				0.14 + cos(t * 1.5 + h2 * TAU_F) * 0.45,
				t * 1.8 + h3 * TAU_F
			);
			sc = vec3(0.38 * sc_l, 0.34 * sc_l, 0.34 * sc_l);
			alpha = 0.96;
		} else if (weather_mode == 3) {
			float r_cycle = fract(h2 + t * (1.35 + h3 * 0.35));
			pos.y = focus_origin.y + 11.4 * (1.0 - r_cycle) + 0.15;
			float raw_rx = -HALF_X + h1 * SPAN_X + r_cycle * 3.15;
			float raw_rz = -HALF_Z + h3 * SPAN_Z;
			pos.x = wrap_around(raw_rx, focus_origin.x, HALF_X);
			pos.z = wrap_around(raw_rz, focus_origin.z, HALF_Z);
			float streak_len = 0.36 + h3 * 0.45;
			eul.z = -0.27;
			sc = vec3(0.072, streak_len, 0.072);
			alpha = 0.18 + h1 * 0.08 + h3 * 0.22;
		} else {
			float s_cycle = fract(h2 + t * (0.14 + h3 * 0.06));
			pos.y = focus_origin.y + 9.8 * (1.0 - s_cycle) + 0.12;
			float raw_sx = -HALF_X + h1 * SPAN_X + sin(t * 1.1 + h3 * TAU_F) * 0.85;
			float raw_sz = -HALF_Z + h3 * SPAN_Z + cos(t * 0.9 + h1 * TAU_F) * 0.45;
			pos.x = wrap_around(raw_sx, focus_origin.x, HALF_X);
			pos.z = wrap_around(raw_sz, focus_origin.z, HALF_Z);
			float sc_s = 0.105 + h1 * 0.048;
			eul = vec3(-0.46, 0.14, t + h2 * 3.0);
			sc = vec3(sc_s);
			alpha = 0.90;
		}

		VERTEX = transform_euler_yxz_scale(VERTEX, eul, sc) + pos;
		v_col = vec4(col, alpha);
		}
	}
}

void fragment() {
	vec3 dark_floor = mv_srgb_lit(vec3(0.06, 0.05, 0.05));
	if (v_col.a > 1.0) {
		float ph = clamp((v_col.a - 1.05) / 0.90, 0.0, 1.0);
		float r = length(v_uv * 2.0 - vec2(1.0));
		float outer_r = 0.28 + ph * 0.70;
		if (r > outer_r || r < max(0.0, outer_r - 0.22)) {
			discard;
		}
		ALBEDO = max(v_col.rgb, dark_floor);
		ALPHA = (1.0 - ph * 0.85) * 0.55;
	} else {
		ALBEDO = max(v_col.rgb, dark_floor);
		ALPHA = clamp(v_col.a, 0.0, 1.0);
	}
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA *= intensity;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		vec3 sun_radiance = LIGHT_COLOR / 3.14159265;
		if (weather_mode == 4) {
			// Soft snow keeps crisp cool moonlight visibility at night without glowing neon
			DIFFUSE_LIGHT += max(sun_radiance * 1.05, vec3(0.58, 0.64, 0.78));
		} else if (weather_mode == 3 || weather_mode == 5) {
			// Rain streaks and ground rain ripples stay legible against wet stone and water
			DIFFUSE_LIGHT += max(sun_radiance * 1.12, vec3(0.42, 0.48, 0.62));
		} else {
			// Falling leaves, pollen, and indoor motes modulate naturally with sun/moon & tree shadows
			float sh = mix(0.68, 1.0, clamp(ATTENUATION, 0.0, 1.0));
			DIFFUSE_LIGHT += max(sun_radiance * sh, vec3(0.18, 0.21, 0.32));
		}
	} else {
		float a = clamp(ATTENUATION, 0.0, 1.0);
		vec3 raw_e = (LIGHT_COLOR / 3.14159265) * (a * a * (3.0 - 2.0 * a)) * 0.55;
		DIFFUSE_LIGHT += raw_e / (vec3(1.0) + raw_e * 1.25);
	}
}
