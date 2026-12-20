shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Cinema-Realistic 5-Tier Terrain Splat Shader (Iteration 2 - Linear PBR Calibrated)
// Modeled on PurePlay Silvertip reference (13:30 - 14:00):
//   1. Fairway & Tee Box: Natural emerald-chartreuse turf, soft contour mow stripes
//   2. First-Cut Collar (~1.6m): Clean intermediate emerald ribbon framing fairways
//   3. Regular Rough (1.6m - 5.5m): Cool, rich, dark forest-emerald mown rough
//   4. Medium-Height Grass (5.5m - 14m): Feathered, tufted warm olive-emerald belt + wildflowers
//   5. Deep Native Fescue (14m+ & steep banks): Lush olive & warm golden-wheat macro
//      mottling (all calibrated in linear space against source_color grass textures!)
//   + Forest-Floor Canopy AO & Pine-Duff grounding beneath tree stands
//   + Drifting cumulus cloud shadow modulation
// ============================================================================

uniform sampler2D splat_map : filter_linear, repeat_disable;
uniform sampler2D terrain_ao_map : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D deep_rough_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_deep_rough_map = false;

uniform sampler2D ultra_rough_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_ultra_rough_map = false;
uniform sampler2D ultra_shoreline_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_ultra_shoreline_map = false;
uniform bool enable_ultra_fescue_wildflowers = true;

uniform sampler2D tex_rough   : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_green   : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_fairway : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bunker  : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_mulch   : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rock    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_rock_tex = false;

uniform sampler2D normal_rough   : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_green   : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_fairway : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_bunker  : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_mulch   : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rock    : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D ao_rough   : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_green   : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_fairway : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_bunker  : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_mulch   : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform sampler2D roughness_tex_rough   : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex_green   : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex_fairway : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex_bunker  : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex_mulch   : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform sampler2D height_rough   : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D height_green   : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D height_fairway : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D height_bunker  : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D height_mulch   : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform float uv_scale_rough   : hint_range(0.01, 1.0) = 0.38;
uniform float uv_scale_green   : hint_range(0.01, 1.0) = 0.50;
uniform float uv_scale_fairway : hint_range(0.01, 1.0) = 0.44;
uniform float uv_scale_bunker  : hint_range(0.01, 1.0) = 0.42;
uniform float uv_scale_mulch   : hint_range(0.01, 1.0) = 0.38;

uniform float roughness_rough   : hint_range(0.0, 1.0) = 0.94;
uniform float roughness_green   : hint_range(0.0, 1.0) = 0.82;
uniform float roughness_fairway : hint_range(0.0, 1.0) = 0.87;
uniform float roughness_bunker  : hint_range(0.0, 1.0) = 0.95;
uniform float roughness_mulch   : hint_range(0.0, 1.0) = 0.95;

uniform float normal_depth : hint_range(0.0, 2.0) = 0.96;
uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform float slope_shading_strength : hint_range(0.0, 1.0) = 0.42;
uniform float height_blend_contrast : hint_range(0.0, 1.0) = 0.20;
uniform vec2 hole_mow_direction = vec2(0.707, 0.707);
uniform vec3 active_tee_pos = vec3(0.0, -9999.0, 0.0);
uniform vec3 active_hole_pos = vec3(0.0, -9999.0, 0.0);
uniform float active_hole_radius = 0.054;
uniform float cloud_shadow_strength : hint_range(0.0, 0.4) = 0.11;

// Linear-calibrated sRGB reference colors (natural photographic sunlit golf greens & fairways vs deep bluegrass rough & golden fescue)
uniform vec3 green_turf_col        : source_color = vec3(0.22, 0.39, 0.125);
uniform vec3 fairway_light_col     : source_color = vec3(0.26, 0.41, 0.135);
uniform vec3 fairway_dark_col      : source_color = vec3(0.19, 0.33, 0.105);
uniform vec3 collar_turf_col       : source_color = vec3(0.165, 0.305, 0.095);
uniform vec3 reg_rough_dark_col    : source_color = vec3(0.135, 0.265, 0.09);
uniform vec3 reg_rough_light_col   : source_color = vec3(0.195, 0.335, 0.115);
uniform vec3 shore_damp_earth_col  : source_color = vec3(0.16, 0.12, 0.08);
uniform vec3 shore_sedge_col       : source_color = vec3(0.17, 0.28, 0.10);
uniform vec3 shore_golden_bank_col : source_color = vec3(0.38, 0.33, 0.16);
uniform vec3 med_rough_olive_col   : source_color = vec3(0.19, 0.31, 0.11);
uniform vec3 med_rough_warm_col    : source_color = vec3(0.31, 0.35, 0.14);
uniform vec3 fescue_olive_col      : source_color = vec3(0.21, 0.30, 0.115);
uniform vec3 fescue_straw_col      : source_color = vec3(0.42, 0.38, 0.19);
uniform vec3 fescue_tip_col        : source_color = vec3(0.54, 0.48, 0.24);
uniform vec3 wildflower_yellow_col : source_color = vec3(0.78, 0.66, 0.24);
uniform vec3 wildflower_white_col  : source_color = vec3(0.84, 0.85, 0.78);
uniform vec3 pine_duff_dark_col    : source_color = vec3(0.21, 0.15, 0.09);
uniform vec3 pine_duff_warm_col    : source_color = vec3(0.36, 0.25, 0.15);
uniform vec3 native_sand_waste_col : source_color = vec3(0.48, 0.40, 0.28);

const float BASE_UV_SCALE = 0.1;

varying vec3 v_world_normal;
varying vec3 v_world_pos;
varying vec3 v_cam_pos;

void vertex() {
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
}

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

// Shared macro fescue patch noise (identical in grass_blades_ultra.gdshader for zero-pop LOD)
float ultra_fescue_straw_patch(vec2 wp) {
	float n1 = gnoise(wp * 0.085) * 0.5 + 0.5;
	float n2 = gnoise(wp * 0.21 + vec2(7.3, 13.1)) * 0.5 + 0.5;
	return clamp(n1 * 0.68 + n2 * 0.32, 0.0, 1.0);
}

