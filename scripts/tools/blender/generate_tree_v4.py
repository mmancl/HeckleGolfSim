#!/usr/bin/env python3
"""Hyperreal v4 — Botanical Hero Tree Generator (Blender 4.5 LTS).

Generates genuine 4-level branching PNW trees with:
  - Fluted buttress root flares sinking -1.4m below origin (slope-safe)
  - Asymmetric whorled primary boughs, gravity droop + phototropic tip curl
  - Bare lower trunks with deadwood stubs on Ponderosa Pine & Douglas Fir
  - Multi-stem clumped option on Quaking Aspen
  - Small curved V-cupped 3D twig-cluster sprigs (0.48-0.90m, 6-8 tris on LOD0)
    instead of oversized flat 2.5m sticker cards!
  - Fast BVH ray-traced crown self-occlusion AO -> COLOR.r
  - Hierarchical wind vertex weights -> COLOR.g (branch flex),
    COLOR.b (tip flutter), COLOR.a (per-branch phase) stored as FLOAT_COLOR
  - Blended upward/radial bent foliage normals for rich canopy volume
  - Silhouette-locked LOD0 / LOD1 / LOD2 lean geometry-only .glb exports
    (zero duplicated embedded textures!) referencing shared v4 atlases and
    existing high-res bark height/normal/roughness PBR maps.

Leaves UltraAssets/trees/ (Classic v3) 100% untouched.

Usage:
  blender --background --python scripts/tools/blender/generate_tree_v4.py -- \
    --out UltraAssets/trees_v4
"""
import argparse
import json
import math
import os
import random
import sys

import bpy
import bmesh
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree


# -----------------------------------------------------------------------------
# Species Specs (Track A Vertical Slice: 3 Flagship PNW Species, 8 Silhouettes)
# -----------------------------------------------------------------------------
SPECIES_SPECS = [
    {
        "id": "ponderosa_pine_v4_v0",
        "species": "ponderosa_pine",
        "variant": "mature_tiered",
        "seed": 5101,
        "height_m": 21.5,
        "trunk_radius_m": 0.44,
        "crown_start_frac": 0.34,
        "crown_width_m": 6.2,
        "is_conifer": 1.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 0,
        "foliage_atlas": "ponderosa_long_needle",
        "bark_prefix": "res://Courses/Environments/high/bark_pine_",
        "foliage_tint": [0.92, 0.94, 0.86],
        "bark_tint": [0.90, 0.82, 0.74],
    },
    {
        "id": "ponderosa_pine_v4_v1",
        "species": "ponderosa_pine",
        "variant": "wide_open_grown",
        "seed": 5102,
        "height_m": 18.8,
        "trunk_radius_m": 0.48,
        "crown_start_frac": 0.26,
        "crown_width_m": 7.1,
        "is_conifer": 1.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 0,
        "foliage_atlas": "ponderosa_long_needle",
        "bark_prefix": "res://Courses/Environments/high/bark_pine_",
        "foliage_tint": [0.89, 0.92, 0.83],
        "bark_tint": [0.88, 0.80, 0.72],
    },
    {
        "id": "ponderosa_pine_v4_v2",
        "species": "ponderosa_pine",
        "variant": "forest_high_crown",
        "seed": 5103,
        "height_m": 24.0,
        "trunk_radius_m": 0.40,
        "crown_start_frac": 0.46,
        "crown_width_m": 5.2,
        "is_conifer": 1.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 0,
        "foliage_atlas": "ponderosa_long_needle",
        "bark_prefix": "res://Courses/Environments/high/bark_pine_",
        "foliage_tint": [0.90, 0.93, 0.85],
        "bark_tint": [0.86, 0.78, 0.70],
    },
    {
        "id": "douglas_fir_v4_v0",
        "species": "douglas_fir",
        "variant": "tall_spire",
        "seed": 5201,
        "height_m": 23.5,
        "trunk_radius_m": 0.42,
        "crown_start_frac": 0.22,
        "crown_width_m": 5.6,
        "is_conifer": 1.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 0,
        "foliage_atlas": "douglas_fir_spray",
        "bark_prefix": "res://Courses/Environments/high/bark_pine_",
        "foliage_tint": [0.86, 0.92, 0.83],
        "bark_tint": [0.64, 0.58, 0.54],
    },
    {
        "id": "douglas_fir_v4_v1",
        "species": "douglas_fir",
        "variant": "broad_mature",
        "seed": 5202,
        "height_m": 20.4,
        "trunk_radius_m": 0.46,
        "crown_start_frac": 0.18,
        "crown_width_m": 6.4,
        "is_conifer": 1.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 0,
        "foliage_atlas": "douglas_fir_spray",
        "bark_prefix": "res://Courses/Environments/high/bark_pine_",
        "foliage_tint": [0.84, 0.90, 0.82],
        "bark_tint": [0.62, 0.56, 0.52],
    },
    {
        "id": "douglas_fir_v4_v2",
        "species": "douglas_fir",
        "variant": "slender_alpine",
        "seed": 5203,
        "height_m": 25.2,
        "trunk_radius_m": 0.36,
        "crown_start_frac": 0.28,
        "crown_width_m": 4.8,
        "is_conifer": 1.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 0,
        "foliage_atlas": "douglas_fir_spray",
        "bark_prefix": "res://Courses/Environments/high/bark_pine_",
        "foliage_tint": [0.88, 0.93, 0.85],
        "bark_tint": [0.60, 0.55, 0.51],
    },
    {
        "id": "quaking_aspen_v4_v0",
        "species": "quaking_aspen",
        "variant": "single_graceful",
        "seed": 5301,
        "height_m": 16.5,
        "trunk_radius_m": 0.22,
        "crown_start_frac": 0.32,
        "crown_width_m": 5.4,
        "is_conifer": 0.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 1,
        "foliage_atlas": "quaking_aspen_spray",
        "bark_prefix": "res://Courses/Environments/high/bark_birch_",
        "foliage_tint": [0.94, 0.96, 0.82],
        "bark_tint": [0.96, 0.94, 0.90],
        "multi_stem": 1,
    },
    {
        "id": "quaking_aspen_v4_v1",
        "species": "quaking_aspen",
        "variant": "multi_stem_clump",
        "seed": 5302,
        "height_m": 15.2,
        "trunk_radius_m": 0.17,
        "crown_start_frac": 0.28,
        "crown_width_m": 6.2,
        "is_conifer": 0.0,
        "biomes": ["pnw_alpine"],
        "bark_mode": 1,
        "foliage_atlas": "quaking_aspen_spray",
        "bark_prefix": "res://Courses/Environments/high/bark_birch_",
        "foliage_tint": [0.92, 0.95, 0.80],
        "bark_tint": [0.95, 0.93, 0.89],
        "multi_stem": 3,
    },
]

