shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// ============================================================================
// Phase 5.3 — Parallax-Occluded 3D Divot Scar / Bunker Crater / Pitch Mark
//   mode_type:
//     0 = Fairway/Tee/Rough torn-turf divot (dark loam scar + ragged root fringe)
//     1 = Bunker silica sand-blast crater (recessed scoop + raised rim ridge)
//     2 = Soft green high-spin ball pitch mark
// ============================================================================

uniform int mode_type : hint_range(0, 2) = 0;
uniform float scar_depth : hint_range(0.005, 0.10) = 0.042;
uniform float opacity_fade : hint_range(0.0, 1.0) = 1.0;

uniform sampler2D scar_albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D scar_normal : hint_normal, filter_linear_mipmap, repeat_disable;
uniform sampler2D scar_height : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform sampler2D ultra_cloud_shadow_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

global uniform float ultra_cloud_shadow_strength;
global uniform vec2 ultra_cloud_shadow_offset;
global uniform float ultra_cloud_coverage;
global uniform float ultra_cloud_scale;
global uniform float ultra_cloud_altitude;
global uniform vec3 ultra_cloud_sun_dir;
global uniform float ultra_weather_wetness;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_world_tangent;
varying vec3 v_world_binormal;

vec2 apply_pom(vec2 uv, vec3 view_dir_ts) {
	const int STEPS = 6;
	float layer_d = 1.0 / float(STEPS);
	vec2 p = view_dir_ts.xy / max(abs(view_dir_ts.z), 0.35) * scar_depth;
	vec2 duv = p / float(STEPS);
	vec2 cur_uv = uv;
	float cur_h = texture(scar_height, cur_uv).r;
	float cur_layer = 0.0;
	for (int i = 0; i < STEPS; i++) {
		if (cur_layer >= (1.0 - cur_h)) {
			break;
		}
		cur_uv -= duv;
		cur_h = texture(scar_height, clamp(cur_uv, vec2(0.01), vec2(0.99))).r;
		cur_layer += layer_d;
	}
	return clamp(cur_uv, vec2(0.01), vec2(0.99));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_world_tangent = normalize((MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz);
	v_world_binormal = normalize(cross(v_world_normal, v_world_tangent));
}

void fragment() {
	vec3 view_ws = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	vec3 view_ts = normalize(vec3(
		dot(view_ws, v_world_tangent),
		dot(view_ws, v_world_binormal),
		dot(view_ws, v_world_normal)
	));

	vec2 uv_p = apply_pom(UV, view_ts);
	vec4 tex_col = texture(scar_albedo, uv_p);
	float alpha = tex_col.a * opacity_fade;
	if (alpha < 0.08) {
		discard;
	}

	float h = texture(scar_height, uv_p).r;
	float wet_f = clamp(ultra_weather_wetness, 0.0, 1.0);

	float cloud_sh = 1.0;
	if (ultra_cloud_shadow_strength > 0.005) {
		vec3 c_to_sun = normalize(-ultra_cloud_sun_dir);
		vec2 c_hit_xz = v_world_pos.xz + c_to_sun.xz * ((ultra_cloud_altitude - v_world_pos.y) / max(c_to_sun.y, 0.12));
		vec2 c_uv = c_hit_xz / max(ultra_cloud_scale, 200.0) + ultra_cloud_shadow_offset;
		float c_s = textureLod(ultra_cloud_shadow_tex, c_uv, 1.5).b;
		float c_thr = mix(0.82, 0.18, clamp(ultra_cloud_coverage, 0.0, 1.0));
		cloud_sh = 1.0 - smoothstep(c_thr, c_thr + 0.24, c_s) * ultra_cloud_shadow_strength;
	}

	vec3 col = tex_col.rgb * mix(1.0, (mode_type == 1 ? 0.68 : 0.60), wet_f) * mix(1.0, cloud_sh, 0.55);
	ALBEDO = clamp(col, vec3(0.02), vec3(0.82));
	NORMAL_MAP = texture(scar_normal, uv_p).rgb;
	NORMAL_MAP_DEPTH = (mode_type == 1) ? 1.45 : 1.75;
	ROUGHNESS = (mode_type == 1) ? (0.94 - wet_f * 0.08) : (0.92 - wet_f * 0.14);
	SPECULAR = (mode_type == 1) ? 0.08 : 0.10;
	AO = clamp(mix(0.32, 1.0, h), 0.20, 1.0);
	AO_LIGHT_AFFECT = 0.68;
	ALPHA = alpha;
}
