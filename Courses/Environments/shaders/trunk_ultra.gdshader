shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra & High Photorealistic PBR Tree Bark Shader (with Steep Parallax Depth)
// Uses dedicated species-specific 1024x1024 seamless photo PBR texture sets:
//   0 = Ponderosa / Scots Pine (scaly warm umber & taupe plates, deep crevices)
//   1 = Silver Birch / Mountain Aspen (authentic papery silver-cream bark w/
//       real horizontal lenticels + craggy dark fissured root base)
//   2 = Parkland Oak / Ash Hardwood (finely furrowed weathered grey-brown bark)
// Features:
//   - Tangent-space Steep Parallax Occlusion Mapping (POM) up close (< 28m) so
//     bark ridges have real 3D physical relief instead of a flat pasted texture
//   - World-scale micro-grain detail normal blending for razor-sharp close-ups
//   - Per-tree UV & subtle color weathering variation + damp mossy root grounding
// ============================================================================

uniform int species_mode : hint_range(0, 2) = 0;

uniform sampler2D tex_bark_albedo    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_normal    : hint_normal,  filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_height    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec2 uv_scale        = vec2(1.0, 1.0);
uniform vec3 bark_tint       : source_color = vec3(0.95, 0.93, 0.90);
uniform vec3 fissure_tint    : source_color = vec3(0.14, 0.11, 0.09);
uniform vec3 moss_root_col   : source_color = vec3(0.13, 0.17, 0.08);
uniform vec3 lichen_col      : source_color = vec3(0.42, 0.46, 0.37);
uniform vec3 aerial_haze_color : source_color = vec3(0.64, 0.77, 0.92);

uniform float bark_bump_depth : hint_range(0.0, 2.5) = 1.40;
uniform float parallax_depth  : hint_range(0.0, 0.08) = 0.030;
uniform float roughness_base  : hint_range(0.4, 1.0) = 0.86;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed    : hint_range(0.0, 5.0) = 0.75;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.030;

varying vec3 v_local_pos;
varying vec3 v_world_pos;
varying vec3 v_world_norm;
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
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);

	vec3 inst_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_tree_seed = INSTANCE_CUSTOM.a > 0.001
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(inst_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);

	// Synchronized wind sway with foliage shaders
	vec2 wind_dir = length(wind_direction) > 0.01 ? normalize(wind_direction) : normalize(vec2(0.85, 0.52));
	float h_norm = clamp(VERTEX.y / 8.0, 0.0, 1.0);
	float flex = h_norm * h_norm;
	float phase = dot(inst_origin.xz, vec2(0.08, 0.06)) + v_tree_seed * 6.28318;
	float gust = sin(TIME * wind_speed + phase) * 0.75 + sin(TIME * (wind_speed * 1.55) + phase * 1.3) * 0.25;
	float sway = gust * wind_strength * flex;
	VERTEX.xz += wind_dir * sway;
	VERTEX.y -= abs(sway) * 0.05;
}

