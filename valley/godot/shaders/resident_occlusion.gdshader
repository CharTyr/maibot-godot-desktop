shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled;

// Outdoor depth cue synchronized 1:1 with resident_sprite3d.gdshader's continuous ortho zoom pixel grid
// and upright 3D plane, closing the counter/stall blind zone while rejecting self props and peer billboards
// WITHOUT triggering Forward+ PASS_MODE_DEPTH_NORMAL_ROUGHNESS.
uniform sampler2D sprite_tex : filter_nearest, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest;
uniform vec3 ivory : source_color = vec3(1.0, 0.92, 0.68);
uniform vec3 ink : source_color = vec3(0.24, 0.16, 0.20);
uniform float actor_floor_y = 0.0;
uniform bool use_actor_floor_y = false;

varying float v_upright_y;

void vertex() {
	vec3 quad_up_vs = (MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 quad_n_vs = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	if (quad_n_vs.z > 0.999 && abs(quad_up_vs.x) < 0.001 && PROJECTION_MATRIX[3][3] > 0.5) {
		ivec2 ts = textureSize(sprite_tex, 0);
		vec2 tex_px = vec2(ts);
		if (tex_px.x > 1.0 && tex_px.y > 1.0) {
			vec2 local_bc = VERTEX.xy - vec2((UV.x - 0.5) * (tex_px.x / 16.0), (1.0 - UV.y) * (tex_px.y / 16.0));
			vec4 clip_bc = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc, VERTEX.z, 1.0));
			vec4 clip_dx = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc + vec2(1.0, 0.0), VERTEX.z, 1.0));
			vec4 clip_dy = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(local_bc + vec2(0.0, 1.0), VERTEX.z, 1.0));
			vec2 bc_px = (clip_bc.xy / clip_bc.w * 0.5 + 0.5) * VIEWPORT_SIZE;
			float px_per_m_x = ((clip_dx.x / clip_dx.w - clip_bc.x / clip_bc.w) * 0.5) * VIEWPORT_SIZE.x;
			float px_per_m_y = ((clip_dy.y / clip_dy.w - clip_bc.y / clip_bc.w) * 0.5) * VIEWPORT_SIZE.y;
			float k = max(0.5, abs(px_per_m_y) / 16.0);
			float w_px = round(float(ts.x) * k);
			float half_w_px = 0.5 * w_px;
			float h_px = round(float(ts.y) * k);
			vec2 quad_px_sz = vec2(w_px, h_px);
			float sx = sign(px_per_m_x);
			float sy = sign(px_per_m_y);
			float left_px = round(bc_px.x - sx * half_w_px);
			float bot_px = round(bc_px.y);
			float target_px_x = left_px + sx * UV.x * quad_px_sz.x;
			float target_px_y = bot_px + sy * (1.0 - UV.y) * quad_px_sz.y;
			if (abs(px_per_m_x) > 0.0001 && abs(px_per_m_y) > 0.0001) {
				VERTEX.x = local_bc.x + (target_px_x - bc_px.x) / px_per_m_x;
				VERTEX.y = local_bc.y + (target_px_y - bc_px.y) / px_per_m_y;
			}
		}
	}

	v_upright_y = VERTEX.y;
}

float sample_depth_ndc(vec2 uv) {
	float d = textureLod(scene_depth, uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return d * 2.0 - 1.0;
#else
	return d;
#endif
}

float sample_view_z(vec2 uv, mat4 inv_proj) {
	float d = sample_depth_ndc(uv);
	if (abs(inv_proj[3][3] - 1.0) < 0.001) {
		return d * inv_proj[2][2] + inv_proj[3][2];
	}
	vec4 vp = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return vp.z / max(vp.w, 0.0001);
}

void fragment() {
	if (texture(sprite_tex, UV).a < 0.5) { discard; }
	float depth = sample_depth_ndc(SCREEN_UV);
	vec4 front = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 front_vs = front.xyz / max(front.w, 0.0001);
	vec3 world_up_vs = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	float tan_pitch = max(0.0, world_up_vs.z) / max(world_up_vs.y, 0.25);
	float upright_vz = VERTEX.z + clamp(v_upright_y, 0.0, 2.05) * tan_pitch;
	float gap = front_vs.z - upright_vz;
	if (gap < 0.32) { discard; }

	// Reject peer camera-aligned resident billboards (exact constant view-space Z across adjacent texels)
	vec2 vp_texel = 1.0 / VIEWPORT_SIZE;
	float vz_l = sample_view_z(SCREEN_UV - vec2(vp_texel.x, 0.0), INV_PROJECTION_MATRIX);
	float vz_r = sample_view_z(SCREEN_UV + vec2(vp_texel.x, 0.0), INV_PROJECTION_MATRIX);
	float vz_u = sample_view_z(SCREEN_UV - vec2(0.0, vp_texel.y), INV_PROJECTION_MATRIX);
	float vz_d = sample_view_z(SCREEN_UV + vec2(0.0, vp_texel.y), INV_PROJECTION_MATRIX);
	if (min(abs(vz_r - front_vs.z), abs(vz_l - front_vs.z)) < 0.0009
		&& min(abs(vz_u - front_vs.z), abs(vz_d - front_vs.z)) < 0.0009) {
		discard;
	}

	float base_y = use_actor_floor_y ? actor_floor_y : MODEL_MATRIX[3].y;
	vec3 front_ws = (INV_VIEW_MATRIX * vec4(front_vs, 1.0)).xyz;
	if (front_ws.y - base_y < 0.52) { discard; }
	vec2 texel = 1.0 / vec2(textureSize(sprite_tex, 0));
	float neighbor = min(min(texture(sprite_tex, UV + vec2(texel.x, 0.0)).a,
		texture(sprite_tex, UV - vec2(texel.x, 0.0)).a),
		min(texture(sprite_tex, UV + vec2(0.0, texel.y)).a,
		texture(sprite_tex, UV - vec2(0.0, texel.y)).a));
	float edge = 1.0 - step(0.5, neighbor);
	float stipple = mod(floor(FRAGCOORD.x) + floor(FRAGCOORD.y), 2.0);
	ALBEDO = mix(ink, ivory, edge);
	ALPHA = mix(0.12 + stipple * 0.17, 0.84, edge) * smoothstep(0.32, 0.78, gap);
}
