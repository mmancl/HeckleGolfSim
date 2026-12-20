shader_type spatial;
render_mode depth_prepass_alpha, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Cinema-Realistic Conifer & Broadleaf Foliage Shader (Iteration 3)
//   - Hardware Early-Z `ALPHA_SCISSOR_THRESHOLD` + mip alpha-coverage preservation
//   - Eliminates canopy double-darkening so shaded foliage keeps cool sky fill
//   - Sky-hemisphere cool shadow fill + sunlit warm crown tip boost
//   - Twig-masked subsurface leaf translucency (`BACKLIGHT`)
//   - Normal- & roughness-mapped waxy broadleaf sheen vs matte evergreen needles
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

uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform vec3 backlight_color : source_color = vec3(0.48, 0.70, 0.17);
uniform float backlight_strength : hint_range(0.0, 2.0) = 0.82;
uniform vec3 aerial_haze_color : source_color = vec3(0.64, 0.77, 0.92);

uniform float canopy_depth_ao : hint_range(0.0, 1.0) = 0.62;
uniform float sun_top_boost : hint_range(0.0, 1.0) = 0.28;
uniform float spherical_normal_blend : hint_range(0.0, 1.0) = 0.65;
uniform float is_conifer : hint_range(0.0, 1.0) = 0.0;
// When true (CosmoTreeGen meshes), use the mesh's baked ellipsoid canopy normals & vertex COLOR.r inner AO
uniform bool use_vertex_canopy_ao = false;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 0.75;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.036;
uniform float leaf_flutter_speed : hint_range(0.0, 15.0) = 3.8;
uniform float leaf_flutter_strength : hint_range(0.0, 0.08) = 0.020;

uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.40;
// Alpha-to-coverage edge softness (requires MSAA; smooths jagged leaf/needle cut-outs)
uniform float alpha_antialiasing_edge : hint_range(0.0, 1.0) = 0.32;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_local_vertex;
varying vec4 v_instance_custom;
varying float v_tree_seed;
varying float v_cam_dist;
varying float v_canopy_ao;
varying vec3 v_cam_pos;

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

	// Height-adaptive crown normal sphere for legacy meshes; CosmoTreeGen meshes already carry exact ellipsoid canopy normals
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

	// Primary slow trunk & limb sway (matched to trunk_ultra.gdshader)
	float sway = gust * wind_strength * flex;
	VERTEX.xz += wind_dir * sway;
	VERTEX.y -= abs(sway) * 0.06;

	// Secondary outer-branch bob + tertiary stem-anchored leaf-tip flutter (masked by vertex AO & tip UV)
	if (leaf_flutter_strength > 0.0001 && v_cam_dist < 135.0) {
		float tip_mask = clamp(1.0 - UV.y, 0.0, 1.0);
		float outer_mask = use_vertex_canopy_ao ? smoothstep(0.28, 0.92, v_canopy_ao) : height_norm;
		float flutter_dist = 1.0 - smoothstep(85.0, 135.0, v_cam_dist);
		float branch_bob = sin(TIME * (wind_speed * 2.1) + dot(VERTEX, vec3(0.95, 0.70, 0.85)) + phase) * (wind_strength * 0.32) * outer_mask;
		float flutter_phase = TIME * leaf_flutter_speed + dot(VERTEX, vec3(3.8, 5.1, 3.2)) + v_tree_seed * 11.3;
		float flutter = (sin(flutter_phase) * 0.65 + cos(flutter_phase * 1.73 + 1.1) * 0.35) * leaf_flutter_strength * tip_mask * outer_mask * flutter_dist;
		VERTEX += NORMAL * flutter + vec3(wind_dir.x, 0.25, wind_dir.y) * (branch_bob * tip_mask * flutter_dist);
	}
}

