shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Recessed 3D Bunker Shader (Phase 2 Physical PBR)
//   - Zero baked cloud_shade or analytic gnoise() (uses packed noise LUTs)
//   - 8-step Parallax Occlusion Mapping (0-18m) on sand rake furrows
//   - Optional 4K ORM pack support + strict >=0.86 sand roughness floor
// Vertex COLOR encoding:
//   COLOR.r = Sand basin floor weight
//   COLOR.g = Recessed steep earth/soil bevel lip weight
//   COLOR.b = Outer rough turf collar weight
//   COLOR.a = Outer feather alpha
// ============================================================================

uniform sampler2D tex_sand : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_sand : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rough : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_sand : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_orm_sand = false;
uniform sampler2D noise_macro_lut  : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail_lut : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D hex_noise_lut    : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 sand_cream_col : source_color = vec3(0.76, 0.71, 0.60);
uniform vec3 sand_warm_col  : source_color = vec3(0.64, 0.58, 0.46);
uniform vec3 soil_bevel_col : source_color = vec3(0.36, 0.30, 0.21);
uniform vec3 soil_dark_col  : source_color = vec3(0.22, 0.17, 0.12);
uniform vec3 turf_collar_col : source_color = vec3(0.16, 0.25, 0.09);
uniform float pom_depth_sand : hint_range(0.0, 0.08) = 0.032;
uniform float hyperreal_turf_v2 : hint_range(0.0, 1.0) = 1.0;
uniform vec3 biome_sand_tint : source_color = vec3(1.0, 0.97, 0.91);

// Phase 4: Synchronized cloud shadows, canopy GI, planar clip & weather wetness
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;
global uniform bool ultra_planar_clip_active;
global uniform float ultra_water_clip_y;
global uniform vec3 ultra_refl_cam_pos;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D canopy_bent_normal_tex : hint_default_white, filter_linear, repeat_disable;
uniform vec4 canopy_gi_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool has_canopy_gi = false;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_vert_color;
varying vec3 v_cam_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vert_color = COLOR;
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
}

