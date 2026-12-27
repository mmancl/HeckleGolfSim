shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Hyperreal v4 Botanical Bark Shader (Side-by-side with Classic v3)
//   - Consumes Cycles-baked root/crotch/canopy AO in COLOR.r + synchronized
//     trunk/limb wind weights in COLOR.g/a matching foliage_ultra_v4.gdshader.
//   - Steep Parallax Occlusion Mapping (5-step raymarch < 24m) for deep bark
//     plates & fissures on hero foreground pines and aspen trunks.
//   - Damp mossy root-collar height blend grounding trees into terrain slopes.
// ============================================================================

uniform int species_mode : hint_range(0, 2) = 0; // 0=pine/conifer, 1=aspen/birch, 2=oak/hardwood

uniform sampler2D tex_bark_albedo    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_normal    : hint_normal,  filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_height    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bark_roughness : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_macro_lut    : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform vec3 bark_tint : source_color = vec3(0.92, 0.90, 0.86);
uniform vec3 fissure_tint : source_color = vec3(0.11, 0.09, 0.07);
uniform vec3 moss_root_col : source_color = vec3(0.11, 0.15, 0.07);
uniform vec3 lichen_col : source_color = vec3(0.40, 0.44, 0.36);

uniform float bark_bump_depth : hint_range(0.0, 2.5) = 1.55;
uniform float parallax_depth : hint_range(0.0, 0.06) = 0.028;
uniform float roughness_base : hint_range(0.6, 1.0) = 0.90;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 0.72;
uniform float wind_strength : hint_range(0.0, 0.30) = 0.032;

global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;
uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_local_pos;
varying vec3 v_world_pos;
varying vec3 v_world_norm;
varying float v_tree_seed;
varying float v_cam_dist;
varying float v_baked_ao;

void vertex() {
	v_local_pos = VERTEX;
	v_baked_ao = clamp(COLOR.r > 0.01 ? COLOR.r : 1.0, 0.0, 1.0);
	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 inst_origin = MODEL_MATRIX[3].xyz;
	v_tree_seed = (INSTANCE_CUSTOM.a > 0.001)
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(inst_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);

	float approx_dist = distance(inst_origin, cam_pos);
	if (wind_strength > 0.0001 && approx_dist < 105.0) {
		vec2 wdir = (length(wind_direction) > 0.01) ? normalize(wind_direction) : vec2(0.85, 0.52);
		float h_flex = clamp(VERTEX.y / 14.0, 0.0, 1.0);
		h_flex *= h_flex;
		float tree_phase = dot(inst_origin.xz, vec2(0.07, 0.05)) + v_tree_seed * 6.283185;
		float dist_fade = 1.0 - smoothstep(42.0, 105.0, approx_dist);
		float macro_gust = sin(TIME * wind_speed + tree_phase) * 0.72 + sin(TIME * (wind_speed * 1.48) + tree_phase * 1.3) * 0.28;
		float trunk_sway = macro_gust * wind_strength * h_flex * dist_fade;
		VERTEX.xz += wdir * trunk_sway;
		VERTEX.y -= abs(trunk_sway) * 0.05;

		float b_flex = clamp(COLOR.g, 0.0, 1.0);
		float b_phase = tree_phase + COLOR.a * 6.283185;
		float limb_gust = sin(TIME * (wind_speed * 1.85) + b_phase) * 0.65 + cos(TIME * (wind_speed * 2.6) + b_phase * 0.7) * 0.35;
		VERTEX.xz += wdir * (limb_gust * wind_strength * 0.48 * b_flex * dist_fade);
		VERTEX.y += limb_gust * wind_strength * 0.16 * b_flex * dist_fade;
	}

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_cam_dist = distance(v_world_pos, cam_pos);
}

