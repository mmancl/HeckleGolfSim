shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Phase 5.1 + 5.2 — GPU Compute Multi-Cut 3D Turf Opaque Early-Z PBR Shader
//   - Renders all 3 GPU-driven indirect LODs (0..18m Bezier, 18..65m tapered,
//     65..160m clustered tuft strips) with ZERO alpha-discard overdraw.
//   - Matches terrain_splat_ultra.gdshader linear PBR palette, mower-lay stripe
//     direction, Phase 4 synchronized cloud shadows, canopy bent-normal GI,
//     rain wetness, and clamped early-morning dew.
//   - Strict anti-glare roughness floors (>= 0.72) & grazing Fresnel clamp.
//   - 3D Curl-noise organic wind gust waves scaled cleanly by cut height.
// ============================================================================

uniform vec3 tee_root_color      : source_color = vec3(0.125, 0.238, 0.075);
uniform vec3 tee_tip_color       : source_color = vec3(0.195, 0.340, 0.108);
uniform vec3 fairway_root_color  : source_color = vec3(0.122, 0.232, 0.072);
uniform vec3 fairway_tip_color   : source_color = vec3(0.192, 0.334, 0.106);
uniform vec3 collar_root_color   : source_color = vec3(0.102, 0.198, 0.066);
uniform vec3 collar_tip_color    : source_color = vec3(0.168, 0.300, 0.098);
uniform vec3 firstcut_root_color : source_color = vec3(0.088, 0.168, 0.056);
uniform vec3 firstcut_tip_color  : source_color = vec3(0.156, 0.278, 0.092);
uniform vec3 rough_root_color    : source_color = vec3(0.105, 0.184, 0.064);
uniform vec3 rough_mid_color     : source_color = vec3(0.175, 0.282, 0.104);
uniform vec3 rough_tip_color     : source_color = vec3(0.252, 0.342, 0.132);
uniform vec3 fescue_root_color   : source_color = vec3(0.078, 0.122, 0.044);
uniform vec3 fescue_tip_color    : source_color = vec3(0.375, 0.335, 0.165);
uniform vec3 seed_stalk_tip_color : source_color = vec3(0.46, 0.41, 0.21);
uniform vec3 desert_scrub_root_color : source_color = vec3(0.18, 0.16, 0.09);
uniform vec3 desert_scrub_tip_color  : source_color = vec3(0.40, 0.35, 0.20);
uniform float desert_biome_weight : hint_range(0.0, 1.0) = 0.0;
uniform vec3 backlight_color     : source_color = vec3(0.28, 0.44, 0.18);

uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform float wind_speed : hint_range(0.0, 5.0) = 1.05;
uniform float wind_strength : hint_range(0.0, 0.5) = 0.036;
uniform float fade_start_distance : hint_range(10.0, 420.0) = 225.0;
uniform float max_render_distance : hint_range(20.0, 480.0) = 325.0;

uniform sampler2D noise_macro_lut : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D mower_lay_field : filter_linear_mipmap, repeat_disable;
uniform bool has_mower_lay_field = false;
uniform vec4 mower_lay_bounds = vec4(0.0, 0.0, 1.0, 1.0);

uniform float hyperreal_turf_v2 : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D aerial_macro_tint : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_aerial_macro_tint = false;
uniform vec4 terrain_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform float macro_tint_strength : hint_range(0.0, 0.5) = 0.22;

uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D canopy_bent_normal_tex : hint_default_white, filter_linear, repeat_disable;
uniform vec4 canopy_gi_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool has_canopy_gi = false;

uniform vec4 ball_pos_rad = vec4(0.0, -9999.0, 0.0, 0.0);

global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;
global uniform float ultra_dew_amount;

varying float v_height_pct;
varying float v_cut_type;
varying float v_seed;
varying float v_dryness;
varying float v_depress;
varying vec3 v_world_pos;
varying vec3 v_cam_pos;
varying vec3 v_strand_tangent;
varying float v_dist_fade;
varying vec4 v_blade_meta;

// Compact divergence-free 2D curl gust from macro noise LUT (no heavy trig loops!)
vec2 curl_wind_gust(vec2 wp, float t, vec2 wdir) {
	vec2 p = wp * 0.022 - wdir * (t * 0.14);
	float e = 0.025;
	float n0 = textureLod(noise_macro_lut, p, 0.0).r;
	float nx = textureLod(noise_macro_lut, p + vec2(e, 0.0), 0.0).r;
	float nz = textureLod(noise_macro_lut, p + vec2(0.0, e), 0.0).r;
	float dndx = (nx - n0) / e;
	float dndz = (nz - n0) / e;
	return vec2(dndz, -dndx) * 0.35 + wdir * (n0 * 1.4 - 0.35);
}

