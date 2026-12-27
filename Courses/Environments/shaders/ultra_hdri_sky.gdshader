shader_type sky;

// ============================================================================
// Ultra Photographic HDRI Panorama Sky Shader
//   - Samples equirectangular CC0 HDR sky dome aligned to live SunLight azimuth
//   - Soft-clamps extreme sun pixel spikes so sky IBL remains artifact-free
//   - Enhances summer azure Rayleigh chroma & sunlit cumulus cloud separation
//   - Blends lower hemisphere seamlessly into grounded horizon mist
// ============================================================================

uniform sampler2D panorama : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float rotation_rad = 0.0;
uniform float exposure : hint_range(0.1, 4.0) = 1.02;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float horizon_lift : hint_range(-0.1, 0.1) = 0.0;
uniform vec3 horizon_ground_color : source_color = vec3(0.56, 0.68, 0.82);

uniform float sun_clamp_max : hint_range(0.6, 100.0) = 0.68;
uniform float sky_blue_boost : hint_range(0.0, 1.0) = 0.62;
uniform float cloud_contrast : hint_range(0.0, 1.0) = 0.30;
uniform float horizon_haze_lift : hint_range(0.0, 1.0) = 0.008;
uniform float clear_sky_richness : hint_range(0.0, 1.5) = 1.0;
uniform float haze_blue_fill : hint_range(0.0, 1.0) = 0.80;
uniform float sky_brightness_scale : hint_range(0.3, 1.5) = 0.82;

