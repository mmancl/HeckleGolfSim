shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Shoreline Marsh Reeds, Sedge & Cattail Shader (GPU MultiMesh)
//   - Richer marsh reed chlorophyll gradients, sheath bases & dry golden tips
//   - Velvety multi-tone cattail seed heads ("cigars") with mature fiber flecks
//     and pollen-dusted male top spikes
//   - Organic multi-harmonic wind sway with stiffer cattail stalks
//   - Synchronized drifting cloud shadow UV scale (0.0028) & subtle aerial haze
// ============================================================================

uniform vec3 root_color : source_color = vec3(0.11, 0.17, 0.07);
uniform vec3 tip_color : source_color = vec3(0.34, 0.46, 0.17);
uniform vec3 dry_tip_color : source_color = vec3(0.58, 0.50, 0.27);
uniform float dry_tip_ratio : hint_range(0.0, 1.0) = 0.62;

uniform float roughness : hint_range(0.0, 1.0) = 0.76;
uniform float specular : hint_range(0.0, 1.0) = 0.04;
uniform vec3 backlight_color : source_color = vec3(0.46, 0.64, 0.20);
uniform float backlight_strength : hint_range(0.0, 2.5) = 0.74;

uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 1.25;
uniform float wind_strength : hint_range(0.0, 0.4) = 0.07;

uniform float max_render_distance : hint_range(5.0, 800.0) = 650.0;
uniform float fade_start_distance : hint_range(3.0, 700.0) = 500.0;
uniform float head_ratio : hint_range(0.0, 1.0) = 0.36;
uniform vec3 head_color : source_color = vec3(0.26, 0.14, 0.075);
uniform vec3 head_fuzz_color : source_color = vec3(0.62, 0.50, 0.34);
uniform vec3 sheath_color : source_color = vec3(0.24, 0.28, 0.14);
uniform vec3 aerial_haze_color : source_color = vec3(0.64, 0.77, 0.92);
uniform float cloud_shadow_strength : hint_range(0.0, 0.5) = 0.14;

// Optional course splat map masking (R=green, G=fairway, B=bunker, A=mulch)
uniform bool use_splat_mask = false;
uniform bool mask_allow_fairway = false;
uniform sampler2D splat_map : hint_default_black, filter_linear, repeat_disable;
uniform vec2 terrain_min_xz = vec2(-500.0, -500.0);
uniform vec2 terrain_size_xz = vec2(1000.0, 1000.0);

varying float v_height_pct;
varying float v_seed;
varying vec3 v_instance_tint;
varying float v_cull_mask;
varying vec2 v_world_xz;
varying vec4 v_vert_color;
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
	// UV.y goes from 1.0 at root to 0.0 at blade tip
	v_height_pct = clamp(1.0 - UV.y, 0.0, 1.0);
	vec3 world_origin = MODEL_MATRIX[3].xyz;
	v_world_xz = world_origin.xz;
	v_seed = INSTANCE_CUSTOM.a > 0.001 ? INSTANCE_CUSTOM.a : fract(sin(dot(world_origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	v_instance_tint = INSTANCE_CUSTOM.a > 0.001 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	v_vert_color = COLOR;

	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_cam_dist = distance(world_origin, cam_pos);

	float dist_scale = 1.0 - smoothstep(fade_start_distance, max_render_distance, v_cam_dist);
	// Suppress swaying shoreline blades in orthographic minimap cameras
	float ortho_allow = step(abs(PROJECTION_MATRIX[3][3]), 0.5);

	float surface_allow = 1.0;
	if (use_splat_mask && terrain_size_xz.x > 1.0 && terrain_size_xz.y > 1.0) {
		vec2 uv2 = clamp((world_origin.xz - terrain_min_xz) / terrain_size_xz, vec2(0.0), vec2(1.0));
		vec4 sp = textureLod(splat_map, uv2, 0.0);
		if (sp.b > 0.48 || sp.r > 0.52 || (!mask_allow_fairway && sp.g > 0.82)) {
			surface_allow = 0.0;
		} else {
			float disallow_gb = max(sp.r, sp.b);
			float allow_gb = 1.0 - smoothstep(0.42, 0.52, disallow_gb);
			float allow_fw = mask_allow_fairway ? 1.0 : (1.0 - smoothstep(0.74, 0.84, sp.g));
			surface_allow = min(allow_gb, allow_fw);
		}
	}

	// Selective cattail spawning & natural shoreline reed height variation
	float reed_elem_allow = 1.0;
	if (head_ratio > 0.001) {
		if (COLOR.r > 0.25) {
			float cat_hash = fract(sin(dot(world_origin.xz, vec2(19.19, 47.73)) + COLOR.g * 113.1) * 43758.5453);
			float cat_patch = sin(world_origin.x * 0.16 + world_origin.z * 0.13) * 0.5 + 0.5;
			float spawn_prob = head_ratio * mix(0.32, 1.15, cat_patch);
			if (cat_hash > spawn_prob) {
				reed_elem_allow = 0.0;
			} else if (VERTEX.y > 0.0) {
				VERTEX.y *= mix(0.78, 1.24, fract(cat_hash * 31.73));
			}
		} else if (VERTEX.y > 0.0) {
			float blade_hash = fract(sin(dot(world_origin.xz, vec2(12.9898, 78.233)) + COLOR.g * 91.73) * 43758.5453);
			float wave_patch = sin(world_origin.x * 0.14 - world_origin.z * 0.11) * 0.5 + 0.5;
			float h_mult = mix(0.65, 1.10, blade_hash) * mix(0.85, 1.14, wave_patch);
			if (blade_hash > 0.86) {
				h_mult *= mix(1.05, 1.18, (blade_hash - 0.86) / 0.14);
			}
			VERTEX.y *= h_mult;
			VERTEX.xz *= mix(0.92, 1.14, blade_hash);
		}
	}

	v_cull_mask = dist_scale * surface_allow * ortho_allow * reed_elem_allow;
	VERTEX *= v_cull_mask;

	// Natural reed arch & wind sway (stiffer stems on cattails, supple arch on marsh grass)
	float flex = v_height_pct * v_height_pct;
	if (head_ratio > 0.001 && COLOR.r > 0.25) {
		flex *= 0.52;
	}
	vec2 wind_dir = length(wind_direction) > 0.01 ? normalize(wind_direction) : normalize(vec2(0.85, 0.52));
	float gust_phase = dot(world_origin.xz, wind_dir * 0.19) + TIME * wind_speed + v_seed * 6.28318;
	float gust = sin(gust_phase) * 0.68 + sin(gust_phase * 2.15 + 1.3) * 0.24 + sin(gust_phase * 3.8 + COLOR.g * 5.0) * 0.08;

	float sway = gust * wind_strength * flex * v_cull_mask;
	VERTEX.xz += wind_dir * sway;
	VERTEX.y -= abs(sway) * 0.22;

	// Preserve 3D cylindrical radial normal on cattail seed heads; blend upward lighting normal on reed blades
	float normal_keep = (head_ratio > 0.001 && COLOR.r > 0.75) ? 0.82 : 0.26;
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), NORMAL, normal_keep));
}