void vertex() {
	v_height_pct = clamp(1.0 - UV.y, 0.0, 1.0);
	v_cut_type = INSTANCE_CUSTOM.x;
	v_seed = INSTANCE_CUSTOM.y;
	v_dryness = INSTANCE_CUSTOM.z;
	v_depress = INSTANCE_CUSTOM.w;
	v_blade_meta = COLOR;

	vec3 inst_origin = MODEL_MATRIX[3].xyz;
	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	v_cam_pos = cam_pos;
	float cam_dist = distance(inst_origin, cam_pos);
	v_dist_fade = 1.0 - smoothstep(fade_start_distance, max_render_distance, cam_dist);

	// Softly taper down to zero only at outer far horizon edge so zero hard popup
	VERTEX.y *= mix(0.0, 1.0, v_dist_fade);

	// Phase 3 botanical seed-stalks & slender wild wisps in intermediate rough / native fescue:
	// Subtly elongates 1 stalk per qualifying tuft with graceful extra outward arch (zero extra draw calls!)
	bool is_seed_stalk = (hyperreal_turf_v2 > 0.5 && COLOR.g > 0.5 && v_cut_type >= 3.8 && v_seed > 0.72);
	if (is_seed_stalk) {
		VERTEX.y *= mix(1.0, 1.38, v_height_pct);
	}

	// Height-proportional graceful quadratic Bezier arch (uses real instance blade height!)
	// Ensures 12mm fairway blades arch ~3mm while 450mm fescue arches gracefully ~140mm.
	float sx2_init = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 1e-6);
	float sy_len = sqrt(max(dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz), 1e-6));
	float sz2_init = max(dot(MODEL_MATRIX[2].xyz, MODEL_MATRIX[2].xyz), 1e-6);
	float arch_ang = v_seed * 6.2831853 + UV.x * 0.6;
	vec2 arch_dir_xz = vec2(cos(arch_ang), sin(arch_ang));
	float arch_frac = (v_cut_type < 1.5) ? 0.22 : ((v_cut_type < 3.5) ? 0.28 : ((v_cut_type < 4.5) ? 0.32 : 0.38));
	if (is_seed_stalk) {
		arch_frac += 0.14;
	}
	float arch_m = v_height_pct * v_height_pct * sy_len * arch_frac;
	vec3 arch_w = vec3(arch_dir_xz.x * arch_m, -arch_m * 0.22, arch_dir_xz.y * arch_m);
	VERTEX.x += dot(arch_w, MODEL_MATRIX[0].xyz) / sx2_init;
	VERTEX.y += dot(arch_w, MODEL_MATRIX[1].xyz) / max(sy_len * sy_len, 1e-6);
	VERTEX.z += dot(arch_w, MODEL_MATRIX[2].xyz) / sz2_init;

	// 3D Curl-Noise wind waves scaled cleanly by turf cut height (calm when wind_strength == 0)
	float cut_flex = (v_cut_type < 0.5) ? 0.08 :
	                 (v_cut_type < 1.5) ? 0.12 :
	                 (v_cut_type < 2.5) ? 0.18 :
	                 (v_cut_type < 3.5) ? 0.42 :
	                 (v_cut_type < 4.5) ? 0.72 : 1.15;
	float flex = v_height_pct * v_height_pct * cut_flex;
	if (wind_strength > 0.0005 && cam_dist < 145.0) {
		vec2 wdir = length(wind_direction) > 0.01 ? normalize(wind_direction) : vec2(0.85, 0.52);
		vec2 curl = curl_wind_gust(inst_origin.xz, TIME * wind_speed, wdir);
		float flutter = sin(dot(inst_origin.xz, wdir * 0.65) + TIME * (wind_speed * 2.1) + v_seed * 6.28318) * 0.30;
		vec2 sway_xz = (curl + wdir * flutter) * wind_strength * flex * (1.0 - v_depress * 0.65);
		// Transform world XZ sway into local instance space safely using inverse basis length
		vec3 w_pos_base = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		w_pos_base.xz += sway_xz;
		w_pos_base.y -= length(sway_xz) * 0.22;
		vec3 d_world = w_pos_base - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		// Apply sway in model space using transpose of normalized basis * inverse scale
		float sx2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 1e-6);
		float sy2 = max(dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz), 1e-6);
		float sz2 = max(dot(MODEL_MATRIX[2].xyz, MODEL_MATRIX[2].xyz), 1e-6);
		VERTEX.x += dot(d_world, MODEL_MATRIX[0].xyz) / sx2;
		VERTEX.y += dot(d_world, MODEL_MATRIX[1].xyz) / sy2;
		VERTEX.z += dot(d_world, MODEL_MATRIX[2].xyz) / sz2;
	}

	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// Secondary vertex-level hard ball-sphere clearance: ZERO blade vertex can ever pierce the ball!
	// Wait: skip widening pushes beyond br * 1.4 so blades gently part around the ball without spiking!
	if (ball_pos_rad.w > 0.005 && v_height_pct > 0.05) {
		float br = ball_pos_rad.w + 0.004;
		vec3 to_v = wp - ball_pos_rad.xyz;
		float dv = length(to_v);
		if (dv < br) {
			vec3 push_dir = (dv > 0.0005) ? (to_v / dv) : vec3(1.0, 0.0, 0.0);
			vec3 horiz = vec3(push_dir.x, -0.10, push_dir.z);
			if (length(horiz) > 0.001) {
				push_dir = normalize(horiz);
			}
			vec3 corrected = ball_pos_rad.xyz + push_dir * br;
			vec3 delta_w = corrected - wp;
			float sx2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 1e-6);
			float sy2 = max(dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz), 1e-6);
			float sz2 = max(dot(MODEL_MATRIX[2].xyz, MODEL_MATRIX[2].xyz), 1e-6);
			VERTEX.x += dot(delta_w, MODEL_MATRIX[0].xyz) / sx2;
			VERTEX.y += dot(delta_w, MODEL_MATRIX[1].xyz) / sy2;
			VERTEX.z += dot(delta_w, MODEL_MATRIX[2].xyz) / sz2;
			wp = corrected;
		}
	}

	v_world_pos = wp;
	vec3 local_t = normalize(vec3(-NORMAL.x * 1.1, mix(1.0, 0.50, v_height_pct), -NORMAL.z * 1.1));
	v_strand_tangent = normalize((MODEL_MATRIX * vec4(local_t, 0.0)).xyz);
	// Soft upward-biased normal matching velvet turf canopy; flattens cleanly to pure UP past 28-88m
	// so distant LOD1/LOD2 grass reflects sunlight identically to terrain_splat_ultra.gdshader!
	float norm_flat = smoothstep(28.0, 88.0, cam_dist);
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), NORMAL, mix(0.28, 0.0, norm_flat)));
}

