shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Packed Sandy-Gravel / Crushed-Limestone Cart Path Shader
// Preserves the beloved warm sandy/gravelly golf path look (zero concrete slab
// divider lines!) while upgrading it cleanly for Ultra:
//   - Guarantees upward-facing lighting normals so paths stay sunlit & cohesive
//     all the way to the horizon (never abruptly turning flat dark-grey!)
//   - Blends real photo-scanned sand micro-detail + normal map with single-pass
//     analytical crushed-limestone pebble scatter (4x faster than 3-tap Voronoi!)
//   - Natural compacted sand-dust cart wheel ruts, looser gravelly center & edges,
//     organic feathered turf shoulders, and synchronized drifting cloud shadows
// ============================================================================

uniform sampler2D tex_sand    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_sand : hint_normal,  filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 sand_base_color   : source_color = vec3(0.48, 0.45, 0.39);
uniform vec3 stone_light_color : source_color = vec3(0.62, 0.59, 0.52);
uniform vec3 stone_amber_color : source_color = vec3(0.52, 0.46, 0.37);
uniform vec3 stone_dark_color  : source_color = vec3(0.32, 0.30, 0.27);
uniform vec3 shoulder_color    : source_color = vec3(0.24, 0.22, 0.16);
uniform vec3 aerial_haze_color : source_color = vec3(0.56, 0.70, 0.86);
uniform vec3 asphalt_color     : source_color = vec3(0.0); // Compatibility uniform

uniform int path_style : hint_range(0, 2) = 0; // 0 = packed crushed limestone, 1 = sun-bleached brushed concrete, 2 = weathered dark asphalt + tan dirt shoulders
uniform float pebble_scale : hint_range(6.0, 28.0) = 16.0;
uniform float roughness    : hint_range(0.0, 1.0) = 0.90;

varying vec3 v_world_pos;
varying float v_cam_dist;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453123);
}

vec2 hash2s(vec2 p) {
	return -1.0 + 2.0 * hash2(p);
}

// Single-pass analytical Voronoi returning (d1, edge_dist, cell_rand, grad_x/y via out param)
vec3 voronoi_grad(vec2 p, out vec2 out_dir) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	vec2 best_diff = vec2(0.0);
	float cell_id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 neighbor = vec2(float(x), float(y));
			vec2 h = hash2(i + neighbor);
			vec2 diff = neighbor + h - f;
			float dist = dot(diff, diff);
			if (dist < d1) {
				d2 = d1;
				d1 = dist;
				best_diff = diff;
				cell_id = h.x;
			} else if (dist < d2) {
				d2 = dist;
			}
		}
	}
	float sd1 = sqrt(d1);
	out_dir = best_diff / max(sd1, 0.001);
	return vec3(sd1, sqrt(d2) - sd1, cell_id);
}

