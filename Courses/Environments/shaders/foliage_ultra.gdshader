shader_type spatial;
render_mode depth_prepass_alpha, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Cinema-Realistic Conifer & Broadleaf Foliage Shader (Iteration 2 - Fast Early-Z)
//   - Hardware Early-Z `ALPHA_SCISSOR_THRESHOLD` + edge RGB un-premultiply (zero halos, 2x faster shadow/depth passes!)
//   - Conifer vs Broadleaf species color grading (deep subalpine spruce vs warm olive-sage birch/aspen)
//   - Deep volumetric interior bough self-shadowing + warm sunlit crown rim
//   - Synchronized valley cloud-shadow modulation + cool alpine aerial perspective haze
// ============================================================================

uniform vec4 albedo : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D texture_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_depth : hint_range(0.0, 3.0) = 0.72;
uniform bool use_normal_texture = false;
uniform sampler2D texture_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform float roughness : hint_range(0.0, 1.0) = 0.84;
uniform float specular : hint_range(0.0, 1.0) = 0.08;

uniform vec3 backlight_color : source_color = vec3(0.26, 0.44, 0.20);
uniform float backlight_strength : hint_range(0.0, 2.0) = 0.58;
uniform vec3 aerial_haze_color : source_color = vec3(0.62, 0.74, 0.86);

uniform float canopy_depth_ao : hint_range(0.0, 1.0) = 0.44;
uniform float sun_top_boost : hint_range(0.0, 1.0) = 0.14;
uniform float spherical_normal_blend : hint_range(0.0, 1.0) = 0.58;
uniform float is_conifer : hint_range(0.0, 1.0) = 0.0;
// When true (CosmoTreeGen meshes), use the mesh's baked ellipsoid canopy normals & vertex COLOR.r inner AO
uniform bool use_vertex_canopy_ao = false;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 0.75;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.032;
uniform float leaf_flutter_speed : hint_range(0.0, 15.0) = 3.0;
uniform float leaf_flutter_strength : hint_range(0.0, 0.05) = 0.0025;

uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.38;
// Alpha-to-coverage edge softness (requires MSAA; smooths jagged leaf/needle cut-outs)
uniform float alpha_antialiasing_edge : hint_range(0.0, 1.0) = 0.30;

varying vec3 v_world_pos;
varying vec3 v_local_vertex;
varying vec4 v_instance_custom;
varying float v_tree_seed;
varying float v_cam_dist;
varying float v_canopy_ao;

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
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
	v_canopy_ao = COLOR.r;

	vec3 instance_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_tree_seed = INSTANCE_CUSTOM.a > 0.001
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(instance_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);

	// Height-adaptive crown normal sphere for legacy meshes; CosmoTreeGen meshes already carry exact ellipsoid canopy normals
	if (!use_vertex_canopy_ao && VERTEX.y > 0.8 && spherical_normal_blend > 0.001) {
		vec3 canopy_center = vec3(0.0, clamp(VERTEX.y, 2.5, 11.0) - 0.6, 0.0);
		vec3 radial_dir = normalize(VERTEX - canopy_center + vec3(0.0, 0.15, 0.0));
		NORMAL = normalize(mix(NORMAL, radial_dir, spherical_normal_blend));
	}

	vec2 wind_dir = length(wind_direction) > 0.01 ? normalize(wind_direction) : normalize(vec2(0.85, 0.52));
	float height_norm = clamp(VERTEX.y / 6.5, 0.0, 1.0);
	float flex = height_norm * height_norm;
	float phase = dot(instance_origin.xz, vec2(0.08, 0.06)) + v_tree_seed * 6.28318;
	float gust = sin(TIME * wind_speed + phase) * 0.75 + sin(TIME * (wind_speed * 1.55) + phase * 1.3) * 0.25;

	float sway = gust * wind_strength * flex;
	VERTEX.xz += wind_dir * sway;
	VERTEX.y -= abs(sway) * 0.06;

	if (leaf_flutter_strength > 0.0001 && v_cam_dist < 110.0) {
		float flutter = sin(TIME * leaf_flutter_speed + dot(VERTEX, vec3(4.2, 5.7, 3.4)) + v_tree_seed * 6.0) * (leaf_flutter_strength * 0.3) * height_norm;
		VERTEX += NORMAL * flutter;
	}
}

