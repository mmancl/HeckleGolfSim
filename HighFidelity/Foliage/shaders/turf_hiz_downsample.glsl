#version 450

// ============================================================================
// Phase 5.1 — Conservative Reverse-Z Hi-Z Occlusion Pyramid Generator
// Writes minimum raw depth (farthest surface inside each texel block) from
// Godot's resolved Reverse-Z depth buffer into an R32F mip chain.
// ============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D src_depth_tex;
layout(r32f, set = 0, binding = 1) uniform writeonly image2D dst_depth_img;

layout(push_constant, std430) uniform HiZPush {
    vec2 dst_size;
    vec2 src_size;
    int is_first_mip;
    int _pad0;
    int _pad1;
    int _pad2;
} pc;

void main() {
    ivec2 px = ivec2(gl_GlobalInvocationID.xy);
    ivec2 out_sz = ivec2(pc.dst_size);
    if (px.x >= out_sz.x || px.y >= out_sz.y) {
        return;
    }

    vec2 uv_min = vec2(px) / pc.dst_size;
    vec2 uv_max = (vec2(px) + 1.0) / pc.dst_size;
    vec2 src_step = 1.0 / max(pc.src_size, vec2(1.0));

    // Conservative Reverse-Z min-depth (sky=0.0, near=1.0).
    // Sample a 2x2 or 4x4 footprint so thin occluder gaps never hide grass wrongly.
    float min_d = 1.0;
    if (pc.is_first_mip != 0) {
        vec2 span = uv_max - uv_min;
        for (int iy = 0; iy < 3; iy++) {
            for (int ix = 0; ix < 3; ix++) {
                vec2 suv = clamp(uv_min + span * ((vec2(ix, iy) + 0.5) / 3.0), src_step, 1.0 - src_step);
                float d = textureLod(src_depth_tex, suv, 0.0).r;
                min_d = min(min_d, d);
            }
        }
    } else {
        vec2 base = (vec2(px) * 2.0 + 0.5) / max(pc.src_size, vec2(1.0));
        float d0 = textureLod(src_depth_tex, clamp(base, src_step, 1.0 - src_step), 0.0).r;
        float d1 = textureLod(src_depth_tex, clamp(base + vec2(src_step.x, 0.0), src_step, 1.0 - src_step), 0.0).r;
        float d2 = textureLod(src_depth_tex, clamp(base + vec2(0.0, src_step.y), src_step, 1.0 - src_step), 0.0).r;
        float d3 = textureLod(src_depth_tex, clamp(base + src_step, src_step, 1.0 - src_step), 0.0).r;
        min_d = min(min(d0, d1), min(d2, d3));
    }

    imageStore(dst_depth_img, px, vec4(min_d, 0.0, 0.0, 0.0));
}
