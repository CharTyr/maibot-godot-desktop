shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_disabled;

// Mai Valley v3 (r32-p2) · 46px 2D 居民立绘 1:1 完美像素栅格锁死 + 3D 光影 + 竖直深度校正着色器
// 核心保证:
//   1. 顶点级 SubViewport 整数像素边界吸附: 无论角色处在任意浮点世界坐标、奇偶贴图宽度 (如 35px / 36px) 或不同场景视野高度，
//      立绘四角严格对齐 SubViewport 整数像素格点，纹素中心 100% 落在 (i + 0.5) 采样中心，彻底杜绝奇偶列抖动、吃行与双倍像素行。
//   2. 正交竖直深度重建: 片元深度沿正交视线校正回脚底锚点正上方竖直平面 (上限 2.05m 兼顾屋檐遮挡)，消除桥面后排围杆穿脸。
//   3. 晴昼冷紫蓝柔影与夜间 Reinhard 柔肩防过曝双面暖光。

uniform sampler2D sprite_tex : source_color, filter_nearest, repeat_disable;
uniform vec3 night_ambient_floor : source_color = vec3(0.96, 0.96, 0.98);

varying float v_upright_y;

void vertex() {
	v_upright_y = clamp(VERTEX.y, 0.0, 2.05);

	vec3 quad_up_vs = (MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 quad_n_vs = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	if (quad_n_vs.z > 0.999 && abs(quad_up_vs.x) < 0.001 && PROJECTION_MATRIX[3][3] > 0.5) {
		vec2 tex_px = vec2(textureSize(sprite_tex, 0));
		if (tex_px.x > 1.0 && tex_px.y > 1.0) {
			vec2 local_bc = VERTEX.xy - vec2((UV.x - 0.5) * (tex_px.x / 16.0), (1.0 - UV.y) * (tex_px.y / 16.0));
			vec4 clip_bc = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc, VERTEX.z, 1.0));
			vec4 clip_dx = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc + vec2(1.0, 0.0), VERTEX.z, 1.0));
			vec4 clip_dy = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc + vec2(0.0, 1.0), VERTEX.z, 1.0));
			vec2 bc_px = (clip_bc.xy / clip_bc.w * 0.5 + 0.5) * VIEWPORT_SIZE;
			float px_per_m_x = ((clip_dx.x / clip_dx.w - clip_bc.x / clip_bc.w) * 0.5) * VIEWPORT_SIZE.x;
			float px_per_m_y = ((clip_dy.y / clip_dy.w - clip_bc.y / clip_bc.w) * 0.5) * VIEWPORT_SIZE.y;
			float k = max(1.0, round(abs(px_per_m_y) / 16.0));
			vec2 quad_px_sz = tex_px * k;
			float sx = sign(px_per_m_x);
			float sy = sign(px_per_m_y);
			float left_px = round(bc_px.x - sx * quad_px_sz.x * 0.5);
			float bot_px = round(bc_px.y);
			float target_px_x = left_px + sx * UV.x * quad_px_sz.x;
			float target_px_y = bot_px + sy * (1.0 - UV.y) * quad_px_sz.y;
			VERTEX.x = local_bc.x + (target_px_x - bc_px.x) / px_per_m_x;
			VERTEX.y = local_bc.y + (target_px_y - bc_px.y) / px_per_m_y;
		}
	}
}

void fragment() {
	vec4 tex = texture(sprite_tex, UV);
	if (tex.a < 0.5) {
		discard;
	}
	ALBEDO = tex.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;

	vec3 quad_n_vs = normalize((VIEW_MATRIX * MODEL_MATRIX)[2].xyz);
	float view_z = VERTEX.z;
	if (quad_n_vs.z > 0.98) {
		vec3 world_up_vs = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
		float tan_pitch = max(0.0, world_up_vs.z) / max(world_up_vs.y, 0.25);
		view_z += v_upright_y * tan_pitch;
	}
	vec4 clip_p = PROJECTION_MATRIX * vec4(VERTEX.xy, view_z, 1.0);
	DEPTH = clip_p.z / clip_p.w;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float sh = clamp(ATTENUATION, 0.0, 1.0);
		vec3 sh_tint = mix(vec3(0.74, 0.78, 0.90), vec3(1.0, 1.0, 1.0), sh);
		DIFFUSE_LIGHT += night_ambient_floor * sh_tint;
	} else {
		float wrap = abs(dot(NORMAL, LIGHT)) * 0.45 + 0.55;
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float smooth_a = (a * a * (3.0 - 2.0 * a)) * wrap;
		vec3 raw_e = LIGHT_COLOR * smooth_a * 0.42;
		DIFFUSE_LIGHT += raw_e / (vec3(1.0) + raw_e * 1.65);
	}
}
