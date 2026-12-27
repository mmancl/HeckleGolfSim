shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Golf Pond & Lake Water Shader (Phase 4.4 Overhaul)
//   - REMOVED specular_disabled (direct sun glints now respect real tree shadows!)
//   - REMOVED slow 48-step linear SSR raymarch loop
//   - Half-Res Planar Reflection SubViewport Camera sampling via exact
//     refl_view_proj matrix (mirrors tall overhanging trees, clubhouses, bridges,
//     clouds & hills completely — even above top of main viewport!)
//   - Wind-fetch animated Gerstner/FBM capillary ripples (calm glassy coves vs
//     breezy open-water bands) + raindrop impact ripple rings during rain
//   - Physical Schlick Fresnel (F0 = 0.02), Beer-Lambert depth absorption over
//     Phase 1 carved pond beds, shallow underwater caustics (< 1.2m),
//     lapping shoreline foam, and synchronized global cloud shadows
// ============================================================================

global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

// Planar reflection camera outputs (driven by UltraPlanarWater)
uniform sampler2D planar_refl_tex : hint_default_black, repeat_disable, filter_linear_mipmap;
uniform mat4 refl_view_proj = mat4(1.0);
uniform float planar_water_y = 0.0;
uniform bool has_planar_reflection = false;
uniform bool refl_flip_y = true;
uniform float planar_reflection_strength : hint_range(0.0, 1.0) = 0.96;

uniform float depth_fade_distance : hint_range(0.0, 10.0) = 1.8;
uniform float absorbance : hint_range(0.0, 10.0) = 2.6;

uniform vec3 shallow_color : source_color = vec3(0.062, 0.112, 0.088);
uniform vec3 deep_color : source_color = vec3(0.016, 0.042, 0.056);

uniform float foam_amount : hint_range(0.0, 2.0) = 0.09;
uniform vec3 foam_color : source_color = vec3(0.60, 0.64, 0.58);
uniform sampler2D foam_noise : hint_default_white;

uniform float roughness : hint_range(0.0, 1.0) = 0.032;

uniform sampler2D wave_texture;
uniform float wave_scale = 8.0;
uniform float height_scale = 0.016;
varying float wave_height;
varying vec3 uv_world_pos;

uniform sampler2D normal1;
uniform vec2 wave_dir1 = vec2(1.0, 0.35);
uniform sampler2D normal2;
uniform vec2 wave_dir2 = vec2(-0.45, 0.9);
uniform float wave_speed : hint_range(0.0, 0.2) = 0.014;

uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform vec3 sky_zenith_color : source_color = vec3(0.24, 0.48, 0.82);
uniform vec3 sky_horizon_color : source_color = vec3(0.60, 0.76, 0.92);
uniform vec3 bank_ambient_color : source_color = vec3(0.040, 0.068, 0.045);
uniform float ripple_strength : hint_range(0.0, 2.0) = 1.0;
uniform sampler2D sky_panorama : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform bool has_sky_panorama = false;
uniform float sky_rotation_rad = 0.0;
uniform float sky_exposure : hint_range(0.1, 4.0) = 1.02;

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

float sample_ultra_cloud_shadow(vec3 world_pos) {
	if (ultra_cloud_shadow_strength <= 0.005) {
		return 1.0;
	}
	vec3 to_sun = normalize(-ultra_cloud_sun_dir);
	float dy = max(to_sun.y, 0.12);
	vec2 hit_xz = world_pos.xz + to_sun.xz * ((ultra_cloud_altitude - world_pos.y) / dy);
	vec2 c_uv = hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
	float s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
	float thresh = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
	float occ = smoothstep(thresh, thresh + 0.24, s);
	return 1.0 - occ * ultra_cloud_shadow_strength;
}

