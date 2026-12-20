import json
import math
import os
import subprocess
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import imageio_ffmpeg

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.abspath(os.path.join(BASE_DIR, "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "output")
CAREER_DIR = os.path.join(OUT_DIR, "career_showcase_assets")
WEB_IMG_DIR = os.path.join(REPO_ROOT, "web", "images")
ASSETS_IMG_DIR = os.path.join(REPO_ROOT, "assets", "images")

W, H = 1280, 720
FPS = 30

# Fonts
FONT_BOLD = r"C:\Windows\Fonts\segoeuib.ttf"
FONT_REG = r"C:\Windows\Fonts\segoeui.ttf"
FONT_DISP = r"C:\Windows\Fonts\bahnschrift.ttf"

# Brand Palette
BG_DARK = (10, 17, 24)
BG_DEEP = (6, 12, 18)
EMERALD = (16, 214, 128)
EMERALD_DIM = (12, 130, 82)
GOLD = (250, 198, 56)
CYAN = (56, 189, 248)
WHITE = (248, 250, 252)
SLATE = (180, 195, 210)
GLASS_BG = (10, 18, 28, 212)


def get_font(path: str, size: int) -> ImageFont.FreeTypeFont:
    try:
        return ImageFont.truetype(path, size)
    except Exception:
        return ImageFont.load_default()


def ease_out_cubic(x: float) -> float:
    x = max(0.0, min(1.0, x))
    return 1.0 - (1.0 - x) ** 3


def ease_in_out(x: float) -> float:
    x = max(0.0, min(1.0, x))
    return 3 * x * x - 2 * x * x * x


# Pre-generate sleek dark emerald-radial background canvas
def make_card_bg() -> np.ndarray:
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    cx, cy = W * 0.5, H * 0.45
    dist = np.sqrt(((xx - cx) / (W * 0.65)) ** 2 + ((yy - cy) / (H * 0.65)) ** 2)
    glow = np.clip(1.0 - dist, 0.0, 1.0) ** 2.2

    r = BG_DEEP[0] + glow * 14.0
    g = BG_DEEP[1] + glow * 46.0
    b = BG_DEEP[2] + glow * 34.0

    # Subtle diagonal grid lines
    grid_mask = (((xx.astype(np.int32) % 64) == 0) | ((yy.astype(np.int32) % 64) == 0)).astype(np.float32) * 0.06
    r += grid_mask * 30.0
    g += grid_mask * 120.0
    b += grid_mask * 90.0

    arr = np.stack([r, g, b], axis=2)
    return np.clip(arr, 0, 255).astype(np.uint8)


CARD_BG_ARR = make_card_bg()
APP_ICON = Image.open(os.path.join(WEB_IMG_DIR, "app_icon.png")).convert("RGBA")
SPLASH_IMG_PATH = os.path.join(ASSETS_IMG_DIR, "heckle_splash.png")
SPLASH_IMG = Image.open(SPLASH_IMG_PATH).convert("RGB") if os.path.exists(SPLASH_IMG_PATH) else None


def load_image_fit(path: str) -> Image.Image:
    im = Image.open(path).convert("RGB")
    # Ensure at least W x H with aspect-preserving cover crop
    iw, ih = im.size
    target_ar = W / H
    cur_ar = iw / ih
    if cur_ar > target_ar:
        new_w = int(ih * target_ar)
        x0 = (iw - new_w) // 2
        im = im.crop((x0, 0, x0 + new_w, ih))
    elif cur_ar < target_ar:
        new_h = int(iw / target_ar)
        y0 = (ih - new_h) // 2
        im = im.crop((0, y0, iw, y0 + new_h))
    return im.resize((W, H), Image.Resampling.LANCZOS)


class VideoClipCache:
    """Decode a video clip into a list of 1280x720 RGB numpy arrays (cached in memory)."""
    def __init__(self):
        self._cache = {}

    def get_frames(self, path: str, start_sec: float = 0.0, max_sec: float = 12.0) -> list:
        key = (path, start_sec, max_sec)
        if key in self._cache:
            return self._cache[key]
        cmd = [
            FFMPEG, "-ss", str(start_sec), "-t", str(max_sec),
            "-i", path,
            "-vf", f"scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},fps={FPS}",
            "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
        ]
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        frame_bytes = W * H * 3
        frames = []
        while True:
            raw = proc.stdout.read(frame_bytes)
            if len(raw) < frame_bytes:
                break
            frames.append(np.frombuffer(raw, dtype=np.uint8).reshape((H, W, 3)))
        proc.wait()
        if not frames:
            frames = [CARD_BG_ARR.copy()]
        self._cache[key] = frames
        print(f"  [CLIP] Loaded {os.path.basename(path)} ({len(frames)} frames)")
        return frames


CLIPS = VideoClipCache()
IMAGES = {}


def get_img(path: str) -> Image.Image:
    if path not in IMAGES:
        IMAGES[path] = load_image_fit(path)
    return IMAGES[path]


def draw_rounded_rect(draw: ImageDraw.ImageDraw, xy, radius, fill, outline=None, width=2):
    draw.rounded_rectangle(xy, radius=radius, fill=fill, outline=outline, width=width)


def render_title_card(
    t_local: float,
    dur: float,
    kicker: str,
    headline: str,
    subtitle: str,
    accent=EMERALD,
    show_logo: bool = False,
    cta_url: str = "",
    bg_blur_img: Image.Image = None,
) -> np.ndarray:
    """Animated kinetic broadcast title card."""
    p_in = ease_out_cubic(t_local / 0.45)
    p_sub = ease_out_cubic((t_local - 0.14) / 0.45)
    p_out = 1.0 - ease_in_out((t_local - (dur - 0.30)) / 0.30) if t_local > dur - 0.30 else 1.0

    if bg_blur_img is not None:
        base = bg_blur_img.copy()
        # Darken heavily so card text pops
        arr = (np.asarray(base, dtype=np.float32) * 0.24 + CARD_BG_ARR.astype(np.float32) * 0.76).astype(np.uint8)
        im = Image.fromarray(arr).convert("RGBA")
    else:
        im = Image.fromarray(CARD_BG_ARR.copy()).convert("RGBA")

    overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    # Animated light sweep bar across top/bottom
    bar_w = int(W * 0.72 * p_in)
    cx = W // 2
    draw.rectangle([cx - bar_w // 2, 118, cx + bar_w // 2, 122], fill=(*accent, int(230 * p_out)))
    draw.rectangle([cx - bar_w // 2, H - 118, cx + bar_w // 2, H - 114], fill=(*accent, int(140 * p_out)))

    y_cursor = 165

    if show_logo:
        logo_size = int(112 * (0.85 + 0.15 * p_in))
        logo_resized = APP_ICON.resize((logo_size, logo_size), Image.Resampling.LANCZOS)
        # Subtle glow behind icon
        draw_rounded_rect(
            draw,
            [cx - logo_size // 2 - 8, y_cursor - 8, cx + logo_size // 2 + 8, y_cursor + logo_size + 8],
            radius=24,
            fill=(*accent, int(55 * p_out)),
            outline=(*accent, int(200 * p_out)),
            width=3,
        )
        overlay.paste(logo_resized, (cx - logo_size // 2, y_cursor), logo_resized)
        y_cursor += logo_size + 28
    else:
        y_cursor = 210

    # Kicker pill
    if kicker:
        f_kick = get_font(FONT_BOLD, 22)
        kb = draw.textbbox((0, 0), kicker, font=f_kick)
        kw, kh = kb[2] - kb[0], kb[3] - kb[1]
        dy = int((1.0 - p_in) * 26)
        px, py = cx - kw // 2 - 22, y_cursor + dy
        draw_rounded_rect(
            draw,
            [px, py, px + kw + 44, py + kh + 18],
            radius=20,
            fill=(*accent, int(42 * p_out)),
            outline=(*accent, int(235 * p_out)),
            width=2,
        )
        draw.text((cx - kw // 2, py + 7), kicker, font=f_kick, fill=(*accent, int(255 * p_out)))
        y_cursor += kh + 42

    # Main headline (auto-wrap if needed)
    f_head = get_font(FONT_DISP, 74 if len(headline) <= 24 else 58)
    hb = draw.textbbox((0, 0), headline, font=f_head)
    hw, hh = hb[2] - hb[0], hb[3] - hb[1]
    dy_h = int((1.0 - p_in) * 34)
    # Shadow
    draw.text((cx - hw // 2 + 3, y_cursor + dy_h + 4), headline, font=f_head, fill=(0, 0, 0, int(170 * p_out)))
    draw.text((cx - hw // 2, y_cursor + dy_h), headline, font=f_head, fill=(*WHITE, int(255 * p_out)))
    y_cursor += hh + 24

    # Subtitle
    if subtitle:
        f_sub = get_font(FONT_REG, 30)
        sb = draw.textbbox((0, 0), subtitle, font=f_sub)
        sw, sh = sb[2] - sb[0], sb[3] - sb[1]
        dy_s = int((1.0 - p_sub) * 22)
        draw.text((cx - sw // 2, y_cursor + dy_s), subtitle, font=f_sub, fill=(*SLATE, int(245 * p_sub * p_out)))
        y_cursor += sh + 34

    # Optional CTA pill
    if cta_url:
        f_cta = get_font(FONT_BOLD, 28)
        cb = draw.textbbox((0, 0), cta_url, font=f_cta)
        cw, ch = cb[2] - cb[0], cb[3] - cb[1]
        bx = cx - cw // 2 - 30
        by = y_cursor + int((1.0 - p_sub) * 18)
        draw_rounded_rect(
            draw,
            [bx, by, bx + cw + 60, by + ch + 22],
            radius=24,
            fill=(*EMERALD, int(235 * p_sub * p_out)),
        )
        draw.text((cx - cw // 2, by + 9), cta_url, font=f_cta, fill=(8, 18, 14, int(255 * p_sub * p_out)))

    out = Image.alpha_composite(im, overlay).convert("RGB")
    return np.asarray(out, dtype=np.uint8)


def apply_ken_burns(img: Image.Image, progress: float, z0: float = 1.0, z1: float = 1.08,
                    pan_x: float = 0.0, pan_y: float = 0.0) -> np.ndarray:
    """Smooth zoom & pan on a 1280x720 image."""
    p = ease_in_out(progress)
    z = z0 + (z1 - z0) * p
    crop_w = W / z
    crop_h = H / z
    cx = W * 0.5 + pan_x * p * (W - crop_w) * 0.5
    cy = H * 0.5 + pan_y * p * (H - crop_h) * 0.5
    x0 = max(0.0, min(W - crop_w, cx - crop_w * 0.5))
    y0 = max(0.0, min(H - crop_h, cy - crop_h * 0.5))
    cropped = img.crop((x0, y0, x0 + crop_w, y0 + crop_h))
    resized = cropped.resize((W, H), Image.Resampling.BILINEAR)
    return np.asarray(resized, dtype=np.uint8)


def add_corner_pill(frame_arr: np.ndarray, badge: str, t_local: float, accent=EMERALD) -> np.ndarray:
    """Crisp commercial corner badge overlay."""
    if not badge:
        return frame_arr
    p = ease_out_cubic(t_local / 0.35)
    im = Image.fromarray(frame_arr).convert("RGBA")
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ov)

    f = get_font(FONT_BOLD, 22)
    bb = draw.textbbox((0, 0), badge, font=f)
    bw, bh = bb[2] - bb[0], bb[3] - bb[1]
    x = int(28 - (1.0 - p) * 40)
    y = 26
    draw_rounded_rect(
        draw,
        [x, y, x + bw + 44, y + bh + 20],
        radius=16,
        fill=(10, 18, 28, int(218 * p)),
        outline=(*accent, int(235 * p)),
        width=2,
    )
    # Glowing dot
    draw.ellipse([x + 14, y + (bh + 20) // 2 - 5, x + 24, y + (bh + 20) // 2 + 5], fill=(*accent, int(255 * p)))
    draw.text((x + 32, y + 8), badge, font=f, fill=(*WHITE, int(255 * p)))

    return np.asarray(Image.alpha_composite(im, ov).convert("RGB"), dtype=np.uint8)


def add_lower_third(frame_arr: np.ndarray, step_tag: str, title: str, desc: str,
                    t_local: float, accent=EMERALD) -> np.ndarray:
    """Sleek broadcast lower-third callout banner for the Walkthrough video."""
    p = ease_out_cubic(t_local / 0.40)
    im = Image.fromarray(frame_arr).convert("RGBA")
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ov)

    f_tag = get_font(FONT_BOLD, 17)
    f_title = get_font(FONT_BOLD, 27)
    f_desc = get_font(FONT_REG, 20)

    tb = draw.textbbox((0, 0), title, font=f_title)
    db = draw.textbbox((0, 0), desc, font=f_desc)
    box_w = min(W - 64, max(tb[2] - tb[0], db[2] - db[0]) + 72)
    box_h = 92
    x = 32
    y = int(H - box_h - 26 + (1.0 - p) * 40)

    draw_rounded_rect(
        draw,
        [x, y, x + box_w, y + box_h],
        radius=16,
        fill=(8, 15, 24, int(222 * p)),
        outline=(*accent, int(190 * p)),
        width=2,
    )
    # Left accent bar
    draw_rounded_rect(draw, [x + 10, y + 12, x + 16, y + box_h - 12], radius=3, fill=(*accent, int(255 * p)))

    # Step tag + Title
    tx = x + 30
    if step_tag:
        tag_b = draw.textbbox((0, 0), step_tag, font=f_tag)
        tw = tag_b[2] - tag_b[0]
        draw_rounded_rect(draw, [tx, y + 14, tx + tw + 18, y + 39], radius=8, fill=(*accent, int(45 * p)), outline=(*accent, int(210 * p)), width=1)
        draw.text((tx + 9, y + 16), step_tag, font=f_tag, fill=(*accent, int(255 * p)))
        draw.text((tx + tw + 28, y + 10), title, font=f_title, fill=(*WHITE, int(255 * p)))
    else:
        draw.text((tx, y + 12), title, font=f_title, fill=(*WHITE, int(255 * p)))

    draw.text((tx, y + 50), desc, font=f_desc, fill=(*SLATE, int(245 * p)))

    return np.asarray(Image.alpha_composite(im, ov).convert("RGB"), dtype=np.uint8)


def blend_transition(prev_frame: np.ndarray, curr_frame: np.ndarray, alpha: float, style: str = "fade") -> np.ndarray:
    alpha = max(0.0, min(1.0, alpha))
    a = ease_in_out(alpha)
    if style == "wipe":
        cut = int(W * a)
        out = prev_frame.copy()
        out[:, :cut] = curr_frame[:, :cut]
        # Thin glowing seam
        if 4 < cut < W - 4:
            out[:, cut - 3:cut + 3] = np.clip(
                out[:, cut - 3:cut + 3].astype(np.float32) * 0.4 + np.array(EMERALD, dtype=np.float32) * 0.6,
                0, 255
            ).astype(np.uint8)
        return out
    elif style == "slide":
        shift = int(W * (1.0 - a))
        out = prev_frame.copy()
        if shift < W:
            out[:, shift:] = curr_frame[:, :W - shift]
        return out
    else:
        return (prev_frame.astype(np.float32) * (1.0 - a) + curr_frame.astype(np.float32) * a).astype(np.uint8)


def render_timeline(scenes: list, total_dur: float, audio_wav: str, out_mp4: str):
    """
    Each scene dict:
      duration: float
      type: "card" | "image" | "video"
      transition: "fade" | "wipe" | "slide" (duration ~0.32s)
      ... type-specific fields ...
    """
    # Normalize scene durations to match total_dur exactly
    raw_sum = sum(s["duration"] for s in scenes)
    scale = total_dur / raw_sum
    for s in scenes:
        s["duration"] = s["duration"] * scale

    cmd = [
        FFMPEG, "-y",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
        "-i", audio_wav,
        "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-shortest",
        "-movflags", "+faststart",
        out_mp4
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

    total_frames = int(round(total_dur * FPS))
    # Precompute scene boundaries
    bounds = []
    cur = 0.0
    for s in scenes:
        bounds.append((cur, cur + s["duration"], s))
        cur += s["duration"]

    def eval_scene(sc, t_loc):
        dur = max(0.01, sc["duration"])
        prog = min(1.0, max(0.0, t_loc / dur))
        stype = sc["type"]
        if stype == "card":
            bg_im = get_img(sc["bg_img"]) if sc.get("bg_img") else None
            return render_title_card(
                t_loc, dur,
                kicker=sc.get("kicker", ""),
                headline=sc.get("headline", ""),
                subtitle=sc.get("subtitle", ""),
                accent=sc.get("accent", EMERALD),
                show_logo=sc.get("show_logo", False),
                cta_url=sc.get("cta_url", ""),
                bg_blur_img=bg_im,
            )
        elif stype == "image":
            im = get_img(sc["path"])
            frame = apply_ken_burns(
                im, prog,
                z0=sc.get("z0", 1.0), z1=sc.get("z1", 1.06),
                pan_x=sc.get("pan_x", 0.0), pan_y=sc.get("pan_y", 0.0),
            )
        elif stype == "video":
            frames = CLIPS.get_frames(sc["path"], sc.get("clip_start", 0.0), sc.get("clip_max", 12.0))
            idx = int(t_loc * FPS) % len(frames)
            frame = frames[idx]
        else:
            frame = CARD_BG_ARR.copy()

        if sc.get("pill"):
            frame = add_corner_pill(frame, sc["pill"], t_loc, accent=sc.get("accent", EMERALD))
        if sc.get("lower_third"):
            tag, title, desc = sc["lower_third"]
            frame = add_lower_third(frame, tag, title, desc, t_loc, accent=sc.get("accent", EMERALD))
        return frame

    trans_dur = 0.30
    for f_idx in range(total_frames):
        t = f_idx / FPS
        # Locate active scene
        s_idx = len(bounds) - 1
        for i, (t0, t1, _) in enumerate(bounds):
            if t0 <= t < t1:
                s_idx = i
                break
        t0, t1, sc = bounds[s_idx]
        t_loc = t - t0
        frame = eval_scene(sc, t_loc)

        # Blend with previous scene during transition window
        if s_idx > 0 and t_loc < trans_dur:
            p_t0, p_t1, p_sc = bounds[s_idx - 1]
            prev_frame = eval_scene(p_sc, p_sc["duration"] - 0.01)
            frame = blend_transition(prev_frame, frame, t_loc / trans_dur, style=sc.get("transition", "fade"))

        # Fade in from black at very start & fade out at very end
        if t < 0.35:
            frame = (frame.astype(np.float32) * (t / 0.35)).astype(np.uint8)
        elif t > total_dur - 0.65:
            rem = max(0.0, (total_dur - t) / 0.65)
            frame = (frame.astype(np.float32) * rem).astype(np.uint8)

        proc.stdin.write(frame.tobytes())
        if f_idx % (FPS * 10) == 0:
            print(f"    Rendering {os.path.basename(out_mp4)}: {t:.1f}s / {total_dur:.1f}s")

    proc.stdin.close()
    err = proc.stderr.read().decode("utf-8", errors="ignore")
    rc = proc.wait()
    if rc != 0:
        raise RuntimeError(f"ffmpeg failed ({rc}): {err[-600:]}")
    size_mb = os.path.getsize(out_mp4) / (1024 * 1024)
    print(f"  [DONE] {out_mp4} ({size_mb:.1f} MB, {total_dur:.1f}s)")


def build_promo_30s(manifest: dict):
    print("\n=== RENDERING VIDEO 1: 30s COMMERCIAL PROMO ===")
    total = manifest["promo_total"]
    p = lambda fn: os.path.join(BASE_DIR, fn)
    c = lambda fn: os.path.join(CAREER_DIR, fn)
    w = lambda fn: os.path.join(WEB_IMG_DIR, fn)

    scenes = [
        # 1. Punchy Intro Card
        {
            "type": "card", "duration": 3.0,
            "kicker": "FREE TO PLAY  •  NO SUBSCRIPTIONS",
            "headline": "HECKLE GOLF SIMULATOR",
            "subtitle": "Real Courses. Brutal Heckles. Pure Golf.",
            "show_logo": True, "accent": EMERALD,
            "bg_img": p("ui_main_menu.png"),
        },
        # 2. Live Driving Range Action
        {
            "type": "video", "duration": 3.3,
            "path": c("clip_range_drill.avi"), "clip_start": 4.2, "clip_max": 5.2,
            "pill": "LIVE LAUNCH MONITOR & TRACERS", "accent": EMERALD,
            "transition": "wipe",
        },
        # 3. Flash Card: 6,800+ Courses
        {
            "type": "card", "duration": 1.5,
            "kicker": "PLAY ANYWHERE ON EARTH",
            "headline": "6,800+ REAL COURSES",
            "subtitle": "Offline Cached + Live OpenStreetMap",
            "accent": GOLD, "transition": "slide",
        },
        # 4. OSM Downloader -> Course Play Tee View
        {
            "type": "image", "duration": 1.7,
            "path": p("ui_osm_downloader.png"), "z0": 1.0, "z1": 1.08,
            "pill": "OFFLINE CACHED & ONLINE OSM", "accent": GOLD,
            "transition": "fade",
        },
        {
            "type": "image", "duration": 1.8,
            "path": w("course_play_tee_view.png"), "z0": 1.0, "z1": 1.10, "pan_y": -0.2,
            "pill": "CHAMPIONSHIP 3D COURSE PLAY", "accent": EMERALD,
            "transition": "wipe",
        },
        # 5. Career Mode Card + Live Broadcast Gameplay
        {
            "type": "card", "duration": 1.3,
            "kicker": "AMATEUR TO PRO TOUR",
            "headline": "3-TIER CAREER MODE",
            "subtitle": "OWGR Rankings • Rivals • Trophy Vault",
            "accent": GOLD, "transition": "slide",
        },
        {
            "type": "image", "duration": 2.8,
            "path": w("career_broadcast.png"), "z0": 1.0, "z1": 1.08, "pan_y": -0.15,
            "pill": "BROADCAST TOURNAMENT PLAY", "accent": GOLD,
            "transition": "fade",
        },
        # 6. Multiplayer + Leaderboards
        {
            "type": "image", "duration": 1.8,
            "path": p("ui_multiplayer.png"), "z0": 1.0, "z1": 1.07,
            "pill": "LIVE ONLINE MULTIPLAYER", "accent": CYAN,
            "transition": "wipe",
        },
        {
            "type": "image", "duration": 1.7,
            "path": p("ui_leaderboards.png"), "z0": 1.0, "z1": 1.08,
            "pill": "GLOBAL LEADERBOARDS", "accent": GOLD,
            "transition": "slide",
        },
        # 7. Flash Card: 5 Arcade Mini-Games
        {
            "type": "card", "duration": 1.4,
            "kicker": "1–8 PLAYERS  •  PARTY FUN",
            "headline": "5 ARCADE MINI-GAMES",
            "subtitle": "Closest to Pin • Loft Control • Chipping • Putting",
            "accent": CYAN, "transition": "slide",
        },
        # 8. Rapid Mini-Game Action Cuts
        {
            "type": "video", "duration": 1.6,
            "path": p("clip_minigame_ctp.mp4"), "clip_start": 1.0, "clip_max": 4.0,
            "pill": "CLOSEST TO PIN", "accent": EMERALD,
            "transition": "wipe",
        },
        {
            "type": "video", "duration": 1.7,
            "path": p("clip_minigame_loft.mp4"), "clip_start": 0.5, "clip_max": 4.0,
            "pill": "LOFT CONTROL — SHATTER THE GLASS", "accent": GOLD,
            "transition": "wipe",
        },
        {
            "type": "video", "duration": 1.5,
            "path": p("clip_minigame_putting.mp4"), "clip_start": 0.3, "clip_max": 3.5,
            "pill": "PUTTING CHALLENGE", "accent": CYAN,
            "transition": "wipe",
        },
        # 9. Stats & Web Portal
        {
            "type": "image", "duration": 1.7,
            "path": p("ui_players_clubs.png"), "z0": 1.0, "z1": 1.07,
            "pill": "BAG YARDAGE & SHOT ANALYTICS", "accent": EMERALD,
            "transition": "fade",
        },
        {
            "type": "image", "duration": 1.6,
            "path": p("web_portal.png"), "z0": 1.0, "z1": 1.06,
            "pill": "SYNCED WEB PLAYER PORTAL", "accent": CYAN,
            "transition": "slide",
        },
        # 10. Outro CTA Card
        {
            "type": "card", "duration": 3.0,
            "kicker": "PLAY ON PC  •  MAC  •  ANDROID",
            "headline": "TEE IT UP FREE TODAY",
            "subtitle": "Heckle Golf Simulator — No Subscriptions Ever",
            "show_logo": True, "accent": EMERALD,
            "cta_url": "heckle-golf-sim.web.app",
            "transition": "fade",
        },
    ]

    out_mp4 = os.path.join(OUT_DIR, "heckle_golf_commercial_30s.mp4")
    render_timeline(scenes, total, manifest["promo_master"], out_mp4)


def build_walkthrough(manifest: dict):
    print("\n=== RENDERING VIDEO 2: STEP-BY-STEP APP WALKTHROUGH ===")
    total = manifest["walk_total"]
    segs = {s["id"]: s for s in manifest["walk_segments"]}
    p = lambda fn: os.path.join(BASE_DIR, fn)
    c = lambda fn: os.path.join(CAREER_DIR, fn)
    w = lambda fn: os.path.join(WEB_IMG_DIR, fn)

    def span(start_id: str, next_id: str = None) -> float:
        t0 = segs[start_id]["start"]
        t1 = segs[next_id]["start"] if next_id else total
        return max(1.0, t1 - t0)

    # Calculate exact visual budgets aligned with each narration segment
    d_intro = segs["w01_career_hub"]["start"]
    d_c1 = span("w01_career_hub", "w02_career_rivals")
    d_c2 = span("w02_career_rivals", "w03_career_vault")
    d_c3 = span("w03_career_vault", "w04_courses_select")

    d_crs1 = span("w04_courses_select", "w05_courses_osm")
    d_crs2 = span("w05_courses_osm", "w06_courses_play")
    d_crs3 = span("w06_courses_play", "w07_multi_host")

    d_m1 = span("w07_multi_host", "w08_multi_join")
    d_m2 = span("w08_multi_join", "w09_profile_overview")

    d_p1 = span("w09_profile_overview", "w10_profile_clubs")
    d_p2 = span("w10_profile_clubs", "w11_history")
    d_p3 = span("w11_history", "w12_web_portal")
    d_p4 = span("w12_web_portal", "w13_achievements")

    d_a1 = span("w13_achievements", "w14_leaderboards")
    d_a2 = span("w14_leaderboards", "w15_minigames_hub")

    d_mg1 = span("w15_minigames_hub", "w16_minigames_action")
    d_mg2 = span("w16_minigames_action", "w17_outro")
    d_outro = span("w17_outro", None)

    scenes = [
        # --- INTRO ---
        {
            "type": "card", "duration": 3.2,
            "kicker": "COMPLETE FEATURE WALKTHROUGH",
            "headline": "HECKLE GOLF SIMULATOR",
            "subtitle": "Your Step-by-Step Guide to Every Mode & Feature",
            "show_logo": True, "accent": EMERALD,
            "bg_img": p("ui_main_menu.png"),
        },
        {
            "type": "image", "duration": max(3.5, (d_intro - 3.2) * 0.55),
            "path": p("ui_main_menu.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("WELCOME", "The Clubhouse Hub", "Quick Rounds, Career Mode, Range, Multiplayer, Mini-Games & Stats"),
            "accent": EMERALD, "transition": "fade",
        },
        {
            "type": "video", "duration": max(3.0, (d_intro - 3.2) * 0.45),
            "path": c("clip_range_drill.avi"), "clip_start": 4.2, "clip_max": 5.2,
            "lower_third": ("LIVE SIM", "Launch Monitor & Ball Tracers", "Real-time ball speed, carry, spin, and live heckling commentary"),
            "accent": EMERALD, "transition": "wipe",
        },

        # --- STEP 1: CAREER MODE ---
        {
            "type": "card", "duration": 2.4,
            "kicker": "STEP 1 OF 6",
            "headline": "CAREER MODE",
            "subtitle": "Rise From Amateur Circuit to Tour Champion",
            "accent": GOLD, "transition": "slide",
        },
        {
            "type": "image", "duration": max(3.0, d_c1 - 2.4),
            "path": c("02_tour_central.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 1 • CAREER", "Tour Central", "Manage your 3-tier pro tour journey, OWGR ranking & earnings"),
            "accent": GOLD, "transition": "fade",
        },
        {
            "type": "image", "duration": d_c2 * 0.45,
            "path": c("05_rivals.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 1 • CAREER", "Season Schedule & Tour Rivals", "Compete across full seasons and head-to-head rivalries"),
            "accent": GOLD, "transition": "wipe",
        },
        {
            "type": "image", "duration": d_c2 * 0.55,
            "path": w("career_broadcast.png"), "z0": 1.0, "z1": 1.08, "pan_y": -0.12,
            "lower_third": ("STEP 1 • CAREER", "Broadcast Tournament Play", "Live tournament leaderboards, shot tracers & broadcast overlays"),
            "accent": GOLD, "transition": "fade",
        },
        {
            "type": "image", "duration": d_c3 * 0.50,
            "path": c("06_caddie_lab.png"), "z0": 1.0, "z1": 1.05,
            "lower_third": ("STEP 1 • CAREER", "Caddie Lab", "Dial in strategy and sharpen your skills between events"),
            "accent": GOLD, "transition": "wipe",
        },
        {
            "type": "image", "duration": d_c3 * 0.50,
            "path": c("03_vault.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 1 • CAREER", "Trophy Vault & Legacy", "Collect championship hardware and track your career history"),
            "accent": GOLD, "transition": "fade",
        },

        # --- STEP 2: DOWNLOADABLE COURSES (OFFLINE CACHED & ONLINE) ---
        {
            "type": "card", "duration": 2.4,
            "kicker": "STEP 2 OF 6",
            "headline": "REAL-WORLD COURSES",
            "subtitle": "6,883+ Offline Cached Courses & Live Online OSM Downloads",
            "accent": EMERALD, "transition": "slide",
        },
        {
            "type": "image", "duration": max(3.0, d_crs1 - 2.4),
            "path": p("ui_course_selector.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 2 • COURSES", "Course Selector", "Browse Real & Custom Courses, set Wind, Green Speed & Preview"),
            "accent": EMERALD, "transition": "fade",
        },
        {
            "type": "image", "duration": d_crs2,
            "path": p("ui_osm_downloader.png"), "z0": 1.0, "z1": 1.07,
            "lower_third": ("STEP 2 • OFFLINE & ONLINE", "OSM World Course Downloader", "6,883+ PGA & Major courses cached offline — or search online for any course!"),
            "accent": GOLD, "transition": "wipe",
        },
        {
            "type": "image", "duration": d_crs3 * 0.52,
            "path": w("course_play_tee_view.png"), "z0": 1.0, "z1": 1.08,
            "lower_third": ("STEP 2 • COURSES", "Step Onto the First Tee", "Realistic fairways, bunkers, water hazards & dynamic skies"),
            "accent": EMERALD, "transition": "fade",
        },
        {
            "type": "image", "duration": d_crs3 * 0.48,
            "path": w("course_play_overhead_map.png"), "z0": 1.0, "z1": 1.07,
            "lower_third": ("STEP 2 • COURSES", "Tactical GPS Overhead Map", "Plan your layups, target rings, and approach shots"),
            "accent": EMERALD, "transition": "wipe",
        },

        # --- STEP 3: ONLINE MULTIPLAYER ---
        {
            "type": "card", "duration": 2.2,
            "kicker": "STEP 3 OF 6",
            "headline": "ONLINE MULTIPLAYER",
            "subtitle": "Host Live Matches or Join Friends by Code",
            "accent": CYAN, "transition": "slide",
        },
        {
            "type": "image", "duration": max(3.0, d_m1 - 2.2),
            "path": p("ui_multiplayer.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 3 • MULTIPLAYER", "Host a Live Match or Tournament", "Pick any course, 9 or 18 holes, wind, green speed & visibility"),
            "accent": CYAN, "transition": "fade",
        },
        {
            "type": "image", "duration": d_m2,
            "path": p("ui_multiplayer_join.png"), "z0": 1.0, "z1": 1.07,
            "lower_third": ("STEP 3 • MULTIPLAYER", "Instant 6-Character Join Code", "Share your code and tee off live with friends anywhere"),
            "accent": CYAN, "transition": "wipe",
        },

        # --- STEP 4: PLAYER PROFILE, SHOT HISTORY & WEBSITE PORTAL ---
        {
            "type": "card", "duration": 2.4,
            "kicker": "STEP 4 OF 6",
            "headline": "PROFILE, SHOTS & WEB PORTAL",
            "subtitle": "Cloud-Synced Club Telemetry & Round History Anywhere",
            "accent": EMERALD, "transition": "slide",
        },
        {
            "type": "image", "duration": max(3.0, d_p1 - 2.4),
            "path": p("ui_players.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 4 • PROFILE", "Player Locker Room", "Cloud profile sync, lifetime bests & 1-click Email Profile Reports"),
            "accent": EMERALD, "transition": "fade",
        },
        {
            "type": "image", "duration": d_p2,
            "path": p("ui_players_clubs.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 4 • SHOT HISTORY", "Bag Yardage Ladder & Club Telemetry", "Carry, rollout, inter-club gaps, ball speed & spin for every club"),
            "accent": EMERALD, "transition": "wipe",
        },
        {
            "type": "image", "duration": d_p3,
            "path": p("ui_history.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 4 • SESSION ARCHIVE", "Scorecards, Shot Review & Resume", "Inspect every past round or jump right back in where you left off"),
            "accent": CYAN, "transition": "wipe",
        },
        {
            "type": "image", "duration": d_p4 * 0.65,
            "path": p("web_portal.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 4 • WEBSITE", "Heckle Golf Web Player Portal", "heckle-golf-sim.web.app/portal — view rounds & club stats on any device"),
            "accent": EMERALD, "transition": "slide",
        },
        {
            "type": "image", "duration": d_p4 * 0.35,
            "path": p("web_home.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 4 • WEBSITE", "Synced Across All Your Devices", "Sign in with Google or email to track trends & manage linked sims"),
            "accent": EMERALD, "transition": "fade",
        },

        # --- STEP 5: ACHIEVEMENTS & LEADERBOARDS ---
        {
            "type": "card", "duration": 2.2,
            "kicker": "STEP 5 OF 6",
            "headline": "ACHIEVEMENTS & LEADERBOARDS",
            "subtitle": "Unlock 32 Milestones & Climb Global Rankings",
            "accent": GOLD, "transition": "slide",
        },
        {
            "type": "image", "duration": max(3.0, d_a1 - 2.2),
            "path": p("ui_players_achievements.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 5 • ACHIEVEMENTS", "32 Unlockable Achievements", "First Par, Birdie, Eagle, Ace Master, Sub-90 Club & Scratch Golfer"),
            "accent": GOLD, "transition": "fade",
        },
        {
            "type": "image", "duration": d_a2 * 0.52,
            "path": p("ui_leaderboards.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 5 • LEADERBOARDS", "Global Leaderboards (In-App)", "Daily, Weekly, Monthly & All-Time — Longest Drive, Putt, Low Scores & Wins"),
            "accent": GOLD, "transition": "wipe",
        },
        {
            "type": "image", "duration": d_a2 * 0.48,
            "path": p("web_leaderboards.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 5 • LEADERBOARDS", "Live Public Web Leaderboards", "Check global standings anytime at heckle-golf-sim.web.app/leaderboards"),
            "accent": EMERALD, "transition": "wipe",
        },

        # --- STEP 6: MINI-GAMES ---
        {
            "type": "card", "duration": 2.2,
            "kicker": "STEP 6 OF 6",
            "headline": "ARCADE MINI-GAMES",
            "subtitle": "5 High-Energy Skill Challenges for 1–8 Players",
            "accent": CYAN, "transition": "slide",
        },
        {
            "type": "image", "duration": max(3.0, d_mg1 - 2.2),
            "path": p("ui_minigames_menu.png"), "z0": 1.0, "z1": 1.06,
            "lower_third": ("STEP 6 • MINI-GAMES", "Arcade & Skills Hub", "Putting, Chipping, Loft Control, Shape Practice & Closest to Pin"),
            "accent": CYAN, "transition": "fade",
        },
        {
            "type": "video", "duration": d_mg2 * 0.27,
            "path": p("clip_minigame_ctp.mp4"), "clip_start": 0.5, "clip_max": 5.5,
            "lower_third": ("MINI-GAME", "Closest to Pin", "Dart your irons inside concentric scoring rings from 50–200 yards"),
            "accent": EMERALD, "transition": "wipe",
        },
        {
            "type": "video", "duration": d_mg2 * 0.27,
            "path": p("clip_minigame_loft.mp4"), "clip_start": 0.4, "clip_max": 5.0,
            "lower_third": ("MINI-GAME", "Loft Control", "Control launch angle to shatter all 9 glass panes 100 yards out!"),
            "accent": GOLD, "transition": "wipe",
        },
        {
            "type": "image", "duration": d_mg2 * 0.22,
            "path": w("chipping_practice_minigame.png"), "z0": 1.0, "z1": 1.08,
            "lower_third": ("MINI-GAME", "Chipping Practice", "Land 7 custom floating island greens with sandtraps & docks"),
            "accent": CYAN, "transition": "fade",
        },
        {
            "type": "video", "duration": d_mg2 * 0.24,
            "path": p("clip_minigame_putting.mp4"), "clip_start": 0.2, "clip_max": 4.0,
            "lower_third": ("MINI-GAME", "Putting Practice", "Read undulating greens across 8 target holes — solo or race friends!"),
            "accent": EMERALD, "transition": "wipe",
        },

        # --- OUTRO ---
        {
            "type": "card", "duration": d_outro,
            "kicker": "100% FREE TO PLAY  •  NO SUBSCRIPTIONS",
            "headline": "HECKLE GOLF SIMULATOR",
            "subtitle": "Download Now & Track Every Shot Online",
            "show_logo": True, "accent": EMERALD,
            "cta_url": "heckle-golf-sim.web.app",
            "bg_img": p("ui_main_menu.png"),
            "transition": "fade",
        },
    ]

    out_mp4 = os.path.join(OUT_DIR, "heckle_golf_walkthrough.mp4")
    render_timeline(scenes, total, manifest["walk_master"], out_mp4)


def main():
    manifest_path = os.path.join(BASE_DIR, "audio", "manifest.json")
    with open(manifest_path, "r", encoding="utf-8") as f:
        manifest = json.load(f)

    mode = sys.argv[1] if len(sys.argv) > 1 else "all"
    if mode in ("all", "promo"):
        build_promo_30s(manifest)
    if mode in ("all", "walkthrough"):
        build_walkthrough(manifest)


if __name__ == "__main__":
    main()
