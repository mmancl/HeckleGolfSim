shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Golf Cart Path Shader (Phase 2 Physical PBR)
//   - Stripped baked cloud_shade & manual aerial_haze_color double-fogging
//   - Packed noise LUTs (zero analytic gnoise())
//   - Optional 4K concrete / asphalt PBR + ORM + 8-step 0-18m POM
// ============================================================================

uniform sampler2D tex_sand    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_sand : hint_normal,  filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_concrete    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_concrete : hint_normal,  filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_concrete    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_concrete_pack = false;
uniform sampler2D tex_asphalt    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_asphalt : hint_normal,  filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_asphalt    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_asphalt_pack = false;

uniform sampler2D noise_macro_lut  : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail_lut : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D hex_noise_lut    : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 sand_base_color   : source_color = vec3(0.48, 0.45, 0.39);
uniform vec3 stone_light_color : source_color = vec3(0.62, 0.59, 0.52);
uniform vec3 stone_amber_color : source_color = vec3(0.52, 0.46, 0.37);
uniform vec3 stone_dark_color  : source_color = vec3(0.32, 0.30, 0.27);
uniform vec3 shoulder_color    : source_color = vec3(0.24, 0.22, 0.16);
uniform vec3 asphalt_color     : source_color = vec3(0.0);

uniform int path_style : hint_range(0, 2) = 0; // 0=crushed limestone, 1=broom concrete, 2=weathered asphalt
uniform float pebble_scale : hint_range(6.0, 28.0) = 16.0;
uniform float roughness    : hint_range(0.0, 1.0) = 0.90;

// Phase 4: Synchronized cloud shadows, canopy GI & rain wetness/puddles
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D canopy_bent_normal_tex : hint_default_white, filter_linear, repeat_disable;
uniform vec4 canopy_gi_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool has_canopy_gi = false;
uniform float pom_depth    : hint_range(0.0, 0.06) = 0.022;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_cam_pos;

void vertex() {
	if (NORMAL.y < 0.0) {
		NORMAL = -NORMAL;
	}
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
}

