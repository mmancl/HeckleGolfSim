shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Cinema-Realistic Driving Range Turf Shader (Ultra Graphics Mode)
// Features:
//   - Manicured emerald target fairway corridor with soft contour mower stripes
//   - First-cut collar -> cool dark-emerald regular rough -> warm olive medium rough
//     -> golden-straw/olive mottled native fescue along outer flanks
//   - Drifting cumulus cloud shadows for natural outdoor depth
// ============================================================================

uniform sampler2D tex_fairway : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_fairway : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_fairway : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_fairway : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform sampler2D tex_rough : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rough : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_rough : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform float corridor_half_width = 26.0;
uniform float blend_margin = 1.25;
uniform float tee_start_x = -12.0;
uniform float tee_blend_x = 4.0;
uniform float max_range_dist = 320.04;
uniform float uv_scale_fairway = 0.14;
uniform float uv_scale_rough = 0.10;
uniform float normal_depth = 0.98;
uniform float stripe_strength = 0.42;

uniform vec3 fw_light_col    : source_color = vec3(0.23, 0.38, 0.125);
uniform vec3 fw_dark_col     : source_color = vec3(0.175, 0.305, 0.10);
uniform vec3 reg_rough_col   : source_color = vec3(0.15, 0.28, 0.095);
uniform vec3 med_olive_col   : source_color = vec3(0.20, 0.31, 0.115);
uniform vec3 med_warm_col    : source_color = vec3(0.32, 0.35, 0.145);
uniform vec3 fescue_olive    : source_color = vec3(0.22, 0.30, 0.12);
uniform vec3 fescue_straw    : source_color = vec3(0.44, 0.39, 0.20);

