#!/usr/bin/env python3
"""Hyperreal v4 — True 3D Botanical Twig-Cluster PBR Atlas Baker (Blender 4.5 LTS).

Models genuine 3D twigs, woody stems, radiating needle fascicles / serrated leaves,
and hanging cones, then orthographically bakes crisp 2048x2048 RGBA PBR texture sets:
  - albedo.png      (sRGB base color + 32px RGB alpha-bleed dilation, zero white halos)
  - normal.png      (OpenGL tangent-space normal map from true 3D needle/leaf geometry)
  - roughness.png   (matte woody stems vs slightly waxy upper needle/leaf cuticles)
  - thickness.png   (thin-leaf SSS transmission: bright on leaf blades, dark on stems/cones)
  - ao.png          (ray-traced intra-cluster ambient occlusion)

Outputs directly into UltraAssets/trees_v4/textures_v4/<atlas_name>/ (shared across LODs!).
Leaves UltraAssets/trees/ (Classic v3) 100% untouched.

Usage:
  blender --background --python scripts/tools/blender/bake_twig_atlas.py -- --out UltraAssets/trees_v4/textures_v4
"""
import argparse
import math
import os
import random
import sys
import numpy as np

import bpy
import bmesh
from mathutils import Vector, Matrix, Euler


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    p = argparse.ArgumentParser()
    p.add_argument("--out", default="UltraAssets/trees_v4/textures_v4")
    p.add_argument("--res", type=int, default=2048)
    p.add_argument("--only", default="")
    return p.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_emit_mat(name, color_rgba):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    emit.inputs["Color"].default_value = color_rgba
    emit.inputs["Strength"].default_value = 1.0
    nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
    return mat


def add_cylinder_seg(bm, p0, p1, r0, r1, sides=6, uv_layer=None, mat_idx=0):
    vec = p1 - p0
    length = vec.length
    if length < 1e-5:
        return
    z_ax = vec.normalized()
    ref = Vector((0, 0, 1)) if abs(z_ax.z) < 0.92 else Vector((1, 0, 0))
    x_ax = ref.cross(z_ax).normalized()
    y_ax = z_ax.cross(x_ax).normalized()
    ring0 = []
    ring1 = []
    for i in range(sides):
        a = (i / sides) * math.tau
        d = x_ax * math.cos(a) + y_ax * math.sin(a)
        ring0.append(bm.verts.new(p0 + d * r0))
        ring1.append(bm.verts.new(p1 + d * r1))
    for i in range(sides):
        j = (i + 1) % sides
        f = bm.faces.new((ring0[i], ring0[j], ring1[j], ring1[i]))
        f.material_index = mat_idx
        f.smooth = True


