shader_type spatial;
render_mode unshaded, cull_disabled;

// Phase 3 Offline 12x12 Hemi-Octahedral Impostor Atlas Capture Shader
// output_mode:
//   0 = Albedo (RGB sRGB-safe) + Alpha (A)
//   1 = View-space Normal (RGB encoded [0,1]) + Alpha (A)
//   2 = Packed Roughness (R), Transmittance/SSS (G), Canopy Depth AO (B) + Alpha (A)

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform float alpha_scissor_threshold = 0.36;
uniform bool is_foliage = false;
uniform float out_roughness = 0.86;
uniform float out_transmittance = 0.72;
uniform int output_mode = 0;

varying vec3 v_local_pos;
varying vec3 v_normal_vs;

void vertex() {
	v_local_pos = VERTEX;
	v_normal_vs = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	float a = albedo.a * tex.a;
	if (a < alpha_scissor_threshold) {
		discard;
	}
	if (output_mode == 1) {
		vec3 n = FRONT_FACING ? v_normal_vs : -v_normal_vs;
		ALBEDO = normalize(n) * 0.5 + 0.5;
		ALPHA = 1.0;
	} else if (output_mode == 2) {
		float ao = clamp(COLOR.r, 0.35, 1.0);
		float trans = is_foliage ? out_transmittance * clamp(ao * 1.15, 0.25, 1.0) : 0.0;
		ALBEDO = vec3(clamp(out_roughness, 0.55, 0.98), clamp(trans, 0.0, 1.0), ao);
		ALPHA = 1.0;
	} else {
		// Gentle edge-darkening removes white fringe if present in cutout texture
		vec3 rgb = tex.rgb * albedo.rgb;
		ALBEDO = clamp(rgb, vec3(0.02), vec3(0.84));
		ALPHA = 1.0;
	}
}