LOD_CONFIGS = {
    0: {"trunk_sides": 14, "b1_sides": 7, "b2_sides": 5, "b3_sides": 4, "sprig_divs": 2, "sprig_keep": 1.00, "sprig_scale": 1.00, "min_level_wood": 3},
    1: {"trunk_sides": 9,  "b1_sides": 5, "b2_sides": 3, "b3_sides": 0, "sprig_divs": 1, "sprig_keep": 0.56, "sprig_scale": 1.24, "min_level_wood": 2},
    2: {"trunk_sides": 6,  "b1_sides": 4, "b2_sides": 0, "b3_sides": 0, "sprig_divs": 1, "sprig_keep": 0.28, "sprig_scale": 1.54, "min_level_wood": 1},
}


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    p = argparse.ArgumentParser()
    p.add_argument("--out", default="UltraAssets/trees_v4")
    p.add_argument("--only", default="")
    return p.parse_args(argv)


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_slot_mat(name, base_color=(0.3, 0.3, 0.3, 1.0)):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = base_color
        bsdf.inputs["Roughness"].default_value = 0.85
    return mat


def ortho_frame(tangent):
    t = tangent.normalized()
    ref = Vector((0.0, 0.0, 1.0)) if abs(t.z) < 0.92 else Vector((1.0, 0.0, 0.0))
    x = ref.cross(t).normalized()
    y = t.cross(x).normalized()
    return x, y, t


def fibonacci_hemisphere(n=16):
    pts = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        z = (i + 0.5) / n
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden * i
        pts.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))
    return pts


FIB_DIRS = fibonacci_hemisphere(14)


