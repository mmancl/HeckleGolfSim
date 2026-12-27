#version 450

// ============================================================================
// Phase 5.2 — Local Turf Depression Stamp (256x256 R16F, 2m x 2m around ball)
// Writes physical spherical ball compression footprint + pressed rim collar
// scaled by turf cut height. Zero CPU texture uploads per frame.
// ============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(r16f, set = 0, binding = 0) uniform image2D depression_tex;

layout(set = 0, binding = 1, std140) uniform StampParams {
    vec4 ball_info;     // xyz = ball center world pos, w = ball radius (0.021335)
    vec4 stamp_params;  // x = world size (2.0m), y = cut_height_m, z = active (0/1), w = clear_mode (0=decay, 1=reset)
    vec4 cam_info;      // xyz = camera world pos, w = club_sole_active (0/1)
    vec4 club_dir;      // xyz = aim/swing forward dir XZ, w = lie_depth_scale
} u;

void main() {
    ivec2 px = ivec2(gl_GlobalInvocationID.xy);
    ivec2 sz = imageSize(depression_tex);
    if (px.x >= sz.x || px.y >= sz.y) {
        return;
    }

    vec2 uv = (vec2(px) + 0.5) / vec2(sz);
    float half_w = u.stamp_params.x * 0.5;
    vec2 local_xz = (uv - 0.5) * u.stamp_params.x;
    float d = length(local_xz);

    float prev_val = (u.stamp_params.w > 0.5) ? 0.0 : imageLoad(depression_tex, px).r;
    float out_dep = prev_val * 0.96;

    if (u.stamp_params.z > 0.5) {
        float br = max(u.ball_info.w, 0.021);
        float cut_h = max(u.stamp_params.y, 0.008);
        float lie_scale = clamp(u.club_dir.w, 0.35, 1.5);

        // Core physical ball footprint (tight depression directly under ball sphere)
        float core_r = br * mix(1.45, 2.55, clamp((cut_h - 0.012) / 0.10, 0.0, 1.0));
        float rim_r = br * mix(2.4, 5.2, clamp((cut_h - 0.012) / 0.10, 0.0, 1.0));

        float core = 1.0 - smoothstep(br * 0.35, core_r, d);
        float outer = 1.0 - smoothstep(core_r * 0.85, rim_r, d);
        float dep = clamp((core * 0.95 + outer * 0.38) * lie_scale, 0.0, 1.0);

        // Subtle club-sole brush groove slightly behind ball along aim vector
        if (u.cam_info.w > 0.5) {
            vec2 fwd = normalize(u.club_dir.xz + vec2(1e-5, 0.0));
            vec2 right = vec2(-fwd.y, fwd.x);
            float along = dot(local_xz, fwd);
            float across = abs(dot(local_xz, right));
            if (along < -br * 0.6 && along > -0.14 && across < 0.055) {
                float sole = (1.0 - smoothstep(0.025, 0.055, across)) * (1.0 - smoothstep(0.06, 0.14, -along));
                dep = max(dep, sole * 0.42);
            }
        }

        // Smooth border fade to zero at stamp edge so zero square clipping ever shows
        float edge_fade = 1.0 - smoothstep(half_w * 0.72, half_w * 0.96, max(abs(local_xz.x), abs(local_xz.y)));
        out_dep = max(out_dep, dep * edge_fade);
    }

    imageStore(depression_tex, px, vec4(clamp(out_dep, 0.0, 1.0), 0.0, 0.0, 0.0));
}
