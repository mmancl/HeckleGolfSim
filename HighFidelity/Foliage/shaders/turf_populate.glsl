#version 450

// ============================================================================
// Phase 5.1 + 5.2 — GPU Compute Multi-Cut 3D Turf Populator
// Dispatched across world-snapped spatial tiles for 3 seamless indirect LODs
// (plus ultra-dense ball-lie hero ring) writing directly into Godot 4.7
// RenderingServer MultiMesh GPU instance & VkDrawIndexedIndirectCommand buffers.
//
// Features:
//   - All turf cuts: Tee (8mm), Fairway (12mm), Collar (18mm),
//     First-Cut (45mm), Intermediate Rough (95mm), Deep Fescue (350-650mm)
//   - Putting greens stay ultra-tight 3mm PBR (zero tall 3D blades)
//   - Strict zero-spawn SDF mask for bunkers, cart paths, roads & water
//   - Mower-Lay RG8 direction field lean matching terrain_splat_ultra.gdshader
//   - GPU frustum culling + conservative Reverse-Z Hi-Z occlusion culling
//   - 256x256 R16F local ball-lie depression stamp + sphere clearance
//   - Camera-facing sightline parting cone (always keeps >= 55-65% of ball clear!)
// ============================================================================

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

struct MultiMeshInstance {
    vec4 r0;      // basis row 0 + origin.x
    vec4 r1;      // basis row 1 + origin.y
    vec4 r2;      // basis row 2 + origin.z
    vec4 custom;  // x = cut_type (0..5), y = seed (0..1), z = height_norm/dryness, w = part_or_depress
};

struct DrawIndexedIndirectCmd {
    uint index_count;
    uint instance_count;
    uint first_index;
    int vertex_offset;
    uint first_instance;
};

layout(set = 0, binding = 0, std430) writeonly buffer InstanceBuf {
    MultiMeshInstance instances[];
} out_inst;

layout(set = 0, binding = 1, std430) buffer CmdBuf {
    DrawIndexedIndirectCmd cmd;
} out_cmd;

layout(set = 0, binding = 2, std140) uniform TurfParams {
    mat4 view_proj;
    mat4 prev_view_proj;
    vec4 frustum_planes[6];   // normalized planes pointing INWARD (dot(n,p)+d >= 0 inside)
    vec4 cam_pos_dist;        // xyz = cam pos, w = time_sec
    vec4 ball_pos_rad;        // xyz = resting ball center, w = radius (0 if inactive)
    vec4 terrain_bounds;      // minX, minZ, sizeX, sizeZ
    vec4 height_bounds;       // minX, minZ, sizeX, sizeZ
    vec4 sdf_clip_bounds;     // minX, minZ, sizeX, sizeZ
    vec4 mower_bounds;        // minX, minZ, sizeX, sizeZ
    vec4 grid_info;           // x = originX, y = originZ, z = spacing_m, w = cells_per_axis
    vec4 lod_info;            // x = lod_id (0=ball_hero, 1=lod0_inner, 2=lod0, 3=lod1, 4=lod2), y = min_dist, z = max_dist, w = max_instances
    vec4 flags0;              // x = has_height, y = has_sdf, z = has_sdf_clip, w = has_mower
    vec4 flags1;              // x = has_ultra_rough, y = has_splat, z = has_hiz, w = fescue_enabled
    vec4 wind_info;           // xy = wind_dir, z = wind_speed, w = wind_strength
    vec4 extra_info;          // x = stamp_world_size (2.0m), y = density_scale (0.25..1.0), z = min_y_fallback, w = has_excl_mask
    vec4 divot_zones[4];      // xyz = active divot scar center, w = clear radius_m (0=inactive)
    vec4 flight_params;       // x = lod0_flight_fade, y = lod1_alt_fade, z = is_ball_flying, w = cam_agl_m
    vec4 biome_params;        // x = desert_biome_weight (0..1), y..w reserved
} u;

