#!/usr/bin/env python3
"""Builds clean labeled Phase 3 visual evidence composites:
  1. Labels the 6-Biome Botanical Matrix rendered by capture_phase3_evidence.gd
  2. Stitches Coeur d'Alene Hole 1 2D satellite minimap side-by-side with 3D Tee View
"""
import os
from PIL import Image, ImageDraw, ImageFont

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO, "captures", "phase3")
APPDATA_CDA = os.path.join(
    os.environ.get("APPDATA", ""),
    "Godot", "app_userdata", "Heckle Golf Simulator", "Courses",
    "The_Coeur_d'Alene_Resort_Golf_Course"
)


def load_font(sz: int):
    for fp in [
        "C:/Windows/Fonts/segoeuib.ttf",
        "C:/Windows/Fonts/arialbd.ttf",
        "C:/Windows/Fonts/arial.ttf",
    ]:
        if os.path.exists(fp):
            return ImageFont.truetype(fp, sz)
    return ImageFont.load_default()


def label_biome_matrix():
    p = os.path.join(OUT_DIR, "phase3_6biome_matrix.png")
    if not os.path.exists(p):
        print(f"SKIP: {p} not found")
        return
    im = Image.open(p).convert("RGB")
    dr = ImageDraw.Draw(im)
    font_t = load_font(22)
    font_s = load_font(14)
    labels = [
        ("1. PNW / Alpine", "Ponderosa Pine • Douglas Fir • Blue Spruce • Quaking Aspen"),
        ("2. Temperate Parkland", "White Oak • Sugar Maple • White Pine • Weeping Willow"),
        ("3. Coastal Links / Heathland", "Monterey Cypress • Scots Pine • Gorse • Heather"),
        ("4. Southeast / Subtropical", "Southern Live Oak • Sabal Palm • Saw Palmetto • Azalea"),
        ("5. Desert / Canyon", "Saguaro • Palo Verde • Mesquite • Yucca/Agave • Cholla"),
        ("6. Boreal / Nordic", "Norway Spruce • Scots Pine • Silver Birch • Heather"),
    ]
    cw, ch = 640, 360
    for i, (t, s) in enumerate(labels):
        cx, cy = (i % 3) * cw, (i // 3) * ch
        dr.rectangle((cx, cy, cx + cw, cy + 52), fill=(12, 18, 22))
        dr.text((cx + 12, cy + 6), t, fill=(240, 248, 245), font=font_t)
        dr.text((cx + 12, cy + 31), s, fill=(185, 215, 195), font=font_s)
        dr.rectangle((cx, cy, cx + cw - 1, cy + ch - 1), outline=(45, 70, 62), width=2)
    out = os.path.join(OUT_DIR, "phase3_6biome_matrix_labeled.png")
    im.save(out)
    print(f"Saved {out}")


def build_minimap_audit():
    mm_p = os.path.join(APPDATA_CDA, "aerial_hole_1.png")
    v3d_p = os.path.join(OUT_DIR, "cda_01_midday.png")
    if not (os.path.exists(mm_p) and os.path.exists(v3d_p)):
        print(f"SKIP minimap audit: mm={os.path.exists(mm_p)}, v3d={os.path.exists(v3d_p)}")
        return
    mm = Image.open(mm_p).convert("RGB")
    v3d = Image.open(v3d_p).convert("RGB")
    h = 720
    mm_w = int(mm.width * (h / mm.height))
    v3d_w = int(v3d.width * (h / v3d.height))
    mm_r = mm.resize((mm_w, h), Image.LANCZOS)
    v3d_r = v3d.resize((v3d_w, h), Image.LANCZOS)
    pad = 16
    head = 46
    comp = Image.new("RGB", (mm_w + v3d_w + pad * 3, h + head + pad * 2), (14, 18, 22))
    comp.paste(mm_r, (pad, head + pad))
    comp.paste(v3d_r, (mm_w + pad * 2, head + pad))
    dr = ImageDraw.Draw(comp)
    f = load_font(22)
    dr.text((pad, 12), "Coeur d'Alene Hole 1 — 2D Satellite Minimap", fill=(230, 245, 235), font=f)
    dr.text((mm_w + pad * 2, 12), "Phase 3 Ultra 3D View (PNW Conifers + Impostor Forest Hills)", fill=(230, 245, 235), font=f)
    out = os.path.join(OUT_DIR, "phase3_cda_minimap_vs_3d.png")
    comp.save(out)
    print(f"Saved {out}")


if __name__ == "__main__":
    os.makedirs(OUT_DIR, exist_ok=True)
    label_biome_matrix()
    build_minimap_audit()