def make_procedural_emit_mat(name, base_rgb, tip_rgb=None, mode="needle"):
    """Procedural botanical Cycles emission shader so needles/leaves/bark/cones have
    rich organic color variation, midrib veins, woody grain & scaly depth instead of flat fills."""
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    emit = nt.nodes.new("ShaderNodeEmission")
    tc = nt.nodes.new("ShaderNodeTexCoord")

    noise_macro = nt.nodes.new("ShaderNodeTexNoise")
    noise_macro.inputs["Scale"].default_value = 9.0 if mode != "bark" else 28.0
    noise_macro.inputs["Detail"].default_value = 6.0
    noise_macro.inputs["Roughness"].default_value = 0.65
    nt.links.new(tc.outputs["Object"], noise_macro.inputs["Vector"])

    noise_fine = nt.nodes.new("ShaderNodeTexNoise")
    noise_fine.inputs["Scale"].default_value = 46.0 if mode != "bark" else 90.0
    noise_fine.inputs["Detail"].default_value = 8.0
    nt.links.new(tc.outputs["Object"], noise_fine.inputs["Vector"])

    c_dark = (base_rgb[0] * 0.62, base_rgb[1] * 0.64, base_rgb[2] * 0.56, 1.0)
    c_mid = (base_rgb[0], base_rgb[1], base_rgb[2], 1.0)
    t_rgb = tip_rgb if tip_rgb is not None else (base_rgb[0] * 1.24, base_rgb[1] * 1.22, base_rgb[2] * 1.06)
    c_tip = (min(1.0, t_rgb[0]), min(1.0, t_rgb[1]), min(1.0, t_rgb[2]), 1.0)

    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.24
    ramp.color_ramp.elements[0].color = c_dark
    e_mid = ramp.color_ramp.elements.new(0.54)
    e_mid.color = c_mid
    ramp.color_ramp.elements[1].position = 0.84
    ramp.color_ramp.elements[1].color = c_tip

    if mode == "cone":
        vor = nt.nodes.new("ShaderNodeTexVoronoi")
        vor.inputs["Scale"].default_value = 72.0
        nt.links.new(tc.outputs["Object"], vor.inputs["Vector"])
        mix_f = nt.nodes.new("ShaderNodeMath")
        mix_f.operation = "MULTIPLY"
        nt.links.new(vor.outputs["Distance"], mix_f.inputs[0])
        nt.links.new(noise_macro.outputs["Fac"], mix_f.inputs[1])
        ramp.color_ramp.elements[0].position = 0.08
        ramp.color_ramp.elements[0].color = (base_rgb[0] * 0.35, base_rgb[1] * 0.30, base_rgb[2] * 0.26, 1.0)
        e_mid.position = 0.34
        e_mid.color = c_mid
        ramp.color_ramp.elements[1].position = 0.62
        ramp.color_ramp.elements[1].color = (base_rgb[0] * 1.38, base_rgb[1] * 1.26, base_rgb[2] * 1.08, 1.0)
        nt.links.new(mix_f.outputs["Value"], ramp.inputs["Fac"])
    elif mode == "leaf":
        # Combine organic leaf mottling + UV-space radial/midrib vein brightening
        uv_sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(tc.outputs["UV"], uv_sep.inputs["Vector"])
        # Distance from central midrib (u = 0.5)
        u_sub = nt.nodes.new("ShaderNodeMath")
        u_sub.operation = "SUBTRACT"
        u_sub.inputs[1].default_value = 0.5
        nt.links.new(uv_sep.outputs["X"], u_sub.inputs[0])
        u_abs = nt.nodes.new("ShaderNodeMath")
        u_abs.operation = "ABSOLUTE"
        nt.links.new(u_sub.outputs["Value"], u_abs.inputs[0])
        # Thin vein line highlight
        vein_r = nt.nodes.new("ShaderNodeMapRange")
        vein_r.inputs["From Min"].default_value = 0.0
        vein_r.inputs["From Max"].default_value = 0.032
        vein_r.inputs["To Min"].default_value = 0.22
        vein_r.inputs["To Max"].default_value = 0.0
        nt.links.new(u_abs.outputs["Value"], vein_r.inputs["Value"])
        # Combine UV.y base->tip gradient + noise + fine grain
        w_n = nt.nodes.new("ShaderNodeMath")
        w_n.operation = "MULTIPLY"
        w_n.inputs[1].default_value = 0.45
        nt.links.new(noise_macro.outputs["Fac"], w_n.inputs[0])
        w_v = nt.nodes.new("ShaderNodeMath")
        w_v.operation = "MULTIPLY"
        w_v.inputs[1].default_value = 0.42
        nt.links.new(uv_sep.outputs["Y"], w_v.inputs[0])
        s1 = nt.nodes.new("ShaderNodeMath")
        s1.operation = "ADD"
        nt.links.new(w_n.outputs["Value"], s1.inputs[0])
        nt.links.new(w_v.outputs["Value"], s1.inputs[1])
        s2 = nt.nodes.new("ShaderNodeMath")
        s2.operation = "ADD"
        nt.links.new(s1.outputs["Value"], s2.inputs[0])
        nt.links.new(vein_r.outputs["Result"], s2.inputs[1])
        nt.links.new(s2.outputs["Value"], ramp.inputs["Fac"])
    elif mode == "needle":
        # Base sheath darker -> sunlit lighter tip along UV.y + per-needle noise shift
        uv_sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(tc.outputs["UV"], uv_sep.inputs["Vector"])
        m_uv = nt.nodes.new("ShaderNodeMath")
        m_uv.operation = "MULTIPLY"
        m_uv.inputs[1].default_value = 0.56
        nt.links.new(uv_sep.outputs["Y"], m_uv.inputs[0])
        m_n = nt.nodes.new("ShaderNodeMath")
        m_n.operation = "MULTIPLY"
        m_n.inputs[1].default_value = 0.44
        nt.links.new(noise_macro.outputs["Fac"], m_n.inputs[0])
        s1 = nt.nodes.new("ShaderNodeMath")
        s1.operation = "ADD"
        nt.links.new(m_uv.outputs["Value"], s1.inputs[0])
        nt.links.new(m_n.outputs["Value"], s1.inputs[1])
        nt.links.new(s1.outputs["Value"], ramp.inputs["Fac"])
    else:
        # Bark grain streaks
        m_b = nt.nodes.new("ShaderNodeMath")
        m_b.operation = "MULTIPLY"
        nt.links.new(noise_macro.outputs["Fac"], m_b.inputs[0])
        nt.links.new(noise_fine.outputs["Fac"], m_b.inputs[1])
        ramp.color_ramp.elements[0].position = 0.14
        ramp.color_ramp.elements[1].position = 0.62
        nt.links.new(m_b.outputs["Value"], ramp.inputs["Fac"])

    nt.links.new(ramp.outputs["Color"], emit.inputs["Color"])
    nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
    return mat


