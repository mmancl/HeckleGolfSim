shader_type spatial;
render_mode depth_prepass_alpha, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Cinema-Realistic Conifer & Broadleaf Foliage Shader (Phase 2 Physical)
//   - Hardware Early-Z ALPHA_SCISSOR_THRESHOLD + alpha-to-coverage antialiasing
//   - Packed noise LUTs (zero per-pixel analytic gnoise())
//   - All non-physical hacks stripped: NO baked sun_tint, NO 2D cloud_shade,
//     NO manual aerial_haze_color double-fogging (unified Environment depth fog)
//   - Strict physical linear ALBEDO + calibrated directional BACKLIGHT SSS
// ============================================================================

uniform vec4 albedo : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D texture_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_depth : hint_range(0.0, 3.0) = 0.75;
uniform bool use_normal_texture = false;
uniform sampler2D texture_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform bool use_roughness_texture = false;
uniform float roughness : hint_range(0.0, 1.0) = 0.84;
uniform float specular : hint_range(0.0, 1.0) = 0.06;

uniform sampler2D noise_macro_lut  : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail_lut : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform vec3 backlight_color : source_color = vec3(0.48, 0.70, 0.17);
uniform float backlight_strength : hint_range(0.0, 2.0) = 0.86;

uniform float canopy_depth_ao : hint_range(0.0, 1.0) = 0.62;
uniform float sun_top_boost : hint_range(0.0, 1.0) = 0.22;
uniform float spherical_normal_blend : hint_range(0.0, 1.0) = 0.65;
uniform float is_conifer : hint_range(0.0, 1.0) = 0.0;
uniform bool use_vertex_canopy_ao = false;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 0.75;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.036;
uniform float leaf_flutter_speed : hint_range(0.0, 15.0) = 3.8;
uniform float leaf_flutter_strength : hint_range(0.0, 0.08) = 0.020;

uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.40;
// Alpha-to-coverage edge softness (smooths jagged leaf/needle cut-outs)
uniform float alpha_antialiasing_edge : hint_range(0.0, 1.0) = 0.32;

// Phase 4: Synchronized world-space cloud shadows & rain wetness
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_local_vertex;
varying vec4 v_instance_custom;
varying float v_tree_seed;
varying float v_cam_dist;
varying float v_canopy_ao;
varying vec3 v_cam_pos;

void vertex() {
	v_local_vertex = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_instance_custom = INSTANCE_CUSTOM;
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_cam_dist = distance(v_world_pos, v_cam_pos);
	v_canopy_ao = COLOR.r;

	vec3 instance_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_tree_seed = (INSTANCE_CUSTOM.a > 0.001 && INSTANCE_CUSTOM.a < 0.999)
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(instance_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);

	if (!use_vertex_canopy_ao && VERTEX.y > 0.8 && spherical_normal_blend > 0.001) {
		vec3 canopy_center = vec3(0.0, clamp(VERTEX.y, 2.5, 11.0) - 0.6, 0.0);
		vec3 radial_dir = normalize(VERTEX - canopy_center + vec3(0.0, 0.15, 0.0));
		NORMAL = normalize(mix(NORMAL, radial_dir, spherical_normal_blend));
	}
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);

	vec2 wind_dir = length(wind_direction) > 0.01 ? normalize(wind_direction) : normalize(vec2(0.85, 0.52));
	float height_norm = clamp(VERTEX.y / 6.5, 0.0, 1.0);
	float flex = height_norm * height_norm;
	float phase = dot(instance_origin.xz, vec2(0.08, 0.06)) + v_tree_seed * 6.28318;
	float gust = sin(TIME * wind_speed + phase) * 0.72 + sin(TIME * (wind_speed * 1.55) + phase * 1.3) * 0.28;

	// Trees 80+ yd away stay rock-still; leaf flutter only animates up close (<45 yd)
	float sway_dist = 1.0 - smoothstep(32.0, 72.0, v_cam_dist);
	if (wind_strength > 0.0001 && sway_dist > 0.001) {
		float sway = gust * wind_strength * flex * sway_dist;
		VERTEX.xz += wind_dir * sway;
		VERTEX.y -= abs(sway) * 0.06;
	}

	if (leaf_flutter_strength > 0.0001 && v_cam_dist < 42.0) {
		float tip_mask = clamp(1.0 - UV.y, 0.0, 1.0);
		float outer_mask = use_vertex_canopy_ao ? smoothstep(0.28, 0.92, v_canopy_ao) : height_norm;
		float flutter_dist = 1.0 - smoothstep(18.0, 42.0, v_cam_dist);
		float branch_bob = sin(TIME * (wind_speed * 2.1) + dot(VERTEX, vec3(0.95, 0.70, 0.85)) + phase) * (wind_strength * 0.32) * outer_mask;
		float flutter_phase = TIME * leaf_flutter_speed + dot(VERTEX, vec3(3.8, 5.1, 3.2)) + v_tree_seed * 11.3;
		float flutter = (sin(flutter_phase) * 0.65 + cos(flutter_phase * 1.73 + 1.1) * 0.35) * leaf_flutter_strength * tip_mask * outer_mask * flutter_dist;
		VERTEX += NORMAL * flutter + vec3(wind_dir.x, 0.25, wind_dir.y) * (branch_bob * tip_mask * flutter_dist);
	}
}

