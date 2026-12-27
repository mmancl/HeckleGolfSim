shader_type spatial;
render_mode depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Phase 2 Carved Bunker Overhanging Rolled-Sod Lip & Root-Loam Face Shader
//   - Packed noise LUTs (zero analytic gnoise())
//   - 8-step Parallax Occlusion Mapping (0-18m) on exposed root-loam soil face
//   - Optional 4K ORM packs when ultra_photoreal_pack.pck is mounted
// Vertex COLOR encoding:
//   R = Rolled turf brow weight (top overhanging grass lip)
//   G = Exposed root-loam soil face weight (vertical/steep undercut face)
//   B = Base sand-blended anchor flange weight
// ============================================================================

uniform sampler2D tex_turf : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_turf : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_soil : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_soil : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_soil : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_orm_soil = false;
uniform sampler2D noise_macro_lut  : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail_lut : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 brow_turf_col : source_color = vec3(0.115, 0.215, 0.070);
uniform vec3 loam_dark_col : source_color = vec3(0.135, 0.118, 0.095);
uniform vec3 loam_mid_col  : source_color = vec3(0.245, 0.212, 0.172);
uniform vec3 sand_dust_col : source_color = vec3(0.56, 0.51, 0.41);
uniform float pom_depth_soil : hint_range(0.0, 0.08) = 0.032;
uniform float hyperreal_turf_v2 : hint_range(0.0, 1.0) = 1.0;
uniform vec3 biome_sand_tint : source_color = vec3(1.0, 0.97, 0.91);

// Phase 4: Synchronized cloud shadows, canopy GI & weather wetness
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

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_cam_pos;
varying vec4 v_col;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + vec3(0.055)) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_col = COLOR;
}