def add_curved_needle(bm, origin, dir_vec, up_hint, length, width, arch, mat_idx=1, uv_layer=None):
    z = dir_vec.normalized()
    x = z.cross(up_hint)
    if x.length < 1e-4:
        x = z.cross(Vector((0, 0, 1)))
    if x.length < 1e-4:
        x = Vector((1, 0, 0))
    x.normalize()
    y = x.cross(z).normalized()
    p0 = origin
    p1 = origin + z * (length * 0.45) + y * (arch * 0.55)
    p2 = origin + z * (length * 0.80) + y * (arch * 0.85)
    p3 = origin + z * length + y * (arch * 0.45)
    v0l = bm.verts.new(p0 - x * (width * 0.5))
    v0r = bm.verts.new(p0 + x * (width * 0.5))
    v1l = bm.verts.new(p1 - x * (width * 0.55))
    v1r = bm.verts.new(p1 + x * (width * 0.55))
    v2l = bm.verts.new(p2 - x * (width * 0.36))
    v2r = bm.verts.new(p2 + x * (width * 0.36))
    v3 = bm.verts.new(p3)
    quads = (
        ((v0l, v0r, v1r, v1l), ((0.0, 0.0), (1.0, 0.0), (1.0, 0.45), (0.0, 0.45))),
        ((v1l, v1r, v2r, v2l), ((0.0, 0.45), (1.0, 0.45), (1.0, 0.80), (0.0, 0.80))),
    )
    for quad, uvs in quads:
        f = bm.faces.new(quad)
        f.material_index = mat_idx
        f.smooth = True
        if uv_layer is not None:
            for lp, uv in zip(f.loops, uvs):
                lp[uv_layer].uv = uv
    ft = bm.faces.new((v2l, v2r, v3))
    ft.material_index = mat_idx
    ft.smooth = True
    if uv_layer is not None:
        for lp, uv in zip(ft.loops, ((0.0, 0.80), (1.0, 0.80), (0.5, 1.0))):
            lp[uv_layer].uv = uv


def add_pine_cone(bm, origin, dir_vec, length, radius, rng, mat_idx=2):
    z = dir_vec.normalized()
    ref = Vector((0, 0, 1)) if abs(z.z) < 0.9 else Vector((1, 0, 0))
    x = ref.cross(z).normalized()
    y = z.cross(x).normalized()
    rings = 5
    sides = 7
    ring_vs = []
    for ri in range(rings + 1):
        t = ri / rings
        r = radius * math.sin(max(t, 0.08) * math.pi * 0.96)
        r = max(r, 0.002)
        c = origin + z * (t * length)
        rvs = []
        for si in range(sides):
            a = (si / sides) * math.tau + ri * 0.35
            jit = rng.uniform(0.88, 1.18)
            rvs.append(bm.verts.new(c + (x * math.cos(a) + y * math.sin(a)) * (r * jit)))
        ring_vs.append(rvs)
    for ri in range(rings):
        for si in range(sides):
            sj = (si + 1) % sides
            f = bm.faces.new((ring_vs[ri][si], ring_vs[ri][sj], ring_vs[ri + 1][sj], ring_vs[ri + 1][si]))
            f.material_index = mat_idx
            f.smooth = False


