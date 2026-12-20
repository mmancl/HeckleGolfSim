shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Recessed 3D Bunker Shader (GSPro 4.0 10:05-10:12 Ref)
//   - Smooth warm ivory-champagne silica sand (bright cream in direct sun,
//     rich warm taupe-gray under dappled tree canopy shadows)
//   - Fine micro-silica grain sparkle & subtle organic groomed sand contours
//   - Clean narrow beveled earth/root lip (12-20cm recessed drop) with soft
//     ambient undercut shadow beneath overhanging 3D rough turf
// Vertex COLOR encoding:
//   COLOR.r = Sand basin floor weight
//   COLOR.g = Recessed steep earth/soil bevel lip weight
//   COLOR.b = Outer rough turf collar weight
//   COLOR.a = Outer feather alpha
// ============================================================================

uniform sampler2D tex_sand : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_sand : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rough : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 sand_cream_col : source_color = vec3(0.76, 0.70, 0.56);
uniform vec3 sand_warm_col  : source_color = vec3(0.62, 0.55, 0.42);
uniform vec3 soil_bevel_col : source_color = vec3(0.38, 0.32, 0.23);
uniform vec3 soil_dark_col  : source_color = vec3(0.25, 0.20, 0.14);
uniform vec3 turf_collar_col : source_color = vec3(0.16, 0.24, 0.09);

varying vec3 v_world_pos;
varying vec3 v_world_normal;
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
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_vert_color = COLOR;
	v_cam_dist = distance(v_world_pos, INV_VIEW_MATRIX[3].xyz);
}