vec2 pom_sand_8step(vec2 uv, vec3 v_dir, vec3 wn, float depth_m, float pom_fade) {
	float eff = depth_m * pom_fade;
	if (eff <= 0.0005 || !has_orm_sand) {
		return uv;
	}
	vec3 up_ref = abs(wn.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	vec3 t_vec = normalize(cross(up_ref, wn));
	vec3 b_vec = normalize(cross(wn, t_vec));
	vec3 v_ts = vec3(dot(v_dir, t_vec), dot(v_dir, b_vec), max(dot(v_dir, wn), 0.38));
	const int STEPS = 8;
	float layer_step = 1.0 / float(STEPS);
	vec2 d_uv = (v_ts.xy / v_ts.z) * eff * layer_step;
	vec2 cur_uv = uv;
	float cur_layer = 0.0;
	float cur_h = 1.0 - texture(orm_sand, cur_uv).b;
	for (int i = 0; i < STEPS; i++) {
		if (cur_layer >= cur_h) break;
		cur_uv -= d_uv;
		cur_h = 1.0 - texture(orm_sand, cur_uv).b;
		cur_layer += layer_step;
	}
	vec2 prev_uv = cur_uv + d_uv;
	float prev_h = 1.0 - texture(orm_sand, prev_uv).b;
	float after_d = cur_h - cur_layer;
	float before_d = prev_h - (cur_layer - layer_step);
	float wt = clamp(after_d / max(after_d - before_d, 0.0001), 0.0, 1.0);
	return mix(cur_uv, prev_uv, wt);
}

void fragment() {
	float alpha = clamp(v_vert_color.a, 0.0, 1.0);
	if (alpha < 0.02) {
		discard;
	}

	float w_sand = v_vert_color.r;
	float w_lip  = v_vert_color.g;
	float w_turf = v_vert_color.b;
	float tot = max(w_sand + w_lip + w_turf, 0.001);
	w_sand /= tot;
	w_lip  /= tot;
	w_turf /= tot;

	float cam_dist = distance(v_world_pos, v_cam_pos);
	float pom_fade = 1.0 - smoothstep(mix(10.0, 13.0, hyperreal_turf_v2), mix(18.0, 22.0, hyperreal_turf_v2), cam_dist);
	float near_fade = 1.0 - smoothstep(8.0, 52.0, cam_dist);
	float world_px = max(length(dFdx(v_world_pos.xz)), length(dFdy(v_world_pos.xz)));
	vec3 v_dir = normalize(v_cam_pos - v_world_pos);
	vec3 wn = normalize(v_world_normal);

	vec2 uv_sand = v_world_pos.xz * 0.55;
	if (w_sand > 0.05 && pom_fade > 0.01) {
		uv_sand = pom_sand_8step(uv_sand, v_dir, wn, pom_depth_sand, pom_fade);
	}
	vec2 uv_turf = v_world_pos.xz * 0.38;

	vec4 m_lut = texture(noise_macro_lut, v_world_pos.xz * 0.018);
	vec4 m_lut_w = texture(noise_macro_lut, v_world_pos.xz * 0.0045);
	vec4 d_lut = texture(noise_detail_lut, v_world_pos.xz * 0.24);
	vec4 h_lut = texture(hex_noise_lut, v_world_pos.xz * 0.12);

	vec3 s_tex = texture(tex_sand, uv_sand).rgb;
	float s_luma = dot(s_tex, vec3(0.2126, 0.7152, 0.0722));
	float s_avg = max(dot(textureLod(tex_sand, uv_sand, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.05);
	float s_detail = clamp(s_luma / s_avg, 0.84, 1.16);
	vec3 col_sand = has_orm_sand
		? s_tex * mix(0.92, 1.04, m_lut.r)
		: mix(sand_warm_col, sand_cream_col, 0.55 + m_lut.r * 0.45) * s_detail;

	vec3 n_sand = texture(normal_sand, uv_sand).rgb * 2.0 - 1.0;
	n_sand = normalize(vec3(n_sand.xy * 0.90, max(n_sand.z, 0.65)));

	float sand_ao = has_orm_sand ? texture(orm_sand, uv_sand).r : 0.95;
	float sand_rgh = has_orm_sand ? max(texture(orm_sand, uv_sand).g, 0.86) : 0.90;

	if (hyperreal_turf_v2 > 0.5) {
		// Single-source-of-truth raking: baked 2K texture handles close detail; gentle broad pass ridges carry out to 95m
		vec2 sweep_dir = vec2(0.76, -0.65);
		float c_sweep = dot(v_world_pos.xz, sweep_dir) + (m_lut_w.g - 0.5) * 3.8 + (m_lut.r - 0.5) * 0.65;
		float fw_rake = max(fwidth(c_sweep), world_px);
		float broad_nyq = 1.0 - smoothstep(0.065, 0.175, fw_rake);
		float broad_in = smoothstep(8.0, 20.0, cam_dist);
		float broad_fade = (1.0 - smoothstep(44.0, 95.0, cam_dist)) * broad_nyq * broad_in;

		// Subtle wind-drift & wear smoothing pockets (stronger near shallow rim)
		float drift_n = smoothstep(0.28, 0.78, m_lut.g * 0.55 + h_lut.r * 0.45);
		float margin_bias = smoothstep(0.05, 0.45, w_lip);
		float rake_amp = 1.0 - clamp(drift_n * 0.35 + margin_bias * drift_n * 0.30, 0.0, 0.65);

		float p_broad = c_sweep * 18.48;
		float broad_wave = sin(p_broad);

		col_sand *= 1.0 + (broad_wave * 0.022 * broad_fade) * rake_amp;
		vec2 rake_n = sweep_dir * (cos(p_broad) * 0.08 * broad_fade) * rake_amp;
		n_sand = normalize(vec3(n_sand.xy * 0.74 + rake_n, max(n_sand.z, 0.72)));
		sand_ao = clamp(sand_ao * (1.0 + (broad_wave * 0.025 * broad_fade) * rake_amp), 0.58, 1.0);

		// Damp lower rim darkening driven by w_lip
		float damp_rim = smoothstep(0.04, 0.48, w_lip) * smoothstep(0.15, 0.75, w_sand);
		col_sand *= mix(vec3(1.0), vec3(0.87, 0.85, 0.81), damp_rim);
	}

	float strata = texture(noise_macro_lut, vec2((v_world_pos.x + v_world_pos.z) * 0.12, v_world_pos.y * 0.90)).r;
	vec3 col_lip = mix(soil_dark_col, soil_bevel_col, strata * 0.65 + d_lut.r * 0.35);
	col_lip = mix(col_lip, col_sand * 0.88, smoothstep(0.16, 0.72, w_sand) * 0.70);
	vec3 n_lip = normalize(vec3((d_lut.b - 0.5) * 0.65, (d_lut.a - 0.5) * 0.65, 0.92));

	vec3 r_tex = texture(tex_rough, uv_turf).rgb;
	float r_avg = max(dot(textureLod(tex_rough, uv_turf, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
	float r_detail = clamp(dot(r_tex, vec3(0.2126, 0.7152, 0.0722)) / r_avg, 0.55, 1.48);
	vec3 col_turf = turf_collar_col * r_detail * (0.90 + 0.20 * d_lut.g);
	vec3 n_turf = mix(vec3(0.0, 0.0, 1.0), texture(normal_rough, uv_turf).rgb * 2.0 - 1.0, 0.62);

	float edge_jit = (d_lut.r - 0.5) * 0.24 + (d_lut.g - 0.5) * 0.10;
	float lip_patch = smoothstep(0.18, 0.82, m_lut.g);
	float lip_m = smoothstep(0.28, 0.64, w_lip + edge_jit * 0.85);
	float turf_m = smoothstep(0.12, 0.56, w_turf + edge_jit * 0.70);

	vec3 final_col = mix(col_sand, col_lip, lip_m * mix(0.16, 0.34, lip_patch));
	final_col = mix(final_col, col_turf, turf_m);

	float undercut_ao = clamp((w_lip - 0.10) * (0.55 + w_sand * 0.95), 0.0, 1.0) * (1.0 - turf_m * 0.85);
	vec2 view_xz = length(v_dir.xz) > 0.001 ? normalize(v_dir.xz) : vec2(0.0, 1.0);
	float glint_cell = texture(hex_noise_lut, (v_world_pos.xz - view_xz * 0.035) * 0.42).a;
	float sparkle = hyperreal_turf_v2 > 0.5
		? (smoothstep(0.90, 0.992, glint_cell) * w_sand * (1.0 - smoothstep(5.0, 30.0, cam_dist)))
		: (smoothstep(0.92, 0.99, h_lut.a) * w_sand * near_fade);

	vec3 final_n = normalize(mix(mix(n_sand, n_lip, lip_m), n_turf, turf_m));

	if (ultra_planar_clip_active && length(INV_VIEW_MATRIX[3].xyz - ultra_refl_cam_pos) < 0.35 && v_world_pos.y < (ultra_water_clip_y - 0.04)) {
		discard;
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
		canopy_vis = clamp(texture(canopy_bent_normal_tex, gi_uv).a, 0.20, 1.0);
	}

	// Phase 4 subtle warm sunlit cream tuning + rain darkening of porous silica sand
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	vec3 dry_sand_tint = hyperreal_turf_v2 > 0.5 ? mix(biome_sand_tint, vec3(1.0), turf_m) : vec3(1.0, 0.97, 0.92);
	final_col *= mix(dry_sand_tint, vec3(0.62, 0.58, 0.53), wet_f) * mix(1.0, cloud_sh, 0.65) * mix(0.78, 1.0, canopy_vis);

	ALBEDO = clamp(final_col, vec3(0.03), vec3(0.78));
	ALPHA = alpha;
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.75, 0.92, max(lip_m, turf_m));
	float rgh_floor = hyperreal_turf_v2 > 0.5 ? mix(0.86, 0.74, wet_f * 0.65) : 0.72;
	ROUGHNESS = clamp(mix(mix(sand_rgh, 0.78, wet_f * 0.65), 0.94, max(lip_m, turf_m)), rgh_floor, 0.98);
	float sun_glint_gate = hyperreal_turf_v2 > 0.5 ? smoothstep(0.50, 0.95, cloud_sh) : mix(0.4, 1.0, cloud_sh);
	SPECULAR = clamp(mix(0.05 * mix(0.4, 1.0, cloud_sh) + sparkle * 0.09 * sun_glint_gate, 0.03 * mix(0.4, 1.0, cloud_sh), max(lip_m, turf_m)), 0.02, 0.16);
	AO = clamp(mix(sand_ao, 1.0, turf_m) * (1.0 - undercut_ao * 0.45) * mix(1.0, canopy_vis, 0.60), 0.40, 1.0);
	AO_LIGHT_AFFECT = mix(0.28, 0.46, 1.0 - canopy_vis);
}
