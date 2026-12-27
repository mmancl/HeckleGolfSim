#version 450

// ============================================================================
// Phase 4.1 — Screen-Space Contact Shadows Compute Shader (0.5 cm -> 65 cm)
//   - Reverse-Z depth reconstruction matching Godot 4.7 Forward+ Vulkan
//   - 20 temporally jittered quadratic steps toward the sun (cleaned by FSR 2.2)
//   - Strict depth-thickness rejection prevents dark halos behind foreground
//     objects (golf ball, tee pegs, flagsticks, tree trunks)
// ============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba16f, set = 0, binding = 0) uniform image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;

layout(set = 0, binding = 2, std140) uniform ContactShadowParams {
    mat4 projection;
    mat4 inv_projection;
    vec4 sun_dir_view;    // xyz = unit vector pointing TOWARD the sun in view space, w = shadow_strength
    vec4 view_params;     // x = width, y = height, z = frame_index, w = max_dist_m (0.65)
    vec4 tuning_params;   // x = thickness_m, y = fade_start_m, z = fade_end_m, w = bias_m
} u;

float interleaved_gradient_noise(vec2 p, float frame_idx) {
    vec2 f = p + vec2(frame_idx * 5.588238, frame_idx * 3.171572);
    return fract(52.9829189 * fract(dot(f, vec2(0.06711056, 0.00583715))));
}

vec3 reconstruct_view_pos(vec2 uv, float raw_depth) {
    vec2 ndc_xy = vec2(uv.x * 2.0 - 1.0, (u.projection[1][1] > 0.0) ? (1.0 - uv.y * 2.0) : (uv.y * 2.0 - 1.0));
    vec4 clip = vec4(ndc_xy, raw_depth, 1.0);
    vec4 vp = u.inv_projection * clip;
    return vp.xyz / max(vp.w, 1e-6);
}