varying vec3 v_world_pos;
varying vec3 v_cam_pos;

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
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float cam_dist = distance(v_world_pos, v_cam_pos);

	// Distance outside manicured target fairway corridor
	float edge_wobble = gnoise(wp * 0.08) * 1.4;
	float lat_outside = abs(wp.y) - (corridor_half_width + edge_wobble);
	float fwd_inside = smoothstep(tee_start_x - tee_blend_x, tee_start_x, wp.x)
	                 * (1.0 - smoothstep(max_range_dist - 14.0, max_range_dist + 4.0, wp.x));
	float fw_mask = (1.0 - smoothstep(-blend_margin, blend_margin, lat_outside)) * fwd_inside;

	vec2 uv_f = wp * uv_scale_fairway;
	vec2 uv_r = wp * uv_scale_rough;

	vec3 f_tex = mix(texture(tex_fairway, uv_f).rgb, texture(tex_fairway, uv_f * 0.43 + vec2(0.31, 0.57)).rgb, 0.30);
	float f_luma_avg = max(dot(textureLod(tex_fairway, uv_f, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
	float f_detail = clamp(dot(f_tex, vec3(0.2126, 0.7152, 0.0722)) / f_luma_avg, 0.58, 1.50);
	float close_blade_fade = 1.0 - smoothstep(10.0, 40.0, cam_dist);
	float grain = (gnoise(wp * 26.0) * 0.55 + gnoise(wp * 54.0 + vec2(17.1, 9.3)) * 0.45) * close_blade_fade;
	float stripe_wave = smoothstep(0.22, 0.78, sin(wp.y * 1.18 + gnoise(wp * 0.025) * 0.9) * 0.5 + 0.5);
	vec3 fw_pal = mix(fw_dark_col, fw_light_col, stripe_wave * stripe_strength + (1.0 - stripe_strength) * 0.5);
	vec3 col_fw = mix(f_tex * vec3(0.76, 0.90, 0.54), fw_pal * f_detail, 0.84) * (1.0 + grain * 0.08);

	// Grazing velvet sheen along mower grain
	vec3 view_dir = normalize(v_cam_pos - v_world_pos);
	vec2 view_xz = normalize(view_dir.xz + vec2(0.0001));
	float graze_angle = pow(clamp(1.0 - abs(view_dir.y), 0.0, 1.0), 1.7);
	float mow_sheen = clamp(0.5 + 0.5 * view_xz.x * (stripe_wave * 2.0 - 1.0), 0.0, 1.0);
	col_fw = mix(col_fw, mix(col_fw * 0.93, col_fw * 1.11 + vec3(0.010, 0.014, 0.008), mow_sheen), (0.35 + 0.65 * graze_angle) * 0.55);

	// First cut collar
	float collar = smoothstep(0.02, 0.32, fw_mask) * (1.0 - smoothstep(0.40, 0.85, fw_mask));
	col_fw = mix(col_fw, col_fw * vec3(0.90, 0.93, 0.88), collar * 0.52);

	// Multi-tier rough outside corridor: Regular dark emerald (0..6m) -> Medium olive (6..15m) -> Native fescue (15m+)
	vec3 r_tex = mix(texture(tex_rough, uv_r).rgb, texture(tex_rough, uv_r * 0.41 + vec2(0.19, 0.63)).rgb, 0.35);
	float r_luma_avg = max(dot(textureLod(tex_rough, uv_r, 4.5).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
	float r_detail = clamp(dot(r_tex, vec3(0.2126, 0.7152, 0.0722)) / r_luma_avg, 0.50, 1.58);
	float tuft_n = gnoise(wp * 2.2) * 0.5 + gnoise(wp * 6.5) * 0.5;
	float out_d = max(lat_outside, 0.0) + (1.0 - fwd_inside) * max(wp.x - max_range_dist + 12.0, 0.0);

	vec3 col_reg = reg_rough_col * r_detail;
	float med_w = smoothstep(4.5, 11.5, out_d + tuft_n * 2.6);
	float deep_w = smoothstep(13.0, 24.0, out_d + tuft_n * 3.8);

	vec3 col_med = mix(med_olive_col, med_warm_col, gnoise(wp * 0.22) * 0.5 + 0.5) * r_detail;
	float straw_p = clamp((gnoise(wp * 0.085) * 0.5 + 0.5) * 0.7 + (gnoise(wp * 0.21) * 0.5 + 0.5) * 0.3, 0.0, 1.0);
	vec3 col_deep = mix(fescue_olive, fescue_straw, straw_p) * r_detail;

	vec3 col_rough = mix(col_reg, col_med, med_w);
	col_rough = mix(col_rough, col_deep, deep_w);

	// Subtle drifting cloud shadow
	vec2 c_uv = wp * 0.0042 + vec2(TIME * 0.012, TIME * 0.007);
	float c_n = gnoise(c_uv) * 0.65 + gnoise(c_uv * 2.3 + vec2(4.1, 8.3)) * 0.35;
	float c_shade = mix(1.0, 0.90, smoothstep(0.18, 0.62, c_n));

	vec3 final_col = mix(col_rough, col_fw, fw_mask) * c_shade;
	vec3 n_fw = texture(normal_fairway, uv_f).rgb * 2.0 - 1.0;
	n_fw = normalize(n_fw + vec3(1.0, 0.0, 0.0) * (stripe_wave - 0.5) * 0.14);
	vec3 n_r = texture(normal_rough, uv_r).rgb * 2.0 - 1.0;
	vec3 final_n = normalize(mix(n_r, n_fw * vec3(0.58, 0.58, 1.0), fw_mask));

	ALBEDO = clamp(final_col, 0.0, 1.0);
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_depth * (1.0 - smoothstep(45.0, 180.0, cam_dist) * 0.45);
	ROUGHNESS = mix(0.92, 0.85, fw_mask);
	AO = mix(0.82, 0.95, fw_mask);
	SPECULAR = 0.035;
	BACKLIGHT = vec3(0.12, 0.18, 0.05) * (1.0 - fw_mask * 0.45);
}
