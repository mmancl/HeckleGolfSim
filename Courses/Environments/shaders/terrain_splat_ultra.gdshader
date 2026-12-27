shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Ultra Photorealistic Golf Terrain Splat Shader (Phase 2 — Physical PBR)
//   - All PBR channels wired: ao_*, roughness_tex_*, height_* (or packed ORM)
//   - Height-interlocked PBR splat blending across natural material edges
//   - Dual-scale histogram-preserving stochastic hex-tiling (zero grid repeat)
//   - Packed tileable noise/derivative LUTs (zero per-pixel analytic gnoise())
//   - Anti-glare anisotropic fiber turf BRDF driven by RG8 Mower-Lay Direction
//     Field (hard roughness floors >=0.72 green / >=0.78 fairway / >=0.86 rough
//     + grazing-angle Fresnel clamp <=0.22 — zero shiny/plastic low-sun glare!)
//   - 8-step Parallax Occlusion Mapping (0-18m) on bunker sand & pine-straw duff
//   - Zero fake lighting hacks: no cloud_shade, no relief_factor/bank_darkening,
//     no additive albedo glow; strict linear reflectance [0.03..0.82] + BACKLIGHT
// ============================================================================

uniform sampler2D splat_map : filter_linear, repeat_disable;
uniform sampler2D terrain_ao_map : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D deep_rough_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_deep_rough_map = false;

// Phase 1 Dual-Resolution Signed Distance Field (SDF) Agronomy Masks + De-Lighted Aerial Macro-Tint
uniform sampler2D sdf_agronomy_a : filter_linear, repeat_disable; // R=Green(±6m), G=Fairway(±6m), B=Bunker(±4m), A=Mulch(±4m)
uniform sampler2D sdf_agronomy_b : filter_linear, repeat_disable; // R=CartPath(±4m), G=Water(±6m), B=Tee(±4m), A=NativeFescueTier
uniform bool has_sdf_agronomy = false;
uniform sampler2D sdf_clipmap_a : filter_linear, repeat_disable;
uniform sampler2D sdf_clipmap_b : filter_linear, repeat_disable;
uniform bool has_sdf_clipmap = false;
uniform vec4 sdf_clipmap_bounds = vec4(0.0, 0.0, 1.0, 1.0); // minX, minZ, sizeX, sizeZ
uniform sampler2D aerial_macro_tint : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_aerial_macro_tint = false;
uniform float macro_tint_strength : hint_range(0.0, 0.5) = 0.22;

// Phase 3 Seamless Course-to-Regional-DEM Outer Border Cross-Fade
uniform bool has_regional_edge_blend = false;
uniform vec4 course_edge_bounds = vec4(-1500.0, -700.0, 900.0, 1150.0); // minX, minZ, maxX, maxZ
uniform vec4 regional_dem_bounds = vec4(-22000.0, -22000.0, 22000.0, 22000.0); // minX, minZ, maxX, maxZ
uniform sampler2D tex_edge_regional_aerial : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_edge_regional_aerial = false;
uniform vec3 edge_forest_dark : source_color = vec3(0.062, 0.112, 0.070);
uniform vec3 edge_forest_mid  : source_color = vec3(0.108, 0.168, 0.088);
uniform vec3 edge_meadow_col  : source_color = vec3(0.155, 0.220, 0.108);
uniform sampler2D off_course_field_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_off_course_field_map = false;

// Phase 2 Packed Noise / Derivative LUTs (replace 30+ analytic gnoise() calls!)
uniform sampler2D noise_macro_lut  : hint_default_white, filter_linear_mipmap, repeat_enable; // R=macro, G=mid, B=dR/dx, A=dR/dz
uniform sampler2D noise_detail_lut : hint_default_white, filter_linear_mipmap, repeat_enable; // R=clump, G=micro, B=dR/dx, A=dR/dz
uniform sampler2D hex_noise_lut    : hint_default_white, filter_linear_mipmap, repeat_enable; // R=warpA, G=warpB, B=ridge, A=sparkle

// Phase 2 Per-Hole 1024x1024 RG8 Mower-Lay Direction Field (R=leanX, G=leanZ encoded 0..1)
uniform sampler2D mower_lay_field : filter_linear_mipmap, repeat_disable;
uniform bool has_mower_lay_field = false;
uniform vec4 mower_lay_bounds = vec4(0.0, 0.0, 1.0, 1.0); // minX, minZ, sizeX, sizeZ

uniform sampler2D ultra_rough_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_ultra_rough_map = false;
uniform sampler2D ultra_shoreline_map : hint_default_black, filter_linear, repeat_disable;
uniform bool has_ultra_shoreline_map = false;
uniform bool enable_ultra_fescue_wildflowers = true;
uniform bool has_range_markings = false;
uniform sampler2D range_numbers_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 range_numbers_bounds = vec4(18.0, -18.0, 325.0, 18.0); // minX, minZ, maxX, maxZ

// Phase 4: Synchronized cloud shadows, Canopy Bent-Normal GI, planar clip & weather wetness
global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;
global uniform float ultra_dew_amount;
global uniform bool ultra_planar_clip_active;
global uniform float ultra_water_clip_y;
global uniform vec3 ultra_refl_cam_pos;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D canopy_bent_normal_tex : hint_default_white, filter_linear, repeat_disable;
uniform vec4 canopy_gi_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool has_canopy_gi = false;

// Base Albedo Textures (source_color -> auto sRGB-to-linear)
uniform sampler2D tex_rough     : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_green     : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_fairway   : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_bunker    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_mulch     : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rock      : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_rock_tex = false;

// Optional 4K Ultra Pack Dedicated Layers (collar, native fescue, pond shoreline)
uniform sampler2D tex_collar    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_fescue    : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_shoreline : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_collar_pack = false;
uniform bool has_fescue_pack = false;
uniform bool has_shoreline_pack = false;

// Normal Maps
uniform sampler2D normal_rough     : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_green     : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_fairway   : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_bunker    : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_mulch     : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_rock      : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_collar    : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_fescue    : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_shoreline : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

// Legacy Individual AO / Roughness / Height Maps (now fully wired!)
uniform sampler2D ao_rough   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_green   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_fairway : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_bunker  : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_mulch   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D roughness_tex_rough   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex_green   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex_fairway : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex_bunker  : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex_mulch   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D height_rough   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D height_green   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D height_fairway : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D height_bunker  : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D height_mulch   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

// Packed 4K Ultra Pack ORM Textures (R=AO, G=Roughness, B=Height — single tap!)
uniform bool has_orm_pack = false;
uniform sampler2D orm_rough     : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_green     : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_fairway   : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_bunker    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_mulch     : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_collar    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_fescue    : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_shoreline : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

// Physical UV Scales (calibrated to real-world meters via BASE_UV_SCALE = 0.1)
uniform float uv_scale_rough     : hint_range(0.01, 1.0) = 0.38;
uniform float uv_scale_green     : hint_range(0.01, 1.0) = 0.50;
uniform float uv_scale_fairway   : hint_range(0.01, 1.0) = 0.44;
uniform float uv_scale_bunker    : hint_range(0.01, 1.0) = 0.42;
uniform float uv_scale_mulch     : hint_range(0.01, 1.0) = 0.38;
uniform float uv_scale_collar    : hint_range(0.01, 1.0) = 0.55;
uniform float uv_scale_fescue    : hint_range(0.01, 1.0) = 0.31;
uniform float uv_scale_shoreline : hint_range(0.01, 1.0) = 0.38;

uniform float roughness_rough   : hint_range(0.0, 1.0) = 0.94;
uniform float roughness_green   : hint_range(0.0, 1.0) = 0.80;
uniform float roughness_fairway : hint_range(0.0, 1.0) = 0.84;
uniform float roughness_bunker  : hint_range(0.0, 1.0) = 0.92;
uniform float roughness_mulch   : hint_range(0.0, 1.0) = 0.94;

uniform float normal_depth : hint_range(0.0, 2.0) = 0.62;
uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform float height_blend_contrast : hint_range(0.0, 1.0) = 0.38;
uniform vec2 hole_mow_direction = vec2(0.707, 0.707);
uniform vec3 active_tee_pos = vec3(0.0, -9999.0, 0.0);
uniform vec3 active_hole_pos = vec3(0.0, -9999.0, 0.0);
uniform float active_hole_radius = 0.054;
uniform float pom_depth_bunker : hint_range(0.0, 0.08) = 0.032;
uniform float pom_depth_mulch  : hint_range(0.0, 0.08) = 0.040;
uniform float turf_lean_tilt_deg : hint_range(12.0, 30.0) = 22.0;
uniform float hyperreal_turf_v2 : hint_range(0.0, 1.0) = 1.0;
uniform float desert_biome_weight : hint_range(0.0, 1.0) = 0.0;
uniform vec3 biome_sand_tint : source_color = vec3(1.0, 0.97, 0.91);

// Physical linear-calibrated turf & agronomy pigment references (source_color -> sRGB to linear)
uniform vec3 green_turf_col        : source_color = vec3(0.20, 0.36, 0.115);
uniform vec3 fairway_turf_col      : source_color = vec3(0.22, 0.37, 0.12);
uniform vec3 collar_turf_col       : source_color = vec3(0.16, 0.295, 0.092);
uniform vec3 reg_rough_dark_col    : source_color = vec3(0.13, 0.25, 0.085);
uniform vec3 reg_rough_light_col   : source_color = vec3(0.185, 0.315, 0.108);
uniform vec3 shore_damp_earth_col  : source_color = vec3(0.15, 0.115, 0.075);
uniform vec3 shore_sedge_col       : source_color = vec3(0.17, 0.27, 0.10);
uniform vec3 shore_golden_bank_col : source_color = vec3(0.36, 0.31, 0.15);
uniform vec3 med_rough_olive_col   : source_color = vec3(0.135, 0.245, 0.082);
uniform vec3 med_rough_warm_col    : source_color = vec3(0.185, 0.275, 0.098);
uniform vec3 fescue_olive_col      : source_color = vec3(0.145, 0.240, 0.086);
uniform vec3 fescue_straw_col      : source_color = vec3(0.245, 0.285, 0.122);
uniform vec3 fescue_tip_col        : source_color = vec3(0.305, 0.325, 0.145);
uniform vec3 wildflower_yellow_col : source_color = vec3(0.76, 0.64, 0.22);
uniform vec3 wildflower_white_col  : source_color = vec3(0.82, 0.83, 0.76);
uniform vec3 pine_duff_dark_col    : source_color = vec3(0.20, 0.14, 0.085);
uniform vec3 pine_duff_warm_col    : source_color = vec3(0.34, 0.24, 0.14);
uniform vec3 native_sand_waste_col : source_color = vec3(0.64, 0.53, 0.39);
uniform vec3 bunker_sand_col       : source_color = vec3(0.76, 0.71, 0.60);

const float BASE_UV_SCALE = 0.1;

varying vec3 v_world_normal;
varying vec3 v_world_pos;
varying vec3 v_cam_pos;

void vertex() {
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_cam_pos = INV_VIEW_MATRIX[3].xyz;
}

// Fast 1-tap LUT wrappers (zero analytic gnoise!)
vec4 lut_macro(vec2 wp, float freq) {
	return texture(noise_macro_lut, wp * freq);
}

vec4 lut_detail(vec2 wp, float freq) {
	return texture(noise_detail_lut, wp * freq);
}

vec4 lut_hex(vec2 wp, float freq) {
	return texture(hex_noise_lut, wp * freq);
}

// Shared macro fescue patch lookup (matched to grass_blades_ultra.gdshader for zero-pop LOD)
float ultra_fescue_straw_patch(vec2 wp) {
	float n1 = lut_macro(wp, 0.011).r;
	float n2 = lut_macro(wp + vec2(31.7, 17.3), 0.026).g;
	return clamp(n1 * 0.68 + n2 * 0.32, 0.0, 1.0);
}

// Histogram-preserving stochastic hex-tiling (3-vertex triangular lattice)
// Eliminates visible grid repetition while preserving micro-contrast via variance normalization
vec2 hash_cell_offset(vec2 cell) {
	vec2 p = fract(cell * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.xx + p.yx) * p.xy);
}

