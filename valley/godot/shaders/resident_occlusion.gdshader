shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled;

// Outdoor depth cue synchronized 1:1 with resident_sprite3d.gdshader's integer pixel grid
// and upright 3D plane, keeping waist-high railings in front of feet/legs solid.
uniform sampler2D sprite_tex : filter_nearest, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform vec3 ivory : source_color = vec3(1.0, 0.92, 0.68);
uniform vec3 ink : source_color = vec3(0.24, 0.16, 0.20);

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
	if (texture(sprite_tex, UV).a < 0.5) { discard; }
	float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
	vec4 front = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 front_vs = front.xyz / front.w;
	vec3 world_up_vs = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	float tan_pitch = max(0.0, world_up_vs.z) / max(world_up_vs.y, 0.25);
	float upright_vz = VERTEX.z + v_upright_y * tan_pitch;
	float gap = front_vs.z - upright_vz;
	if (gap < 1.20) { discard; }
	vec3 front_ws = (INV_VIEW_MATRIX * vec4(front_vs, 1.0)).xyz;
	if (front_ws.y - MODEL_MATRIX[3].y < 1.25) { discard; }
	vec2 texel = 1.0 / vec2(textureSize(sprite_tex, 0));
	float neighbor = min(min(texture(sprite_tex, UV + vec2(texel.x,0.0)).a,
		texture(sprite_tex, UV - vec2(texel.x,0.0)).a),
		min(texture(sprite_tex, UV + vec2(0.0,texel.y)).a,
		texture(sprite_tex, UV - vec2(0.0,texel.y)).a));
	float edge = 1.0 - step(0.5, neighbor);
	float stipple = mod(floor(FRAGCOORD.x) + floor(FRAGCOORD.y), 2.0);
	ALBEDO = mix(ink, ivory, edge);
	ALPHA = mix(0.12 + stipple * 0.17, 0.84, edge) * smoothstep(1.20, 1.65, gap);
}