def add_aspen_leaf(bm, origin, dir_vec, up_vec, length, width, cup, rng, mat_idx=1, uv_layer=None):
    """Smooth 12-row rounded cordate/deltoid quaking aspen leaf with finely toothed margin + V-cup + petiole."""
    z = dir_vec.normalized()
    x = z.cross(up_vec)
    if x.length < 1e-4:
        x = Vector((1, 0, 0))
    x.normalize()
    y = x.cross(z).normalized()

    pet_end = origin + z * (length * 0.22)
    add_cylinder_seg(bm, origin, pet_end, width * 0.036, width * 0.025, sides=4, mat_idx=0)

    # Smooth rounded cordate-ovate contour (Populus tremuloides) with subtle crenate serration
    profile = [
        (0.00, 0.05),
        (0.08, 0.28),
        (0.18, 0.44),
        (0.28, 0.50),
        (0.39, 0.52),
        (0.50, 0.49),
        (0.61, 0.43),
        (0.71, 0.34),
        (0.80, 0.24),
        (0.89, 0.14),
        (0.95, 0.06),
        (1.00, 0.00),
    ]
    rows = []
    for ri, (t, hw) in enumerate(profile):
        center = pet_end + z * (t * length * 0.90) + y * (math.sin(t * math.pi) * cup * 0.35)
        if hw <= 0.001:
            rows.append([(bm.verts.new(center), 0.5, t)])
        else:
            # Fine aspen margin teeth alternating gently along the blade edge
            tooth = 1.0 + (0.045 if (ri % 2 == 1 and 0.12 < t < 0.88) else -0.022) + rng.uniform(-0.015, 0.015)
            lift = y * (cup * hw * 1.45)
            vl = bm.verts.new(center - x * (width * hw * tooth) + lift)
            vm = bm.verts.new(center)
            vr = bm.verts.new(center + x * (width * hw * tooth) + lift)
            rows.append([(vl, 0.5 - hw, t), (vm, 0.5, t), (vr, 0.5 + hw, t)])

    for i in range(len(rows) - 1):
        r0, r1 = rows[i], rows[i + 1]
        if len(r1) == 3:
            for tri_q in ((r0[0], r0[1], r1[1], r1[0]), (r0[1], r0[2], r1[2], r1[1])):
                f = bm.faces.new([p[0] for p in tri_q])
                f.material_index = mat_idx
                f.smooth = True
                if uv_layer is not None:
                    for lp, p in zip(f.loops, tri_q):
                        lp[uv_layer].uv = (p[1], p[2])
        else:
            for tri in ((r0[0], r0[1], r1[0]), (r0[1], r0[2], r1[0])):
                f = bm.faces.new([p[0] for p in tri])
                f.material_index = mat_idx
                f.smooth = True
                if uv_layer is not None:
                    for lp, p in zip(f.loops, tri):
                        lp[uv_layer].uv = (p[1], p[2])