void fragment() {
	vec2 tex_size = vec2(max(textureSize(texture_albedo, 0), ivec2(1)));
	vec2 texel_uv = UV * tex_size;
	float mip = 0.5 * log2(max(max(dot(dFdx(texel_uv), dFdx(texel_uv)), dot(dFdy(texel_uv), dFdy(texel_uv))), 1.0));
	float dist_mip_bias = smoothstep(30.0, 160.0, v_cam_dist) * 0.85;
	float max_mip = max(log2(min(tex_size.x, tex_size.y)) - 1.5, 0.0);
	float clamped_mip = clamp(mip + dist_mip_bias, 0.0, max_mip);
	vec4 tex = textureLod(texture_albedo, UV, clamped_mip);
	float alpha_mip_boost = 1.0 + clamp(mip * smoothstep(22.0, 120.0, v_cam_dist), 0.0, 3.0) * 0.06;
	ALPHA = clamp(tex.a * albedo.a * alpha_mip_boost, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = mix(alpha_scissor_threshold, alpha_scissor_threshold * 0.88, smoothstep(65.0, 220.0, v_cam_dist));
	ALPHA_ANTIALIASING_EDGE = mix(alpha_antialiasing_edge, min(alpha_antialiasing_edge + 0.04, 0.34), smoothstep(40.0, 180.0, v_cam_dist));
	ALPHA_TEXTURE_COORDINATE = texel_uv;

	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	// Guard against pale matte cutout edge fringes without altering physical pigment
	vec3 raw_rgb = tex.rgb;
	float raw_min = min(raw_rgb.r, min(raw_rgb.g, raw_rgb.b));
	float raw_max = max(raw_rgb.r, max(raw_rgb.g, raw_rgb.b));
	float raw_sat = raw_max - raw_min;
	float fringe_mask = smoothstep(0.95, 0.40, tex.a) * smoothstep(0.42, 0.72, raw_min) * smoothstep(0.24, 0.06, raw_sat);
	raw_rgb = mix(raw_rgb, raw_rgb * vec3(0.52, 0.68, 0.40), fringe_mask * 0.85);
	vec3 base_col = raw_rgb * albedo.rgb;

	// Natural botanical chlorophyll saturation (eliminates neon cyan spruce & chalky white birch!)
	float raw_luma = dot(base_col, vec3(0.2126, 0.7152, 0.0722));
	base_col = mix(vec3(raw_luma), base_col, mix(0.76, 0.78, is_conifer));

	vec3 species_grade = mix(
		vec3(0.95, 0.96, 0.84),
		vec3(0.95, 0.96, 0.86),
		is_conifer
	);
	base_col *= species_grade;

	// Physical crown self-occlusion factor (routed into AO; subtle pigment deepening inside deep canopy core)
	float ao_t = 1.0;
	if (use_vertex_canopy_ao) {
		ao_t = clamp(v_canopy_ao, 0.0, 1.0);
	} else {
		float crown_y_center = clamp(v_local_vertex.y, 2.5, 11.0) - 0.6;
		float dist_from_center = length(v_local_vertex - vec3(0.0, crown_y_center, 0.0));
		float outer_exposure = clamp(dist_from_center / 2.4, 0.0, 1.0);
		ao_t = outer_exposure * outer_exposure * (3.0 - 2.0 * outer_exposure);
	}
	float ao_curve = smoothstep(0.06, 0.96, ao_t);

	// Branch-cluster variation from packed noise LUTs (zero gnoise!)
	vec2 b_uv = v_local_vertex.xz * 0.09 + vec2(v_local_vertex.y * 0.07, v_tree_seed * 0.73);
	vec4 m_lut = texture(noise_macro_lut, b_uv);
	vec4 d_lut = texture(noise_detail_lut, b_uv * 2.4);
	float bough_pocket = smoothstep(0.18, 0.84, m_lut.r * 0.60 + d_lut.r * 0.40);
	float cluster_ao = mix(0.76, 1.04, bough_pocket);

	vec3 instance_tint = v_instance_custom.a > 0.001 ? v_instance_custom.rgb : vec3(1.0);
	float conifer_mask = clamp(is_conifer, 0.0, 1.0);
	vec3 conifer_seed_tint = mix(
		vec3(0.84, 0.88, 0.78),
		mix(vec3(0.88, 0.92, 0.80), vec3(0.92, 0.90, 0.76), smoothstep(0.50, 0.94, v_tree_seed)),
		smoothstep(0.05, 0.52, v_tree_seed)
	);
	float bl_t = clamp(v_tree_seed / 0.92, 0.0, 1.0);
	vec3 broadleaf_base_tint = mix(
		vec3(0.80, 0.84, 0.72),
		mix(
			vec3(0.85, 0.89, 0.73),
			mix(vec3(0.90, 0.90, 0.72), vec3(0.92, 0.88, 0.68), smoothstep(0.72, 0.98, bl_t)),
			smoothstep(0.36, 0.74, bl_t)
		),
		smoothstep(0.04, 0.38, bl_t)
	);
	// Subtle warm late-summer variation instead of jarring orange autumn blotches in summer
	float accent_mask = step(0.92, v_tree_seed);
	float accent_sub = fract(v_tree_seed * 37.3);
	vec3 accent_tint = mix(vec3(0.88, 0.86, 0.66), vec3(0.92, 0.82, 0.60), smoothstep(0.35, 0.68, accent_sub));
	vec3 tree_species_var = mix(mix(broadleaf_base_tint, accent_tint, accent_mask), conifer_seed_tint, conifer_mask);

	// Natural chlorophyll pigment variation across branches & young shoot tips (no fake sun lighting!)
	float cluster_n = (m_lut.g - 0.5) * 2.0;
	float young_tip = smoothstep(0.28, 0.86, m_lut.g * 0.6 + d_lut.g * 0.4) * ao_curve * bough_pocket;
	vec3 organic_var = tree_species_var * vec3(
		1.0 + cluster_n * 0.08 + young_tip * 0.05,
		1.0 + cluster_n * 0.06 + young_tip * 0.05,
		1.0 - cluster_n * 0.07 - young_tip * 0.06
	);

	// Strict physical pigment reflectance only — lighting, sky IBL, shadows, clouds & fog come from engine!
	vec3 final_albedo = base_col * instance_tint * organic_var;
	ALBEDO = clamp(final_albedo, vec3(0.02), vec3(0.78));

	// Restrained directional translucency (keeps sunlit leaves lush green instead of glowing white into the sun!)
	vec3 light_dir = normalize(-sun_direction);
	float leaf_mask = smoothstep(0.01, 0.09, raw_rgb.g - raw_rgb.r * 0.72);
	float outer_leaf = smoothstep(0.22, 0.90, ao_curve) * mix(0.55, 1.0, bough_pocket);
	vec3 v_dir = normalize(v_cam_pos - v_world_pos);
	float sun_sss = pow(clamp(dot(-v_dir, light_dir), 0.0, 1.0), 3.0);
	float wrap_sss = mix(0.12, 0.62, sun_sss);
	vec3 sss_tint = mix(backlight_color, backlight_color * vec3(1.12, 1.12, 0.76), sun_sss * 0.55);
	BACKLIGHT = sss_tint * instance_tint * (backlight_strength * outer_leaf * wrap_sss * leaf_mask);

	float relief_fade = 1.0 - smoothstep(32.0, 115.0, v_cam_dist);
	float h_center = dot(raw_rgb, vec3(0.25, 0.62, 0.13)) * tex.a;
	if (use_normal_texture) {
		vec3 norm_tex = texture(texture_normal, UV).rgb * 2.0 - 1.0;
		// Do NOT kill normals on thin pine needles / airy leaf cutouts (alpha 0.44..0.80)!
		float edge_guard = smoothstep(0.28, 0.46, tex.a);
		norm_tex.xy *= mix(0.55, 1.0, relief_fade) * edge_guard;
		norm_tex = normalize(vec3(norm_tex.xy, max(norm_tex.z, 0.25)));
		NORMAL_MAP = norm_tex * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = normal_depth;
	} else if (relief_fade > 0.02) {
		vec2 texel = (mix(1.5, 2.2, is_conifer)) / vec2(max(textureSize(texture_albedo, 0), ivec2(1)));
		vec4 tx_p = textureLod(texture_albedo, UV + vec2(texel.x, 0.0), 1.0);
		vec4 tx_m = textureLod(texture_albedo, UV - vec2(texel.x, 0.0), 1.0);
		vec4 ty_p = textureLod(texture_albedo, UV + vec2(0.0, texel.y), 1.0);
		vec4 ty_m = textureLod(texture_albedo, UV - vec2(0.0, texel.y), 1.0);
		float interior_mask = smoothstep(0.55, 0.95, min(min(tx_p.a, tx_m.a), min(ty_p.a, ty_m.a)));
		float hx_p = dot(tx_p.rgb, vec3(0.25, 0.62, 0.13));
		float hx_m = dot(tx_m.rgb, vec3(0.25, 0.62, 0.13));
		float hy_p = dot(ty_p.rgb, vec3(0.25, 0.62, 0.13));
		float hy_m = dot(ty_m.rgb, vec3(0.25, 0.62, 0.13));
		float bump_amp = mix(1.35, 0.70, is_conifer) * relief_fade * interior_mask;
		vec3 micro_n = normalize(vec3((hx_m - hx_p) * bump_amp, (hy_m - hy_p) * bump_amp, 1.0));
		NORMAL_MAP = micro_n * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = mix(0.55, 0.30, is_conifer);
	}

	// Waxy sunlit cuticle sheen vs matte interior shade (breaks flat card look on needles & leaves)
	ivec2 rough_tex_size = textureSize(texture_roughness, 0);
	bool has_rough_tex = use_roughness_texture || (rough_tex_size.x > 16 && rough_tex_size.y > 16);
	float rough_tex = has_rough_tex ? texture(texture_roughness, UV).r : 0.60;
	float outer_sun = smoothstep(0.24, 0.86, ao_curve);
	float height_grad = smoothstep(1.4, 9.2, v_local_vertex.y);

	float leaf_tex_rough_mod = has_rough_tex ? clamp(rough_tex / 0.56, 0.80, 1.25) : 1.0;
	float outer_broadleaf_rough = clamp(roughness * leaf_tex_rough_mod - (h_center - 0.28) * 0.06 * relief_fade - height_grad * 0.02, 0.72, 0.92);
	float interior_matte_rough = clamp(0.86 + (1.0 - ao_curve) * 0.08, 0.84, 0.95);
	float broadleaf_rough = mix(interior_matte_rough, outer_broadleaf_rough, outer_sun);

	float outer_broadleaf_spec = clamp(mix(0.05, 0.11, outer_sun) * leaf_mask, 0.04, 0.12);
	float broadleaf_spec = mix(0.04, outer_broadleaf_spec, outer_sun);

	float conifer_rough = clamp(roughness * leaf_tex_rough_mod - (h_center - 0.28) * 0.06 * relief_fade, 0.78, 0.94);
	float conifer_spec = clamp(specular * mix(0.55, 0.95, outer_sun), 0.03, 0.08);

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
	ALBEDO *= mix(1.0, cloud_sh, 0.50) * mix(1.0, 0.82, wet_f);
	BACKLIGHT *= cloud_sh;
	ROUGHNESS = clamp(mix(broadleaf_rough, conifer_rough, conifer_mask) - wet_f * 0.10, 0.62, 0.95);
	SPECULAR = clamp(mix(broadleaf_spec, conifer_spec, conifer_mask) * mix(0.50, 1.0, cloud_sh) + wet_f * 0.05, 0.03, 0.16);

	// Soft crown ambient occlusion (eliminates ink-black shadow-side deciduous trees on hillsides!)
	float micro_ao = mix(1.0, clamp(0.86 + h_center * 0.24, 0.84, 1.04), relief_fade * 0.55);
	AO = clamp(mix(1.0 - canopy_depth_ao * 0.52, 1.0, ao_curve) * cluster_ao * micro_ao, 0.56, 1.0);
	AO_LIGHT_AFFECT = 0.44;
}
