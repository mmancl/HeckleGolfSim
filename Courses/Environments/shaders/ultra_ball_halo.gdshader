shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float pulse = 0.88 + 0.12 * sin(TIME * 2.6);
	float core = exp(-r * r * 9.5) * 0.65;
	float ring = exp(-pow(r - 0.42, 2.0) * 32.0) * 0.55;
	float a = clamp((core + ring) * (1.0 - smoothstep(0.65, 1.0, r)) * pulse, 0.0, 1.0);
	ALBEDO = vec3(1.0, 0.56, 0.12);
	ALPHA = a * 0.74;
}