vec3 sample_hex_hist(sampler2D tex, vec2 uv, vec2 dx, vec2 dy) {
	// Simplex/triangular skew grid
	const mat2 to_hex = mat2(vec2(1.0, -0.57735027), vec2(0.0, 1.15470054));
	vec2 grid = to_hex * (uv * 0.68);
	vec2 base = floor(grid);
	vec2 f = fract(grid);

	vec3 w;
	vec2 v1, v2, v3;
	if (f.x + f.y <= 1.0) {
		v1 = base;
		v2 = base + vec2(1.0, 0.0);
		v3 = base + vec2(0.0, 1.0);
		w = vec3(1.0 - f.x - f.y, f.x, f.y);
	} else {
		v1 = base + vec2(1.0, 1.0);
		v2 = base + vec2(0.0, 1.0);
		v3 = base + vec2(1.0, 0.0);
		w = vec3(f.x + f.y - 1.0, 1.0 - f.x, 1.0 - f.y);
	}
	// Smooth sharpening weights reduce triple-overlap blur
	w = pow(max(w, vec3(0.0001)), vec3(3.2));
	float w_sum = w.x + w.y + w.z;
	w /= w_sum;

	vec3 c1 = textureGrad(tex, uv + hash_cell_offset(v1), dx, dy).rgb;
	vec3 c2 = textureGrad(tex, uv + hash_cell_offset(v2), dx, dy).rgb;
	vec3 c3 = textureGrad(tex, uv + hash_cell_offset(v3), dx, dy).rgb;

	// Histogram-preserving variance restoration around texture mean (softened to prevent distant sparkle)
	vec3 mean_col = textureLod(tex, uv, 6.0).rgb;
	float inv_norm = clamp(inversesqrt(max(dot(w, w), 0.32)), 1.0, 1.24);
	vec3 blended = mean_col + ((c1 - mean_col) * w.x + (c2 - mean_col) * w.y + (c3 - mean_col) * w.z) * inv_norm;
	return clamp(blended, vec3(0.0), vec3(1.0));
}

// Fast 2-tap rotated stochastic blend for secondary normal/ORM channels (distant or detail)
vec3 sample_stoch_pair(sampler2D tex, vec2 uv, vec2 wp) {
	vec3 a = texture(tex, uv).rgb;
	vec2 ruv = vec2(uv.x * 0.8660 - uv.y * 0.5, uv.x * 0.5 + uv.y * 0.8660) * 0.79 + vec2(0.31, 0.57);
	vec3 b = texture(tex, ruv).rgb;
	float m = smoothstep(0.28, 0.72, lut_hex(wp, 0.015).r);
	return mix(a, b, m);
}

// Smooth crossfade from hex-tiled close detail to rotated stochastic distant filtering (zero distance pop)
vec3 sample_turf_albedo(sampler2D tex, vec2 uv, vec2 dx, vec2 dy, vec2 wp, float cam_dist) {
	float far_t = smoothstep(52.0, 74.0, cam_dist);
	if (far_t >= 0.999) {
		return sample_stoch_pair(tex, uv, wp);
	}
	vec3 h_col = sample_hex_hist(tex, uv, dx, dy);
	if (far_t <= 0.001) {
		return h_col;
	}
	return mix(h_col, sample_stoch_pair(tex, uv, wp), far_t);
}

vec3 sample_turf_normal(sampler2D tex, vec2 uv, vec2 wp, float cam_dist) {
	float far_t = smoothstep(22.0, 48.0, cam_dist);
	if (far_t >= 0.999) {
		return texture(tex, uv).rgb;
	}
	vec3 s_n = sample_stoch_pair(tex, uv, wp);
	if (far_t <= 0.001) {
		return s_n;
	}
	return mix(s_n, texture(tex, uv).rgb, far_t);
}

// Sample ORM either from packed 4K ORM map (single tap!) or individual AO/Rough/Height maps
vec3 sample_orm(
	sampler2D orm_tex, sampler2D ao_tex, sampler2D rgh_tex, sampler2D hgt_tex,
	vec2 uv, bool use_packed
) {
	if (use_packed) {
		return texture(orm_tex, uv).rgb;
	}
	return vec3(
		texture(ao_tex, uv).r,
		texture(rgh_tex, uv).r,
		texture(hgt_tex, uv).r
	);
}

