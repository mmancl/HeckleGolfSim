shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, fog_disabled;

uniform vec3 forest_col_a : source_color = vec3(0.10, 0.18, 0.095);
uniform vec3 forest_col_b : source_color = vec3(0.16, 0.24, 0.115);
uniform vec3 rock_dark_col : source_color = vec3(0.15, 0.17, 0.20);
uniform vec3 rock_mid_col : source_color = vec3(0.24, 0.26, 0.30);
uniform vec3 rock_light_col : source_color = vec3(0.34, 0.35, 0.38);
uniform vec3 snow_col : source_color = vec3(0.48, 0.51, 0.55);
uniform vec3 sky_haze_col : source_color = vec3(0.34, 0.46, 0.62);

varying vec3 v_local_pos;
varying vec3 v_local_norm;
varying float v_elev_norm;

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

float rock_ridged_fbm(vec2 p) {
	float sum = 0.0;
	float amp = 0.52;
	float freq = 1.0;
	for (int i = 0; i < 4; i++) {
		float r = 1.0 - abs(gnoise(p * freq));
		sum += r * r * amp;
		freq *= 2.15;
		amp *= 0.48;
	}
	return sum;
}

void vertex() {
	v_local_pos = VERTEX;
	v_local_norm = NORMAL;
	v_elev_norm = clamp(VERTEX.y / 540.0, 0.0, 1.0);
}

void fragment() {
	vec3 base_n = normalize(v_local_norm);

	// High-resolution procedural cliff & couloir normal perturbation
	vec2 mp = v_local_pos.xz * 0.0082 + vec2(v_local_pos.y * 0.0032);
	float eps = 0.055;
	float h0 = rock_ridged_fbm(mp);
	float hx = rock_ridged_fbm(mp + vec2(eps, 0.0));
	float hz = rock_ridged_fbm(mp + vec2(0.0, eps));
	vec3 detail_grad = vec3((h0 - hx) / eps, 0.0, (h0 - hz) / eps) * 0.34;
	vec3 world_pert = normalize((MODEL_MATRIX * vec4(normalize(base_n + detail_grad), 0.0)).xyz);
	NORMAL = (VIEW_MATRIX * vec4(world_pert, 0.0)).xyz;

	float flatness = clamp(base_n.y, 0.0, 1.0);
	float strata = gnoise(vec2(v_local_pos.x * 0.0032 + v_local_pos.z * 0.0032, v_local_pos.y * 0.042)) * 0.5 + 0.5;
	float crag = h0;

	// Dense forested mountain slopes rising up to 68% elevation -> weathered slate-granite cliff outcrops
	vec3 forest_base = mix(forest_col_a, forest_col_b, clamp(crag * 0.85 + gnoise(v_local_pos.xz * 0.015) * 0.25, 0.0, 1.0));
	vec3 rock_col = mix(rock_dark_col, rock_mid_col, clamp(strata * 0.72 + crag * 0.34, 0.0, 1.0));
	rock_col = mix(rock_col, rock_light_col, smoothstep(0.62, 0.92, crag * 0.65 + strata * 0.35));

	float timberline = smoothstep(0.56, 0.80, v_elev_norm + (crag - 0.5) * 0.18 + (1.0 - flatness) * 0.42);
	vec3 col = mix(forest_base, rock_col, timberline);

	// Minimal pale granite/lichen dust only on extreme upper crags (no glaring snowy peaks on temperate courses)
	float summit_dust = smoothstep(0.88, 0.98, v_elev_norm) * smoothstep(0.80, 0.95, flatness) * 0.14;
	col = mix(col, snow_col, summit_dust);

	// Natural Rayleigh blue atmospheric aerial perspective blending mountains softly into horizon
	// Physically-motivated aerial perspective on a LIT PBR mesh:
	// keep sky_haze_col & haze moderate so direct sunlight doesn't bleach the range to solid white!
	float r_dist = length(v_local_pos.xz);
	float dist_t = smoothstep(850.0, 2600.0, r_dist);
	float haze = clamp(0.20 + dist_t * 0.42 - v_elev_norm * 0.08, 0.0, 0.60);
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(col, vec3(luma), 0.22 + dist_t * 0.22);
	col = mix(col, sky_haze_col, haze);

	ALBEDO = clamp(col, 0.0, 1.0);
	// Soft Rayleigh atmospheric in-scattering prevents distant shadowed valleys from turning navy-black
	EMISSION = sky_haze_col * (haze * 0.08);
	ROUGHNESS = mix(0.95, 0.84, timberline);
	SPECULAR = 0.04;
}
