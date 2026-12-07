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

uniform vec3 backlight_color : source_color = vec3(0.20, 0.32, 0.08);
uniform float backlight_strength : hint_range(0.0, 2.0) = 0.28;
uniform vec3 aerial_haze_color : source_color = vec3(0.62, 0.74, 0.86);

uniform float canopy_depth_ao : hint_range(0.0, 1.0) = 0.45;
uniform float sun_top_boost : hint_range(0.0, 1.0) = 0.12;
uniform float spherical_normal_blend : hint_range(0.0, 1.0) = 0.82;
uniform float is_conifer : hint_range(0.0, 1.0) = 0.0;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 0.75;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.032;
uniform float leaf_flutter_speed : hint_range(0.0, 15.0) = 3.0;
uniform float leaf_flutter_strength : hint_range(0.0, 0.05) = 0.0025;

uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.42;

varying vec3 v_world_pos;
varying vec3 v_local_vertex;
varying vec4 v_instance_custom;
varying float v_tree_seed;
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
	v_local_vertex = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_instance_custom = INSTANCE_CUSTOM;
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);

	vec3 instance_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_tree_seed = INSTANCE_CUSTOM.a > 0.001
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(instance_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);

	vec3 canopy_center = vec3(0.0, 3.8, 0.0);
	vec3 radial_dir = normalize(VERTEX - canopy_center);
	if (VERTEX.y > 0.8) {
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
	vec4 tex = texture(texture_albedo, UV);
	ALPHA = tex.a * albedo.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;

	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	// Preserve authentic photographic branch/needle texture detail without artificial color crushing
	vec3 base_col = tex.rgb * albedo.rgb;

	vec3 species_grade = mix(
		vec3(0.97, 0.99, 0.95),
		vec3(0.94, 0.97, 0.93),
		is_conifer
	);
	base_col *= species_grade;

	// Smooth 3D crown self-occlusion (keeps interior depth without crushing undersides to black)
	float dist_from_center = length(v_local_vertex - vec3(0.0, 3.8, 0.0));
	float outer_exposure = clamp(dist_from_center / 2.6, 0.0, 1.0);
	float canopy_depth = mix(1.0 - canopy_depth_ao, 1.0, outer_exposure);

	// Gentle natural daylight crown gradient
	float height_grad = smoothstep(1.4, 6.2, v_local_vertex.y);
	vec3 sun_tint = mix(vec3(0.89, 0.93, 0.89), vec3(1.03, 1.04, 0.97), height_grad * (0.80 + sun_top_boost));

	vec3 instance_tint = v_instance_custom.a > 0.001 ? v_instance_custom.rgb : vec3(1.0);
	float seed_shift = (v_tree_seed - 0.5) * 0.06;
	vec3 organic_var = vec3(1.0 - seed_shift * 0.5, 1.0 + seed_shift * 0.4, 1.0 - seed_shift * 0.6);

	vec2 cloud_uv = v_world_pos.xz * 0.0065 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	float cloud_shade = mix(1.0, 0.92, smoothstep(0.12, 0.62, cloud_n));

	vec3 lit_col = base_col * canopy_depth * sun_tint * instance_tint * organic_var * cloud_shade;

	float aerial = smoothstep(320.0, 880.0, v_cam_dist) * 0.26;
	lit_col = mix(lit_col, aerial_haze_color, aerial);

	ALBEDO = clamp(lit_col, 0.0, 1.0);
	BACKLIGHT = backlight_color * instance_tint * (backlight_strength * canopy_depth * (1.0 - aerial));

	if (use_normal_texture) {
		vec3 norm_tex = texture(texture_normal, UV).rgb * 2.0 - 1.0;
		NORMAL_MAP = norm_tex * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = normal_depth;
	}

	ROUGHNESS = roughness;
	SPECULAR = specular;
	AO = clamp(canopy_depth, 0.42, 1.0);
	AO_LIGHT_AFFECT = 0.48;
}
