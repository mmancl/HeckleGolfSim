shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic PBR Tree Bark & Root-Flare Shader (GSPro 4.0 6:25-6:40 Ref)
// Uses real photo-scanned seamless bark PBR textures (albedo, tangent-space normal,
// crevice height/cavity, and roughness) blended with natural species weathering:
//   0 = Weathered Douglas-Fir / Pine (deep dark fissures, muted umber-cinnamon plates)
//   1 = Weathered Mountain Aspen / Birch (warm ash-taupe upper bark w/ organic mottling,
//       dark horizontal lenticels/knots & rough fissured charcoal lower trunk base)
//   2 = Craggy Woodland Oak / Hardwood (deeply ridged weathered grey-brown bark & lichen)
// Zero cartoon/flat procedural striping; faster than procedural FBM derivatives!
// ============================================================================

uniform int species_mode : hint_range(0, 2) = 0;

uniform sampler2D tex_bark_albedo    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_normal    : hint_normal,  filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_height    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 bark_tint       : source_color = vec3(0.86, 0.80, 0.74);
uniform vec3 fissure_tint    : source_color = vec3(0.16, 0.12, 0.09);
uniform vec3 aspen_upper_col : source_color = vec3(0.62, 0.59, 0.54);
uniform vec3 aspen_mottle_col: source_color = vec3(0.30, 0.28, 0.25);
uniform vec3 moss_root_col   : source_color = vec3(0.14, 0.18, 0.09);
uniform vec3 lichen_col      : source_color = vec3(0.42, 0.46, 0.36);
uniform vec3 aerial_haze_color : source_color = vec3(0.56, 0.68, 0.84);