void sky() {
	float c = cos(rotation_rad);
	float s = sin(rotation_rad);
	vec3 d = normalize(vec3(
		EYEDIR.x * c - EYEDIR.z * s,
		EYEDIR.y + horizon_lift,
		EYEDIR.x * s + EYEDIR.z * c
	));

	float u = atan(d.x, -d.z) / TAU + 0.5;
	float v = clamp(acos(clamp(d.y, -1.0, 1.0)) / PI, 0.001, 0.999);
	vec3 raw = textureLod(panorama, vec2(u, v), 0.0).rgb;

	// Perceptual shoulder rolloff starting at 0.20: preserves crisp summer azure across the horizon
	// while pulling the bright sun-facing hemisphere down so Holes 2+ facing the sun stay crystal clear!
	float max_c = max(raw.r, max(raw.g, raw.b));
	if (max_c > 0.20) {
		float span = max(sun_clamp_max - 0.20, 0.30);
		float compressed = 0.20 + span * (1.0 - exp(-(max_c - 0.20) / (span * 1.05)));
		raw *= compressed / max_c;
	}

	float blue_dom = clamp((raw.b - max(raw.r, raw.g)) / max(raw.b, 0.05), 0.0, 1.0);
	vec3 sky_col = raw;

	if (AT_CUBEMAP_PASS) {
		// Preserve calibrated IBL cubemap energy & balance for ground/foliage ambient lighting
		float sky_elev = smoothstep(0.01, 0.50, EYEDIR.y);
		float sky_mask = smoothstep(0.02, 0.20, blue_dom) * sky_elev;
		sky_col = mix(raw, raw * vec3(0.68, 0.87, 1.24), sky_mask * sky_blue_boost);

		float cloud_mask = (1.0 - smoothstep(0.06, 0.22, blue_dom)) * smoothstep(0.01, 0.30, EYEDIR.y);
		float luma = dot(sky_col, vec3(0.2126, 0.7152, 0.0722));
		float cloud_bright = smoothstep(0.55, 2.20, luma);
		vec3 cloud_shadow_tint = sky_col * vec3(0.84, 0.89, 0.97);
		vec3 cloud_sun_tint = sky_col * vec3(1.03, 1.02, 1.00);
		sky_col = mix(sky_col, mix(cloud_shadow_tint, cloud_sun_tint, cloud_bright), cloud_mask * cloud_contrast);

		float horiz_band = exp(-max(EYEDIR.y, 0.0) * 14.0) * step(-0.02, EYEDIR.y);
		sky_col = mix(sky_col, horizon_ground_color * 1.15, horiz_band * horizon_haze_lift);
		sky_col = sky_col * tint * exposure;

		float below_mask = smoothstep(0.025, -0.06, EYEDIR.y);
		sky_col = mix(sky_col, horizon_ground_color, below_mask);
	} else {
		// Visible sky camera pass: tame pale/white sun-hemisphere haze and restore deep Rayleigh azure
		// so Ultra sky stays richly blue like High mode and white clouds pop cleanly under AgX.
		float cool_sky = smoothstep(-0.04, 0.08, (raw.b - raw.r) / max(raw.b, 0.05));
		float sky_elev_low = smoothstep(-0.015, 0.12, EYEDIR.y);
		float zenith_t = smoothstep(0.02, 0.55, EYEDIR.y);
		float rich_w = clamp(clear_sky_richness, 0.0, 1.5) * cool_sky * sky_elev_low;

		// Softly compress bright washed-out sun-facing sky luminance before AgX desaturates it to white
		float raw_luma = dot(sky_col, vec3(0.2126, 0.7152, 0.0722));
		if (raw_luma > 0.18 && rich_w > 0.001) {
			float target_luma = 0.18 + 0.22 * (1.0 - exp(-(raw_luma - 0.18) / 0.24));
			sky_col *= mix(1.0, target_luma / raw_luma, clamp(rich_w, 0.0, 1.0));
		}

		// Deepen Rayleigh azure chroma (suppress excess red/green washout, keep clean blue)
		vec3 rayleigh_graded = sky_col * vec3(0.28, 0.60, 0.98);
		float grade_mix = clamp(rich_w * mix(0.55, 1.0, smoothstep(0.02, 0.22, blue_dom) + haze_blue_fill * 0.65), 0.0, 1.0);
		sky_col = mix(sky_col, rayleigh_graded, grade_mix);

		// Replace residual neutral white haze in clear daytime skies with a natural horizon-to-zenith blue gradient
		float haze_mask = (1.0 - smoothstep(0.04, 0.34, blue_dom)) * haze_blue_fill * clamp(rich_w, 0.0, 1.0);
		vec3 rayleigh_target = mix(vec3(0.11, 0.25, 0.50), vec3(0.045, 0.16, 0.44), zenith_t);
		float sky_luma = clamp(dot(sky_col, vec3(0.2126, 0.7152, 0.0722)), 0.12, 0.45);
		sky_col = mix(sky_col, rayleigh_target * (0.78 + 0.55 * sky_luma), clamp(haze_mask * 0.85, 0.0, 0.85));

		// Preserve crisp HDRI cumulus cloud separation on partly cloudy skies (when haze_blue_fill is lower)
		float cloud_mask = (1.0 - smoothstep(0.06, 0.22, blue_dom)) * smoothstep(0.01, 0.30, EYEDIR.y) * (1.0 - haze_blue_fill * 0.85);
		float luma = dot(sky_col, vec3(0.2126, 0.7152, 0.0722));
		float cloud_bright = smoothstep(0.32, 1.20, luma);
		vec3 cloud_shadow_tint = sky_col * vec3(0.84, 0.89, 0.97);
		vec3 cloud_sun_tint = sky_col * vec3(1.06, 1.04, 1.00);
		sky_col = mix(sky_col, mix(cloud_shadow_tint, cloud_sun_tint, cloud_bright), cloud_mask * cloud_contrast);

		vec3 grounded_horizon = mix(horizon_ground_color, horizon_ground_color * vec3(0.38, 0.58, 0.84), clamp(clear_sky_richness * 0.85, 0.0, 1.0));
		float horiz_band = exp(-max(EYEDIR.y, 0.0) * 14.0) * step(-0.02, EYEDIR.y);
		sky_col = mix(sky_col, grounded_horizon, horiz_band * horizon_haze_lift * (1.0 - clamp(clear_sky_richness * 0.65, 0.0, 0.65)));

		float vis_exp = mix(exposure, exposure * sky_brightness_scale, clamp(clear_sky_richness, 0.0, 1.0));
		sky_col = sky_col * tint * vis_exp;

		float below_mask = smoothstep(0.025, -0.06, EYEDIR.y);
		sky_col = mix(sky_col, grounded_horizon, below_mask);
	}

	COLOR = sky_col;
}
