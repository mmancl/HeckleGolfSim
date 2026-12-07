shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Triplanar Architectural Building Shader
// Automatically upgrades ALL OSM Clubhouses, Houses & Commercial Buildings
// exclusively in Ultra Graphics Mode (zero course re-download required!):
//   - Sky-reflective Fresnel architectural glass with subtle warm interior depth
//     and crisp dark mullion pane grids
//   - Overlapping architectural slate/asphalt shingle courses on pitched roofs
//   - Coursed ashlar / stacked river-stone wainscoting & foundations
//   - Crisp horizontal clapboard siding, running-bond brick, or troweled stucco
//   - Metallic patina sheen on clubhouse copper cupolas & louvered shutter detail
// ============================================================================

uniform vec3 sky_refl_zenith  : source_color = vec3(0.32, 0.54, 0.82);
uniform vec3 sky_refl_horizon : source_color = vec3(0.76, 0.85, 0.94);
uniform vec3 warm_interior_col : source_color = vec3(0.95, 0.78, 0.48);

varying vec3 v_world_pos;
varying vec3 v_world_norm;
varying vec4 v_vert_col;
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

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vert_col = COLOR;
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
	vec3 obj_o = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_bld_seed = hash1(floor(obj_o.xz * 0.5));
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec3 wn = normalize(v_world_norm);
	if (!FRONT_FACING) {
		wn = -wn;
	}
	vec3 wp = v_world_pos;
	vec3 vc = v_vert_col.rgb;
	float luma = dot(vc, vec3(0.2126, 0.7152, 0.0722));
	float detail_fade = 1.0 - smoothstep(35.0, 180.0, v_cam_dist);

	// Triplanar wall coordinate (horizontal run x vertical height)
	vec2 wall_uv = abs(wn.x) > abs(wn.z) ? vec2(wp.z, wp.y) : vec2(wp.x, wp.y);
	vec2 roof_uv = wp.xz;

	// Classify architectural material automatically from OsmMapLoader's raw vertex COLOR + normal.
	// Note: OsmMapLoader writes sRGB floats directly into COLOR (VertexColorIsSrgb=false):
	//   - windowGlass = (0.18, 0.26, 0.33) -> luma=0.248, b/r=1.83, b/g=1.27
	//   - ribbonGlass = (0.15, 0.23, 0.30) -> luma=0.218, b/r=2.00, b/g=1.30
	//   - slateBlue facade = (0.42, 0.50, 0.58) -> luma=0.489, b/r=1.38, b/g=1.16
	bool is_roof_slope = wn.y > 0.34;
	bool is_vertical = abs(wn.y) < 0.35;
	bool is_glass = is_vertical && (vc.b > vc.r * 1.48) && (vc.b > vc.g * 1.16) && (luma < 0.30);
	bool is_copper_roof = is_roof_slope && (vc.g > vc.r + 0.04) && (vc.b > vc.r + 0.03);
	bool is_shutter = is_vertical && (vc.g > vc.r + 0.04) && (luma < 0.34);
	bool is_trim = luma > 0.72 && (abs(vc.r - vc.b) < 0.09);
	bool is_stone = is_vertical && !is_glass && !is_shutter && (luma >= 0.16 && luma <= 0.37) && (vc.r >= vc.b * 0.88);
	bool is_brick = is_vertical && !is_glass && !is_stone && (vc.r > vc.g * 1.18) && (vc.r > vc.b * 1.32);

	vec3 col = vc;
	float rough = 0.82;
	float metal = 0.0;
	float spec = 0.18;
	float ao = 1.0;
	vec3 nmap = vec3(0.0, 0.0, 1.0);
	vec3 emissive = vec3(0.0);

	if (is_glass) {
		// 1. SKY-REFLECTIVE ARCHITECTURAL GLASS WINDOWS WITH WARM INTERIOR DEPTH & CRISP MULLIONS
		vec3 v_dir = normalize(INV_VIEW_MATRIX[3].xyz - wp);
		float ndotv = clamp(dot(wn, v_dir), 0.0, 1.0);
		float fresnel = clamp(0.28 + 0.72 * pow(1.0 - ndotv, 2.4), 0.0, 1.0);

		vec3 refl_dir = reflect(-v_dir, wn);
		float sky_t = clamp(refl_dir.y * 1.15 + 0.25, 0.0, 1.0);
		float cloud_refl = smoothstep(0.10, 0.60, gnoise(refl_dir.xz * 3.2 + vec2(TIME * 0.01)) * 0.5 + 0.5);
		vec3 sky_col = mix(sky_refl_horizon, sky_refl_zenith, sky_t);
		sky_col = mix(sky_col, vec3(0.96, 0.98, 1.0), cloud_refl * 0.52);

		// Subtle interior room depth + warm cozy clubhouse/house interior lit windows
		vec2 pane_cell = floor(wall_uv * vec2(0.75, 0.52));
		float room_seed = hash1(pane_cell);
		float blind_slats = smoothstep(0.32, 0.85, fract(wall_uv.y * 8.5)) * step(0.42, fract(wall_uv.y * 0.52));
		vec3 interior = mix(vec3(0.05, 0.08, 0.11), warm_interior_col * 0.52, smoothstep(0.38, 0.85, room_seed) * (0.50 + 0.50 * blind_slats));

		// Crisp architectural brushed-aluminum window mullion grid (0.72m wide x 0.95m tall panes)
		vec2 m_uv = fract(wall_uv * vec2(1.40, 1.05));
		float mx = min(m_uv.x, 1.0 - m_uv.x);
		float my = min(m_uv.y, 1.0 - m_uv.y);
		float mullion = 1.0 - smoothstep(0.036, 0.062, min(mx, my));

		vec3 glass_col = mix(interior, sky_col, fresnel * 0.88);
		col = mix(glass_col, vec3(0.62, 0.64, 0.66), mullion * 0.90);
		rough = mix(0.05, 0.42, mullion);
		metal = mix(0.22, 0.55, mullion);
		spec = mix(0.95, 0.55, mullion);
		emissive = mix(sky_col * 0.16 * fresnel, warm_interior_col * 0.24, smoothstep(0.55, 0.94, room_seed)) * (1.0 - mullion);
		nmap = normalize(vec3(gnoise(wall_uv * 1.4) * 0.025, mullion * 0.25, 1.0));
	} else if (is_copper_roof) {
		// 2. WEATHERED PATINA COPPER CLUBHOUSE CUPOLA ROOF
		float seam = 1.0 - smoothstep(0.03, 0.08, abs(fract(roof_uv.x * 2.4) - 0.5));
		float patina = gnoise(roof_uv * 1.8) * 0.5 + 0.5;
		col = mix(vc * 0.85, vc * 1.25, patina) * (1.0 - seam * 0.22);
		rough = mix(0.38, 0.56, patina);
		metal = 0.52;
		spec = 0.65;
		nmap = normalize(vec3(seam * 0.45, 0.0, 1.0));
	} else if (is_roof_slope) {
		// 3. ARCHITECTURAL OVERLAPPING SLATE / ASPHALT SHINGLE COURSES
		float course_h = 0.30;
		float row_idx = floor(wp.y / course_h + (roof_uv.x + roof_uv.y) * 0.05);
		float row_f = fract(wp.y / course_h);
		float tab_x = (abs(wn.x) > abs(wn.z) ? wp.z : wp.x) * 2.2 + mod(row_idx, 2.0) * 0.5;
		float tab_id = floor(tab_x);
		float tab_f = fract(tab_x);

		float shingle_var = hash1(vec2(tab_id, row_idx));
		float weather = gnoise(roof_uv * 0.35) * 0.5 + 0.5;
		float course_shadow = smoothstep(0.0, 0.18, row_f);
		float tab_gap = smoothstep(0.02, 0.07, min(tab_f, 1.0 - tab_f));

		col = vc * mix(0.78, 1.18, shingle_var) * mix(0.88, 1.08, weather);
		col *= mix(0.62, 1.0, course_shadow) * mix(0.74, 1.0, tab_gap);
		rough = clamp(0.80 + (1.0 - shingle_var) * 0.12, 0.72, 0.95);
		spec = 0.14;
		ao = clamp(0.74 + 0.26 * course_shadow * tab_gap, 0.62, 1.0);
		nmap = normalize(vec3((1.0 - tab_gap) * 0.35 * detail_fade, (row_f - 0.5) * 0.65 * detail_fade, 1.0));
	} else if (is_stone) {
		// 4. COURSED ASHLAR / STACKED RIVER-STONE FOUNDATION MASONRY
		float row_id = floor(wall_uv.y * 3.6);
		float row_f = fract(wall_uv.y * 3.6);
		float block_x = wall_uv.x * 1.45 + hash1(vec2(row_id, 13.7)) * 2.0;
		float block_id = floor(block_x);
		float block_f = fract(block_x);

		float mortar_y = smoothstep(0.05, 0.12, min(row_f, 1.0 - row_f));
		float mortar_x = smoothstep(0.03, 0.08, min(block_f, 1.0 - block_f));
		float stone_m = mortar_x * mortar_y;

		float b_seed = hash1(vec2(block_id, row_id));
		float stone_grain = gnoise(wall_uv * 16.0) * 0.5 + 0.5;
		float sl = clamp(dot(vc, vec3(0.2126, 0.7152, 0.0722)), 0.16, 0.52);
		vec3 warm_stone_base = mix(vc, vec3(sl * 1.18 + 0.08, sl * 1.10 + 0.06, sl * 0.94 + 0.04), 0.75);
		vec3 stone_tint = mix(vec3(0.84, 0.81, 0.76), vec3(1.18, 1.12, 1.00), b_seed);
		vec3 stone_col = warm_stone_base * stone_tint * mix(0.88, 1.12, stone_grain);
		vec3 mortar_col = warm_stone_base * 0.56;

		col = mix(mortar_col, stone_col, stone_m);
		rough = mix(0.95, 0.84, stone_m);
		ao = mix(0.58, 1.0, stone_m);
		nmap = normalize(vec3(((block_f - 0.5) * (1.0 - mortar_x) * 1.6 + (stone_grain - 0.5) * 0.45) * detail_fade,
		                      ((row_f - 0.5) * (1.0 - mortar_y) * 1.6) * detail_fade, 1.0));
	} else if (is_brick) {
		// 5. RUNNING-BOND ARCHITECTURAL BRICK MASONRY
		float row_id = floor(wall_uv.y * 12.5);
		float row_f = fract(wall_uv.y * 12.5);
		float bx = wall_uv.x * 4.4 + mod(row_id, 2.0) * 0.5;
		float bid = floor(bx);
		float bf = fract(bx);
		float mortar = smoothstep(0.06, 0.14, min(row_f, 1.0 - row_f)) * smoothstep(0.04, 0.10, min(bf, 1.0 - bf));
		float b_var = hash1(vec2(bid, row_id));
		col = mix(vec3(0.45, 0.43, 0.39), vc * mix(0.80, 1.22, b_var), mortar);
		rough = mix(0.94, 0.85, mortar);
		ao = mix(0.66, 1.0, mortar);
		nmap = normalize(vec3(0.0, (1.0 - mortar) * 0.42 * detail_fade, 1.0));
	} else if (is_shutter) {
		// 6. LOUVERED WOODEN SHUTTERS
		float slat = sin(wall_uv.y * 85.0) * 0.5 + 0.5;
		col = vc * mix(0.76, 1.14, slat);
		rough = 0.58;
		spec = 0.22;
		nmap = normalize(vec3(0.0, (slat - 0.5) * 0.70 * detail_fade, 1.0));
	} else if (is_trim) {
		// 7. SATIN PAINTED ARCHITECTURAL MILLWORK & COLUMNS
		float paint_n = gnoise(wall_uv * 14.0) * 0.04;
		col = vc * (0.98 + paint_n);
		rough = 0.46;
		spec = 0.30;
	} else {
		// 8. CONSISTENT PER-BUILDING CLADDING: CLAPBOARD LAP SIDING OR ARCHITECTURAL PRECAST LIMESTONE/STUCCO
		// Convert raw sRGB-authored wall colors smoothly to refined resort architectural tones
		// and neutralize overly saturated cool-blue commercial walls toward warm resort limestone/slate
		vec3 wall_base = pow(clamp(vc, 0.0, 1.0), vec3(1.45));
		if (vc.b > vc.r * 1.08 && vc.b > vc.g * 1.02) {
			float wl = clamp(dot(wall_base, vec3(0.2126, 0.7152, 0.0722)), 0.14, 0.62);
			vec3 resort_stone = vec3(wl * 1.24 + 0.09, wl * 1.18 + 0.08, wl * 1.04 + 0.06);
			wall_base = mix(wall_base, resort_stone, 0.82);
		}
		if (v_bld_seed > 0.45) {
			// Crisp horizontal clapboard lap siding (18cm courses with under-lap bevel shadow)
			float lap_f = fract(wall_uv.y * 5.5);
			float lap_shadow = smoothstep(0.0, 0.16, lap_f);
			float wood_grain = gnoise(vec2(wall_uv.x * 12.0, wall_uv.y * 2.5)) * 0.04;
			col = wall_base * (0.96 + wood_grain) * mix(0.80, 1.05, lap_shadow);
			rough = 0.68;
			spec = 0.20;
			ao = mix(0.78, 1.0, lap_shadow);
			nmap = normalize(vec3(0.0, (lap_f - 0.5) * 0.48 * detail_fade, 1.0));
		} else {
			// Architectural precast limestone / warm resort stucco panels with subtle vertical pilaster joints
			float px = fract(wall_uv.x * 0.34);
			float py = fract(wall_uv.y * 0.28);
			float v_seam = 1.0 - smoothstep(0.010, 0.024, min(px, 1.0 - px));
			float h_seam = 1.0 - smoothstep(0.012, 0.028, min(py, 1.0 - py));
			float joint = max(v_seam, h_seam);
			float panel_var = hash1(floor(vec2(wall_uv.x * 0.34, wall_uv.y * 0.28)));
			float st_fine = gnoise(wall_uv * 18.0) * 0.5 + gnoise(wall_uv * 42.0) * 0.5;
			col = wall_base * mix(0.94, 1.06, panel_var) * (1.0 + st_fine * 0.04 * detail_fade);
			col = mix(col, col * 0.68, joint * 0.65);
			rough = 0.84;
			spec = 0.12;
			ao = clamp(1.0 - joint * 0.28, 0.68, 1.0);
			nmap = normalize(vec3((st_fine * 0.18 + v_seam * 0.38) * detail_fade, (st_fine * 0.18 + h_seam * 0.38) * detail_fade, 1.0));
		}
	}

	// Synchronized drifting cloud shadow
	vec2 cloud_uv = wp.xz * 0.0065 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	col *= mix(1.0, 0.88, smoothstep(0.08, 0.58, cloud_n));

	ALBEDO = clamp(col, 0.0, 1.0);
	EMISSION = emissive;
	NORMAL_MAP = nmap * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.78;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.40;
}