uniform float bark_bump_depth : hint_range(0.0, 2.5) = 1.35;
uniform float roughness_base  : hint_range(0.4, 1.0) = 0.88;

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

	// Synchronized wind sway with foliage_ultra.gdshader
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
	// Per-tree vertical offset so adjacent trees never show identical repeating bark tiles
	vec2 uv_main = vec2(UV.x, UV.y + v_tree_seed * 3.7);
	vec2 uv_micro = uv_main * 2.6 + vec2(0.37, 0.61);

	vec3 photo_alb   = texture(tex_bark_albedo, uv_main).rgb;
	vec3 photo_norm  = texture(tex_bark_normal, uv_main).rgb;
	float photo_h    = texture(tex_bark_height, uv_main).r;
	float photo_rgh  = texture(tex_bark_roughness, uv_main).r;

	// High-frequency close-up bark micro-grain to keep trunks razor-sharp within 1-5m
	float detail_fade = 1.0 - smoothstep(8.0, 32.0, v_cam_dist);
	float micro_h = texture(tex_bark_height, uv_micro).r;
	float micro_luma = mix(1.0, 0.86 + micro_h * 0.28, detail_fade * 0.65);

	// Subtle macro natural weathering variation along trunk height & circumference
	float macro_n = gnoise(vec2(v_world_pos.x * 0.7 + v_world_pos.z * 0.7, v_local_pos.y * 0.55)) * 0.5 + 0.5;
	float cavity = smoothstep(0.12, 0.72, photo_h);

	vec3 col = photo_alb;
	vec3 nmap_out = photo_norm;
	float height_out = photo_h;
	float rough_out = mix(0.76, 0.97, clamp(photo_rgh * 0.65 + (1.0 - cavity) * 0.35, 0.0, 1.0));
	float bump_scale = bark_bump_depth;

	if (species_mode == 1) {
		// ------------------------------------------------------------------
		// WEATHERED MOUNTAIN ASPEN / BIRCH (GSPro 6:35 Right Trunk)
		// Natural warm ash-taupe upper bark with organic weathered grey-brown
		// blotches, horizontal lenticel dashes/scars, and craggy dark fissured
		// lower trunk base (0..2.4m) using real photographic bark texture!
		// ------------------------------------------------------------------
		float photo_luma = dot(photo_alb, vec3(0.299, 0.587, 0.114));
		float paper_grain = clamp(0.84 + (photo_luma - 0.35) * 0.55, 0.72, 1.14);

		// Organic dark weathered patches & horizontal lenticels (irregular, never stripes)
		float mottle_n = gnoise(vec2(UV.x * 3.5 + v_tree_seed * 5.0, UV.y * 2.2)) * 0.6 +
		                 gnoise(vec2(UV.x * 8.5, UV.y * 5.5 + v_tree_seed * 9.0)) * 0.4;
		float mottle_m = smoothstep(0.15, 0.68, mottle_n * 0.5 + 0.5);

		float lent_warp = gnoise(vec2(UV.x * 2.4, UV.y * 4.0)) * 0.35;
		float lent_raw = gnoise(vec2(UV.x * 4.5 + v_tree_seed * 7.0, (UV.y + lent_warp) * 24.0));
		float lent_break = smoothstep(-0.1, 0.45, gnoise(vec2(UV.x * 9.0, UV.y * 6.5)));
		float lenticel = smoothstep(0.48, 0.78, lent_raw) * lent_break;

		// Occasional dark knot eye scars where old lower branches dropped off
		float knot_n = gnoise(vec2(UV.x * 3.2 + v_tree_seed * 11.0, UV.y * 2.8));
		float knot_m = smoothstep(0.62, 0.84, knot_n) * smoothstep(0.30, 0.75, photo_h);

		vec3 upper_aspen = mix(aspen_upper_col * 0.90, aspen_upper_col * 1.06, macro_n) * paper_grain;
		upper_aspen = mix(upper_aspen, aspen_mottle_col * paper_grain, mottle_m * 0.42);
		upper_aspen = mix(upper_aspen, fissure_tint * 1.15, clamp(lenticel * 0.62 + knot_m * 0.72, 0.0, 0.85));

		// Rough craggy dark charcoal-taupe bark on lower 0..2.3m (authentic mature aspen base!)
		float base_jit = gnoise(vec2(UV.x * 4.0 + v_tree_seed * 3.0, UV.y * 1.2)) * 0.55;
		float lower_crag = 1.0 - smoothstep(0.55, 2.35, v_local_pos.y + base_jit);
		float crag_blend = clamp(lower_crag * (0.65 + (1.0 - cavity) * 0.55), 0.0, 1.0);

		vec3 lower_bark = mix(fissure_tint, photo_alb * vec3(0.92, 0.90, 0.86), cavity * 0.82 + 0.18);
		col = mix(upper_aspen, lower_bark, crag_blend) * micro_luma;

		// Blend normal map: subtle papery relief on upper trunk, deep craggy normal at base
		vec3 flat_n = vec3(0.5, 0.5, 1.0);
		vec3 papery_n = mix(flat_n, photo_norm, 0.34);
		nmap_out = mix(papery_n, photo_norm, crag_blend);
		height_out = mix(0.76 - lenticel * 0.25 - knot_m * 0.30, photo_h, crag_blend);
		rough_out = mix(0.84, rough_out, crag_blend);
		bump_scale = mix(0.75, bark_bump_depth, crag_blend);
	} else if (species_mode == 0) {
		// ------------------------------------------------------------------
		// WEATHERED DOUGLAS-FIR / PINE BARK (GSPro 6:35 Left Trunk)
		// Authentic muted dark umber-brown photo bark, deep charcoal crevices,
		// subtly weathered grey-brown outer scales & faint warm inner seams
		// (NEVER bright cartoon orange!)
		// ------------------------------------------------------------------
		// Subtle warm-umber vs cool-weathered-ash per-tree bark diversity
		vec3 sp_tint = mix(bark_tint * vec3(0.88, 0.88, 0.90), bark_tint * vec3(1.06, 0.98, 0.92), fract(v_tree_seed * 13.7));
		vec3 plate_col = photo_alb * sp_tint * mix(0.86, 1.12, macro_n);
		// Sun-weathered dusty grey-umber outer bark flakes on raised plate tops
		float outer_flake = smoothstep(0.64, 0.92, photo_h);
		vec3 dusty_scale = vec3(dot(plate_col, vec3(0.35, 0.45, 0.20))) * vec3(1.12, 1.04, 0.95);
		plate_col = mix(plate_col, dusty_scale, outer_flake * 0.28);
		// Deep shadowed charcoal-brown bark fissures
		col = mix(fissure_tint, plate_col, smoothstep(0.06, 0.58, photo_h)) * micro_luma;
	} else {
		// ------------------------------------------------------------------
		// CRAGGY WOODLAND OAK / HARDWOOD BARK
		// Photo-scanned deeply furrowed grey-brown bark with natural per-tree
		// warm-umber / cool-slate variation & subtle crustose lichen flecks
		// ------------------------------------------------------------------
		vec3 hw_tint = mix(bark_tint * vec3(0.84, 0.84, 0.86), bark_tint * vec3(1.05, 0.98, 0.88), fract(v_tree_seed * 19.3));
		vec3 plate_col = photo_alb * hw_tint * mix(0.85, 1.13, macro_n);
		col = mix(fissure_tint, plate_col, smoothstep(0.08, 0.62, photo_h)) * micro_luma;
	}

	// Subtle pale grey-green woodland lichen flecks on weathered north/shaded bark plates
	float lichen_n = gnoise(vec2(UV.x * 7.5 + v_tree_seed * 11.0, UV.y * 5.0)) * 0.5 + 0.5;
	float shade_side = smoothstep(-0.2, 0.6, -v_world_norm.x * 0.6 - v_world_norm.z * 0.8);
	float lichen_m = smoothstep(0.70, 0.88, lichen_n) * smoothstep(0.45, 0.80, height_out) * shade_side * smoothstep(0.8, 3.0, v_local_pos.y);
	col = mix(col, lichen_col * (0.75 + 0.35 * height_out), lichen_m * 0.34);

	// Damp dark moss & soil root-collar grounding settling realistically into lower bark crevices (0..0.95m)
	float root_raw = 1.0 - smoothstep(-0.08, 0.95, v_local_pos.y + gnoise(v_world_pos.xz * 3.5) * 0.22);
	float root_crevice = clamp(root_raw * (0.55 + (1.0 - height_out) * 0.70), 0.0, 1.0);
	col = mix(col, moss_root_col * (0.65 + 0.45 * height_out), root_crevice * 0.52);
	float root_ao = mix(1.0, 0.46, root_raw);

	// Subtle dark branch-collar occlusion & gentle vertical height shading
	float tree_val = 0.88 + 0.22 * fract(v_tree_seed * 23.17);
	col *= tree_val;

	// Synchronized drifting cloud shadow
	vec2 cloud_uv = v_world_pos.xz * 0.0065 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	col *= mix(1.0, 0.87, smoothstep(0.08, 0.58, cloud_n));

	// Cool alpine aerial perspective haze on distant trunks
	float aerial = smoothstep(240.0, 680.0, v_cam_dist) * 0.32;
	col = mix(col, aerial_haze_color, aerial);

	ALBEDO = clamp(col, 0.0, 1.0);
	NORMAL_MAP = nmap_out;
	NORMAL_MAP_DEPTH = bump_scale * (1.0 - smoothstep(28.0, 110.0, v_cam_dist) * 0.60);
	ROUGHNESS = clamp(max(rough_out, roughness_base * 0.85), 0.72, 0.98);
	SPECULAR = 0.06;
	AO = clamp(mix(0.46, 1.0, height_out) * root_ao, 0.30, 1.0);
	AO_LIGHT_AFFECT = 0.55;
}