void fragment() {
	// Per-tree UV offset so neighboring trunks never tile identically
	vec2 uv_base = UV * uv_scale + vec2(v_tree_seed * 1.73, v_tree_seed * 3.19);

	// Steep Parallax Occlusion Mapping (5-step tangent-space raymarch) within 28m
	// Gives bark plates genuine 3D physical thickness & shadowed crevices when viewed up close
	float pom_fade = 1.0 - smoothstep(10.0, 28.0, v_cam_dist);
	float eff_pom = parallax_depth * pom_fade;
	vec2 uv_main = uv_base;
	if (eff_pom > 0.0005) {
		vec3 view_ts = normalize(vec3(
			dot(VIEW, TANGENT),
			dot(VIEW, BINORMAL),
			max(dot(VIEW, NORMAL), 0.22)
		));
		const int STEPS = 5;
		float layer_depth = 1.0 / float(STEPS);
		vec2 delta_uv = (view_ts.xy / max(view_ts.z, 0.35)) * eff_pom * layer_depth;
		vec2 cur_uv = uv_base;
		float cur_layer = 0.0;
		float cur_h = 1.0 - texture(tex_bark_height, cur_uv).r;
		for (int i = 0; i < STEPS; i++) {
			if (cur_layer >= cur_h) {
				break;
			}
			cur_uv -= delta_uv;
			cur_h = 1.0 - texture(tex_bark_height, cur_uv).r;
			cur_layer += layer_depth;
		}
		// Linear interpolation between the hit step and previous step for smooth parallax relief
		vec2 prev_uv = cur_uv + delta_uv;
		float after_d = cur_h - cur_layer;
		float before_d = (1.0 - texture(tex_bark_height, prev_uv).r) - (cur_layer - layer_depth);
		float weight = clamp(after_d / max(after_d - before_d, 0.0001), 0.0, 1.0);
		uv_main = mix(cur_uv, prev_uv, weight);
	}

	vec3 photo_alb  = texture(tex_bark_albedo, uv_main).rgb;
	vec3 photo_norm = texture(tex_bark_normal, uv_main).rgb * 2.0 - 1.0;
	float photo_h   = texture(tex_bark_height, uv_main).r;
	float photo_rgh = texture(tex_bark_roughness, uv_main).r;

	// High-frequency close-up bark micro-grain (blended normal + micro luma within 22m)
	float detail_fade = 1.0 - smoothstep(6.0, 24.0, v_cam_dist);
	vec2 uv_micro = uv_main * 3.1 + vec2(0.41, 0.73);
	vec3 micro_norm = texture(tex_bark_normal, uv_micro).rgb * 2.0 - 1.0;
	float micro_h = texture(tex_bark_height, uv_micro).r;
	vec3 combined_norm = normalize(vec3(
		photo_norm.xy + micro_norm.xy * (0.32 * detail_fade),
		max(photo_norm.z, 0.35)
	));
	float micro_luma = mix(1.0, 0.90 + micro_h * 0.20, detail_fade * 0.55);

	// Subtle macro weathering variation along trunk height & circumference (breaks up tiling completely!)
	float macro_n = gnoise(vec2(v_world_pos.x * 0.45 + v_world_pos.z * 0.45, v_local_pos.y * 0.42)) * 0.5 + 0.5;
	float macro_luma = mix(0.86, 1.12, macro_n);

	vec3 col = photo_alb;
	float height_out = photo_h;
	float rough_out = photo_rgh;
	float bump_scale = bark_bump_depth;

	if (species_mode == 1) {
		// Authentic Silver Birch / Mountain Aspen photo bark + natural dark craggy root base (0..1.5m)
		vec3 birch_tint = mix(vec3(0.92, 0.91, 0.88), vec3(1.02, 1.00, 0.96), fract(v_tree_seed * 17.3));
		vec3 upper_birch = photo_alb * bark_tint * birch_tint * mix(0.92, 1.06, macro_n);
		// Natural dark fissured corky bark at the very base of mature birch trunks
		float base_jit = gnoise(vec2(UV.x * 5.0 + v_tree_seed * 3.0, v_local_pos.y * 1.8)) * 0.42;
		float lower_crag = 1.0 - smoothstep(0.25, 1.65, v_local_pos.y + base_jit);
		vec3 dark_base = mix(fissure_tint * 1.15, upper_birch * vec3(0.36, 0.34, 0.31), photo_h);
		col = mix(upper_birch, dark_base, lower_crag * 0.82) * micro_luma;
		bump_scale = mix(bark_bump_depth * 0.72, bark_bump_depth * 1.15, lower_crag);
		rough_out = mix(photo_rgh, 0.94, lower_crag);
	} else if (species_mode == 0) {
		// Ponderosa / Scots Pine: rich flaky umber-cinnamon plates & deep dark crevices
		vec3 pine_var = mix(vec3(0.88, 0.87, 0.86), vec3(1.05, 0.98, 0.92), fract(v_tree_seed * 13.7));
		col = photo_alb * bark_tint * pine_var * macro_luma * micro_luma;
		// Gentle deep-fissure darkening without crushing mid-tone bark plates
		col = mix(col * 0.58, col, smoothstep(0.04, 0.34, photo_h));
	} else {
		// Parkland Oak / Ash Hardwood: finely furrowed weathered grey-brown bark
		vec3 oak_var = mix(vec3(0.86, 0.87, 0.89), vec3(1.05, 1.01, 0.94), fract(v_tree_seed * 19.3));
		col = photo_alb * bark_tint * oak_var * macro_luma * micro_luma;
		col = mix(col * 0.62, col, smoothstep(0.04, 0.36, photo_h));
	}

	// Subtle pale grey-green woodland lichen on weathered shaded trunk sides
	float lichen_n = gnoise(vec2(uv_base.x * 4.5 + v_tree_seed * 11.0, uv_base.y * 3.5)) * 0.5 + 0.5;
	float shade_side = smoothstep(-0.15, 0.65, -v_world_norm.x * 0.6 - v_world_norm.z * 0.8);
	float lichen_m = smoothstep(0.72, 0.89, lichen_n) * smoothstep(0.45, 0.82, height_out) * shade_side * smoothstep(0.8, 3.0, v_local_pos.y);
	col = mix(col, lichen_col * (0.78 + 0.32 * height_out), lichen_m * (species_mode == 1 ? 0.14 : 0.28));

	// Damp dark moss & soil root-collar grounding settling realistically into lower bark crevices (0..0.95m)
	float root_raw = 1.0 - smoothstep(-0.08, 0.95, v_local_pos.y + gnoise(v_world_pos.xz * 3.5) * 0.22);
	float root_crevice = clamp(root_raw * (0.55 + (1.0 - height_out) * 0.65), 0.0, 1.0);
	col = mix(col, moss_root_col * (0.65 + 0.45 * height_out), root_crevice * 0.56);
	float root_ao = mix(1.0, 0.42, root_raw);

	// Natural per-tree value diversity
	float tree_val = 0.86 + 0.26 * fract(v_tree_seed * 23.17);
	col *= tree_val;

	// Synchronized drifting cloud shadow (0.0028 matching terrain & foliage)
	vec2 cloud_uv = v_world_pos.xz * 0.0028 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	col *= mix(1.0, 0.88, smoothstep(0.14, 0.60, cloud_n));

	// Far-horizon aerial lift (matched to foliage_ultra; Environment depth fog handles mid-course range)
	float aerial = smoothstep(280.0, 980.0, v_cam_dist) * 0.18;
	col = mix(col, aerial_haze_color, aerial);

	ALBEDO = clamp(col, 0.0, 1.0);
	NORMAL_MAP = combined_norm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = bump_scale * (1.0 - smoothstep(24.0, 105.0, v_cam_dist) * 0.55);
	ROUGHNESS = clamp(max(rough_out, roughness_base * 0.82), 0.72, 0.98);
	SPECULAR = 0.05;
	AO = clamp(mix(0.56, 1.0, height_out) * mix(0.62, 1.0, root_ao), 0.45, 1.0);
	AO_LIGHT_AFFECT = 0.42;
}
