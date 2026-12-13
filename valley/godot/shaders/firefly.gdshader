shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
void fragment(){
	float radius = length(UV - vec2(0.5))*2.0;
	float core = 1.0-smoothstep(0.14,0.28,radius);
	float halo = pow(max(0.0,1.0-radius),2.0);
	ALBEDO = mix(vec3(0.58,0.91,0.08),vec3(1.0,1.0,0.45),core);
	ALPHA = min(1.0,core + 0.43*halo);
}
