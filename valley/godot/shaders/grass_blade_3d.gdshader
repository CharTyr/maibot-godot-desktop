shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley v3 (r31) · 3D 墙根/崖缘草尖着色器 (草根 UV.y=1 零位移 + 深根 AO + 草尖 UV.y=0 摆动与顶花 + 多居民高程隔离踏草拨开回弹)

uniform vec3 grass_lit : source_color = vec3(0.565, 0.722, 0.345);
uniform vec3 grass_mid : source_color = vec3(0.435, 0.612, 0.298);
uniform vec3 grass_base : source_color = vec3(0.345, 0.518, 0.262);
uniform vec3 grass_shade : source_color = vec3(0.268, 0.432, 0.232);

uniform vec3 flower_a : source_color = vec3(0.925, 0.825, 0.410);
uniform vec3 flower_b : source_color = vec3(0.945, 0.935, 0.855);
uniform vec3 flower_c : source_color = vec3(0.875, 0.565, 0.705);

uniform vec3 night_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float time_shade_bias = 0.0;
uniform float wind_boost = 1.0;
uniform float wind_period = 5.0;
uniform float precip_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec2 mouse_world_xz = vec2(9999.0, 9999.0);

uniform int actor_contact_count = 0;
uniform vec4 actor_contacts[16];

varying float v_blade_h;
varying vec4 v_custom;
varying float v_part_glint;

float windSpringHarmonic(float phase, float n) {
	float ratio = n / 3.35;
	float realPart = 1.0 - ratio * ratio;
	float loss = 2.0 * 0.24 * ratio;
	return (realPart * cos(n * phase) + loss * sin(n * phase))
		/ max(realPart * realPart + loss * loss, 0.0001);
}

void vertex() {
	vec3 root_world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	// _build_3d_tuft_mesh emits UV.y = 1.0 at blade root (y=0) and UV.y = 0.0 at blade tip (y=h)
	float tip = clamp(1.0 - UV.y, 0.0, 1.0);
	v_blade_h = tip;
	v_custom = INSTANCE_CUSTOM;

	float clk = mv_climate.w;
	float live_wind_mult = clamp(wind_boost * (1.0 + mv_climate.y * 0.36 + precip_amount * 0.18), 0.0, 2.25);
	vec2 root_wp = root_world.xz * vec2(16.0, 8.0);
	vec2 waveVec = vec2(0.78, 0.42) / 135.0;
	float cycles = mod(clk * max(live_wind_mult, 0.25), 3.0 * wind_period) / wind_period - dot(root_wp, waveVec);
	float phase = 6.2831853 * fract(cycles);
	float bend_osc = (35.0
		- 56.0 * windSpringHarmonic(phase, 1.0)
		+ 28.0 * windSpringHarmonic(phase, 2.0)
		-  8.0 * windSpringHarmonic(phase, 3.0)
		+        windSpringHarmonic(phase, 4.0)) / 128.0;

	float eff_str = 0.58 * live_wind_mult;
	float sway_x = (eff_str * bend_osc + 0.14 * eff_str * sin(clk * 1.55 - dot(root_wp, vec2(0.028, 0.019)))) * 0.20;
	sway_x = 0.72 * sway_x + valley_gust(root_world.xz) * 0.086 * clamp(wind_boost, 0.0, 1.5);

	vec2 dm = root_world.xz - mouse_world_xz;
	float m_env = exp(-dot(dm, dm) / 0.85);
	vec2 world_push_xz = vec2(sway_x + clamp(dm.x * 0.40, -0.18, 0.18) * m_env, sway_x * 0.40 + clamp(dm.y * 0.24, -0.10, 0.10) * m_env);
	float drop_y = 0.0;
	float part_env_max = 0.0;

	// r31 · 居民实时位置与高程局部压弯 + 离开弹性回弹 (正交投影回随机旋转实例局部空间，确保真世界径向外分且隔层不串扰)
	for (int ak = 0; ak < 16; ak++) {
		if (ak >= actor_contact_count) {
			break;
		}
		vec4 ac = actor_contacts[ak];
		float elev_gate = 1.0 - smoothstep(0.24, 0.46, abs(ac.y - root_world.y));
		if (elev_gate <= 0.001) {
			continue;
		}
		vec2 d_act = root_world.xz - ac.xz;
		float d2 = dot(d_act, d_act);
		if (d2 > 1.65) {
			continue;
		}
		float env = exp(-d2 / 0.38) * elev_gate;
		float d_len = length(d_act);
		vec2 out_dir = (d_len > 0.06)
			? (d_act / d_len)
			: normalize(vec2((v_custom.r < 0.5) ? -1.0 : 1.0, (v_custom.g < 0.5) ? -0.35 : 0.35));
		world_push_xz += out_dir * (0.31 * env * ac.w);
		drop_y += 0.12 * env * abs(ac.w);
		part_env_max = max(part_env_max, env * max(ac.w, 0.0));
	}

	world_push_xz = clamp(world_push_xz, vec2(-0.44), vec2(0.44));
	float bend = v_blade_h * v_blade_h;
	vec3 world_offset = vec3(world_push_xz.x, -clamp(drop_y, 0.0, 0.17), world_push_xz.y) * bend;
	vec3 m0 = MODEL_MATRIX[0].xyz;
	vec3 m1 = MODEL_MATRIX[1].xyz;
	vec3 m2 = MODEL_MATRIX[2].xyz;
	VERTEX.x += dot(world_offset, m0) / max(dot(m0, m0), 0.0001);
	VERTEX.y += dot(world_offset, m1) / max(dot(m1, m1), 0.0001);
	VERTEX.z += dot(world_offset, m2) / max(dot(m2, m2), 0.0001);

	v_part_glint = part_env_max * v_blade_h;
	vec3 c_up = cross(m2, m0);
	NORMAL = normalize((dot(c_up, m1) >= 0.0) ? c_up : -c_up);
}