// Safe 8-step Parallax Occlusion Mapping gated to 0-18m (no mesh TANGENT attribute required)
vec2 apply_pom_8step(sampler2D h_tex, int h_channel, vec2 uv, vec3 v_world_to_cam, vec3 wn, float depth_m, float pom_fade) {
	float eff_depth = depth_m * pom_fade;
	if (eff_depth <= 0.0005) {
		return uv;
	}
	// Construct stable orthonormal world-tangent basis perpendicular to surface normal
	vec3 up_ref = abs(wn.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	vec3 t_vec = normalize(cross(up_ref, wn));
	vec3 b_vec = normalize(cross(wn, t_vec));
	vec3 view_ts = vec3(dot(v_world_to_cam, t_vec), dot(v_world_to_cam, b_vec), max(dot(v_world_to_cam, wn), 0.38));

	const int STEPS = 8;
	float layer_step = 1.0 / float(STEPS);
	vec2 delta_uv = (view_ts.xy / view_ts.z) * eff_depth * layer_step;

	vec2 cur_uv = uv;
	float cur_layer = 0.0;
	vec3 s0 = texture(h_tex, cur_uv).rgb;
	float cur_h = 1.0 - (h_channel == 2 ? s0.b : s0.r);

	for (int i = 0; i < STEPS; i++) {
		if (cur_layer >= cur_h) {
			break;
		}
		cur_uv -= delta_uv;
		vec3 si = texture(h_tex, cur_uv).rgb;
		cur_h = 1.0 - (h_channel == 2 ? si.b : si.r);
		cur_layer += layer_step;
	}
	vec2 prev_uv = cur_uv + delta_uv;
	vec3 sp = texture(h_tex, prev_uv).rgb;
	float prev_h = 1.0 - (h_channel == 2 ? sp.b : sp.r);
	float after_d = cur_h - cur_layer;
	float before_d = prev_h - (cur_layer - layer_step);
	float wt = clamp(after_d / max(after_d - before_d, 0.0001), 0.0, 1.0);
	return mix(cur_uv, prev_uv, wt);
}

// 4-tap central-difference gradient of bunker SDF (zero 2x2 dFdx/dFdy blockiness!)
vec2 sample_bunker_sdf_grad(vec2 wp, vec2 uv2, float clip_w) {
	vec2 off_uv = clip_w > 0.5
		? vec2(0.45 / max(sdf_clipmap_bounds.z, 1.0), 0.45 / max(sdf_clipmap_bounds.w, 1.0))
		: vec2(0.00045, 0.00045);
	if (clip_w > 0.5 && has_sdf_clipmap) {
		vec2 cuv = (wp - sdf_clipmap_bounds.xy) / max(sdf_clipmap_bounds.zw, vec2(0.001));
		float bx_p = texture(sdf_clipmap_a, cuv + vec2(off_uv.x, 0.0)).b;
		float bx_n = texture(sdf_clipmap_a, cuv - vec2(off_uv.x, 0.0)).b;
		float bz_p = texture(sdf_clipmap_a, cuv + vec2(0.0, off_uv.y)).b;
		float bz_n = texture(sdf_clipmap_a, cuv - vec2(0.0, off_uv.y)).b;
		return vec2(bx_p - bx_n, bz_p - bz_n);
	}
	float bx_p = texture(sdf_agronomy_a, uv2 + vec2(off_uv.x, 0.0)).b;
	float bx_n = texture(sdf_agronomy_a, uv2 - vec2(off_uv.x, 0.0)).b;
	float bz_p = texture(sdf_agronomy_a, uv2 + vec2(0.0, off_uv.y)).b;
	float bz_n = texture(sdf_agronomy_a, uv2 - vec2(0.0, off_uv.y)).b;
	return vec2(bx_p - bx_n, bz_p - bz_n);
}

// Compute physical signed mower-lay blade-lean vector (length tapers to 0 at roller seams!)
vec2 sample_mower_lean(
	vec2 wp, vec2 mow_dir, vec2 mow_perp,
	float green_w, float fairway_w, float sdf_green_m, float sdf_tee_m,
	vec2 sdf_g_grad, bool has_sdf,
	float sdf_fairway_m, vec2 sdf_f_grad, vec2 sdf_t_grad, float v2_on
) {
	vec2 g_dir = vec2(mow_dir.x * 0.9063 - mow_dir.y * 0.4226, mow_dir.x * 0.4226 + mow_dir.y * 0.9063);
	vec2 g_perp = vec2(-g_dir.y, g_dir.x);

	if (has_mower_lay_field) {
		vec2 muv = (wp - mower_lay_bounds.xy) / max(mower_lay_bounds.zw, vec2(0.001));
		if (muv.x > 0.005 && muv.x < 0.995 && muv.y > 0.005 && muv.y < 0.995) {
			vec2 raw_rg = texture(mower_lay_field, muv).rg * 2.0 - 1.0;
			// Clean tiny 8-bit 128/255 residual bias outside mown zones
			float rlen = length(raw_rg);
			if (rlen > 0.04) {
				if (v2_on > 0.5) {
					if (has_sdf && sdf_tee_m > -0.15 && sdf_tee_m < 0.90) {
						float t_ring_s = sdf_tee_m < 0.0 ? -1.0 : 1.0;
						vec2 t_grad = length(sdf_t_grad) > 0.00005 ? normalize(sdf_t_grad) : mow_perp;
						return vec2(-t_grad.y, t_grad.x) * t_ring_s;
					}
					if (green_w > 0.05 && (!has_sdf || sdf_green_m >= 0.95)) {
						float sc = sin((dot(wp, g_dir) / 0.95) * 3.14159265);
						float tc = clamp(abs(sc) / 0.30, 0.0, 1.0);
						float cross_wave = (tc * tc * (3.0 - 2.0 * tc)) * (sc >= 0.0 ? 1.0 : -1.0);
						return mix(raw_rg, g_perp * cross_wave, 0.16);
					}
					if (has_sdf && sdf_tee_m >= 0.90) {
						float sc = sin((dot(wp, mow_dir) / 1.0) * 3.14159265);
						float tc = clamp(abs(sc) / 0.36, 0.0, 1.0);
						float cross_wave = (tc * tc * (3.0 - 2.0 * tc)) * (sc >= 0.0 ? 1.0 : -1.0);
						return mix(raw_rg, mow_perp * cross_wave, 0.16);
					}
				}
				return raw_rg;
			}
			if (green_w < 0.05 && fairway_w < 0.05) {
				return vec2(0.0);
			}
		}
	}

	// Seamless analytical contour-aligned mower-lay fallback outside clipmap bounds
	float macro_warp = (lut_macro(wp, 0.004).r - 0.5) * 2.0;
	if (green_w > 0.05) {
		// 95cm cross-mow passes rotated ~25° relative to approach line
		float s = sin((dot(wp, g_perp) / 0.95) * 3.14159265);
		float t = clamp(abs(s) / 0.30, 0.0, 1.0);
		float wave = (t * t * (3.0 - 2.0 * t)) * (s >= 0.0 ? 1.0 : -1.0);
		if (has_sdf && sdf_green_m < 0.95) {
			// Perimeter cleanup pass ring
			float ring_s = sdf_green_m < 0.0 ? -1.0 : 1.0;
			vec2 g_grad = length(sdf_g_grad) > 0.00005 ? normalize(sdf_g_grad) : g_perp;
			return vec2(-g_grad.y, g_grad.x) * ring_s;
		}
		vec2 g_lean = g_dir * wave;
		if (v2_on > 0.5) {
			float sc = sin((dot(wp, g_dir) / 0.95) * 3.14159265);
			float tc = clamp(abs(sc) / 0.30, 0.0, 1.0);
			float cross_wave = (tc * tc * (3.0 - 2.0 * tc)) * (sc >= 0.0 ? 1.0 : -1.0);
			g_lean = mix(g_lean, g_perp * cross_wave, 0.16);
		}
		return g_lean;
	}
	if (has_sdf && sdf_tee_m > -0.15) {
		if (v2_on > 0.5 && sdf_tee_m < 0.90) {
			// Crisp perimeter border pass on tees (0..0.9m)
			float ring_s = sdf_tee_m < 0.0 ? -1.0 : 1.0;
			vec2 t_grad = length(sdf_t_grad) > 0.00005 ? normalize(sdf_t_grad) : mow_perp;
			return vec2(-t_grad.y, t_grad.x) * ring_s;
		}
		float s = sin((dot(wp, mow_perp) / 1.0) * 3.14159265);
		float t = clamp(abs(s) / 0.36, 0.0, 1.0);
		vec2 t_lean = mow_dir * ((t * t * (3.0 - 2.0 * t)) * (s >= 0.0 ? 1.0 : -1.0));
		if (v2_on > 0.5) {
			float sc = sin((dot(wp, mow_dir) / 1.0) * 3.14159265);
			float tc = clamp(abs(sc) / 0.36, 0.0, 1.0);
			float cross_wave = (tc * tc * (3.0 - 2.0 * tc)) * (sc >= 0.0 ? 1.0 : -1.0);
			t_lean = mix(t_lean, mow_perp * cross_wave, 0.16);
		}
		return t_lean;
	}
	if (fairway_w > 0.05) {
		if (v2_on > 0.5 && has_sdf && sdf_fairway_m > -1.85 && sdf_fairway_m < 3.20) {
			// 2-pass contour headland cleanup ring on fairways (0..3.2m, pass width 1.60m)
			vec2 f_grad = length(sdf_f_grad) > 0.00005 ? normalize(sdf_f_grad) : mow_perp;
			float hs = sin((max(sdf_fairway_m, 0.0) / 1.60) * 3.14159265);
			float ht = clamp(abs(hs) / 0.34, 0.0, 1.0);
			float h_wave = sdf_fairway_m < 0.0 ? -1.0 : ((ht * ht * (3.0 - 2.0 * ht)) * (hs >= 0.0 ? 1.0 : -1.0));
			return vec2(-f_grad.y, f_grad.x) * h_wave;
		}
		float ribbon_coord = dot(wp, mow_perp) + macro_warp * 1.4;
		float s = sin((ribbon_coord / 1.60) * 3.14159265);
		float t = clamp(abs(s) / 0.36, 0.0, 1.0);
		return mow_dir * ((t * t * (3.0 - 2.0 * t)) * (s >= 0.0 ? 1.0 : -1.0));
	}
	return vec2(0.0);
}

void fragment() {
	if (active_hole_pos.y > -1000.0) {
		vec2 hole_delta = v_world_pos.xz - active_hole_pos.xz;
		if (dot(hole_delta, hole_delta) < active_hole_radius * active_hole_radius) {
			discard;
		}
	}

	float cam_dist = distance(v_world_pos, v_cam_pos);
	float near_detail_fade = 1.0 - smoothstep(28.0, 68.0, cam_dist);
	float close_blade_fade = 1.0 - smoothstep(10.0, 22.0, cam_dist);
	float pom_fade = 1.0 - smoothstep(10.0, 18.0, cam_dist); // Strict 0-18m POM gate
	float pom_fade_bunker = 1.0 - smoothstep(mix(10.0, 13.0, hyperreal_turf_v2), mix(18.0, 22.0, hyperreal_turf_v2), cam_dist);
	// World meters per screen pixel (max axis catches grazing-angle vertical foreshortening!)
	float world_px = max(length(dFdx(v_world_pos.xz)), length(dFdy(v_world_pos.xz)));
	float normal_dist_fade = mix(
		1.0,
		mix(0.14, 0.16, hyperreal_turf_v2),
		smoothstep(mix(18.0, 22.0, hyperreal_turf_v2), mix(95.0, 105.0, hyperreal_turf_v2), cam_dist)
	);

	vec3 wn = normalize(v_world_normal);
	float slope_grade = length(wn.xz);
	vec3 v_dir = normalize(v_cam_pos - v_world_pos);
	vec3 view_dir = -v_dir;
	vec3 light_dir = normalize(-sun_direction);
	vec2 view_xz = length(view_dir.xz) > 0.001 ? normalize(view_dir.xz) : vec2(0.0, 1.0);
	vec2 sun_xz = length(light_dir.xz) > 0.001 ? normalize(light_dir.xz) : vec2(0.0, 1.0);
	float NdotV = clamp(dot(wn, v_dir), 0.0, 1.0);
	float graze_angle = pow(1.0 - NdotV, 1.8);

	// -----------------------------------------------------------------------
	// 1. Agronomy Masks (Dual-Res SDF with zero 9-tap blur!)
	// -----------------------------------------------------------------------
	float splat_green_raw = 0.0;
	float splat_fairway_raw = 0.0;
	float raw_green = 0.0;
	float raw_fairway = 0.0;
	float raw_bunker = 0.0;
	float raw_mulch = 0.0;
	float sdf_green_m = -99.0;
	float sdf_fairway_m = -99.0;
	float sdf_bunk_m = -99.0;
	float sdf_tee_m = -99.0;
	float sdf_fescue_tier = 0.0;
	float sdf_collar_band = 0.0;
	float sdf_first_cut = 0.0;
	vec2 base_uv_dx = dFdx(UV);
	vec2 base_uv_dy = dFdy(UV);
	float clip_w = 0.0;
	float fw_bunk_sdf = 0.0;
	float fw_sweep_coord = fwidth(dot(v_world_pos.xz, vec2(0.76, -0.65)));
	vec2 sdf_g_grad = vec2(0.0, 1.0);
	vec2 sdf_f_grad = vec2(0.0, 1.0);
	vec2 sdf_t_grad = vec2(0.0, 1.0);
	vec2 uv_rock_base = v_world_pos.xz * 0.16;
	vec2 rock_dx = dFdx(uv_rock_base);
	vec2 rock_dy = dFdy(uv_rock_base);

	if (has_sdf_agronomy) {
		// Gentle 5-tap cross filter on course-wide SDF rounds angular OSM polyline corners smoothly
		float eps = 0.00055;
		vec4 sa_xp = texture(sdf_agronomy_a, UV2 + vec2(eps, 0.0));
		vec4 sa_xn = texture(sdf_agronomy_a, UV2 - vec2(eps, 0.0));
		vec4 sa_zp = texture(sdf_agronomy_a, UV2 + vec2(0.0, eps));
		vec4 sa_zn = texture(sdf_agronomy_a, UV2 - vec2(0.0, eps));
		vec4 sa = (texture(sdf_agronomy_a, UV2) * 2.0 + sa_xp + sa_xn + sa_zp + sa_zn) / 6.0;
		vec4 sb = texture(sdf_agronomy_b, UV2);
		vec2 cuv = vec2(0.0);
		if (has_sdf_clipmap) {
			cuv = (v_world_pos.xz - sdf_clipmap_bounds.xy) / max(sdf_clipmap_bounds.zw, vec2(0.001));
			if (cuv.x > 0.01 && cuv.x < 0.99 && cuv.y > 0.01 && cuv.y < 0.99) {
				clip_w = smoothstep(0.01, 0.06, min(min(cuv.x, 1.0 - cuv.x), min(cuv.y, 1.0 - cuv.y)));
				sa = mix(sa, texture(sdf_clipmap_a, cuv), clip_w);
				sb = mix(sb, texture(sdf_clipmap_b, cuv), clip_w);
			}
		}
		sdf_green_m   = (sa.r - 0.5) * 12.0;
		sdf_fairway_m = (sa.g - 0.5) * 12.0;
		sdf_bunk_m  = (sa.b - 0.5) * 8.0;
		float sdf_mulch_m = (sa.a - 0.5) * 8.0;
		sdf_tee_m     = (sb.b - 0.5) * 8.0;
		sdf_fescue_tier = sb.a;
		sdf_g_grad = vec2(sa_xp.r - sa_xn.r, sa_zp.r - sa_zn.r);
		sdf_f_grad = vec2(sa_xp.g - sa_xn.g, sa_zp.g - sa_zn.g);
		if (hyperreal_turf_v2 > 0.5) {
			if (clip_w > 0.5 && has_sdf_clipmap && sdf_fairway_m > -1.9 && sdf_fairway_m < 3.4) {
				vec2 c_off = vec2(0.45 / max(sdf_clipmap_bounds.z, 1.0), 0.45 / max(sdf_clipmap_bounds.w, 1.0));
				sdf_f_grad = vec2(
					texture(sdf_clipmap_a, cuv + vec2(c_off.x, 0.0)).g - texture(sdf_clipmap_a, cuv - vec2(c_off.x, 0.0)).g,
					texture(sdf_clipmap_a, cuv + vec2(0.0, c_off.y)).g - texture(sdf_clipmap_a, cuv - vec2(0.0, c_off.y)).g
				);
			}
			if (sdf_tee_m > -0.25 && sdf_tee_m < 1.15) {
				if (clip_w > 0.5 && has_sdf_clipmap) {
					vec2 c_off = vec2(0.35 / max(sdf_clipmap_bounds.z, 1.0), 0.35 / max(sdf_clipmap_bounds.w, 1.0));
					sdf_t_grad = vec2(
						texture(sdf_clipmap_b, cuv + vec2(c_off.x, 0.0)).b - texture(sdf_clipmap_b, cuv - vec2(c_off.x, 0.0)).b,
						texture(sdf_clipmap_b, cuv + vec2(0.0, c_off.y)).b - texture(sdf_clipmap_b, cuv - vec2(0.0, c_off.y)).b
					);
				} else {
					sdf_t_grad = vec2(
						texture(sdf_agronomy_b, UV2 + vec2(eps, 0.0)).b - texture(sdf_agronomy_b, UV2 - vec2(eps, 0.0)).b,
						texture(sdf_agronomy_b, UV2 + vec2(0.0, eps)).b - texture(sdf_agronomy_b, UV2 - vec2(0.0, eps)).b
					);
				}
			}
		}

		// Organic mower/turf edge breakup (softens raw polygon corners outside high-res clipmap!)
		float blade_fade = 1.0 - smoothstep(18.0, 95.0, cam_dist);
		float macro_warp = (lut_macro(v_world_pos.xz, 0.13).r - 0.5) * 0.28 * mix(1.0, 0.25, clip_w);
		float micro_edge = (lut_detail(v_world_pos.xz, 0.52).g - 0.5) * 0.08 * blade_fade;
		float organic_edge = macro_warp + micro_edge;
		float aa_g = max(0.045, fwidth(sdf_green_m) * 0.85);
		float aa_f = max(0.110, fwidth(sdf_fairway_m) * 1.15);
		fw_bunk_sdf = fwidth(sdf_bunk_m);
		float aa_b = max(0.120, fw_bunk_sdf * 1.25);
		float aa_m = max(0.120, fwidth(sdf_mulch_m) * 1.25);
		float aa_t = max(mix(0.045, 0.085, hyperreal_turf_v2), fwidth(sdf_tee_m) * 0.85);

		raw_green   = smoothstep(-aa_g, aa_g, sdf_green_m + micro_edge * 0.5);
		float tee_m = smoothstep(-aa_t, aa_t, sdf_tee_m + micro_edge * 0.6);
		raw_fairway = max(smoothstep(-aa_f, aa_f, sdf_fairway_m + organic_edge), tee_m);
		float bunker_edge_warp = hyperreal_turf_v2 > 0.5 ? (micro_edge * 0.35) : (organic_edge * 0.55);
		raw_bunker  = smoothstep(-aa_b, aa_b, sdf_bunk_m + bunker_edge_warp);
		// Organic noise-feathered mulch transition (dissolves sharp stamped circular tree-base discs!)
		float mulch_n = (lut_macro(v_world_pos.xz, 0.22).r - 0.5) * 1.25 + (lut_detail(v_world_pos.xz, 0.65).r - 0.5) * 0.55;
		raw_mulch   = smoothstep(-0.95, 0.85, sdf_mulch_m + mulch_n) * 0.52 * (1.0 - desert_biome_weight * 0.94);

		sdf_collar_band = smoothstep(-0.62, -0.34, sdf_green_m + macro_warp * 0.3) * (1.0 - raw_green);
		sdf_first_cut   = hyperreal_turf_v2 > 0.5
			? smoothstep(-1.75, -0.35, max(sdf_fairway_m, sdf_tee_m) + organic_edge * 1.4) * (1.0 - raw_fairway)
			: smoothstep(-2.25, -0.85, sdf_fairway_m + organic_edge * 1.4) * (1.0 - raw_fairway);
		splat_green_raw = smoothstep(-1.5, 0.0, sdf_green_m);
		splat_fairway_raw = smoothstep(-1.8, 0.0, max(sdf_fairway_m, sdf_tee_m));
	} else {
		vec4 sp = texture(splat_map, UV2);
		splat_green_raw = sp.r;
		splat_fairway_raw = sp.g;
		raw_green   = smoothstep(0.46, 0.58, sp.r);
		raw_fairway = smoothstep(0.56, 0.76, sp.g);
		raw_bunker  = smoothstep(0.40, 0.58, sp.b);
		raw_mulch   = smoothstep(0.28, 0.70, sp.a) * (1.0 - desert_biome_weight * 0.94);
	}

	float fairway_w = raw_fairway * clamp(1.0 - raw_green - raw_bunker - raw_mulch, 0.0, 1.0);
	float green_w   = raw_green;
	float bunker_w  = raw_bunker;
	float mulch_w   = raw_mulch;
	float rough_w   = clamp(1.0 - green_w - fairway_w - bunker_w - mulch_w, 0.0, 1.0);

	// -----------------------------------------------------------------------
	// 2. UVs + Packed ORM Pre-Fetch + True Height-Interlocked Splat Blending
	// -----------------------------------------------------------------------
	vec2 uv_rough   = UV * (uv_scale_rough   / BASE_UV_SCALE);
	vec2 uv_green   = UV * (uv_scale_green   / BASE_UV_SCALE);
	vec2 uv_fairway = UV * (uv_scale_fairway / BASE_UV_SCALE);
	vec2 uv_bunker  = UV * (uv_scale_bunker  / BASE_UV_SCALE);
	vec2 uv_mulch   = UV * (uv_scale_mulch   / BASE_UV_SCALE);

	// Close-range 8-step Parallax Occlusion Mapping (0-22m v2 bunker sand, 0-18m mulch!)
	if (bunker_w > 0.05 && pom_fade_bunker > 0.01) {
		if (has_orm_pack) {
			uv_bunker = apply_pom_8step(orm_bunker, 2, uv_bunker, v_dir, wn, pom_depth_bunker, pom_fade_bunker);
		} else {
			uv_bunker = apply_pom_8step(height_bunker, 0, uv_bunker, v_dir, wn, pom_depth_bunker, pom_fade_bunker);
		}
	}
	if (mulch_w > 0.05 && pom_fade > 0.01) {
		if (has_orm_pack) {
			uv_mulch = apply_pom_8step(orm_mulch, 2, uv_mulch, v_dir, wn, pom_depth_mulch, pom_fade);
		} else {
			uv_mulch = apply_pom_8step(height_mulch, 0, uv_mulch, v_dir, wn, pom_depth_mulch, pom_fade);
		}
	}

	vec3 orm_r = vec3(1.0, roughness_rough, 0.5);
	vec3 orm_g = vec3(1.0, roughness_green, 0.5);
	vec3 orm_f = vec3(1.0, roughness_fairway, 0.5);
	vec3 orm_b = vec3(1.0, roughness_bunker, 0.5);
	vec3 orm_m = vec3(1.0, roughness_mulch, 0.5);
	if (rough_w > 0.005)   orm_r = sample_orm(orm_rough, ao_rough, roughness_tex_rough, height_rough, uv_rough, has_orm_pack);
	if (green_w > 0.005)   orm_g = sample_orm(orm_green, ao_green, roughness_tex_green, height_green, uv_green, has_orm_pack);
	if (fairway_w > 0.005) orm_f = sample_orm(orm_fairway, ao_fairway, roughness_tex_fairway, height_fairway, uv_fairway, has_orm_pack);
	if (bunker_w > 0.005)  orm_b = sample_orm(orm_bunker, ao_bunker, roughness_tex_bunker, height_bunker, uv_bunker, has_orm_pack);
	if (mulch_w > 0.005)   orm_m = sample_orm(orm_mulch, ao_mulch, roughness_tex_mulch, height_mulch, uv_mulch, has_orm_pack);

	// True height-interlocked PBR splat weights (sand creeps between grass roots, turf tufts interlock!)
	float hb_depth = clamp(height_blend_contrast, 0.0, 1.0) * 0.42;
	bool hb_sand_mulch = (bunker_w > 0.01 && bunker_w < 0.99) || (mulch_w > 0.01 && mulch_w < 0.99);
	bool hb_turf_edge = hyperreal_turf_v2 > 0.5 && (
		(fairway_w > 0.01 && fairway_w < 0.99 && rough_w > 0.01) ||
		(green_w > 0.01 && green_w < 0.99 && (rough_w > 0.01 || fairway_w > 0.01))
	);
	if (hb_depth > 0.01 && (hb_sand_mulch || hb_turf_edge)) {
		float hb_eff = hb_sand_mulch ? hb_depth : (hb_depth * 0.55);
		float hr = rough_w > 0.005 ? (rough_w + (orm_r.b - 0.5) * hb_eff) : 0.0;
		float hf = fairway_w > 0.005 ? (fairway_w + (orm_f.b - 0.5) * hb_eff) : 0.0;
		float hg = green_w > 0.005 ? (green_w + (orm_g.b - 0.5) * hb_eff * 0.35) : 0.0;
		float hb = bunker_w > 0.005 ? (bunker_w + (orm_b.b - 0.5) * hb_eff) : 0.0;
		float hm = mulch_w > 0.005 ? (mulch_w + (orm_m.b - 0.5) * hb_eff) : 0.0;
		float h_max = max(max(max(hr, hf), max(hg, hb)), hm) - (hb_sand_mulch ? 0.14 : 0.22);
		rough_w   = max(hr - h_max, 0.0) * smoothstep(0.0, 0.02, rough_w);
		fairway_w = max(hf - h_max, 0.0) * smoothstep(0.0, 0.02, fairway_w);
		green_w   = max(hg - h_max, 0.0) * smoothstep(0.0, 0.02, green_w);
		bunker_w  = max(hb - h_max, 0.0) * smoothstep(0.0, 0.02, bunker_w);
		mulch_w   = max(hm - h_max, 0.0) * smoothstep(0.0, 0.02, mulch_w);
	}

	float total_w = rough_w + green_w + fairway_w + bunker_w + mulch_w;
	if (total_w > 0.0001) {
		rough_w   /= total_w;
		green_w   /= total_w;
		fairway_w /= total_w;
		bunker_w  /= total_w;
		mulch_w   /= total_w;
	}

	// Macro organic tint from packed LUT + de-lighted aerial orthophoto (v2 ±16% natural agronomy shift)
	float terrain_ao_val = texture(terrain_ao_map, UV2).r;
	vec4 m_lut_a = lut_macro(v_world_pos.xz, 0.0042);
	vec4 m_lut_b = lut_macro(v_world_pos.xz + vec2(43.2, 19.7), 0.0115);
	float macro_mottle = m_lut_a.r * 0.54 + m_lut_b.g * 0.46;
	vec3 macro_tint_v1 = mix(vec3(0.90, 0.94, 0.90), vec3(1.06, 1.05, 0.96), macro_mottle);
	vec3 macro_tint_v2 = mix(vec3(0.86, 0.93, 0.89), vec3(1.12, 1.08, 0.90), macro_mottle);
	float crest_dry = smoothstep(0.72, 0.98, terrain_ao_val) * (0.55 + 0.45 * m_lut_b.r);
	macro_tint_v2 *= mix(vec3(1.0), vec3(1.06, 1.03, 0.92), crest_dry * 0.45);
	vec3 macro_turf_tint = mix(macro_tint_v1, macro_tint_v2, hyperreal_turf_v2);
	if (has_aerial_macro_tint) {
		vec3 aer_tint = clamp(texture(aerial_macro_tint, UV2).rgb * 2.0, vec3(0.80), vec3(1.20));
		macro_turf_tint *= mix(vec3(1.0), aer_tint, clamp(macro_tint_strength / 0.45, 0.0, 1.0) * 0.55);
	}
	float swale_moisture = smoothstep(0.06, 0.65, 1.0 - terrain_ao_val);
	macro_turf_tint *= mix(
		vec3(1.0),
		mix(vec3(0.86, 0.91, 0.87), vec3(0.80, 0.90, 0.88), hyperreal_turf_v2),
		swale_moisture * mix(0.48, 0.60, hyperreal_turf_v2)
	);

	vec3 ultra_zones = vec3(0.0);
	if (has_ultra_rough_map) {
		ultra_zones = texture(ultra_rough_map, UV2).rgb;
	} else if (has_deep_rough_map) {
		float dr = texture(deep_rough_map, UV2).r;
		ultra_zones = vec3(smoothstep(0.02, 0.45, dr), smoothstep(0.35, 0.85, dr), 0.0);
	}
	if (has_sdf_agronomy) {
		float dist_mown = max(sdf_fairway_m, max(sdf_green_m, sdf_tee_m));
		ultra_zones.r = max(ultra_zones.r, 1.0 - smoothstep(-5.5, -1.85, dist_mown));
		ultra_zones.g = max(ultra_zones.g, sdf_fescue_tier);
	}
	float canopy_floor_ao = clamp(ultra_zones.b, 0.0, 1.0);

	// Shared mower-lay lean field (sampled once per pixel for fairway/green/tee/collar)
	vec2 mow_dir = length(hole_mow_direction) > 0.01 ? normalize(hole_mow_direction) : normalize(vec2(0.707, 0.707));
	vec2 mow_perp = vec2(-mow_dir.y, mow_dir.x);
	vec2 lean_vec = (green_w + fairway_w > 0.02 || sdf_collar_band > 0.02)
		? sample_mower_lean(
			v_world_pos.xz, mow_dir, mow_perp,
			green_w, fairway_w, sdf_green_m, sdf_tee_m,
			sdf_g_grad, has_sdf_agronomy,
			sdf_fairway_m, sdf_f_grad, sdf_t_grad, hyperreal_turf_v2
		)
		: vec2(0.0);
	float lean_mag = clamp(length(lean_vec), 0.0, 1.0);
	vec2 lean_dir = lean_mag > 0.01 ? (lean_vec / lean_mag) : mow_dir;
	// Distance- & Nyquist-filtered mower stripe strength eliminates grazing-angle moiré & minimap strobing
	float stripe_pass_m = green_w > 0.5 ? 0.95 : ((has_sdf_agronomy && sdf_tee_m > -0.15) ? 1.00 : 1.60);
	float stripe_nyquist = 1.0 - smoothstep(
		stripe_pass_m * mix(0.16, 0.22, hyperreal_turf_v2),
		stripe_pass_m * mix(0.40, 0.62, hyperreal_turf_v2),
		world_px
	);
	float stripe_dist_fade = (1.0 - smoothstep(
		mix(65.0, 135.0, hyperreal_turf_v2),
		mix(155.0, 275.0, hyperreal_turf_v2),
		cam_dist
	)) * stripe_nyquist;
	lean_mag *= stripe_nyquist;
	float lean_dot_view = dot(view_xz, lean_dir) * lean_mag;
	float lean_dot_sun = dot(sun_xz, lean_dir) * lean_mag;
	float aniso_fiber = clamp(0.5 + 0.5 * (lean_dot_view * 0.78 + lean_dot_sun * 0.22), 0.0, 1.0);
	float lean_tilt_sin = sin(radians(turf_lean_tilt_deg)) * stripe_dist_fade;

	vec3 blended_albedo = vec3(0.0);
	vec3 blended_normal = vec3(0.0);
	float blended_roughness = 0.0;
	float blended_ao = 0.0;
	float blended_specular = 0.0;
	float turf_backlight_w = 0.0;
	float bunker_sparkle = 0.0;

	vec4 d_lut = lut_detail(v_world_pos.xz, 0.19);
	vec4 h_lut = lut_hex(v_world_pos.xz, 0.045);

	// -----------------------------------------------------------------------
	// 3A. ROUGH HIERARCHY (Hex-tiled, ORM-wired, >=0.86 roughness floor!)
	// -----------------------------------------------------------------------
	if (rough_w > 0.005) {
		float rs_r = uv_scale_rough / BASE_UV_SCALE;
		vec3 r_base = sample_turf_albedo(tex_rough, uv_rough, base_uv_dx * rs_r, base_uv_dy * rs_r, v_world_pos.xz, cam_dist);
		if (!has_orm_pack && near_detail_fade > 0.05) {
			vec3 r_broad = texture(tex_rough, uv_rough * 0.43 + vec2(0.37, 0.71)).rgb;
			r_base = mix(r_base, r_broad, 0.22 * near_detail_fade);
		}
		float luma_r = dot(r_base, vec3(0.2126, 0.7152, 0.0722));
		float luma_r_avg = max(dot(textureLod(tex_rough, uv_rough, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
		float r_detail = mix(1.0, clamp(luma_r / luma_r_avg, 0.52, 1.52), 0.78);

		float reg_clump = lut_macro(v_world_pos.xz, 0.032).g;
		vec3 reg_palette = mix(reg_rough_dark_col, reg_rough_light_col, reg_clump);
		vec3 rough_orm_tint = hyperreal_turf_v2 > 0.5 ? vec3(0.56, 0.72, 0.48) : vec3(0.74, 0.80, 0.72);
		vec3 col_rough = has_orm_pack
			? mix(r_base * rough_orm_tint, reg_palette * r_detail, 0.16) * macro_turf_tint
			: mix(r_base * vec3(0.56, 0.70, 0.46), reg_palette * r_detail, 0.74) * macro_turf_tint;
		col_rough *= mix(0.88, 1.07, d_lut.r);

		// First-cut & green collar ribbon (uses dedicated 4K collar PBR set when Ultra Pack is mounted!)
		float collar_band = has_sdf_agronomy ? sdf_first_cut : (smoothstep(0.28, 0.54, splat_fairway_raw) * (1.0 - fairway_w));
		float green_collar = has_sdf_agronomy ? sdf_collar_band : (smoothstep(0.14, 0.36, splat_green_raw) * (1.0 - green_w));
		float any_collar = max(collar_band, green_collar);
		if (hyperreal_turf_v2 > 0.5) {
			// Mid-scale dry thatch & lush clover mottling (keep borders beside fairways/tees lush & healthy!)
			float far_from_mown = has_sdf_agronomy
				? (1.0 - smoothstep(-5.5, -2.2, max(sdf_fairway_m, max(sdf_green_m, sdf_tee_m))))
				: 1.0;
			float mid_mottle = lut_macro(v_world_pos.xz + vec2(11.3, 67.1), 0.024).r;
			float hill_dry = smoothstep(0.14, 0.42, slope_grade) * 0.45 + 0.55;
			float thatch_w = smoothstep(0.56, 0.86, mid_mottle * 0.62 + m_lut_b.g * 0.38) * hill_dry * (1.0 - any_collar * 0.85) * far_from_mown;
			float clover_w = smoothstep(0.62, 0.88, (1.0 - mid_mottle) * 0.60 + m_lut_a.g * 0.40) * (1.0 - any_collar * 0.85);
			col_rough *= mix(vec3(1.0), vec3(1.07, 1.03, 0.90), thatch_w * 0.24);
			col_rough *= mix(vec3(1.0), vec3(0.88, 1.04, 0.92), clover_w * 0.30);
		}
		vec3 nr_r_raw = sample_turf_normal(normal_rough, uv_rough, v_world_pos.xz, cam_dist);
		vec3 nr_rough = mix(vec3(0.0, 0.0, 1.0), nr_r_raw * 2.0 - 1.0, mix(0.36, 0.34, hyperreal_turf_v2));
		float ao_r = clamp(orm_r.r * (0.76 + r_detail * 0.20), 0.48, 1.0);
		float rough_r = clamp(max(orm_r.g * roughness_rough, 0.86), 0.86, 0.98);
		float rough_spec = 0.04;

		if (any_collar > 0.005) {
			vec3 col_collar;
			vec3 nr_collar = nr_rough;
			float ao_c = 0.90;
			float r_c = 0.84;
			if (has_collar_pack) {
				float rs_c = uv_scale_collar / BASE_UV_SCALE;
				vec2 uv_col = UV * rs_c;
				vec3 c_raw = sample_turf_albedo(tex_collar, uv_col, base_uv_dx * rs_c, base_uv_dy * rs_c, v_world_pos.xz, cam_dist);
				if (hyperreal_turf_v2 > 0.5) {
					// Rich healthy emerald first-cut & green collar (zero pale yellow/dead thatch ring!)
					float c_luma = dot(c_raw, vec3(0.2126, 0.7152, 0.0722));
					float c_avg = max(dot(textureLod(tex_collar, uv_col, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
					float c_det = clamp(c_luma / c_avg, 0.80, 1.20);
					vec3 col_firstcut = mix(r_base * vec3(0.52, 0.71, 0.46), collar_turf_col * vec3(1.05, 1.12, 1.00) * c_det, 0.28) * macro_turf_tint;
					vec3 col_gcollar = mix(r_base * vec3(0.58, 0.78, 0.50), collar_turf_col * vec3(1.15, 1.20, 1.05) * c_det, 0.22) * macro_turf_tint;
					col_collar = mix(col_firstcut, col_gcollar, clamp(green_collar / max(any_collar, 0.001), 0.0, 1.0));
				} else {
					// First-cut & collar read slightly richer/deeper than mowed fairway, never neon lime!
					col_collar = c_raw * vec3(0.84, 0.88, 0.80) * macro_turf_tint;
				}
				nr_collar = sample_turf_normal(normal_collar, uv_col, v_world_pos.xz, cam_dist) * 2.0 - 1.0;
				vec3 c_orm = texture(orm_collar, uv_col).rgb;
				ao_c = c_orm.r;
				r_c = max(c_orm.g, 0.84);
			} else {
				col_collar = mix(r_base * vec3(0.68, 0.82, 0.52), collar_turf_col * mix(1.0, r_detail, 0.58), 0.84) * macro_turf_tint;
				nr_collar = normalize(mix(nr_rough, vec3(0.0, 0.0, 1.0), 0.28));
			}
			float collar_blend = smoothstep(0.02, 0.96, any_collar + (orm_r.b - 0.5) * 0.28 * any_collar * (1.0 - any_collar));
			col_rough = mix(col_rough, col_collar, collar_blend * (hyperreal_turf_v2 > 0.5 ? mix(0.76, 0.88, green_collar) : 0.88));
			nr_rough = normalize(mix(nr_rough, nr_collar, collar_blend * 0.72));
			ao_r = mix(ao_r, ao_c, collar_blend * 0.65);
			rough_r = mix(rough_r, max(r_c, 0.84), collar_blend * 0.72);
			rough_spec = mix(rough_spec, 0.05, collar_blend);
		}
		float desert_rough_w = 0.0;
		if (desert_biome_weight > 0.005) {
			float desert_edge_n = (m_lut_b.r - 0.5) * 0.72 + (d_lut.r - 0.5) * 0.42;
			float desert_open = has_sdf_agronomy
				? smoothstep(0.95, 2.35, -max(sdf_fairway_m, max(sdf_green_m, sdf_tee_m)) + desert_edge_n) * smoothstep(-0.35, -1.15, sdf_green_m)
				: smoothstep(0.22, 0.58, rough_w + (d_lut.r - 0.5) * 0.16);
			desert_rough_w = clamp(desert_biome_weight * desert_open, 0.0, 1.0);
		}

		collar_band = any_collar;
		col_rough *= 1.0 + (d_lut.g - 0.5) * close_blade_fade * mix(0.12, 0.06, any_collar);

		// Smooth, healthy natural rough & subtle highland fescue variation (suppressed on open desert sand)
		if (enable_ultra_fescue_wildflowers && desert_rough_w < 0.85 && (ultra_zones.r > 0.01 || ultra_zones.g > 0.01)) {
			float border_noise = (lut_macro(v_world_pos.xz, 0.022).g - 0.5) * 0.75 + (d_lut.r - 0.5) * 0.25;
			float slope_boost = smoothstep(0.22, 0.42, slope_grade) * 0.08 * smoothstep(0.08, 0.38, ultra_zones.r);
			float med_w = smoothstep(0.16, 0.86, ultra_zones.r + border_noise * 0.20 * ultra_zones.r * (1.0 - ultra_zones.r) + slope_boost);
			med_w *= smoothstep(0.08, 0.42, rough_w) * (1.0 - collar_band * 0.90) * (1.0 - desert_rough_w);

			float sun_openness = 1.0 - canopy_floor_ao * 0.56;
			float deep_raw = (ultra_zones.g + slope_boost * 0.75) * sun_openness;
			float deep_w = smoothstep(0.24, 0.88, deep_raw + border_noise * 0.20 * clamp(deep_raw, 0.0, 1.0) * (1.0 - clamp(deep_raw, 0.0, 1.0)));
			deep_w *= smoothstep(0.14, 0.52, rough_w) * (1.0 - collar_band * 0.92) * (1.0 - desert_rough_w);

			if (med_w > 0.005) {
				float med_patch = smoothstep(0.18, 0.82, m_lut_a.r * 0.65 + m_lut_b.g * 0.35);
				vec3 med_palette = mix(med_rough_olive_col, med_rough_warm_col, med_patch * 0.55 + d_lut.r * 0.15);
				// Preserve crisp 4K photo-scanned grass base instead of replacing it with flat blotches!
				vec3 col_med = mix(col_rough, med_palette * r_detail * macro_turf_tint, 0.42);
				vec3 nr_med = normalize(vec3(nr_rough.x + (d_lut.b - 0.5) * 0.32, nr_rough.y + (d_lut.a - 0.5) * 0.32, max(nr_rough.z, 0.80)));
				col_rough = mix(col_rough, col_med, med_w * 0.78);
				nr_rough = normalize(mix(nr_rough, nr_med, med_w * 0.55));
				ao_r = mix(ao_r, clamp(ao_r * 0.94 + 0.04, 0.56, 1.0), med_w);
				rough_r = mix(rough_r, max(rough_r, 0.90), med_w);
			}

			if (deep_w > 0.005) {
				float straw_patch = smoothstep(0.25, 0.85, ultra_fescue_straw_patch(v_world_pos.xz));
				vec3 fescue_tint = mix(fescue_olive_col, fescue_straw_col, straw_patch * 0.38);
				vec3 col_deep = mix(col_rough, fescue_tint * r_detail * macro_turf_tint, 0.40);
				vec3 nr_deep = nr_rough;
				float ao_d = ao_r;
				float r_d = 0.91;
				if (has_fescue_pack) {
					float rs_fe = uv_scale_fescue / BASE_UV_SCALE;
					vec2 uv_fes = UV * rs_fe;
					vec3 fes_tex = sample_turf_albedo(tex_fescue, uv_fes, base_uv_dx * rs_fe, base_uv_dy * rs_fe, v_world_pos.xz, cam_dist);
					// Harmonize dry grass_ground scan gently into healthy olive-sage fescue (never dead brown dirt!)
					float fes_luma = dot(fes_tex, vec3(0.2126, 0.7152, 0.0722));
					vec3 fes_greened = mix(fes_tex * vec3(0.76, 0.92, 0.68), fescue_tint * clamp(fes_luma * 2.2, 0.65, 1.35), 0.58);
					col_deep = mix(col_rough, fes_greened * macro_turf_tint, 0.45);
					nr_deep = sample_turf_normal(normal_fescue, uv_fes, v_world_pos.xz, cam_dist) * 2.0 - 1.0;
					vec3 f_orm = texture(orm_fescue, uv_fes).rgb;
					ao_d = clamp(mix(ao_r, f_orm.r, 0.40), 0.56, 1.0);
					r_d = max(f_orm.g, 0.88);
				} else {
					float canopy_h = clamp(d_lut.r * 0.56 + d_lut.g * 0.44, 0.0, 1.0);
					float sunlit_tips = smoothstep(0.55, 0.88, canopy_h);
					col_deep = mix(col_deep, fescue_tip_col * r_detail * macro_turf_tint, sunlit_tips * (0.14 + 0.14 * straw_patch));
					nr_deep = normalize(vec3(nr_rough.x + (d_lut.b - 0.5) * 0.42, nr_rough.y + (d_lut.a - 0.5) * 0.42, max(nr_rough.z, 0.78)));
					ao_d = clamp(mix(0.70, 1.0, canopy_h), 0.60, 1.0);
				}
				col_rough = mix(col_rough, col_deep, deep_w * 0.68);
				nr_rough = normalize(mix(nr_rough, nr_deep, deep_w * 0.45));
				ao_r = mix(ao_r, ao_d, deep_w * 0.55);
				rough_r = mix(rough_r, max(r_d, 0.88), deep_w);
			}

			// Restrained wildflower flecks from packed LUT
			float flower_zone = clamp(med_w * 0.75 + deep_w * 0.70, 0.0, 1.0) * (1.0 - canopy_floor_ao * 0.85) * (1.0 - desert_rough_w);
			float flower_dist_fade = 1.0 - smoothstep(42.0, 110.0, cam_dist);
			if (flower_zone > 0.34 && flower_dist_fade > 0.02) {
				float colony = smoothstep(0.68, 0.88, lut_macro(v_world_pos.xz + vec2(17.2, 5.9), 0.028).g);
				float blossom_mask = smoothstep(0.86, 0.96, h_lut.a) * colony * flower_zone * flower_dist_fade;
				if (blossom_mask > 0.01) {
					vec3 flower_col = m_lut_b.r > 0.72 ? wildflower_white_col : wildflower_yellow_col;
					col_rough = mix(col_rough, flower_col, clamp(blossom_mask * 0.24, 0.0, 0.16));
				}
			}
		}

		// Organic noise-feathered pine-straw & bark duff beneath tree canopies (zero dark cookies on desert sand!)
		if (canopy_floor_ao > 0.05 && desert_rough_w < 0.90) {
			float duff_noise = (m_lut_a.r - 0.5) * 0.44 + (d_lut.r - 0.5) * 0.30;
			float duff_blend = smoothstep(0.32, 0.90, canopy_floor_ao + duff_noise * (1.0 - canopy_floor_ao * 0.35)) * 0.52 * (1.0 - desert_rough_w);
			if (duff_blend > 0.01) {
				vec3 pine_duff_col;
				vec3 pd_n;
				if (has_orm_pack) {
					float rs_m = uv_scale_mulch / BASE_UV_SCALE;
					pine_duff_col = sample_hex_hist(tex_mulch, uv_mulch, base_uv_dx * rs_m, base_uv_dy * rs_m);
					pd_n = texture(normal_mulch, uv_mulch).rgb * 2.0 - 1.0;
					ao_r *= mix(1.0, orm_m.r * 0.78, duff_blend);
				} else {
					pine_duff_col = mix(pine_duff_dark_col, pine_duff_warm_col, d_lut.r) * (0.90 + 0.20 * d_lut.g);
					pd_n = normalize(vec3((d_lut.b - 0.5) * 0.65, (d_lut.a - 0.5) * 0.65, 0.92));
					ao_r *= mix(1.0, 0.68, duff_blend);
				}
				// Blend gently toward shaded woodland earth so isolated trunk bases look rooted, not stamped
				pine_duff_col = mix(pine_duff_col, col_rough * 0.66, 0.32);
				col_rough = mix(col_rough, pine_duff_col, duff_blend);
				nr_rough = normalize(mix(nr_rough, pd_n, duff_blend));
				rough_r = mix(rough_r, 0.95, duff_blend);
			}
		}

		// Stratified weathered rock outcrop on steep cliffs/ravines (> 0.42); never on carved bunker walls!
		float bunker_guard = has_sdf_agronomy
			? (1.0 - smoothstep(-3.2, -0.4, sdf_bunk_m))
			: (1.0 - smoothstep(0.01, 0.20, raw_bunker));
		float rock_slope = smoothstep(0.42, 0.64, slope_grade + (m_lut_a.r - 0.5) * 0.14) * (1.0 - collar_band) * bunker_guard;
		if (rock_slope > 0.02) {
			vec2 uv_rock = v_world_pos.xz * 0.16;
			vec3 rock_raw = has_rock_tex
				? sample_hex_hist(tex_rock, uv_rock, rock_dx, rock_dy)
				: mix(vec3(0.22, 0.20, 0.18), vec3(0.40, 0.35, 0.29), h_lut.b);
			float rock_lum = dot(rock_raw, vec3(0.2126, 0.7152, 0.0722));
			vec3 rock_col = mix(rock_raw, vec3(rock_lum), 0.52) * vec3(0.88, 0.90, 0.92);
			vec3 rock_n = has_rock_tex
				? (sample_stoch_pair(normal_rock, uv_rock, v_world_pos.xz) * 2.0 - 1.0)
				: vec3(0.0, 0.0, 1.0);
			col_rough = mix(col_rough, rock_col * macro_turf_tint, rock_slope * 0.85);
			nr_rough = normalize(mix(nr_rough, rock_n, rock_slope * 0.82));
			rough_r = mix(rough_r, 0.92, rock_slope);
		}

		// Sonoran desert sandy earth, fine gravel & dry wash mottling outside manicured corridors
		if (desert_rough_w > 0.005) {
			float wash_macro = smoothstep(0.22, 0.80, m_lut_a.r * 0.56 + m_lut_b.g * 0.44);
			float scrub_mottle = smoothstep(0.42, 0.86, lut_macro(v_world_pos.xz + vec2(19.4, 41.2), 0.036).r);
			vec3 desert_light_sand = native_sand_waste_col * vec3(1.16, 1.12, 1.05);
			vec3 desert_warm_earth = native_sand_waste_col * vec3(0.94, 0.90, 0.82);
			vec3 desert_arid_scrub = native_sand_waste_col * vec3(0.76, 0.76, 0.60);

			vec3 desert_albedo = mix(desert_warm_earth, desert_light_sand, wash_macro);
			desert_albedo = mix(desert_albedo, desert_arid_scrub, scrub_mottle * 0.28);

			// 100% isotropic sand grain & mineral pebble variation from packed hex/detail LUTs (zero bunker rake stripes!)
			float grain_sand = mix(0.89, 1.11, h_lut.b * 0.52 + d_lut.r * 0.48);
			float grit_w = smoothstep(0.28, 0.78, h_lut.g * 0.55 + d_lut.g * 0.45);
			float fine_pebble = smoothstep(0.76, 0.94, h_lut.b) * (1.0 - smoothstep(14.0, 52.0, cam_dist));
			desert_albedo *= grain_sand * mix(0.95, 1.05, grit_w) * mix(1.0, 0.86, fine_pebble * 0.45);
			// Slope exposure highlights sandstone/gravel embankments slightly
			desert_albedo *= mix(1.0, 1.12, smoothstep(0.12, 0.38, slope_grade) * 0.50);

			vec2 ds_micro = vec2((d_lut.b - 0.5) * 0.24 + (h_lut.b - 0.5) * 0.14, (d_lut.a - 0.5) * 0.24 + (h_lut.a - 0.5) * 0.14);
			vec3 nr_desert = normalize(vec3(ds_micro.x * (0.45 + 0.55 * close_blade_fade), ds_micro.y * (0.45 + 0.55 * close_blade_fade), 1.0));
			float ao_desert = clamp(mix(0.86, 0.99, d_lut.r) * mix(0.94, 1.02, wash_macro), 0.74, 1.0);

			col_rough = mix(col_rough, desert_albedo, desert_rough_w);
			nr_rough = normalize(mix(nr_rough, nr_desert, desert_rough_w));
			ao_r = mix(ao_r, ao_desert, desert_rough_w);
			rough_r = mix(rough_r, 0.95, desert_rough_w);
			rough_spec = mix(rough_spec, 0.03, desert_rough_w);
		}

		// Water shoreline transition belt (damp silt, pebbles & riprap stone)
		if (has_ultra_shoreline_map) {
			vec4 shore_sample = texture(ultra_shoreline_map, UV2);
			float shore_raw = max(shore_sample.r, shore_sample.g);
			if (shore_raw > 0.01) {
				float shore_noise = (m_lut_b.r - 0.5) * 0.28 + (d_lut.r - 0.5) * 0.16;
				float shore_mask = clamp(shore_raw + shore_noise * smoothstep(0.05, 0.45, shore_raw), 0.0, 1.0);
				float playable_suppress = 1.0 - smoothstep(0.08, 0.30, max(raw_green, max(raw_fairway, raw_bunker)));
				shore_mask *= smoothstep(0.15, 0.55, rough_w) * (1.0 - collar_band * 0.85) * playable_suppress * (1.0 - rock_slope * 0.65);

				if (shore_mask > 0.01) {
					float damp_earth_w = smoothstep(0.55, 0.92, shore_mask);
					float sedge_w = smoothstep(0.08, 0.48, shore_mask) * (1.0 - damp_earth_w * 0.65) * (1.0 - desert_biome_weight * 0.85);
					vec3 damp_col = shore_damp_earth_col * (0.84 + 0.32 * d_lut.g);
					vec3 sh_n = normalize(vec3((d_lut.b - 0.5) * 0.55, (d_lut.a - 0.5) * 0.55, 0.92));
					float shore_rough = mix(0.92, 0.58, damp_earth_w);
					if (has_shoreline_pack) {
						float rs_sh = uv_scale_shoreline / BASE_UV_SCALE;
						vec2 uv_sh = UV * rs_sh;
						damp_col = sample_hex_hist(tex_shoreline, uv_sh, base_uv_dx * rs_sh, base_uv_dy * rs_sh);
						sh_n = texture(normal_shoreline, uv_sh).rgb * 2.0 - 1.0;
						vec3 sh_orm = texture(orm_shoreline, uv_sh).rgb;
						ao_r = mix(ao_r, sh_orm.r, damp_earth_w * 0.72);
						shore_rough = mix(0.90, max(sh_orm.g, 0.58), damp_earth_w);
					}
					vec3 sedge_bank_col = mix(shore_sedge_col, shore_golden_bank_col, smoothstep(0.30, 0.78, m_lut_b.g));
					vec3 shore_col = mix(col_rough, sedge_bank_col * macro_turf_tint, sedge_w * 0.84);
					shore_col = mix(shore_col, damp_col, damp_earth_w * 0.88);
					col_rough = mix(col_rough, shore_col, smoothstep(0.04, 0.35, shore_mask));
					rough_r = mix(rough_r, shore_rough, shore_mask * 0.76);
					rough_spec = mix(rough_spec, 0.14, damp_earth_w * shore_mask);
					nr_rough = normalize(mix(nr_rough, sh_n, shore_mask * 0.68));
				}
			}
		}

		// Wind-blown silica sand-dust feathering into grass root valleys around outer bunker lip
		if (hyperreal_turf_v2 > 0.5 && has_sdf_agronomy && sdf_bunk_m > -0.42 && sdf_bunk_m < 0.05) {
			float rim_prox = smoothstep(-0.42, -0.02, sdf_bunk_m);
			float root_valley = clamp((1.0 - orm_r.b) * 0.65 + d_lut.r * 0.35, 0.0, 1.0);
			float sand_dust_w = rim_prox * mix(0.10, 0.26, smoothstep(0.25, 0.82, root_valley));
			vec3 lip_sand_col = biome_sand_tint * vec3(0.72, 0.67, 0.58);
			col_rough = mix(col_rough, lip_sand_col, sand_dust_w);
			rough_r = mix(rough_r, 0.92, sand_dust_w * 0.60);
		}

		blended_albedo += col_rough * rough_w;
		blended_normal += nr_rough * rough_w;
		blended_roughness += rough_r * rough_w;
		blended_ao += ao_r * rough_w;
		blended_specular += rough_spec * rough_w;
		turf_backlight_w += rough_w * 0.85 * (1.0 - desert_rough_w);
	}

	// -----------------------------------------------------------------------
	// 3B. FAIRWAY & TEE (Zero painted albedo stripes! Pure mower-lay BRDF!)
	// -----------------------------------------------------------------------
	if (fairway_w > 0.005) {
		float rs_f = uv_scale_fairway / BASE_UV_SCALE;
		vec3 f_fine = sample_turf_albedo(tex_fairway, uv_fairway, base_uv_dx * rs_f, base_uv_dy * rs_f, v_world_pos.xz, cam_dist);
		if (!has_orm_pack && near_detail_fade > 0.05) {
			vec3 f_broad = texture(tex_fairway, uv_fairway * 0.41 + vec2(0.53, 0.29)).rgb;
			f_fine = mix(f_fine, f_broad, 0.18 * near_detail_fade);
		}
		float luma_f = dot(f_fine, vec3(0.2126, 0.7152, 0.0722));
		float luma_f_avg = max(dot(textureLod(tex_fairway, uv_fairway, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
		float f_detail = clamp(luma_f / luma_f_avg, 0.72, 1.28);

		vec3 fw_orm_tint = hyperreal_turf_v2 > 0.5 ? vec3(0.74, 0.82, 0.70) : vec3(1.14);
		vec3 col_fairway = has_orm_pack
			? mix(f_fine * fw_orm_tint, fairway_turf_col * f_detail, 0.12) * macro_turf_tint
			: mix(f_fine * vec3(0.76, 0.88, 0.58), fairway_turf_col * f_detail, 0.74) * macro_turf_tint;
		col_fairway *= 1.0 + (d_lut.g - 0.5) * close_blade_fade * 0.06;

		// Soft broadcast mower-lay retro-reflection (swaps light/dark cleanly when orbiting 180 deg!)
		float roller_seam = smoothstep(0.60, 0.06, lean_mag) * 0.012 * stripe_dist_fade;
		float fw_velvet_v1 = mix(0.935, 1.065, aniso_fiber);
		float fw_velvet_v2 = mix(0.87, 1.14, aniso_fiber);
		float fw_velvet = mix(fw_velvet_v1, fw_velvet_v2, hyperreal_turf_v2) * (1.0 - roller_seam);
		col_fairway *= mix(1.0, fw_velvet, (0.58 + 0.34 * graze_angle) * stripe_dist_fade);

		// First-cut & green apron frames
		float first_cut_w = smoothstep(0.01, 0.16, fairway_w) * (1.0 - smoothstep(0.22, 0.52, fairway_w));
		float green_apron = smoothstep(0.16, 0.40, splat_green_raw) * (1.0 - green_w);
		col_fairway = mix(col_fairway, collar_turf_col * f_detail * macro_turf_tint, max(first_cut_w * 0.45, green_apron * 0.68));

		vec3 nr_f_raw = sample_turf_normal(normal_fairway, uv_fairway, v_world_pos.xz, cam_dist);
		vec3 nr_fairway = mix(vec3(0.0, 0.0, 1.0), nr_f_raw * 2.0 - 1.0, mix(0.30, 0.28, hyperreal_turf_v2));
		// Gentle blade-lean tangent tilt (never causes dark zebra self-shadow bands or sparkle)
		nr_fairway = normalize(nr_fairway + vec3(lean_vec.x, lean_vec.y, 0.0) * lean_tilt_sin * 0.025);

		float ao_f = clamp(mix(0.86, 1.0, orm_f.r), 0.72, 1.0);
		float rt_f = clamp(max(mix(roughness_fairway, orm_f.g, has_orm_pack ? 0.72 : 0.45), 0.78), 0.78, 0.94);
		rt_f = clamp(rt_f + (0.5 - aniso_fiber) * 0.04, 0.78, 0.96);
		// Anti-glare fairway specular (hard floor/clamp prevents Muni Golf shiny glare!)
		float fw_spec = mix(0.035, 0.125, aniso_fiber);

		// Subtle tee-box wear/divot pocket along practiced tee-strip corridor
		if (active_tee_pos.y > -1000.0) {
			vec2 tee_delta = v_world_pos.xz - active_tee_pos.xz;
			vec2 tee_local = vec2(dot(tee_delta, mow_dir), dot(tee_delta, mow_perp));
			float tee_zone = hyperreal_turf_v2 > 0.5
				? (1.0 - smoothstep(0.50, 0.95, abs(tee_local.x)))
				  * (1.0 - smoothstep(0.85, 1.35, abs(tee_local.y)))
				  * smoothstep(0.18, 0.40, length(tee_delta))
				: (1.0 - smoothstep(1.2, 2.8, abs(tee_local.x)))
				  * (1.0 - smoothstep(1.8, 3.6, abs(tee_local.y)))
				  * (1.0 - smoothstep(0.22, 0.48, length(tee_delta)));
			if (tee_zone > 0.01) {
				float divot_n = lut_detail(vec2(tee_local.x * 0.45, tee_local.y * 1.35), 0.42).r;
				float divot_mask = smoothstep(0.66, 0.84, divot_n) * tee_zone;
				vec3 divot_soil = mix(vec3(0.18, 0.13, 0.08), vec3(0.32, 0.25, 0.16), d_lut.g);
				col_fairway = mix(col_fairway, divot_soil, divot_mask * 0.62);
				rt_f = mix(rt_f, 0.96, divot_mask);
				ao_f = mix(ao_f, 0.72, divot_mask);
				fw_spec = mix(fw_spec, 0.02, divot_mask);
			}
		}

		blended_albedo += col_fairway * fairway_w;
		blended_normal += nr_fairway * fairway_w;
		blended_roughness += rt_f * fairway_w;
		blended_ao += ao_f * fairway_w;
		blended_specular += fw_spec * fairway_w;
		turf_backlight_w += fairway_w * 0.42;
	}

	// -----------------------------------------------------------------------
	// 3C. GREEN (Tight 3mm bentgrass, >=0.72 anti-glare floor, mower-lay BRDF!)
	// -----------------------------------------------------------------------
	if (green_w > 0.005) {
		float rs_g = uv_scale_green / BASE_UV_SCALE;
		vec3 g_fine = sample_turf_albedo(tex_green, uv_green, base_uv_dx * rs_g, base_uv_dy * rs_g, v_world_pos.xz, cam_dist);
		float g_luma = dot(g_fine, vec3(0.2126, 0.7152, 0.0722));
		float g_avg = max(dot(textureLod(tex_green, uv_green, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.02);
		float g_detail = clamp(g_luma / g_avg, 0.78, 1.22);

		vec3 g_orm_tint = hyperreal_turf_v2 > 0.5 ? vec3(0.84, 0.90, 0.80) : vec3(1.0);
		vec3 col_green = has_orm_pack
			? mix(g_fine * g_orm_tint, green_turf_col * g_detail, 0.12) * macro_turf_tint
			: mix(g_fine * vec3(0.74, 0.87, 0.56), green_turf_col * g_detail, 0.78) * macro_turf_tint;
		col_green *= 1.0 + (d_lut.g - 0.5) * close_blade_fade * 0.04;

		float g_seam = smoothstep(0.60, 0.06, lean_mag) * 0.010 * stripe_dist_fade;
		float g_velvet_v1 = mix(0.945, 1.055, aniso_fiber);
		float g_velvet_v2 = mix(0.89, 1.12, aniso_fiber);
		float g_velvet = mix(g_velvet_v1, g_velvet_v2, hyperreal_turf_v2) * (1.0 - g_seam);
		col_green *= mix(1.0, g_velvet, (0.54 + 0.34 * graze_angle) * stripe_dist_fade);

		float fringe_w = (1.0 - smoothstep(0.68, 0.90, splat_green_raw)) * green_w;
		vec3 col_fringe = mix(col_green * 0.88, collar_turf_col * g_detail * macro_turf_tint, 0.62);
		col_green = mix(col_green, col_fringe, fringe_w * 0.68);

		vec3 nr_g_raw = sample_turf_normal(normal_green, uv_green, v_world_pos.xz, cam_dist);
		vec3 nr_green = mix(vec3(0.0, 0.0, 1.0), nr_g_raw * 2.0 - 1.0, mix(0.24, 0.24, hyperreal_turf_v2));
		nr_green = normalize(nr_green + vec3(lean_vec.x, lean_vec.y, 0.0) * lean_tilt_sin * 0.020);

		float ao_g = clamp(mix(0.88, 1.0, orm_g.r), 0.76, 1.0);
		// CRITICAL ANTI-SHINY GUARDRAIL: hard roughness floor >= 0.72 on bentgrass greens!
		float rt_g = clamp(max(mix(roughness_green, orm_g.g, has_orm_pack ? 0.70 : 0.45), 0.72), 0.72, 0.88);
		float g_spec = mix(0.040, 0.145, aniso_fiber);
		g_spec = mix(g_spec, 0.040, fringe_w * 0.68);

		blended_albedo += col_green * green_w;
		blended_normal += nr_green * green_w;
		blended_roughness += rt_g * green_w;
		blended_ao += ao_g * green_w;
		blended_specular += g_spec * green_w;
		turf_backlight_w += green_w * 0.25;
	}

	// -----------------------------------------------------------------------
	// 3D. BUNKER (4K silica sand, 8-step POM rake furrows, hex-tiled!)
	// -----------------------------------------------------------------------
	if (bunker_w > 0.005) {
		float rs_b = uv_scale_bunker / BASE_UV_SCALE;
		vec3 s_raw = sample_hex_hist(tex_bunker, uv_bunker, base_uv_dx * rs_b, base_uv_dy * rs_b);
		float s_luma = dot(s_raw, vec3(0.2126, 0.7152, 0.0722));
		float s_avg = max(dot(textureLod(tex_bunker, uv_bunker, 5.0).rgb, vec3(0.2126, 0.7152, 0.0722)), 0.05);
		float s_det = clamp(s_luma / s_avg, 0.82, 1.18);
		float dune_n = m_lut_a.r;
		// Calibrated linear champagne-ivory silica sand (prevents midday highlight clipping!)
		vec3 col_bunker = has_orm_pack
			? s_raw * mix(hyperreal_turf_v2 > 0.5 ? 0.44 : 0.50, hyperreal_turf_v2 > 0.5 ? 0.54 : 0.62, dune_n)
			: mix(bunker_sand_col * 0.58, bunker_sand_col * 0.72, dune_n) * s_det;

		vec3 nr_bunker = sample_turf_normal(normal_bunker, uv_bunker, v_world_pos.xz, cam_dist) * 2.0 - 1.0;
		float ao_b = clamp(mix(0.72, 1.0, orm_b.r), 0.58, 1.0);
		float rt_b = clamp(max(orm_b.g * roughness_bunker, 0.86), 0.86, 0.98);
		float spec_b = 0.045;

		if (hyperreal_turf_v2 > 0.5) {
			col_bunker *= biome_sand_tint;

			// Contour-following perimeter rake passes blending smoothly into curved interior sweeping passes
			float c_perim = max(sdf_bunk_m, 0.0);
			vec2 sweep_dir = vec2(0.76, -0.65);
			float c_sweep = dot(v_world_pos.xz, sweep_dir) + (m_lut_a.g - 0.5) * 3.8;
			float interior_blend = has_sdf_agronomy ? smoothstep(1.4, 3.0, sdf_bunk_m) : 1.0;

			vec2 b_grad_raw = has_sdf_agronomy ? sample_bunker_sdf_grad(v_world_pos.xz, UV2, clip_w) : sweep_dir;
			vec2 b_grad = length(b_grad_raw) > 0.00005 ? normalize(b_grad_raw) : sweep_dir;

			// Single-source-of-truth raking: baked 2K bunker_raked_silica handles close tine detail (0..28m),
			// while soft broad contour pass ridges (~34cm) fade in smoothly past 10m out to 110m (ZERO cross-hatch moiré!).
			float fw_rake = max(mix(fw_bunk_sdf, fw_sweep_coord, interior_blend), world_px);
			float broad_nyq = 1.0 - smoothstep(0.065, 0.175, fw_rake);
			float broad_in = smoothstep(8.0, 20.0, cam_dist);
			float broad_fade = (1.0 - smoothstep(48.0, 110.0, cam_dist)) * broad_nyq * broad_in;

			// Phase 3 subtle wear & wind-drift smoothing pockets (softens rake amplitude 35-65%)
			float drift_n = smoothstep(0.28, 0.78, m_lut_b.r * 0.58 + h_lut.r * 0.42);
			float margin_bias = has_sdf_agronomy
				? (1.0 - smoothstep(0.35, 2.2, sdf_bunk_m)) * (1.0 - smoothstep(0.16, 0.36, slope_grade))
				: 0.25;
			float rake_amp = 1.0 - clamp(drift_n * 0.35 + margin_bias * drift_n * 0.30, 0.0, 0.65);

			float p_broad_perim = c_perim * 18.48 + (m_lut_a.g - 0.5) * 0.9;
			float p_broad_sweep = c_sweep * 18.48;
			float broad_wave = mix(sin(p_broad_perim), sin(p_broad_sweep), interior_blend);
			vec2 broad_n_xy = mix(b_grad * cos(p_broad_perim), sweep_dir * cos(p_broad_sweep), interior_blend);

			col_bunker *= 1.0 + (broad_wave * 0.024 * broad_fade) * rake_amp;
			vec2 rake_n = (broad_n_xy * 0.085 * broad_fade) * rake_amp;
			float wall_n_damp = mix(1.0, 0.62, smoothstep(0.26, 0.54, slope_grade));
			nr_bunker = normalize(vec3((nr_bunker.xy * 0.72 + rake_n) * wall_n_damp, max(nr_bunker.z, 0.72)));
			ao_b = clamp(ao_b * (1.0 + (broad_wave * 0.025 * broad_fade) * rake_amp), 0.58, 1.0);

			// Multi-zone moisture & slope shading: compacted damp shaded basin walls vs sunlit flashed faces
			float wall_band = has_sdf_agronomy ? (1.0 - smoothstep(0.0, 0.90, max(sdf_bunk_m, 0.0))) : 0.0;
			float wall_slope = smoothstep(0.22, 0.48, slope_grade);
			float sun_facing = clamp(dot(wn, light_dir), 0.0, 1.0);
			float damp_wall = wall_band * mix(0.45, 1.0, wall_slope) * mix(1.0, 0.35, smoothstep(0.42, 0.82, sun_facing));
			col_bunker *= mix(vec3(1.0), vec3(0.88, 0.86, 0.82), damp_wall);
			float flashed_face = wall_slope * smoothstep(0.45, 0.88, sun_facing);
			col_bunker *= mix(vec3(1.0), vec3(1.02, 1.01, 0.99), flashed_face);

			// Quartz micro-sparkle (0..32m, gated to direct sun via cloud_sh at final_spec)
			float glint_cell = lut_hex(v_world_pos.xz + view_xz * 0.035, 0.42).a;
			float glint_v2 = smoothstep(0.90, 0.992, glint_cell) * (1.0 - smoothstep(6.0, 32.0, cam_dist)) * smoothstep(0.18, 0.65, sun_facing);
			bunker_sparkle = glint_v2 * 0.11 * bunker_w;
		} else {
			// Subtle close-range (~5cm) softly warped groomed rake furrow relief over authentic photo-scanned sand grain
			float rake_nyquist = 1.0 - smoothstep(0.04, 0.12, world_px);
			float rake_fade = (1.0 - smoothstep(5.0, 18.0, cam_dist)) * rake_nyquist;
			float rake_phase = dot(v_world_pos.xz, vec2(0.707, -0.707)) * 28.0 + (m_lut_a.g - 0.5) * 4.5 + (m_lut_b.r - 0.5) * 3.0;
			float rake_wave = sin(rake_phase) * 0.5 + 0.5;
			col_bunker *= mix(1.0, mix(0.975, 1.022, rake_wave), rake_fade);
			float sparkle = smoothstep(0.91, 0.99, h_lut.a) * (1.0 - smoothstep(4.0, 14.0, cam_dist));

			vec2 rake_t = vec2(cos(rake_phase), -sin(rake_phase)) * 0.075 * rake_fade;
			nr_bunker = normalize(vec3(nr_bunker.xy * 0.72 + rake_t, max(nr_bunker.z, 0.72)));
			spec_b += sparkle * 0.08;
		}

		blended_albedo += col_bunker * bunker_w;
		blended_normal += nr_bunker * bunker_w;
		blended_roughness += rt_b * bunker_w;
		blended_ao += ao_b * bunker_w;
		blended_specular += spec_b * bunker_w;
	}

	// -----------------------------------------------------------------------
	// 3E. MULCH / PINE STRAW (8-step POM + ORM wired!)
	// -----------------------------------------------------------------------
	if (mulch_w > 0.005) {
		float rs_mu = uv_scale_mulch / BASE_UV_SCALE;
		vec3 col_mulch = sample_hex_hist(tex_mulch, uv_mulch, base_uv_dx * rs_mu, base_uv_dy * rs_mu) * (has_orm_pack ? 0.58 : 0.48);
		vec3 nr_mulch = sample_stoch_pair(normal_mulch, uv_mulch, v_world_pos.xz) * 2.0 - 1.0;
		float ao_m = clamp(mix(0.50, 1.0, orm_m.r), 0.38, 1.0);
		float rt_m = clamp(max(orm_m.g * roughness_mulch, 0.90), 0.90, 0.99);
		blended_albedo += col_mulch * mulch_w;
		blended_normal += nr_mulch * mulch_w;
		blended_roughness += rt_m * mulch_w;
		blended_ao += ao_m * mulch_w;
		blended_specular += 0.025 * mulch_w;
	}

	// Close-range micro-blade normal detail from packed LUT (no gnoise!)
	if (close_blade_fade > 0.01 && (rough_w + fairway_w) > 0.1) {
		vec3 micro_blade_n = vec3((d_lut.b - 0.5) * 0.22, (d_lut.a - 0.5) * 0.22, 0.0) * close_blade_fade * (rough_w + fairway_w * 0.28);
		blended_normal = normalize(blended_normal + micro_blade_n);
	}

	// Multi-scale swale undulation normals from 1-tap macro derivative LUT (zero finite-difference calls!)
	if ((fairway_w + green_w + rough_w) > 0.2) {
		vec2 und = (m_lut_a.ba - 0.5) * 0.18 + (m_lut_b.ba - 0.5) * 0.08;
		blended_normal = normalize(blended_normal + vec3(und.x, und.y, 0.0) * (1.0 - bunker_w));
	}

	// Phase 3 Seamless Outer Border Blend + Far Off-Course Meadow Blend:
	// Dissolves UnifiedTerrain's outer ~260m buffer edge organically into RegionalDemSkirt AND
	// adds natural meadow/forest variation across empty non-course fields (>= 26m-56m off play corridors).
	// Strictly gated off playable surfaces (fairways, greens, bunkers stay 100% untouched).
	float tee_guard = has_sdf_agronomy ? smoothstep(-0.2, 0.4, sdf_tee_m) : 0.0;
	if (has_regional_edge_blend && (fairway_w + green_w + bunker_w + tee_guard) < 0.04) {
		float d_edge = min(
			min(v_world_pos.x - course_edge_bounds.x, course_edge_bounds.z - v_world_pos.x),
			min(v_world_pos.z - course_edge_bounds.y, course_edge_bounds.w - v_world_pos.z)
		);
		float warp_m = (m_lut_a.r - 0.5) * 180.0 + (m_lut_b.g - 0.5) * 65.0;
		float edge_t = 1.0 - smoothstep(10.0, 290.0, d_edge + warp_m);
		float field_w = has_off_course_field_map ? texture(off_course_field_map, UV2).r : 0.0;
		if (has_sdf_agronomy) {
			float dist_m = -max(sdf_fairway_m, max(sdf_green_m, sdf_tee_m));
			field_w *= smoothstep(1.8, 3.6, dist_m);
		}
		float interior_patch = smoothstep(0.24, 0.74, m_lut_a.g * 0.54 + m_lut_b.r * 0.46);
		float interior_t = field_w * mix(0.55, 0.88, interior_patch);
		float natural_blend = clamp(max(edge_t, interior_t), 0.0, 1.0);
		if (natural_blend > 0.002) {
			float f_mask = smoothstep(0.26, 0.72, m_lut_a.g * 0.6 + m_lut_b.r * 0.4);
			vec3 eff_meadow_col = mix(edge_meadow_col, native_sand_waste_col * vec3(1.18, 1.12, 1.02), desert_biome_weight);
			vec3 eff_forest_mid = mix(edge_forest_mid, native_sand_waste_col * vec3(0.95, 0.90, 0.80), desert_biome_weight);
			vec3 eff_forest_dark = mix(edge_forest_dark, native_sand_waste_col * vec3(0.72, 0.68, 0.58), desert_biome_weight);
			vec3 wild_meadow = mix(eff_meadow_col * vec3(1.18, 1.05, 0.72), eff_forest_mid * vec3(1.02, 0.94, 0.76), smoothstep(0.32, 0.78, m_lut_b.g));
			vec3 base_meadow = mix(eff_meadow_col, wild_meadow, field_w * (1.0 - edge_t));
			vec3 bio_edge = mix(base_meadow, mix(eff_forest_dark, eff_forest_mid, d_lut.r), f_mask);
			if (has_edge_regional_aerial) {
				vec2 dem_span = max(regional_dem_bounds.zw - regional_dem_bounds.xy, vec2(1.0));
				vec2 r_uv = clamp((v_world_pos.xz - regional_dem_bounds.xy) / dem_span, vec2(0.002), vec2(0.998));
				vec3 aer = texture(tex_edge_regional_aerial, r_uv).rgb;
				float aer_luma = dot(aer, vec3(0.2126, 0.7152, 0.0722));
				vec3 aer_nat = mix(vec3(aer_luma), aer, 0.86) * mix(0.92, 1.08, d_lut.r);
				bio_edge = mix(bio_edge, aer_nat, mix(0.38, 0.78, edge_t));
			}
			blended_albedo = mix(blended_albedo, bio_edge, natural_blend);
			blended_roughness = mix(blended_roughness, 0.95, natural_blend);
			blended_specular = mix(blended_specular, 0.03, natural_blend);
			turf_backlight_w *= (1.0 - natural_blend * 0.85);
		}
	}

	// Grazing-angle Fresnel specular clamp (Muni Golf anti-glare guardrail!)
	// Suppresses mirror-like white sky/sun glare at low 7:00 AM horizon angles while preserving velvety sheen.
	float grazing_clamp = mix(1.0, 0.36, pow(1.0 - NdotV, 2.0));
	float final_spec = clamp(blended_specular * grazing_clamp, 0.015, 0.22);

	// Phase 4 planar reflection oblique clip (keeps underwater terrain out of planar water mirror)
	if (ultra_planar_clip_active && length(INV_VIEW_MATRIX[3].xyz - ultra_refl_cam_pos) < 0.35 && v_world_pos.y < (ultra_water_clip_y - 0.04)) {
		discard;
	}

	// Phase 4 synchronized world-space cloud shadow projection
	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = v_world_pos.xz + c_to_sun.xz * ((ultra_cloud_altitude - v_world_pos.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}

	// Phase 4 Canopy Sky-Visibility & Bent-Normal GI (deepens dappled under-canopy shade cleanly!)
	float canopy_vis = 1.0;
	if (has_canopy_gi) {
		vec2 gi_uv = clamp((v_world_pos.xz - canopy_gi_bounds.xy) / max(canopy_gi_bounds.zw, vec2(1.0)), vec2(0.002), vec2(0.998));
		canopy_vis = clamp(texture(canopy_bent_normal_tex, gi_uv).a, 0.14, 1.0);
		blended_albedo *= mix(0.76, 1.0, canopy_vis);
	}

	// Phase 4 dynamic weather wetness & clamped early-morning dew (strict anti-glare floor preserved!)
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	if (wet_f > 0.01) {
		float sand_or_mulch = clamp(bunker_w + mulch_w, 0.0, 1.0);
		blended_albedo *= mix(mix(1.0, 0.80, wet_f), mix(1.0, 0.62, wet_f), sand_or_mulch);
		blended_roughness = mix(blended_roughness, mix(0.70, 0.56, sand_or_mulch * 0.4), wet_f * 0.55);
	}
	float dew_sparkle = 0.0;
	if (ultra_dew_amount > 0.01 && cam_dist < 42.0 && (green_w + fairway_w + rough_w) > 0.1) {
		float dew_fade = 1.0 - smoothstep(14.0, 42.0, cam_dist);
		dew_sparkle = smoothstep(0.88, 0.99, h_lut.a) * ultra_dew_amount * dew_fade * 0.06;
	}

	// Phase 6 Flicker-Free Analytical Range Yardage Lines, Sidelines, Ticks & Mipmapped Numbers
	if (has_range_markings) {
		float wx = v_world_pos.x;
		float wz = v_world_pos.z;
		if (wx >= 11.0 && wx <= 345.0) {
			vec2 fw = clamp(fwidth(v_world_pos.xz), vec2(0.015), vec2(10.0));
			float corr_z = 13.8 + wx * 0.140;
			float far_fade = 1.0 - smoothstep(285.0, 365.0, cam_dist);
			float paint_a = 0.0;

			// 1. Flared corridor sidelines (12m..340m)
			float clip_x = smoothstep(11.6, 12.4, wx) * (1.0 - smoothstep(339.5, 340.5, wx));
			float hw_s = 0.28;
			float eff_s = max(hw_s, fw.y * 0.88);
			float aa_s = max(fw.y * 1.15, 0.04);
			float d_side = abs(abs(wz) - corr_z);
			float m_side = (1.0 - smoothstep(eff_s - aa_s * 0.5, eff_s + aa_s * 0.5, d_side)) * min(1.0, (hw_s * 1.35) / eff_s) * clip_x;
			paint_a = max(paint_a, m_side * 0.86);

			// 2. Energy-conserved 50-yard cross lines (never drops below 1.7 screen pixels vertically!)
			float yd = wx / 0.9144;
			float k50 = round(yd / 50.0);
			if (k50 >= 1.0 && k50 <= 7.0) {
				float x50 = k50 * 50.0 * 0.9144;
				float dr = clamp((k50 * 50.0 - 50.0) / 300.0, 0.0, 1.0);
				float hw_50 = (1.35 + dr * 0.85) * 0.5;
				float eff_x = max(hw_50, fw.x * 0.95);
				float aa_x = max(fw.x * 1.25, 0.05);
				float corr_50 = 13.8 + x50 * 0.140;
				float inside_z = 1.0 - smoothstep(corr_50 - 0.18, corr_50 + 0.18, abs(wz));
				float m50 = (1.0 - smoothstep(eff_x - aa_x * 0.5, eff_x + aa_x * 0.5, abs(wx - x50))) * min(1.0, (hw_50 * 1.35) / eff_x) * inside_z;
				paint_a = max(paint_a, m50 * clamp(mix(0.92, 0.65, dr), 0.50, 0.94));
			}

			// 3. 10-yard sideline ticks (40..350 yds)
			float k10 = round(yd / 10.0);
			if (k10 >= 4.0 && k10 <= 35.0 && abs(mod(k10, 5.0)) > 0.1) {
				float x10 = k10 * 10.0 * 0.9144;
				float ch10 = 13.8 + x10 * 0.140;
				float tick_z = smoothstep(ch10 - 3.75, ch10 - 3.45, abs(wz)) * (1.0 - smoothstep(ch10 - 0.15, ch10 + 0.18, abs(wz)));
				if (tick_z > 0.005) {
					float eff_t = max(0.14, fw.x * 0.95);
					float aa_t = max(fw.x * 1.25, 0.04);
					float mt = (1.0 - smoothstep(eff_t - aa_t * 0.5, eff_t + aa_t * 0.5, abs(wx - x10))) * min(1.0, (0.14 * 1.45) / eff_t) * tick_z;
					paint_a = max(paint_a, mt * 0.72);
				}
			}

			// 4. Anisotropic mipmapped fairway yardage numbers (50..350)
			if (wx >= range_numbers_bounds.x && wx <= range_numbers_bounds.z && wz >= range_numbers_bounds.y && wz <= range_numbers_bounds.w) {
				vec2 num_uv = (v_world_pos.xz - range_numbers_bounds.xy) / max(range_numbers_bounds.zw - range_numbers_bounds.xy, vec2(1.0));
				float num_a = texture(range_numbers_tex, num_uv).r;
				paint_a = max(paint_a, num_a * 0.92);
			}

			paint_a *= far_fade;
			if (paint_a > 0.004) {
				vec3 chalk_col = vec3(0.76, 0.78, 0.74);
				blended_albedo = mix(blended_albedo, chalk_col, paint_a * 0.90);
				blended_roughness = mix(blended_roughness, 0.88, paint_a);
				blended_specular = mix(blended_specular, 0.04, paint_a);
			}
		}
	}

	blended_albedo *= mix(1.0, cloud_sh, 0.65);
	final_spec = clamp(final_spec * mix(0.35, 1.0, cloud_sh) + dew_sparkle + bunker_sparkle * smoothstep(0.50, 0.95, cloud_sh), 0.015, 0.22);

	// Strict physical linear reflectance ceiling [0.025..0.82]
	ALBEDO = clamp(blended_albedo, vec3(0.025), vec3(0.82));
	ROUGHNESS = clamp(blended_roughness, mix(0.72, 0.64, wet_f * 0.5), 0.99);
	NORMAL_MAP = normalize(length(blended_normal) > 0.002 ? blended_normal : vec3(0.0, 0.0, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_depth * normal_dist_fade;

	float macro_terrain_ao = mix(1.0, terrain_ao_val, 0.42);
	AO = clamp(blended_ao * macro_terrain_ao * mix(1.0, canopy_vis, 0.72), 0.0, 1.0);
	AO_LIGHT_AFFECT = mix(0.24, 0.48, 1.0 - canopy_vis);

	// Calibrated physical grass sunlight transmission strictly through BACKLIGHT
	vec3 backlight_v1 = vec3(0.025, 0.042, 0.008) * turf_backlight_w * (0.85 + 0.15 * aniso_fiber) * cloud_sh;
	vec3 backlight_v2 = vec3(0.036, 0.056, 0.012) * turf_backlight_w * (0.65 + 0.35 * aniso_fiber) * mix(0.45, 1.25, graze_angle) * cloud_sh;
	BACKLIGHT = mix(backlight_v1, backlight_v2, hyperreal_turf_v2);
	SPECULAR = final_spec;
}
