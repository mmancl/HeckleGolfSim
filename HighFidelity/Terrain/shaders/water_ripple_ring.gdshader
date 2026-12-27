shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

// Phase 5.3 — Expanding concentric water hazard ripple rings
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float ring_intensity : hint_range(0.0, 2.0) = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	// Three expanding concentric wave crests with progressive damping
	float p0 = progress * 0.92;
	float p1 = max(0.0, progress - 0.12) * 0.85;
	float p2 = max(0.0, progress - 0.24) * 0.78;

	float w0 = exp(-pow((r - p0) / 0.055, 2.0));
	float w1 = exp(-pow((r - p1) / 0.048, 2.0)) * 0.72 * step(0.12, progress);
	float w2 = exp(-pow((r - p2) / 0.042, 2.0)) * 0.48 * step(0.24, progress);

	float env = (1.0 - progress) * (1.0 - smoothstep(0.84, 1.0, r));
	float wave = clamp((w0 + w1 + w2) * env * ring_intensity, 0.0, 1.0);

	// Crisp white foam crest tinted lightly by sky reflection
	ALBEDO = mix(vec3(0.68, 0.82, 0.88), vec3(0.96, 0.98, 1.0), wave);
	ROUGHNESS = 0.12;
	SPECULAR = 0.85;
	ALPHA = wave * 0.72;
}
