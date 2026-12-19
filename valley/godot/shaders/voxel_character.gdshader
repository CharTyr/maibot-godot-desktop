shader_type spatial;
render_mode diffuse_toon, specular_disabled, cull_back;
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

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 sample_c = solid ? COLOR : texture(paint, UV);
	if (sample_c.a < alpha_scissor) {
		discard;
	}
	vec3 rgb = max(sample_c.rgb, vec3(0.09, 0.07, 0.07));
	if (swim_submerge_mix > 0.01) {
		rgb = mix(rgb, rgb * vec3(0.64, 0.86, 0.97) + vec3(0.04, 0.11, 0.17), swim_submerge_mix);
	} else if (swim_waterline_uv < 0.99 && swim_waterline_world_y > -500.0) {
		float dy = v_world_pos.y - swim_waterline_world_y;
		float wave = sin(TIME * 4.5 + v_world_pos.x * 5.0 + v_world_pos.z * 5.0) * 0.04;
		if (abs(dy + wave) < 0.055) {
			rgb = mix(rgb, vec3(0.922, 0.976, 0.969), 0.78);
		} else if (dy + wave < 0.0) {
			rgb = mix(rgb, vec3(0.24, 0.58, 0.76), 0.68);
		}
	}
	ALBEDO = max(rgb, vec3(0.09, 0.07, 0.07));
	ROUGHNESS = 0.5;
	SPECULAR = 0.0;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndotl = dot(NORMAL, LIGHT) * 0.5 + 0.5;
		float stepped = smoothstep(0.38, 0.46, ndotl) * 0.65 + smoothstep(0.72, 0.80, ndotl) * 0.35;
		float mtn_sh = valley_mountain_shadow(v_world_pos);
		float sh = min(clamp(ATTENUATION, 0.0, 1.0), 1.0 - mtn_sh * 0.88) * stepped;
		vec3 tint = mix(shadow_warm_tint, vec3(1.0, 0.99, 0.97), sh);
		DIFFUSE_LIGHT += night_ambient_floor * tint;
	} else {
		float wrap = abs(dot(NORMAL, LIGHT)) * 0.45 + 0.55;
		float a = clamp(ATTENUATION, 0.0, 1.0);
		float smooth_a = (a * a * (3.0 - 2.0 * a)) * wrap;
		vec3 raw_e = LIGHT_COLOR * smooth_a * 0.42;
		DIFFUSE_LIGHT += raw_e / (vec3(1.0) + raw_e * 1.65);
	}
}
