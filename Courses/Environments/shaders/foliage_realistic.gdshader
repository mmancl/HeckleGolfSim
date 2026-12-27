shader_type spatial;
render_mode depth_prepass_alpha, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Photorealistic Tree Foliage Shader (High Graphics Mode - Lush Summer Parkland)
// Features:
// - Opaque ALPHA_SCISSOR_THRESHOLD for hardware early-Z & MultiMesh speed
// - Directional linear wind sway + leaf tip flutter
// - Hemispherical canopy normal rounding + micro-leaf vein relief (no UV atlas normal stamp bug)
// - Subsurface backlight transmission (warm emerald/olive sun glow through canopy)
// - Volumetric canopy core self-occlusion & vertical sun-crown gradient
// - INSTANCE_CUSTOM & world-position Lush Summer Parkland chlorophyll variation
// ============================================================================

uniform vec4 albedo : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D texture_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_depth : hint_range(0.0, 3.0) = 0.65;
uniform bool use_normal_texture = false;
uniform sampler2D texture_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float specular : hint_range(0.0, 1.0) = 0.08;

// High-res seamless leaf detail (High graphics only): tiles over each card, original alpha keeps the silhouette
uniform sampler2D leaf_detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_leaf_detail = false;
uniform bool use_leaf_detail_normal = false;
uniform float leaf_detail_scale : hint_range(0.5, 16.0) = 3.0;

// Foliage Subsurface & Backlight Transmission (Natural translucent leaf glow, subtle to preserve shadow depth)
uniform vec3 backlight_color : source_color = vec3(0.20, 0.32, 0.08);
uniform float backlight_strength : hint_range(0.0, 2.0) = 0.30;

// Canopy 3D Depth & Volumetric Self-Occlusion
uniform float canopy_depth_ao : hint_range(0.0, 1.0) = 0.45;
uniform float sun_top_boost : hint_range(0.0, 1.0) = 0.12;
uniform float spherical_normal_blend : hint_range(0.0, 1.0) = 0.82;
uniform bool use_vertex_canopy_ao = false;

// Wind sway (Tuned for realistic natural breeze without circular motion)
uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 0.75;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.035;
uniform float leaf_flutter_speed : hint_range(0.0, 15.0) = 3.2;
uniform float leaf_flutter_strength : hint_range(0.0, 0.05) = 0.0035;

// Alpha scissor + alpha-to-coverage edge smoothing
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.42;
uniform float alpha_antialiasing_edge : hint_range(0.0, 1.0) = 0.30;

varying vec3 v_world_pos;
varying vec3 v_local_vertex;
varying vec4 v_instance_custom;
varying float v_tree_seed;
varying float v_canopy_ao;
varying float v_cam_dist;

void vertex() {
	v_local_vertex = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
	v_instance_custom = INSTANCE_CUSTOM;
	v_canopy_ao = COLOR.r;

	vec3 instance_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_tree_seed = INSTANCE_CUSTOM.a > 0.001
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(instance_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);

	// Hemispherical canopy normal for legacy meshes; CosmoTreeGen meshes already carry exact ellipsoid normals
	if (!use_vertex_canopy_ao && VERTEX.y > 0.8 && spherical_normal_blend > 0.001) {
		vec3 canopy_center = vec3(0.0, 3.8, 0.0);
		vec3 radial_dir = normalize(VERTEX - canopy_center);
		NORMAL = normalize(mix(NORMAL, radial_dir, spherical_normal_blend));
	}

	vec2 wind_dir = length(wind_direction) > 0.01 ? normalize(wind_direction) : normalize(vec2(0.85, 0.52));

	// Height stiffness curve: lower trunk and base are stiff; upper crown flexes
	float height_norm = clamp(VERTEX.y / 6.5, 0.0, 1.0);
	float flex = height_norm * height_norm;

	// Unique phase per tree instance so forest doesn't sway in lockstep
	float phase = dot(instance_origin.xz, vec2(0.08, 0.06)) + v_tree_seed * 6.28318;

	// Natural gust waveform: primary surge + secondary harmonic breeze
	float gust = sin(TIME * wind_speed + phase) * 0.75
	           + sin(TIME * (wind_speed * 1.55) + phase * 1.3) * 0.25;

	float sway_dist = 1.0 - smoothstep(32.0, 72.0, v_cam_dist);
	if (wind_strength > 0.0001 && sway_dist > 0.001) {
		float sway = gust * wind_strength * flex * sway_dist;
		VERTEX.xz += wind_dir * sway;
		VERTEX.y -= abs(sway) * 0.06;
	}

	// Very subtle micro-flutter close-up only (<45 yd) without distant shimmer
	if (leaf_flutter_strength > 0.0001 && v_cam_dist < 42.0) {
		float flutter_dist = 1.0 - smoothstep(18.0, 42.0, v_cam_dist);
		float flutter = sin(TIME * leaf_flutter_speed + dot(VERTEX, vec3(4.2, 5.7, 3.4)) + v_tree_seed * 6.0) * (leaf_flutter_strength * 0.3) * height_norm * flutter_dist;
		VERTEX += NORMAL * flutter;
	}
}

