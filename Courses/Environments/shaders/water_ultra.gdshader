shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_disabled;

// ============================================================================
// Ultra Photorealistic Golf Pond & Lake Water Shader
//   - View-space Screen-Space Reflections (SSR) raymarched against DEPTH_TEXTURE
//     & SCREEN_TEXTURE (Reverse-Z safe) so trees, reeds, banks, and sky mirror
//     organically on the water surface
//   - Multi-octave animated wind ripples + calm glassy streaks vs wind-rippled
//     breeze bands
//   - Beer-Lambert underwater depth absorption & refracted shoreline transition
//   - Crisp orthographic minimap fallback
// ============================================================================

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform float depth_fade_distance : hint_range(0.0, 10.0) = 1.8;
uniform float absorbance : hint_range(0.0, 10.0) = 2.8;

// Deep natural golf pond water absorption palette (dark olive-teal shallows transitioning to deep lake slate-blue)
uniform vec3 shallow_color : source_color = vec3(0.055, 0.095, 0.075);
uniform vec3 deep_color : source_color = vec3(0.015, 0.038, 0.048);

uniform float foam_amount : hint_range(0.0, 2.0) = 0.07;
uniform vec3 foam_color : source_color = vec3(0.55, 0.58, 0.52);
uniform sampler2D foam_noise : hint_default_white;

uniform float roughness : hint_range(0.0, 1.0) = 0.028;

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

// Ultra reflection & sky tuning uniforms
uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform vec3 sky_zenith_color : source_color = vec3(0.24, 0.48, 0.82);
uniform vec3 sky_horizon_color : source_color = vec3(0.60, 0.76, 0.92);
uniform vec3 bank_ambient_color : source_color = vec3(0.040, 0.068, 0.045);
uniform float ssr_strength : hint_range(0.0, 1.0) = 0.96;
uniform float ripple_strength : hint_range(0.0, 2.0) = 1.05;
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

// Reconstruct exact view-space Z from depth buffer (works identically in Reverse-Z and standard-Z)
float reconstruct_view_z(vec2 uv, mat4 inv_proj) {
	float d = texture(DEPTH_TEXTURE, uv, 0.0).r;
	vec4 vp = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return vp.z / max(abs(vp.w), 1e-6) * sign(vp.w);
}