// Expanding concentric raindrop ripples across water surface when raining
vec2 compute_rain_ripples(vec2 wp, float t, float wet) {
	if (wet <= 0.08) {
		return vec2(0.0);
	}
	vec2 acc = vec2(0.0);
	for (int layer = 0; layer < 2; layer++) {
		float scale = (layer == 0) ? 1.85 : 2.95;
		vec2 cell_uv = wp * scale + vec2(float(layer) * 17.3, float(layer) * 9.1);
		vec2 id = floor(cell_uv);
		vec2 f = fract(cell_uv) - 0.5;
		vec2 rnd = hash2(id) * 0.5 + 0.5;
		vec2 center = (rnd - 0.5) * 0.42;
		float phase = fract(t * (1.15 + rnd.x * 0.45) + rnd.y);
		vec2 d = f - center;
		float dist = length(d) + 0.0001;
		float ring_r = phase * 0.48;
		float ring = exp(-abs(dist - ring_r) * 28.0) * sin((dist - ring_r) * 52.0) * (1.0 - phase);
		acc += (d / dist) * ring;
	}
	return acc * 0.032 * smoothstep(0.08, 0.65, wet);
}

vec2 compute_ripple_slope(vec2 wp, float t, float cam_dist, float wind_patch) {
	vec2 off1 = (t * wave_dir1) * wave_speed;
	vec2 off2 = (t * wave_dir2) * wave_speed;
	vec3 n1 = texture(normal1, wp / max(wave_scale, 1.0) + off1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(normal2, wp / max(wave_scale * 0.58, 1.0) + off2).rgb * 2.0 - 1.0;
	vec2 tex_slope = (n1.xy + n2.xy) * 0.40;

	float dist_att_mid = 1.0 - smoothstep(95.0, 380.0, cam_dist);
	float dist_att_fine = 1.0 - smoothstep(28.0, 150.0, cam_dist);
	float dist_att_cap = 1.0 - smoothstep(22.0, 220.0, cam_dist);

	// Analytic Gerstner-style swell & cross-chop
	vec2 d1 = normalize(vec2(0.86, 0.51));
	vec2 d2 = normalize(vec2(-0.54, 0.84));
	vec2 d3 = normalize(vec2(0.28, -0.96));
	vec2 d4 = normalize(vec2(-0.92, -0.39));

	vec2 proc_slope = d1 * cos(dot(wp, d1) * 1.15 + t * 0.85) * 0.024
	                + d2 * cos(dot(wp, d2) * 1.75 - t * 1.05) * 0.019
	                + d3 * cos(dot(wp, d3) * 3.60 + t * 1.65) * 0.015 * dist_att_mid
	                + d4 * cos(dot(wp, d4) * 6.40 - t * 2.10) * 0.010 * dist_att_fine;

	// Capillary breeze streak octave (glassy leeward coves vs rippled open lake fetch)
	vec2 w_dir = normalize(length(wave_dir1) > 0.01 ? wave_dir1 : vec2(0.86, 0.51));
	vec2 w_perp = vec2(-w_dir.y, w_dir.x);
	float cap_p1 = dot(wp, w_dir) * 13.5 + dot(wp, w_perp) * 1.2 - t * 3.1;
	float cap_p2 = dot(wp, w_dir) * 22.0 - dot(wp, w_perp) * 1.9 - t * 4.3;
	float cap_band = mix(0.12, 1.18, wind_patch);
	vec2 cap_slope = (w_dir * (cos(cap_p1) * 0.018 + cos(cap_p2) * 0.012)
	                + w_perp * (cos(cap_p1) * 0.003 + cos(cap_p2) * 0.002))
	               * dist_att_cap * cap_band;

	float dist_calm = mix(1.0, 0.48, smoothstep(28.0, 220.0, cam_dist));
	float rain_boost = mix(1.0, 1.38, ultra_weather_wetness);
	float amp = mix(0.42, 1.12, wind_patch) * ripple_strength * dist_calm * rain_boost;
	vec2 rain_s = compute_rain_ripples(wp, t, ultra_weather_wetness) * dist_att_fine;
	return (tex_slope * 0.22 + proc_slope) * amp + cap_slope * ripple_strength * dist_calm + rain_s;
}

// Dual-layer animated underwater sunlight caustics over shallow carved pond beds (< 1.2m)
float compute_caustics(vec2 wp, float t) {
	vec2 p1 = wp * 1.35 + vec2(t * 0.28, -t * 0.22);
	vec2 p2 = wp * 1.85 + vec2(-t * 0.24, t * 0.31);
	float n1 = abs(sin(p1.x + gnoise(p1 * 1.4) * 2.2) * cos(p1.y - gnoise(p1 * 1.1) * 1.9));
	float n2 = abs(sin(p2.x - gnoise(p2 * 1.3) * 2.0) * cos(p2.y + gnoise(p2 * 1.2) * 2.1));
	return pow(clamp(1.0 - min(n1, n2), 0.0, 1.0), 3.6);
}

void vertex() {
	uv_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (abs(PROJECTION_MATRIX[3][3]) <= 0.5) {
		wave_height = texture(wave_texture, uv_world_pos.xz / max(wave_scale, 1.0) + TIME * wave_speed).r;
		float swell = sin(uv_world_pos.x * 0.42 + uv_world_pos.z * 0.28 + TIME * 0.9) * 0.5;
		VERTEX.y += (wave_height - 0.5) * height_scale + swell * (height_scale * 0.35);
	} else {
		wave_height = 0.5;
	}
}

void fragment() {
	bool is_ortho = abs(PROJECTION_MATRIX[3][3]) > 0.5;
	float raw_depth = texture(DEPTH_TEXTURE, SCREEN_UV, 0.0).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_depth);
	vec4 world_bg = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	float depth_texture_y = world_bg.y / world_bg.w;
	float vertex_y = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).y;
	float vertical_depth = max(vertex_y - depth_texture_y, 0.0);

	float water_presence = smoothstep(0.005, 0.08, vertical_depth);
	if (water_presence < 0.002) {
		discard;
	}

	float depth_fade_blend = clamp(exp(-vertical_depth / max(depth_fade_distance, 0.05)), 0.0, 1.0);
	float alpha_blend = clamp(1.0 - exp(-vertical_depth * absorbance), 0.0, 0.99);
	vec3 base_water = mix(deep_color, shallow_color, depth_fade_blend);

	if (is_ortho) {
		ALBEDO = base_water;
		EMISSION = base_water * 0.22;
		ALPHA = clamp(alpha_blend * water_presence, 0.0, 1.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		ROUGHNESS = 0.98;
	} else {
		vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
		float cam_dist = distance(uv_world_pos, cam_pos);

		vec2 gust_uv = uv_world_pos.xz * 0.038 + vec2(TIME * 0.016, -TIME * 0.009);
		float gust_n = gnoise(gust_uv) * 0.65 + gnoise(gust_uv * 2.4 + vec2(5.7, 11.3)) * 0.35;
		float wind_patch = smoothstep(-0.22, 0.48, gust_n);
		// Calm glassy water tucked beside leeward shoreline banks
		wind_patch *= mix(0.32, 1.0, smoothstep(0.10, 1.4, vertical_depth));

		vec2 slope = compute_ripple_slope(uv_world_pos.xz, TIME, cam_dist, wind_patch);
		vec3 world_n = normalize(vec3(-slope.x, 1.0, -slope.y));
		vec3 view_n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);

		// Physical water Schlick Fresnel (F0 = 0.02)
		vec3 view_dir = normalize(-VERTEX);
		float ndotv = clamp(dot(view_n, view_dir), 0.0, 1.0);
		float fresnel = (0.02 + 0.98 * pow(1.0 - ndotv, 5.0)) * water_presence;

		float cloud_sh = sample_ultra_cloud_shadow(uv_world_pos);

		// 1. Refracted carved pond bed + Beer-Lambert absorption + shallow caustics (< 1.2m)
		vec2 refract_uv = clamp(SCREEN_UV + slope * clamp(vertical_depth * 0.045, 0.0, 0.025), vec2(0.002), vec2(0.998));
		float refr_depth_raw = texture(DEPTH_TEXTURE, refract_uv, 0.0).r;
		vec4 refr_world = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(refract_uv * 2.0 - 1.0, refr_depth_raw, 1.0);
		float refr_vert_depth = vertex_y - (refr_world.y / refr_world.w);
		vec2 safe_refract_uv = refr_vert_depth > 0.005 ? refract_uv : SCREEN_UV;
		float safe_depth = refr_vert_depth > 0.005 ? refr_vert_depth : vertical_depth;

		vec3 bg_col = textureLod(SCREEN_TEXTURE, safe_refract_uv, 0.0).rgb;
		float wet_shore = 1.0 - smoothstep(0.02, 0.30, safe_depth);
		vec3 absorption = exp(-safe_depth * vec3(1.95, 1.35, 1.60));
		vec3 underwater_col = mix(base_water, bg_col * mix(1.0, 0.54, wet_shore * 0.72), absorption * 0.88);

		float caustic_depth_m = smoothstep(0.04, 0.25, safe_depth) * (1.0 - smoothstep(0.85, 1.35, safe_depth));
		float caust = compute_caustics(world_bg.xz, TIME) * caustic_depth_m * cloud_sh * (1.0 - ultra_weather_wetness * 0.75);
		underwater_col += vec3(0.18, 0.24, 0.20) * caust * 0.45;

		// 2. Calibrated HDRI sky panorama reflection fallback (for distant multi-elevation ponds)
		vec3 world_view_dir = normalize(cam_pos - uv_world_pos);
		vec3 world_refl = reflect(-world_view_dir, world_n);
		if (world_refl.y < 0.015) {
			world_refl = normalize(vec3(world_refl.x, 0.015 + abs(world_refl.y) * 0.35, world_refl.z));
		}

		vec3 sky_refl;
		if (has_sky_panorama) {
			float sc = cos(sky_rotation_rad);
			float ss = sin(sky_rotation_rad);
			vec3 sd = normalize(vec3(
				world_refl.x * sc - world_refl.z * ss,
				max(world_refl.y, 0.008),
				world_refl.x * ss + world_refl.z * sc
			));
			float sky_u = atan(sd.x, -sd.z) / 6.2831853 + 0.5;
			float sky_v = clamp(acos(clamp(sd.y, -1.0, 1.0)) / 3.14159265, 0.001, 0.496);
			float sky_lod = mix(0.25, 1.65, wind_patch * 0.55);
			vec3 raw_sky = textureLod(sky_panorama, vec2(sky_u, sky_v), sky_lod).rgb;
			float max_c = max(raw_sky.r, max(raw_sky.g, raw_sky.b));
			if (max_c > 14.0) {
				raw_sky *= (14.0 + log(1.0 + max_c - 14.0)) / max_c;
			}
			sky_refl = raw_sky * (sky_exposure * 0.64);
		} else {
			float sky_t = pow(clamp(world_refl.y, 0.0, 1.0), 0.52);
			sky_refl = mix(sky_horizon_color, sky_zenith_color, sky_t);
		}
		sky_refl = mix(bank_ambient_color, sky_refl, smoothstep(0.0, 0.14, world_refl.y));

		// 3. Half-Res Planar Reflection SubViewport lookup via exact refl_view_proj!
		vec3 final_refl = sky_refl;
		float plane_match = 1.0 - smoothstep(1.2, 4.0, abs(uv_world_pos.y - planar_water_y));
		if (has_planar_reflection && plane_match > 0.01) {
			vec4 clip = refl_view_proj * vec4(uv_world_pos, 1.0);
			if (clip.w > 0.001) {
				vec2 ndc_r = clip.xy / clip.w;
				vec2 refl_uv = vec2(ndc_r.x * 0.5 + 0.5, refl_flip_y ? (0.5 - ndc_r.y * 0.5) : (ndc_r.y * 0.5 + 0.5));
				vec2 edge = smoothstep(vec2(0.0), vec2(0.14), refl_uv) * smoothstep(vec2(1.0), vec2(0.86), refl_uv);
				float p_weight = edge.x * edge.y * plane_match * planar_reflection_strength;
				vec2 dist_off = slope * clamp(0.012 + cam_dist * 0.00010, 0.008, 0.036) * (edge.x * edge.y);
				vec2 puv = clamp(refl_uv + dist_off, vec2(0.004), vec2(0.996));
				float refl_lod = mix(0.0, 0.55, wind_patch * 0.65);
				vec3 planar_col = textureLod(planar_refl_tex, puv, refl_lod).rgb * 0.70;
				final_refl = mix(sky_refl, planar_col * mix(0.92, 1.0, cloud_sh), p_weight);
			}
		}

		// 4. Lapping organic shoreline meniscus foam
		float ripple_noise = sin(uv_world_pos.x * 3.9 + TIME * 1.35) * cos(uv_world_pos.z * 4.1 - TIME * 0.95) * 0.5 + 0.5;
		float wave_lap = sin(vertical_depth * 24.0 - TIME * 2.2) * 0.5 + 0.5;
		float shore_edge = smoothstep(max(foam_amount, 0.025), 0.0, vertical_depth)
		                 * smoothstep(0.36, 0.86, ripple_noise * 0.65 + wave_lap * 0.35)
		                 * water_presence;

		float refl_mix = clamp(max(fresnel * 0.92, 0.14 * smoothstep(0.05, 0.35, vertical_depth)), 0.12, 0.84);
		vec3 water_body = underwater_col * (1.0 - refl_mix) * mix(0.68, 1.0, cloud_sh);
		water_body = mix(water_body, foam_color * 0.62, shore_edge * 0.34);

		// Reflection stays in EMISSION (attenuated only softly by shoreline foam so waves never wash out trees)
		ALBEDO = clamp(water_body, 0.0, 1.0);
		EMISSION = final_refl * refl_mix * (1.0 - shore_edge * 0.45);
		ALPHA = clamp(max(alpha_blend, fresnel * 0.92) * water_presence, 0.0, 1.0);
		METALLIC = 0.0;
		SPECULAR = clamp(mix(0.45, 0.72, refl_mix) * cloud_sh, 0.15, 0.78);
		ROUGHNESS = clamp(mix(roughness, 0.24, wind_patch), 0.024, 0.28);

		vec3 tangent_n = normalize(vec3(slope.x * 1.85, slope.y * 1.85, 1.0));
		NORMAL_MAP = tangent_n * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 0.88;
	}
}

void light() {
	if (abs(PROJECTION_MATRIX[3][3]) > 0.5) {
		float ndotl_o = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
		DIFFUSE_LIGHT += ndotl_o * ATTENUATION * LIGHT_COLOR * 0.22;
	} else {
		float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
		// Shadow-aware direct diffuse & crisp sun sparkle (specular_disabled removed!)
		DIFFUSE_LIGHT += ndotl * ATTENUATION * LIGHT_COLOR * 0.24;
		if (LIGHT_IS_DIRECTIONAL) {
			vec3 half_vec = normalize(LIGHT + VIEW);
			float ndoth = max(dot(NORMAL, half_vec), 0.0);
			float spec_pow = mix(420.0, 96.0, ROUGHNESS);
			float glint = pow(ndoth, spec_pow) * mix(1.10, 0.42, ROUGHNESS);
			SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * glint * 0.46 * SPECULAR_AMOUNT;
		}
	}
}
