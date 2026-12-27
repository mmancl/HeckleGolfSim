shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Cinema-Realistic 3D Grass, Native Fescue, Seed Stalks & Wildflower Shader
// Iteration 2: All palette uniforms use `: source_color` for exact linear PBR matching
// against `terrain_splat_ultra.gdshader` — lush dark olive roots, sage/olive mid-blades,
// warm golden-wheat tips, delicate thin tan seed panicles, & buttercup/white wildflowers!
// ============================================================================

uniform vec3 root_color : source_color = vec3(0.085, 0.15, 0.055);
uniform vec3 mid_color : source_color = vec3(0.18, 0.29, 0.11);
uniform vec3 tip_color : source_color = vec3(0.28, 0.36, 0.14);
uniform vec3 straw_tip_color : source_color = vec3(0.41, 0.36, 0.18);
uniform vec3 panicle_color : source_color = vec3(0.48, 0.42, 0.23);
uniform vec3 buttercup_color : source_color = vec3(0.95, 0.78, 0.12);
uniform vec3 white_flower_color : source_color = vec3(0.92, 0.93, 0.86);
uniform vec3 flower_center_color : source_color = vec3(0.88, 0.56, 0.08);

uniform float straw_patch_influence : hint_range(0.0, 1.0) = 0.80;
uniform float dry_tip_amount : hint_range(0.0, 1.0) = 0.55;

uniform float roughness : hint_range(0.0, 1.0) = 0.56;
uniform float specular : hint_range(0.0, 1.0) = 0.16;
uniform vec3 backlight_color : source_color = vec3(0.32, 0.48, 0.22);
uniform float backlight_strength : hint_range(0.0, 2.5) = 0.65;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 1.05;
uniform float wind_strength : hint_range(0.0, 0.4) = 0.030;

uniform float max_render_distance : hint_range(5.0, 400.0) = 52.0;
uniform float fade_start_distance : hint_range(3.0, 350.0) = 32.0;
uniform float seed_stalk_probability : hint_range(0.0, 1.0) = 0.18;
uniform float wildflower_probability : hint_range(0.0, 1.0) = 0.26;

uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform sampler2D noise_macro_lut : hint_default_white, filter_linear_mipmap, repeat_enable;

// Phase 4: Synchronized world-space cloud shadows & clamped morning dew/rain wetness
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;
global uniform float ultra_dew_amount;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform bool use_splat_mask = false;
uniform bool mask_allow_fairway = false;
uniform sampler2D splat_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_ultra_rough_map = false;
uniform sampler2D ultra_rough_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_terrain_ao_map = false;
uniform sampler2D terrain_ao_map : hint_default_white, filter_linear, repeat_disable;
uniform vec2 terrain_min_xz = vec2(-500.0, -500.0);
uniform vec2 terrain_size_xz = vec2(1000.0, 1000.0);

varying float v_height_pct;
varying float v_seed;
varying vec3 v_instance_tint;
varying float v_cull_mask;
varying vec2 v_world_xz;
varying vec4 v_vert_color;
varying float v_straw_patch;
varying vec3 v_world_pos;
varying vec3 v_cam_pos;
varying vec3 v_strand_tangent;
varying float v_canopy_floor_ao;
varying float v_terrain_ao;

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

float ultra_fescue_straw_patch(vec2 wp) {
	float n1 = textureLod(noise_macro_lut, wp * 0.011, 0.0).r;
	float n2 = textureLod(noise_macro_lut, (wp + vec2(31.7, 17.3)) * 0.026, 0.0).g;
	return clamp(n1 * 0.68 + n2 * 0.32, 0.0, 1.0);
}