layout(set = 0, binding = 3) uniform sampler2D height_tex;
layout(set = 0, binding = 4) uniform sampler2D sdf_a_tex;
layout(set = 0, binding = 5) uniform sampler2D sdf_b_tex;
layout(set = 0, binding = 6) uniform sampler2D sdf_clip_a_tex;
layout(set = 0, binding = 7) uniform sampler2D sdf_clip_b_tex;
layout(set = 0, binding = 8) uniform sampler2D mower_lay_tex;
layout(set = 0, binding = 9) uniform sampler2D ultra_rough_tex;
layout(set = 0, binding = 10) uniform sampler2D splat_tex;
layout(set = 0, binding = 11) uniform sampler2D depression_tex;
layout(set = 0, binding = 12) uniform sampler2D prev_hiz_tex;
layout(set = 0, binding = 13) uniform sampler2D exclusion_mask_tex;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float sample_ground_y(vec2 xz) {
    if (u.flags0.x > 0.5 && u.height_bounds.z > 1.0 && u.height_bounds.w > 1.0) {
        vec2 huv = (xz - u.height_bounds.xy) / u.height_bounds.zw;
        if (huv.x >= 0.0 && huv.x <= 1.0 && huv.y >= 0.0 && huv.y <= 1.0) {
            return textureLod(height_tex, huv, 0.0).r;
        }
    }
    return u.extra_info.z;
}

vec3 sample_ground_normal(vec2 xz, float eps) {
    float h_l = sample_ground_y(xz - vec2(eps, 0.0));
    float h_r = sample_ground_y(xz + vec2(eps, 0.0));
    float h_d = sample_ground_y(xz - vec2(0.0, eps));
    float h_u = sample_ground_y(xz + vec2(0.0, eps));
    return normalize(vec3(h_l - h_r, 2.0 * eps, h_d - h_u));
}

bool sphere_in_frustum(vec3 center, float radius) {
    for (int i = 0; i < 6; i++) {
        vec4 pl = u.frustum_planes[i];
        if (dot(pl.xyz, center) + pl.w < -radius) {
            return false;
        }
    }
    return true;
}

bool is_hiz_occluded(vec3 center, float radius) {
    if (u.flags1.z < 0.5) {
        return false;
    }
    // Check top of bounding sphere against previous-frame conservative min-depth pyramid
    vec4 clip = u.prev_view_proj * vec4(center + vec3(0.0, radius, 0.0), 1.0);
    if (clip.w <= 0.1) {
        return false;
    }
    vec3 ndc = clip.xyz / clip.w;
    if (abs(ndc.x) > 0.99 || abs(ndc.y) > 0.99 || ndc.z <= 0.0 || ndc.z >= 1.0) {
        return false;
    }
    vec2 uv = vec2(ndc.x * 0.5 + 0.5, (u.prev_view_proj[1][1] > 0.0) ? (0.5 - ndc.y * 0.5) : (ndc.y * 0.5 + 0.5));
    // Sample mip 2 (coarse conservative region) to avoid popping behind thin branches/flags
    float occluder_d = textureLod(prev_hiz_tex, uv, 2.0).r;
    // Reverse-Z: smaller ndc.z is farther away. Only cull if decisively behind solid occluder!
    return (occluder_d > 0.0005) && (ndc.z + 0.008 < occluder_d);
}

mat3 align_to_normal_and_yaw(vec3 up_n, float yaw, vec3 lean_dir, float lean_amt) {
    vec3 ref_x = vec3(cos(yaw), 0.0, sin(yaw));
    vec3 right = normalize(ref_x - up_n * dot(ref_x, up_n));
    vec3 fwd = cross(right, up_n);
    vec3 tilted_up = normalize(up_n + lean_dir * lean_amt);
    vec3 t_right = normalize(right - tilted_up * dot(right, tilted_up));
    vec3 t_fwd = cross(t_right, tilted_up);
    return mat3(t_right, tilted_up, t_fwd);
}

