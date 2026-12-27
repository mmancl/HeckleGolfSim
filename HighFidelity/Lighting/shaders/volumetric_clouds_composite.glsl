#version 450

// ============================================================================
// Phase 4.3 — Sky-Only Volumetric Cloud Upsample & Composite Pass
//   Blends the half-res temporally reprojected cloud buffer strictly behind
//   opaque scene geometry (Reverse-Z sky pixels: raw_depth <= 0.00001).
// ============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(rgba16f, set = 0, binding = 0) uniform image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(set = 0, binding = 2) uniform sampler2D cloud_tex;

layout(push_constant, std430) uniform CompositeParams {
    vec2 full_size;
    float blend_strength;
    float pad0;
} p;

void main() {
    ivec2 px = ivec2(gl_GlobalInvocationID.xy);
    ivec2 full_sz = ivec2(p.full_size);
    if (px.x >= full_sz.x || px.y >= full_sz.y) {
        return;
    }

    vec2 uv = (vec2(px) + 0.5) / p.full_size;
    float raw_d = textureLod(depth_tex, uv, 0.0).r;
    // Reverse-Z: only composite onto sky / far plane pixels (zero bleed onto trees/terrain!)
    if (raw_d > 0.00001) {
        return;
    }

    vec4 cloud = textureLod(cloud_tex, uv, 0.0);
    float a = clamp(cloud.a * p.blend_strength, 0.0, 1.0);
    if (a <= 0.002) {
        return;
    }

    vec4 bg = imageLoad(color_image, px);
    // Soft premultiplied over blend preserving bright sunlit cloud highlights over HDR sky
    vec3 out_rgb = bg.rgb * (1.0 - a) + cloud.rgb * p.blend_strength;
    imageStore(color_image, px, vec4(out_rgb, bg.a));
}