class TreeBuilder:
    """Stores a 4-level woody skeleton + twig-cluster placement descriptors so
    LOD0, LOD1, and LOD2 share identical macro silhouettes & branch phases."""

    def __init__(self, spec):
        self.spec = spec
        self.rng = random.Random(spec["seed"])
        self.tubes = []   # dict(pts, radii, level, phase, is_dead, flex_start, flex_end, v_tile)
        self.sprigs = []  # dict(pos, forward, up, width, length, phase, flex, cup, arch, keep_roll)
        self.crown_centers = []  # list of (Vector, radius)

    def _add_tube(self, pts, radii, level, phase, flex0, flex1, is_dead=False, v_tile=2.2):
        self.tubes.append({
            "pts": pts,
            "radii": radii,
            "level": level,
            "phase": phase,
            "flex0": flex0,
            "flex1": flex1,
            "is_dead": is_dead,
            "v_tile": v_tile,
        })

    def _add_sprig_fan(self, pos, b_dir, b_up, width, length, phase, flex, count=2, spread_deg=34.0, cup=0.14, arch=0.10):
        side = b_dir.cross(b_up)
        if side.length < 1e-4:
            side = Vector((1.0, 0.0, 0.0))
        side.normalize()
        up = side.cross(b_dir).normalized()

        for i in range(count):
            ang = 0.0 if count == 1 else ((i / (count - 1)) - 0.5) * 2.0 * math.radians(spread_deg)
            pitch = math.radians(self.rng.uniform(-16.0, 22.0))
            roll = math.radians(self.rng.uniform(-24.0, 24.0)) + (0.48 if (count >= 2 and i % 2 == 1) else -0.22)
            # Rotate b_dir around up (yaw) and side (pitch)
            f = (Matrix.Rotation(ang, 3, up) @ Matrix.Rotation(pitch, 3, side) @ b_dir).normalized()
            u = (Matrix.Rotation(roll, 3, f) @ up).normalized()
            jitter = side * self.rng.uniform(-0.08, 0.08) + up * self.rng.uniform(-0.05, 0.07)
            self.sprigs.append({
                "pos": pos + jitter,
                "forward": f,
                "up": u,
                "width": width * self.rng.uniform(0.88, 1.14),
                "length": length * self.rng.uniform(0.90, 1.14),
                "phase": phase,
                "flex": flex,
                "cup": cup * self.rng.uniform(0.8, 1.25),
                "arch": arch * self.rng.uniform(0.75, 1.3),
                "keep_roll": self.rng.random(),
            })

    def build_skeleton(self):
        sp = self.spec["species"]
        if sp == "ponderosa_pine":
            self._build_ponderosa()
        elif sp == "douglas_fir":
            self._build_douglas_fir()
        else:
            self._build_quaking_aspen()

    def _make_trunk_curve(self, base_xy, height, r_base, lean_vec, wobble_amp, segs=12, flare_lobes=6):
        pts = []
        radii = []
        sink = -1.4
        wx = self.rng.uniform(0.0, math.tau)
        wy = self.rng.uniform(0.0, math.tau)
        for i in range(segs + 1):
            t = i / segs
            z = sink + t * (height - sink)
            h_above = max(0.0, z) / height
            sway_x = math.sin(h_above * math.pi * 1.45 + wx) * wobble_amp * h_above
            sway_y = math.cos(h_above * math.pi * 1.20 + wy) * wobble_amp * h_above * 0.8
            p = Vector((base_xy.x + lean_vec.x * h_above + sway_x,
                        base_xy.y + lean_vec.y * h_above + sway_y,
                        z))
            # Natural buttress root flare near ground + smooth exponential taper
            flare = 1.0 + 0.52 * math.exp(-max(0.0, z + 0.35) * 2.4)
            r = r_base * flare * math.pow(max(1.0 - h_above * 0.90, 0.045), 0.78)
            pts.append(p)
            radii.append(r)
        return pts, radii, flare_lobes

    def _sample_polyline(self, pts, radii, frac):
        f = max(0.0, min(1.0, frac)) * (len(pts) - 1)
        idx = min(int(f), len(pts) - 2)
        lt = f - idx
        p = pts[idx].lerp(pts[idx + 1], lt)
        r = radii[idx] * (1.0 - lt) + radii[idx + 1] * lt
        d = (pts[idx + 1] - pts[idx]).normalized()
        return p, r, d

    def _build_ponderosa(self):
        H = self.spec["height_m"]
        R0 = self.spec["trunk_radius_m"]
        c_start = self.spec["crown_start_frac"]
        cw = self.spec["crown_width_m"]
        lean = Vector((self.rng.uniform(-0.7, 0.7), self.rng.uniform(-0.7, 0.7)))
        t_pts, t_rad, lobes = self._make_trunk_curve(Vector((0, 0)), H, R0, lean, self.rng.uniform(0.28, 0.52), segs=14, flare_lobes=6)
        self._add_tube(t_pts, t_rad, 0, 0.12, 0.0, 0.22, v_tile=2.6)
        self.spec["_flare_lobes"] = lobes

        # Deadwood lower stubs below live crown (signature mature Ponderosa cue!)
        n_dead = self.rng.randint(5, 9)
        for di in range(n_dead):
            frac = self.rng.uniform(0.18, c_start + 0.04)
            bp, br, _ = self._sample_polyline(t_pts, t_rad, frac)
            az = di * 2.39996 + self.rng.uniform(-0.5, 0.5)
            d_dir = Vector((math.cos(az), math.sin(az), self.rng.uniform(-0.32, 0.10))).normalized()
            stub_len = self.rng.uniform(0.45, 1.85)
            s_pts = [
                bp - d_dir * (br * 0.35),
                bp + d_dir * (stub_len * 0.55) + Vector((0, 0, -0.08 * stub_len)),
                bp + d_dir * stub_len + Vector((0, 0, -0.18 * stub_len + self.rng.uniform(-0.1, 0.2))),
            ]
            s_rad = [br * 0.36, br * 0.20, max(0.015, br * 0.08)]
            self._add_tube(s_pts, s_rad, 1, self.rng.random(), 0.05, 0.18, is_dead=True)

        # Tiered irregular primary boughs forming lush sky-gapped Ponderosa cloud pads
        n_tiers = 10
        az_cur = self.rng.uniform(0.0, math.tau)
        for ti in range(n_tiers):
            tf = ti / max(n_tiers - 1, 1)
            frac = c_start + tf * (0.94 - c_start)
            # Rounded mature Ponderosa flat-top profile (wider in upper-mid crown!)
            profile = math.pow(math.sin(0.18 + tf * 2.38), 0.72) * (1.0 - tf * 0.30)
            limbs_in_tier = 4 if tf < 0.74 else 3
            for li in range(limbs_in_tier):
                if tf > 0.08 and tf < 0.85 and self.rng.random() < 0.09:
                    continue  # intentional asymmetric sky-gap!
                b_frac = max(0.24, min(0.97, frac + self.rng.uniform(-0.025, 0.025)))
                bp, br, _ = self._sample_polyline(t_pts, t_rad, b_frac)
                az_cur += (math.tau / limbs_in_tier) + self.rng.uniform(-0.38, 0.38)
                b_len = max(1.3, cw * profile * self.rng.uniform(0.76, 1.24))
                # Lower boughs sweep down then curl up; upper boughs arch upward flat-topped
                init_pitch = -0.16 + tf * 0.44 + self.rng.uniform(-0.08, 0.08)
                rad_dir = Vector((math.cos(az_cur), math.sin(az_cur), 0.0))
                b_phase = self.rng.random()
                b_pts = []
                b_rads = []
                segs = 6
                cur = bp - rad_dir * (br * 0.3)
                r_start = max(0.05, br * (0.58 - tf * 0.16))
                for si in range(segs + 1):
                    st = si / segs
                    b_pts.append(cur.copy())
                    b_rads.append(r_start * math.pow(1.0 - st * 0.82, 0.9))
                    pitch = init_pitch - math.sin(st * math.pi) * 0.24 * (1.0 - tf * 0.5) + st * 0.34
                    step_dir = (rad_dir * math.cos(pitch) + Vector((0, 0, math.sin(pitch)))).normalized()
                    step_dir += Vector((-rad_dir.y, rad_dir.x, 0.0)) * self.rng.uniform(-0.18, 0.18)
                    cur += step_dir.normalized() * (b_len / segs)

                self._add_tube(b_pts, b_rads, 1, b_phase, 0.16, 0.65, v_tile=1.8)
                self.crown_centers.append((b_pts[-2].copy(), b_len * 0.52))

                # Secondary forked boughs fanning outward & slightly upward to form layered needle pads
                n_sec = max(3, int(round(b_len * 1.15)))
                for s_i in range(n_sec):
                    sf = 0.28 + (s_i / max(n_sec - 1, 1)) * 0.68
                    sp, sr, sd = self._sample_polyline(b_pts, b_rads, sf)
                    side_v = Vector((-sd.y, sd.x, 0.0)).normalized()
                    sgn = 1.0 if (s_i % 2 == 0) else -1.0
                    s_len = b_len * (0.42 - sf * 0.18) * self.rng.uniform(0.75, 1.25)
                    s_dir = (sd * 0.62 + side_v * (sgn * self.rng.uniform(0.55, 0.88)) + Vector((0, 0, self.rng.uniform(0.10, 0.38)))).normalized()
                    s_mid = sp + s_dir * (s_len * 0.52) + Vector((0, 0, -0.06))
                    s_end = sp + s_dir * s_len + Vector((0, 0, 0.14))
                    self._add_tube([sp, s_mid, s_end], [sr * 0.68, sr * 0.42, max(0.012, sr * 0.18)], 2, b_phase, 0.45, 0.86, v_tile=1.4)

                    # Tertiary twigs + long-needle 3D cupped fascicle fans!
                    n_twigs = 3 if sf < 0.82 else 2
                    for tw_i in range(n_twigs):
                        tw_f = 0.38 + (tw_i / max(n_twigs - 1, 1)) * 0.60
                        tp = s_mid.lerp(s_end, max(0.0, (tw_f - 0.5) * 2.0)) if tw_f > 0.5 else sp.lerp(s_mid, tw_f * 2.0)
                        t_side = Vector((-s_dir.y, s_dir.x, 0.0)).normalized()
                        tsgn = 1.0 if (tw_i % 2 == 0) else -1.0
                        t_dir = (s_dir * 0.72 + t_side * (tsgn * self.rng.uniform(0.35, 0.75)) + Vector((0, 0, self.rng.uniform(0.18, 0.48)))).normalized()
                        t_len = self.rng.uniform(0.35, 0.62)
                        te = tp + t_dir * t_len
                        self._add_tube([tp, te], [max(0.010, sr * 0.25), 0.008], 3, b_phase, 0.72, 0.96, v_tile=1.0)
                        # Place fanned 3D cupped Ponderosa needle bouquets at tertiary tips
                        self._add_sprig_fan(tp.lerp(te, 0.42), t_dir, Vector((0, 0, 1)), 0.96, 1.02, b_phase, 0.92, count=3, spread_deg=48.0, cup=0.18, arch=0.14)

                # Thick crowning bouquet at end of primary limb
                _, _, end_d = self._sample_polyline(b_pts, b_rads, 0.96)
                self._add_sprig_fan(b_pts[-1] - end_d * 0.25, (end_d + Vector((0, 0, 0.28))).normalized(), Vector((0, 0, 1)), 1.02, 1.10, b_phase, 0.96, count=3, spread_deg=46.0, cup=0.18, arch=0.14)

        # Flat-topped gnarled mature apex tuft
        top_p = t_pts[-1]
        for ai in range(6):
            ang = ai * 1.05 + self.rng.uniform(-0.2, 0.2)
            ad = Vector((math.cos(ang) * 0.62, math.sin(ang) * 0.62, 0.76)).normalized()
            self._add_sprig_fan(top_p - Vector((0, 0, 0.40)), ad, Vector((0, 0, 1)), 0.96, 1.04, 0.85, 0.95, count=3, spread_deg=38.0, cup=0.18, arch=0.12)

    def _build_douglas_fir(self):
        H = self.spec["height_m"]
        R0 = self.spec["trunk_radius_m"]
        c_start = self.spec["crown_start_frac"]
        cw = self.spec["crown_width_m"]
        lean = Vector((self.rng.uniform(-0.45, 0.45), self.rng.uniform(-0.45, 0.45)))
        t_pts, t_rad, lobes = self._make_trunk_curve(Vector((0, 0)), H, R0, lean, self.rng.uniform(0.18, 0.34), segs=16, flare_lobes=5)
        self._add_tube(t_pts, t_rad, 0, 0.08, 0.0, 0.24, v_tile=2.5)
        self.spec["_flare_lobes"] = lobes

        # Dead lower twigs
        for di in range(self.rng.randint(5, 8)):
            frac = self.rng.uniform(0.10, c_start + 0.05)
            bp, br, _ = self._sample_polyline(t_pts, t_rad, frac)
            az = di * 2.39996 + self.rng.uniform(-0.4, 0.4)
            dd = Vector((math.cos(az), math.sin(az), self.rng.uniform(-0.48, -0.16))).normalized()
            sl = self.rng.uniform(0.55, 1.45)
            self._add_tube([bp, bp + dd * sl], [br * 0.28, 0.014], 1, self.rng.random(), 0.06, 0.18, is_dead=True)

        # Sweeping graceful Douglas Fir whorls from bottom live crown to ragged feathered leader
        n_whorls = 16
        az_cur = self.rng.uniform(0.0, math.tau)
        for wi in range(n_whorls):
            tf = wi / max(n_whorls - 1, 1)
            frac = c_start + tf * (0.96 - c_start)
            # Soft natural conifer taper with organic jitter (NOT a laser-cut geometric cone!)
            env = math.pow(1.0 - tf * 0.88, 0.86) * (0.92 + 0.14 * math.sin(tf * 9.5 + self.spec["seed"]))
            n_limbs = 5 if tf < 0.60 else (4 if tf < 0.85 else 3)
            for li in range(n_limbs):
                if tf > 0.05 and tf < 0.90 and self.rng.random() < 0.08:
                    continue
                b_frac = max(0.16, min(0.98, frac + self.rng.uniform(-0.022, 0.022)))
                bp, br, _ = self._sample_polyline(t_pts, t_rad, b_frac)
                az_cur += (math.tau / n_limbs) + self.rng.uniform(-0.32, 0.32)
                b_len = max(0.85, cw * env * self.rng.uniform(0.74, 1.24))
                rad_dir = Vector((math.cos(az_cur), math.sin(az_cur), 0.0))
                b_phase = self.rng.random()
                # Classic Douglas fir signature: sweeping droop then upturned sunlit tip!
                droop = -0.52 * (1.0 - tf * 0.85)
                b_pts = []
                b_rads = []
                segs = 5
                cur = bp - rad_dir * (br * 0.25)
                r_start = max(0.032, br * (0.48 - tf * 0.14))
                for si in range(segs + 1):
                    st = si / segs
                    b_pts.append(cur.copy())
                    b_rads.append(r_start * math.pow(1.0 - st * 0.85, 0.88))
                    pitch = droop + st * (0.68 - tf * 0.12)
                    sd = (rad_dir * math.cos(pitch) + Vector((0, 0, math.sin(pitch)))).normalized()
                    cur += sd * (b_len / segs)
                self._add_tube(b_pts, b_rads, 1, b_phase, 0.18, 0.68, v_tile=1.6)
                self.crown_centers.append((b_pts[-2].copy(), b_len * 0.45))

                # Flat feathery lateral fir sprays hanging softly off the sweeping primary bough
                n_sec = max(2, int(round(b_len * 1.35)))
                for s_i in range(n_sec):
                    sf = 0.24 + (s_i / max(n_sec - 1, 1)) * 0.72
                    sp, sr, sd = self._sample_polyline(b_pts, b_rads, sf)
                    side_v = Vector((-sd.y, sd.x, 0.0)).normalized()
                    for sgn in (-1.0, 1.0):
                        if tf < 0.72 and self.rng.random() < 0.15:
                            continue
                        s_len = max(0.45, b_len * (0.44 - sf * 0.22) * self.rng.uniform(0.75, 1.18))
                        s_dir = (sd * 0.52 + side_v * (sgn * self.rng.uniform(0.68, 0.94)) + Vector((0, 0, self.rng.uniform(-0.24, 0.08)))).normalized()
                        s_end = sp + s_dir * s_len + Vector((0, 0, -0.05 * s_len))
                        if s_len > 0.75:
                            self._add_tube([sp, sp.lerp(s_end, 0.5), s_end], [sr * 0.60, sr * 0.35, 0.008], 2, b_phase, 0.46, 0.88, v_tile=1.2)
                        sw = 0.78 + (1.0 - tf) * 0.28
                        self._add_sprig_fan(sp.lerp(s_end, 0.45), s_dir, Vector((0, 0, 1)), sw, sw * 1.10, b_phase, 0.90, count=3, spread_deg=38.0, cup=0.16, arch=0.18)

                _, _, end_d = self._sample_polyline(b_pts, b_rads, 0.95)
                self._add_sprig_fan(b_pts[-1] - end_d * 0.18, (end_d + Vector((0, 0, 0.15))).normalized(), Vector((0, 0, 1)), 0.88, 0.98, b_phase, 0.95, count=3, spread_deg=34.0, cup=0.16, arch=0.14)

        # Feathered irregular spire leader
        top_p = t_pts[-1]
        for ai in range(5):
            ang = ai * 1.25 + self.rng.uniform(-0.2, 0.2)
            ad = Vector((math.cos(ang) * 0.36, math.sin(ang) * 0.36, 0.93)).normalized()
            self._add_sprig_fan(top_p - Vector((0, 0, 0.48)), ad, Vector((0, 0, 1)), 0.70, 0.82, 0.82, 0.96, count=2, spread_deg=26.0, cup=0.14, arch=0.08)

    def _build_quaking_aspen(self):
        n_stems = int(self.spec.get("multi_stem", 1))
        H_base = self.spec["height_m"]
        R_base = self.spec["trunk_radius_m"]
        c_start = self.spec["crown_start_frac"]
        cw = self.spec["crown_width_m"]
        self.spec["_flare_lobes"] = 4

        for st_i in range(n_stems):
            if n_stems == 1:
                base_xy = Vector((0, 0))
                lean = Vector((self.rng.uniform(-0.55, 0.55), self.rng.uniform(-0.55, 0.55)))
                H = H_base
                R0 = R_base
            else:
                ang = st_i * (math.tau / n_stems) + self.rng.uniform(-0.35, 0.35)
                base_xy = Vector((math.cos(ang) * 0.34, math.sin(ang) * 0.34))
                lean = Vector((math.cos(ang) * self.rng.uniform(1.1, 1.9), math.sin(ang) * self.rng.uniform(1.1, 1.9)))
                H = H_base * self.rng.uniform(0.76, 1.05)
                R0 = R_base * self.rng.uniform(0.84, 1.08)

            t_pts, t_rad, _ = self._make_trunk_curve(base_xy, H, R0, lean, self.rng.uniform(0.28, 0.52), segs=13, flare_lobes=4)
            self._add_tube(t_pts, t_rad, 0, 0.1 + st_i * 0.25, 0.0, 0.32, v_tile=2.2)

            # Steep ascending white-bark crooked limbs forming lush billowing fluttering crown lobes
            n_limbs = 18 if n_stems == 1 else 12
            az_cur = self.rng.uniform(0.0, math.tau)
            for li in range(n_limbs):
                tf = li / max(n_limbs - 1, 1)
                frac = c_start + tf * (0.93 - c_start)
                bp, br, _ = self._sample_polyline(t_pts, t_rad, frac)
                az_cur += 2.39996 + self.rng.uniform(-0.42, 0.42)
                env = math.sin(0.28 + tf * 2.55)
                b_len = max(1.1, (cw * (0.62 if n_stems > 1 else 0.82)) * env * self.rng.uniform(0.76, 1.24))
                b_phase = self.rng.random()
                rad_dir = Vector((math.cos(az_cur), math.sin(az_cur), 0.0))
                pitch0 = 0.52 + tf * 0.36 + self.rng.uniform(-0.12, 0.14)
                b_pts = []
                b_rads = []
                cur = bp
                r_s = max(0.024, br * 0.62)
                for si in range(5):
                    st = si / 4.0
                    b_pts.append(cur.copy())
                    b_rads.append(r_s * (1.0 - st * 0.78))
                    d = (rad_dir * math.cos(pitch0) + Vector((0, 0, math.sin(pitch0)))).normalized()
                    d += Vector((self.rng.uniform(-0.18, 0.18), self.rng.uniform(-0.18, 0.18), self.rng.uniform(-0.08, 0.16)))
                    cur += d.normalized() * (b_len / 4.0)
                self._add_tube(b_pts, b_rads, 1, b_phase, 0.22, 0.72, v_tile=1.6)
                self.crown_centers.append((b_pts[-1].copy(), b_len * 0.62))

                # Secondary forked crooked sub-limbs visible peeking through lush airy leaf sprays
                for s_i in range(5):
                    sf = 0.22 + s_i * 0.18
                    sp, sr, sd = self._sample_polyline(b_pts, b_rads, sf)
                    side_v = Vector((-sd.y, sd.x, 0.0)).normalized()
                    sgn = 1.0 if (s_i % 2 == 0) else -1.0
                    s_dir = (sd * 0.55 + side_v * (sgn * self.rng.uniform(0.55, 0.85)) + Vector((0, 0, self.rng.uniform(0.25, 0.65)))).normalized()
                    s_len = max(0.75, b_len * 0.50 * self.rng.uniform(0.75, 1.25))
                    s_end = sp + s_dir * s_len
                    self._add_tube([sp, s_end], [sr * 0.65, 0.010], 2, b_phase, 0.55, 0.90, v_tile=1.2)
                    self._add_sprig_fan(sp.lerp(s_end, 0.42), s_dir, Vector((0, 0, 1)), 1.02, 1.06, b_phase, 0.94, count=3, spread_deg=54.0, cup=0.16, arch=0.10)
                    self._add_sprig_fan(s_end - s_dir * 0.12, (s_dir + Vector((0, 0, 0.22))).normalized(), Vector((0, 0, 1)), 1.00, 1.04, b_phase, 0.98, count=4, spread_deg=60.0, cup=0.17, arch=0.12)

            top_p = t_pts[-1]
            for ai in range(6):
                ang = ai * 1.05 + self.rng.uniform(-0.3, 0.3)
                ad = Vector((math.cos(ang) * 0.48, math.sin(ang) * 0.48, 0.88)).normalized()
                self._add_sprig_fan(top_p - Vector((0, 0, 0.50)), ad, Vector((0, 0, 1)), 1.02, 1.06, 0.75, 0.98, count=3, spread_deg=52.0, cup=0.16, arch=0.10)

    def emit_lod_mesh(self, lod_idx):
        cfg = LOD_CONFIGS[lod_idx]
        rng = random.Random(self.spec["seed"] + lod_idx * 97)
        bm_wood = bmesh.new()
        bm_fol = bmesh.new()
        uv_w = bm_wood.loops.layers.uv.new("UVMap")
        uv_f = bm_fol.loops.layers.uv.new("UVMap")

        # Per-vertex metadata arrays stored cleanly during bmesh construction
        w_meta = {}  # bm_vert -> (flex, flutter, phase)
        f_meta = {}  # bm_vert -> (flex, flutter, phase, bent_normal_hint)

        flare_lobes = int(self.spec.get("_flare_lobes", 5))
        for tube in self.tubes:
            lvl = tube["level"]
            if lvl > cfg["min_level_wood"]:
                continue
            if tube["is_dead"] and lod_idx >= 2:
                continue
            sides = cfg["trunk_sides"] if lvl == 0 else (cfg["b1_sides"] if lvl == 1 else (cfg["b2_sides"] if lvl == 2 else cfg["b3_sides"]))
            if sides < 3:
                continue
            pts = tube["pts"]
            rads = tube["radii"]
            v_acc = 0.0
            rings = []
            for ri in range(len(pts)):
                p = pts[ri]
                r = rads[ri]
                if ri == 0:
                    tang = (pts[1] - pts[0])
                elif ri == len(pts) - 1:
                    tang = (pts[-1] - pts[-2])
                else:
                    tang = (pts[ri + 1] - pts[ri - 1])
                x_ax, y_ax, _ = ortho_frame(tang)
                if ri > 0:
                    v_acc += (p - pts[ri - 1]).length * (tube["v_tile"] / max(0.35, 2.0 * math.pi * max(r, 0.08)) * 0.42)
                frac = ri / max(len(pts) - 1, 1)
                flex = tube["flex0"] + (tube["flex1"] - tube["flex0"]) * frac
                ring = []
                for si in range(sides):
                    a = (si / sides) * math.tau
                    lobe = 1.0
                    if lvl == 0 and p.z < 1.8:
                        lobe += 0.24 * math.exp(-max(0.0, p.z + 0.3) * 1.4) * math.cos(flare_lobes * a + 0.4)
                    v_pos = p + (x_ax * math.cos(a) + y_ax * math.sin(a)) * (r * lobe)
                    bv = bm_wood.verts.new(v_pos)
                    w_meta[bv] = (flex, 0.0, tube["phase"])
                    ring.append((bv, si / sides, v_acc))
                rings.append(ring)

            for ri in range(len(rings) - 1):
                r0 = rings[ri]
                r1 = rings[ri + 1]
                for si in range(sides):
                    sj = (si + 1) % sides
                    u0 = si / sides
                    u1 = (si + 1) / sides
                    try:
                        f = bm_wood.faces.new((r0[si][0], r0[sj][0], r1[sj][0], r1[si][0]))
                        f.smooth = True
                        f.material_index = 0
                        uvs = ((u0, r0[si][2]), (u1, r0[sj][2]), (u1, r1[sj][2]), (u0, r1[si][2]))
                        for lp, uv in zip(f.loops, uvs):
                            lp[uv_w].uv = uv
                    except ValueError:
                        pass

        # Compute crown centroid for outward/upward bent foliage normals
        all_p = [s["pos"] for s in self.sprigs]
        crown_mid = sum(all_p, Vector((0, 0, 0))) / max(len(all_p), 1)
        crown_mid.z *= 0.88

        divs = cfg["sprig_divs"]  # 2 = curved 3x2 (8 tris) V-cupped sprig; 1 = 2x1 (4 tris) V-cupped sprig
        sc = cfg["sprig_scale"]
        keep = cfg["sprig_keep"]
        for sg in self.sprigs:
            if sg["keep_roll"] > keep:
                continue
            f_dir = sg["forward"]
            u_raw = sg["up"]
            side = f_dir.cross(u_raw)
            if side.length < 1e-4:
                side = Vector((1, 0, 0))
            side.normalize()
            up = side.cross(f_dir).normalized()
            w = sg["width"] * sc
            L = sg["length"] * sc
            cup = sg["cup"] * sc
            arch = sg["arch"] * sc
            pos = sg["pos"]

            # Build curved V-cupped grid: u in [0, 0.5, 1], v in [0..1] (divs+1 rows)
            grid = []
            for vi in range(divs + 1):
                v = vi / divs
                row = []
                for ui, u_val in enumerate((0.0, 0.5, 1.0)):
                    xc = (u_val - 0.5) * w
                    yc = v * L
                    # Arch droop along shoot + V-cup across shoot = true 3D volume from ALL angles!
                    zc = math.sin(v * math.pi) * arch - (v * v) * arch * 0.55 + abs(u_val - 0.5) * 2.0 * cup
                    vp = pos + side * xc + f_dir * yc + up * zc
                    bv = bm_fol.verts.new(vp)
                    out_n = (vp - crown_mid).normalized()
                    bent_n = (up * 0.42 + out_n * 0.65 + Vector((0, 0, 0.48))).normalized()
                    f_meta[bv] = (sg["flex"], 0.25 + 0.75 * v, sg["phase"], bent_n)
                    row.append((bv, u_val, v))
                grid.append(row)

            for vi in range(divs):
                for ui in range(2):
                    a = grid[vi][ui]
                    b = grid[vi][ui + 1]
                    c = grid[vi + 1][ui + 1]
                    d = grid[vi + 1][ui]
                    try:
                        f = bm_fol.faces.new((a[0], b[0], c[0], d[0]))
                        f.smooth = True
                        f.material_index = 1
                        for lp, uv in zip(f.loops, ((a[1], a[2]), (b[1], b[2]), (c[1], c[2]), (d[1], d[2]))):
                            lp[uv_f].uv = uv
                    except ValueError:
                        pass

        # Fast BVH ray-traced crown self-occlusion AO (LOD0 casts full BVH against foliage+wood)
        bvh_fol = BVHTree.FromBMesh(bm_fol, epsilon=0.001)
        bvh_wood = BVHTree.FromBMesh(bm_wood, epsilon=0.001)

        def compute_ao(pos, n_hint, is_fol):
            hits = 0.0
            max_d = 3.6 if is_fol else 4.2
            x_ax, y_ax, z_ax = ortho_frame(n_hint if n_hint.length > 0.1 else Vector((0, 0, 1)))
            for fd in FIB_DIRS:
                d = (x_ax * fd.x + y_ax * fd.y + z_ax * fd.z).normalized()
                orig = pos + d * 0.12
                hf = bvh_fol.ray_cast(orig, d, max_d)
                if hf[0] is not None:
                    hits += max(0.25, 1.0 - hf[3] / max_d) * 0.85
                    continue
                if not is_fol:
                    hw = bvh_wood.ray_cast(orig, d, max_d)
                    if hw[0] is not None:
                        hits += max(0.20, 1.0 - hw[3] / max_d) * 0.65
            occ = min(1.0, hits / len(FIB_DIRS) * 1.45)
            # Soft radial gradient protects interior richness without crushing silhouettes black
            radial_ao = 0.34 + 0.66 * min(1.0, (pos - crown_mid).length / max(2.2, self.spec["crown_width_m"] * 0.95))
            ao = (1.0 - occ * 0.72) * (0.62 + 0.38 * radial_ao)
            if not is_fol and pos.z < 1.8:
                ao *= 0.65 + 0.35 * max(0.0, pos.z / 1.8)
            return max(0.22, min(1.0, ao))

        # Convert wood & foliage into separate meshes, apply vertex colors & bent normals, then join cleanly
        def finalize_bm(bm, is_fol, mat_name, base_rgba):
            bm.normal_update()
            bmesh.ops.triangulate(bm, faces=bm.faces[:])
            mesh = bpy.data.meshes.new(mat_name)
            bm.to_mesh(mesh)
            # Preserve vertex meta in exact vertex index order before freeing bm
            bm.verts.ensure_lookup_table()
            bm.verts.index_update()
            ao_list = []
            flex_list = []
            flut_list = []
            ph_list = []
            custom_normals = []
            meta_map = f_meta if is_fol else w_meta
            for v in bm.verts:
                m = meta_map.get(v)
                if m is None:
                    ao_list.append(1.0); flex_list.append(0.0); flut_list.append(0.0); ph_list.append(0.5)
                    custom_normals.append(v.normal.copy())
                elif is_fol:
                    flex, flut, ph, bn = m
                    ao_list.append(compute_ao(v.co, bn, True))
                    flex_list.append(flex); flut_list.append(flut); ph_list.append(ph)
                    blended = (v.normal * 0.36 + bn * 0.64)
                    if blended.length < 1e-4:
                        blended = bn
                    custom_normals.append(blended.normalized())
                else:
                    flex, flut, ph = m
                    ao_list.append(compute_ao(v.co, v.normal, False))
                    flex_list.append(flex); flut_list.append(flut); ph_list.append(ph)
                    custom_normals.append(v.normal.copy())
            bm.free()

            # Write linear FLOAT_COLOR attribute (COLOR_0 in glTF 2.0, ZERO sRGB gamma trap!)
            ca = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain="POINT")
            for i in range(len(mesh.vertices)):
                ca.data[i].color = (ao_list[i], flex_list[i], flut_list[i], ph_list[i])
            mesh.color_attributes.active_color = ca
            mesh.color_attributes.render_color_index = 0

            # Smooth bent normals on foliage (and matching explicit normals on wood for safe join!)
            if hasattr(mesh, "normals_split_custom_set_from_vertices"):
                mesh.normals_split_custom_set_from_vertices(custom_normals)

            mat = make_slot_mat(mat_name, base_rgba)
            mesh.materials.clear()
            mesh.materials.append(mat)
            for poly in mesh.polygons:
                poly.material_index = 0
                poly.use_smooth = True
            return mesh

        m_wood = finalize_bm(bm_wood, False, "trunk", (0.28, 0.22, 0.16, 1.0))
        m_fol = finalize_bm(bm_fol, True, "foliage", (0.14, 0.24, 0.08, 1.0))

        obj_w = bpy.data.objects.new("trunk_obj", m_wood)
        obj_f = bpy.data.objects.new("foliage_obj", m_fol)
        bpy.context.collection.objects.link(obj_w)
        bpy.context.collection.objects.link(obj_f)

        # Ensure slot 0 = trunk, slot 1 = foliage on joined mesh
        bpy.ops.object.select_all(action="DESELECT")
        obj_w.select_set(True)
        obj_f.select_set(True)
        bpy.context.view_layer.objects.active = obj_w
        bpy.ops.object.join()
        joined = bpy.context.view_layer.objects.active
        joined.name = f"{self.spec['id']}_lod{lod_idx}"
        tris = sum(len(p.vertices) - 2 for p in joined.data.polygons)
        return joined, tris


