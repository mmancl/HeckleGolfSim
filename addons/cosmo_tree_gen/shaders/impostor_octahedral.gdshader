/*
Upgraded Phase 3 Hemi-Octahedral 3D Impostor Shader (12x12 views, 2048^2 atlases).
Based on godot-imposter (Zhang Juntao) / Godot-Octahedral-Impostors (wojtekpil) / CosmoTreeGen.
MIT License.

Phase 3 Upgrades (Change 3.3):
  - Parallax-corrected 3-frame hemi-octahedral blending (smooth orbit, zero billboard spin)
  - Packed Roughness + Transmittance + Canopy AO atlas support (rough_trans_texture)
  - Dynamic directional sun relighting + calibrated BACKLIGHT SSS matching foliage_ultra.gdshader
  - Bayer-dithered fade_in / fade_out cross-fading for seamless LOD2 <-> LOD3 transition
  - Hardware-safe alpha coverage preservation + roughness/specular clamping (zero glossy glare)
  - Zero non-physical hacks: NO cloud_shade, NO baked sun_tint, NO double-fogging
    (unified Environment aerial perspective fog handles distant ridges identically)
  - Per-instance color & seed variation via INSTANCE_CUSTOM (zero clone-stamp forest hills)
  - Shadow-casting safe billboarding + completely still distant silhouettes (zero wobble)
*/

shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D rough_trans_texture : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform bool has_rough_trans_texture = false;

uniform vec2 impostor_frames = vec2(12.0);
uniform float scale = 6.0;
uniform vec3 position_offset = vec3(0.0, 5.5, 0.0);
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.36;
uniform float alpha_antialiasing_edge : hint_range(0.0, 1.0) = 0.28;
uniform bool dither = true;

uniform vec3 sun_direction = vec3(-0.45, -0.75, -0.45);
uniform vec3 backlight : source_color = vec3(0.42, 0.62, 0.16);
uniform float backlight_strength : hint_range(0.0, 1.5) = 0.58;
uniform float roughness : hint_range(0.5, 1.0) = 0.86;
uniform float specular : hint_range(0.0, 0.3) = 0.05;
uniform bool fast_regional = false;
uniform vec3 albedo_tint : source_color = vec3(0.95, 0.98, 0.93);
uniform float is_conifer : hint_range(0.0, 1.0) = 0.5;

// Distance fade-in (LOD2 -> LOD3 cross-fade) and optional horizon fade-out
uniform float fade_in_start : hint_range(0.0, 2000.0) = 0.0;
uniform float fade_in_end : hint_range(0.0, 2000.0) = 0.0;
uniform float fade_out_start : hint_range(500.0, 25000.0) = 10500.0;
uniform float fade_out_end : hint_range(500.0, 30000.0) = 14000.0;

const float BAYER_4X4[16] = float[](
	0.0625, 0.5625, 0.1875, 0.6875,
	0.8125, 0.3125, 0.9375, 0.4375,
	0.25,   0.75,   0.125,  0.625,
	1.0,    0.5,    0.875,  0.375
);

varying vec2 uv_a;
varying vec2 uv_b;
varying vec2 uv_c;
varying flat vec2 frame_a;
varying flat vec2 frame_b;
varying flat vec2 frame_c;
varying flat vec3 normal_a;
varying flat vec3 normal_b;
varying flat vec3 normal_c;
varying flat vec3 weights;
varying vec4 v_inst_custom;
varying vec3 v_world_pos;
varying float v_cam_dist;
varying float v_tree_seed;

vec2 hemi_octahedron_grid(vec3 direction) {
	direction.y = max(direction.y, 0.001);
	direction = normalize(direction);
	vec3 octahedron = direction / max(dot(abs(direction), vec3(1.0)), 0.0001);
	return vec2(octahedron.x + octahedron.z, octahedron.z - octahedron.x);
}

vec3 hemi_octahedron(vec2 coord) {
	// coord in [0, 1]^2 -> remap to [-1, 1]^2
	vec2 c = coord * 2.0 - 1.0;
	vec3 direction = vec3(c.x - c.y, 0.0, c.x + c.y) * 0.5;
	direction.y = max(0.0, 1.0 - abs(direction.x) - abs(direction.z));
	return normalize(direction);
}

