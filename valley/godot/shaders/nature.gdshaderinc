// x: storm cover, y: gust strength, z: outdoor daylight, w: continuous time
global uniform vec4 mv_climate;

float valley_gust(vec2 p) {
	float phase = mv_climate.w * 1.04 - dot(p, vec2(0.48,0.19));
	float wave = smoothstep(0.08, 0.98, sin(phase + 0.25 * sin(p.y * 0.93)));
	return wave * (0.80 + 0.20 * sin(phase * 0.5)) * (1.0 + mv_climate.y);
}

float valley_cloud(vec2 p) {
	vec2 q = p - vec2(0.81, 0.33) * mv_climate.w;
	float s = sin(q.x * 0.29 + sin(q.y*0.53)) + 0.68*cos(q.y*0.42 + q.x*0.18);
	s += 0.23 * sin(q.y*1.23 - q.x*0.55);
	float edge = smoothstep(0.49, 1.33, s);
	return mix(edge*0.55, 1.0, mv_climate.x) * mv_climate.z;
}