vec2 pom_path_8step(sampler2D orm_tex, vec2 uv, vec3 v_dir, vec3 wn, float depth_m, float pom_fade) {
	float eff = depth_m * pom_fade;
	if (eff <= 0.0005) return uv;
	vec3 up_ref = abs(wn.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	vec3 t_vec = normalize(cross(up_ref, wn));
	vec3 b_vec = normalize(cross(wn, t_vec));
	vec3 v_ts = vec3(dot(v_dir, t_vec), dot(v_dir, b_vec), max(dot(v_dir, wn), 0.38));
	const int STEPS = 8;
	float layer_step = 1.0 / float(STEPS);
	vec2 d_uv = (v_ts.xy / v_ts.z) * eff * layer_step;
	vec2 cur_uv = uv;
	float cur_layer = 0.0;
	float cur_h = 1.0 - texture(orm_tex, cur_uv).b;
	for (int i = 0; i < STEPS; i++) {
		if (cur_layer >= cur_h) break;
		cur_uv -= d_uv;
		cur_h = 1.0 - texture(orm_tex, cur_uv).b;
		cur_layer += layer_step;
	}
	vec2 prev_uv = cur_uv + d_uv;
	float prev_h = 1.0 - texture(orm_tex, prev_uv).b;
	float after_d = cur_h - cur_layer;
	float before_d = prev_h - (cur_layer - layer_step);
	float wt = clamp(after_d / max(after_d - before_d, 0.0001), 0.0, 1.0);
	return mix(cur_uv, prev_uv, wt);
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	vec2 p = v_world_pos.xz;
	float cam_dist = distance(v_world_pos, v_cam_pos);
	float pom_fade = 1.0 - smoothstep(10.0, 18.0, cam_dist);
	float mid_detail = 1.0 - smoothstep(22.0, 110.0, cam_dist);
	vec3 v_dir = normalize(v_cam_pos - v_world_pos);
	vec3 wn = normalize(v_world_normal);

	vec4 m_lut = texture(noise_macro_lut, p * 0.015);
	vec4 d_lut = texture(noise_detail_lut, p * 0.35);
	vec4 h_lut = texture(hex_noise_lut, p * 0.085);

	float edge_dist = (UV.x > 0.001 || UV.y > 0.001) ? abs(UV.x - 0.5) * 2.0 : 0.0;
	float edge_jitter = (d_lut.r - 0.5) * 0.11 + (d_lut.g - 0.5) * 0.04;
	float alpha_edge = 1.0 - smoothstep(0.84, 0.99, edge_dist + edge_jitter);
	if (alpha_edge < 0.02) {
		discard;
	}

	float tire_track = exp(-pow((abs(UV.x - 0.5) - 0.24) * 7.8, 2.0));
	float shoulder_mask = smoothstep(0.60, 0.96, edge_dist + edge_jitter);

	vec2 uv_s1 = p * 0.58;
	vec3 s_raw = texture(tex_sand, uv_s1).rgb;
	float s_avg = max(dot(textureLod(tex_sand, uv_s1, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.05);
	float s_detail = clamp(dot(s_raw, vec3(0.2126, 0.7152, 0.0722)) / s_avg, 0.80, 1.20);
	vec3 n_sand = texture(normal_sand, uv_s1).rgb * 2.0 - 1.0;

	vec3 col = sand_base_color;
	vec3 final_norm = vec3(n_sand.xy * 0.62 * mid_detail, max(n_sand.z, 0.78));
	float surf_roughness = roughness;
	float surf_specular = 0.08;
	float crevice_ao = 1.0;

	if (path_style == 1) {
		// 1: Broom-finished concrete cart path (1.8m expansion joints via 3.6m physical tile!)
		vec2 uv_c = vec2(UV.x, p.x * 0.278 + p.y * 0.0);
		if (has_concrete_pack) {
			uv_c = vec2(UV.x, UV.y * 0.278);
			if (pom_fade > 0.01) uv_c = pom_path_8step(orm_concrete, uv_c, v_dir, wn, pom_depth, pom_fade);
			col = texture(tex_concrete, uv_c).rgb * mix(0.92, 1.05, m_lut.r);
			final_norm = texture(normal_concrete, uv_c).rgb * 2.0 - 1.0;
			vec3 c_orm = texture(orm_concrete, uv_c).rgb;
			crevice_ao = c_orm.r;
			surf_roughness = clamp(max(c_orm.g, 0.82), 0.82, 0.98);
		} else {
			col = mix(vec3(0.45, 0.43, 0.39), vec3(0.55, 0.53, 0.49), m_lut.r) * mix(1.0, s_detail, 0.35);
			surf_roughness = clamp(mix(0.86, 0.78, tire_track * 0.45), 0.78, 0.95);
		}
		col = mix(col, col * vec3(0.89, 0.88, 0.86), tire_track * 0.28);
		col = mix(col, shoulder_color * 1.15, shoulder_mask * 0.62);
		surf_specular = 0.11;
	} else if (path_style == 2) {
		// 2: Weathered asphalt road & crushed granite
		if (has_asphalt_pack) {
			vec2 uv_a = p * 0.333;
			if (pom_fade > 0.01) uv_a = pom_path_8step(orm_asphalt, uv_a, v_dir, wn, pom_depth, pom_fade);
			col = texture(tex_asphalt, uv_a).rgb * mix(0.90, 1.06, m_lut.r);
			final_norm = texture(normal_asphalt, uv_a).rgb * 2.0 - 1.0;
			vec3 a_orm = texture(orm_asphalt, uv_a).rgb;
			crevice_ao = a_orm.r;
			surf_roughness = clamp(max(a_orm.g, 0.80), 0.80, 0.98);
		} else {
			vec3 asp_base = dot(asphalt_color, vec3(1.0)) > 0.02 ? asphalt_color : vec3(0.10, 0.102, 0.108);
			col = mix(asp_base, asp_base * 1.32, m_lut.r) * mix(1.0, s_detail, 0.45);
			surf_roughness = clamp(mix(0.86, 0.76, tire_track * 0.45), 0.76, 0.96);
		}
		float dirt_edge = smoothstep(0.56, 0.94, edge_dist + edge_jitter);
		col = mix(col, mix(vec3(0.24, 0.20, 0.14), vec3(0.32, 0.27, 0.19), m_lut.g), dirt_edge * 0.84);
		surf_specular = mix(0.12, 0.05, dirt_edge);
	} else {
		// 0: Packed crushed limestone (cell ridge stones from hex_noise_lut.b — zero Voronoi loop!)
		col = mix(sand_base_color * 0.92, stone_light_color * 0.96, m_lut.r) * mix(1.0, s_detail, 0.70);
		float dome = smoothstep(0.18, 0.82, h_lut.b);
		vec3 peb_col = mix(stone_amber_color, stone_light_color, d_lut.r);
		peb_col = mix(peb_col, stone_dark_color, smoothstep(0.75, 0.96, d_lut.g) * 0.65);
		col = mix(col, peb_col, dome * 0.42 * mid_detail);
		col = mix(col, mix(sand_base_color, stone_light_color, 0.42), tire_track * 0.24);
		col = mix(col, shoulder_color, shoulder_mask * 0.56);
		final_norm = normalize(vec3(n_sand.xy * 0.55 + (d_lut.ba - 0.5) * 0.65 * mid_detail, max(n_sand.z, 0.75)));
		crevice_ao = clamp(0.78 + dome * 0.22, 0.65, 1.0);
		surf_roughness = clamp(mix(roughness, 0.86, tire_track * 0.35), 0.82, 0.97);
		surf_specular = 0.08;
	}

	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = v_world_pos.xz + c_to_sun.xz * ((ultra_cloud_altitude - v_world_pos.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}
	float canopy_vis = 1.0;
	if (has_canopy_gi) {
		vec2 gi_uv = clamp((v_world_pos.xz - canopy_gi_bounds.xy) / max(canopy_gi_bounds.zw, vec2(1.0)), vec2(0.002), vec2(0.998));
		canopy_vis = clamp(texture(canopy_bent_normal_tex, gi_uv).a, 0.18, 1.0);
	}
	// Rain darkens porous concrete/asphalt/gravel 30-46% & forms glistening puddles with raindrop ripples!
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	float puddle_m = 0.0;
	if (wet_f > 0.02) {
		float p_noise = texture(noise_macro_lut, v_world_pos.xz * 0.12).r;
		puddle_m = smoothstep(0.42, 0.68, p_noise) * smoothstep(0.18, 0.85, wet_f);
		col *= mix(1.0, 0.56, wet_f) * mix(1.0, 0.78, puddle_m);
		surf_roughness = mix(surf_roughness, mix(0.28, 0.05, puddle_m), wet_f * 0.85);
		surf_specular = mix(surf_specular, mix(0.36, 0.56, puddle_m), wet_f * 0.85);
		if (puddle_m > 0.05) {
			vec2 rcell = fract(v_world_pos.xz * 1.9) - 0.5;
			float rphase = fract(TIME * 1.25 + dot(floor(v_world_pos.xz * 1.9), vec2(0.37, 0.71)));
			float rdist = length(rcell);
			float rring = exp(-abs(rdist - rphase * 0.45) * 26.0) * sin((rdist - rphase * 0.45) * 48.0) * (1.0 - rphase);
			final_norm = mix(final_norm, normalize(vec3(rcell.x * rring * 0.35, rcell.y * rring * 0.35, 1.0)), puddle_m * 0.8);
		}
	}
	col *= mix(1.0, cloud_sh, 0.65) * mix(0.76, 1.0, canopy_vis);

	ALBEDO = clamp(col, vec3(0.03), vec3(0.80));
	ALPHA = alpha_edge;
	NORMAL_MAP = normalize(final_norm) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.88;
	ROUGHNESS = clamp(surf_roughness, 0.04, 0.98);
	SPECULAR = clamp(surf_specular * mix(0.45, 1.0, cloud_sh), 0.02, 0.62);
	AO = clamp(crevice_ao * (1.0 - shoulder_mask * 0.14) * mix(1.0, canopy_vis, 0.65), 0.42, 1.0);
	AO_LIGHT_AFFECT = mix(0.35, 0.50, 1.0 - canopy_vis);
}
