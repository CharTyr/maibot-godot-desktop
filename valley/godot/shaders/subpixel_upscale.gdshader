shader_type canvas_item;

// Mai Valley v3 (r31) · 亚像素纹素补偿放大 + Eastward 级零模糊 HD-2D 氛围后期管线
// 核心铁律:
//   1. 100% 锐利最近邻像素采样 (零模糊，从屏幕顶端到底端每一颗 442x278 像素棱角分明!)
//   2. 室外斜向丁达尔大气光束同时锚定水平/垂直相机平移与正交缩放；室内停用 2D 全屏斜条纹，完全交由 3D 窗户体积光锥与 4 格窗影投射!
//   3. 暖窗/壁炉/街灯纯加法胶片柔光晕染 (Warm Film Halation)。萤火虫由 valley_fauna 在 3D 场景中绘制
//   4. 远景薄雾由 Forward+ outline_post.gdshader 按真实 3D 深度与高程精确渲染；此处保留天际暖调衔接与丝绒暗部托底 (严守 pure_black_px == 0!)

uniform vec2 subpixel_offset_uv = vec2(0.0, 0.0);
uniform vec2 trim_margin_uv = vec2(0.00226244, 0.00359712);
uniform vec2 active_span_uv = vec2(0.99547511, 0.99280576);

uniform vec2 vp_res = vec2(442.0, 278.0);
uniform vec2 cam_pan_px = vec2(0.0, 0.0);
uniform float cam_zoom_scale = 1.0;
uniform float dusk_mix : hint_range(0.0, 1.0) = 0.0;
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform float rain_mix : hint_range(0.0, 1.0) = 0.0;
uniform float indoor_mix : hint_range(0.0, 1.0) = 0.0;
uniform float sunbeam_strength : hint_range(0.0, 1.0) = 0.36;
uniform bool hd2d_enabled = true;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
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

vec3 evalDiagonalSunbeams(vec2 normUV, float strength) {
	if (strength <= 0.005 || night_mix > 0.92) {
		return vec3(0.0);
	}
	float inv_zoom = 1.0 / max(0.25, cam_zoom_scale);
	vec2 safe_vp = max(vp_res, vec2(1.0));
	vec2 world_uv = (normUV - vec2(0.5) + cam_pan_px / safe_vp) * inv_zoom + vec2(0.5);
	vec2 beam_perp = vec2(0.82, -0.58);
	float diag = dot(world_uv, beam_perp);
	float drift = 0.042 * sin(TIME * 0.28);
	float shaft1 = smoothstep(0.34, 0.88, 0.5 + 0.5 * sin((diag + drift) * 18.0));
	float shaft2 = smoothstep(0.44, 0.94, 0.5 + 0.5 * sin((diag - drift * 0.7) * 30.0 + 1.7));
	float beamNoise = 0.66 + 0.34 * vnoise(vec2(diag * 7.2 + TIME * 0.08, world_uv.y * 2.4));
	float topLeftOrigin = smoothstep(1.06, 0.04, normUV.y * 0.84 + normUV.x * 0.32);
	float shafts = (shaft1 * 0.68 + shaft2 * 0.32) * beamNoise * topLeftOrigin;

	vec3 dayRay  = vec3(1.00, 0.94, 0.74);
	vec3 duskRay = vec3(1.00, 0.75, 0.44);
	vec3 rayCol = mix(dayRay, duskRay, dusk_mix);
	float att = strength * (1.0 - night_mix) * (1.0 - rain_mix * 0.85);
	return rayCol * shafts * att * mix(0.17, 0.25, dusk_mix);
}

vec3 sampleWarmHalation(sampler2D tex, vec2 center_uv) {
	float darkFactor = max(night_mix, max(dusk_mix * 0.65, rain_mix * 0.45));
	float thresh = mix(0.88, 0.68, max(darkFactor, indoor_mix * 0.45));
	vec2 texel = 1.0 / max(vp_res, vec2(1.0));
	vec3 acc = vec3(0.0);
	float wSum = 0.0;

	for (int i = 0; i < 8; i++) {
		float ang = float(i) * 0.78539816 + 0.3927;
		vec2 dir = vec2(cos(ang), sin(ang));
		for (int r = 1; r <= 2; r++) {
			float rad = (r == 1) ? 2.4 : 5.4;
			vec2 suv = clamp(center_uv + dir * texel * rad, vec2(0.0), vec2(1.0));
			vec3 c = texture(tex, suv).rgb;
			float maxC = max(c.r, max(c.g, c.b));
			float warmth = clamp((c.r - c.b) * 1.38 + (c.g - c.b) * 0.42, 0.0, 1.0);
			float e = max(0.0, maxC - thresh) / max(1.0 - thresh, 0.10);
			float w = (r == 1) ? 1.0 : 0.52;
			acc += mix(vec3(1.0, 0.82, 0.50), c, 0.48) * e * smoothstep(0.24, 0.54, warmth) * w;
			wSum += w;
		}
	}
	float gain = mix(0.20, 1.25, max(darkFactor, indoor_mix * 0.48));
	return (acc / max(wSum, 1.0)) * gain;
}