void vertex() {
	v_height_pct = clamp(1.0 - UV.y, 0.0, 1.0);
	vec3 world_origin = MODEL_MATRIX[3].xyz;
	v_world_xz = world_origin.xz;
	v_seed = INSTANCE_CUSTOM.a > 0.001 ? INSTANCE_CUSTOM.a : fract(sin(dot(world_origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	v_instance_tint = INSTANCE_CUSTOM.a > 0.001 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	v_vert_color = COLOR;
	v_straw_patch = ultra_fescue_straw_patch(world_origin.xz);

	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_cam_pos = cam_pos;
	float dist = distance(world_origin, cam_pos);
	float dist_scale = 1.0 - smoothstep(fade_start_distance, max_render_distance, dist);
	float ortho_allow = step(abs(PROJECTION_MATRIX[3][3]), 0.5);

	float surface_allow = 1.0;
	float canopy_floor_ao = 0.0;
	float terrain_ao_val = 1.0;
	if (terrain_size_xz.x > 1.0 && terrain_size_xz.y > 1.0) {
		vec2 uv2 = clamp((world_origin.xz - terrain_min_xz) / terrain_size_xz, vec2(0.0), vec2(1.0));
		if (use_splat_mask) {
			vec4 sp = textureLod(splat_map, uv2, 0.0);
			if (sp.b > 0.46 || sp.r > 0.50 || (!mask_allow_fairway && sp.g > 0.78)) {
				surface_allow = 0.0;
			} else {
				float disallow_gb = max(sp.r, sp.b);
				float allow_gb = 1.0 - smoothstep(0.40, 0.50, disallow_gb);
				float allow_fw = mask_allow_fairway ? 1.0 : (1.0 - smoothstep(0.68, 0.80, sp.g));
				surface_allow = min(allow_gb, allow_fw);
			}
		}
		if (has_ultra_rough_map) {
			vec4 sp_u = textureLod(ultra_rough_map, uv2, 0.0);
			canopy_floor_ao = clamp(sp_u.b, 0.0, 1.0);
			if (canopy_floor_ao > 0.65) {
				float duff_t = clamp((canopy_floor_ao - 0.65) / 0.30, 0.0, 1.0);
				float duff_hash = fract(sin(dot(world_origin.xz, vec2(27.13, 91.71))) * 43758.5453);
				if (duff_hash < duff_t * 0.92) {
					surface_allow = 0.0;
				} else {
					surface_allow *= mix(1.0, 0.55, duff_t);
				}
			}
		}
		if (has_terrain_ao_map) {
			terrain_ao_val = clamp(textureLod(terrain_ao_map, uv2, 0.0).r, 0.0, 1.0);
		}
	}
	v_canopy_floor_ao = canopy_floor_ao;
	v_terrain_ao = terrain_ao_val;

	float elem_allow = 1.0;
	if (COLOR.r >= 0.85) {
		float colony = smoothstep(0.50, 0.76, textureLod(noise_macro_lut, (world_origin.xz + vec2(17.2, 5.9)) * 0.028, 0.0).g);
		float fl_hash = fract(sin(dot(world_origin.xz, vec2(31.7, 61.3)) + COLOR.g * 97.1) * 43758.5453);
		if (fl_hash > wildflower_probability * (0.15 + 1.15 * colony)) {
			elem_allow = 0.0;
		}
	} else if (COLOR.r >= 0.25) {
		float st_hash = fract(sin(dot(world_origin.xz, vec2(19.19, 47.73)) + COLOR.g * 113.1) * 43758.5453);
		float prob = seed_stalk_probability * mix(0.45, 1.35, v_straw_patch);
		if (st_hash > prob) {
			elem_allow = 0.0;
		} else if (VERTEX.y > 0.0) {
			VERTEX.y *= mix(0.86, 1.20, fract(st_hash * 29.3));
		}
	} else if (VERTEX.y > 0.0) {
		float bh = fract(sin(dot(world_origin.xz, vec2(12.9898, 78.233)) + COLOR.g * 83.17) * 43758.5453);
		VERTEX.y *= mix(0.76, 1.24, bh);
	}

	v_cull_mask = dist_scale * surface_allow * ortho_allow * elem_allow;
	VERTEX *= v_cull_mask;

	float flex = v_height_pct * v_height_pct;
	if (COLOR.r >= 0.25 && COLOR.r < 0.85) {
		flex *= 1.15;
	}
	vec2 wind_dir = length(wind_direction) > 0.01 ? normalize(wind_direction) : normalize(vec2(0.85, 0.52));
	float gust_phase = dot(world_origin.xz, wind_dir * 0.20) + TIME * wind_speed + v_seed * 6.28318;
	float gust = sin(gust_phase) * 0.72 + sin(gust_phase * 2.05 + 1.3) * 0.28;
	float sway = gust * wind_strength * flex * v_cull_mask;
	VERTEX.xz += wind_dir * sway;
	VERTEX.y -= abs(sway) * 0.20;

	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 local_tangent = normalize(vec3(-NORMAL.x * 1.4, mix(1.0, 0.55, v_height_pct), -NORMAL.z * 1.4));
	v_strand_tangent = normalize((MODEL_MATRIX * vec4(local_tangent, 0.0)).xyz);

	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), NORMAL, 0.26));
}

