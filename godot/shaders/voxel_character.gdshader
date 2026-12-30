shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_back, fog_disabled;
#include "res://shaders/nature.gdshaderinc"

// Mai Valley Voxel Character Shader · Nearest-Neighbor Layered Texture + Warm Non-Black Toon Shading
// Supports mountain shadows, day/night ambient floor, swimming waterline & underwater submerge tint.

uniform sampler2D paint : source_color, filter_nearest, repeat_disable;
uniform bool solid = false;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
uniform vec3 shadow_warm_tint : source_color = vec3(0.76, 0.78, 0.89);
uniform vec3 night_ambient_floor : source_color = vec3(0.95, 0.95, 0.98);
uniform float swim_waterline_uv : hint_range(0.0, 1.0) = 1.0;
uniform float swim_waterline_world_y = -999.0;
uniform float swim_submerge_mix : hint_range(0.0, 1.0) = 0.0;
uniform bool snap_to_pixel_grid = true;
uniform vec3 rig_world_origin = vec3(0.0);

varying vec3 v_world_pos;

void vertex() {
	// Rigidly snap the entire 3D character rig to exact orthographic SubViewport integer pixels
	// so every 1:1 face/body/clothing texel center lands dead-center on a game pixel with zero crawl or mixels.
	// Shadow maps use the light projection. Snapping there moves the caster as the camera pans.
	if (!IN_SHADOW_PASS && snap_to_pixel_grid && PROJECTION_MATRIX[3][3] > 0.5 && VIEWPORT_SIZE.x > 1.0 && VIEWPORT_SIZE.y > 1.0 && VIEWPORT_SIZE.x < 1024.0) {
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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 sample_c = solid ? vec4(mv_srgb_lit(COLOR.rgb), COLOR.a) : texture(paint, UV);
	if (sample_c.a < alpha_scissor) {
		discard;
	}
	vec3 dark_floor = mv_srgb_lit(vec3(0.09, 0.07, 0.07));
	vec3 rgb = max(sample_c.rgb, dark_floor);
	if (swim_submerge_mix > 0.01) {
		rgb = mix(rgb, rgb * vec3(0.64, 0.86, 0.97) + mv_srgb_lit(vec3(0.04, 0.11, 0.17)), swim_submerge_mix);
	} else if (swim_waterline_uv < 0.99 && swim_waterline_world_y > -500.0) {
		float dy = v_world_pos.y - swim_waterline_world_y;
		float wave = sin(TIME * 4.5 + v_world_pos.x * 5.0 + v_world_pos.z * 5.0) * 0.04;
		if (abs(dy + wave) < 0.055) {
			rgb = mix(rgb, mv_srgb_lit(vec3(0.922, 0.976, 0.969)), 0.78);
		} else if (dy + wave < 0.0) {
			rgb = mix(rgb, mv_srgb_lit(vec3(0.24, 0.58, 0.76)), 0.68);
		}
	}
	vec3 out_rgb = max(rgb, dark_floor);
	ALBEDO = out_rgb;
	ROUGHNESS = 0.5;
	SPECULAR = 0.0;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndotl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
		// Crisp stepped cel bands for clean pixel-art palette cohesion (zero murky gradient bands)
		float stepped = step(0.42, ndotl) * 0.68 + step(0.74, ndotl) * 0.32;
		float mtn_sh = valley_mountain_shadow(v_world_pos);
		float sh = min(clamp(ATTENUATION, 0.0, 1.0), 1.0 - mtn_sh * 0.88) * stepped;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 tint = mix(mv_srgb_to_lin(shadow_warm_tint), vec3(1.0, 0.99, 0.97), sh);
		DIFFUSE_LIGHT += mv_srgb_to_lin(night_ambient_floor) * tint;
#else
		vec3 tint = mix(shadow_warm_tint, vec3(1.0, 0.99, 0.97), sh);
		DIFFUSE_LIGHT += night_ambient_floor * tint;
#endif
	} else {
		float wrap = abs(dot(NORMAL, LIGHT)) * 0.45 + 0.55;
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float smooth_a = (a * a * (3.0 - 2.0 * a)) * wrap;
		vec3 raw_e = LIGHT_COLOR * smooth_a * 0.42;
		vec3 rolled_e = raw_e / (vec3(1.0) + raw_e * 1.65);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 base_lin = ALBEDO * mv_srgb_to_lin(night_ambient_floor) * 0.86;
		DIFFUSE_LIGHT += mv_compat_point_radiance(base_lin, ALBEDO * rolled_e) / max(ALBEDO, vec3(0.02));
#else
		DIFFUSE_LIGHT += rolled_e;
#endif
	}
}
