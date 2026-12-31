shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_back;
#include "res://shaders/nature.gdshaderinc"

// 3D Voxel Character Occlusion Pixel-Art Silhouette (crisp zero-overdraw checkerboard behind trees/roofs).
uniform sampler2D paint : filter_nearest, repeat_disable;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform bool solid = false;
uniform vec3 shadow_tint : source_color = vec3(0.42, 0.39, 0.48);
uniform float shadow_alpha : hint_range(0.05, 1.0) = 1.0;
uniform float actor_floor_y = 0.0;
uniform mat4 actor_inv_xform = mat4(1.0);
uniform vec3 actor_aabb_min = vec3(-0.78, -0.22, -0.78);
uniform vec3 actor_aabb_max = vec3(0.78, 2.75, 0.78);
uniform bool snap_to_pixel_grid = true;
uniform vec3 rig_world_origin = vec3(0.0);

void vertex() {
	if (snap_to_pixel_grid && PROJECTION_MATRIX[3][3] > 0.5 && VIEWPORT_SIZE.x > 1.0 && VIEWPORT_SIZE.y > 1.0 && VIEWPORT_SIZE.x < 1024.0) {
		vec3 cam_horiz = INV_VIEW_MATRIX[2].xyz;
		cam_horiz.y = 0.0;
		float ch_len = length(cam_horiz);
		vec3 face_ref_ws = rig_world_origin + ((ch_len > 0.001) ? (cam_horiz / ch_len) * 0.50 : vec3(0.0, 0.0, 0.50));
		vec4 orig_clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(face_ref_ws, 1.0));
		vec2 orig_px = (orig_clip.xy / max(abs(orig_clip.w), 0.0001) * 0.5 + 0.5) * VIEWPORT_SIZE;
		vec2 snap_delta_px = round(orig_px) - orig_px;
		vec3 delta_vs = vec3(
			snap_delta_px.x * 2.0 * INV_PROJECTION_MATRIX[0][0] / VIEWPORT_SIZE.x,
			snap_delta_px.y * 2.0 * INV_PROJECTION_MATRIX[1][1] / VIEWPORT_SIZE.y,
			0.0
		);
		mat3 mv3 = mat3(MODELVIEW_MATRIX);
		vec3 inv_scale2 = vec3(
			1.0 / max(dot(mv3[0], mv3[0]), 1e-6),
			1.0 / max(dot(mv3[1], mv3[1]), 1e-6),
			1.0 / max(dot(mv3[2], mv3[2]), 1e-6)
		);
		VERTEX += (transpose(mv3) * delta_vs) * inv_scale2;
	}
}

void fragment() {
	vec4 sample_c = solid ? COLOR : texture(paint, UV);
	if (sample_c.a < 0.5) {
		discard;
	}
	float raw_d = textureLod(scene_depth, SCREEN_UV, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float depth = raw_d * 2.0 - 1.0;
#else
	float depth = raw_d;
#endif
	vec4 front = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 front_vs = front.xyz / max(abs(front.w), 0.0001);
	float gap = front_vs.z - VERTEX.z;
	if (gap < 0.36) {
		discard;
	}
	vec3 front_ws = (INV_VIEW_MATRIX * vec4(front_vs, 1.0)).xyz;
	if (front_ws.y - actor_floor_y < 0.52) {
		discard;
	}
	// Discard self-occlusion: any front surface inside this actor's own tight local bounding box is the character itself.
	vec3 front_local = (actor_inv_xform * vec4(front_ws, 1.0)).xyz;
	if (all(greaterThanEqual(front_local, actor_aabb_min)) && all(lessThanEqual(front_local, actor_aabb_max))) {
		discard;
	}
	// Crisp 50% pixel-grid checkerboard with ALPHA=1.0:
	// - Writes in the transparent pass (after scene_depth is captured)
	// - Idempotent replace prevents 5-10 overlapping clothing/body meshes from stacking into muddy charcoal blobs
	// - Identical sRGB brightness across Forward+ and gl_compatibility (WebGL2)
	ivec2 px = ivec2(floor(FRAGCOORD.xy));
	if (((px.x + px.y) & 1) != 0) {
		discard;
	}
	ALBEDO = mv_srgb_lit(vec3(0.42, 0.39, 0.48));
	ALPHA = 1.0;
}