void fragment() {
	if (v_cull_mask < 0.02) {
		discard;
	}

	// Balanced Grounding under tree canopies & inside terrain swales (no baked cloud_shade!)
	float canopy_darken = mix(1.0, 0.66, smoothstep(0.08, 0.85, v_canopy_floor_ao));
	float swale_darken = mix(0.76, 1.0, smoothstep(0.25, 0.95, v_terrain_ao));
	float ground_shade = canopy_darken * swale_darken;
	float shadow_backlight_atten = ground_shade * (1.0 - smoothstep(0.10, 0.85, v_canopy_floor_ao) * 0.55);

	if (v_vert_color.r >= 0.85) {
		if (v_vert_color.b >= 0.5) {
			vec2 p_uv = UV * 2.0 - 1.0;
			float r = length(p_uv);
			float ang = atan(p_uv.y, p_uv.x);
			float petal_r = 0.68 + 0.26 * cos(ang * 5.0 + v_seed * 6.28);
			if (r > petal_r) {
				discard;
			}
			float species_n = texture(noise_macro_lut, (v_world_xz + vec2(31.0, 12.0)) * 0.04).r;
			bool is_white = (species_n > 0.76) || (fract(v_seed * 13.7) > 0.84);
			vec3 petal_col = is_white ? white_flower_color : buttercup_color;
			ALBEDO = clamp(mix(flower_center_color, petal_col, smoothstep(0.14, 0.40, r)), vec3(0.03), vec3(0.82));
			ROUGHNESS = 0.72;
			SPECULAR = 0.08;
			AO = 0.95 * mix(0.58, 1.0, ground_shade);
			AO_LIGHT_AFFECT = 0.45;
			BACKLIGHT = petal_col * (0.35 * shadow_backlight_atten);
		} else {
			ALBEDO = clamp(mix(root_color, mid_color, 0.55) * v_instance_tint, vec3(0.03), vec3(0.75));
			ROUGHNESS = 0.84;
			SPECULAR = 0.05;
			AO = mix(0.50, 0.96, v_height_pct) * mix(0.55, 1.0, ground_shade);
			AO_LIGHT_AFFECT = 0.45;
			BACKLIGHT = backlight_color * (0.25 * shadow_backlight_atten);
		}
	} else if (v_vert_color.r >= 0.55) {
		float side_dist = abs(UV.x - 0.5) * 2.0;
		float plume_v = clamp(v_vert_color.b, 0.0, 1.0);
		float feather_edge = 0.82 * sin(plume_v * 3.14159) * (0.62 + 0.38 * sin(plume_v * 28.0 + v_seed * 9.0));
		if (side_dist > max(feather_edge, 0.18)) {
			discard;
		}
		vec3 plume_col = mix(straw_tip_color * 0.88, panicle_color * 1.12, v_straw_patch * 0.60 + plume_v * 0.40);
		ALBEDO = clamp(plume_col, vec3(0.03), vec3(0.80));
		ROUGHNESS = 0.82;
		SPECULAR = 0.06;
		AO = 0.92 * mix(0.56, 1.0, ground_shade);
		AO_LIGHT_AFFECT = 0.45;
		BACKLIGHT = panicle_color * (backlight_strength * 0.78 * shadow_backlight_atten);
	} else if (v_vert_color.r >= 0.25) {
		vec3 culm_col = mix(mid_color, straw_tip_color, smoothstep(0.20, 0.95, v_height_pct) * (0.55 + 0.45 * v_straw_patch));
		ALBEDO = clamp(culm_col * v_instance_tint, vec3(0.03), vec3(0.80));
		ROUGHNESS = 0.80;
		SPECULAR = 0.06;
		AO = mix(0.48, 1.0, v_height_pct) * mix(0.55, 1.0, ground_shade);
		AO_LIGHT_AFFECT = 0.50;
		BACKLIGHT = backlight_color * (backlight_strength * 0.58 * shadow_backlight_atten);
	} else {
		float patch_straw = v_straw_patch * straw_patch_influence;
		vec3 local_mid = mix(mid_color, mix(mid_color, straw_tip_color * 0.92, 0.48), patch_straw);
		vec3 local_tip = mix(tip_color, straw_tip_color * 1.08, clamp(patch_straw * 0.82 + dry_tip_amount * 0.32, 0.0, 1.0));

		vec3 blade_col = mix(root_color, local_mid, smoothstep(0.0, 0.48, v_height_pct));
		blade_col = mix(blade_col, local_tip, smoothstep(0.46, 0.98, v_height_pct));

		float blade_dry_seed = v_vert_color.b;
		if (dry_tip_amount > 0.05 && blade_dry_seed > (1.0 - dry_tip_amount * 0.36)) {
			float dry_blend = smoothstep(0.22, 0.85, v_height_pct);
			blade_col = mix(blade_col, straw_tip_color * 1.04, dry_blend * (0.50 + 0.38 * patch_straw));
		}

		blade_col *= v_instance_tint;

		float blade_noise = fract(sin(v_seed * 43.12 + v_vert_color.g * 19.3) * 43758.5453);
		blade_col *= (0.91 + 0.18 * blade_noise);

		float blade_center_dist = abs(UV.x - 0.5) * 2.0;
		float rib = 1.0 - smoothstep(0.0, 0.45, blade_center_dist);
		blade_col *= (0.96 + 0.08 * rib);

		// Physical backlit translucency routed strictly through BACKLIGHT (zero additive albedo glare!)
		vec3 light_dir = normalize(-sun_direction);
		vec3 view_dir = normalize(v_cam_pos - v_world_pos);
		vec3 half_vec = normalize(light_dir + view_dir);
		vec3 strand_t = normalize(v_strand_tangent);
		float t_dot_h = dot(strand_t, half_vec);
		float kajiya_spec = pow(sqrt(max(0.0, 1.0 - t_dot_h * t_dot_h)), 18.0);
		float grazing_view = smoothstep(0.20, 0.85, 1.0 - clamp(abs(view_dir.y), 0.0, 1.0));
		float sun_elev = smoothstep(0.04, 0.25, light_dir.y);
		float tip_mask = smoothstep(0.45, 0.96, v_height_pct);
		float strand_rim = kajiya_spec * grazing_view * tip_mask * shadow_backlight_atten * sun_elev;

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
		float dew_f = clamp(ultra_dew_amount, 0.0, 1.0) * smoothstep(0.65, 0.98, v_height_pct);
		blade_col *= mix(1.0, cloud_sh, 0.65) * mix(1.0, 0.80, wet_f);

		ALBEDO = clamp(blade_col, vec3(0.025), vec3(0.76));
		ROUGHNESS = clamp(max(mix(roughness + 0.16, roughness + 0.04, v_height_pct), 0.72) - wet_f * 0.06, 0.66, 0.96);
		SPECULAR = clamp((specular * 0.55 * v_height_pct * ground_shade + strand_rim * 0.08) * mix(0.4, 1.0, cloud_sh) + dew_f * 0.05, 0.02, 0.20);
		AO = clamp(mix(0.44, 1.0, smoothstep(0.0, 0.62, v_height_pct)) * mix(0.58, 1.0, ground_shade), 0.0, 1.0);
		AO_LIGHT_AFFECT = 0.36;
		BACKLIGHT = backlight_color * backlight_strength * (0.30 + 0.70 * v_height_pct) * shadow_backlight_atten * cloud_sh;
	}
}