void fragment() {
	vec2 uv_base = UV * uv_scale + vec2(v_tree_seed * 1.73, v_tree_seed * 3.19);
	float pom_fade = 1.0 - smoothstep(8.0, 24.0, v_cam_dist);
	float eff_pom = parallax_depth * pom_fade;
	vec2 uv_main = uv_base;
	if (eff_pom > 0.0005) {
		vec3 view_ts = normalize(vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), max(dot(VIEW, NORMAL), 0.24)));
		const int STEPS = 5;
		float layer_depth = 1.0 / float(STEPS);
		vec2 delta_uv = (view_ts.xy / max(view_ts.z, 0.38)) * eff_pom * layer_depth;
		vec2 cur_uv = uv_base;
		float cur_layer = 0.0;
		float cur_h = 1.0 - texture(tex_bark_height, cur_uv).r;
		for (int i = 0; i < STEPS; i++) {
			if (cur_layer >= cur_h) break;
			cur_uv -= delta_uv;
			cur_h = 1.0 - texture(tex_bark_height, cur_uv).r;
			cur_layer += layer_depth;
		}
		vec2 prev_uv = cur_uv + delta_uv;
		float after_d = cur_h - cur_layer;
		float before_d = (1.0 - texture(tex_bark_height, prev_uv).r) - (cur_layer - layer_depth);
		uv_main = mix(cur_uv, prev_uv, clamp(after_d / max(after_d - before_d, 0.0001), 0.0, 1.0));
	}

	vec3 alb = texture(tex_bark_albedo, uv_main).rgb;
	vec3 nrm = texture(tex_bark_normal, uv_main).rgb * 2.0 - 1.0;
	float bh = texture(tex_bark_height, uv_main).r;
	float br = texture(tex_bark_roughness, uv_main).r;

	float macro_n = texture(noise_macro_lut, vec2(v_world_pos.x * 0.05 + v_world_pos.z * 0.05, v_local_pos.y * 0.06)).r;
	vec3 col = alb * bark_tint * mix(0.86, 1.12, macro_n);

	if (species_mode == 1) {
		// Aspen / Birch: chalky silver-cream upper bark + dark craggy corky base (0..1.8m)
		float base_jit = (texture(noise_macro_lut, vec2(UV.x * 0.35 + v_tree_seed * 0.7, v_local_pos.y * 0.14)).g - 0.5) * 0.90;
		float lower_crag = 1.0 - smoothstep(0.30, 1.80, v_local_pos.y + base_jit);
		vec3 dark_base = mix(fissure_tint, col * vec3(0.30, 0.28, 0.26), bh);
		col = mix(col, dark_base, lower_crag * 0.86);
	} else {
		// Desaturate slightly toward weathered grey-umber & deepen real bark fissures
		float bl = dot(col, vec3(0.2126, 0.7152, 0.0722));
		col = mix(vec3(bl), col, species_mode == 0 ? 0.70 : 0.78);
		col = mix(col * 0.42, col, smoothstep(0.06, 0.44, bh));
	}

	// Subtle woodland lichen on shaded side + damp moss collar near soil
	float lichen_n = texture(noise_macro_lut, vec2(uv_base.x * 0.3 + v_tree_seed, uv_base.y * 0.24)).g;
	float shade_side = smoothstep(-0.15, 0.65, -v_world_norm.x * 0.6 - v_world_norm.z * 0.8);
	float lichen_m = smoothstep(0.74, 0.90, lichen_n) * smoothstep(0.45, 0.82, bh) * shade_side * smoothstep(0.9, 3.2, v_local_pos.y);
	col = mix(col, lichen_col * (0.78 + 0.28 * bh), lichen_m * (species_mode == 1 ? 0.14 : 0.26));

	float root_raw = 1.0 - smoothstep(-0.12, 0.95, v_local_pos.y + (texture(noise_macro_lut, v_world_pos.xz * 0.26).g - 0.5) * 0.48);
	col = mix(col, moss_root_col * (0.65 + 0.42 * bh), clamp(root_raw * (0.55 + (1.0 - bh) * 0.6), 0.0, 1.0) * 0.58);

	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = v_world_pos.xz + c_to_sun.xz * ((ultra_cloud_altitude - v_world_pos.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	ALBEDO = clamp(col * mix(1.0, 0.66, wet_f) * mix(1.0, cloud_sh, 0.55), vec3(0.02), vec3(0.76));
	NORMAL_MAP = normalize(vec3(nrm.xy, max(nrm.z, 0.32))) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = bark_bump_depth * (1.0 - smoothstep(22.0, 95.0, v_cam_dist) * 0.50);
	ROUGHNESS = clamp(max(br, roughness_base * 0.90) - wet_f * 0.18, 0.58, 0.98);
	SPECULAR = 0.03 + wet_f * 0.10;
	AO = clamp(mix(0.46, 1.0, bh) * mix(0.55, 1.0, v_baked_ao) * mix(0.58, 1.0, 1.0 - root_raw), 0.34, 1.0);
	AO_LIGHT_AFFECT = 0.45;
}
