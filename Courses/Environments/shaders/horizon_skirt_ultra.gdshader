shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Atmospheric Horizon Skirt Shader
//   - Breaks up flat distant horizon ground into natural undulating woodland/meadow
//   - Smoothly dissolves distant outer skirt edges into cool atmospheric mist so
//     there is never a razor-sharp green table line meeting the sky
// ============================================================================

uniform sampler2D tex_ground : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 meadow_col : source_color = vec3(0.16, 0.25, 0.11);
uniform vec3 woodland_col : source_color = vec3(0.10, 0.18, 0.09);
uniform vec3 horizon_haze_col : source_color = vec3(0.22, 0.31, 0.34);
uniform float haze_start : hint_range(50.0, 3000.0) = 1300.0;
uniform float haze_end : hint_range(300.0, 8000.0) = 4200.0;

varying vec3 v_world_pos;
varying float v_cam_dist;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
}

float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(dot(hash2(i + vec2(0.0, 0.0)), f - vec2(0.0, 0.0)),
	               dot(hash2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0)), u.x),
	           mix(dot(hash2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0)),
	               dot(hash2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
}

void fragment() {
	vec2 uv = v_world_pos.xz * 0.045;
	vec3 g_tex = texture(tex_ground, uv).rgb;
	float g_luma = dot(g_tex, vec3(0.2126, 0.7152, 0.0722));
	float g_avg = max(dot(textureLod(tex_ground, uv, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.04);
	float detail = clamp(g_luma / g_avg, 0.72, 1.28);

	float macro = gnoise(v_world_pos.xz * 0.011) * 0.6 + gnoise(v_world_pos.xz * 0.032 + vec2(4.3, 9.1)) * 0.4;
	float wood_patch = smoothstep(-0.25, 0.42, macro);
	vec3 col = mix(meadow_col, woodland_col, wood_patch) * detail;

	// Keep lit horizontal horizon skirt cohesive with forested foothills while Environment fog handles distance
	float haze = smoothstep(haze_start, haze_end, v_cam_dist);
	haze = pow(haze, 1.15) * 0.28;
	col = mix(col, horizon_haze_col, haze);

	ALBEDO = clamp(col, 0.0, 1.0);
	ROUGHNESS = 0.96;
	SPECULAR = 0.02;
}