def build_ponderosa_cluster(rng):
    """Ponderosa Pine: stout scaly woody twigs radiating long 3-needle fascicle bouquets + cones."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    branches = [
        (Vector((0.0, -0.46, 0.0)), Vector((0.02, -0.05, 0.01)), 0.016, 0.011),
        (Vector((0.02, -0.05, 0.01)), Vector((0.0, 0.25, 0.02)), 0.011, 0.006),
        (Vector((0.01, -0.22, 0.0)), Vector((-0.24, 0.04, 0.03)), 0.011, 0.005),
        (Vector((0.01, -0.20, 0.0)), Vector((0.25, 0.06, -0.02)), 0.011, 0.005),
        (Vector((0.02, -0.03, 0.01)), Vector((-0.18, 0.24, -0.02)), 0.009, 0.004),
        (Vector((0.02, -0.02, 0.01)), Vector((0.20, 0.26, 0.03)), 0.009, 0.004),
        (Vector((-0.14, -0.06, 0.02)), Vector((-0.30, 0.19, 0.01)), 0.006, 0.003),
        (Vector((0.15, -0.05, -0.01)), Vector((0.32, 0.20, 0.01)), 0.006, 0.003),
    ]
    for p0, p1, r0, r1 in branches:
        add_cylinder_seg(bm, p0, p1, r0, r1, sides=6, mat_idx=0)
        b_dir = (p1 - p0).normalized()
        n_bundles = 34 if (p1 - p0).length > 0.26 else 22
        for bi in range(n_bundles):
            t = rng.uniform(0.32, 1.0)
            pos = p0.lerp(p1, t)
            ang = bi * 2.39996 + rng.uniform(-0.25, 0.25)
            spread = rng.uniform(0.45, 1.15)
            ref = Vector((0, 0, 1))
            side = b_dir.cross(ref)
            if side.length < 1e-4:
                side = Vector((1, 0, 0))
            side.normalize()
            up_b = side.cross(b_dir).normalized()
            radial = (side * math.cos(ang) + up_b * math.sin(ang) * 0.45)
            for _ in range(3):
                ndir = (b_dir * rng.uniform(0.35, 0.90) + radial * spread + Vector((rng.uniform(-0.14, 0.14), rng.uniform(-0.1, 0.1), rng.uniform(-0.18, 0.22)))).normalized()
                nlen = rng.uniform(0.14, 0.22)
                roll_m = rng.random()
                mat_i = 4 if roll_m < 0.06 else (1 if roll_m > 0.34 else 3)
                add_curved_needle(bm, pos, ndir, Vector((0, 0, 1)), nlen, rng.uniform(0.0065, 0.0095), rng.uniform(0.010, 0.024), mat_idx=mat_i, uv_layer=uv_layer)

    add_pine_cone(bm, Vector((-0.07, -0.09, 0.02)), Vector((-0.5, -0.8, 0.2)), 0.085, 0.032, rng, mat_idx=2)
    add_pine_cone(bm, Vector((0.08, 0.04, 0.02)), Vector((0.55, -0.7, 0.2)), 0.072, 0.028, rng, mat_idx=2)
    return bm, {
        0: ((0.16, 0.10, 0.06, 1.0), 0.92, 0.05, "bark"),
        1: ((0.08, 0.15, 0.04, 1.0), 0.78, 0.56, "needle"),
        2: ((0.20, 0.12, 0.07, 1.0), 0.90, 0.04, "cone"),
        3: ((0.14, 0.23, 0.07, 1.0), 0.74, 0.72, "needle"),
        4: ((0.22, 0.17, 0.07, 1.0), 0.86, 0.28, "needle"),  # occasional dry russet needle
    }


def build_douglas_fir_cluster(rng):
    """Douglas Fir: graceful pinnate flat sprays of soft radiating needles + papery cones."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    main_pts = [Vector((0.0, -0.46, 0.0)), Vector((0.01, -0.18, 0.01)), Vector((-0.01, 0.12, 0.02)), Vector((0.0, 0.43, 0.0))]
    for i in range(len(main_pts) - 1):
        add_cylinder_seg(bm, main_pts[i], main_pts[i + 1], 0.012 * (1 - i * 0.22), 0.008 * (1 - i * 0.22), sides=6, mat_idx=0)

    sub_shoots = [
        (Vector((0.0, -0.34, 0.0)), Vector((-0.34, -0.12, -0.02))),
        (Vector((0.0, -0.32, 0.0)), Vector((0.35, -0.10, 0.01))),
        (Vector((0.01, -0.18, 0.01)), Vector((-0.38, 0.08, -0.01))),
        (Vector((0.01, -0.16, 0.01)), Vector((0.37, 0.10, 0.02))),
        (Vector((0.0, -0.02, 0.01)), Vector((-0.28, 0.26, 0.0))),
        (Vector((0.0, 0.0, 0.01)), Vector((0.29, 0.27, -0.01))),
        (Vector((-0.01, 0.16, 0.02)), Vector((-0.18, 0.38, 0.0))),
        (Vector((-0.01, 0.18, 0.02)), Vector((0.18, 0.39, 0.01))),
        (Vector((-0.18, -0.22, -0.01)), Vector((-0.34, 0.04, 0.02))),
        (Vector((0.19, -0.20, 0.0)), Vector((0.35, 0.06, -0.02))),
        (Vector((-0.20, -0.04, 0.0)), Vector((-0.32, 0.22, 0.01))),
        (Vector((0.20, -0.02, 0.01)), Vector((0.31, 0.23, 0.02))),
    ]
    all_twigs = [(main_pts[i], main_pts[i + 1]) for i in range(len(main_pts) - 1)] + sub_shoots
    for p0, p1 in all_twigs:
        add_cylinder_seg(bm, p0, p1, 0.007, 0.003, sides=5, mat_idx=0)
        b_dir = (p1 - p0).normalized()
        side = Vector((-b_dir.y, b_dir.x, 0.0)).normalized()
        n_pairs = max(14, int((p1 - p0).length * 95))
        for ni in range(n_pairs):
            t = ni / max(n_pairs - 1, 1)
            pos = p0.lerp(p1, t)
            for sgn in (-1.0, 1.0):
                ndir = (b_dir * rng.uniform(0.32, 0.62) + side * (sgn * rng.uniform(0.70, 0.95)) + Vector((0, 0, rng.uniform(-0.28, 0.38)))).normalized()
                nlen = rng.uniform(0.055, 0.095) * (1.0 - t * 0.22)
                mat_i = 1 if rng.random() > 0.30 else 3
                add_curved_needle(bm, pos, ndir, Vector((0, 0, 1)), nlen, rng.uniform(0.007, 0.010), rng.uniform(0.004, 0.010), mat_idx=mat_i, uv_layer=uv_layer)

    add_pine_cone(bm, Vector((-0.11, -0.10, 0.025)), Vector((-0.25, -0.92, 0.22)), 0.095, 0.026, rng, mat_idx=2)
    return bm, {
        0: ((0.14, 0.09, 0.06, 1.0), 0.92, 0.05, "bark"),
        1: ((0.07, 0.14, 0.04, 1.0), 0.80, 0.56, "needle"),
        2: ((0.22, 0.14, 0.08, 1.0), 0.88, 0.08, "cone"),
        3: ((0.13, 0.22, 0.06, 1.0), 0.74, 0.74, "needle"),
    }


