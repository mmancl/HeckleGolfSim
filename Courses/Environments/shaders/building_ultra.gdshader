shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Triplanar Architectural Building Shader
// Upgrades ALL OSM Clubhouses, Residential Houses & Office/Commercial Buildings:
//   - Real CC0 photo-scanned PBR maps (brick, stone, clapboard wood siding,
//     stucco, architectural slate/shingle roofs, clay tile, precast concrete)
//   - Physically-calibrated deep architectural glass with Fresnel sky + cloud
//     + landscape reflections, subtle pane wobble, recessed room parallax,
//     and dusk interior glow
//   - Distinct per-building residential archetypes (heritage brick, painted
//     clapboard, craftsman stone/sage, slate blue, cedar, warm stucco)
//   - Dedicated commercial & office building styling (precast concrete panels,
//     anodized metal curtain-wall mullions, brick/limestone office facades,
//     dark ballasted flat roofs & louvered rooftop HVAC)
//   - Works on both newly generated UV2-tagged meshes AND already-cached courses
// ============================================================================

uniform vec3 sky_refl_zenith  : source_color = vec3(0.24, 0.44, 0.76);
uniform vec3 sky_refl_horizon : source_color = vec3(0.62, 0.74, 0.88);
uniform vec3 warm_interior_col : source_color = vec3(0.96, 0.76, 0.42);
uniform int override_mat_id = 0;

// Optional CC0 Photo-Scanned Architectural PBR Sets (bound by MobilePerformance)
uniform bool has_arch_pack = false;
uniform sampler2D tex_brick      : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_brick   : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_brick      : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D tex_stone      : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_stone   : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_stone      : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D tex_siding     : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_siding  : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_siding     : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D tex_stucco     : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_stucco  : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_stucco     : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D tex_roof       : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_roof    : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_roof       : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D tex_clay_roof    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_clay_roof : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_clay_roof    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D tex_concrete   : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_concrete: hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_concrete   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

// Per-building instance metadata (works even when world-baked meshes have MODEL_MATRIX origin = 0)
instance uniform float inst_bld_seed = -1.0;
instance uniform float inst_bld_kind = 0.0; // 0=auto, 1=house, 2=office/commercial, 3=clubhouse, 4=hilltop
instance uniform vec3 inst_bld_center = vec3(0.0);
instance uniform vec3 inst_bld_size = vec3(12.0, 6.0, 12.0);

// Phase 4: Synchronized world-space cloud shadows & rain wetness
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;
global uniform float ultra_dusk_factor;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_norm;
varying vec4 v_vert_col;
varying vec2 v_mat_uv2;
varying float v_cam_dist;
varying float v_bld_seed;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
}