void main() {
    uint gx = gl_GlobalInvocationID.x;
    uint gy = gl_GlobalInvocationID.y;
    uint grid_n = uint(u.grid_info.w);
    if (gx >= grid_n || gy >= grid_n) {
        return;
    }

    int lod_id = int(u.lod_info.x + 0.5);
    float spacing = u.grid_info.z;

    // Exact INTEGER world-cell snapping!
    // Guarantees EVERY grass blade keeps the exact same (wxz, rnd) bit-for-bit across frames
    // even during 150 mph ball follow-cam flight & hole flyovers (ZERO teleporting/flicker!).
    vec2 cell_idx = vec2(float(gx), float(gy));
    vec2 base_xz = u.grid_info.xy + cell_idx * spacing;
    vec2 world_cell = floor(base_xz / max(spacing, 0.005) + 0.5);
    vec2 j = hash22(world_cell);
    vec2 wxz = world_cell * spacing + (j - 0.5) * spacing * 0.90;
    float rnd = hash21(world_cell + vec2(17.13, 53.71));

    // Distance gate & smooth ring crossfade (NO hard density ring line!)
    float cam_dist = length(wxz - u.cam_pos_dist.xz);
    float min_d = u.lod_info.y;
    float max_d = u.lod_info.z;
    if (cam_dist > max_d + 1.5) {
        return;
    }

    float ball_active = (u.ball_pos_rad.w > 0.005) ? 1.0 : 0.0;
    float ball_dist_xz = (ball_active > 0.5) ? length(wxz - u.ball_pos_rad.xz) : 9999.0;

    float lod0_fade = clamp(u.flight_params.x, 0.0, 1.0);
    float lod1_fade = clamp(u.flight_params.y, 0.0, 1.0);

    // Tight hero ball-lie patch (0 .. 0.52m) — zero wide mowed ring around the ball in rough!
    if (lod_id == 0) {
        if (ball_active < 0.5 || lod0_fade <= 0.02 || ball_dist_xz > 0.52) {
            return;
        }
        float hero_fade = 1.0 - smoothstep(0.22, 0.52, ball_dist_xz);
        if (rnd > hero_fade) {
            return;
        }
    } else if (lod_id == 1) {
        // LOD0 inner [0 .. 6.2m] around camera (suppressed smoothly during flight/flyover!)
        if (lod0_fade <= 0.02) {
            return;
        }
        if (ball_active > 0.5 && ball_dist_xz < 0.50) {
            float keep_in = smoothstep(0.18, 0.50, ball_dist_xz);
            if (rnd > keep_in) {
                return;
            }
        }
        float inner_fade = 1.0 - smoothstep(4.2, 6.2, cam_dist);
        if (rnd > inner_fade) {
            return;
        }
    } else if (lod_id == 2) {
        // LOD0 [4.0 .. 26.0m] (suppressed smoothly during flight/flyover!)
        if (lod0_fade <= 0.02) {
            return;
        }
        if (ball_active > 0.5 && ball_dist_xz < 0.45) {
            return;
        }
        if (cam_dist < 4.0) {
            return;
        }
        float near_in = smoothstep(3.8, 5.8, cam_dist);
        float far_out = 1.0 - smoothstep(18.5, 26.0, cam_dist);
        if (rnd > near_in * far_out) {
            return;
        }
    } else if (lod_id == 3) {
        // LOD1 [0..110m during flight, 16..110m at rest]: wide smooth height taper!
        if (lod1_fade <= 0.02 || cam_dist > 110.0) {
            return;
        }
        if (lod0_fade > 0.85 && cam_dist < 16.0) {
            return;
        }
    } else {
        // LOD2 [56 .. 325m] (~355 yds): dense interlocking meadow clusters!
        if (cam_dist < 56.0 || cam_dist > 325.0) {
            return;
        }
    }

    // Density scaling control (never cull hero ball-lie patch so readability stays exact!)
    float d_scale = clamp(u.extra_info.y, 0.25, 1.0);
    if (lod_id >= 2 && hash21(wxz * 3.17 + vec2(lod_id * 7.1, 2.3)) > d_scale) {
        return;
    }

    // Sample Agronomy SDF (exact Phase 1 encoding matching terrain_splat_ultra.gdshader!)
    float sdf_green_m = -10.0;
    float sdf_fairway_m = -10.0;
    float sdf_bunk_m = -10.0;
    float sdf_mulch_m = -10.0;
    float sdf_path_m = -10.0;
    float sdf_water_m = -10.0;
    float sdf_tee_m = -10.0;
    float sdf_fescue_tier = 0.0;

    vec2 tuv = clamp((wxz - u.terrain_bounds.xy) / max(u.terrain_bounds.zw, vec2(1.0)), vec2(0.0), vec2(1.0));

    if (u.flags0.y > 0.5) {
        vec4 sa = textureLod(sdf_a_tex, tuv, 0.0);
        vec4 sb = textureLod(sdf_b_tex, tuv, 0.0);
        if (u.flags0.z > 0.5) {
            vec2 cuv = (wxz - u.sdf_clip_bounds.xy) / max(u.sdf_clip_bounds.zw, vec2(1.0));
            if (cuv.x > 0.01 && cuv.x < 0.99 && cuv.y > 0.01 && cuv.y < 0.99) {
                float cw = smoothstep(0.01, 0.06, min(min(cuv.x, 1.0 - cuv.x), min(cuv.y, 1.0 - cuv.y)));
                sa = mix(sa, textureLod(sdf_clip_a_tex, cuv, 0.0), cw);
                sb = mix(sb, textureLod(sdf_clip_b_tex, cuv, 0.0), cw);
            }
        }
        sdf_green_m   = (sa.r - 0.5) * 12.0;
        sdf_fairway_m = (sa.g - 0.5) * 12.0;
        sdf_bunk_m    = (sa.b - 0.5) * 8.0;
        sdf_mulch_m   = (sa.a - 0.5) * 8.0;
        sdf_path_m    = (sb.r - 0.5) * 8.0;
        sdf_water_m   = (sb.g - 0.5) * 12.0;
        sdf_tee_m     = (sb.b - 0.5) * 8.0;
        sdf_fescue_tier = sb.a;
    } else if (u.flags1.y > 0.5) {
        vec4 sp = textureLod(splat_tex, tuv, 0.0);
        if (sp.r > 0.45) sdf_green_m = 1.0;
        if (sp.g > 0.55) sdf_fairway_m = 1.0;
        if (sp.b > 0.42) sdf_bunk_m = 1.0;
        if (sp.a > 0.35) sdf_mulch_m = 1.0;
    }

    // STRICT ZERO-SPAWN MASKS: Bunkers, cart paths, paved roads, water & putting green interior!
    // Never let stale pre-baked SDF cart paths punch bald strips inside cleared tee boxes (live excl_mask handles real cartpath meshes).
    bool sdf_path_hit = (sdf_path_m > -0.22) && (sdf_tee_m < -0.25);
    if (sdf_bunk_m > -0.18 || sdf_path_hit || sdf_water_m > -0.28 || sdf_green_m > -0.04) {
        return;
    }
    if (u.extra_info.w > 0.5) {
        float excl = textureLod(exclusion_mask_tex, tuv, 0.0).r;
        if (excl > 0.35) {
            return;
        }
    }
    if (u.flags1.y > 0.5) {
        vec4 sp_chk = textureLod(splat_tex, tuv, 0.0);
        // Secondary safety guard against sand (b) or green (r) outside clipmap
        if (sp_chk.b > 0.28 || sp_chk.r > 0.52) {
            return;
        }
    }
    // Keep fresh torn-turf divot scars clear of intersecting 3D grass blades!
    for (int di = 0; di < 4; di++) {
        if (u.divot_zones[di].w > 0.01) {
            if (length(wxz - u.divot_zones[di].xz) < u.divot_zones[di].w) {
                return;
            }
        }
    }

    float canopy_ao = 0.0;
    float ur_med = 0.0;
    float ur_fescue = 0.0;
    if (u.flags1.x > 0.5) {
        vec3 ur = textureLod(ultra_rough_tex, tuv, 0.0).rgb;
        ur_med = ur.r;
        ur_fescue = ur.g;
        canopy_ao = ur.b;
    }

    // Softly thin grass inside heavy pine-straw mulch (keep natural blades near feathered tree bases!)
    if (sdf_mulch_m > 0.65 && rnd > 0.35) {
        return;
    }
    if (canopy_ao > 0.68) {
        float duff_kill = smoothstep(0.68, 0.94, canopy_ao) * 0.88;
        if (rnd < duff_kill) {
            return;
        }
    }

    // Progressive real-world golf rough hierarchy (smooth fairway -> short rough -> deep OB rough!):
    //   * Tee (0) & Fairway (1): smooth mowed PBR (>2.15m); ultra-short 8-12mm up close (<2.15m)
    //   * Collar (2): 18mm rim framing green
    //   * First-Cut (3, 0..2.5m off mown edge): neat low 26-44mm short rough (NO aggressive cliff!)
    //   * Playable Short Rough (4, 2.5..8.5m off mown edge): trimmed 44-82mm playable rough
    //   * Deep Rough / Native Fescue (5, 8.5..14m+ off ALL mown surfaces near OB lines):
    //       ramps smoothly 82mm -> 380mm (never right beside the fairway or bunker!)
    float cut_type = 4.0;
    float blade_h = 0.065;
    float blade_w = 1.0;
    float dryness = 0.0;

    float fescue_w = max(sdf_fescue_tier, ur_fescue);
    bool allow_fescue = (u.flags1.w > 0.5);
    bool is_desert = (u.biome_params.x > 0.5);
    // Distance outside fairway/green/tee (full ±6m SDF range on fairway/green; clamp tee at ±4m)
    float dist_mown = -max(sdf_fairway_m, max(sdf_green_m, sdf_tee_m));
    bool near_tee_or_bunker = (sdf_tee_m > -2.8 || sdf_bunk_m > -2.8);
    // Deep rough ONLY past ~8-12m off ALL mown surfaces (near OB lines!)
    float deep_zone_t = smoothstep(0.32, 0.92, sdf_fescue_tier);
    float beyond_5m = smoothstep(4.6, 5.9, dist_mown);
    float deep_elig = near_tee_or_bunker ? 0.0 : (beyond_5m * deep_zone_t * max(smoothstep(0.08, 0.72, ur_fescue), smoothstep(0.58, 0.95, sdf_fescue_tier)));

    if (sdf_tee_m > -0.02) {
        // Tee box (8mm)
        cut_type = 0.0;
        blade_h = 0.011 + rnd * 0.004;
        blade_w = 0.88;
    } else if (sdf_green_m > -0.58) {
        // Green Collar (18mm)
        cut_type = 2.0;
        blade_h = 0.020 + rnd * 0.007;
        blade_w = 0.94;
    } else if (sdf_fairway_m > -0.02) {
        // Fairway (12mm)
        cut_type = 1.0;
        blade_h = 0.015 + rnd * 0.006;
        blade_w = 0.92;
    } else if (is_desert) {
        // Desert courses: tight 1.25m manicured green first-cut around fairway/green/tee;
        // outer desert floor is sandy soil with only occasional sparse arid scrub wisps (~4% up close).
        if (dist_mown < 1.25 || sdf_tee_m > -1.35) {
            cut_type = 3.0;
            float t1 = clamp(min(dist_mown, 1.25) / 1.25, 0.0, 1.0);
            blade_h = mix(0.020, 0.042, t1) * mix(0.84, 1.16, rnd);
            blade_w = 0.96;
        } else {
            if (lod_id >= 4 || rnd > 0.04) {
                return;
            }
            cut_type = 5.0;
            dryness = 1.0;
            blade_h = mix(0.055, 0.145, rnd);
            blade_w = 1.10;
        }
    } else if (dist_mown < 2.5 || sdf_tee_m > -2.2 || sdf_bunk_m > -2.2) {
        // First-Cut / Trimmed apron around fairway, green, tee & bunker (22-46mm!)
        cut_type = 3.0;
        float t1 = clamp(min(dist_mown, near_tee_or_bunker ? 1.8 : 2.5) / 2.5, 0.0, 1.0);
        blade_h = mix(0.022, 0.048, t1) * mix(0.84, 1.16, rnd);
        blade_w = 0.98;
    } else if (allow_fescue && deep_elig > 0.22) {
        // Deep Native Fescue / OB Rough: ONLY well outside fairway (>= ~8-12m near OB lines!)
        cut_type = 5.0;
        float t_deep = clamp((deep_elig - 0.22) / 0.78, 0.0, 1.0);
        blade_h = mix(0.090, 0.34, t_deep * t_deep) * mix(0.78, 1.20, rnd);
        blade_w = 1.10;
        dryness = clamp(t_deep * 0.75, 0.0, 0.82);
    } else {
        // Playable Standard Short Rough (2.5m .. ~8-9m off fairway!): gradual 46 -> 88mm!
        cut_type = 4.0;
        float t_rgh = clamp((dist_mown - 2.5) / 3.5, 0.0, 1.0);
        float h_mix = clamp(t_rgh * 0.55 + ur_med * 0.45, 0.0, 1.0);
        blade_h = mix(0.046, 0.088, h_mix) * mix(0.82, 1.18, rnd);
        blade_w = 1.02;
        dryness = h_mix * 0.14;
    }

    // Smoothly taper blade height right up to bunker rims & cart paths so trimmed blades kiss the lip cleanly
    // (edge0 < edge1 per GLSL 450 smoothstep spec: -sdf_*_m is positive distance outside edge)
    blade_h *= mix(0.65, 1.0, smoothstep(0.18, 0.75, -sdf_bunk_m));
    blade_h *= mix(0.45, 1.0, smoothstep(0.22, 0.70, -sdf_path_m));

    // Smooth broadcast turf rule:
    //   * Tee (0) & Fairway (1): silky-smooth 4K anisotropic mowed PBR at player address,
    //     approaches, flyovers & ball flight (ZERO speckled pepper dots & ZERO dark egg
    //     around the ball!). Spawn ultra-fine 8-12mm 3D blades ONLY inside < 2.2m close-up!
    //   * Collar (2): subtle 18mm rim strictly inside < 16m so green borders look crisp.
    //   * First-Cut (3), Rough (4), Deep Fescue (5): lush 3D all the way to 320m (~350 yds)!
    if (cut_type < 1.5) {
        float close_fw_fade = 1.0 - smoothstep(0.95, 2.15, cam_dist);
        if (close_fw_fade <= 0.02) {
            return;
        }
        blade_h *= close_fw_fade;
    } else if (cut_type < 2.5) {
        if (cam_dist > 16.0) {
            return;
        }
        blade_h *= (1.0 - smoothstep(10.0, 16.0, cam_dist));
    }

    // Distance LOD scaling & zero-pop smooth height taper out to 325m (~355 yds!)
    if (lod_id <= 2) {
        blade_h *= lod0_fade;
        if (lod_id == 2) {
            blade_h *= mix(1.0, 0.85, smoothstep(18.0, 26.0, cam_dist));
        }
    } else if (lod_id == 3) {
        float l1_in = mix(1.0, smoothstep(16.0, 26.0, cam_dist), lod0_fade);
        float l1_out = 1.0 - smoothstep(70.0, 110.0, cam_dist);
        float l1_h = l1_in * l1_out * lod1_fade;
        if (l1_h <= 0.04) {
            return;
        }
        blade_w *= mix(1.35, 2.55, smoothstep(14.0, 102.0, cam_dist));
        blade_h *= l1_h * (cut_type >= 4.5 ? 1.06 : 1.0);
    } else if (lod_id == 4) {
        if (cut_type < 3.5) {
            return;
        }
        float l2_in = smoothstep(56.0, 92.0, cam_dist);
        float l2_out = 1.0 - smoothstep(225.0, 322.0, cam_dist);
        float l2_h = l2_in * l2_out;
        if (l2_h <= 0.04) {
            return;
        }
        blade_w *= mix(1.65, 2.55, smoothstep(60.0, 290.0, cam_dist));
        blade_h *= l2_h * 1.04;
    }

    // Exact ground elevation from GPU R32F heightmap + local ball-ground anchor blend
    float ground_y = sample_ground_y(wxz);
    if (ball_active > 0.5 && ball_dist_xz < 1.35) {
        float ball_gy = u.ball_pos_rad.y - u.ball_pos_rad.w;
        float anchor_w = 1.0 - smoothstep(0.30, 1.35, ball_dist_xz);
        // Smoothly lock blades right next to ball to exact physics ball-rest elevation!
        ground_y = mix(ground_y, ball_gy, anchor_w * 0.85);
    }

    vec3 world_pos = vec3(wxz.x, ground_y, wxz.y);

    // GPU Frustum Culling + Previous-Frame Conservative Hi-Z Occlusion Culling
    float bound_r = max(blade_h * 1.4, (lod_id == 4) ? 1.45 : 0.45);
    if (!sphere_in_frustum(world_pos + vec3(0.0, blade_h * 0.5, 0.0), bound_r)) {
        return;
    }
    if (lod_id >= 2 && is_hiz_occluded(world_pos, blade_h * 0.85)) {
        return;
    }

    vec3 g_normal = sample_ground_normal(wxz, (lod_id <= 2) ? 0.25 : 0.75);

    // Mower-lay lean matching terrain_splat_ultra.gdshader RG8 field!
    vec3 lean_dir = vec3(0.0, 0.0, 0.0);
    float lean_amt = 0.08 * (rnd - 0.3);
    if (u.flags0.w > 0.5 && cut_type < 2.5 && u.mower_bounds.z > 1.0) {
        vec2 muv = (wxz - u.mower_bounds.xy) / u.mower_bounds.zw;
        if (muv.x >= 0.0 && muv.x <= 1.0 && muv.y >= 0.0 && muv.y <= 1.0) {
            vec2 mrg = textureLod(mower_lay_tex, muv, 0.0).rg * 2.0 - 1.0;
            if (length(mrg) > 0.08) {
                lean_dir = normalize(vec3(mrg.x, 0.0, mrg.y));
                lean_amt = 0.28;
            }
        }
    }

    // Physical Ball-Lie Turf Compression + CRITICAL SIMULATOR READABILITY GUARDRAIL!
    float depress_val = 0.0;
    float part_factor = 0.0;
    if (ball_active > 0.5 && ball_dist_xz < 1.0) {
        float br = u.ball_pos_rad.w;
        vec2 d_uv = (wxz - u.ball_pos_rad.xz) / max(u.extra_info.x, 0.5) + 0.5;
        if (d_uv.x >= 0.0 && d_uv.x <= 1.0 && d_uv.y >= 0.0 && d_uv.y <= 1.0) {
            depress_val = textureLod(depression_tex, d_uv, 0.0).r;
        }

        // Prevent ANY blade from clipping inside the white dimpled golf ball sphere!
        vec2 from_ball = wxz - u.ball_pos_rad.xz;
        float dist_b = length(from_ball);
        vec2 radial = (dist_b > 0.0005) ? (from_ball / dist_b) : vec2(1.0, 0.0);

        // Inside direct ball contact zone: push radially outward & press low under ball
        if (dist_b < br + 0.048) {
            float push_out = smoothstep(br + 0.048, br * 0.2, dist_b);
            lean_dir = vec3(radial.x, 0.0, radial.y);
            lean_amt = max(lean_amt, push_out * (cut_type >= 2.5 ? 1.35 : 0.75));
            blade_h *= mix(1.0, (cut_type >= 2.5 ? 0.34 : 0.45), push_out);
            if (dist_b < br * 0.92) {
                // Directly under sphere: squash flat underneath ball bottom so zero clipping!
                blade_h = min(blade_h, 0.006);
                lean_amt = 1.65;
            }
        }

        // Radial collar bend around resting ball in rough/deep rough (looks nestled realistically!)
        if (cut_type >= 2.8 && depress_val > 0.02) {
            vec3 rad3 = vec3(radial.x, 0.0, radial.y);
            lean_dir = normalize(mix(lean_dir, rad3, clamp(depress_val * 0.85, 0.0, 1.0)) + vec3(0.0, 1e-5, 0.0));
            lean_amt = max(lean_amt, depress_val * 0.92);
        }

        // CAMERA-FACING SIGHTLINE PARTING CONE (Fixes Infinite Tees 6:33 buried invisible ball!)
        if (cut_type >= 2.5 && dist_b > br * 0.45 && dist_b < 0.72) {
            vec2 to_cam = normalize(u.cam_pos_dist.xz - u.ball_pos_rad.xz + vec2(1e-5, 0.0));
            float viewer_align = dot(radial, to_cam);
            if (viewer_align > 0.25) {
                float cone = smoothstep(0.25, 0.72, viewer_align);
                float near_b = 1.0 - smoothstep(0.18, 0.72, dist_b);
                part_factor = cone * near_b;
                // Keep viewer-side corridor strictly below the ball's upper 65% so ball NEVER vanishes in deep rough/fescue!
                float max_clear_h = mix(blade_h, 0.018 + dist_b * 0.22, part_factor);
                blade_h = min(blade_h, max_clear_h);
                // Part blades sideways left/right away from exact camera-to-ball ray
                vec2 side = vec2(-to_cam.y, to_cam.x);
                float sgn = (dot(radial, side) >= 0.0) ? 1.0 : -1.0;
                lean_dir = normalize(vec3(side.x * sgn + radial.x * 0.35, 0.0, side.y * sgn + radial.y * 0.35));
                lean_amt = max(lean_amt, part_factor * 1.15);
            }
        }
    }

    // Extra subtle depression compression from stamp for soft rough
    if (depress_val > 0.05 && cut_type < 2.5) {
        blade_h *= mix(1.0, 0.62, depress_val);
    }

    // Allocate compact output slot atomically inside the VkDrawIndexedIndirectCommand buffer!
    uint max_inst = uint(u.lod_info.w);
    if (out_cmd.cmd.instance_count >= max_inst) {
        return;
    }
    uint out_idx = atomicAdd(out_cmd.cmd.instance_count, 1u);
    if (out_idx >= max_inst) {
        return;
    }

    float yaw = hash21(world_cell * 1.37 + vec2(3.1, 9.7)) * 6.2831853;
    mat3 rot = align_to_normal_and_yaw(g_normal, yaw, lean_dir, lean_amt);

    float sx = blade_w * mix(0.86, 1.16, rnd);
    float sy = blade_h;
    float sz = blade_w * mix(0.86, 1.16, rnd);

    vec3 bx = rot[0] * sx;
    vec3 by = rot[1] * sy;
    vec3 bz = rot[2] * sz;

    // Godot 4 MultiMesh TRANSFORM_3D row-major layout (3x4 affine matrix) + custom vec4
    out_inst.instances[out_idx].r0 = vec4(bx.x, by.x, bz.x, world_pos.x);
    out_inst.instances[out_idx].r1 = vec4(bx.y, by.y, bz.y, world_pos.y - 0.002);
    out_inst.instances[out_idx].r2 = vec4(bx.z, by.z, bz.z, world_pos.z);
    out_inst.instances[out_idx].custom = vec4(cut_type, rnd, dryness, clamp(depress_val + part_factor * 0.5, 0.0, 1.0));
}