void main() {
    ivec2 px = ivec2(gl_GlobalInvocationID.xy);
    ivec2 img_size = ivec2(u.view_params.xy);
    if (px.x >= img_size.x || px.y >= img_size.y) {
        return;
    }

    vec2 uv = (vec2(px) + 0.5) / u.view_params.xy;
    float raw_d = textureLod(depth_tex, uv, 0.0).r;
    // Reverse-Z: sky / far plane sits near 0.0 -> skip sky pixels completely
    if (raw_d <= 0.00001) {
        return;
    }

    vec3 view_pos = reconstruct_view_pos(uv, raw_d);
    float cam_dist = length(view_pos);
    float dist_fade = 1.0 - smoothstep(u.tuning_params.y, u.tuning_params.z, cam_dist);
    if (dist_fade <= 0.005) {
        return;
    }

    vec3 to_sun = normalize(u.sun_dir_view.xyz);
    // Do not march if sun is below horizon or strength disabled
    float strength = u.sun_dir_view.w * dist_fade;
    if (strength <= 0.005) {
        return;
    }

    // Reconstruct local geometric normal from neighbors to bias away from self-shadowing acne
    vec2 texel = 1.0 / u.view_params.xy;
    float d_r = textureLod(depth_tex, clamp(uv + vec2(texel.x, 0.0), vec2(0.001), vec2(0.999)), 0.0).r;
    float d_l = textureLod(depth_tex, clamp(uv - vec2(texel.x, 0.0), vec2(0.001), vec2(0.999)), 0.0).r;
    float d_u = textureLod(depth_tex, clamp(uv + vec2(0.0, texel.y), vec2(0.001), vec2(0.999)), 0.0).r;
    float d_d = textureLod(depth_tex, clamp(uv - vec2(0.0, texel.y), vec2(0.001), vec2(0.999)), 0.0).r;

    vec3 p_r = reconstruct_view_pos(uv + vec2(texel.x, 0.0), d_r);
    vec3 p_l = reconstruct_view_pos(uv - vec2(texel.x, 0.0), d_l);
    vec3 p_u = reconstruct_view_pos(uv + vec2(0.0, texel.y), d_u);
    vec3 p_d = reconstruct_view_pos(uv - vec2(0.0, texel.y), d_d);

    vec3 dpdx = (abs(p_r.z - view_pos.z) < abs(p_l.z - view_pos.z)) ? (p_r - view_pos) : (view_pos - p_l);
    vec3 dpdy = (abs(p_u.z - view_pos.z) < abs(p_d.z - view_pos.z)) ? (p_u - view_pos) : (view_pos - p_d);
    vec3 geo_n = cross(dpdx, dpdy);
    float n_len = length(geo_n);
    if (n_len > 1e-6) {
        geo_n /= n_len;
        // Ensure normal faces camera (-view_pos direction)
        if (dot(geo_n, -view_pos) < 0.0) {
            geo_n = -geo_n;
        }
    } else {
        geo_n = normalize(-view_pos);
    }

    // Back-facing surfaces are already self-shadowed by the directional sun light
    float ndotl = dot(geo_n, to_sun);
    if (ndotl <= 0.02) {
        return;
    }

    float max_dist = u.view_params.w; // 0.65m default
    // Scale slightly up at mid-distance so overhanging bunker lips keep crisp contact shadows
    float adaptive_max = max_dist * mix(1.0, 1.85, smoothstep(8.0, 60.0, cam_dist));
    float base_thickness = u.tuning_params.x * mix(1.0, 2.2, smoothstep(8.0, 60.0, cam_dist));
    float base_bias = u.tuning_params.w + cam_dist * 0.0012;

    float jitter = interleaved_gradient_noise(vec2(px), u.view_params.z);
    vec3 origin = view_pos + geo_n * (base_bias * 0.85);

    const int STEPS = 20;
    float occluded = 0.0;

    for (int i = 0; i < STEPS; i++) {
        // Quadratic spacing: concentrates high-precision steps in 0.5cm..15cm (golf ball/tee/rake grooves)
        // while reaching 65cm+ (bunker lips, tee markers, trunk bases)
        float t = (float(i) + 0.15 + jitter * 0.85) / float(STEPS);
        float march_d = mix(0.005, adaptive_max, t * t);

        vec3 sample_view = origin + to_sun * march_d;
        vec4 clip = u.projection * vec4(sample_view, 1.0);
        if (clip.w <= 0.001) {
            break;
        }
        vec2 p_ndc = clip.xy / clip.w;
        vec2 s_uv = vec2(p_ndc.x * 0.5 + 0.5, (u.projection[1][1] > 0.0) ? (0.5 - p_ndc.y * 0.5) : (p_ndc.y * 0.5 + 0.5));
        if (s_uv.x < 0.002 || s_uv.x > 0.998 || s_uv.y < 0.002 || s_uv.y > 0.998) {
            break;
        }

        float scene_d = textureLod(depth_tex, s_uv, 0.0).r;
        if (scene_d <= 0.00001) {
            continue;
        }
        vec3 scene_view = reconstruct_view_pos(s_uv, scene_d);

        // Positive delta_z means scene geometry is CLOSER to the camera than our ray sample
        // (Godot view space: forward is -Z, so closer geometry has LARGER z, e.g. -2.0 > -2.5)
        float delta_z = scene_view.z - sample_view.z;
        float step_bias = base_bias * (1.0 + t * 0.5);
        float step_thickness = base_thickness * (0.45 + t * 0.95);

        if (delta_z > step_bias && delta_z < step_thickness) {
            // Smooth screen-border fade & thickness edge falloff (eliminates dark foreground halos!)
            vec2 edge = smoothstep(vec2(0.0), vec2(0.035), s_uv) * smoothstep(vec2(1.0), vec2(0.965), s_uv);
            float thick_fade = 1.0 - smoothstep(step_thickness * 0.55, step_thickness, delta_z);
            float dist_att = 1.0 - smoothstep(0.65, 1.0, t);
            float hit = edge.x * edge.y * thick_fade * dist_att;
            occluded = max(occluded, hit);
            if (occluded > 0.92) {
                break;
            }
        }
    }

    if (occluded <= 0.005) {
        return;
    }

    // Soft grazing attenuation so shadows melt naturally into real shadow-map umbra
    float sun_wrap = smoothstep(0.02, 0.25, ndotl);
    float shadow_factor = 1.0 - occluded * strength * sun_wrap;
    vec4 col = imageLoad(color_image, px);
    col.rgb *= clamp(shadow_factor, 0.22, 1.0);
    imageStore(color_image, px, col);
}
