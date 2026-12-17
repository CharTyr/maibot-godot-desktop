// x: storm cover, y: gust strength, z: outdoor daylight, w: continuous time
global uniform vec4 mv_climate;

float mv_fast_sin(float x) {
	float u = fract(x * 0.15915494 + 0.25);
	float tri = abs(u * 4.0 - 2.0) - 1.0;
	return tri * (1.5 - 0.5 * tri * tri);
}

float mv_fast_cos(float x) {
	float u = fract(x * 0.15915494 + 0.5);
	float tri = abs(u * 4.0 - 2.0) - 1.0;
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
