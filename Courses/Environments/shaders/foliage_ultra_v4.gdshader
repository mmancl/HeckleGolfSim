shader_type spatial;
render_mode depth_prepass_alpha, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Hyperreal v4 Botanical Foliage Shader (Side-by-side with Classic v3)
//   - Consumes true 3D-baked species twig atlases (Albedo, Normal, Roughness,
//     Thickness/SSS, and baked AO) — zero flat 2.5m sticker cards!
//   - Vertex COLOR encoding baked offline in Blender 4.5 LTS:
//       * COLOR.r = ray-traced crown self-occlusion (AO)
//       * COLOR.g = branch-level hierarchical sway weight (0=trunk, 1=outer twig)
//       * COLOR.b = individual tip flutter mask
//       * COLOR.a = per-branch phase offset (0..1)
//   - Physically grounded thin-leaf transmission (no blown-out white leaves when
//     looking straight into the sun on holes like Coeur d'Alene Hole 2!).
//   - Leaves Classic v3 `foliage_ultra.gdshader` 100% untouched as fallback.
// ============================================================================

uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D texture_albedo    : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D texture_normal    : hint_normal,  filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D texture_roughness : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform sampler2D texture_thickness : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform sampler2D texture_ao        : hint_default_white, filter_linear_mipmap, repeat_disable;

uniform bool has_normal_tex = false;
uniform bool has_roughness_tex = false;
uniform bool has_thickness_tex = false;
uniform bool has_ao_tex = false;

uniform float normal_depth : hint_range(0.0, 2.5) = 1.05;
uniform float is_conifer : hint_range(0.0, 1.0) = 1.0;
uniform float base_roughness : hint_range(0.55, 0.98) = 0.80;
uniform float base_specular : hint_range(0.02, 0.20) = 0.08;
uniform float saturation_keep : hint_range(0.5, 1.1) = 0.82;

uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform vec3 backlight_color : source_color = vec3(0.28, 0.42, 0.14);
uniform float backlight_strength : hint_range(0.0, 1.2) = 0.26;
uniform float crown_ao_strength : hint_range(0.0, 1.0) = 0.46;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 0.72;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.032;
uniform float flutter_strength : hint_range(0.0, 0.08) = 0.014;

uniform float alpha_scissor_threshold : hint_range(0.15, 0.75) = 0.40;
uniform float alpha_antialiasing_edge : hint_range(0.0, 1.0) = 0.30;

// Phase 4: Synchronized cloud shadows & rain wetness
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;
uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_cam_pos;
varying float v_cam_dist;
varying float v_tree_seed;
varying vec4 v_vert_data;
varying vec3 v_inst_tint;

void vertex() {
	v_vert_data = COLOR;
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 inst_origin = MODEL_MATRIX[3].xyz;
	v_tree_seed = (INSTANCE_CUSTOM.a > 0.001 && INSTANCE_CUSTOM.a < 0.999)
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(inst_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);
	v_inst_tint = (INSTANCE_CUSTOM.a > 0.001) ? INSTANCE_CUSTOM.rgb : vec3(1.0);

	float approx_dist = distance(inst_origin, v_cam_pos);
	vec2 wdir = (length(wind_direction) > 0.01) ? normalize(wind_direction) : vec2(0.85, 0.52);

	// 4-tier hierarchical wind driven by Blender-baked vertex weights (COLOR.g/b/a)
	if (wind_strength > 0.0001 && approx_dist < 105.0) {
		float h_flex = clamp(VERTEX.y / 14.0, 0.0, 1.0);
		h_flex *= h_flex;
		float tree_phase = dot(inst_origin.xz, vec2(0.07, 0.05)) + v_tree_seed * 6.283185;
		float dist_fade = 1.0 - smoothstep(42.0, 105.0, approx_dist);

		// 1. Macro trunk sway (shared seamlessly with trunk_ultra_v4.gdshader!)
		float macro_gust = sin(TIME * wind_speed + tree_phase) * 0.72 + sin(TIME * (wind_speed * 1.48) + tree_phase * 1.3) * 0.28;
		float trunk_sway = macro_gust * wind_strength * h_flex * dist_fade;
		VERTEX.xz += wdir * trunk_sway;
		VERTEX.y -= abs(trunk_sway) * 0.05;

		// 2. Branch-level lagged sway (COLOR.g = flex, COLOR.a = branch phase)
		float b_flex = clamp(COLOR.g, 0.0, 1.0);
		float b_phase = tree_phase + COLOR.a * 6.283185;
		float limb_gust = sin(TIME * (wind_speed * 1.85) + b_phase) * 0.65 + cos(TIME * (wind_speed * 2.6) + b_phase * 0.7) * 0.35;
		VERTEX.xz += wdir * (limb_gust * wind_strength * 0.48 * b_flex * dist_fade);
		VERTEX.y += limb_gust * wind_strength * 0.16 * b_flex * dist_fade;

		// 3. Fine twig/leaf tip flutter up close (< 38m)
		if (flutter_strength > 0.0001 && approx_dist < 38.0) {
			float f_fade = 1.0 - smoothstep(14.0, 38.0, approx_dist);
			float tip_mask = clamp(COLOR.b, 0.0, 1.0);
			float flut = sin(TIME * (wind_speed * 5.2) + b_phase * 2.3 + dot(VERTEX, vec3(2.1, 3.3, 1.9)));
			VERTEX += NORMAL * (flut * flutter_strength * tip_mask * f_fade);
		}
	}

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_dist = distance(v_world_pos, v_cam_pos);
}