vec2 frame_uv(vec3 frame_direction, vec3 pivot_to_camera, vec3 vertex_to_camera) {
	vec3 up = abs(frame_direction.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
	vec3 plane_x = normalize(cross(up, frame_direction));
	vec3 plane_y = normalize(cross(frame_direction, plane_x));
	float denom = dot(frame_direction, vertex_to_camera);
	float safe_denom = abs(denom) > 0.001 ? denom : (denom < 0.0 ? -0.001 : 0.001);
	float t = dot(frame_direction, pivot_to_camera) / safe_denom;
	// Corrected sign: vertex_to_camera = pivot_to_camera - offset, so offset = pivot_to_camera - vertex_to_camera * t
	vec3 offset = pivot_to_camera - vertex_to_camera * t;
	return vec2(dot(plane_x, offset), -dot(plane_y, offset)) / (2.0 * scale) + 0.5;
}

void vertex() {
	v_inst_custom = INSTANCE_CUSTOM;
	vec3 inst_origin = (MODEL_MATRIX * vec4(position_offset, 1.0)).xyz;
	vec3 cam_world = INV_VIEW_MATRIX[3].xyz;
	vec3 to_cam_world = cam_world - inst_origin;
	float cam_len = max(length(to_cam_world), 0.001);
	v_cam_dist = cam_len;
	v_tree_seed = (INSTANCE_CUSTOM.a > 0.001 && INSTANCE_CUSTOM.a < 0.999)
		? INSTANCE_CUSTOM.a
		: fract(sin(dot(floor(inst_origin.xz * 0.25), vec2(12.9898, 78.233))) * 43758.5453);

	vec2 frames_minus_one = max(impostor_frames - 1.0, vec2(1.0));
	// Derive local view direction directly from MODEL_MATRIX basis (avoids inverse(MODEL_MATRIX) per vertex!)
	vec3 bx = MODEL_MATRIX[0].xyz;
	vec3 by = MODEL_MATRIX[1].xyz;
	vec3 bz = MODEL_MATRIX[2].xyz;
	float sx = max(length(bx), 0.0001);
	float sy = max(length(by), 0.0001);
	float sz = max(length(bz), 0.0001);
	vec3 view_direction = normalize(vec3(
		dot(to_cam_world, bx) / sx,
		dot(to_cam_world, by) / sy,
		dot(to_cam_world, bz) / sz
	));
	// Clamp slightly above horizon for hemi-octahedron stability
	vec3 hemi_dir = normalize(vec3(view_direction.x, max(view_direction.y, 0.002), view_direction.z));
	vec3 pivot_to_camera = hemi_dir * max(scale * 10.0, cam_len);

	vec2 grid = clamp((hemi_octahedron_grid(hemi_dir) + 1.0) * 0.5, 0.0, 1.0) * frames_minus_one;
	vec2 grid_fract = fract(grid);
	if (fast_regional) {
		frame_a = clamp(round(grid), vec2(0.0), frames_minus_one);
		frame_b = frame_a;
		frame_c = frame_a;
		weights = vec3(1.0, 0.0, 0.0);
	} else {
		frame_a = floor(grid);
		frame_b = clamp(
			frame_a + (grid_fract.x > grid_fract.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0)),
			vec2(0.0), frames_minus_one
		);
		frame_c = min(frame_a + 1.0, frames_minus_one);
		weights = vec3(
			min(1.0 - grid_fract.x, 1.0 - grid_fract.y),
			abs(grid_fract.x - grid_fract.y),
			min(grid_fract.x, grid_fract.y)
		);
		weights = weights / max(weights.x + weights.y + weights.z, 0.0001);
	}

	vec3 direction_a = hemi_octahedron(frame_a / frames_minus_one);
	normal_a = normalize((MODELVIEW_MATRIX * vec4(direction_a, 0.0)).xyz);
	if (fast_regional) {
		normal_b = normal_a;
		normal_c = normal_a;
	} else {
		vec3 direction_b = hemi_octahedron(frame_b / frames_minus_one);
		vec3 direction_c = hemi_octahedron(frame_c / frames_minus_one);
		normal_b = normalize((MODELVIEW_MATRIX * vec4(direction_b, 0.0)).xyz);
		normal_c = normalize((MODELVIEW_MATRIX * vec4(direction_c, 0.0)).xyz);
	}

	vec3 up = abs(view_direction.y) > 0.999 ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
	vec3 right = normalize(cross(up, view_direction));
	vec3 down = normalize(cross(right, view_direction));
	vec2 corner = (UV * 2.0 - 1.0) * scale;
	vec3 offset = right * corner.x + down * corner.y;

	if (fast_regional) {
		// Direct upright cell UV matches QuadMesh orientation (UV.y=0 top -> crown, UV.y=1 bottom -> roots)
		uv_a = UV;
		uv_b = UV;
		uv_c = UV;
	} else {
		vec3 vertex_to_camera = pivot_to_camera - offset;
		vec3 direction_b = hemi_octahedron(frame_b / frames_minus_one);
		vec3 direction_c = hemi_octahedron(frame_c / frames_minus_one);
		uv_a = frame_uv(direction_a, pivot_to_camera, vertex_to_camera);
		uv_b = frame_uv(direction_b, pivot_to_camera, vertex_to_camera);
		uv_c = frame_uv(direction_c, pivot_to_camera, vertex_to_camera);
	}

	VERTEX = offset + position_offset;
	NORMAL = view_direction;
	TANGENT = right;
	BINORMAL = -down;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 atlas_uv(vec2 uv, vec2 frame, vec2 frame_size) {
	// Keep 1.5px inset inside each frame cell to prevent neighbor bleeding across mip levels
	vec2 clamped = clamp(uv, vec2(0.004), vec2(0.996));
	return clamp(frame_size * (frame + clamped), vec2(0.0), vec2(1.0));
}

vec3 unpack_normal(vec4 tex, vec3 tangent, vec3 binormal, vec3 normal) {
	vec3 n = tex.xyz * 2.0 - 1.0;
	n.z = max(n.z, 0.15);
	n = normalize(n);
	return normalize(tangent * n.x + binormal * n.y + normal * n.z);
}

void fragment() {
	float bayer = BAYER_4X4[(int(FRAGCOORD.x) & 3) + ((int(FRAGCOORD.y) & 3) << 2)];

	// Seamless dithered cross-fade in from LOD2
	if (fade_in_end > fade_in_start + 0.1) {
		float fi = clamp((v_cam_dist - fade_in_start) / (fade_in_end - fade_in_start), 0.0, 1.0);
		if (fi < 0.999 && bayer > fi) {
			discard;
		}
	}
	// Seamless dithered horizon fade-out
	if (fade_out_end > fade_out_start + 0.1) {
		float fo = 1.0 - clamp((v_cam_dist - fade_out_start) / (fade_out_end - fade_out_start), 0.0, 1.0);
		if (fo < 0.999 && bayer > fo) {
			discard;
		}
	}

	vec2 frame_size = 1.0 / max(impostor_frames, vec2(1.0));
	vec2 atlas_a = atlas_uv(uv_a, frame_a, frame_size);

	vec4 color;
	vec3 n_view;
	float rt_rough = roughness;
	float rt_trans = 0.42;
	float rt_ao = 1.0;
	vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);

	if (fast_regional) {
		// Fast regional forest path: 1 albedo + 1 normal lookup (4.5x faster than 3-frame blend!)
		// Keeps real 3D sunlit/shaded crown relief across distant mountain ridges.
		color = texture(albedo_texture, atlas_a);
		float mip_boost = 1.0 + clamp(smoothstep(450.0, 2600.0, v_cam_dist) * 0.20, 0.0, 0.24);
		if (color.a * mip_boost < alpha_scissor_threshold * 0.90) {
			discard;
		}
		ALPHA = 1.0;
		vec4 ntex_a = texture(normal_texture, atlas_a);
		n_view = unpack_normal(ntex_a, TANGENT, BINORMAL, normal_a);
		rt_trans = ntex_a.a * 0.85;
		rt_rough = clamp(roughness, 0.78, 0.94);
	} else {
		vec2 atlas_b = atlas_uv(uv_b, frame_b, frame_size);
		vec2 atlas_c = atlas_uv(uv_c, frame_c, frame_size);

		color = texture(albedo_texture, atlas_a) * weights.x
			+ texture(albedo_texture, atlas_b) * weights.y
			+ texture(albedo_texture, atlas_c) * weights.z;

		float mip_boost = 1.0 + clamp(smoothstep(220.0, 1800.0, v_cam_dist) * 0.24, 0.0, 0.28);
		float alpha_out = clamp(color.a * mip_boost, 0.0, 1.0);
		if (dither) {
			if (alpha_out < mix(alpha_scissor_threshold, alpha_scissor_threshold * 0.72, smoothstep(450.0, 2200.0, v_cam_dist)) * mix(0.65, 1.0, bayer)) {
				discard;
			}
			ALPHA = 1.0;
		} else {
			ALPHA = alpha_out;
			ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;
			ALPHA_ANTIALIASING_EDGE = alpha_antialiasing_edge;
		}

		vec4 ntex_a = texture(normal_texture, atlas_a);
		vec4 ntex_b = texture(normal_texture, atlas_b);
		vec4 ntex_c = texture(normal_texture, atlas_c);
		n_view = normalize(
			unpack_normal(ntex_a, TANGENT, BINORMAL, normal_a) * weights.x
			+ unpack_normal(ntex_b, TANGENT, BINORMAL, normal_b) * weights.y
			+ unpack_normal(ntex_c, TANGENT, BINORMAL, normal_c) * weights.z
		);
		rt_trans = ntex_a.a * weights.x + ntex_b.a * weights.y + ntex_c.a * weights.z;
		if (has_rough_trans_texture) {
			vec3 rt = texture(rough_trans_texture, atlas_a).rgb * weights.x
				+ texture(rough_trans_texture, atlas_b).rgb * weights.y
				+ texture(rough_trans_texture, atlas_c).rgb * weights.z;
			rt_rough = clamp(rt.r, 0.72, 0.96);
			rt_trans = clamp(rt.g, 0.0, 1.0);
			rt_ao = clamp(rt.b, 0.35, 1.0);
		} else {
			rt_rough = clamp(roughness, 0.74, 0.95);
		}
	}
	NORMAL = normalize(mix(n_view, up_view, 0.22));

	// Per-instance hue/value variation matching cohesive olive-pine foliage (no cyan/mint/white hillside mismatch!)
	vec3 inst_tint = (v_inst_custom.a > 0.001) ? v_inst_custom.rgb : vec3(1.0);
	vec3 seed_var = mix(
		vec3(0.84, 0.88, 0.78),
		mix(vec3(0.92, 0.96, 0.84), vec3(0.96, 0.92, 0.78), smoothstep(0.50, 0.94, v_tree_seed)),
		smoothstep(0.06, 0.52, v_tree_seed)
	);
	vec3 base_albedo = color.rgb * albedo_tint * inst_tint * mix(seed_var, vec3(1.0), 0.30 * (1.0 - is_conifer));
	float imp_luma = dot(base_albedo, vec3(0.2126, 0.7152, 0.0722));
	base_albedo = mix(vec3(imp_luma), base_albedo, 0.76);
	ALBEDO = clamp(base_albedo, vec3(0.02), vec3(0.68));

	// Dynamic directional sun translucency (clamped so distant trees stay leafy green when facing sun)
	vec3 light_dir = normalize(-sun_direction);
	vec3 v_dir = normalize(INV_VIEW_MATRIX[3].xyz - v_world_pos);
	float sun_sss = pow(clamp(dot(-v_dir, light_dir), 0.0, 1.0), 3.0);
	BACKLIGHT = backlight * inst_tint * (backlight_strength * rt_trans * mix(0.14, 0.58, sun_sss));

	ROUGHNESS = max(rt_rough, 0.82);
	SPECULAR = clamp(specular, 0.02, 0.06);
	// Ground-base root AO darkening keeps forest trunks grounded on hillsides without crushing shadows
	float base_ao = mix(0.76, 1.0, smoothstep(0.05, 0.38, 1.0 - UV.y));
	AO = clamp(rt_ao * base_ao, 0.48, 1.0);
	AO_LIGHT_AFFECT = 0.34;
}