void fragment() {
	vec2 tex_size = vec2(max(textureSize(texture_albedo, 0), ivec2(1)));
	vec2 texel_uv = UV * tex_size;
	float mip = 0.5 * log2(max(max(dot(dFdx(texel_uv), dFdx(texel_uv)), dot(dFdy(texel_uv), dFdy(texel_uv))), 1.0));
	float dist_mip_bias = smoothstep(35.0, 180.0, v_cam_dist) * 0.60;
	float max_mip = max(log2(min(tex_size.x, tex_size.y)) - 1.2, 0.0);
	vec4 tex = textureLod(texture_albedo, UV, clamp(mip + dist_mip_bias, 0.0, max_mip));
	float final_alpha = tex.a * albedo.a;

	// Crisp alpha scissor + MSAA alpha-to-coverage edge smoothing
	ALPHA = final_alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;
	ALPHA_ANTIALIASING_EDGE = alpha_antialiasing_edge;
	ALPHA_TEXTURE_COORDINATE = texel_uv;

	// Double-sided normal correction: ensure backfaces reflect light outward with the crown dome
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	// Retain 100% of the authentic high-resolution photographic branch texture clarity
	vec3 base_col = tex.rgb * albedo.rgb;
	if (use_leaf_detail) {
		vec3 leaf_col = texture(leaf_detail_albedo, UV * leaf_detail_scale).rgb;
		base_col = mix(base_col, leaf_col * albedo.rgb, 0.12);
	}

	// 1. 3D Canopy Volumetric Self-Occlusion: deeper interior leaves are naturally in shadow
	float canopy_depth = 1.0;
	if (use_vertex_canopy_ao) {
		canopy_depth = clamp(mix(1.0 - canopy_depth_ao, 1.0, v_canopy_ao), 0.44, 1.0);
	} else {
		float dist_from_center = length(v_local_vertex - vec3(0.0, 3.8, 0.0));
		canopy_depth = clamp(dist_from_center / 2.6, 1.0 - canopy_depth_ao, 1.0);
	}

	// 2. Vertical Sunlight Gradient: gentle, warm top-of-canopy light
	float height_grad = smoothstep(1.5, 6.2, v_local_vertex.y);
	vec3 sun_tint = mix(vec3(0.90, 0.94, 0.88), vec3(1.02, 1.04, 0.96), height_grad * (0.80 + sun_top_boost));

	// 3. MultiMesh / Species Chlorophyll Tint + subtle per-cluster sunlit crown variation
	vec3 instance_tint = v_instance_custom.a > 0.001 ? v_instance_custom.rgb : vec3(1.0);
	float cluster_var = sin(v_local_vertex.x * 2.1 + v_local_vertex.z * 1.7 + v_local_vertex.y * 1.3 + v_tree_seed * 11.0);
	vec3 organic_var = vec3(1.0 + cluster_var * 0.06, 1.0 + cluster_var * 0.04, 1.0 - cluster_var * 0.04);

	ALBEDO = clamp(base_col * canopy_depth * sun_tint * instance_tint * organic_var, 0.0, 1.0);

	// 4. Subsurface Backlight Transmission: subtle translucent warmth on outer sunlit leaves
	BACKLIGHT = backlight_color * instance_tint * (backlight_strength * canopy_depth);

	// 5. Normal & Roughness:
	if (use_normal_texture) {
		vec3 norm_tex = texture(texture_normal, UV).rgb * 2.0 - 1.0;
		NORMAL_MAP = norm_tex * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = normal_depth;
	} else if (use_leaf_detail_normal) {
		vec3 leaf_n = texture(leaf_detail_normal, UV * leaf_detail_scale).rgb * 2.0 - 1.0;
		NORMAL_MAP = leaf_n * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = normal_depth;
	}

	ROUGHNESS = roughness;
	SPECULAR = specular;

	// Ambient Occlusion
	AO = clamp(canopy_depth, 0.40, 1.0);
	AO_LIGHT_AFFECT = 0.50;
}

