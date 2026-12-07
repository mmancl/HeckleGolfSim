shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, fog_disabled;

uniform vec3 forest_col_a : source_color = vec3(0.08, 0.15, 0.10);
uniform vec3 forest_col_b : source_color = vec3(0.12, 0.20, 0.14);
uniform vec3 rock_dark_col : source_color = vec3(0.14, 0.18, 0.25);
uniform vec3 rock_mid_col : source_color = vec3(0.24, 0.29, 0.37);
uniform vec3 rock_light_col : source_color = vec3(0.36, 0.41, 0.49);
uniform vec3 snow_col : source_color = vec3(0.90, 0.94, 0.98);
uniform vec3 sky_haze_col : source_color = vec3(0.48, 0.63, 0.82);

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
	v_elev_norm = clamp(VERTEX.y / 760.0, 0.0, 1.0);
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

	// Subalpine spruce foothills -> dark stratified Rocky Mountain limestone/slate cliffs
	vec3 forest_base = mix(forest_col_a, forest_col_b, crag);
	vec3 rock_col = mix(rock_dark_col, rock_mid_col, clamp(strata * 0.72 + crag * 0.34, 0.0, 1.0));
	rock_col = mix(rock_col, rock_light_col, smoothstep(0.62, 0.92, crag * 0.65 + strata * 0.35));

	float timberline = smoothstep(0.14, 0.34, v_elev_norm + (crag - 0.5) * 0.14 - flatness * 0.08);
	vec3 col = mix(forest_base, rock_col, timberline);

	// Crisp alpine snow streaks ONLY in narrow couloir gullies & near-horizontal high benches (cos(angle) > 0.87)
	// Steep 32-55 deg cliff faces remain dramatic dark slate-blue rock against the sky (Silvertip 13:35 & 13:55)
	float chute_noise = gnoise(v_local_pos.xz * 0.024 + vec2(0.0, v_local_pos.y * 0.012)) * 0.5 + 0.5;
	float couloir = smoothstep(0.76, 0.91, 1.0 - crag) * smoothstep(0.36, 0.68, v_elev_norm);
	float strata_shelf = smoothstep(0.70, 0.90, strata) * smoothstep(0.84, 0.94, flatness) * smoothstep(0.38, 0.68, v_elev_norm);
	float ledge_snow = smoothstep(0.87, 0.96, flatness + (chute_noise - 0.5) * 0.08) * smoothstep(0.42, 0.72, v_elev_norm);
	float snow_mask = clamp(max(max(ledge_snow * 0.78, couloir * 0.75), strata_shelf * 0.72), 0.0, 0.84);
	col = mix(col, snow_col, snow_mask);

	// Subtle cool alpine blue atmospheric perspective so dark slate crags stand out boldly against white clouds
	float r_dist = length(v_local_pos.xz);
	float haze = clamp(smoothstep(1050.0, 2750.0, r_dist) * (0.30 - v_elev_norm * 0.12), 0.0, 0.26);
	col = mix(col, sky_haze_col, haze);

	ALBEDO = clamp(col, 0.0, 1.0);
	ROUGHNESS = mix(0.94, 0.76, snow_mask);
	SPECULAR = mix(0.03, 0.10, snow_mask);
}