void fragment() {
	// See-through sightline fade around resting golf ball in rough/fescue:
	// Gently stipple-fades ONLY blades strictly between camera and the ball so the real
	// 3D dimpled golf ball stays crisp & visible even behind tall rough/hill mounds
	// (no ugly bald cutout hole — looks softly translucent!). 99.9% of blades skip immediately.
	if (ball_pos_rad.w > 0.005) {
		vec3 seg = ball_pos_rad.xyz - v_cam_pos;
		float seg_len = length(seg);
		if (seg_len > 0.06) {
			vec3 seg_dir = seg / seg_len;
			vec3 to_frag = v_world_pos - v_cam_pos;
			float proj = dot(to_frag, seg_dir);
			if (proj > 0.04 && proj < seg_len + 0.025) {
				vec3 closest = v_cam_pos + seg_dir * proj;
				float ray_d = length(v_world_pos - closest);
				float cone_r = mix(0.065, 0.135, clamp(proj / seg_len, 0.0, 1.0));
				float feather = cone_r + 0.095;
				if (ray_d < feather) {
					float see_t = 1.0 - smoothstep(cone_r * 0.42, feather, ray_d);
					float ign = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
					if (ign < see_t * 0.92) {
						discard;
					}
				}
			}
		}
	}

	float macro_n = textureLod(noise_macro_lut, v_world_pos.xz * 0.015, 0.0).r;
	float mid_n = textureLod(noise_macro_lut, (v_world_pos.xz + vec2(23.7, 11.9)) * 0.038, 0.0).g;

	vec3 col_r = rough_root_color;
	vec3 col_t = rough_tip_color;
	float base_rough = 0.86;
	float base_spec = 0.12;
	float bl_str = 0.52;

	if (v_cut_type < 0.5) {
		// Tee (8mm)
		col_r = tee_root_color;
		col_t = tee_tip_color;
		base_rough = 0.78;
		base_spec = 0.14;
		bl_str = 0.32;
	} else if (v_cut_type < 1.5) {
		// Fairway (12mm)
		col_r = fairway_root_color;
		col_t = fairway_tip_color;
		base_rough = 0.80;
		base_spec = 0.14;
		bl_str = 0.35;
	} else if (v_cut_type < 2.5) {
		// Green Collar (18mm)
		col_r = collar_root_color;
		col_t = collar_tip_color;
		base_rough = 0.80;
		base_spec = 0.13;
		bl_str = 0.38;
	} else if (v_cut_type < 3.5) {
		// First-Cut Rough (45mm)
		col_r = firstcut_root_color;
		col_t = firstcut_tip_color;
		base_rough = 0.84;
		base_spec = 0.12;
		bl_str = 0.48;
	} else if (v_cut_type < 4.5) {
		// Intermediate Rough (95mm)
		col_r = rough_root_color;
		vec3 r_mid = mix(rough_mid_color, rough_tip_color, v_dryness * 0.45);
		col_t = mix(r_mid, fescue_tip_color * 0.82, smoothstep(0.55, 0.92, mid_n) * v_dryness * 0.48);
		base_rough = 0.86;
		base_spec = 0.11;
		bl_str = 0.58;
	} else {
		// Deep Native Fescue (350-650mm) or sparse Desert Scrub (when desert_biome_weight > 0.5 and v_dryness > 0.90)
		if (desert_biome_weight > 0.5 && v_dryness > 0.90) {
			col_r = desert_scrub_root_color;
			col_t = mix(desert_scrub_tip_color, seed_stalk_tip_color, clamp(macro_n * 0.45, 0.0, 0.5));
			base_rough = 0.92;
			base_spec = 0.06;
			bl_str = 0.22 * (1.0 - desert_biome_weight * 0.6);
		} else {
			col_r = fescue_root_color;
			col_t = mix(rough_tip_color * 1.05, fescue_tip_color, clamp(v_dryness * 0.72 + macro_n * 0.42, 0.0, 1.0));
			base_rough = 0.86;
			base_spec = 0.11;
			bl_str = 0.76;
		}
	}

	// Un-flip Godot's automatic cull_disabled backface inversion!
	// Without this, ~50% of grass blades (every back-facing triangle) received NORMAL = (0, -1, 0)
	// pointing straight into the ground -> pitch-black confetti dots appearing across sunlit rough!
	float cam_d_frag = length(v_cam_pos - v_world_pos);
	vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 front_n = FRONT_FACING ? NORMAL : -NORMAL;
	float norm_flat_f = smoothstep(18.0, 68.0, cam_d_frag);
	NORMAL = normalize(mix(front_n, up_view, mix(0.35, 1.0, norm_flat_f)));

	// Macro agronomy tint matching terrain_splat_ultra.gdshader (+-16% in v2) + aerial orthophoto tint
	float m_lut_a = textureLod(noise_macro_lut, v_world_pos.xz * 0.0042, 0.0).r;
	float m_lut_b = textureLod(noise_macro_lut, (v_world_pos.xz + vec2(43.2, 19.7)) * 0.0115, 0.0).g;
	float macro_mottle = m_lut_a * 0.54 + m_lut_b * 0.46;
	vec3 macro_tint_v1 = mix(vec3(0.90, 0.94, 0.90), vec3(1.06, 1.05, 0.96), macro_mottle);
	vec3 macro_tint_v2 = mix(vec3(0.84, 0.88, 0.84), vec3(1.16, 1.13, 1.02), macro_mottle);
	vec3 macro_turf_tint = mix(macro_tint_v1, macro_tint_v2, hyperreal_turf_v2);
	if (has_aerial_macro_tint && terrain_bounds.z > 1.0 && terrain_bounds.w > 1.0) {
		vec2 tuv = clamp((v_world_pos.xz - terrain_bounds.xy) / terrain_bounds.zw, vec2(0.0), vec2(1.0));
		vec3 aer_tint = clamp(textureLod(aerial_macro_tint, tuv, 1.0).rgb * 2.0, vec3(0.80), vec3(1.20));
		macro_turf_tint *= mix(vec3(1.0), aer_tint, clamp(macro_tint_strength / 0.45, 0.0, 1.0) * 0.55);
	}

	// Natural chlorophyll gradient + smooth distance contrast softening (kills flight shimmer/pop!)
	float dist_soften = smoothstep(18.0, 78.0, cam_d_frag);
	vec3 eff_col_r = mix(col_r, mix(col_r, col_t, 0.28), hyperreal_turf_v2);
	vec3 blade_col = mix(eff_col_r, col_t, smoothstep(0.0, 0.92, v_height_pct));
	blade_col = mix(blade_col, mix(eff_col_r, col_t, 0.68), dist_soften * 0.72);

	// Phase 3 botanical per-blade hue diversity & golden-straw seed-stalk tips in rough/fescue
	float near_botanical = 1.0 - smoothstep(22.0, 72.0, cam_d_frag);
	if (hyperreal_turf_v2 > 0.01 && v_cut_type >= 2.5 && !(desert_biome_weight > 0.5 && v_dryness > 0.90)) {
		float blade_hue_seed = v_blade_meta.b;
		float dry_wisp = smoothstep(0.76, 0.96, blade_hue_seed) * smoothstep(0.20, 0.90, v_height_pct);
		float clover_wisp = (1.0 - smoothstep(0.04, 0.22, blade_hue_seed)) * smoothstep(0.15, 0.85, v_height_pct);
		vec3 dry_tan_col = mix(fescue_tip_color, seed_stalk_tip_color, 0.40);
		vec3 clover_green_col = fairway_tip_color * vec3(0.88, 1.12, 0.85);
		float wisp_w = hyperreal_turf_v2 * near_botanical;
		blade_col = mix(blade_col, dry_tan_col, dry_wisp * 0.34 * wisp_w);
		blade_col = mix(blade_col, clover_green_col, clover_wisp * 0.26 * wisp_w);

		if (hyperreal_turf_v2 > 0.5 && v_blade_meta.g > 0.5 && v_cut_type >= 3.8 && v_seed > 0.72) {
			float stalk_tip = smoothstep(0.48, 0.92, v_height_pct);
			blade_col = mix(blade_col, seed_stalk_tip_color, stalk_tip * 0.82 * mix(0.35, 1.0, near_botanical));
		}
	}

	float v1_tuft_mod = mix(0.92, 1.10, macro_n * 0.55 + v_seed * 0.45);
	float v2_tuft_mod = mix(0.97, 1.03, mix(v_seed, 0.5, dist_soften));
	blade_col *= mix(vec3(v1_tuft_mod), macro_turf_tint * v2_tuft_mod, hyperreal_turf_v2);

	// Synchronized Mower-Lay Stripe Tint on Tee/Fairway/Collar so 3D blades reinforce stripes!
	vec3 view_dir = normalize(v_cam_pos - v_world_pos);
	if (has_mower_lay_field && v_cut_type < 2.5 && mower_lay_bounds.z > 1.0) {
		vec2 muv = (v_world_pos.xz - mower_lay_bounds.xy) / mower_lay_bounds.zw;
		if (muv.x >= 0.0 && muv.x <= 1.0 && muv.y >= 0.0 && muv.y <= 1.0) {
			vec2 mrg = textureLod(mower_lay_field, muv, 0.0).rg * 2.0 - 1.0;
			if (length(mrg) > 0.06) {
				vec2 hview = normalize(view_dir.xz + vec2(1e-5, 0.0));
				float align = dot(normalize(mrg), hview);
				float stripe_t = align * 0.5 + 0.5;
				// Soft view-dependent reflectance contrast matching terrain_splat_ultra.gdshader
				float stripe_v1 = mix(0.92, 1.09, stripe_t);
				float stripe_v2 = mix(0.87, 1.14, stripe_t);
				blade_col *= mix(stripe_v1, stripe_v2, hyperreal_turf_v2);
			}
		}
	}

	// Center midrib crease micro-contrast
	float rib = 1.0 - smoothstep(0.0, 0.48, abs(UV.x - 0.5) * 2.0);
	blade_col *= (0.95 + 0.10 * rib);

	// Phase 4 Canopy Bent-Normal Sky Visibility
	float canopy_vis = 1.0;
	if (has_canopy_gi && canopy_gi_bounds.z > 1.0) {
		vec2 guv = (v_world_pos.xz - canopy_gi_bounds.xy) / canopy_gi_bounds.zw;
		if (guv.x >= 0.0 && guv.x <= 1.0 && guv.y >= 0.0 && guv.y <= 1.0) {
			canopy_vis = clamp(textureLod(canopy_bent_normal_tex, guv, 0.0).a, 0.18, 1.0);
		}
	}
	float canopy_shade = mix(0.56, 1.0, canopy_vis);

	// Phase 4 Synchronized Cloud Shadows
	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = v_world_pos.xz + c_to_sun.xz * ((ultra_cloud_altitude - v_world_pos.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}

	// Phase 4 Wetness & clamped morning dew (never shiny/plastic!)
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);
	float dew_f = clamp(ultra_dew_amount, 0.0, 1.0) * smoothstep(0.65, 0.98, v_height_pct);

	// Kajiya-Kay soft tip rim sheen strictly clamped under grazing sun
	vec3 light_dir = normalize(-sun_direction);
	vec3 half_vec = normalize(light_dir + view_dir);
	float t_dot_h = dot(normalize(v_strand_tangent), half_vec);
	float kajiya = pow(sqrt(max(0.0, 1.0 - t_dot_h * t_dot_h)), 18.0);
	float grazing = smoothstep(0.22, 0.85, 1.0 - clamp(abs(view_dir.y), 0.0, 1.0));
	float far_bl_fade = 1.0 - smoothstep(32.0, 96.0, cam_d_frag);
	float strand_rim = kajiya * grazing * smoothstep(0.50, 0.96, v_height_pct) * canopy_shade * smoothstep(0.05, 0.28, light_dir.y) * far_bl_fade;

	// Lift AO smoothly toward 0.96 past 18-62m so distant rough blends seamlessly with zero dark dot wave!
	float ao_fw = mix(0.82, 0.86, hyperreal_turf_v2);
	float ao_col = mix(0.76, 0.82, hyperreal_turf_v2);
	float ao_rgh = mix(0.70, 0.82, hyperreal_turf_v2);
	float base_ao_floor = (v_cut_type < 1.5) ? ao_fw : ((v_cut_type < 2.5) ? ao_col : ao_rgh);
	base_ao_floor = mix(base_ao_floor, 0.96, smoothstep(18.0, 62.0, cam_d_frag));
	// Gentle AO darkening inside ball-lie depression pocket (avoid double-darkening albedo AND AO on canopy!)
	float depress_strength = (v_cut_type < 1.5) ? 0.14 : 0.30;
	float depress_ao = mix(1.0, 1.0 - depress_strength, clamp(v_depress * (1.0 - v_height_pct * 0.7), 0.0, 1.0));
	blade_col *= mix(1.0, cloud_sh, 0.52) * mix(1.0, 0.80, wet_f) * mix(1.0, depress_ao, 0.45);

	// Grazing golden-lime BACKLIGHT rim sheen on sunlit rough/fescue tips in v2
	float rough_tip_mask = smoothstep(2.4, 3.6, v_cut_type) * smoothstep(0.42, 0.96, v_height_pct);
	float back_sun = smoothstep(-0.25, 0.85, dot(-view_dir, light_dir));
	float sun_elev = smoothstep(0.04, 0.24, light_dir.y);
	float rim_sheen = (0.35 + 0.65 * grazing) * (0.45 + 0.55 * back_sun) * rough_tip_mask * sun_elev * hyperreal_turf_v2;
	vec3 bl_col = mix(backlight_color, backlight_color * vec3(1.55, 1.32, 0.72), rim_sheen * 0.75);

	ALBEDO = clamp(blade_col, vec3(0.025), vec3(0.76));
	// Hard anti-glare roughness floor >= 0.72 (even with morning dew / rain!)
	ROUGHNESS = clamp(max(mix(base_rough + 0.08, base_rough, v_height_pct), 0.72) - wet_f * 0.04, 0.72, 0.96);
	SPECULAR = clamp((base_spec * 0.55 * v_height_pct * canopy_shade + strand_rim * 0.06) * mix(0.45, 1.0, cloud_sh) + dew_f * 0.04, 0.02, 0.16);
	AO = clamp(mix(base_ao_floor, 1.0, smoothstep(0.0, 0.62, v_height_pct)) * canopy_shade * depress_ao, 0.30, 1.0);
	AO_LIGHT_AFFECT = 0.42;
	BACKLIGHT = bl_col * bl_str * (1.0 + rim_sheen * 0.65) * (0.28 + 0.72 * v_height_pct) * canopy_shade * cloud_sh * mix(0.10, 1.0, far_bl_fade);
}