float hash1(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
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

vec3 srgb_to_lin(vec3 c) {
	return pow(clamp(c, vec3(0.0), vec3(1.0)), vec3(2.2));
}

// Rebalance legacy sRGB-authored vertex colors into calibrated linear PBR values
vec3 decode_legacy_color(vec3 vc) {
	return pow(clamp(vc, vec3(0.0), vec3(1.0)), vec3(2.05));
}

// Apply tangent-space normal perturbation directly onto world normal (works even on meshes without UV/tangents)
vec3 perturb_world_normal(vec3 wn, vec3 t_axis, vec3 b_axis, vec3 ts_norm, float strength) {
	vec3 n_off = vec3(ts_norm.x * strength, ts_norm.y * strength, max(ts_norm.z, 0.15));
	return normalize(wn * n_off.z + t_axis * n_off.x + b_axis * n_off.y);
}

// Realistic 10-home suburban architectural cladding palette (linear PBR albedos + style weights)
// Style: 0 = brick, 1 = painted clapboard siding, 2 = stucco, 3 = stained cedar
void pick_house_archetype(float seed, out int arch_mat, out vec3 base_tint) {
	if (seed < 0.16) {
		arch_mat = 0; // Heritage terracotta clay brick
		base_tint = vec3(0.30, 0.125, 0.080);
	} else if (seed < 0.24) {
		arch_mat = 0; // Warm tumbled sandstone brick
		base_tint = vec3(0.32, 0.20, 0.135);
	} else if (seed < 0.37) {
		arch_mat = 1; // Warm alabaster / ivory clapboard siding
		base_tint = vec3(0.50, 0.46, 0.40);
	} else if (seed < 0.49) {
		arch_mat = 1; // Craftsman sage green siding
		base_tint = vec3(0.22, 0.28, 0.21);
	} else if (seed < 0.60) {
		arch_mat = 1; // Architectural coastal grey-blue siding
		base_tint = vec3(0.24, 0.27, 0.31);
	} else if (seed < 0.72) {
		arch_mat = 1; // Warm greige / driftwood taupe
		base_tint = vec3(0.36, 0.32, 0.27);
	} else if (seed < 0.80) {
		arch_mat = 1; // Architectural pewter grey
		base_tint = vec3(0.25, 0.27, 0.29);
	} else if (seed < 0.88) {
		arch_mat = 2; // Warm linen stucco
		base_tint = vec3(0.46, 0.41, 0.34);
	} else if (seed < 0.94) {
		arch_mat = 3; // Natural stained cedar lap siding
		base_tint = vec3(0.28, 0.17, 0.10);
	} else {
		arch_mat = 2; // Warm sandstone stucco
		base_tint = vec3(0.38, 0.33, 0.26);
	}
}

vec3 pick_house_roof_tint(float seed) {
	float r = fract(seed * 7.13 + 0.19);
	if (r < 0.28) return vec3(0.105, 0.108, 0.114); // Neutral charcoal slate
	if (r < 0.54) return vec3(0.145, 0.142, 0.138); // Pewter gray architectural shingle
	if (r < 0.78) return vec3(0.135, 0.110, 0.088); // Warm driftwood barkwood
	if (r < 0.90) return vec3(0.118, 0.122, 0.128); // Cool graphite shingle
	return vec3(0.165, 0.132, 0.095);               // Aged cedar shake
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vert_col = COLOR;
	v_mat_uv2 = UV2;
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
	vec3 obj_o = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_bld_seed = hash1(floor(obj_o.xz * 0.5));
}

void fragment() {
	// OsmMapLoader/SurfaceTool authors explicit outward normals via _outRef on every face even when triangles use CW/CCW CullDisabled.
	// Never flip v_world_norm on !FRONT_FACING, or outward roof/wall normals invert inward/underground.
	vec3 wn = normalize(v_world_norm);
	vec3 wp = v_world_pos;
	vec3 vc = v_vert_col.rgb;
	float luma = dot(vc, vec3(0.2126, 0.7152, 0.0722));
	float detail_fade = 1.0 - smoothstep(30.0, 165.0, v_cam_dist);

	float b_seed = (inst_bld_seed >= 0.0) ? clamp(inst_bld_seed, 0.0, 0.9999) : v_bld_seed;
	int b_kind = int(round(inst_bld_kind)); // 0=auto, 1=house, 2=office/commercial, 3=clubhouse, 4=hilltop
	vec3 b_center = inst_bld_center;
	vec3 b_size = max(inst_bld_size, vec3(2.0));

	// True angle-independent triplanar wall & roof tangent bases (zero stretch on rotated buildings)
	vec3 horiz_n = normalize(vec3(wn.x, 0.0, wn.z) + vec3(1e-5, 0.0, 0.0));
	vec3 wall_tan = vec3(-horiz_n.z, 0.0, horiz_n.x);
	vec3 wall_bitan = vec3(0.0, 1.0, 0.0);
	vec3 rel_wp = wp - b_center;
	vec2 wall_uv = vec2(dot(wp, wall_tan), wp.y);
	vec2 local_wall_uv = vec2(dot(rel_wp, wall_tan), rel_wp.y);

	vec3 roof_tan = length(wn.xz) > 0.05 ? normalize(vec3(-wn.z, 0.0, wn.x)) : vec3(1.0, 0.0, 0.0);
	vec3 roof_bitan = normalize(cross(wn, roof_tan));
	if (roof_bitan.y < 0.0) {
		roof_bitan = -roof_bitan;
		roof_tan = -roof_tan;
	}
	vec2 roof_uv = vec2(dot(wp, roof_tan), dot(wp, roof_bitan));

	// Explicit material ID via UV2.x (authored by OsmMapLoader.cs):
	//   0 = legacy/unset -> calibrated fallback heuristic
	//   1 = roof_slate, 2 = roof_shingle, 3 = brick, 4 = stone,
	//   5 = timber_siding, 6 = stucco, 7 = trim, 8 = copper,
	//   9 = window_glass, 10 = shutter, 11 = roof_metal / spandrel,
	//   12 = garage_door, 13 = entry_door, 14 = flat_roof_membrane
	int mat_id = (override_mat_id > 0) ? override_mat_id : int(round(v_mat_uv2.x * 16.0));
	bool has_explicit_id = (mat_id >= 1 && mat_id <= 14);

	bool is_vertical = abs(wn.y) < 0.35;
	bool is_flat_top = wn.y > 0.90;
	bool is_roof_slope = (wn.y > 0.34) && !(is_flat_top && (b_kind == 2 || (has_explicit_id && mat_id == 14)));

	// Tight legacy classification: prevents turning navy shutters into glass or brick office walls into cobblestone
	bool is_glass = has_explicit_id
		? (mat_id == 9)
		: (is_vertical && (vc.b > vc.r * 1.42) && (vc.b > vc.g * 1.16) && (vc.b >= 0.27) && (luma < 0.30));
	bool is_copper_roof = has_explicit_id
		? (mat_id == 8)
		: (is_roof_slope && (vc.g > vc.r + 0.04) && (vc.b > vc.r + 0.03));
	bool is_shutter = has_explicit_id
		? (mat_id == 10)
		: (is_vertical && !is_glass && (b_kind != 2) && (luma < 0.24) && (vc.r < 0.32) && (vc.b < 0.27));
	bool is_trim = has_explicit_id
		? (mat_id == 7)
		: ((luma > 0.65) && (abs(vc.r - vc.b) < 0.09));
	bool is_brick = has_explicit_id
		? (mat_id == 3)
		: (is_vertical && !is_glass && !is_shutter && (vc.r > vc.g * 1.15) && (vc.r > vc.b * 1.28));
	bool is_stone = has_explicit_id
		? (mat_id == 4)
		: (is_vertical && !is_glass && !is_shutter && !is_brick && (
			((b_kind == 1 || b_kind == 0) && abs(vc.r - vc.b) < 0.035 && luma >= 0.29 && luma <= 0.38) ||
			(b_kind == 3 && luma >= 0.28 && luma <= 0.38 && vc.r >= vc.b * 0.96)
		));
	bool is_timber = has_explicit_id ? (mat_id == 5) : false;
	bool is_stucco = has_explicit_id ? (mat_id == 6) : false;
	bool is_roof_metal = has_explicit_id
		? (mat_id == 11)
		: (b_kind == 2 && !is_glass && !is_brick && (luma >= 0.24 && luma <= 0.42) && abs(vc.r - vc.b) < 0.05 && (is_vertical || is_flat_top));
	bool is_flat_roof = has_explicit_id
		? (mat_id == 14)
		: (is_flat_top && (b_kind == 2 || luma < 0.22));
	bool is_garage_door = has_explicit_id ? (mat_id == 12) : false;
	bool is_entry_door = has_explicit_id ? (mat_id == 13) : false;
	if (has_explicit_id && (mat_id == 1 || mat_id == 2)) {
		is_roof_slope = true;
		is_flat_roof = false;
	}

	// Calibrated linear color: new OsmMapLoader & hilltop builders write calibrated linear PBR when has_explicit_id;
	// legacy cached courses store sRGB-like floats in COLOR.
	vec3 vc_lin = has_explicit_id ? clamp(vc, vec3(0.0), vec3(1.0)) : decode_legacy_color(vc);

	vec3 col = vc_lin;
	float rough = 0.84;
	float metal = 0.0;
	float spec = 0.16;
	float ao = 1.0;
	vec3 world_n = wn;
	vec3 emissive = vec3(0.0);

	if (is_glass) {
		// 1. ARCHITECTURAL DEEP REFLECTIVE GLASS + REALISTIC SKY/LANDSCAPE FRESNEL + PARALLAX INTERIOR
		vec3 v_dir = normalize(INV_VIEW_MATRIX[3].xyz - wp);
		float is_office = (b_kind == 2) ? 1.0 : 0.0;
		vec2 pane_scale = mix(vec2(1.20, 0.72), vec2(0.82, 0.54), is_office);
		vec2 pane_id = floor(local_wall_uv * pane_scale);
		float pane_rnd = hash1(pane_id + vec2(b_seed * 23.0, 5.7));
		// Subtle glass pane waviness so adjacent office/home panes catch sky & clouds naturally
		vec3 glass_wn = normalize(wn + wall_tan * ((pane_rnd - 0.5) * 0.022) + wall_bitan * ((hash1(pane_id + 11.3) - 0.5) * 0.015));
		float ndotv = clamp(dot(glass_wn, v_dir), 0.0, 1.0);
		// True physical glass F0 (~0.045), rising crisply at grazing angles
		float fresnel = clamp(0.045 + 0.78 * pow(1.0 - ndotv, 4.0), 0.0, 0.90);

		vec3 refl_dir = reflect(-v_dir, glass_wn);
		float cloud_refl = smoothstep(0.18, 0.68, gnoise(refl_dir.xz * 2.4 + vec2(TIME * 0.008)) * 0.5 + 0.5);
		vec3 sky_horizon = vec3(0.26, 0.36, 0.48);
		vec3 sky_zenith = vec3(0.08, 0.18, 0.40);
		vec3 sky_up = mix(sky_horizon, sky_zenith, clamp(refl_dir.y * 1.4, 0.0, 1.0));
		sky_up = mix(sky_up, vec3(0.66, 0.71, 0.76), cloud_refl * 0.45);
		vec3 distant_horizon = mix(vec3(0.036, 0.046, 0.052), vec3(0.11, 0.15, 0.19), clamp(1.0 + refl_dir.y * 2.2, 0.0, 1.0));
		vec3 env_refl = mix(distant_horizon, sky_up, smoothstep(-0.26, 0.08, refl_dir.y));

		// 3D tangent-space room box raycast behind window plane
		vec3 w_up = vec3(0.0, 1.0, 0.0);
		vec3 w_tan = normalize(cross(w_up, wn) + vec3(0.0001, 0.0, 0.0));
		vec3 view_room = vec3(dot(-v_dir, w_tan), dot(-v_dir, w_up), dot(-v_dir, wn));
		vec2 room_scale = mix(vec2(0.32, 0.36), vec2(0.28, 0.28), is_office);
		vec2 room_uv = fract(local_wall_uv * room_scale);
		vec2 room_cell = floor(local_wall_uv * room_scale);
		float room_seed = hash1(room_cell + vec2(floor(b_seed * 31.0), 3.1));

		vec3 r_pos = vec3(room_uv.x * 2.0 - 1.0, room_uv.y * 2.0 - 1.0, 1.0);
		vec3 r_dir = normalize(vec3(view_room.x, view_room.y, min(view_room.z, -0.05)));
		vec3 t_side = (sign(r_dir) - r_pos) / (r_dir + vec3(1e-5));
		float t_back = (-1.0 - r_pos.z) / min(r_dir.z, -0.05);
		float t_hit = min(min(max(t_side.x, 0.0), max(t_side.y, 0.0)), max(t_back, 0.0));
		vec3 hit_p = r_pos + r_dir * t_hit;

		bool hit_ceil = (hit_p.y > 0.92);
		bool hit_floor = (hit_p.y < -0.92);
		vec3 wall_tint = mix(vec3(0.045, 0.042, 0.038), vec3(0.085, 0.075, 0.062), hash1(room_cell + vec2(5.2, 9.7)));
		vec3 room_albedo = wall_tint * (0.65 + 0.35 * (1.0 - abs(hit_p.z)));
		if (hit_floor) room_albedo = vec3(0.022, 0.020, 0.018);
		if (hit_ceil) room_albedo = vec3(0.09, 0.085, 0.078);

		float lit_prob = mix(0.06, 0.84, clamp(ultra_dusk_factor, 0.0, 1.0));
		float is_lit = smoothstep(1.0 - lit_prob - 0.10, 1.0 - lit_prob + 0.08, room_seed);
		float lamp_glow = hit_ceil ? (1.0 - smoothstep(0.08, 0.52, length(hit_p.xz))) : (0.35 + 0.45 * (1.0 - abs(hit_p.y)));
		// Subtle horizontal blinds inside upper window half on some rooms
		float has_blinds = step(0.45, room_seed);
		float blind_slats = smoothstep(0.35, 0.82, fract(local_wall_uv.y * 12.0)) * has_blinds * step(0.35, fract(local_wall_uv.y * 0.45));

		vec3 int_col = mix(vec3(0.012, 0.016, 0.022), room_albedo * 0.55, 0.65);
		vec3 lit_col = mix(warm_interior_col, vec3(0.92, 0.94, 0.98), is_office * 0.45);
		vec3 warm_room = int_col + room_albedo * lit_col * (0.45 + 1.45 * ultra_dusk_factor) * lamp_glow * is_lit;
		warm_room = mix(warm_room, vec3(0.045, 0.044, 0.040), blind_slats * 0.42 * (1.0 - ultra_dusk_factor * 0.5));

		// Aligned mullions (office curtain-wall structural mullions + horizontal transom vs residential muntin)
		float fw_x = max(fwidth(local_wall_uv.x), 0.008);
		float fw_y = max(fwidth(local_wall_uv.y), 0.008);
		float mullion = 0.0;
		if (is_office > 0.5) {
			float bay_x = abs(fract(local_wall_uv.x / 1.45 + 0.5) - 0.5) * 1.45;
			float v_mul = 1.0 - smoothstep(0.032 - fw_x, 0.052 + fw_x, bay_x);
			float bay_y = abs(fract(local_wall_uv.y / 1.65 + 0.5) - 0.5) * 1.65;
			float h_mul = (1.0 - smoothstep(0.022 - fw_y, 0.040 + fw_y, bay_y)) * 0.72;
			mullion = clamp(max(v_mul, h_mul), 0.0, 1.0);
		} else if (!has_explicit_id) {
			float bay_x = abs(fract(local_wall_uv.x / 0.85 + 0.5) - 0.5) * 0.85;
			mullion = (1.0 - smoothstep(0.018 - fw_x, 0.032 + fw_x, bay_x)) * 0.75;
		}

		// Subtle horizontal ceiling slab bands inside office glass + true dark architectural glass tint
		float slab_band = is_office * smoothstep(0.84, 0.96, abs(fract(wp.y / 3.65) - 0.5) * 2.0) * 0.42;
		vec3 glass_tint = mix(vec3(0.014, 0.018, 0.024), vec3(0.012, 0.020, 0.030), is_office);
		vec3 glass_albedo = mix(glass_tint + warm_room * 0.28, env_refl * 0.26, fresnel * 0.55) * (1.0 - slab_band);
		vec3 mullion_col = mix(vec3(0.36, 0.34, 0.31), vec3(0.055, 0.058, 0.064), is_office > 0.5 ? 1.0 : step(0.45, b_seed));

		col = mix(glass_albedo, mullion_col, mullion);
		rough = mix(0.045, 0.42, mullion);
		metal = mix(0.14, 0.62 * is_office, mullion);
		spec = mix(0.95, 0.45, mullion);
		ao = mix(0.90, 0.75, mullion);
		// Emissive only for warm lit interiors (reduces fake glow on shadowed windows)
		float dusk_em = mix(0.015, 0.95, clamp(ultra_dusk_factor, 0.0, 1.0));
		emissive = (lit_col * dusk_em * lamp_glow * is_lit * 0.62) * (1.0 - mullion) * (1.0 - slab_band * 0.8);
		world_n = glass_wn;
	} else if (is_copper_roof) {
		// 2. WEATHERED PATINA COPPER CLUBHOUSE CUPOLA ROOF
		float seam = 1.0 - smoothstep(0.025, 0.065, abs(fract(roof_uv.x * 2.4) - 0.5));
		float patina = gnoise(roof_uv * 1.8) * 0.5 + 0.5;
		vec3 cop_base = mix(vec3(0.055, 0.14, 0.11), vec3(0.10, 0.22, 0.17), patina);
		col = cop_base * (1.0 - seam * 0.22);
		rough = mix(0.38, 0.58, patina);
		metal = 0.46;
		spec = 0.60;
		world_n = perturb_world_normal(wn, roof_tan, roof_bitan, vec3(seam * 0.38, 0.0, 1.0), 0.7);
	} else if (is_flat_roof) {
		// 3. COMMERCIAL EPDM / BALLASTED GRAVEL FLAT ROOF MEMBRANE
		vec2 ruv = wp.xz / 3.2;
		float grit = gnoise(wp.xz * 6.5) * 0.5 + gnoise(wp.xz * 18.0) * 0.5;
		vec3 membrane = vec3(0.052, 0.055, 0.060);
		if (has_arch_pack) {
			vec3 c_alb = texture(tex_concrete, ruv).rgb;
			float c_luma = dot(c_alb, vec3(0.2126, 0.7152, 0.0722));
			membrane *= clamp(c_luma / 0.13, 0.72, 1.28);
			vec3 n_ts = texture(normal_concrete, ruv).xyz * 2.0 - 1.0;
			world_n = perturb_world_normal(wn, vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), n_ts, 0.45 * detail_fade);
		}
		float puddle_patch = gnoise(wp.xz * 0.22) * 0.5 + 0.5;
		col = membrane * mix(0.86, 1.10, puddle_patch) * (1.0 + grit * 0.06);
		rough = 0.92;
		spec = 0.08;
		ao = mix(0.82, 1.0, puddle_patch);
	} else if (is_roof_metal) {
		// 4. ANODIZED ARCHITECTURAL METAL COPING, CURTAIN-WALL SPANDRELS & HVAC UNITS
		float seam = 1.0 - smoothstep(0.015, 0.045, abs(fract(wall_uv.x / 1.4) - 0.5));
		float louver = is_vertical ? (sin(wp.y * 42.0) * 0.5 + 0.5) * 0.15 : 0.0;
		vec3 metal_base = has_explicit_id ? vc_lin : vec3(0.11, 0.12, 0.13);
		col = metal_base * (1.0 - seam * 0.18 - louver * 0.25);
		rough = 0.42;
		metal = 0.52;
		spec = 0.55;
		ao = 1.0 - louver * 0.35;
	} else if (is_roof_slope) {
		// 5. ARCHITECTURAL SLATE / ASPHALT SHINGLE / CLAY TILE PITCHED ROOFS
		vec3 roof_tint = (has_explicit_id && b_kind != 4) ? vc_lin : pick_house_roof_tint(b_seed);
		if (b_kind == 3 && !has_explicit_id) {
			roof_tint = vec3(0.036, 0.040, 0.048); // Deep clubhouse slate
		}
		vec2 ruv = roof_uv / 2.25;
		if (has_arch_pack) {
			vec3 s_alb = texture(tex_roof, ruv).rgb;
			vec3 s_nrm = texture(normal_roof, ruv).xyz * 2.0 - 1.0;
			vec3 s_orm = texture(orm_roof, ruv).rgb;
			float s_luma = dot(s_alb, vec3(0.2126, 0.7152, 0.0722));
			float s_detail = clamp(s_luma / 0.24, 0.70, 1.38);
			float moss_var = gnoise(wp.xz * 0.32) * 0.5 + 0.5;
			col = roof_tint * s_detail * mix(0.92, 1.14, moss_var);
			// Subtle organic shingle hue variance without washing to tan
			col = mix(col, col * vec3(0.95, 1.02, 0.90), smoothstep(0.65, 0.95, moss_var) * 0.18);
			rough = clamp(max(s_orm.g, 0.80), 0.78, 0.96);
			ao = clamp(mix(0.68, 1.0, s_orm.r), 0.58, 1.0);
			world_n = perturb_world_normal(wn, roof_tan, roof_bitan, s_nrm, 0.95 * detail_fade);
		} else {
			float course_h = 0.24;
			float row_idx = floor(roof_uv.y / course_h);
			float row_f = fract(roof_uv.y / course_h);
			float tab_x = roof_uv.x * 2.4 + mod(row_idx, 2.0) * 0.5;
			float tab_id = floor(tab_x);
			float tab_f = fract(tab_x);
			float shingle_var = hash1(vec2(tab_id, row_idx));
			float course_shadow = smoothstep(0.0, 0.20, row_f);
			float tab_gap = smoothstep(0.02, 0.07, min(tab_f, 1.0 - tab_f));
			col = roof_tint * mix(0.76, 1.22, shingle_var) * mix(0.60, 1.0, course_shadow) * mix(0.74, 1.0, tab_gap);
			rough = 0.88;
			ao = clamp(0.70 + 0.30 * course_shadow * tab_gap, 0.58, 1.0);
			world_n = perturb_world_normal(wn, roof_tan, roof_bitan, vec3((1.0 - tab_gap) * 0.35, (row_f - 0.5) * 0.65, 1.0), 0.85 * detail_fade);
		}
		spec = 0.12;
	} else if (is_stone) {
		// 6. PHOTO-SCANNED COURSED STONE MASONRY (Foundations & Craftsman Wainscoting)
		vec2 suv = wall_uv / 1.85;
		if (has_arch_pack) {
			vec3 st_alb = texture(tex_stone, suv).rgb;
			vec3 st_nrm = texture(normal_stone, suv).xyz * 2.0 - 1.0;
			vec3 st_orm = texture(orm_stone, suv).rgb;
			vec3 tint_stone = has_explicit_id ? mix(vec3(1.15), vc_lin * 2.8, 0.35) : vec3(1.02, 0.98, 0.92);
			col = st_alb * tint_stone;
			rough = clamp(max(st_orm.g, 0.80), 0.78, 0.96);
			ao = clamp(mix(0.66, 1.0, st_orm.r), 0.60, 1.0);
			world_n = perturb_world_normal(wn, wall_tan, wall_bitan, st_nrm, 1.0 * detail_fade);
		} else {
			float row_id = floor(wall_uv.y * 3.8);
			float row_f = fract(wall_uv.y * 3.8);
			float block_x = wall_uv.x * 1.55 + hash1(vec2(row_id, 13.7)) * 2.0;
			float block_f = fract(block_x);
			float stone_m = smoothstep(0.03, 0.08, min(block_f, 1.0 - block_f)) * smoothstep(0.05, 0.12, min(row_f, 1.0 - row_f));
			float b_seed_st = hash1(vec2(floor(block_x), row_id));
			vec3 base_st = vec3(0.20, 0.19, 0.175) * mix(vec3(0.84, 0.82, 0.78), vec3(1.18, 1.12, 1.04), b_seed_st);
			col = mix(vec3(0.11, 0.105, 0.098), base_st, stone_m);
			rough = 0.88;
			ao = mix(0.62, 1.0, stone_m);
		}
		spec = 0.14;
	} else if (is_brick) {
		// 7. PHOTO-SCANNED ARCHITECTURAL BRICK MASONRY (Normalized around brick linear luma so clay colors read richly)
		vec2 buv = wall_uv / 1.35;
		vec3 brick_base = (has_explicit_id && b_kind != 4)
			? clamp(vc_lin, vec3(0.24, 0.11, 0.075), vec3(0.45, 0.35, 0.28))
			: vec3(0.29, 0.125, 0.080);
		if (b_kind == 2 && !has_explicit_id) {
			brick_base = mix(vec3(0.30, 0.125, 0.078), vec3(0.25, 0.15, 0.10), fract(b_seed * 3.7));
		}
		if (has_arch_pack) {
			vec3 br_alb = texture(tex_brick, buv).rgb;
			vec3 br_nrm = texture(normal_brick, buv).xyz * 2.0 - 1.0;
			vec3 br_orm = texture(orm_brick, buv).rgb;
			float br_luma = dot(br_alb, vec3(0.2126, 0.7152, 0.0722));
			vec3 br_rel = clamp(br_alb / max(br_luma, 0.025), vec3(0.70), vec3(1.38)) * clamp(br_luma / 0.085, 0.42, 2.05);
			col = brick_base * br_rel;
			rough = clamp(max(br_orm.g, 0.80), 0.76, 0.95);
			ao = clamp(mix(0.70, 1.0, br_orm.r), 0.62, 1.0);
			world_n = perturb_world_normal(wn, wall_tan, wall_bitan, br_nrm, 1.0 * detail_fade);
		} else {
			float row_id = floor(wall_uv.y * 13.0);
			float row_f = fract(wall_uv.y * 13.0);
			float bx = wall_uv.x * 4.5 + mod(row_id, 2.0) * 0.5;
			float mortar = smoothstep(0.06, 0.14, min(row_f, 1.0 - row_f)) * smoothstep(0.04, 0.10, min(fract(bx), 1.0 - fract(bx)));
			float b_var = hash1(vec2(floor(bx), row_id));
			col = mix(vec3(0.24, 0.22, 0.19), brick_base * mix(0.78, 1.22, b_var), mortar);
			rough = 0.88;
			ao = mix(0.68, 1.0, mortar);
		}
		spec = 0.12;
	} else if (is_shutter) {
		// 8. LOUVERED ARCHITECTURAL SHUTTERS (Rich dark painted millwork)
		float slat = sin(wall_uv.y * 78.0) * 0.5 + 0.5;
		vec3 sh_col = has_explicit_id ? vc_lin : mix(vec3(0.025, 0.040, 0.065), vec3(0.025, 0.048, 0.032), step(0.35, fract(b_seed * 3.1)));
		if (!has_explicit_id && vc.r > vc.g * 1.4) {
			sh_col = vec3(0.065, 0.020, 0.022); // Burgundy
		} else if (!has_explicit_id && abs(vc.r - vc.b) < 0.02) {
			sh_col = vec3(0.028, 0.030, 0.034); // Charcoal
		}
		col = sh_col * mix(0.76, 1.15, slat);
		rough = 0.54;
		spec = 0.22;
		ao = mix(0.72, 1.0, slat);
		world_n = perturb_world_normal(wn, wall_tan, wall_bitan, vec3(0.0, (slat - 0.5) * 0.65, 1.0), 0.75 * detail_fade);
	} else if (is_garage_door) {
		// 9. PANELED RESIDENTIAL GARAGE DOOR
		float sec_f = fract(wall_uv.y / 0.54);
		float sec_groove = smoothstep(0.02, 0.08, min(sec_f, 1.0 - sec_f));
		float col_f = fract(local_wall_uv.x / 0.62);
		float panel_frame = smoothstep(0.06, 0.14, min(col_f, 1.0 - col_f)) * smoothstep(0.10, 0.20, min(sec_f, 1.0 - sec_f));
		col = vc_lin * mix(0.76, 1.02, sec_groove) * mix(0.92, 1.03, panel_frame);
		rough = 0.52;
		spec = 0.26;
		ao = mix(0.72, 1.0, sec_groove);
		world_n = perturb_world_normal(wn, wall_tan, wall_bitan, vec3(0.0, (sec_f - 0.5) * 0.35, 1.0), 0.6 * detail_fade);
	} else if (is_entry_door) {
		// 10. FRONT ENTRY DOOR
		float rail = smoothstep(0.08, 0.18, abs(fract(wall_uv.y * 0.9) - 0.5));
		col = vc_lin * mix(0.84, 1.05, rail);
		rough = 0.42;
		spec = 0.34;
	} else if (is_trim) {
		// 11. ARCHITECTURAL TRIM, FASCIA & WINDOW CASING (Never blinding snow white!)
		float paint_n = gnoise(wall_uv * 12.0) * 0.03;
		vec3 trim_col = has_explicit_id ? vc_lin : vec3(0.45, 0.43, 0.39);
		if (b_kind == 2 && !has_explicit_id) {
			trim_col = vec3(0.24, 0.24, 0.23); // Refined commercial cornice
		}
		col = trim_col * (0.98 + paint_n);
		rough = 0.48;
		spec = 0.28;
	} else if (b_kind == 2) {
		// 12. COMMERCIAL & OFFICE BUILDING FACADES (Architectural Precast, Brick, or Brushed Metal Composite)
		float comm_style = fract(b_seed * 5.37);
		if (comm_style < 0.36 && !is_stucco && !is_timber) {
			// Heritage Commercial Brick + Limestone Floor Belt-Courses
			float floor_f = fract((wp.y - b_center.y + b_size.y * 0.5) / 3.65);
			bool is_belt_course = (floor_f < 0.09 || floor_f > 0.94);
			if (is_belt_course) {
				vec2 cuv = wall_uv / 2.2;
				vec3 c_n = has_arch_pack ? texture(normal_concrete, cuv).xyz * 2.0 - 1.0 : vec3(0.0, 0.0, 1.0);
				col = vec3(0.36, 0.33, 0.28);
				rough = 0.78;
				world_n = perturb_world_normal(wn, wall_tan, wall_bitan, c_n, 0.55 * detail_fade);
			} else {
				vec2 buv = wall_uv / 1.45;
				vec3 office_br = mix(vec3(0.28, 0.125, 0.082), vec3(0.24, 0.145, 0.098), fract(b_seed * 11.1));
				if (has_arch_pack) {
					vec3 br_alb = texture(tex_brick, buv).rgb;
					vec3 br_nrm = texture(normal_brick, buv).xyz * 2.0 - 1.0;
					vec3 br_orm = texture(orm_brick, buv).rgb;
					float br_luma = dot(br_alb, vec3(0.2126, 0.7152, 0.0722));
					vec3 br_rel = clamp(br_alb / max(br_luma, 0.025), vec3(0.70), vec3(1.38)) * clamp(br_luma / 0.085, 0.42, 2.05);
					col = office_br * br_rel;
					rough = clamp(max(br_orm.g, 0.80), 0.76, 0.95);
					ao = clamp(mix(0.70, 1.0, br_orm.r), 0.62, 1.0);
					world_n = perturb_world_normal(wn, wall_tan, wall_bitan, br_nrm, 0.95 * detail_fade);
				} else {
					col = office_br;
					rough = 0.86;
				}
			}
			spec = 0.14;
		} else if (comm_style < 0.76) {
			// Modern Architectural Precast Limestone / Tilt-Up Concrete Panel Grid
			vec2 panel_uv = local_wall_uv / vec2(2.1, 1.35);
			vec2 pf = fract(panel_uv);
			float fw = max(fwidth(panel_uv.x), 0.01);
			float seam_x = smoothstep(0.012, 0.028 + fw, min(pf.x, 1.0 - pf.x));
			float seam_y = smoothstep(0.015, 0.032 + fw, min(pf.y, 1.0 - pf.y));
			float panel_mask = seam_x * seam_y;
			float panel_var = hash1(floor(panel_uv) + vec2(b_seed * 13.0));
			vec3 precast_base = has_explicit_id ? vc_lin : mix(vec3(0.24, 0.23, 0.21), vec3(0.18, 0.20, 0.22), step(0.56, b_seed));
			if (has_arch_pack) {
				vec2 cuv = wall_uv / 2.8;
				vec3 c_alb = texture(tex_concrete, cuv).rgb;
				vec3 c_nrm = texture(normal_concrete, cuv).xyz * 2.0 - 1.0;
				float c_luma = dot(c_alb, vec3(0.2126, 0.7152, 0.0722));
				precast_base *= clamp(c_luma / 0.13, 0.76, 1.24);
				world_n = perturb_world_normal(wn, wall_tan, wall_bitan, c_nrm, 0.50 * detail_fade);
			}
			col = precast_base * mix(0.92, 1.06, panel_var) * mix(0.62, 1.0, panel_mask);
			rough = 0.80;
			spec = 0.16;
			ao = mix(0.65, 1.0, panel_mask);
		} else {
			// Sleek Anodized Aluminum / Composite Cladding Office
			vec2 panel_uv = local_wall_uv / vec2(1.5, 0.95);
			vec2 pf = fract(panel_uv);
			float panel_mask = smoothstep(0.015, 0.032, min(pf.x, 1.0 - pf.x)) * smoothstep(0.018, 0.036, min(pf.y, 1.0 - pf.y));
			float p_var = hash1(floor(panel_uv) + vec2(b_seed * 7.0));
			vec3 comp_base = has_explicit_id ? vc_lin : mix(vec3(0.12, 0.13, 0.15), vec3(0.22, 0.20, 0.17), step(0.86, b_seed));
			col = comp_base * mix(0.92, 1.07, p_var) * mix(0.58, 1.0, panel_mask);
			rough = 0.42;
			metal = 0.45;
			spec = 0.48;
			ao = mix(0.62, 1.0, panel_mask);
		}
	} else {
		// 13. RESIDENTIAL HOUSE & CLUBHOUSE CLADDING (Brick, Clapboard Siding, Cedar, or Stucco)
		// Preserve legacy yard/patio accents (colored umbrellas, planter foliage, dark BBQ metal) intact
		float vc_sat = max(vc.r, max(vc.g, vc.b)) - min(vc.r, min(vc.g, vc.b));
		bool is_legacy_prop_accent = !has_explicit_id && (
			vc_sat > 0.14 ||
			(vc.g > vc.r * 1.12 && vc.g > vc.b * 1.12) ||
			(wp.y < b_center.y - b_size.y * 0.44 && luma < 0.18)
		);
		if (is_legacy_prop_accent) {
			col = vc_lin;
			rough = 0.76;
			spec = 0.18;
		} else {
			int arch_mat = 1;
			vec3 arch_tint = vc_lin;
			if (!has_explicit_id && b_kind != 3) {
				pick_house_archetype(b_seed, arch_mat, arch_tint);
			} else {
				if (is_timber) arch_mat = 1;
				else if (is_stucco) arch_mat = 2;
				else arch_mat = (b_seed > 0.30) ? 1 : 2;
				arch_tint = vc_lin;
			}

			if (arch_mat == 0) {
				// Heritage Brick House
				vec2 buv = wall_uv / 1.35;
				if (has_arch_pack) {
					vec3 br_alb = texture(tex_brick, buv).rgb;
					vec3 br_nrm = texture(normal_brick, buv).xyz * 2.0 - 1.0;
					vec3 br_orm = texture(orm_brick, buv).rgb;
					float br_luma = dot(br_alb, vec3(0.2126, 0.7152, 0.0722));
					vec3 br_rel = clamp(br_alb / max(br_luma, 0.025), vec3(0.70), vec3(1.38)) * clamp(br_luma / 0.085, 0.42, 2.05);
					col = arch_tint * br_rel;
					rough = clamp(max(br_orm.g, 0.80), 0.76, 0.95);
					ao = clamp(mix(0.70, 1.0, br_orm.r), 0.62, 1.0);
					world_n = perturb_world_normal(wn, wall_tan, wall_bitan, br_nrm, 1.0 * detail_fade);
				} else {
					float row_id = floor(wall_uv.y * 13.0);
					float row_f = fract(wall_uv.y * 13.0);
					float bx = wall_uv.x * 4.5 + mod(row_id, 2.0) * 0.5;
					float mortar = smoothstep(0.06, 0.14, min(row_f, 1.0 - row_f)) * smoothstep(0.04, 0.10, min(fract(bx), 1.0 - fract(bx)));
					col = mix(vec3(0.22, 0.20, 0.18), arch_tint * mix(0.80, 1.20, hash1(vec2(floor(bx), row_id))), mortar);
					rough = 0.88;
					ao = mix(0.68, 1.0, mortar);
				}
				spec = 0.12;
			} else if (arch_mat == 1 || arch_mat == 3) {
				// Crisp Horizontal Clapboard / Hardie-Plank / Natural Cedar Lap Siding
				float course_h = 0.175;
				float lap_f = fract(wall_uv.y / course_h);
				float lap_shadow = smoothstep(0.0, 0.22, lap_f);
				vec2 suv = wall_uv / 1.95;
				if (has_arch_pack) {
					vec3 sd_alb = texture(tex_siding, suv).rgb;
					vec3 sd_nrm = texture(normal_siding, suv).xyz * 2.0 - 1.0;
					vec3 sd_orm = texture(orm_siding, suv).rgb;
					if (arch_mat == 3) {
						col = mix(sd_alb * 1.45, arch_tint, 0.42) * mix(0.82, 1.05, lap_shadow);
					} else {
						float sd_luma = dot(sd_alb, vec3(0.2126, 0.7152, 0.0722));
						float wood_mod = clamp(sd_luma / 0.036, 0.84, 1.18);
						col = arch_tint * wood_mod * mix(0.80, 1.05, lap_shadow);
					}
					rough = clamp(mix(0.66, 0.80, sd_orm.g), 0.58, 0.86);
					ao = clamp(mix(0.76, 1.0, lap_shadow) * mix(0.84, 1.0, sd_orm.r), 0.66, 1.0);
					vec3 combined_ts = normalize(vec3(sd_nrm.x * 0.45, sd_nrm.y * 0.45 + (lap_f - 0.5) * 0.75, 1.0));
					world_n = perturb_world_normal(wn, wall_tan, wall_bitan, combined_ts, 0.90 * detail_fade);
				} else {
					float wood_grain = gnoise(vec2(wall_uv.x * 12.0, wall_uv.y * 2.5)) * 0.04;
					col = arch_tint * (0.96 + wood_grain) * mix(0.78, 1.06, lap_shadow);
					rough = 0.72;
					ao = mix(0.74, 1.0, lap_shadow);
					world_n = perturb_world_normal(wn, wall_tan, wall_bitan, vec3(0.0, (lap_f - 0.5) * 0.75, 1.0), 0.85 * detail_fade);
				}
				spec = 0.18;
			} else {
				// Architectural Troweled Stucco / Limestone Plaster
				vec2 puv = wall_uv / 2.4;
				if (has_arch_pack) {
					vec3 stc_alb = texture(tex_stucco, puv).rgb;
					vec3 stc_nrm = texture(normal_stucco, puv).xyz * 2.0 - 1.0;
					vec3 stc_orm = texture(orm_stucco, puv).rgb;
					float stc_luma = dot(stc_alb, vec3(0.2126, 0.7152, 0.0722));
					float plaster_mod = clamp(stc_luma / 0.11, 0.84, 1.18);
					col = arch_tint * plaster_mod;
					rough = clamp(max(stc_orm.g, 0.82), 0.78, 0.95);
					ao = clamp(mix(0.84, 1.0, stc_orm.r), 0.72, 1.0);
					world_n = perturb_world_normal(wn, wall_tan, wall_bitan, stc_nrm, 0.75 * detail_fade);
				} else {
					float st_coarse = gnoise(wall_uv * 2.4) * 0.5 + 0.5;
					float st_fine = gnoise(wall_uv * 22.0) * 0.5 + gnoise(wall_uv * 54.0) * 0.5;
					col = arch_tint * mix(0.92, 1.05, st_coarse) * (1.0 + st_fine * 0.06 * detail_fade);
					rough = 0.86;
					ao = clamp(0.88 + st_coarse * 0.12, 0.75, 1.0);
				}
				spec = 0.12;
			}
		}
	}

	// Grounded architectural ambient occlusion & subtle weathering (base splash + story line + eave shade)
	if (is_vertical && !is_glass) {
		float h_above_base = max(wp.y - (b_center.y - b_size.y * 0.5), 0.0);
		float base_weather = mix(0.84, 1.0, smoothstep(0.0, 0.85, h_above_base));
		float story_band = 0.94 + 0.06 * smoothstep(0.0, 0.65, fract(wp.y * 0.31));
		col *= base_weather * story_band;
		ao *= mix(0.78, 1.0, smoothstep(0.0, 0.65, h_above_base));
	}

	// Phase 4 synchronized world-space cloud shadow projection + rain wetness
	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = wp.xz + c_to_sun.xz * ((ultra_cloud_altitude - wp.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	col *= mix(1.0, 0.72, wet_f) * mix(1.0, cloud_sh, 0.65);

	ALBEDO = clamp(col, vec3(0.0), vec3(0.85));
	EMISSION = emissive;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	ROUGHNESS = clamp(rough - wet_f * 0.24, 0.04, 0.98);
	METALLIC = metal;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.42;
}