def export_glb(obj, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    kwargs = dict(
        filepath=path,
        use_selection=True,
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_texcoords=True,
        export_normals=True,
        export_tangents=True,
        export_materials="EXPORT",
        export_attributes=True,
    )
    # Blender 4.2+ parameter name for vertex color export
    op_props = bpy.ops.export_scene.gltf.get_rna_type().properties.keys()
    if "export_vertex_color" in op_props:
        kwargs["export_vertex_color"] = "ACTIVE"
    if "export_all_vertex_colors" in op_props:
        kwargs["export_all_vertex_colors"] = False
    if "export_image_format" in op_props:
        kwargs["export_image_format"] = "NONE"
    bpy.ops.export_scene.gltf(**kwargs)


def generate_asset(spec, out_root):
    print(f"[GenTreeV4] Building {spec['id']} ({spec['species']} / {spec['variant']})...")
    builder = TreeBuilder(spec)
    builder.build_skeleton()
    baked_dir = os.path.join(out_root, "baked", spec["id"])
    os.makedirs(baked_dir, exist_ok=True)

    lods_res = {}
    tri_counts = {}
    size_kb = {}
    for lod_idx in (0, 1, 2):
        clear_scene()
        obj, tris = builder.emit_lod_mesh(lod_idx)
        glb_name = f"{spec['id']}_lod{lod_idx}.glb"
        glb_path = os.path.join(baked_dir, glb_name)
        export_glb(obj, glb_path)
        lods_res[f"lod{lod_idx}"] = f"res://UltraAssets/trees_v4/baked/{spec['id']}/{glb_name}"
        tri_counts[f"lod{lod_idx}"] = tris
        size_kb[f"lod{lod_idx}"] = round(os.path.getsize(glb_path) / 1024.0, 1)

    atlas = spec["foliage_atlas"]
    bp = spec["bark_prefix"]
    entry = {
        "id": spec["id"],
        "species": spec["species"],
        "variant": spec["variant"],
        "biomes": spec["biomes"],
        "height_m": spec["height_m"],
        "crown_radius_m": spec["crown_width_m"],
        "is_conifer": spec["is_conifer"],
        "bark_mode": spec["bark_mode"],
        "foliage_tint": spec["foliage_tint"],
        "bark_tint": spec["bark_tint"],
        "lods": lods_res,
        "tri_counts": tri_counts,
        "glb_kb": size_kb,
        "foliage_textures": {
            "albedo": f"res://UltraAssets/trees_v4/textures_v4/{atlas}/albedo.png",
            "normal": f"res://UltraAssets/trees_v4/textures_v4/{atlas}/normal.png",
            "roughness": f"res://UltraAssets/trees_v4/textures_v4/{atlas}/roughness.png",
            "thickness": f"res://UltraAssets/trees_v4/textures_v4/{atlas}/thickness.png",
            "ao": f"res://UltraAssets/trees_v4/textures_v4/{atlas}/ao.png",
        },
        "bark_textures": {
            "albedo": f"{bp}albedo.png",
            "normal": f"{bp}normal.png",
            "height": f"{bp}height.png",
            "roughness": f"{bp}roughness.png",
        },
        "provenance": "blender_4_5_3d_baked_twig_atlases+procedural_4lvl_skeleton",
        "license": "Proprietary / CC0-1.0 textures",
    }
    print(f"  -> tris LOD0={tri_counts['lod0']} ({size_kb['lod0']}KB), LOD1={tri_counts['lod1']} ({size_kb['lod1']}KB), LOD2={tri_counts['lod2']} ({size_kb['lod2']}KB)")
    return entry


def main():
    args = parse_args()
    out_root = os.path.abspath(args.out)
    os.makedirs(out_root, exist_ok=True)
    only = set(x.strip() for x in args.only.split(",") if x.strip())

    manifest_path = os.path.join(out_root, "tree_manifest_v4.json")
    manifest = {"version": 4, "assets": {}}
    if os.path.exists(manifest_path):
        with open(manifest_path, "r", encoding="utf-8") as fh:
            old = json.load(fh)
            if isinstance(old, dict) and isinstance(old.get("assets"), dict):
                manifest = old

    for spec in SPECIES_SPECS:
        if only and spec["id"] not in only and spec["species"] not in only:
            continue
        old_imp = manifest["assets"].get(spec["id"], {}).get("impostor")
        entry = generate_asset(spec, out_root)
        if old_imp:
            entry["impostor"] = old_imp
        manifest["assets"][spec["id"]] = entry

    manifest["asset_count"] = len(manifest["assets"])
    with open(manifest_path, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent="\t")
    print(f"[GenTreeV4] Wrote {manifest_path} ({manifest['asset_count']} assets)")


if __name__ == "__main__":
    main()