// Multi-octave procedural + texture wind ripples so water always has organic surface motion
vec2 compute_ripple_slope(vec2 wp, float t, float cam_dist, float wind_patch) {
	vec2 off1 = (t * wave_dir1) * wave_speed;
	vec2 off2 = (t * wave_dir2) * wave_speed;
	vec3 n1 = texture(normal1, wp / max(wave_scale, 1.0) + off1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(normal2, wp / max(wave_scale * 0.58, 1.0) + off2).rgb * 2.0 - 1.0;
	vec2 tex_slope = (n1.xy + n2.xy) * 0.45;

	// Analytic wind-driven wave octaves (broad swell + mid ripple + fine capillary breeze)
	float dist_att_mid = 1.0 - smoothstep(95.0, 340.0, cam_dist);
	float dist_att_fine = 1.0 - smoothstep(28.0, 140.0, cam_dist);
	float dist_att_cap = 1.0 - smoothstep(22.0, 220.0, cam_dist);

	vec2 d1 = normalize(vec2(0.86, 0.51));
	vec2 d2 = normalize(vec2(-0.54, 0.84));
	vec2 d3 = normalize(vec2(0.28, -0.96));
	vec2 d4 = normalize(vec2(-0.92, -0.39));

	float p1 = dot(wp, d1) * 1.15 + t * 0.85;
	float p2 = dot(wp, d2) * 1.75 - t * 1.05;
	float p3 = dot(wp, d3) * 3.60 + t * 1.65;
	float p4 = dot(wp, d4) * 6.40 - t * 2.10;

	vec2 proc_slope = d1 * cos(p1) * 0.028
	                + d2 * cos(p2) * 0.022
	                + d3 * cos(p3) * 0.018 * dist_att_mid
	                + d4 * cos(p4) * 0.012 * dist_att_fine;

	// Subtle irregular organic chop using noise gradient
	float eps = 0.18;
	vec2 np = wp * 0.65 + vec2(t * 0.22, -t * 0.16);
	float nx = gnoise(np + vec2(eps, 0.0)) - gnoise(np - vec2(eps, 0.0));
	float nz = gnoise(np + vec2(0.0, eps)) - gnoise(np - vec2(0.0, eps));
	proc_slope += vec2(nx, nz) * 0.075 * dist_att_mid;

	// High-frequency anisotropic capillary wind-ripple octave for fine horizontal silver sky streaks across wind bands
	vec2 w_dir = normalize(length(wave_dir1) > 0.01 ? wave_dir1 : vec2(0.86, 0.51));
	vec2 w_perp = vec2(-w_dir.y, w_dir.x);
	float cap_warp = gnoise(wp * 0.52 + vec2(t * 0.32, -t * 0.24)) * 1.40;
	float cap_p1 = dot(wp, w_dir) * 14.0 + dot(wp, w_perp) * 1.30 - t * 3.2 + cap_warp;
	float cap_p2 = dot(wp, w_dir) * 23.5 - dot(wp, w_perp) * 2.00 - t * 4.5 - cap_warp * 0.65;
	float cap_band = mix(0.16, 1.25, wind_patch);
	vec2 cap_slope = (w_dir * (cos(cap_p1) * 0.022 + cos(cap_p2) * 0.015)
	                + w_perp * (cos(cap_p1) * 0.003 + cos(cap_p2) * 0.002))
	               * dist_att_cap * cap_band;

	// Calm mirror streaks vs rippled wind bands across lake fetch
	float dist_calm = mix(1.0, 0.52, smoothstep(28.0, 220.0, cam_dist));
	float amp = mix(0.46, 1.15, wind_patch) * ripple_strength * dist_calm;
	return (tex_slope * 0.22 + proc_slope) * amp + cap_slope * ripple_strength * dist_calm * 1.15;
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

	// Smooth shoreline transition: cleanly fades to zero right where water meets the bank
	float water_presence = smoothstep(0.005, 0.08, vertical_depth);
	if (water_presence < 0.002) {
		discard;
	}

	float depth_fade_blend = clamp(exp(-vertical_depth / max(depth_fade_distance, 0.05)), 0.0, 1.0);
	float alpha_blend = clamp(1.0 - exp(-vertical_depth * absorbance), 0.0, 0.99);

	vec3 base_water = mix(deep_color, shallow_color, depth_fade_blend);
	if (base_water.b > 0.55 && base_water.g > 0.45) {
		base_water = mix(vec3(0.015, 0.036, 0.034), vec3(0.065, 0.105, 0.072), depth_fade_blend);
	}

	if (is_ortho) {
		ALBEDO = base_water;
		EMISSION = base_water * 0.24;
		ALPHA = clamp(alpha_blend * water_presence, 0.0, 1.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		ROUGHNESS = 0.98;
		NORMAL_MAP_DEPTH = 0.0;
	} else {
		vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
		float cam_dist = distance(uv_world_pos, cam_pos);

		// Broad natural wind-gust streaks across the pond (calm mirror patches vs gentle ripples)
		vec2 gust_uv = uv_world_pos.xz * 0.038 + vec2(TIME * 0.016, -TIME * 0.009);
		float gust_n = gnoise(gust_uv) * 0.65 + gnoise(gust_uv * 2.4 + vec2(5.7, 11.3)) * 0.35;
		float wind_patch = smoothstep(-0.22, 0.48, gust_n);
		// Slightly calmer water tucked right beside shoreline banks
		wind_patch *= mix(0.45, 1.0, smoothstep(0.08, 1.2, vertical_depth));

		vec2 slope = compute_ripple_slope(uv_world_pos.xz, TIME, cam_dist, wind_patch);
		vec3 world_n = normalize(vec3(-slope.x, 1.0, -slope.y));
		vec3 view_n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);

		// View-space ray and true water Schlick Fresnel (F0 = 0.02)
		vec3 view_dir = normalize(-VERTEX);
		float ndotv = clamp(dot(view_n, view_dir), 0.0, 1.0);
		float fresnel = (0.025 + 0.975 * pow(1.0 - ndotv, 4.6)) * water_presence;

		// 1. Refracted underwater bed color with Beer-Lambert depth absorption
		vec2 refract_uv = clamp(SCREEN_UV + slope * clamp(vertical_depth * 0.045, 0.0, 0.025), vec2(0.002), vec2(0.998));
		float refr_depth_raw = texture(DEPTH_TEXTURE, refract_uv, 0.0).r;
		vec4 refr_world = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(refract_uv * 2.0 - 1.0, refr_depth_raw, 1.0);
		float refr_vert_depth = vertex_y - (refr_world.y / refr_world.w);
		vec2 safe_refract_uv = refr_vert_depth > 0.005 ? refract_uv : SCREEN_UV;
		float safe_depth = refr_vert_depth > 0.005 ? refr_vert_depth : vertical_depth;

		vec3 bg_col = textureLod(SCREEN_TEXTURE, safe_refract_uv, 0.0).rgb;
		// Darken wet shoreline bank right at the shallow edge for organic contact grounding
		float wet_shore = 1.0 - smoothstep(0.02, 0.28, safe_depth);
		vec3 absorption = exp(-safe_depth * vec3(2.2, 1.55, 1.75));
		vec3 underwater_col = mix(base_water, bg_col * mix(1.0, 0.62, wet_shore * 0.65), absorption * 0.82);

		// 2. View-space Screen-Space Reflection (SSR) raymarch against scene depth & color
		vec3 world_view_dir = normalize(cam_pos - uv_world_pos);
		vec3 world_refl = reflect(-world_view_dir, world_n);
		// Ensure reflected ray never dips downward below the horizon plane
		if (world_refl.y < 0.015) {
			world_refl = normalize(vec3(world_refl.x, 0.015 + abs(world_refl.y) * 0.35, world_refl.z));
		}
		vec3 refl_dir_view = normalize((VIEW_MATRIX * vec4(world_refl, 0.0)).xyz);

		// Calibrated physical sky & aligned HDRI cloud reflection fallback (when SSR ray hits open sky)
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
			float sky_lod = mix(0.30, 1.75, wind_patch * 0.55);
			vec3 raw_sky = textureLod(sky_panorama, vec2(sky_u, sky_v), sky_lod).rgb;
			float max_c = max(raw_sky.r, max(raw_sky.g, raw_sky.b));
			if (max_c > 14.0) {
				raw_sky *= (14.0 + log(1.0 + max_c - 14.0)) / max_c;
			}
			float s_elev = smoothstep(0.02, 0.55, sd.y);
			float blue_dom = clamp((raw_sky.b - max(raw_sky.r, raw_sky.g)) / max(raw_sky.b, 0.05), 0.0, 1.0);
			raw_sky = mix(raw_sky, raw_sky * vec3(0.70, 0.88, 1.24), smoothstep(0.04, 0.24, blue_dom) * s_elev * 0.42);
			float horiz_band = exp(-max(sd.y, 0.0) * 14.0);
			raw_sky = mix(raw_sky, sky_horizon_color * 1.15, horiz_band * 0.16);
			sky_refl = raw_sky * (sky_exposure * 0.52);
		} else {
			float sky_t = pow(clamp(world_refl.y, 0.0, 1.0), 0.52);
			sky_refl = mix(sky_horizon_color, sky_zenith_color, sky_t);
			vec2 cloud_proj = world_refl.xz / max(world_refl.y + 0.16, 0.16) * 0.55 + vec2(TIME * 0.006, TIME * 0.003);
			float cloud_mask = smoothstep(0.08, 0.58, gnoise(cloud_proj) * 0.65 + gnoise(cloud_proj * 2.1 + vec2(3.4, 7.1)) * 0.35);
			sky_refl = mix(sky_refl, sky_horizon_color * 1.15, cloud_mask * 0.22 * smoothstep(0.03, 0.32, world_refl.y));
		}
		// Grounded subtle bank/treeline ambient reflection near grazing horizon
		sky_refl = mix(bank_ambient_color, sky_refl, smoothstep(0.0, 0.15, world_refl.y));

		// Subtle atmospheric sun halo in sky reflection (crisp sun glints are applied in light() with ATTENUATION so shadows block direct sun sparkle!)
		vec3 light_dir = normalize(-sun_direction);
		float sun_align = max(dot(world_refl, light_dir), 0.0);
		sky_refl += vec3(1.0, 0.94, 0.82) * pow(sun_align, 16.0) * 0.055;

		vec3 ssr_col = sky_refl;
		float ssr_hit_weight = 0.0;

		if (ssr_strength > 0.01 && refl_dir_view.z < 0.75) {
			// Subtle screen-space jitter breaks up step banding across broad calm ponds
			float dither = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453);
			float ray_t = 0.25 + dither * 0.25;
			float prev_t = 0.0;
			float step_len = 0.35;
			bool hit = false;
			vec2 hit_uv = vec2(0.0);

			for (int i = 0; i < 48; i++) {
				vec3 ray_p = VERTEX + refl_dir_view * ray_t;
				if (ray_p.z >= -0.05) {
					break;
				}
				vec4 proj = PROJECTION_MATRIX * vec4(ray_p, 1.0);
				if (proj.w <= 0.0001) {
					break;
				}
				vec2 ray_uv = (proj.xy / proj.w) * 0.5 + 0.5;
				if (ray_uv.x < 0.002 || ray_uv.x > 0.998 || ray_uv.y < 0.002 || ray_uv.y > 0.998) {
					break;
				}

				float raw_d = texture(DEPTH_TEXTURE, ray_uv, 0.0).r;
				// Reverse-Z: sky/far plane sits at ~0.0; only intersect actual scene geometry
				if (raw_d > 0.00004) {
					vec4 s_vp = INV_PROJECTION_MATRIX * vec4(ray_uv * 2.0 - 1.0, raw_d, 1.0);
					vec3 scene_view_p = s_vp.xyz / max(abs(s_vp.w), 1e-6) * sign(s_vp.w);
					float dz = scene_view_p.z - ray_p.z; // > 0 when ray passed behind scene geometry
					float thickness = max(step_len * 3.0, 3.5 + ray_t * 0.07);
					// API-independent check: reflected geometry must sit at or above the water plane in world Y
					float hit_world_y = (INV_VIEW_MATRIX * vec4(scene_view_p, 1.0)).y;
					if (dz > 0.0 && dz < thickness && hit_world_y >= uv_world_pos.y - 0.25) {
						// 5-step binary refinement to lock onto crisp tree, reed, and bank silhouettes
						float lo = prev_t;
						float hi = ray_t;
						hit_uv = ray_uv;
						for (int b = 0; b < 5; b++) {
							float mid = 0.5 * (lo + hi);
							vec3 mp = VERTEX + refl_dir_view * mid;
							vec4 mproj = PROJECTION_MATRIX * vec4(mp, 1.0);
							vec2 muv = clamp((mproj.xy / max(mproj.w, 0.0001)) * 0.5 + 0.5, vec2(0.002), vec2(0.998));
							float md = texture(DEPTH_TEXTURE, muv, 0.0).r;
							float mz = reconstruct_view_z(muv, INV_PROJECTION_MATRIX);
							if (md > 0.00004 && (mz - mp.z) > 0.0) {
								hi = mid;
								hit_uv = muv;
							} else {
								lo = mid;
							}
						}
						if (hit_uv.x > 0.001 && hit_uv.x < 0.999 && hit_uv.y > 0.001 && hit_uv.y < 0.999) {
							hit = true;
						}
						break;
					}
				}

				prev_t = ray_t;
				step_len *= 1.105;
				ray_t += step_len;
			}

			if (hit) {
				// Smooth screen-edge fade so reflections never hard-clip near viewport borders
				vec2 edge = smoothstep(vec2(0.0), vec2(0.05), hit_uv) * smoothstep(vec2(1.0), vec2(0.95), hit_uv);
				float edge_fade = edge.x * edge.y;
				// Crisp mirror reflections in calm streaks, softly rippled reflections in wind bands
				float refl_lod = mix(0.20, 1.45, wind_patch * 0.68);
				vec3 raw_ssr = textureLod(SCREEN_TEXTURE, hit_uv, refl_lod).rgb;
				// Preserve rich dark overhanging tree silhouettes in pond SSR while keeping sky reflections crisp
				ssr_col = mix(raw_ssr * vec3(0.86, 0.90, 0.88), sky_refl, 0.08);
				ssr_hit_weight = edge_fade * ssr_strength;
			}
		}

		vec3 final_refl = mix(sky_refl, ssr_col, ssr_hit_weight);

		// 3. Subtle broken organic shoreline meniscus (never a harsh white outline)
		float ripple_noise = sin(uv_world_pos.x * 3.7 + TIME * 1.2) * cos(uv_world_pos.z * 3.9 - TIME * 0.9) * 0.5 + 0.5;
		float shore_edge = smoothstep(max(foam_amount, 0.02), 0.0, vertical_depth)
		                 * smoothstep(0.42, 0.88, ripple_noise)
		                 * water_presence;

		// Blend underwater absorption & mirror reflection cleanly by physical Fresnel + boosted shoreline reflection:
		// Put absorbed water body into ALBEDO so real tree/bank shadows darken shaded water to deep ink-dark,
		// and keep Fresnel-weighted SSR/sky reflections in EMISSION (plus a subtle sky-reflection floor in shadow).
		float refl_mix = clamp(max(fresnel * 1.05, ssr_hit_weight * 0.62 * smoothstep(0.06, 0.35, vertical_depth)), 0.14, 0.92);
		vec3 water_body = underwater_col * (1.0 - refl_mix);
		water_body = mix(water_body, foam_color * 0.42, shore_edge * 0.14);

		vec3 refl_emission = final_refl * refl_mix + sky_refl * (0.025 * (1.0 - refl_mix) * water_presence);

		// specular_disabled prevents Godot's sky cubemap from overwriting our SSR tree reflections with flat sky!
		ALBEDO = clamp(water_body, 0.0, 1.0);
		EMISSION = refl_emission;
		ALPHA = clamp(max(alpha_blend, fresnel * 0.92) * water_presence, 0.0, 1.0);
		METALLIC = 0.0;
		// Encode refl_mix & wind_patch into SPECULAR / ROUGHNESS for calibrated shadow-aware sun glint in light()
		SPECULAR = refl_mix;
		ROUGHNESS = clamp(mix(0.06, 0.78, wind_patch), 0.06, 0.78);

		vec3 tangent_n = normalize(vec3(slope.x * 1.85, slope.y * 1.85, 1.0));
		NORMAL_MAP = tangent_n * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 0.85;
	}
}

void light() {
	if (abs(PROJECTION_MATRIX[3][3]) > 0.5) {
		float ndotl_o = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
		DIFFUSE_LIGHT += ndotl_o * ATTENUATION * LIGHT_COLOR * 0.24;
	} else {
		float ndotl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
		// Calibrated direct diffuse irradiance: natural sunlit water body without blow-out, deep ink-dark in shadows
		DIFFUSE_LIGHT += ndotl * ATTENUATION * LIGHT_COLOR * 0.25;
		if (LIGHT_IS_DIRECTIONAL) {
			vec3 half_vec = normalize(LIGHT + VIEW);
			float ndoth = max(dot(NORMAL, half_vec), 0.0);
			float spec_pow = mix(380.0, 85.0, ROUGHNESS);
			float glint = pow(ndoth, spec_pow) * mix(1.05, 0.36, ROUGHNESS);
			SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * glint * 0.42 * SPECULAR_AMOUNT;
		}
	}
}