def build_quaking_aspen_cluster(rng):
    """Quaking Aspen: slender dark twigs carrying airy rounded fluttering leaves with clear sky gaps."""
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    stems = [
        (Vector((0.0, -0.45, 0.0)), Vector((0.02, 0.02, 0.0))),
        (Vector((0.02, 0.02, 0.0)), Vector((-0.02, 0.36, 0.01))),
        (Vector((0.0, -0.24, 0.0)), Vector((-0.26, -0.02, 0.01))),
        (Vector((0.01, -0.20, 0.0)), Vector((0.28, 0.04, -0.01))),
        (Vector((0.02, -0.02, 0.0)), Vector((-0.24, 0.24, 0.01))),
        (Vector((0.02, 0.0, 0.0)), Vector((0.24, 0.26, -0.01))),
        (Vector((-0.14, -0.12, 0.0)), Vector((-0.34, 0.16, 0.02))),
        (Vector((0.16, -0.08, 0.0)), Vector((0.35, 0.18, -0.01))),
    ]
    for p0, p1 in stems:
        add_cylinder_seg(bm, p0, p1, 0.006, 0.0025, sides=5, mat_idx=0)
        b_dir = (p1 - p0).normalized()
        side = Vector((-b_dir.y, b_dir.x, 0.0)).normalized()
        n_leaves = max(5, int((p1 - p0).length * 24))
        for li in range(n_leaves):
            t = rng.uniform(0.18, 1.0)
            pos = p0.lerp(p1, t)
            sgn = 1.0 if (li % 2 == 0) else -1.0
            ldir = (b_dir * rng.uniform(0.15, 0.72) + side * (sgn * rng.uniform(0.58, 0.96)) + Vector((0, 0, rng.uniform(-0.18, 0.22)))).normalized()
            up_v = Vector((rng.uniform(-0.15, 0.15), rng.uniform(-0.15, 0.15), 1.0)).normalized()
            mat_i = 1 if rng.random() > 0.36 else 3
            add_aspen_leaf(bm, pos, ldir, up_v, rng.uniform(0.105, 0.145), rng.uniform(0.085, 0.125), rng.uniform(0.010, 0.022), rng, mat_idx=mat_i, uv_layer=uv_layer)
    return bm, {
        0: ((0.14, 0.11, 0.09, 1.0), 0.90, 0.04, "bark"),
        1: ((0.13, 0.23, 0.06, 1.0), 0.68, 0.84, "leaf"),
        3: ((0.20, 0.30, 0.08, 1.0), 0.64, 0.92, "leaf"),
    }


