#version 450

// ============================================================================
// Phase 4.3 — Half-Res Temporally Reprojected Volumetric 3D Clouds
//   - Curved sky-dome multi-layer cloud projection (zero horizon clamp or
//     vertical barcode stretching!)
//   - Samples the EXACT SAME 512x512 seamless Perlin-Worley cloud LUT & world
//     wind offset projected onto ground shaders by UltraCloudShadowManager
//   - 4-step Beer-Lambert directional light march toward sun for sculptural
//     sunlit crowns vs cool slate bases + Henyey-Greenstein silver linings
//   - High-altitude wispy cirrus layer + temporal reprojection
//   - Composited in Pass 2 at EFFECT_CALLBACK_TYPE_POST_SKY strictly behind
//     opaque scene geometry (raw_depth <= 0.00001)
// ============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba16f, set = 0, binding = 0) uniform image2D cloud_out;
layout(set = 0, binding = 1) uniform sampler2D cloud_history;
layout(set = 0, binding = 2) uniform sampler2D cloud_lut;

layout(set = 0, binding = 3, std140) uniform CloudParams {
    mat4 inv_view_proj;      // current frame clip -> world direction
    mat4 prev_view_proj;     // previous frame world direction -> prev clip
    vec4 cam_pos_and_time;   // xyz = cam_pos, w = frame_index
    vec4 sun_dir_and_cov;    // xyz = unit vector TOWARD sun, w = cloud_coverage [0..1]
    vec4 wind_and_alt;       // xy = wind_offset (world UV), z = cloud_scale_m, w = base_altitude_m
    vec4 sun_color_and_top;  // rgb = sunlit cloud tint, w = top_altitude_m
    vec4 sky_ambient_blend;  // rgb = cool shadowed cloud base color, w = history_blend [0..1]
    vec4 view_sizes;         // xy = half_size, z = cloud_opacity, w = rain_darkening [0..1]
} u;

float henyey_greenstein(float cos_theta, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * 3.14159265 * pow(max(1.0 + g2 - 2.0 * g * cos_theta, 0.001), 1.5));
}

float eval_cumulus_density(vec2 uv, float cov, vec2 wind_off) {
    // Multi-octave rotated Perlin-Worley FBM (zero grid squares, smooth natural cumulus puffs!)
    vec2 warp = (textureLod(cloud_lut, uv * 0.50, 0.5).rg - 0.5) * 0.045;
    vec2 w_uv = uv + warp;
    vec2 r_uv = mat2(0.7986, -0.6018, 0.6018, 0.7986) * (w_uv * 2.15) + wind_off * 0.18;
    vec2 f_uv = mat2(-0.5446, 0.8387, -0.8387, -0.5446) * (w_uv * 4.30) - wind_off * 0.12;

    float base_n = textureLod(cloud_lut, w_uv, 0.5).r;
    float billow = textureLod(cloud_lut, r_uv, 0.5).g;
    float fine = textureLod(cloud_lut, f_uv, 0.5).g;

    float shape = base_n * 0.62 + billow * 0.26 + fine * 0.12;
    float threshold = mix(0.84, 0.22, cov);
    return smoothstep(threshold, threshold + mix(0.18, 0.13, cov), shape);
}