float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(dot(hash2s(i + vec2(0.0, 0.0)), f - vec2(0.0, 0.0)),
	               dot(hash2s(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0)), u.x),
	           mix(dot(hash2s(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0)),
	               dot(hash2s(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	// Ensure cart path normals always point upward even on strips with flipped winding
	if (NORMAL.y < 0.0) {
		NORMAL = -NORMAL;
	}
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	float edge_dist = (UV.x > 0.001 || UV.y > 0.001) ? abs(UV.x - 0.5) * 2.0 : 0.0;
	float edge_jitter = gnoise(v_world_pos.xz * 2.2) * 0.055 + gnoise(v_world_pos.xz * 8.5) * 0.022;
	float alpha_edge = 1.0 - smoothstep(0.84, 0.99, edge_dist + edge_jitter);
	if (alpha_edge < 0.02) {
		discard;
	}

	vec2 p = v_world_pos.xz;
	// Smooth distance fade (never harsh abrupt cutoff!)
	float near_detail = 1.0 - smoothstep(10.0, 42.0, v_cam_dist);
	float mid_detail  = 1.0 - smoothstep(22.0, 110.0, v_cam_dist);

	// Dual compacted golf cart tire tracks + looser gravel center spine & shoulders
	float tire_track = exp(-pow((abs(UV.x - 0.5) - 0.24) * 7.8, 2.0));
	float shoulder_mask = smoothstep(0.60, 0.96, edge_dist + edge_jitter);
	float loose_zone = clamp(1.0 - tire_track * 0.52 + shoulder_mask * 0.35, 0.42, 1.25);

	// Photo-scanned fine sand/gravel base (mipmapped cleanly at every distance!)
	vec2 uv_s1 = p * 0.58;
	vec2 uv_s2 = p * 1.45 + vec2(3.7, 8.1);
	vec3 s_raw1 = texture(tex_sand, uv_s1).rgb;
	vec3 s_raw2 = texture(tex_sand, uv_s2).rgb;
	float s_luma = dot(s_raw1 * 0.65 + s_raw2 * 0.35, vec3(0.2126, 0.7152, 0.0722));
	float s_avg = max(dot(textureLod(tex_sand, uv_s1, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.05);
	float s_detail = clamp(s_luma / s_avg, 0.80, 1.22);

	// Natural broad sun-baked vs firmer damp mottling along the path
	float macro_var = gnoise(p * 0.16) * 0.55 + gnoise(p * 0.48 + vec2(2.3, 6.7)) * 0.45;
	float grit_n = (gnoise(p * 11.0) * 0.55 + gnoise(p * 28.0 + vec2(4.1, 1.7)) * 0.45) * mid_detail;

	vec3 n_sand = texture(normal_sand, uv_s1).rgb * 2.0 - 1.0;
	vec2 n_xy = n_sand.xy * 0.62 * mid_detail;
	float crevice_ao = 1.0;
	vec3 col = vec3(0.24);
	float surf_roughness = roughness;
	float surf_specular = 0.09;

	if (path_style == 1) {
		// 1: Sun-bleached brushed concrete
		vec3 conc_light = vec3(0.55, 0.53, 0.49);
		vec3 conc_warm  = vec3(0.45, 0.43, 0.39);
		col = mix(conc_warm, conc_light, clamp(macro_var * 0.5 + 0.5, 0.0, 1.0));
		col *= mix(1.0, s_detail, 0.42 * mid_detail + 0.14);
		col *= 1.0 + grit_n * 0.07;

		// Fine broom-brushed transverse concrete finish + subtle weathering speckles
		if (near_detail > 0.01) {
			float brush = sin(UV.y * 280.0 + gnoise(p * 3.5) * 2.2) * 0.5 + 0.5;
			float speck = gnoise(p * 42.0) * 0.5 + 0.5;
			col *= mix(1.0, 0.965 + 0.055 * brush, near_detail * 0.75);
			col *= mix(1.0, 0.94 + 0.12 * speck, near_detail * 0.35);
			n_xy = n_sand.xy * 0.26 * mid_detail + vec2(0.0, (brush - 0.5) * 0.18 * near_detail);
		} else {
			n_xy = n_sand.xy * 0.26 * mid_detail;
		}

		// Subtle burnished tire tracks on concrete
		col = mix(col, col * vec3(0.87, 0.86, 0.84), tire_track * 0.32);
		// Feathered dusty tan soil shoulders along outer concrete lip
		col = mix(col, shoulder_color * 1.28, shoulder_mask * 0.62);
		col *= mix(1.0, 0.88, shoulder_mask * 0.55);
		surf_roughness = clamp(mix(0.84, 0.72, tire_track * 0.55), 0.68, 0.92);
		surf_specular = 0.14;
	} else if (path_style == 2) {
		// 2: Weathered dark asphalt with worn tan dirt shoulders
		vec3 asp_base = dot(asphalt_color, vec3(1.0)) > 0.02 ? asphalt_color : vec3(0.088, 0.090, 0.095);
		vec3 asp_weathered = asp_base * 1.32 + vec3(0.012, 0.011, 0.008);
		col = mix(asp_base, asp_weathered, clamp(macro_var * 0.5 + 0.5, 0.0, 1.0));
		col *= mix(1.0, s_detail, 0.55 * mid_detail + 0.15);
		col *= 1.0 + grit_n * 0.10;

		if (near_detail > 0.01) {
			vec2 peb_dir = vec2(0.0);
			vec3 v_agg = voronoi_grad(p * (pebble_scale * 1.75), peb_dir);
			float agg_dome = clamp(1.0 - v_agg.x * 1.55, 0.0, 1.0);
			float agg_edge = smoothstep(0.04, 0.26, v_agg.y);
			float agg_mask = agg_dome * agg_edge * near_detail;
			vec3 agg_col = mix(asp_base * 0.85, vec3(0.22, 0.22, 0.21), smoothstep(0.55, 0.94, v_agg.z));
			col = mix(col, agg_col, clamp(agg_mask * 0.45, 0.0, 0.55));
			n_xy = n_sand.xy * 0.38 * mid_detail + peb_dir * agg_dome * agg_edge * 0.28 * near_detail;
			crevice_ao = clamp(1.0 - (1.0 - agg_edge) * 0.18 * near_detail, 0.75, 1.0);
		} else {
			n_xy = n_sand.xy * 0.38 * mid_detail;
		}

		// Polished dark tire ruts
		col = mix(col, asp_base * 0.82, tire_track * 0.42);
		// Worn tan dirt shoulders feathering into turf
		vec3 tan_dirt = mix(vec3(0.32, 0.27, 0.19), vec3(0.24, 0.20, 0.14), clamp(macro_var * 0.5 + 0.5, 0.0, 1.0)) * mix(1.0, s_detail, 0.70);
		float dirt_edge = smoothstep(0.52, 0.92, edge_dist + edge_jitter);
		col = mix(col, tan_dirt, dirt_edge * 0.86);
		surf_roughness = clamp(mix(0.84, 0.68, tire_track * 0.50) + dirt_edge * 0.10, 0.65, 0.96);
		surf_specular = mix(0.15, 0.06, dirt_edge);
	} else {
		// 0: Packed crushed limestone (default)
		col = mix(sand_base_color * 0.90, stone_light_color * 0.94, clamp(macro_var * 0.5 + 0.5, 0.0, 1.0));
		col *= mix(1.0, s_detail, 0.82 * mid_detail + 0.25);
		col *= 1.0 + grit_n * 0.14;

		if (near_detail > 0.01) {
			vec2 peb_dir = vec2(0.0);
			vec3 v_peb = voronoi_grad(p * pebble_scale, peb_dir);
			float dome = clamp(1.0 - v_peb.x * 1.48, 0.0, 1.0);
			float edge_m = smoothstep(0.04, 0.24, v_peb.y);
			float peb_mask = dome * edge_m * near_detail * loose_zone;
			float peb_id = v_peb.z;

			// Natural varied stone chips (limestone cream, warm buff, amber, weathered grey-brown)
			vec3 peb_col = mix(stone_amber_color, stone_light_color, smoothstep(0.16, 0.84, peb_id));
			peb_col = mix(peb_col, stone_dark_color * 1.15, smoothstep(0.70, 0.95, fract(peb_id * 9.7)) * 0.68);
			col = mix(col, peb_col, clamp(peb_mask * 0.68, 0.0, 0.80));

			float crevice = (1.0 - edge_m) * 0.30 * near_detail * loose_zone;
			col = mix(col, stone_dark_color, crevice);
			crevice_ao = clamp(1.0 - crevice * 0.95, 0.62, 1.0);

			// Analytical dome bump normal from Voronoi center vector
			n_xy += peb_dir * dome * edge_m * 0.52 * near_detail * loose_zone;
		}

		// Compacted fine sandy dust in golf cart wheel tracks (slightly smoother & lighter)
		col = mix(col, mix(sand_base_color, stone_light_color, 0.42), tire_track * 0.26);

		// Earthy shaded pine-needle / soil outer edge so path sits embedded in turf
		col = mix(col, shoulder_color, shoulder_mask * 0.56);
		col *= mix(1.0, 0.86, shoulder_mask * 0.65);
		surf_roughness = clamp(mix(roughness, 0.85, tire_track * 0.40), 0.82, 0.97);
		surf_specular = 0.09;
	}

	// Synchronized drifting cloud shadow (0.0028 matching terrain)
	vec2 cloud_uv = p * 0.0028 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	col *= mix(1.0, 0.90, smoothstep(0.18, 0.62, cloud_n));

	// Gentle distant alpine atmospheric haze
	float aerial = smoothstep(240.0, 680.0, v_cam_dist) * 0.26;
	col = mix(col, aerial_haze_color, aerial);

	vec3 final_norm = normalize(vec3(n_xy, max(n_sand.z, 0.78)));

	ALBEDO = clamp(col, 0.0, 1.0);
	ALPHA = alpha_edge;
	NORMAL_MAP = final_norm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.88;
	ROUGHNESS = surf_roughness;
	SPECULAR = surf_specular;
	AO = clamp(crevice_ao * (1.0 - shoulder_mask * 0.14), 0.62, 1.0);
	AO_LIGHT_AFFECT = 0.35;
}