def dilate_rgba(arr, passes=32, fallback_rgb=None):
    """Multi-pass RGB bleed into transparent pixels to prevent black/white mipmap halos."""
    rgb = arr[:, :, :3].astype(np.float32).copy()
    alpha = arr[:, :, 3].copy()
    valid = alpha > 0.08
    for _ in range(passes):
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            sm = np.roll(np.roll(valid, dy, axis=0), dx, axis=1)
            sc = np.roll(np.roll(rgb, dy, axis=0), dx, axis=1)
            need = (~valid) & sm
            rgb[need] = sc[need]
            valid |= need
    if fallback_rgb is not None:
        rgb[~valid] = np.array(fallback_rgb, dtype=np.float32)
    out = arr.copy()
    out[:, :, :3] = np.clip(rgb, 0.0, 1.0)
    return out


def render_pass(scene, cam, res, out_path, transparent=True, samples=4):
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.render.resolution_x = res
    scene.render.resolution_y = res
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = transparent
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Raw"
    scene.view_settings.look = "None"
    scene.render.filepath = out_path
    scene.camera = cam
    bpy.ops.render.render(write_still=True)


def bake_atlas(name, builder_fn, out_dir, res, seed):
    print(f"[BakeTwigAtlas] Baking {name} ({res}x{res})...")
    clear_scene()
    rng = random.Random(seed)
    bm, mat_specs = builder_fn(rng)

    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    # Create procedural emission materials indexed identically to face.material_index
    max_idx = max(mat_specs.keys())
    for idx in range(max_idx + 1):
        spec = mat_specs.get(idx, ((0.1, 0.16, 0.06, 1.0), 0.8, 0.5, "needle"))
        obj.data.materials.append(make_procedural_emit_mat(f"{name}_m{idx}", spec[0], mode=spec[3]))

    # Orthographic top-down camera framing [-0.50 .. +0.50] cleanly
    cam_data = bpy.data.cameras.new("OrthoCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 1.0
    cam_data.clip_start = 0.01
    cam_data.clip_end = 5.0
    cam = bpy.data.objects.new("OrthoCam", cam_data)
    cam.location = (0.0, 0.0, 1.5)
    cam.rotation_euler = (0.0, 0.0, 0.0)
    bpy.context.collection.objects.link(cam)

    scene = bpy.context.scene
    atlas_dir = os.path.join(out_dir, name)
    os.makedirs(atlas_dir, exist_ok=True)

    # 1. Albedo (sRGB color + alpha)
    alb_p = os.path.join(atlas_dir, "albedo.png")
    render_pass(scene, cam, res, alb_p, transparent=True, samples=4)
    # Apply linear->sRGB gamma + alpha-bleed dilation cleanly via Non-Color raw floats
    img_a = bpy.data.images.load(alb_p)
    img_a.colorspace_settings.name = "Non-Color"
    pa = np.array(img_a.pixels[:], dtype=np.float32).reshape((res, res, 4))
    rgb_srgb = np.where(pa[:, :, :3] <= 0.0031308, pa[:, :, :3] * 12.92, 1.055 * np.power(np.maximum(pa[:, :, :3], 0.0), 1.0 / 2.4) - 0.055)
    pa[:, :, :3] = np.clip(rgb_srgb, 0.0, 1.0)
    pa = dilate_rgba(pa, passes=28)
    img_a.pixels[:] = pa.ravel().tolist()
    img_a.filepath_raw = alb_p
    img_a.save()
    bpy.data.images.remove(img_a)

    # 2. Normal (OpenGL tangent-space normal encoded straight via Geometry.Normal)
    for idx in range(max_idx + 1):
        mat = obj.data.materials[idx]
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        geom = nt.nodes.new("ShaderNodeNewGeometry")
        vmath_mul = nt.nodes.new("ShaderNodeVectorMath")
        vmath_mul.operation = "MULTIPLY"
        vmath_mul.inputs[1].default_value = (0.5, 0.5, 0.5)
        vmath_add = nt.nodes.new("ShaderNodeVectorMath")
        vmath_add.operation = "ADD"
        vmath_add.inputs[1].default_value = (0.5, 0.5, 0.5)
        emit = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(geom.outputs["Normal"], vmath_mul.inputs[0])
        nt.links.new(vmath_mul.outputs["Vector"], vmath_add.inputs[0])
        nt.links.new(vmath_add.outputs["Vector"], emit.inputs["Color"])
        nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])

    nrm_p = os.path.join(atlas_dir, "normal.png")
    render_pass(scene, cam, res, nrm_p, transparent=True, samples=4)
    img_n = bpy.data.images.load(nrm_p)
    img_n.colorspace_settings.name = "Non-Color"
    pn = np.array(img_n.pixels[:], dtype=np.float32).reshape((res, res, 4))
    pn = dilate_rgba(pn, passes=20, fallback_rgb=(0.5, 0.5, 1.0))
    pn[:, :, 3] = 1.0
    img_n.pixels[:] = pn.ravel().tolist()
    img_n.filepath_raw = nrm_p
    img_n.save()
    bpy.data.images.remove(img_n)

    # 3. Roughness
    for idx in range(max_idx + 1):
        r_val = mat_specs.get(idx, ((0, 0, 0, 1), 0.80, 0.5))[1]
        obj.data.materials[idx] = make_emit_mat(f"{name}_r{idx}", (r_val, r_val, r_val, 1.0))
    rgh_p = os.path.join(atlas_dir, "roughness.png")
    render_pass(scene, cam, res, rgh_p, transparent=True, samples=4)
    img_r = bpy.data.images.load(rgh_p)
    img_r.colorspace_settings.name = "Non-Color"
    pr = np.array(img_r.pixels[:], dtype=np.float32).reshape((res, res, 4))
    pr = dilate_rgba(pr, passes=16, fallback_rgb=(0.80, 0.80, 0.80))
    pr[:, :, 3] = 1.0
    img_r.pixels[:] = pr.ravel().tolist()
    img_r.filepath_raw = rgh_p
    img_r.save()
    bpy.data.images.remove(img_r)

    # 4. Thickness / SSS transmittance
    for idx in range(max_idx + 1):
        t_val = mat_specs.get(idx, ((0, 0, 0, 1), 0.80, 0.5))[2]
        obj.data.materials[idx] = make_emit_mat(f"{name}_t{idx}", (t_val, t_val, t_val, 1.0))
    thk_p = os.path.join(atlas_dir, "thickness.png")
    render_pass(scene, cam, res, thk_p, transparent=True, samples=4)
    img_t = bpy.data.images.load(thk_p)
    img_t.colorspace_settings.name = "Non-Color"
    pt = np.array(img_t.pixels[:], dtype=np.float32).reshape((res, res, 4))
    pt = dilate_rgba(pt, passes=16, fallback_rgb=(0.50, 0.50, 0.50))
    pt[:, :, 3] = 1.0
    img_t.pixels[:] = pt.ravel().tolist()
    img_t.filepath_raw = thk_p
    img_t.save()
    bpy.data.images.remove(img_t)

    # 5. Ray-traced intra-cluster Ambient Occlusion (Cycles Ambient Occlusion shader node!)
    for idx in range(max_idx + 1):
        mat = obj.data.materials[idx]
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        ao_n = nt.nodes.new("ShaderNodeAmbientOcclusion")
        ao_n.samples = 12
        ao_n.inputs["Distance"].default_value = 0.25
        emit = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(ao_n.outputs["AO"], emit.inputs["Color"])
        nt.links.new(emit.outputs["Emission"], out.inputs["Surface"])
    ao_p = os.path.join(atlas_dir, "ao.png")
    render_pass(scene, cam, res, ao_p, transparent=True, samples=8)
    img_o = bpy.data.images.load(ao_p)
    img_o.colorspace_settings.name = "Non-Color"
    po = np.array(img_o.pixels[:], dtype=np.float32).reshape((res, res, 4))
    po = dilate_rgba(po, passes=16, fallback_rgb=(1.0, 1.0, 1.0))
    po[:, :, 3] = 1.0
    img_o.pixels[:] = po.ravel().tolist()
    img_o.filepath_raw = ao_p
    img_o.save()
    bpy.data.images.remove(img_o)
    print(f"[BakeTwigAtlas] Done: {atlas_dir}")


def main():
    args = parse_args()
    out_dir = os.path.abspath(args.out)
    os.makedirs(out_dir, exist_ok=True)
    only = set(x.strip() for x in args.only.split(",") if x.strip())
    specs = [
        ("ponderosa_long_needle", build_ponderosa_cluster, 4101),
        ("douglas_fir_spray", build_douglas_fir_cluster, 4201),
        ("quaking_aspen_spray", build_quaking_aspen_cluster, 4301),
    ]
    for name, fn, seed in specs:
        if only and name not in only:
            continue
        bake_atlas(name, fn, out_dir, args.res, seed)


if __name__ == "__main__":
    main()