void fragment() {
	float sunny = clamp(1.0 - time_shade_bias * 0.85, 0.0, 1.0);
	vec3 colRoot = mix(grass_shade, grass_base, 0.36);
	vec3 colMid  = mix(grass_base, grass_mid, 0.65);
	vec3 colTip  = mix(grass_mid, grass_lit, 0.48 + 0.25 * sunny);
	vec3 col = mix(colRoot, colMid, smoothstep(0.0, 0.48, v_blade_h));
	col = mix(col, colTip, smoothstep(0.38, 1.0, v_blade_h) * 0.82);
	col += grass_lit * (0.14 * v_part_glint);

	// INSTANCE_CUSTOM = Color(h1, h2, flw_kind, 1.0) where flw_kind in {0.0, 1.0, 2.0, 3.0}
	if (v_custom.b > 0.5 && v_blade_h > 0.76) {
		vec3 fc = (v_custom.b < 1.5) ? flower_a : ((v_custom.b < 2.5) ? flower_b : flower_c);
		float nightCalm = clamp((time_shade_bias - 0.42) * 1.4, 0.0, 1.0);
		col = mix(mix(fc, grass_base, 0.16), grass_base * 0.85, nightCalm);
	}

	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float sh = clamp(ATTENUATION, 0.0, 1.0);
		vec3 lit_mul = mix(vec3(0.56, 0.65, 0.83), vec3(0.99, 0.98, 0.95), sh);
		lit_mul *= max(1.0 - time_shade_bias * 0.22, 0.46);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		DIFFUSE_LIGHT += lit_mul * mv_srgb_to_lin(night_tint);
#else
		DIFFUSE_LIGHT += lit_mul * night_tint;
#endif
	} else {
		float a = clamp(ATTENUATION, 0.0, 1.0);
		vec3 e = LIGHT_COLOR * (a * a * (3.0 - 2.0 * a)) * 0.65;
		DIFFUSE_LIGHT += e / (vec3(1.0) + e * 0.85);
	}
}
