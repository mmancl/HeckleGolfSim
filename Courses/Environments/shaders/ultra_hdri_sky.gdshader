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

uniform float sun_clamp_max : hint_range(4.0, 100.0) = 18.0;
uniform float sky_blue_boost : hint_range(0.0, 1.0) = 0.42;
uniform float cloud_contrast : hint_range(0.0, 1.0) = 0.28;
uniform float horizon_haze_lift : hint_range(0.0, 1.0) = 0.18;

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

	// Soft-compress extreme sun disc luminance spikes (> 70k nits in raw HDR) so IBL convolution stays clean
	float max_c = max(raw.r, max(raw.g, raw.b));
	if (max_c > sun_clamp_max) {
		raw *= (sun_clamp_max + log(1.0 + max_c - sun_clamp_max)) / max_c;
	}

	float sky_elev = smoothstep(0.02, 0.55, EYEDIR.y);
	float blue_dom = clamp((raw.b - max(raw.r, raw.g)) / max(raw.b, 0.05), 0.0, 1.0);

	// 1. Vibrant clear summer azure sky chroma above horizon haze band
	float sky_mask = smoothstep(0.04, 0.24, blue_dom) * sky_elev;
	vec3 sky_col = mix(raw, raw * vec3(0.70, 0.88, 1.24), sky_mask * sky_blue_boost);

	// 2. Crisp volumetric cumulus cloud separation (bright sunlit tops vs cool slate-blue bases)
	float cloud_mask = (1.0 - smoothstep(0.06, 0.22, blue_dom)) * smoothstep(0.01, 0.30, EYEDIR.y);
	float luma = dot(sky_col, vec3(0.2126, 0.7152, 0.0722));
	float cloud_bright = smoothstep(0.55, 2.20, luma);
	vec3 cloud_shadow_tint = sky_col * vec3(0.84, 0.89, 0.97);
	vec3 cloud_sun_tint = sky_col * vec3(1.12, 1.11, 1.08);
	sky_col = mix(sky_col, mix(cloud_shadow_tint, cloud_sun_tint, cloud_bright), cloud_mask * cloud_contrast);

	// 3. Subtle luminous Rayleigh atmospheric lift right along the horizon line
	float horiz_band = exp(-max(EYEDIR.y, 0.0) * 14.0) * step(-0.02, EYEDIR.y);
	sky_col = mix(sky_col, horizon_ground_color * 1.15, horiz_band * horizon_haze_lift);

	sky_col = sky_col * tint * exposure;

	// Smoothly ground below-horizon rays so HDRI ground seams never show at distant valleys
	float below_mask = smoothstep(0.025, -0.06, EYEDIR.y);
	sky_col = mix(sky_col, horizon_ground_color, below_mask);

	COLOR = sky_col;
}