void fragment() {
	vec2 tex_size = vec2(max(textureSize(texture_albedo, 0), ivec2(1)));
	vec2 texel_uv = UV * tex_size;
	float mip = 0.5 * log2(max(max(dot(dFdx(texel_uv), dFdx(texel_uv)), dot(dFdy(texel_uv), dFdy(texel_uv))), 1.0));
	float max_mip = max(log2(min(tex_size.x, tex_size.y)) - 1.5, 0.0);
	float clamped_mip = clamp(mip + smoothstep(35.0, 180.0, v_cam_dist) * 0.65, 0.0, max_mip);

	vec4 tex = textureLod(texture_albedo, UV, clamped_mip);
	// Slight mip coverage compensation keeps distant crowns dense and fluffy instead of turning spiky
	float mip_boost = 1.0 + clamp(mip * smoothstep(20.0, 130.0, v_cam_dist), 0.0, 3.2) * 0.085;
	ALPHA = clamp(tex.a * albedo_tint.a * mip_boost, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = mix(alpha_scissor_threshold, alpha_scissor_threshold * 0.80, smoothstep(55.0, 210.0, v_cam_dist));
	ALPHA_ANTIALIASING_EDGE = alpha_antialiasing_edge;
	ALPHA_TEXTURE_COORDINATE = texel_uv;

	// Restore true outward/upward hemisphere normal on BOTH sides of double-sided twig cards
	vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 base_n = FRONT_FACING ? NORMAL : -NORMAL;
	NORMAL = normalize(mix(base_n, up_view, mix(0.24, 0.62, smoothstep(32.0, 130.0, v_cam_dist))));

	if (has_normal_tex) {
		float n_fade = 1.0 - smoothstep(28.0, 110.0, v_cam_dist);
		vec3 nt = texture(texture_normal, UV).rgb * 2.0 - 1.0;
		nt.xy *= mix(0.42, 1.0, n_fade);
		NORMAL_MAP = normalize(vec3(nt.xy, max(nt.z, 0.25))) * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = normal_depth;
	}

	// Natural chlorophyll calibration + subtle per-tree / per-branch diversity
	vec3 col = tex.rgb * albedo_tint.rgb * v_inst_tint;
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(luma), col, saturation_keep);

	vec3 var_tint = mix(
		vec3(0.86, 0.90, 0.80),
		mix(vec3(0.94, 0.96, 0.86), vec3(0.98, 0.92, 0.78), smoothstep(0.55, 0.96, v_tree_seed)),
		smoothstep(0.06, 0.55, v_tree_seed)
	);
	float branch_luma = mix(0.90, 1.08, v_vert_data.a);
	col *= var_tint * branch_luma;

	// Phase 4 synchronized cloud shadows & wetness
	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = v_world_pos.xz + c_to_sun.xz * ((ultra_cloud_altitude - v_world_pos.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	ALBEDO = clamp(col * mix(1.0, cloud_sh, 0.50) * mix(1.0, 0.82, wet_f), vec3(0.02), vec3(0.72));

	// Baked thickness/SSS map prevents woody twigs or thick pine clusters from glowing white toward sun!
	float thick = has_thickness_tex ? texture(texture_thickness, UV).r : (is_conifer > 0.5 ? 0.50 : 0.65);
	float crown_ao = clamp(v_vert_data.r, 0.0, 1.0);
	vec3 light_dir = normalize(-sun_direction);
	vec3 view_dir = normalize(v_cam_pos - v_world_pos);
	float sun_sss = pow(clamp(dot(-view_dir, light_dir), 0.0, 1.0), 3.0);
	BACKLIGHT = backlight_color * (backlight_strength * thick * mix(0.14, 0.68, sun_sss) * smoothstep(0.15, 0.85, crown_ao) * cloud_sh);

	// Baked roughness & strict anti-plastic floor
	float r_tex = has_roughness_tex ? texture(texture_roughness, UV).r : base_roughness;
	float r_floor = (is_conifer > 0.5) ? 0.72 : 0.64;
	ROUGHNESS = clamp(max(mix(base_roughness, r_tex, 0.65), r_floor) - wet_f * 0.10, 0.56, 0.96);
	SPECULAR = clamp(base_specular * mix(0.55, 1.0, cloud_sh) * mix(0.60, 1.0, crown_ao) + wet_f * 0.05, 0.03, 0.15);

	// Ray-traced Blender crown AO * baked twig-atlas AO (keeps readable depth, zero ink-black blotches!)
	float tex_ao = has_ao_tex ? texture(texture_ao, UV).r : 1.0;
	AO = clamp(mix(1.0 - crown_ao_strength, 1.0, crown_ao) * mix(0.76, 1.0, tex_ao), 0.44, 1.0);
	AO_LIGHT_AFFECT = 0.46;
}