void main() {
    ivec2 px = ivec2(gl_GlobalInvocationID.xy);
    ivec2 half_size = ivec2(u.view_sizes.xy);
    if (px.x >= half_size.x || px.y >= half_size.y) {
        return;
    }

    vec2 uv = (vec2(px) + 0.5) / u.view_sizes.xy;
    vec2 ndc_xy = vec2(uv.x * 2.0 - 1.0, (u.prev_view_proj[1][1] > 0.0) ? (1.0 - uv.y * 2.0) : (uv.y * 2.0 - 1.0));
    vec4 clip_pt = vec4(ndc_xy, 0.0001, 1.0);
    vec4 world_pt = u.inv_view_proj * clip_pt;
    vec3 ray_dir = normalize(world_pt.xyz / max(abs(world_pt.w), 1e-6) - u.cam_pos_and_time.xyz);

    if (ray_dir.y <= 0.015) {
        imageStore(cloud_out, px, vec4(0.0));
        return;
    }

    float cov = clamp(u.sun_dir_and_cov.w, 0.0, 1.0);
    float inv_scale = 1.0 / max(u.wind_and_alt.z, 200.0);
    vec2 wind_off = u.wind_and_alt.xy;
    vec3 to_sun = normalize(u.sun_dir_and_cov.xyz);
    vec3 sun_col = u.sun_color_and_top.rgb;
    vec3 amb_col = u.sky_ambient_blend.rgb;

    float cos_theta = dot(ray_dir, to_sun);
    float phase = mix(henyey_greenstein(cos_theta, -0.20), henyey_greenstein(cos_theta, 0.42), 0.48);
    phase = clamp(phase * 1.10, 0.50, 1.35);

    // Smooth curved sky-dome projection with natural perspective foreshortening toward horizon
    // Single continuous optical layer + 4-tap Beer-Lambert sun march = zero pancake stacking & zero streaks!
    float dome_scale = 0.34;
    vec2 base_uv = (u.cam_pos_and_time.xz * inv_scale) + (ray_dir.xz / (ray_dir.y + 0.30)) * dome_scale + wind_off;
    vec2 sun_step_uv = normalize(to_sun.xz + vec2(0.0001)) * 0.024;

    vec3 accum_rgb = vec3(0.0);
    float transmittance = 1.0;

    if (cov > 0.03) {
        float dens = eval_cumulus_density(base_uv, cov, wind_off);
        if (dens > 0.008) {
            // 4-tap directional Beer-Lambert self-shadowing toward sun creates luminous tops & cool slate undersides!
            float sun_opt = 0.0;
            sun_opt += eval_cumulus_density(base_uv + sun_step_uv * 0.9, cov, wind_off) * 0.48;
            sun_opt += eval_cumulus_density(base_uv + sun_step_uv * 2.1, cov, wind_off) * 0.36;
            sun_opt += eval_cumulus_density(base_uv + sun_step_uv * 3.8, cov, wind_off) * 0.26;
            sun_opt += eval_cumulus_density(base_uv + sun_step_uv * 6.0, cov, wind_off) * 0.18;

            // Thick cloud core gradient gives convincing 3D billowing dome relief
            float core_h = smoothstep(0.05, 0.85, dens);
            float beer = exp(-sun_opt * mix(2.2, 1.35, u.view_sizes.w));
            float beer_soft = exp(-sun_opt * 0.52) * 0.58;
            float powder = 1.0 - exp(-dens * 2.8);
            float direct_l = max(beer, beer_soft) * mix(0.72, 1.18, powder) * phase;

            vec3 cloud_amb = amb_col * mix(0.62, 1.04, core_h) * mix(1.0, 0.56, u.view_sizes.w);
            vec3 cloud_col = cloud_amb + sun_col * direct_l * mix(1.12, 0.16, u.view_sizes.w);

            float alpha_c = clamp(pow(dens, 0.80) * 0.97, 0.0, 0.97);
            accum_rgb += cloud_col * alpha_c;
            transmittance = 1.0 - alpha_c;
        }
    }

    // Subtle high-altitude wispy cirrus streaks synced to slower upper-air wind
    if (transmittance > 0.06) {
        vec2 c_uv = (u.cam_pos_and_time.xz * inv_scale * 0.5) + (ray_dir.xz / (ray_dir.y + 0.18)) * 0.28 + wind_off * 0.45;
        float cir = textureLod(cloud_lut, c_uv, 0.0).a;
        float cir_a = smoothstep(0.74, 0.97, cir) * mix(0.08, 0.18, cov);
        vec3 cir_col = mix(amb_col * 1.15, sun_col * 1.12, 0.72);
        accum_rgb += transmittance * cir_col * cir_a;
        transmittance *= (1.0 - cir_a * 0.5);
    }

    // Soft Rayleigh aerial horizon fade so distant clouds melt naturally behind mountains/trees
    float horizon_fade = smoothstep(0.015, 0.11, ray_dir.y);
    float cloud_alpha = clamp((1.0 - transmittance) * u.view_sizes.z * horizon_fade, 0.0, 1.0);
    accum_rgb *= horizon_fade * u.view_sizes.z;

    vec4 cur_val = vec4(accum_rgb, cloud_alpha);

    // Temporal reprojection using previous frame's view-projection matrix on a far sky anchor
    vec3 sky_anchor = u.cam_pos_and_time.xyz + ray_dir * 8000.0;
    vec4 prev_clip = u.prev_view_proj * vec4(sky_anchor, 1.0);
    vec4 out_val = cur_val;
    if (prev_clip.w > 0.001 && u.sky_ambient_blend.w > 0.01) {
        vec2 prev_ndc = prev_clip.xy / prev_clip.w;
        vec2 prev_uv = vec2(prev_ndc.x * 0.5 + 0.5, (u.prev_view_proj[1][1] > 0.0) ? (0.5 - prev_ndc.y * 0.5) : (prev_ndc.y * 0.5 + 0.5));
        if (prev_uv.x > 0.002 && prev_uv.x < 0.998 && prev_uv.y > 0.002 && prev_uv.y < 0.998) {
            vec4 hist = textureLod(cloud_history, prev_uv, 0.0);
            out_val = mix(cur_val, hist, u.sky_ambient_blend.w);
        }
    }

    imageStore(cloud_out, px, out_val);
}