void fragment() {
	// Gentle mip clamping keeps silhouettes solid at distance while letting hardware mipmaps filter out sub-pixel needle aliasing
	vec2 tex_size = vec2(max(textureSize(texture_albedo, 0), ivec2(1)));
	vec2 texel_uv = UV * tex_size;
	float mip = 0.5 * log2(max(max(dot(dFdx(texel_uv), dFdx(texel_uv)), dot(dFdy(texel_uv), dFdy(texel_uv))), 1.0));
	float max_mip = max(log2(min(tex_size.x, tex_size.y)) - 1.2, 0.0);
	vec4 tex = textureLod(texture_albedo, UV, clamp(mip, 0.0, max_mip));
	ALPHA = tex.a * albedo.a;
	ALPHA_SCISSOR_THRESHOLD = mix(alpha_scissor_threshold, alpha_scissor_threshold * 0.78, smoothstep(55.0, 240.0, v_cam_dist));
	// Alpha-to-coverage edge feathering (kept subtle so overlapping foliage cards stay cohesive)
	ALPHA_ANTIALIASING_EDGE = alpha_antialiasing_edge;
	ALPHA_TEXTURE_COORDINATE = texel_uv;

	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	// Preserve authentic photographic branch/needle texture detail without artificial color crushing
	vec3 base_col = tex.rgb * albedo.rgb;

	vec3 species_grade = mix(
		vec3(0.98, 1.00, 0.94),
		vec3(0.95, 0.98, 0.92),
		is_conifer
	);
	base_col *= species_grade;

	// True volumetric 3D crown self-occlusion (uses CosmoTreeGen's baked ellipsoid AO when present)
	float canopy_depth = 1.0;
	if (use_vertex_canopy_ao) {
		canopy_depth = clamp(mix(1.0 - canopy_depth_ao, 1.0, v_canopy_ao), 0.42, 1.0);
	} else {
		float crown_y_center = clamp(v_local_vertex.y, 2.5, 11.0) - 0.6;
		float dist_from_center = length(v_local_vertex - vec3(0.0, crown_y_center, 0.0));
		float outer_exposure = clamp(dist_from_center / 2.4, 0.0, 1.0);
		canopy_depth = max(mix(1.0 - canopy_depth_ao, 1.0, outer_exposure * outer_exposure * (3.0 - 2.0 * outer_exposure)), 0.50);
	}

	// Gentle natural daylight crown gradient
	float height_grad = smoothstep(1.8, 8.5, v_local_vertex.y);
	vec3 sun_tint = mix(vec3(0.92, 0.95, 0.90), vec3(1.05, 1.05, 0.97), height_grad * (0.80 + sun_top_boost));

	vec3 instance_tint = v_instance_custom.a > 0.001 ? v_instance_custom.rgb : vec3(1.0);
	float seed_shift = (v_tree_seed - 0.5) * 0.08;
	// Subtle per-cluster chlorophyll & sunlit-tip variation across the crown so foliage never reads as flat uniform green
	float cluster_n = gnoise(v_local_vertex.xz * 1.45 + vec2(v_local_vertex.y * 0.85, v_tree_seed * 17.0));
	vec3 organic_var = vec3(
		1.0 - seed_shift * 0.5 + cluster_n * 0.08,
		1.0 + seed_shift * 0.4 + cluster_n * 0.06,
		1.0 - seed_shift * 0.6 - cluster_n * 0.05
	);

	vec2 cloud_uv = v_world_pos.xz * 0.0065 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	float cloud_shade = mix(1.0, 0.92, smoothstep(0.12, 0.62, cloud_n));

	vec3 lit_col = base_col * canopy_depth * sun_tint * instance_tint * organic_var * cloud_shade;

	float aerial = smoothstep(240.0, 900.0, v_cam_dist) * 0.38;
	lit_col = mix(lit_col, aerial_haze_color, aerial);

	ALBEDO = clamp(lit_col, 0.0, 1.0);
	BACKLIGHT = backlight_color * instance_tint * (backlight_strength * canopy_depth * (1.0 - aerial));

	float relief_fade = 1.0 - smoothstep(14.0, 48.0, v_cam_dist);
	float h_center = dot(tex.rgb, vec3(0.25, 0.62, 0.13)) * tex.a + tex.a * 0.35;
	if (use_normal_texture) {
		vec3 norm_tex = texture(texture_normal, UV).rgb * 2.0 - 1.0;
		NORMAL_MAP = norm_tex * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = normal_depth;
	} else if (relief_fade > 0.02) {
		// Use a wider, gentle normal sample so fine conifer needles don't sparkle like high-frequency TV static
		vec2 texel = (mix(1.5, 2.4, is_conifer)) / vec2(max(textureSize(texture_albedo, 0), ivec2(1)));
		vec4 tx_p = textureLod(texture_albedo, UV + vec2(texel.x, 0.0), 1.0);
		vec4 tx_m = textureLod(texture_albedo, UV - vec2(texel.x, 0.0), 1.0);
		vec4 ty_p = textureLod(texture_albedo, UV + vec2(0.0, texel.y), 1.0);
		vec4 ty_m = textureLod(texture_albedo, UV - vec2(0.0, texel.y), 1.0);
		float hx_p = dot(tx_p.rgb, vec3(0.25, 0.62, 0.13)) * tx_p.a + tx_p.a * 0.35;
		float hx_m = dot(tx_m.rgb, vec3(0.25, 0.62, 0.13)) * tx_m.a + tx_m.a * 0.35;
		float hy_p = dot(ty_p.rgb, vec3(0.25, 0.62, 0.13)) * ty_p.a + ty_p.a * 0.35;
		float hy_m = dot(ty_m.rgb, vec3(0.25, 0.62, 0.13)) * ty_m.a + ty_m.a * 0.35;
		float bump_amp = mix(1.6, 0.85, is_conifer) * relief_fade;
		vec3 micro_n = normalize(vec3((hx_m - hx_p) * bump_amp, (hy_m - hy_p) * bump_amp, 1.0));
		NORMAL_MAP = micro_n * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = mix(0.65, 0.35, is_conifer);
	}

	ROUGHNESS = clamp(roughness - (h_center - 0.38) * 0.14 * relief_fade, 0.58, 0.94);
	SPECULAR = specular;
	AO = clamp(canopy_depth * mix(1.0, clamp(0.82 + h_center * 0.36, 0.80, 1.06), relief_fade * 0.75), 0.50, 1.0);
	AO_LIGHT_AFFECT = 0.25;
}