void fragment() {
	// Crisp mip sampling with minimal bias so mid-range leaves never blur into soft cotton blobs
	vec2 tex_size = vec2(max(textureSize(texture_albedo, 0), ivec2(1)));
	vec2 texel_uv = UV * tex_size;
	float mip = 0.5 * log2(max(max(dot(dFdx(texel_uv), dFdx(texel_uv)), dot(dFdy(texel_uv), dFdy(texel_uv))), 1.0));
	float dist_mip_bias = smoothstep(55.0, 260.0, v_cam_dist) * 0.15;
	float max_mip = max(log2(min(tex_size.x, tex_size.y)) - 1.5, 0.0);
	float clamped_mip = clamp(mip + dist_mip_bias, 0.0, max_mip);
	vec4 tex = textureLod(texture_albedo, UV, clamped_mip);
	float alpha_mip_boost = 1.0 + clamp(mip, 0.0, 3.5) * 0.03;
	ALPHA = clamp(tex.a * albedo.a * alpha_mip_boost, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = mix(alpha_scissor_threshold, alpha_scissor_threshold * 0.92, smoothstep(90.0, 280.0, v_cam_dist));
	ALPHA_ANTIALIASING_EDGE = mix(alpha_antialiasing_edge, min(alpha_antialiasing_edge + 0.04, 0.34), smoothstep(40.0, 180.0, v_cam_dist));
	ALPHA_TEXTURE_COORDINATE = texel_uv;

	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	// Preserve authentic branch/needle texture detail while guarding against pale matte edge fringes
	vec3 raw_rgb = tex.rgb;
	float raw_min = min(raw_rgb.r, min(raw_rgb.g, raw_rgb.b));
	float raw_max = max(raw_rgb.r, max(raw_rgb.g, raw_rgb.b));
	float raw_sat = raw_max - raw_min;
	float fringe_mask = smoothstep(0.95, 0.40, tex.a) * smoothstep(0.42, 0.72, raw_min) * smoothstep(0.24, 0.06, raw_sat);
	raw_rgb = mix(raw_rgb, raw_rgb * vec3(0.52, 0.68, 0.40), fringe_mask * 0.85);
	vec3 base_col = raw_rgb * albedo.rgb;

	vec3 species_grade = mix(
		vec3(0.96, 1.00, 0.91),
		vec3(0.93, 0.99, 0.90),
		is_conifer
	);
	base_col *= species_grade;

	// Single-calibrated volumetric 3D crown self-occlusion (rich shadowed core + luminous sunlit outer shell)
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

	// 3D Branch-cluster dapple self-shadowing: breaks smooth "egg/lollipop" volume into realistic sunlit bough lobes & deep shadow pockets
	float bough_macro = gnoise(v_local_vertex.xz * 0.68 + vec2(v_local_vertex.y * 0.55, v_tree_seed * 13.7)) * 0.5 + 0.5;
	float bough_mid = gnoise(v_local_vertex.xz * 1.65 - vec2(v_local_vertex.y * 1.15, v_tree_seed * 29.3)) * 0.5 + 0.5;
	float bough_pocket = smoothstep(0.18, 0.84, bough_macro * 0.60 + bough_mid * 0.40);
	float cluster_ao = mix(0.68, 1.06, bough_pocket);
	float albedo_depth = clamp(mix(1.0 - canopy_depth_ao * 0.68, 1.00, ao_curve) * cluster_ao, 0.30, 1.04);

	// Sky-hemisphere cool shadow fill & natural warm sunlit crown modulation (grounded PBR values, zero pastel blow-out)
	vec3 light_dir = normalize(-sun_direction);
	vec3 wn = normalize(v_world_normal);
	float sky_up = clamp(wn.y * 0.5 + 0.5, 0.0, 1.0);
	float sun_facing = clamp(dot(wn, light_dir) * 0.5 + 0.5, 0.0, 1.0);
	float height_grad = smoothstep(1.4, 9.2, v_local_vertex.y);
	float crown_sun = clamp(sun_facing * ao_curve * 0.68 + height_grad * 0.22 + bough_pocket * 0.10, 0.0, 1.0);
	vec3 sun_tint = mix(vec3(0.68, 0.78, 0.90), vec3(1.02, 1.00, 0.84), crown_sun);
	sun_tint *= mix(0.84, 1.02 + sun_top_boost * 0.10, sky_up * 0.56 + height_grad * 0.44);

	vec3 instance_tint = v_instance_custom.a > 0.001 ? v_instance_custom.rgb : vec3(1.0);
	float conifer_mask = clamp(is_conifer, 0.0, 1.0);
	vec3 conifer_seed_tint = mix(
		vec3(0.74, 0.86, 0.86),
		mix(vec3(0.86, 0.92, 0.80), vec3(0.96, 0.94, 0.72), smoothstep(0.50, 0.94, v_tree_seed)),
		smoothstep(0.05, 0.52, v_tree_seed)
	);
	float bl_t = clamp(v_tree_seed / 0.92, 0.0, 1.0);
	// Grounded real-world deciduous woodland palette (deep oak, rich summer emerald, warm olive-sage — never chalky mint)
	vec3 broadleaf_base_tint = mix(
		vec3(0.66, 0.74, 0.58),
		mix(
			vec3(0.78, 0.84, 0.62),
			mix(vec3(0.88, 0.90, 0.64), vec3(0.86, 0.80, 0.54), smoothstep(0.72, 0.98, bl_t)),
			smoothstep(0.36, 0.74, bl_t)
		),
		smoothstep(0.04, 0.38, bl_t)
	);
	float accent_mask = step(0.92, v_tree_seed);
	float accent_sub = fract(v_tree_seed * 37.3);
	vec3 accent_tint = mix(vec3(0.96, 0.78, 0.44), vec3(0.98, 0.64, 0.38), smoothstep(0.35, 0.68, accent_sub));
	vec3 tree_species_var = mix(mix(broadleaf_base_tint, accent_tint, accent_mask), conifer_seed_tint, conifer_mask);

	// Multi-scale intra-canopy chlorophyll & sunlit shoot variation
	float cluster_n = gnoise(v_local_vertex.xz * 1.15 + vec2(v_local_vertex.y * 0.75, v_tree_seed * 17.0));
	float shoot_n = gnoise(v_local_vertex.xz * 3.4 + vec2(v_local_vertex.y * 2.1, v_tree_seed * 31.0));
	float young_tip = smoothstep(0.28, 0.86, cluster_n * 0.6 + shoot_n * 0.4) * ao_curve * bough_pocket;
	vec3 organic_var = tree_species_var * vec3(
		1.0 + cluster_n * 0.09 + young_tip * 0.06,
		1.0 + cluster_n * 0.07 + young_tip * 0.06,
		1.0 - cluster_n * 0.08 - young_tip * 0.08
	);

	vec2 cloud_uv = v_world_pos.xz * 0.0028 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	float cloud_shade = mix(1.0, 0.90, smoothstep(0.18, 0.62, cloud_n));

	vec3 lit_col = base_col * albedo_depth * sun_tint * instance_tint * organic_var * cloud_shade;

	// Far-horizon aerial lift ONLY (Godot's Environment depth fog handles mid-course 165m+ perspective cleanly without double-fogging!)
	float aerial = smoothstep(280.0, 980.0, v_cam_dist) * 0.18;
	float luma_lit = dot(lit_col, vec3(0.2126, 0.7152, 0.0722));
	lit_col = mix(lit_col, vec3(luma_lit), aerial * 0.35);
	lit_col = mix(lit_col, aerial_haze_color, aerial);

	ALBEDO = clamp(lit_col, 0.0, 1.0);

	// Physically directional subsurface transmittance (`BACKLIGHT`): glows warm golden-green when backlit without washing out sun-facing foliage
	float leaf_mask = smoothstep(0.01, 0.09, raw_rgb.g - raw_rgb.r * 0.72);
	float outer_leaf = smoothstep(0.28, 0.92, ao_curve) * mix(0.55, 1.0, bough_pocket);
	vec3 v_dir = normalize(v_cam_pos - v_world_pos);
	float sun_sss = pow(clamp(dot(-v_dir, light_dir), 0.0, 1.0), 3.2);
	float wrap_sss = mix(0.12, 1.15, sun_sss);
	vec3 sss_tint = mix(backlight_color, backlight_color * vec3(1.24, 1.24, 0.72), sun_sss * 0.78);
	BACKLIGHT = sss_tint * instance_tint * (backlight_strength * albedo_depth * outer_leaf * wrap_sss * leaf_mask * (1.0 - aerial * 0.85));

	float relief_fade = 1.0 - smoothstep(18.0, 62.0, v_cam_dist);
	float h_center = dot(raw_rgb, vec3(0.25, 0.62, 0.13)) * tex.a;
	if (use_normal_texture) {
		vec3 norm_tex = texture(texture_normal, UV).rgb * 2.0 - 1.0;
		float edge_guard = smoothstep(0.35, 0.82, tex.a);
		norm_tex.xy *= mix(0.40, 1.0, relief_fade) * edge_guard;
		norm_tex = normalize(vec3(norm_tex.xy, max(norm_tex.z, 0.2)));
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

	// Waxy sunlit broadleaf specular sheen vs matte interior shade and evergreen needles
	ivec2 rough_tex_size = textureSize(texture_roughness, 0);
	bool has_rough_tex = use_roughness_texture || (rough_tex_size.x > 16 && rough_tex_size.y > 16);
	float rough_tex = has_rough_tex ? texture(texture_roughness, UV).r : 0.60;
	float outer_sun = smoothstep(0.28, 0.88, ao_curve);

	float leaf_tex_rough_mod = has_rough_tex ? clamp(rough_tex / 0.60, 0.78, 1.24) : 1.0;
	float outer_broadleaf_rough = clamp(roughness * leaf_tex_rough_mod - (h_center - 0.30) * 0.06 * relief_fade - height_grad * 0.04, 0.54, 0.82);
	float interior_matte_rough = clamp(0.84 + (1.0 - ao_curve) * 0.10, 0.82, 0.94);
	float broadleaf_rough = mix(interior_matte_rough, outer_broadleaf_rough, outer_sun);

	float outer_broadleaf_spec = clamp(mix(0.06, 0.15, outer_sun) * (has_rough_tex ? clamp(1.14 - (rough_tex - 0.50) * 0.45, 0.80, 1.20) : 1.0) * leaf_mask, 0.05, 0.16);
	float broadleaf_spec = mix(0.045, outer_broadleaf_spec, outer_sun);

	float conifer_rough = clamp(roughness * leaf_tex_rough_mod - (h_center - 0.32) * 0.04 * relief_fade, 0.76, 0.92);
	float conifer_spec = clamp(specular, 0.035, 0.065);

	ROUGHNESS = mix(broadleaf_rough, conifer_rough, conifer_mask);
	SPECULAR = mix(broadleaf_spec, conifer_spec, conifer_mask);

	float micro_ao = mix(1.0, clamp(0.84 + h_center * 0.30, 0.82, 1.02), relief_fade * 0.65);
	AO = clamp(mix(1.0 - canopy_depth_ao * 0.78, 1.0, ao_curve) * mix(0.76, 1.0, bough_pocket) * micro_ao, 0.28, 1.0);
	AO_LIGHT_AFFECT = 0.28;
}