void fragment() {
	vec2 sample_uv = clamp(trim_margin_uv + UV * active_span_uv + subpixel_offset_uv, vec2(0.0), vec2(1.0));
	vec3 sharpCol = texture(TEXTURE, sample_uv).rgb;

	if (!hd2d_enabled) {
		COLOR = vec4(max(sharpCol, vec3(0.045, 0.035, 0.032)), 1.0);
	} else {
		vec3 col = sharpCol;
		vec2 normUV = clamp(UV, vec2(0.0), vec2(1.0));
		vec2 sp = floor(sample_uv * vp_res) + 0.5;

		float indoorRoomMask = (indoor_mix > 0.5)
			? smoothstep(0.014, 0.046, length(sharpCol - vec3(0.0902, 0.0706, 0.0627)))
			: 1.0;

		// 1. 暖窗/壁炉纯加法柔光晕染 (Halation)
		vec3 bloom = sampleWarmHalation(TEXTURE, sample_uv);
		vec3 softBloom = (bloom * 0.34) / (vec3(1.0) + bloom * 1.35);
		col += softBloom * (vec3(1.0) - col * 0.48) * (indoor_mix > 0.5 ? (0.30 + 0.70 * indoorRoomMask) : 1.0);

		// 2. 室外山谷斜向丁达尔光束 (室内已交由真实 3D 窗户体积光锥 window_light_shaft.gdshader，此处不再叠加全屏伪斜纹!)
		if (indoor_mix < 0.5) {
			col += evalDiagonalSunbeams(sp / max(vp_res, vec2(1.0)), sunbeam_strength);
		}

		// 4. 极克制的画面顶缘天光柔边 (主景深与低洼晨雾已由 Forward+ outline_post 3D 深度精确承载，避免误雾化近景高屋顶)
		if (indoor_mix < 0.5) {
			float horizonDepth = smoothstep(0.11, 0.0, normUV.y);
			vec3 airDay  = mix(vec3(1.00, 0.96, 0.85), vec3(0.86, 0.91, 0.96), rain_mix);
			vec3 airDusk = vec3(0.98, 0.80, 0.58);
			vec3 airNite = vec3(0.18, 0.27, 0.48);
			vec3 airCol = mix(mix(airDay, airDusk, dusk_mix), airNite, night_mix);
			col = mix(col, airCol, horizonDepth * mix(0.022, 0.048, max(dusk_mix, rain_mix * 0.5)));
		}

		// 5. Eastward 统一暖阳高光 / 冷青紫暗部分割调色与丝绒暗部托底
		float dayWeight = clamp((1.0 - dusk_mix) * (1.0 - night_mix) * (1.0 - indoor_mix), 0.0, 1.0);
		float luma = dot(col, vec3(0.299, 0.587, 0.114));

		float deepShadowMask = (1.0 - smoothstep(0.04, 0.28, luma)) * indoorRoomMask;
		vec3 shadowFloor = (indoor_mix > 0.5)
			? vec3(0.018, 0.014, 0.022)
			: mix(mix(vec3(0.016, 0.022, 0.042), vec3(0.028, 0.018, 0.042), dusk_mix), vec3(0.020, 0.030, 0.056), night_mix);
		col += shadowFloor * deepShadowMask;

		if (dayWeight > 0.01) {
			vec3 sCurve = col * col * (3.0 - 2.0 * col);
			vec3 sunny = mix(col, sCurve, 0.09 * dayWeight);
			vec3 splitTint = mix(vec3(0.945, 0.985, 1.055), vec3(1.048, 1.024, 0.955), smoothstep(0.20, 0.66, luma));
			col = sunny * mix(vec3(1.0), splitTint, dayWeight * (1.0 - rain_mix * 0.55));
		} else if (indoor_mix > 0.5) {
			vec3 indoorTint = mix(vec3(0.965, 0.955, 1.028), vec3(1.035, 1.010, 0.965), smoothstep(0.24, 0.72, luma));
			col = mix(col, col * indoorTint, indoorRoomMask);
		}

		// 6. 极轻柔绘本画框暗角
		float vigDist = length((normUV - vec2(0.5)) * vec2(1.02, 1.12));
		float vig = smoothstep(1.06, 0.28, vigDist);
		float vigFactor = mix(indoor_mix > 0.5 ? 0.90 : 0.92, 1.012, vig);
		col = mix(col, col * vigFactor, indoor_mix > 0.5 ? indoorRoomMask : 1.0);

		COLOR = vec4(clamp(max(col, vec3(0.045, 0.035, 0.032)), vec3(0.0), vec3(1.0)), 1.0);
	}
}
