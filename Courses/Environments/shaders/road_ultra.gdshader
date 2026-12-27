shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Asphalt Road & Weathered Concrete Curb Shader
//   - Multi-scale normal-mapped stone-chip asphalt aggregate & mineral micro-glint
//   - Polished wheel-rut roughness modulation vs coarse porous shoulders
//   - Subtle tar-sealed hairline cracks & weathered asphalt patching
//   - Realistic thermoplastic yellow center & white edge lines that conform to
//     asphalt aggregate grain (never flat MS-Paint stripes)
//   - Weathered concrete curbs with expansion joints & dark gutter drainage stain
// ============================================================================

uniform vec3 asphalt_color       : source_color = vec3(0.39, 0.40, 0.42);
uniform vec3 asphalt_worn_color  : source_color = vec3(0.52, 0.53, 0.55);
uniform vec3 curb_concrete_color : source_color = vec3(0.86, 0.84, 0.79);
uniform vec3 center_line_color   : source_color = vec3(0.92, 0.74, 0.16);
uniform vec3 edge_line_color     : source_color = vec3(0.93, 0.93, 0.91);
uniform vec3 tar_crack_color     : source_color = vec3(0.16, 0.16, 0.17);
uniform vec3 gutter_stain_color  : source_color = vec3(0.24, 0.24, 0.22);

uniform float road_half_width = 3.5;
uniform float edge_line_offset = 3.15;
uniform float line_width = 0.12;
uniform float dash_length = 3.0;
uniform float dash_gap = 6.0;
uniform bool double_yellow = false;

// Phase 4: Synchronized cloud shadows & rain wetness/puddles (replaces fake cloud_n hack!)
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying float v_cam_dist;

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
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
}

