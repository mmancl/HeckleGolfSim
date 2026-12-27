shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Phase 1 Regional Background DEM Skirt Shader (20-30 km real topography)
// Participates 100% in unified atmospheric fog and aerial perspective.
// Combines real de-lighted regional aerial color drape (when cached) with
// biome/slope/elevation landcover tinting so background hills read as forested
// mountain ridges & lakes — never bare smooth green hills or un-fogged cutouts.
// ============================================================================

uniform sampler2D tex_ground : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_regional_aerial : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_regional_aerial = false;

uniform vec3 forest_dark_col : source_color = vec3(0.085, 0.145, 0.082);
uniform vec3 forest_mid_col  : source_color = vec3(0.145, 0.215, 0.105);
uniform vec3 meadow_col      : source_color = vec3(0.175, 0.255, 0.115);
uniform vec3 rock_dark_col   : source_color = vec3(0.18, 0.19, 0.21);
uniform vec3 rock_light_col  : source_color = vec3(0.32, 0.33, 0.35);
uniform vec3 water_deep_col  : source_color = vec3(0.06, 0.15, 0.22);

uniform float dem_min_elevation = 0.0;
uniform float dem_max_elevation = 600.0;
uniform float dem_water_level = -99999.0;
uniform vec2 course_center_xz = vec2(0.0);

// Phase 4: Synchronized world-space cloud shadows & planar water clip
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform bool ultra_planar_clip_active;
global uniform float ultra_water_clip_y;
global uniform vec3 ultra_refl_cam_pos;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_vert_col;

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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vert_col = COLOR;
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	float flatness = clamp(wn.y, 0.0, 1.0);
	float slope = 1.0 - flatness;
	float elev_span = max(dem_max_elevation - dem_min_elevation, 40.0);
	float elev_n = clamp((v_world_pos.y - dem_min_elevation) / elev_span, 0.0, 1.0);

	// Multi-scale forest canopy breakup prevents smooth cartoon hillsides
	float n_macro = gnoise(v_world_pos.xz * 0.0018) * 0.55 + gnoise(v_world_pos.xz * 0.0065 + vec2(5.1, 13.7)) * 0.45;
	float n_canopy = gnoise(v_world_pos.xz * 0.038 + vec2(11.3, 4.7)) * 0.5 + 0.5;
	vec3 g_tex = texture(tex_ground, v_world_pos.xz * 0.032).rgb;
	float g_avg = max(dot(textureLod(tex_ground, v_world_pos.xz * 0.032, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.04);
	float micro_det = clamp(dot(g_tex, vec3(0.2126, 0.7152, 0.0722)) / g_avg, 0.78, 1.24);

	float forest_mask = smoothstep(-0.28, 0.35, n_macro + elev_n * 0.35);
	vec3 bio_col = mix(meadow_col, mix(forest_dark_col, forest_mid_col, n_canopy), forest_mask) * micro_det;

	// Steep cliff & ridge rock exposure
	float rock_mask = smoothstep(0.26, 0.52, slope + n_macro * 0.08 + elev_n * 0.14);
	vec3 rock_col = mix(rock_dark_col, rock_light_col, clamp(n_canopy * 0.65 + n_macro * 0.35 + 0.25, 0.0, 1.0));
	bio_col = mix(bio_col, rock_col, rock_mask);

	// Subtle procedural canopy bump relief on forested hills so sunlight carves trees & ridges
	float dx = gnoise((v_world_pos.xz + vec2(18.0, 0.0)) * 0.032) - gnoise((v_world_pos.xz - vec2(18.0, 0.0)) * 0.032);
	float dz = gnoise((v_world_pos.xz + vec2(0.0, 18.0)) * 0.032) - gnoise((v_world_pos.xz - vec2(0.0, 18.0)) * 0.032);
	float bump_amt = mix(0.22, 0.08, smoothstep(4500.0, 16000.0, length(v_world_pos.xz - course_center_xz)));
	vec3 pert_n = normalize(wn + vec3(dx, 0.0, dz) * bump_amt * (1.0 - v_vert_col.g));
	NORMAL = (VIEW_MATRIX * vec4(pert_n, 0.0)).xyz;

	vec3 col = bio_col;
	float roughness = mix(0.95, 0.86, rock_mask);
	float spec = 0.03;

	if (has_regional_aerial) {
		vec3 aer = texture(tex_regional_aerial, UV).rgb;
		float aer_luma = dot(aer, vec3(0.2126, 0.7152, 0.0722));
		// Match course outer border seamlessly right from seam vertex (r=0) into distant hills
		float aerial_w = mix(0.62, 0.90, smoothstep(0.0, 0.28, v_vert_col.r));
		// Desaturate extreme hues slightly so distant mountains blend naturally with unified fog
		vec3 aer_nat = mix(vec3(aer_luma), aer, 0.86) * mix(0.92, 1.08, n_canopy);
		col = mix(col, aer_nat, aerial_w);
		// Preserve deep specular response on real regional lake pixels (blue hue + flat basin)
		float blue_dom = clamp((aer.b - max(aer.r, aer.g) * 0.82) * 3.5, 0.0, 1.0);
		float lake_mask = max(v_vert_col.g, blue_dom * smoothstep(0.985, 0.999, flatness) * smoothstep(0.05, 0.35, v_vert_col.r));
		roughness = mix(roughness, 0.14, lake_mask);
		spec = mix(spec, 0.45, lake_mask);
	} else if (v_vert_col.g > 0.1) {
		col = mix(col, water_deep_col, v_vert_col.g * 0.92);
		roughness = mix(roughness, 0.14, v_vert_col.g);
		spec = mix(spec, 0.42, v_vert_col.g);
	}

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
	ALBEDO = clamp(col * mix(1.0, cloud_sh, 0.65), 0.0, 1.0);
	ROUGHNESS = roughness;
	SPECULAR = spec;
}