vec2 pom_soil_8step(vec2 uv, vec3 v_dir, vec3 wn, float depth_m, float pom_fade) {
	float eff = depth_m * pom_fade;
	if (eff <= 0.0005 || !has_orm_soil) {
		return uv;
	}
	vec3 up_ref = abs(wn.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
	vec3 t_vec = normalize(cross(up_ref, wn));
	vec3 b_vec = normalize(cross(wn, t_vec));
	vec3 v_ts = vec3(dot(v_dir, t_vec), dot(v_dir, b_vec), max(dot(v_dir, wn), 0.38));
	const int STEPS = 8;
	float layer_step = 1.0 / float(STEPS);
	vec2 d_uv = (v_ts.xy / v_ts.z) * eff * layer_step;
	vec2 cur_uv = uv;
	float cur_layer = 0.0;
	float cur_h = 1.0 - texture(orm_soil, cur_uv).b;
	for (int i = 0; i < STEPS; i++) {
		if (cur_layer >= cur_h) break;
		cur_uv -= d_uv;
		cur_h = 1.0 - texture(orm_soil, cur_uv).b;
		cur_layer += layer_step;
	}
	vec2 prev_uv = cur_uv + d_uv;
	float prev_h = 1.0 - texture(orm_soil, prev_uv).b;
	float after_d = cur_h - cur_layer;
	float before_d = prev_h - (cur_layer - layer_step);
	float wt = clamp(after_d / max(after_d - before_d, 0.0001), 0.0, 1.0);
	return mix(cur_uv, prev_uv, wt);
}

void fragment() {
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}

	float w_turf = v_col.r;
	float w_soil = v_col.g;
	float w_sand = v_col.b;
	float tot = max(w_turf + w_soil + w_sand, 0.001);
	w_turf /= tot;
	w_soil /= tot;
	w_sand /= tot;

	float cam_dist = distance(v_world_pos, v_cam_pos);
	float pom_fade = 1.0 - smoothstep(10.0, 18.0, cam_dist);
	vec3 v_dir = normalize(v_cam_pos - v_world_pos);
	vec3 wn = normalize(v_world_normal);

	vec2 uv_turf = v_world_pos.xz * (hyperreal_turf_v2 > 0.5 ? 0.34 : 0.48);
	vec2 uv_soil = vec2(v_world_pos.x + v_world_pos.z, v_world_pos.y * 2.4) * 0.65;
	if (w_soil > 0.05 && pom_fade > 0.01) {
		uv_soil = pom_soil_8step(uv_soil, v_dir, wn, pom_depth_soil, pom_fade);
	}

	vec3 t_raw = texture(tex_turf, uv_turf).rgb;
	float t_lum = dot(t_raw, vec3(0.2126, 0.7152, 0.0722));
	float t_avg = max(dot(textureLod(tex_turf, uv_turf, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.03);
	float t_det = clamp(t_lum / t_avg, 0.60, 1.42);
	vec3 eff_brow_col = brow_turf_col;
	vec3 macro_turf_tint = vec3(1.0);
	float turf_micro_ao = 0.90;
	vec3 col_turf;
	if (hyperreal_turf_v2 > 0.5) {
		vec4 m_lut_a = texture(noise_macro_lut, v_world_pos.xz * 0.0042);
		vec4 m_lut_b = texture(noise_macro_lut, (v_world_pos.xz + vec2(43.2, 19.7)) * 0.0115);
		float macro_mottle = m_lut_a.r * 0.54 + m_lut_b.g * 0.46;
		macro_turf_tint = mix(vec3(0.86, 0.93, 0.89), vec3(1.12, 1.08, 0.90), macro_mottle);
		float d_r = texture(noise_detail_lut, v_world_pos.xz * 0.19).r;
		float r_det = mix(1.0, t_det, 0.78);
		vec3 deep_rough_ref = srgb_to_linear(vec3(0.142, 0.265, 0.085));
		col_turf = mix(t_raw * vec3(0.46, 0.64, 0.40), deep_rough_ref * r_det, 0.22) * macro_turf_tint;
		col_turf *= mix(0.88, 1.07, d_r);
		turf_micro_ao = clamp(0.74 + r_det * 0.22, 0.58, 1.0);
	} else {
		col_turf = eff_brow_col * t_det;
	}

	float strata = texture(noise_macro_lut, vec2((v_world_pos.x + v_world_pos.z) * 0.08, v_world_pos.y * 0.85)).r;
	float roots = smoothstep(0.62, 0.86, texture(noise_detail_lut, vec2((v_world_pos.x - v_world_pos.z) * 0.55, v_world_pos.y * 0.35)).g);
	vec3 s_raw = texture(tex_soil, uv_soil).rgb;
	// Drive soil shade from the 4K scan's luminance detail (drops the orange clay hue of excavated_soil_wall)
	float s_lum = dot(s_raw, vec3(0.2126, 0.7152, 0.0722));
	float s_avg = max(dot(textureLod(tex_soil, uv_soil, 6.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
	float s_det = clamp(s_lum / s_avg, 0.55, 1.45);
	float soil_t = clamp(strata * 0.42 + (s_det - 0.55) * 0.62, 0.0, 1.0);
	vec3 eff_loam_dark = hyperreal_turf_v2 > 0.5 ? srgb_to_linear(vec3(0.25, 0.21, 0.16)) : loam_dark_col;
	vec3 eff_loam_mid  = hyperreal_turf_v2 > 0.5 ? srgb_to_linear(vec3(0.42, 0.36, 0.27)) : loam_mid_col;
	vec3 col_soil = mix(eff_loam_dark, eff_loam_mid, soil_t) * mix(0.84, 1.06, strata);
	col_soil = mix(col_soil, eff_loam_mid * 1.12, roots * (has_orm_soil ? 0.08 : 0.16));

	vec3 eff_sand_dust = hyperreal_turf_v2 > 0.5 ? (sand_dust_col * biome_sand_tint) : sand_dust_col;
	if (hyperreal_turf_v2 > 0.5) {
		float sand_noise = (texture(noise_detail_lut, v_world_pos.xz * 0.38).r - 0.5) * 0.30;
		// Blend wind-blown warm sand organically up root-loam face & across shallow fairway-entry lips
		float lower_sand_creep = max(0.56, smoothstep(0.02, 0.45, w_sand + sand_noise * 0.45) * 0.82);
		float shallow_lip = smoothstep(0.62, 0.92, abs(wn.y));
		float face_sand_blend = clamp(max(lower_sand_creep, shallow_lip * (0.76 + sand_noise * 0.35)), 0.0, 0.90);
		col_soil = mix(col_soil, eff_sand_dust, face_sand_blend);
	}

	float soil_ao = has_orm_soil ? texture(orm_soil, uv_soil).r : 0.85;
	float soil_rgh = has_orm_soil ? max(texture(orm_soil, uv_soil).g, 0.92) : 0.95;
	float undercut_min = mix(0.62, 0.92, hyperreal_turf_v2);
	float undercut_ao = mix(1.0, undercut_min, smoothstep(0.25, 0.85, w_soil) * (1.0 - w_sand)) * mix(1.0, soil_ao, w_soil * mix(1.0, 0.35, hyperreal_turf_v2));

	vec3 col = col_turf * w_turf + col_soil * w_soil + eff_sand_dust * w_sand;
	vec3 n_t = texture(normal_turf, uv_turf).rgb * 2.0 - 1.0;
	vec3 n_s = texture(normal_soil, uv_soil).rgb * 2.0 - 1.0;
	vec3 n_mix = normalize(n_t * (w_turf + 0.01) + n_s * (w_soil + w_sand));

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
		canopy_vis = clamp(texture(canopy_bent_normal_tex, gi_uv).a, 0.20, 1.0);
	}
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	col *= mix(1.0, 0.60, wet_f) * mix(1.0, cloud_sh, 0.65) * mix(0.76, 1.0, canopy_vis);
	if (hyperreal_turf_v2 > 0.5) {
		// Softly lift curved shadow-facing lip normals toward UP without washing out grass contrast
		vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		NORMAL = normalize(mix(NORMAL, up_view, mix(0.22, 0.14, w_turf) * hyperreal_turf_v2));
		// Subtle warm sand-floor bounce light prevents shadow-facing bunker lips from crushing jet-black
		col += eff_sand_dust * (0.050 * (w_soil + w_sand) * mix(0.55, 1.0, cloud_sh) * mix(1.0, 0.45, wet_f));
	}

	ALBEDO = clamp(col, vec3(0.025), vec3(0.80));
	ROUGHNESS = clamp(mix(0.88, soil_rgh, w_soil) - wet_f * 0.16, 0.72, 0.99);
	SPECULAR = 0.025 + wet_f * 0.06;
	float base_ao = hyperreal_turf_v2 > 0.5 ? mix(turf_micro_ao, undercut_ao, clamp(w_soil + w_sand, 0.0, 1.0)) : undercut_ao;
	AO = clamp(base_ao * mix(1.0, canopy_vis, 0.62), mix(0.36, 0.58, hyperreal_turf_v2), 1.0);
	AO_LIGHT_AFFECT = mix(0.28, 0.48, 1.0 - canopy_vis);
	BACKLIGHT = hyperreal_turf_v2 > 0.5
		? mix(col_turf * 0.065, eff_sand_dust * 0.18, clamp(w_soil + w_sand, 0.0, 1.0)) * mix(0.55, 1.0, cloud_sh)
		: vec3(0.0);
	NORMAL_MAP = n_mix * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.65, 0.42, hyperreal_turf_v2) * mix(1.0, 0.20, smoothstep(14.0, 42.0, cam_dist));
}
