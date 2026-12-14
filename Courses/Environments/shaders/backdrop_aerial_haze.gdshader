shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

// Ultra-only aerial-perspective overlay for the painted 2D mountain backdrop panorama.
// Applied as `material_overlay` on top of the unshaded backdrop so distant hills lose
// saturation and contrast and blend toward the sky horizon color, like real atmosphere.

uniform sampler2D backdrop_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 haze_color : source_color = vec3(0.48, 0.60, 0.76);
uniform vec3 base_tint : source_color = vec3(1.0);
uniform float haze_amount : hint_range(0.0, 1.0) = 0.22;
uniform float desaturation : hint_range(0.0, 1.0) = 0.28;
uniform float day_factor : hint_range(0.0, 1.0) = 1.0;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	vec4 tex = texture(backdrop_tex, UV);
	if (tex.a < alpha_cutoff) {
		discard;
	}
	vec3 base = tex.rgb * base_tint;
	float luma = dot(base, vec3(0.2126, 0.7152, 0.0722));
	vec3 desat = mix(base, vec3(luma), desaturation);
	// Subtle valley-to-ridge atmospheric gradient: keeps forested foothills rich dark blue-green
	// while softening harsh black shadows and pushing the distant range behind the tree line.
	float valley = mix(0.75, 1.15, smoothstep(0.20, 0.95, UV.y));
	float h = clamp(haze_amount * valley, 0.0, 0.45);
	// Mix in perceptual (gamma) space so bright sky haze doesn't bleach dark forested slopes
	vec3 desat_srgb = pow(max(desat, vec3(0.0)), vec3(1.0 / 2.2));
	vec3 haze_srgb = pow(max(haze_color * base_tint, vec3(0.0)), vec3(1.0 / 2.2));
	vec3 blended = pow(mix(desat_srgb, haze_srgb, h), vec3(2.2));
	ALBEDO = blended;
	ALPHA = clamp(day_factor, 0.0, 1.0);
}