vec3 sample_notile(sampler2D tex, vec2 uv, vec2 wp) {
	vec3 a = texture(tex, uv).rgb;
	vec2 ruv = vec2(uv.x * 0.8660 - uv.y * 0.5, uv.x * 0.5 + uv.y * 0.8660) * 0.73 + vec2(0.31, 0.57);
	vec3 b = texture(tex, ruv).rgb;
	float m = smoothstep(0.30, 0.70, gnoise(wp * 0.09) * 0.5 + 0.5);
	return mix(a, b, m);
}

float turf_grain(vec2 wp) {
	return gnoise(wp * 38.0) * 0.5 + gnoise(wp * 91.0) * 0.3 + gnoise(wp * 7.0) * 0.2;
}

void fragment() {
	if (active_hole_pos.y > -1000.0) {
		vec2 hole_delta = v_world_pos.xz - active_hole_pos.xz;
		if (dot(hole_delta, hole_delta) < active_hole_radius * active_hole_radius) {
			discard;
		}
	}

	float cam_dist = distance(v_world_pos, v_cam_pos);
	float near_detail_fade = 1.0 - smoothstep(28.0, 65.0, cam_dist);
	float close_blade_fade = 1.0 - smoothstep(10.0, 22.0, cam_dist);

	vec2 splat_texel = 1.0 / vec2(max(textureSize(splat_map, 0), ivec2(1)));
	vec4 direct_splat = texture(splat_map, UV2);
	vec4 aa_splat = vec4(0.0);
	float tap_w_sum = 0.0;
	for (int sx = -1; sx <= 1; sx++) {
		for (int sy = -1; sy <= 1; sy++) {
			vec2 o = vec2(float(sx), float(sy));
			float tw = exp(-dot(o, o) * 0.65);
			aa_splat += texture(splat_map, UV2 + o * splat_texel * 0.85) * tw;
			tap_w_sum += tw;
		}
	}
	aa_splat /= tap_w_sum;
	float splat_green_raw = aa_splat.r;
	float splat_fairway_raw = aa_splat.g;

	vec4 splat = vec4(
		smoothstep(0.46, 0.60, aa_splat.r),
		smoothstep(0.58, 0.78, aa_splat.g),
		smoothstep(0.42, 0.58, direct_splat.b),
		smoothstep(0.30, 0.70, aa_splat.a)
	);

	float raw_green   = splat.r;
	float raw_fairway = splat.g;
	float raw_bunker  = splat.b;
	float raw_mulch   = splat.a;
	float raw_rough   = clamp(1.0 - raw_green - raw_fairway - raw_bunker - raw_mulch, 0.0, 1.0);

	vec2 uv_rough   = UV * (uv_scale_rough   / BASE_UV_SCALE);
	vec2 uv_green   = UV * (uv_scale_green   / BASE_UV_SCALE);
	vec2 uv_fairway = UV * (uv_scale_fairway / BASE_UV_SCALE);
	vec2 uv_bunker  = UV * (uv_scale_bunker  / BASE_UV_SCALE);
	vec2 uv_mulch   = UV * (uv_scale_mulch   / BASE_UV_SCALE);

	float fairway_w = raw_fairway * clamp(1.0 - raw_green - raw_bunker - raw_mulch, 0.0, 1.0);
	float green_w   = raw_green;
	float bunker_w  = raw_bunker;
	float mulch_w   = raw_mulch;
	float rough_w   = clamp(1.0 - green_w - fairway_w - bunker_w - mulch_w, 0.0, 1.0);

	float total_w = rough_w + green_w + fairway_w + bunker_w + mulch_w;
	if (total_w > 0.0001) {
		rough_w   /= total_w;
		green_w   /= total_w;
		fairway_w /= total_w;
		bunker_w  /= total_w;
		mulch_w   /= total_w;
	}

	float terrain_ao_val = texture(terrain_ao_map, UV2).r;
	float macro_80m = gnoise(v_world_pos.xz * 0.013 + vec2(3.7, 11.2)) * 0.5 + 0.5;
	float macro_32m = gnoise(v_world_pos.xz * 0.031 + vec2(17.4, 5.1)) * 0.5 + 0.5;
	float macro_15m = gnoise(v_world_pos.xz * 0.068 + vec2(29.8, 19.3)) * 0.5 + 0.5;
	float macro_mottle = macro_80m * 0.46 + macro_32m * 0.34 + macro_15m * 0.20;
	vec3 macro_turf_tint = mix(vec3(0.90, 0.95, 0.91), vec3(1.06, 1.05, 0.97), macro_mottle);
	float swale_moisture = smoothstep(0.06, 0.65, 1.0 - terrain_ao_val);
	macro_turf_tint *= mix(vec3(1.0), vec3(0.84, 0.90, 0.86), swale_moisture * 0.55);

	vec3 wn = normalize(v_world_normal);
	float slope_grade = length(wn.xz);

	vec3 ultra_zones = vec3(0.0);
	if (has_ultra_rough_map) {
		ultra_zones = texture(ultra_rough_map, UV2).rgb;
	} else if (has_deep_rough_map) {
		float dr = texture(deep_rough_map, UV2).r;
		ultra_zones = vec3(smoothstep(0.02, 0.45, dr), smoothstep(0.35, 0.85, dr), 0.0);
	}
	float canopy_floor_ao = clamp(ultra_zones.b, 0.0, 1.0);

	vec3 blended_albedo = vec3(0.0);
	vec3 blended_normal = vec3(0.0);
	float blended_roughness = 0.0;
	float blended_ao = 0.0;

	vec2 mow_dir = length(hole_mow_direction) > 0.01 ? normalize(hole_mow_direction) : normalize(vec2(0.707, 0.707));
	vec2 mow_perp = vec2(-mow_dir.y, mow_dir.x);
	vec3 view_dir = normalize(v_world_pos - v_cam_pos);
	vec3 light_dir = normalize(-sun_direction);
	vec3 v_dir = normalize(v_cam_pos - v_world_pos);
	vec2 view_xz = length(view_dir.xz) > 0.001 ? normalize(view_dir.xz) : vec2(0.0, 1.0);
	vec2 sun_xz = length(light_dir.xz) > 0.001 ? normalize(light_dir.xz) : vec2(0.0, 1.0);
	float NdotV = clamp(dot(wn, v_dir), 0.0, 1.0);
	float graze_angle = pow(1.0 - NdotV, 1.8);
	float sun_forward = clamp(dot(view_xz, sun_xz) * 0.5 + 0.5, 0.0, 1.0);
	float blended_specular = 0.0;

	// -----------------------------------------------------------------------
	// 3A. ROUGH HIERARCHY (Luminance-preserving `: source_color` PBR calibration)
	// -----------------------------------------------------------------------
	if (rough_w > 0.005) {
		vec3 r_fine = sample_notile(tex_rough, uv_rough, v_world_pos.xz);
		vec3 r_base = r_fine;
		if (near_detail_fade > 0.05) {
			vec3 r_broad = texture(tex_rough, uv_rough * 0.41 + vec2(0.37, 0.71)).rgb;
			r_base = mix(r_fine, r_broad, 0.28 * near_detail_fade);
		}
		float luma_r = dot(r_base, vec3(0.2126, 0.7152, 0.0722));
		float luma_r_avg = max(dot(textureLod(tex_rough, uv_rough, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
		float r_detail = mix(1.0, clamp(luma_r / luma_r_avg, 0.48, 1.56), 0.78);

		// Tier 1 (Regular Rough): Deeper, slightly cooler forest-emerald rough
		float reg_clump = gnoise(v_world_pos.xz * 0.34) * 0.5 + 0.5;
		vec3 reg_palette = mix(reg_rough_dark_col, reg_rough_light_col, reg_clump);
		vec3 col_rough = mix(r_base * vec3(0.48, 0.64, 0.38), reg_palette * r_detail, 0.78) * macro_turf_tint;

		float clump_dark = smoothstep(0.20, 0.70, gnoise(v_world_pos.xz * 1.6));
		col_rough *= mix(1.0, 0.88, clump_dark * 0.36);
		float lean_ang = 0.9 + gnoise(v_world_pos.xz * 0.07) * 1.3;
		vec2 lean_dir = vec2(cos(lean_ang), sin(lean_ang));
		vec2 lean_perp = vec2(-lean_dir.y, lean_dir.x);
		float clump_streak = gnoise(vec2(dot(v_world_pos.xz, lean_perp) * 6.5, dot(v_world_pos.xz, lean_dir) * 1.8)) * 0.5 + 0.5;
		col_rough *= mix(0.88, 1.08, clump_streak);
		float graze = 1.0 - abs(view_dir.y);
		float lean_view = 0.5 + 0.5 * dot(normalize(view_dir.xz + vec2(0.0001)), lean_dir);
		vec3 sheen_col = col_rough * vec3(1.10, 1.08, 0.96) + vec3(0.010, 0.014, 0.007);
		col_rough = mix(col_rough, sheen_col, smoothstep(0.52, 0.95, graze) * (0.18 + 0.16 * lean_view));

		// Crisp first-cut championship collar ribbon along fairway, tee, and green borders
		float collar_band = smoothstep(0.28, 0.54, splat_fairway_raw) * (1.0 - fairway_w);
		float green_collar = smoothstep(0.14, 0.36, splat_green_raw) * (1.0 - green_w);
		float any_collar = max(collar_band, green_collar);
		if (any_collar > 0.005) {
			vec3 col_collar = mix(r_base * vec3(0.68, 0.84, 0.50), collar_turf_col * mix(1.0, r_detail, 0.55), 0.90) * macro_turf_tint;
			col_rough = mix(col_rough, col_collar, any_collar * 0.92);
		}
		collar_band = any_collar;
		col_rough *= 1.0 + turf_grain(v_world_pos.xz) * close_blade_fade * mix(0.10, 0.06, any_collar);

		vec3 nr_rough = mix(vec3(0.0, 0.0, 1.0), texture(normal_rough, uv_rough).rgb * 2.0 - 1.0, 0.42);
		nr_rough = normalize(mix(nr_rough, vec3(0.0, 0.0, 1.0), any_collar * 0.25));
		float ao_r = clamp(0.72 + r_detail * 0.22, 0.68, 1.0);
		ao_r = mix(ao_r, 0.92, any_collar * 0.55);
		float rough_r = clamp(roughness_rough - reg_clump * 0.04, 0.82, 0.98);
		rough_r = mix(rough_r, 0.86, any_collar * 0.65);
		float rough_spec = mix(0.020, 0.030, any_collar);

		if (enable_ultra_fescue_wildflowers && (ultra_zones.r > 0.01 || ultra_zones.g > 0.01)) {
			float border_noise = gnoise(v_world_pos.xz * 0.42) * 0.55
			                   + gnoise(v_world_pos.xz * 1.65 + vec2(3.1, 8.7)) * 0.30
			                   + gnoise(v_world_pos.xz * 5.20) * 0.15;

			float slope_boost = smoothstep(0.16, 0.34, slope_grade) * 0.26 * smoothstep(0.04, 0.32, ultra_zones.r);

			float med_w = smoothstep(0.24, 0.72, ultra_zones.r + border_noise * 0.26 * ultra_zones.r * (1.0 - ultra_zones.r) + slope_boost * 0.55);
			med_w *= smoothstep(0.05, 0.32, rough_w) * (1.0 - collar_band * 0.85);

			float sun_openness = 1.0 - canopy_floor_ao * 0.56;
			float deep_raw = (ultra_zones.g + slope_boost) * sun_openness;
			float deep_w = smoothstep(0.32, 0.78, deep_raw + border_noise * 0.26 * clamp(deep_raw, 0.0, 1.0) * (1.0 - clamp(deep_raw, 0.0, 1.0)));
			deep_w *= smoothstep(0.10, 0.42, rough_w);

			// --- Tier 2: Medium-Height Grass / Heavy Rough (Lush Warm Olive-Sage Belt, 13:50 & 13:52) ---
			if (med_w > 0.005) {
				float med_tuft = gnoise(v_world_pos.xz * 3.4) * 0.5 + 0.5;
				float med_patch = gnoise(v_world_pos.xz * 0.16 + vec2(11.4, 4.2)) * 0.5 + 0.5;
				vec3 r_med_tex = mix(r_fine, texture(tex_rough, uv_rough * 1.45 + vec2(0.19, 0.43)).rgb, 0.45);
				float med_detail = clamp(dot(r_med_tex, vec3(0.2126, 0.7152, 0.0722)) / luma_r_avg, 0.52, 1.56);
				vec3 med_palette = mix(med_rough_olive_col, med_rough_warm_col, med_patch * 0.65 + med_tuft * 0.35);
				vec3 col_med = med_palette * med_detail * macro_turf_tint;

				float med_crevice = 1.0 - smoothstep(0.24, 0.58, gnoise(v_world_pos.xz * 6.8) * 0.5 + 0.5);
				col_med *= mix(1.0, 0.60, med_crevice * 0.58);

				float med_step_lip = smoothstep(0.05, 0.38, med_w) * (1.0 - smoothstep(0.45, 0.88, med_w));
				col_med *= mix(1.0, 0.88, med_step_lip);

				float mdx = gnoise((v_world_pos.xz + vec2(0.05, 0.0)) * 12.0) - gnoise((v_world_pos.xz - vec2(0.05, 0.0)) * 12.0);
				float mdz = gnoise((v_world_pos.xz + vec2(0.0, 0.05)) * 12.0) - gnoise((v_world_pos.xz - vec2(0.0, 0.05)) * 12.0);
				vec3 nr_med = normalize(vec3(nr_rough.x + mdx * 0.36, nr_rough.y + mdz * 0.36, max(nr_rough.z, 0.76)));

				col_rough = mix(col_rough, col_med, med_w);
				nr_rough = normalize(mix(nr_rough, nr_med, med_w));
				ao_r = mix(ao_r, clamp(0.68 + (1.0 - med_crevice) * 0.30, 0.62, 1.0), med_w);
				rough_r = mix(rough_r, 0.91, med_w);
			}

			// --- Tier 3: Deep Native Grass / Alpine Fescue (Lush Olive & Warm Golden-Wheat Mottling, 13:35, 13:50 & 13:55) ---
			if (deep_w > 0.005) {
				vec2 para_step = (view_dir.xz / max(abs(view_dir.y), 0.28)) * 0.024;
				vec2 wp0 = v_world_pos.xz;
				vec2 wp1 = v_world_pos.xz + para_step * 0.5;
				vec2 wp2 = v_world_pos.xz + para_step;

				float tuft_l0 = gnoise(wp0 * 5.2) * 0.5 + 0.5;
				float tuft_l1 = gnoise(wp1 * 13.0 + vec2(4.7, 9.2)) * 0.5 + 0.5;
				float tuft_l2 = gnoise(wp2 * 29.0 + vec2(13.1, 2.8)) * 0.5 + 0.5;
				float canopy_h = clamp(tuft_l0 * 0.34 + tuft_l1 * 0.40 + tuft_l2 * 0.26, 0.0, 1.0);

				float straw_patch = ultra_fescue_straw_patch(v_world_pos.xz);

				vec3 tex_f1 = texture(tex_rough, uv_rough * 1.25 + para_step * 0.25).rgb;
				vec3 tex_f2 = texture(tex_rough, uv_rough * 1.95 + para_step * 0.55 + vec2(0.23, 0.41)).rgb;
				vec3 fescue_tex = mix(r_base, mix(tex_f1, tex_f2, 0.5), 0.65);
				float fescue_detail = clamp(dot(fescue_tex, vec3(0.2126, 0.7152, 0.0722)) / luma_r_avg, 0.50, 1.60);

				// Authentic Silvertip olive-sage <-> golden-straw fescue mottling
				vec3 fescue_base_col = mix(fescue_olive_col, fescue_straw_col, smoothstep(0.22, 0.76, straw_patch));
				vec3 col_deep = fescue_base_col * fescue_detail;
				float thatch_crevice = 1.0 - smoothstep(0.20, 0.52, canopy_h);
				float sunlit_tips = smoothstep(0.48, 0.84, canopy_h);

				col_deep *= mix(1.0, 0.46, thatch_crevice * 0.72);
				col_deep = mix(col_deep, fescue_tip_col * fescue_detail, sunlit_tips * (0.38 + 0.40 * straw_patch));

				vec2 slope_dir = slope_grade > 0.02 ? normalize(wn.xz) : mow_dir;
				float comb_grain = gnoise(vec2(dot(wp1, slope_dir) * 8.0, dot(wp1, vec2(-slope_dir.y, slope_dir.x)) * 24.0)) * 0.5 + 0.5;
				col_deep *= mix(0.90, 1.10, comb_grain);

				float dh_x = gnoise((wp2 + vec2(0.035, 0.0)) * 18.0) - gnoise((wp2 - vec2(0.035, 0.0)) * 18.0);
				float dh_z = gnoise((wp2 + vec2(0.0, 0.035)) * 18.0) - gnoise((wp2 - vec2(0.0, 0.035)) * 18.0);
				vec3 nr_deep = normalize(vec3(nr_rough.x + dh_x * 0.50, nr_rough.y + dh_z * 0.50, max(nr_rough.z, 0.72)));

				col_rough = mix(col_rough, col_deep, deep_w);
				nr_rough = normalize(mix(nr_rough, nr_deep, deep_w));
				ao_r = mix(ao_r, clamp(mix(0.58, 1.0, canopy_h), 0.58, 1.0), deep_w);
				rough_r = mix(rough_r, 0.88, deep_w);

				// Organic sandy native waste & dry soil pockets between fescue tussocks (Whispering Pines carry!)
				float waste_n = gnoise(v_world_pos.xz * 0.14 + vec2(9.4, 3.1)) * 0.65 + gnoise(v_world_pos.xz * 0.48) * 0.35;
				float waste_mask = smoothstep(0.22, 0.58, waste_n) * deep_w * (1.0 - sunlit_tips * 0.72) * (1.0 - collar_band);
				if (waste_mask > 0.01) {
					float w_grain = gnoise(v_world_pos.xz * 16.0) * 0.12 + 1.0;
					col_rough = mix(col_rough, native_sand_waste_col * w_grain, waste_mask * 0.36);
					rough_r = mix(rough_r, 0.95, waste_mask * 0.45);
				}
			}

			// --- Subtle Procedural Meadow Wildflower Flecks (restrained so rough never looks polka-dotted) ---
			float flower_zone = clamp(med_w * 0.80 + deep_w * 0.75, 0.0, 1.0) * (1.0 - canopy_floor_ao * 0.85);
			float flower_dist_fade = 1.0 - smoothstep(42.0, 110.0, cam_dist);
			if (flower_zone > 0.28 && flower_dist_fade > 0.02) {
				float colony = smoothstep(0.62, 0.86, gnoise(v_world_pos.xz * 0.36 + vec2(17.2, 5.9)) * 0.5 + 0.5);
				if (colony > 0.05) {
					float dot_n = gnoise(v_world_pos.xz * 9.5) * 0.5 + 0.5;
					float dot_n2 = gnoise(v_world_pos.xz * 19.5 + vec2(6.3, 2.1)) * 0.5 + 0.5;
					float blossom_mask = smoothstep(0.76, 0.90, dot_n * 0.65 + dot_n2 * 0.35) * colony * flower_zone * flower_dist_fade;
					if (blossom_mask > 0.01) {
						float species_n = gnoise(v_world_pos.xz * 0.95 + vec2(31.0, 12.0)) * 0.5 + 0.5;
						vec3 flower_col = species_n > 0.72 ? wildflower_white_col : wildflower_yellow_col;
						col_rough = mix(col_rough, flower_col, clamp(blossom_mask * 0.32, 0.0, 0.22));
					}
				}
			}
		}

		// --- Warm Reddish-Brown Pine-Straw & Leaf-Litter Forest Duff + Contact AO beneath Tree Bases ---
		if (canopy_floor_ao > 0.05) {
			float duff_noise = gnoise(v_world_pos.xz * 2.2) * 0.6 + gnoise(v_world_pos.xz * 9.5) * 0.4;
			float duff_t = clamp(duff_noise * 0.5 + 0.5, 0.0, 1.0);
			float needle_grain = gnoise(vec2(v_world_pos.x * 26.0 + v_world_pos.z * 14.0, v_world_pos.z * 26.0 - v_world_pos.x * 14.0)) * 0.14;
			vec3 pine_duff_col = mix(pine_duff_dark_col, pine_duff_warm_col, duff_t) * (1.0 + needle_grain);
			float duff_blend = smoothstep(0.10, 0.68, canopy_floor_ao) * 0.84;
			col_rough = mix(col_rough, pine_duff_col, duff_blend);
			col_rough *= mix(1.0, 0.64, smoothstep(0.22, 0.90, canopy_floor_ao) * 0.62);
			float pd_dx = gnoise((v_world_pos.xz + vec2(0.05, 0.0)) * 22.0) - gnoise((v_world_pos.xz - vec2(0.05, 0.0)) * 22.0);
			float pd_dz = gnoise((v_world_pos.xz + vec2(0.0, 0.05)) * 22.0) - gnoise((v_world_pos.xz - vec2(0.0, 0.05)) * 22.0);
			nr_rough = normalize(mix(nr_rough, normalize(vec3(pd_dx * 0.35, pd_dz * 0.35, 0.92)), duff_blend));
			ao_r *= mix(1.0, 0.48, canopy_floor_ao);
			rough_r = mix(rough_r, 0.96, duff_blend);
		}

		// --- Stratified Weathered Rock Outcrop Shading on Steep Rough Banks (slope > 0.32) ---
		float rock_slope = smoothstep(0.32, 0.54, slope_grade + (gnoise(v_world_pos.xz * 0.18) * 0.07)) * (1.0 - collar_band);
		if (rock_slope > 0.02) {
			vec2 uv_rock = v_world_pos.xz * 0.16;
			vec3 rock_col = vec3(0.30, 0.27, 0.23);
			vec3 rock_n = vec3(0.0, 0.0, 1.0);
			if (has_rock_tex) {
				rock_col = sample_notile(tex_rock, uv_rock, v_world_pos.xz);
				rock_n = texture(normal_rock, uv_rock).rgb * 2.0 - 1.0;
			} else {
				float strata = gnoise(vec2(v_world_pos.x * 0.28 + v_world_pos.z * 0.22, v_world_pos.y * 2.8)) * 0.5 + 0.5;
				rock_col = mix(vec3(0.22, 0.20, 0.18), vec3(0.42, 0.37, 0.31), strata);
			}
			col_rough = mix(col_rough, rock_col * macro_turf_tint, rock_slope * 0.85);
			nr_rough = normalize(mix(nr_rough, rock_n, rock_slope * 0.82));
			rough_r = mix(rough_r, 0.92, rock_slope);
		}

		// --- Ultra-only Water Shoreline Transition Belt (1-4m damp dark earth / marsh sedge / golden bank) ---
		if (has_ultra_shoreline_map) {
			vec4 shore_sample = texture(ultra_shoreline_map, UV2);
			float shore_raw = max(shore_sample.r, shore_sample.g);
			if (shore_raw > 0.01) {
				float shore_noise = gnoise(v_world_pos.xz * 0.65) * 0.14 + gnoise(v_world_pos.xz * 2.4) * 0.08;
				float shore_mask = clamp(shore_raw + shore_noise * smoothstep(0.05, 0.45, shore_raw), 0.0, 1.0);
				float playable_suppress = 1.0 - smoothstep(0.08, 0.30, max(raw_green, max(raw_fairway, raw_bunker)));
				shore_mask *= smoothstep(0.15, 0.55, rough_w) * (1.0 - collar_band * 0.85) * playable_suppress * (1.0 - rock_slope * 0.65);

				if (shore_mask > 0.01) {
					float damp_earth_w = smoothstep(0.55, 0.92, shore_mask);
					float sedge_w = smoothstep(0.08, 0.48, shore_mask) * (1.0 - damp_earth_w * 0.65);
					float bank_var = gnoise(v_world_pos.xz * 1.15 + vec2(5.4, 13.7)) * 0.5 + 0.5;
					float bank_tuft = gnoise(v_world_pos.xz * 8.5) * 0.5 + 0.5;

					vec3 damp_col = shore_damp_earth_col * (0.82 + 0.36 * bank_tuft);
					vec3 sedge_bank_col = mix(shore_sedge_col, shore_golden_bank_col, smoothstep(0.30, 0.78, bank_var)) * (0.86 + 0.28 * bank_tuft);

					vec3 shore_col = mix(col_rough, sedge_bank_col * macro_turf_tint, sedge_w * 0.86);
					shore_col = mix(shore_col, damp_col, damp_earth_w * 0.88);
					col_rough = mix(col_rough, shore_col, smoothstep(0.04, 0.35, shore_mask));

					float shore_rough = mix(0.92, 0.54, damp_earth_w);
					rough_r = mix(rough_r, shore_rough, shore_mask * 0.76);
					ao_r = mix(ao_r, 0.72, damp_earth_w * 0.60);
					rough_spec = mix(rough_spec, 0.12, damp_earth_w * shore_mask);

					float sh_dx = gnoise((v_world_pos.xz + vec2(0.05, 0.0)) * 10.0) - gnoise((v_world_pos.xz - vec2(0.05, 0.0)) * 10.0);
					float sh_dz = gnoise((v_world_pos.xz + vec2(0.0, 0.05)) * 10.0) - gnoise((v_world_pos.xz - vec2(0.0, 0.05)) * 10.0);
					nr_rough = normalize(mix(nr_rough, normalize(vec3(sh_dx * 0.32, sh_dz * 0.32, 0.92)), shore_mask * 0.60));
				}
			}
		}

		blended_albedo += col_rough * rough_w;
		blended_normal += nr_rough * rough_w;
		blended_roughness += rough_r * rough_w;
		blended_ao += ao_r * rough_w;
		blended_specular += rough_spec * rough_w;
	}

	// -----------------------------------------------------------------------
	// 3B. FAIRWAY & TEE: Natural Golf-Emerald Turf, Soft Contour Stripes & Collar
	// -----------------------------------------------------------------------
	if (fairway_w > 0.005) {
		vec3 f_fine = sample_notile(tex_fairway, uv_fairway, v_world_pos.xz);
		vec3 col_f = f_fine;
		if (near_detail_fade > 0.05) {
			vec3 f_broad = texture(tex_fairway, uv_fairway * 0.39 + vec2(0.53, 0.29)).rgb;
			col_f = mix(f_fine, f_broad, 0.24 * near_detail_fade);
		}
		float luma_f = dot(col_f, vec3(0.2126, 0.7152, 0.0722));
		float luma_f_avg = max(dot(textureLod(tex_fairway, uv_fairway, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
		float f_detail = clamp(luma_f / luma_f_avg, 0.50, 1.58);

		float contour_warp = gnoise(v_world_pos.xz * 0.025) * 1.1;
		float stripe_along = dot(v_world_pos.xz, mow_perp) * 1.18 + contour_warp;
		float stripe_val = smoothstep(0.20, 0.80, sin(stripe_along) * 0.5 + 0.5);
		float roller_seam = pow(1.0 - abs(stripe_val * 2.0 - 1.0), 3.0) * 0.035;

		vec3 fw_palette = mix(fairway_dark_col, fairway_light_col, stripe_val);
		vec3 col_fairway = mix(col_f * vec3(0.76, 0.90, 0.54), fw_palette * f_detail, 0.80) * macro_turf_tint;
		col_fairway *= 1.0 - roller_seam;

		float grain_f = turf_grain(v_world_pos.xz) * close_blade_fade;
		col_fairway *= 1.0 + grain_f * 0.095;

		// Anisotropic mowing & grazing velvet sheen tied to mow_dir and view/sun angle
		float mow_sign = stripe_val * 2.0 - 1.0;
		float aniso_view = dot(view_xz, mow_dir) * mow_sign;
		float aniso_sun = dot(sun_xz, mow_dir) * mow_sign;
		float fw_sheen = clamp(0.5 + 0.5 * (aniso_view * 0.72 + aniso_sun * 0.28), 0.0, 1.0);
		float fw_velvet_amt = (0.45 + 0.55 * graze_angle) * (0.74 + 0.26 * sun_forward);
		vec3 fw_deep = col_fairway * vec3(0.91, 0.95, 0.89);
		vec3 fw_silver = col_fairway * vec3(1.13, 1.15, 1.10) + vec3(0.014, 0.018, 0.011) * graze_angle;
		col_fairway = mix(col_fairway, mix(fw_deep, fw_silver, fw_sheen), fw_velvet_amt * 0.78);

		float first_cut_w = smoothstep(0.01, 0.16, fairway_w) * (1.0 - smoothstep(0.22, 0.52, fairway_w));
		vec3 col_first_cut = mix(col_fairway, collar_turf_col * f_detail * macro_turf_tint, 0.42);
		col_fairway = mix(col_fairway, col_first_cut, first_cut_w * 0.55);

		float green_apron = smoothstep(0.16, 0.40, splat_green_raw) * (1.0 - green_w);
		col_fairway = mix(col_fairway, collar_turf_col * f_detail * macro_turf_tint, green_apron * 0.72);

		vec3 nr_fairway = mix(vec3(0.0, 0.0, 1.0), texture(normal_fairway, uv_fairway).rgb * 2.0 - 1.0, 0.32);
		nr_fairway = normalize(nr_fairway + vec3(mow_dir.x, mow_dir.y, 0.0) * (stripe_val - 0.5) * 0.08);
		float rt_f = roughness_fairway + (stripe_val - 0.5) * 0.04;
		float ao_f = 0.95;
		float fw_spec = mix(0.025, 0.14, fw_sheen) * (0.35 + 0.65 * graze_angle) * (0.70 + 0.30 * sun_forward);
		fw_spec = mix(fw_spec, 0.030, max(first_cut_w * 0.55, green_apron * 0.72));

		if (active_tee_pos.y > -1000.0) {
			vec2 tee_delta = v_world_pos.xz - active_tee_pos.xz;
			vec2 tee_local = vec2(dot(tee_delta, mow_dir), dot(tee_delta, mow_perp));
			float tee_mow_box = (1.0 - smoothstep(2.4, 5.2, abs(tee_local.x)))
			                  * (1.0 - smoothstep(3.2, 6.2, abs(tee_local.y)));
			if (tee_mow_box > 0.01) {
				float tee_stripe = smoothstep(0.24, 0.76, sin(tee_local.y * 2.15) * 0.5 + 0.5);
				col_fairway *= mix(1.0, mix(0.94, 1.06, tee_stripe), tee_mow_box * 0.85);
			}
			float tee_zone = (1.0 - smoothstep(1.2, 3.0, abs(tee_local.x)))
			               * (1.0 - smoothstep(1.8, 3.8, abs(tee_local.y)))
			               * (1.0 - smoothstep(0.22, 0.50, length(tee_delta)));
			if (tee_zone > 0.01) {
				vec2 divot_cell = vec2(tee_local.x * 2.8, tee_local.y * 9.5);
				float divot_n = gnoise(divot_cell) * 0.6 + gnoise(divot_cell * 2.3 + vec2(5.2, 9.1)) * 0.4;
				float divot_mask = smoothstep(0.34, 0.56, divot_n) * tee_zone;
				vec3 divot_soil = col_f * mix(vec3(0.65, 0.48, 0.30), vec3(0.95, 0.78, 0.52), gnoise(v_world_pos.xz * 18.0) * 0.5 + 0.5);
				col_fairway = mix(col_fairway, divot_soil, divot_mask * 0.65);
				nr_fairway = normalize(mix(nr_fairway, vec3(0.0, -0.30, 0.95), divot_mask));
				rt_f = mix(rt_f, 0.96, divot_mask);
				ao_f = mix(ao_f, 0.76, divot_mask);
				fw_spec = mix(fw_spec, 0.02, divot_mask);
			}
		}

		blended_albedo += clamp(col_fairway, 0.0, 1.0) * fairway_w;
		blended_normal += nr_fairway * fairway_w;
		blended_roughness += rt_f * fairway_w;
		blended_ao += ao_f * fairway_w;
		blended_specular += fw_spec * fairway_w;
	}

	// -----------------------------------------------------------------------
	// 3C. GREEN (Natural championship bentgrass with cross-cut stripes)
	// -----------------------------------------------------------------------
	if (green_w > 0.005) {
		vec3 g_fine = texture(tex_green, uv_green).rgb;
		float g_luma = dot(g_fine, vec3(0.2126, 0.7152, 0.0722));
		float g_avg = max(dot(textureLod(tex_green, uv_green, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
		float g_detail = clamp(g_luma / g_avg, 0.72, 1.30);
		// Properly linear-calibrated championship bentgrass (via `: source_color` uniform — never washed-out linear literal!)
		vec3 col_green = mix(g_fine * vec3(0.70, 0.86, 0.48), green_turf_col * g_detail, 0.84) * macro_turf_tint;

		float cut_a = sin(dot(v_world_pos.xz, mow_dir) * 3.8) * 0.5 + 0.5;
		float cut_b = sin(dot(v_world_pos.xz, mow_perp) * 3.8) * 0.5 + 0.5;
		float green_checker = cut_a * 0.6 + cut_b * 0.4;
		col_green *= mix(0.94, 1.06, green_checker);
		float g_patch = gnoise(v_world_pos.xz * 0.35) * 0.5 + 0.5;
		col_green *= mix(0.96, 1.04, g_patch) * (1.0 + turf_grain(v_world_pos.xz) * close_blade_fade * 0.04);

		// Anisotropic cross-cut mowing & grazing velvet sheen on bentgrass green
		float g_aniso_view = dot(view_xz, mow_dir) * (cut_a * 2.0 - 1.0) * 0.6 + dot(view_xz, mow_perp) * (cut_b * 2.0 - 1.0) * 0.4;
		float g_aniso_sun = dot(sun_xz, mow_dir) * (cut_a * 2.0 - 1.0) * 0.6 + dot(sun_xz, mow_perp) * (cut_b * 2.0 - 1.0) * 0.4;
		float green_sheen = clamp(0.5 + 0.5 * (g_aniso_view * 0.70 + g_aniso_sun * 0.30), 0.0, 1.0);
		float g_velvet_amt = (0.40 + 0.60 * graze_angle) * (0.72 + 0.28 * sun_forward);
		vec3 g_deep = col_green * vec3(0.93, 0.97, 0.91);
		vec3 g_silver = col_green * vec3(1.09, 1.11, 1.07) + vec3(0.012, 0.016, 0.010) * graze_angle;
		col_green = mix(col_green, mix(g_deep, g_silver, green_sheen), g_velvet_amt * 0.72);

		float fringe_w = (1.0 - smoothstep(0.68, 0.90, splat_green_raw)) * green_w;
		vec3 col_fringe = mix(col_green * 0.86, collar_turf_col * g_detail * macro_turf_tint, 0.65);
		vec3 green_output = mix(col_green, col_fringe, fringe_w * 0.72);

		vec3 nr_green = mix(vec3(0.0, 0.0, 1.0), texture(normal_green, uv_green).rgb * 2.0 - 1.0, 0.14);
		nr_green = normalize(nr_green + vec3(mow_dir.x, mow_dir.y, 0.0) * (green_checker - 0.5) * 0.07);
		float g_spec = mix(0.030, 0.17, green_sheen) * (0.35 + 0.65 * graze_angle) * (0.70 + 0.30 * sun_forward);
		g_spec = mix(g_spec, 0.030, fringe_w * 0.72);
		blended_albedo += clamp(green_output, 0.0, 1.0) * green_w;
		blended_normal += nr_green * green_w;
		// Velvety matte bentgrass roughness (0.74-0.86 prevents blinding white sky glare)
		blended_roughness += clamp(roughness_green - 0.04, 0.74, 0.86) * green_w;
		blended_ao += 0.96 * green_w;
		blended_specular += g_spec * green_w;
	}

	// -----------------------------------------------------------------------
	// 3D. BUNKER (Bright warm ivory-cream silica sand matching bunker_ultra.gdshader)
	// -----------------------------------------------------------------------
	if (bunker_w > 0.005) {
		vec3 s_raw = texture(tex_bunker, uv_bunker).rgb;
		float s_luma = dot(s_raw, vec3(0.2126, 0.7152, 0.0722));
		float s_avg = max(dot(textureLod(tex_bunker, uv_bunker, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.05);
		float s_det = clamp(s_luma / s_avg, 0.86, 1.14);
		float dune_n = gnoise(v_world_pos.xz * 0.28) * 0.5 + 0.5;
		vec3 sand_cream = vec3(0.54, 0.45, 0.32); // Linear equivalent of warm natural champagne-buff sand (sRGB 0.76, 0.70, 0.58)
		vec3 col_bunker = mix(sand_cream * 0.90, sand_cream * 1.04, dune_n) * s_det;

		float rake_angle = dot(v_world_pos.xz, vec2(0.707, -0.707)) * 32.0 + gnoise(v_world_pos.xz * 0.32) * 3.8;
		float rake_wave = sin(rake_angle) * 0.5 + 0.5;
		float rake_dist_fade = 1.0 - smoothstep(10.0, 52.0, cam_dist);
		col_bunker = clamp(col_bunker * mix(0.965, 1.035, rake_wave * rake_dist_fade + 0.5 * (1.0 - rake_dist_fade)), 0.0, 1.0);

		float green_contact = smoothstep(0.02, 0.45, raw_green);
		float bunker_lip = smoothstep(0.015, 0.36, bunker_w) * (1.0 - smoothstep(0.28, 0.78, bunker_w));
		bunker_lip = max(bunker_lip, smoothstep(0.01, 0.30, bunker_w) * green_contact * (1.0 - smoothstep(0.35, 0.82, bunker_w)));
		float lip_noise = gnoise(v_world_pos.xz * 2.4) * 0.5 + 0.5;
		vec3 sod_lip_col = vec3(0.18, 0.14, 0.09) * (0.86 + 0.26 * lip_noise);
		col_bunker = mix(col_bunker, sod_lip_col, bunker_lip * 0.38);

		vec3 nr_bunker = texture(normal_bunker, uv_bunker).rgb * 2.0 - 1.0;
		vec2 rake_tangent = vec2(cos(rake_angle), sin(rake_angle)) * 0.11 * rake_dist_fade;
		nr_bunker = normalize(vec3(nr_bunker.xy * 0.55 + rake_tangent, max(nr_bunker.z, 0.84)));

		blended_albedo += col_bunker * bunker_w;
		blended_normal += nr_bunker * bunker_w;
		blended_roughness += 0.85 * bunker_w;
		blended_ao += mix(0.98, 0.54, bunker_lip) * bunker_w;
		blended_specular += 0.035 * bunker_w;
	}

	// -----------------------------------------------------------------------
	// 3E. MULCH
	// -----------------------------------------------------------------------
	if (mulch_w > 0.005) {
		vec3 col_mulch = texture(tex_mulch, uv_mulch).rgb * 0.78;
		vec3 nr_mulch = texture(normal_mulch, uv_mulch).rgb * 2.0 - 1.0;
		blended_albedo += col_mulch * mulch_w;
		blended_normal += nr_mulch * mulch_w;
		blended_roughness += roughness_mulch * mulch_w;
		blended_ao += 0.82 * mulch_w;
		blended_specular += 0.025 * mulch_w;
	}

	if (close_blade_fade > 0.01 && (rough_w + fairway_w) > 0.1) {
		float blade_nx = gnoise(v_world_pos.xz * 28.0);
		float blade_nz = gnoise(v_world_pos.xz * 28.0 + vec2(19.3, 41.7));
		vec3 micro_blade_n = vec3(blade_nx, blade_nz, 0.0) * 0.12 * close_blade_fade * (rough_w + fairway_w * 0.25);
		blended_normal = normalize(blended_normal + micro_blade_n);
	}

	// Subtle multi-scale turf undulation normals so grazing afternoon sun sculpts every swale & roll
	if ((fairway_w + green_w + rough_w) > 0.2) {
		float und_x = (gnoise((v_world_pos.xz + vec2(0.35, 0.0)) * 0.09) - gnoise((v_world_pos.xz - vec2(0.35, 0.0)) * 0.09)) * 0.45
		            + (gnoise((v_world_pos.xz + vec2(0.15, 0.0)) * 0.26) - gnoise((v_world_pos.xz - vec2(0.15, 0.0)) * 0.26)) * 0.25;
		float und_z = (gnoise((v_world_pos.xz + vec2(0.0, 0.35)) * 0.09) - gnoise((v_world_pos.xz - vec2(0.0, 0.35)) * 0.09)) * 0.45
		            + (gnoise((v_world_pos.xz + vec2(0.0, 0.15)) * 0.26) - gnoise((v_world_pos.xz - vec2(0.0, 0.15)) * 0.26)) * 0.25;
		blended_normal = normalize(blended_normal + vec3(und_x, und_z, 0.0) * 0.16 * (1.0 - bunker_w));
	}

	float slope_intensity = clamp(slope_grade * 5.5, 0.0, 1.0);
	float NdotL = dot(wn, light_dir);
	float relief_diff = (NdotL - light_dir.y) * 2.0;
	float relief_factor = 1.0 + (relief_diff * slope_shading_strength);
	float bank_darkening = 1.0 - (slope_intensity * 0.22 * slope_shading_strength);

	vec2 cloud_uv = v_world_pos.xz * 0.0028 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	float cloud_strength = clamp(cloud_shadow_strength, 0.0, 0.4);
	float cloud_shade = mix(1.0, 1.0 - cloud_strength, smoothstep(0.18, 0.62, cloud_n));

	blended_albedo *= clamp(relief_factor * bank_darkening, 0.48, 1.14) * cloud_shade;

	float backlight_dot = clamp(dot(-v_dir, light_dir), 0.0, 1.0);
	float grass_translucency = pow(backlight_dot, 2.8) * 0.12 * (rough_w * 0.75 + fairway_w * 0.35);
	blended_albedo += vec3(0.08, 0.14, 0.03) * grass_translucency;

	ALBEDO = clamp(blended_albedo, 0.0, 1.0);
	ROUGHNESS = clamp(blended_roughness, 0.45, 1.0);
	NORMAL_MAP = normalize(max(length(blended_normal), 0.001) > 0.002 ? blended_normal : vec3(0.0, 0.0, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_depth;

	float macro_terrain_ao = mix(1.0, terrain_ao_val, 0.42);
	AO = clamp(blended_ao * macro_terrain_ao, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.16;

	BACKLIGHT = vec3(0.06, 0.10, 0.02) * (rough_w * 0.60 + fairway_w * 0.35);
	SPECULAR = clamp(blended_specular, 0.015, 0.22);
}