void fragment() {
	float alpha = clamp(v_vert_color.a, 0.0, 1.0);
	if (alpha < 0.02) {
		discard;
	}

	float w_sand = v_vert_color.r;
	float w_lip  = v_vert_color.g;
	float w_turf = v_vert_color.b;
	float tot = max(w_sand + w_lip + w_turf, 0.001);
	w_sand /= tot;
	w_lip  /= tot;
	w_turf /= tot;

	vec2 uv_sand = v_world_pos.xz * 0.44;
	vec2 uv_turf = v_world_pos.xz * 0.38;

	// 1. Bright, smooth warm ivory-cream silica sand (luminance-preserving so sand is never muddy tan!)
	vec3 s_tex = texture(tex_sand, uv_sand).rgb;
	float s_luma = dot(s_tex, vec3(0.2126, 0.7152, 0.0722));
	float s_avg = max(dot(textureLod(tex_sand, uv_sand, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.05);
	float s_detail = clamp(s_luma / s_avg, 0.86, 1.14);

	float dune = gnoise(v_world_pos.xz * 0.28) * 0.5 + 0.5;
	vec3 col_sand = mix(sand_warm_col, sand_cream_col, 0.55 + dune * 0.45) * s_detail;

	// Visible groomed sand rake combing & fine silica grain
	float rake_phase = dot(v_world_pos.xz, vec2(0.707, -0.707)) * 22.0 + gnoise(v_world_pos.xz * 0.26) * 5.2;
	float rake_wave = sin(rake_phase) * 0.5 + 0.5;
	float rake_fade = 1.0 - smoothstep(8.0, 55.0, v_cam_dist);
	col_sand *= mix(0.955, 1.045, rake_wave * rake_fade + 0.5 * (1.0 - rake_fade));

	float grain_hi = gnoise(v_world_pos.xz * 135.0) * 0.5 + gnoise(v_world_pos.xz * 62.0) * 0.5;
	col_sand *= 1.0 + grain_hi * 0.065 * rake_fade;

	vec3 n_sand = texture(normal_sand, uv_sand).rgb * 2.0 - 1.0;
	vec2 rake_t = vec2(cos(rake_phase), -sin(rake_phase)) * 0.13 * rake_fade;
	n_sand = normalize(vec3(n_sand.xy * 0.55 + rake_t + vec2(grain_hi) * 0.06, max(n_sand.z, 0.84)));

	// 2. Soft, narrow exposed-earth / sandy-loam bunker lip transition (clean manicured rim, never muddy-ringed)
	float strata = gnoise(vec2(v_world_pos.x * 3.8 + v_world_pos.z * 3.8, v_world_pos.y * 28.0)) * 0.5 + 0.5;
	float clod = gnoise(v_world_pos.xz * 8.5) * 0.5 + 0.5;
	vec3 col_lip = mix(soil_dark_col, soil_bevel_col, strata * 0.65 + clod * 0.35);
	// Strong warm sand wash along lower bevel so soil blends naturally into champagne sand
	col_lip = mix(col_lip, col_sand * 0.88, smoothstep(0.16, 0.72, w_sand) * 0.74);
	vec3 n_lip = normalize(vec3((clod - 0.5) * 0.50, (strata - 0.5) * 0.60, 1.0));

	// 3. Outer rough turf rim matching `terrain_splat_ultra.gdshader` regular rough palette
	vec3 r_tex = texture(tex_rough, uv_turf).rgb;
	float r_luma = dot(r_tex, vec3(0.2126, 0.7152, 0.0722));
	float r_avg = max(dot(textureLod(tex_rough, uv_turf, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
	float r_detail = clamp(r_luma / r_avg, 0.55, 1.50);
	float tuft = gnoise(v_world_pos.xz * 12.0) * 0.5 + gnoise(v_world_pos.xz * 32.0) * 0.5;
	vec3 col_turf = turf_collar_col * r_detail * (1.0 + tuft * 0.22);
	vec3 n_turf = mix(vec3(0.0, 0.0, 1.0), texture(normal_rough, uv_turf).rgb * 2.0 - 1.0, 0.65);

	// Organic patchy, narrow grass-to-sand transition along rounded bunker brow
	float edge_jit = gnoise(v_world_pos.xz * 3.8) * 0.14 + gnoise(v_world_pos.xz * 12.5) * 0.06;
	float lip_patch = smoothstep(0.18, 0.82, gnoise(v_world_pos.xz * 1.45 + vec2(4.7, 9.2)) * 0.5 + 0.5);
	float lip_m = smoothstep(0.28, 0.64, w_lip + edge_jit * 0.85);
	float turf_m = smoothstep(0.12, 0.56, w_turf + edge_jit * 0.70);

	// Blend sand softly up into subtle sandy earth pockets, then smoothly into outer rolling rough turf
	vec3 final_col = mix(col_sand, col_lip, lip_m * mix(0.16, 0.34, lip_patch));
	final_col = mix(final_col, col_turf, turf_m);

	// Recessed turf-lip undercut ambient shadow grounding the bunker perimeter
	float undercut_ao = clamp((w_lip - 0.10) * (0.55 + w_sand * 0.95), 0.0, 1.0) * (1.0 - turf_m * 0.85);
	final_col *= mix(1.0, 0.62, undercut_ao * 0.72);

	// Synchronized drifting cloud shadow (0.0028 matching terrain)
	vec2 cloud_uv = v_world_pos.xz * 0.0028 + vec2(TIME * 0.012, TIME * 0.007);
	float cloud_n = gnoise(cloud_uv) * 0.65 + gnoise(cloud_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	final_col *= mix(1.0, 0.90, smoothstep(0.18, 0.62, cloud_n));

	// Subtle sunlit silica sparkle at close range
	float sparkle = smoothstep(0.84, 0.96, gnoise(v_world_pos.xz * 210.0) * 0.5 + 0.5) * w_sand * rake_fade;

	vec3 final_n = normalize(mix(mix(n_sand, n_lip, lip_m), n_turf, turf_m));

	ALBEDO = clamp(final_col, 0.0, 1.0);
	ALPHA = alpha;
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.45, 0.85, max(lip_m, turf_m));
	ROUGHNESS = clamp(mix(0.84 - sparkle * 0.30, 0.94, max(lip_m, turf_m)), 0.48, 0.98);
	SPECULAR = mix(0.14 + sparkle * 0.25, 0.05, max(lip_m, turf_m));
	AO = clamp(1.0 - undercut_ao * 0.45, 0.48, 1.0);
	AO_LIGHT_AFFECT = 0.28;
}