void fragment() {
	if (v_cull_mask < 0.02) {
		discard;
	}

	// Synchronized drifting cloud shadow (0.0028 matching terrain)
	vec2 cloud_uv = v_world_xz * 0.0028 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	float cloud_shade = mix(1.0, 1.0 - cloud_shadow_strength, smoothstep(0.08, 0.58, cloud_n));

	float aerial = smoothstep(95.0, 500.0, v_cam_dist) * 0.30;

	if (head_ratio > 0.001 && v_vert_color.r > 0.75) {
		// 3D Cylindrical Velvety Brown Cattail Seed Head ("cigar")
		float head_v = clamp(v_vert_color.b, 0.0, 1.0);
		float end_taper = smoothstep(0.0, 0.18, head_v) * smoothstep(1.0, 0.82, head_v);
		float velvet_band = sin(head_v * 38.0 + v_seed * 11.0) * 0.5 + 0.5;
		float fuzzy_grain = fract(sin(dot(UV * vec2(29.3, 97.1) + vec2(v_seed * 17.3), vec2(12.9898, 78.233))) * 43758.5453);
		float mature_burst = smoothstep(0.76, 0.96, fract(v_seed * 7.31)) * smoothstep(0.66, 0.94, fuzzy_grain) * smoothstep(0.15, 0.85, head_v);

		vec3 dark_cigar = head_color * 0.76;
		vec3 warm_cigar = head_color * 1.24 + vec3(0.04, 0.02, 0.005);
		vec3 cat_col = mix(dark_cigar, warm_cigar, end_taper * (0.65 + 0.35 * velvet_band));
		cat_col *= (0.90 + 0.20 * fuzzy_grain);
		cat_col = mix(cat_col, head_fuzz_color, mature_burst * 0.55);
		cat_col *= cloud_shade;
		cat_col = mix(cat_col, aerial_haze_color, aerial);

		ALBEDO = clamp(cat_col, 0.0, 1.0);
		ROUGHNESS = 0.95;
		SPECULAR = 0.03;
		AO = mix(0.68, 1.0, end_taper);
		AO_LIGHT_AFFECT = 0.38;
		BACKLIGHT = mix(head_color, head_fuzz_color, 0.45) * 0.22;
	} else if (head_ratio > 0.001 && v_vert_color.r > 0.25) {
		// Cattail Stalk Stem (v_vert_color.b < 0.5) or Top Male Pollen Spike (v_vert_color.b >= 0.5)
		vec3 stalk_col;
		if (v_vert_color.b >= 0.5) {
			float spike_grain = fract(sin(dot(UV * vec2(19.7, 71.3) + vec2(v_seed * 9.1), vec2(12.9898, 78.233))) * 43758.5453);
			stalk_col = mix(dry_tip_color * 0.95, head_fuzz_color * 1.15, 0.42 + 0.25 * spike_grain);
			BACKLIGHT = dry_tip_color * 0.32;
			ROUGHNESS = 0.88;
		} else {
			float node_sheath = smoothstep(0.32, 0.0, v_height_pct);
			stalk_col = mix(root_color * 0.92, tip_color * 0.96, smoothstep(0.10, 0.85, v_height_pct)) * v_instance_tint;
			stalk_col = mix(stalk_col, sheath_color, node_sheath * 0.55);
			BACKLIGHT = backlight_color * 0.32;
			ROUGHNESS = 0.72;
		}
		stalk_col *= cloud_shade;
		stalk_col = mix(stalk_col, aerial_haze_color, aerial);
		ALBEDO = clamp(stalk_col, 0.0, 1.0);
		SPECULAR = 0.04;
		AO = mix(0.44, 1.0, smoothstep(0.0, 0.45, v_height_pct));
		AO_LIGHT_AFFECT = 0.35;
	} else {
		float blade_center_dist = abs(UV.x - 0.5) * 2.0;
		float stature = clamp(v_vert_color.a, 0.20, 1.0);
		float dry_seed = v_vert_color.b;

		// Root-to-tip marsh chlorophyll gradient (natural shaded olive base rising to sunlit yellow-green tips)
		vec3 base_col = mix(root_color * 0.92, sheath_color, smoothstep(0.0, 0.26, v_height_pct) * 0.42);
		vec3 mid_reed = mix(root_color * 1.25, tip_color, smoothstep(0.08, 0.78, v_height_pct));
		vec3 blade_col = mix(base_col, mid_reed, smoothstep(0.0, 0.26, v_height_pct));

		// Sun-cured golden-tan reed tips & occasional weathered golden-straw marsh stalks
		if (dry_tip_ratio > 0.001) {
			float dry_thresh = 1.0 - dry_tip_ratio * mix(0.58, 1.12, stature);
			if (dry_seed > 0.74) {
				float full_dry = smoothstep(0.16, 0.72, v_height_pct);
				blade_col = mix(blade_col, dry_tip_color * 1.05, full_dry * 0.84);
			} else if (dry_seed > dry_thresh) {
				float tip_dry = smoothstep(0.48, 0.98, v_height_pct);
				blade_col = mix(blade_col, dry_tip_color, tip_dry * 0.76);
			}
		}

		blade_col *= v_instance_tint;

		// Parallel longitudinal leaf-vein micro-striation & organic blade-to-blade tint shift
		float vein = sin(UV.x * 26.0 + v_seed * 4.0) * 0.5 + 0.5;
		float blade_noise = fract(sin(v_seed * 43.12 + v_vert_color.g * 19.37) * 43758.5453);
		float hue_var = fract(sin(v_seed * 71.9 + v_vert_color.g * 53.1) * 43758.5453);
		vec3 blade_tint = mix(vec3(0.90, 0.98, 0.88), vec3(1.12, 1.06, 0.82), hue_var);
		blade_col *= blade_tint * (0.90 + 0.20 * blade_noise) * (0.96 + 0.08 * vein);

		// Macro marsh-stand variation across shoreline
		float macro_patch = gnoise(v_world_xz * 0.14) * 0.5 + 0.5;
		blade_col *= mix(0.88, 1.14, macro_patch);

		// Center midrib relief highlight
		float rib = 1.0 - smoothstep(0.0, 0.42, blade_center_dist);
		blade_col *= (0.96 + 0.08 * rib);

		blade_col *= cloud_shade;
		blade_col = mix(blade_col, aerial_haze_color, aerial);

		vec3 blade_norm = normalize(vec3((UV.x - 0.5) * 0.32, (vein - 0.5) * 0.10, 1.0));

		ALBEDO = clamp(blade_col, 0.0, 1.0);
		NORMAL_MAP = blade_norm * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 0.28;
		// Matte organic marsh grass (>= 0.62 roughness eliminates plastic sheen)
		ROUGHNESS = clamp(mix(roughness + 0.08, roughness - 0.06, v_height_pct) + dry_seed * 0.08, 0.62, 0.94);
		SPECULAR = specular * (0.35 + 0.65 * v_height_pct);
		AO = mix(0.42, 1.0, smoothstep(0.0, 0.45, v_height_pct));
		AO_LIGHT_AFFECT = 0.35;
		BACKLIGHT = mix(backlight_color, dry_tip_color * 0.95, clamp(dry_seed - 0.40, 0.0, 0.60)) * backlight_strength * (0.38 + 0.62 * v_height_pct) * (1.0 - aerial * 0.85);
	}
}