void fragment() {
	float lat = UV.x;
	float long_dist = UV.y;
	float abs_lat = abs(lat);
	vec2 wp = v_world_pos.xz;
	float detail_fade = 1.0 - smoothstep(14.0, 68.0, v_cam_dist);

	bool is_road = abs_lat <= (road_half_width + 0.02);

	vec3 albedo_out;
	float roughness_out = 0.86;
	float specular_out = 0.18;
	float ao_out = 1.0;
	vec3 nmap = vec3(0.0, 0.0, 1.0);

	if (is_road) {
		// Multi-scale asphalt stone-chip aggregate + macro aging patches (anti-aliased, zero moire!)
		float chip_fade = 1.0 - smoothstep(10.0, 38.0, v_cam_dist);
		float macro_patch = gnoise(wp * 0.14) * 0.5 + 0.5;
		float chip_a = gnoise(wp * 14.0);
		float chip_b = gnoise(wp * 34.0 + vec2(4.1, 7.3));
		float chip = (chip_a * 0.58 + chip_b * 0.42) * chip_fade;

		// Subtle mineral aggregate flecks (light quartz stones embedded in weathered bitumen)
		float fleck = smoothstep(0.72, 0.90, gnoise(wp * 52.0) * 0.5 + 0.5) * chip_fade;

		// Tire wheel tracks (~1.75m from center in each lane)
		float wheel_wear = 1.0 - smoothstep(0.32, 1.15, abs(abs_lat - 1.75));
		vec3 asp = mix(asphalt_color, asphalt_worn_color, clamp(wheel_wear * 0.56 + macro_patch * 0.26, 0.0, 1.0));
		asp *= 1.0 + chip * 0.055;
		asp += vec3(0.014, 0.014, 0.013) * fleck;

		// Subtle tar-sealed meandering asphalt crack lines
		float crack_warp = gnoise(wp * 2.2) * 0.35;
		float crack_d = abs(gnoise(wp * 0.55 + vec2(crack_warp)));
		float tar_mask = (1.0 - smoothstep(0.008, 0.022, crack_d)) * smoothstep(0.32, 0.75, macro_patch) * chip_fade;
		asp = mix(asp, tar_crack_color, tar_mask * 0.68);

		// Gutter dirt & leaf staining near curb edges
		float gutter_m = smoothstep(road_half_width - 0.55, road_half_width + 0.01, abs_lat);
		asp = mix(asp, gutter_stain_color, gutter_m * 0.48);

		// Crisp weathered lane markings conforming to asphalt grain
		float center_mask = 0.0;
		float fw_x = max(fwidth(lat), 0.003);
		if (double_yellow) {
			float dist_y = abs(abs_lat - 0.10);
			center_mask = 1.0 - smoothstep(0.05 - fw_x, 0.05 + fw_x, dist_y);
		} else {
			float stripe = 1.0 - smoothstep(0.06 - fw_x, 0.06 + fw_x, abs_lat);
			float cycle = dash_length + dash_gap;
			float pos_c = mod(long_dist, cycle);
			float fw_y = max(fwidth(long_dist), 0.003);
			float dash = 1.0 - smoothstep(dash_length - fw_y, dash_length + fw_y, pos_c);
			center_mask = stripe * dash;
		}
		float edge_mask = 1.0 - smoothstep(0.06 - fw_x, 0.06 + fw_x, abs(abs_lat - edge_line_offset));
		// Subtle paint wear chipping so markings look painted onto real stone
		float paint_wear = clamp(0.88 + chip * 0.14 - (1.0 - macro_patch) * 0.10, 0.62, 0.97);

		vec3 surface = asp;
		surface = mix(surface, edge_line_color * (0.96 + chip * 0.05), edge_mask * paint_wear);
		surface = mix(surface, center_line_color * (0.96 + chip * 0.05), center_mask * paint_wear);

		albedo_out = surface;
		float paint_m = max(center_mask, edge_mask);
		// Smoother tire ruts & tar sealant vs rough porous asphalt shoulder
		roughness_out = clamp(mix(0.86, 0.62, wheel_wear * 0.78 + paint_m * 0.35) - tar_mask * 0.34, 0.34, 0.94);
		specular_out = mix(0.15, 0.30, wheel_wear * 0.65 + tar_mask * 0.7 + fleck * 0.25);
		ao_out = clamp(1.0 - gutter_m * 0.30 - tar_mask * 0.18, 0.58, 1.0);

		// Properly scaled finite-difference micro-normal (eps << cell size so zero moire sparkles!)
		float eps = 0.004;
		float h0 = gnoise(wp * 20.0) * 0.6 + gnoise(wp * 44.0) * 0.4;
		float hx = gnoise((wp + vec2(eps, 0.0)) * 20.0) * 0.6 + gnoise((wp + vec2(eps, 0.0)) * 44.0) * 0.4;
		float hz = gnoise((wp + vec2(0.0, eps)) * 20.0) * 0.6 + gnoise((wp + vec2(0.0, eps)) * 44.0) * 0.4;
		nmap = normalize(vec3((h0 - hx) * 1.9 * chip_fade, (h0 - hz) * 1.9 * chip_fade, 1.0));
	} else {
		// Clean warm sunlit weathered concrete curb with crisp expansion joints
		vec3 curb_base = curb_concrete_color;
		float c_var = gnoise(wp * 0.65) * 0.5 + 0.5;
		float c_grit = gnoise(wp * 26.0) * detail_fade;
		curb_base *= mix(0.96, 1.04, c_var) * (1.0 + c_grit * 0.025);

		float seam_pos = mod(long_dist, 3.0);
		float dist_seam = min(seam_pos, 3.0 - seam_pos);
		float fw_s = max(fwidth(long_dist), 0.003);
		float seam_m = 1.0 - smoothstep(0.012, 0.026 + fw_s, dist_seam);
		curb_base = mix(curb_base, curb_base * 0.62, seam_m * 0.68);

		albedo_out = curb_base;
		roughness_out = 0.86;
		specular_out = 0.10;
		ao_out = clamp(1.0 - seam_m * 0.30, 0.62, 1.0);
		nmap = normalize(vec3(c_grit * 0.10, seam_m * 0.38, 1.0));
	}

	// Phase 4 synchronized world-space cloud shadow projection (replaced fake gnoise cloud_n!)
	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = wp + c_to_sun.xz * ((ultra_cloud_altitude - v_world_pos.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	if (wet_f > 0.02) {
		float p_n = gnoise(wp * 0.26) * 0.5 + 0.5;
		float puddle_m = smoothstep(0.46, 0.72, p_n) * smoothstep(0.20, 0.85, wet_f);
		albedo_out *= mix(1.0, 0.52, wet_f) * mix(1.0, 0.76, puddle_m);
		roughness_out = mix(roughness_out, mix(0.24, 0.04, puddle_m), wet_f * 0.88);
		specular_out = mix(specular_out, mix(0.42, 0.62, puddle_m), wet_f * 0.85);
		if (puddle_m > 0.06) {
			vec2 rcell = fract(wp * 1.8) - 0.5;
			float rphase = fract(TIME * 1.3 + dot(floor(wp * 1.8), vec2(0.41, 0.63)));
			float rdist = length(rcell);
			float rring = exp(-abs(rdist - rphase * 0.45) * 26.0) * sin((rdist - rphase * 0.45) * 48.0) * (1.0 - rphase);
			nmap = mix(nmap, normalize(vec3(rcell.x * rring * 0.35, rcell.y * rring * 0.35, 1.0)), puddle_m * 0.82);
		}
	}
	albedo_out *= mix(1.0, cloud_sh, 0.65);

	ALBEDO = clamp(albedo_out, 0.0, 1.0);
	NORMAL_MAP = nmap * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.40;
	ROUGHNESS = clamp(roughness_out, 0.04, 0.96);
	SPECULAR = clamp(specular_out * mix(0.45, 1.0, cloud_sh), 0.04, 0.68);
	AO = ao_out;
	AO_LIGHT_AFFECT = 0.35;
}
