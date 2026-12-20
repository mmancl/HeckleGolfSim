import json
import math
import os
import subprocess
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import imageio_ffmpeg

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.abspath(os.path.join(BASE_DIR, "..", ".."))
OUT_DIR = os.path.join(REPO_ROOT, "output")
CAREER_DIR = os.path.join(OUT_DIR, "career_showcase_assets")
WEB_IMG_DIR = os.path.join(REPO_ROOT, "web", "images")

W, H = 1280, 720
FPS = 30

FONT_BOLD = r"C:\Windows\Fonts\segoeuib.ttf"
FONT_REG = r"C:\Windows\Fonts\segoeui.ttf"
FONT_DISP = r"C:\Windows\Fonts\bahnschrift.ttf"

BG_DEEP = (6, 12, 18)
EMERALD = (16, 214, 128)
GOLD = (250, 198, 56)
CYAN = (56, 189, 248)
WHITE = (248, 250, 252)
SLATE = (188, 202, 218)


def get_font(path: str, size: int) -> ImageFont.FreeTypeFont:
    try:
        return ImageFont.truetype(path, size)
    except Exception:
        return ImageFont.load_default()


def ease_out(x: float) -> float:
    x = max(0.0, min(1.0, x))
    return 1.0 - (1.0 - x) ** 3


def ease_io(x: float) -> float:
    x = max(0.0, min(1.0, x))
    return 3 * x * x - 2 * x * x * x


def make_card_bg() -> np.ndarray:
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    dist = np.sqrt(((xx - W * 0.5) / (W * 0.65)) ** 2 + ((yy - H * 0.45) / (H * 0.65)) ** 2)
    glow = np.clip(1.0 - dist, 0.0, 1.0) ** 2.2
    r = BG_DEEP[0] + glow * 14.0
    g = BG_DEEP[1] + glow * 46.0
    b = BG_DEEP[2] + glow * 34.0
    grid = (((xx.astype(np.int32) % 64) == 0) | ((yy.astype(np.int32) % 64) == 0)).astype(np.float32) * 0.055
    arr = np.stack([r + grid * 30.0, g + grid * 120.0, b + grid * 90.0], axis=2)
    return np.clip(arr, 0, 255).astype(np.uint8)


CARD_BG = make_card_bg()
APP_ICON = Image.open(os.path.join(WEB_IMG_DIR, "app_icon.png")).convert("RGBA")
IMG_CACHE = {}


def load_img_fit(path: str) -> Image.Image:
    if path in IMG_CACHE:
        return IMG_CACHE[path]
    im = Image.open(path).convert("RGB")
    iw, ih = im.size
    tar = W / H
    cur = iw / ih
    if cur > tar:
        nw = int(ih * tar)
        x0 = (iw - nw) // 2
        im = im.crop((x0, 0, x0 + nw, ih))
    elif cur < tar:
        nh = int(iw / tar)
        y0 = (ih - nh) // 2
        im = im.crop((0, y0, iw, y0 + nh))
    im = im.resize((W, H), Image.Resampling.LANCZOS)
    IMG_CACHE[path] = im
    return im


def load_clip_frames(path: str, start_sec: float = 0.0, max_sec: float = 15.0) -> list:
    cmd = [
        FFMPEG, "-ss", str(start_sec), "-t", str(max_sec),
        "-i", path,
        "-vf", f"scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},fps={FPS}",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
    ]
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    fb = W * H * 3
    frames = []
    while True:
        raw = proc.stdout.read(fb)
        if len(raw) < fb:
            break
        frames.append(np.frombuffer(raw, dtype=np.uint8).reshape((H, W, 3)))
    proc.wait()
    if not frames:
        frames = [CARD_BG.copy()]
    print(f"  [CLIP] {os.path.basename(path)} -> {len(frames)} frames")
    return frames


def draw_rr(draw: ImageDraw.ImageDraw, xy, r, fill, outline=None, width=2):
    draw.rounded_rectangle(xy, radius=r, fill=fill, outline=outline, width=width)


def render_title_card(t_loc: float, dur: float, kicker: str, headline: str, subtitle: str,
                      accent=EMERALD, show_logo: bool = False, cta_url: str = "") -> np.ndarray:
    p_in = ease_out(t_loc / 0.38)
    p_sub = ease_out((t_loc - 0.12) / 0.38)
    p_out = 1.0 - ease_io((t_loc - (dur - 0.25)) / 0.25) if t_loc > dur - 0.25 else 1.0

    im = Image.fromarray(CARD_BG.copy()).convert("RGBA")
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ov)

    cx = W // 2
    bw = int(W * 0.72 * p_in)
    draw.rectangle([cx - bw // 2, 118, cx + bw // 2, 122], fill=(*accent, int(235 * p_out)))
    draw.rectangle([cx - bw // 2, H - 118, cx + bw // 2, H - 114], fill=(*accent, int(140 * p_out)))

    y = 160 if show_logo else 210
    if show_logo:
        sz = int(110 * (0.85 + 0.15 * p_in))
        ic = APP_ICON.resize((sz, sz), Image.Resampling.LANCZOS)
        draw_rr(draw, [cx - sz // 2 - 8, y - 8, cx + sz // 2 + 8, y + sz + 8], 22,
                fill=(*accent, int(55 * p_out)), outline=(*accent, int(210 * p_out)), width=3)
        ov.paste(ic, (cx - sz // 2, y), ic)
        y += sz + 26

    if kicker:
        fk = get_font(FONT_BOLD, 22)
        kb = draw.textbbox((0, 0), kicker, font=fk)
        kw, kh = kb[2] - kb[0], kb[3] - kb[1]
        dy = int((1.0 - p_in) * 24)
        draw_rr(draw, [cx - kw // 2 - 22, y + dy, cx + kw // 2 + 22, y + dy + kh + 18], 20,
                fill=(*accent, int(44 * p_out)), outline=(*accent, int(235 * p_out)), width=2)
        draw.text((cx - kw // 2, y + dy + 7), kicker, font=fk, fill=(*accent, int(255 * p_out)))
        y += kh + 40

    fh = get_font(FONT_DISP, 74 if len(headline) <= 24 else 58)
    hb = draw.textbbox((0, 0), headline, font=fh)
    hw, hh = hb[2] - hb[0], hb[3] - hb[1]
    dyh = int((1.0 - p_in) * 30)
    draw.text((cx - hw // 2 + 3, y + dyh + 4), headline, font=fh, fill=(0, 0, 0, int(170 * p_out)))
    draw.text((cx - hw // 2, y + dyh), headline, font=fh, fill=(*WHITE, int(255 * p_out)))
    y += hh + 24

    if subtitle:
        fs = get_font(FONT_REG, 30)
        sb = draw.textbbox((0, 0), subtitle, font=fs)
        sw, sh = sb[2] - sb[0], sb[3] - sb[1]
        dys = int((1.0 - p_sub) * 20)
        draw.text((cx - sw // 2, y + dys), subtitle, font=fs, fill=(*SLATE, int(245 * p_sub * p_out)))
        y += sh + 32

    if cta_url:
        fc = get_font(FONT_BOLD, 28)
        cb = draw.textbbox((0, 0), cta_url, font=fc)
        cw, ch = cb[2] - cb[0], cb[3] - cb[1]
        by = y + int((1.0 - p_sub) * 16)
        draw_rr(draw, [cx - cw // 2 - 30, by, cx + cw // 2 + 30, by + ch + 22], 24,
                fill=(*EMERALD, int(238 * p_sub * p_out)))
        draw.text((cx - cw // 2, by + 9), cta_url, font=fc, fill=(8, 18, 14, int(255 * p_sub * p_out)))

    return np.asarray(Image.alpha_composite(im, ov).convert("RGB"), dtype=np.uint8)


def add_corner_pill(frame: np.ndarray, badge: str, t_loc: float, accent=EMERALD, pos="bottom_left") -> np.ndarray:
    if not badge:
        return frame
    p = ease_out(t_loc / 0.30)
    im = Image.fromarray(frame).convert("RGBA")
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ov)

    f = get_font(FONT_BOLD, 22)
    bb = draw.textbbox((0, 0), badge, font=f)
    bw, bh = bb[2] - bb[0], bb[3] - bb[1]
    x = int(28 - (1.0 - p) * 36)
    y = H - bh - 46 if pos == "bottom_left" else 24
    draw_rr(draw, [x, y, x + bw + 44, y + bh + 20], 16,
            fill=(8, 16, 26, int(222 * p)), outline=(*accent, int(240 * p)), width=2)
    draw.ellipse([x + 14, y + (bh + 20) // 2 - 5, x + 24, y + (bh + 20) // 2 + 5], fill=(*accent, int(255 * p)))
    draw.text((x + 32, y + 8), badge, font=f, fill=(*WHITE, int(255 * p)))
    return np.asarray(Image.alpha_composite(im, ov).convert("RGB"), dtype=np.uint8)


def draw_popup_card(frame: np.ndarray, tag: str, title: str, desc: str, alpha: float,
                    accent=EMERALD, corner="bottom_left") -> np.ndarray:
    """Floating popup card over continuous live gameplay (smooth slide + fade)."""
    if alpha <= 0.01:
        return frame
    a = ease_out(alpha)
    im = Image.fromarray(frame).convert("RGBA")
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ov)

    ftag = get_font(FONT_BOLD, 16)
    ftitle = get_font(FONT_BOLD, 25)
    fdesc = get_font(FONT_REG, 19)

    tb = draw.textbbox((0, 0), title, font=ftitle)
    db = draw.textbbox((0, 0), desc, font=fdesc)
    box_w = min(W - 60, max(tb[2] - tb[0] + 150, db[2] - db[0] + 64))
    box_h = 86

    if corner == "bottom_left":
        x = 28
        y = int(H - box_h - 22 + (1.0 - a) * 34)
    elif corner == "top_right":
        x = W - box_w - 28
        y = int(20 - (1.0 - a) * 30)
    else:
        x = 28
        y = int(20 - (1.0 - a) * 30)

    draw_rr(draw, [x, y, x + box_w, y + box_h], 15,
            fill=(8, 15, 24, int(228 * a)), outline=(*accent, int(210 * a)), width=2)
    draw_rr(draw, [x + 10, y + 12, x + 16, y + box_h - 12], 3, fill=(*accent, int(255 * a)))

    tx = x + 28
    tag_b = draw.textbbox((0, 0), tag, font=ftag)
    tw = tag_b[2] - tag_b[0]
    draw_rr(draw, [tx, y + 13, tx + tw + 16, y + 36], 8,
            fill=(*accent, int(48 * a)), outline=(*accent, int(220 * a)), width=1)
    draw.text((tx + 8, y + 15), tag, font=ftag, fill=(*accent, int(255 * a)))
    draw.text((tx + tw + 26, y + 9), title, font=ftitle, fill=(*WHITE, int(255 * a)))
    draw.text((tx, y + 48), desc, font=fdesc, fill=(*SLATE, int(248 * a)))

    return np.asarray(Image.alpha_composite(im, ov).convert("RGB"), dtype=np.uint8)


def draw_web_pip(frame: np.ndarray, img_path: str, url_label: str, alpha: float, accent=EMERALD) -> np.ndarray:
    """Floating browser Picture-in-Picture popup card showing the Heckle Golf website over the continuous game!"""
    if alpha <= 0.01:
        return frame
    a = ease_out(alpha)
    im = Image.fromarray(frame).convert("RGBA")
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(ov)

    pw, ph = 520, 320
    header_h = 34
    x = int(W - pw - 26 + (1.0 - a) * 50)
    y = H - ph - header_h - 24

    # Shadow & browser frame
    draw_rr(draw, [x - 4, y - 4, x + pw + 4, y + ph + header_h + 4], 16,
            fill=(6, 12, 20, int(238 * a)), outline=(*accent, int(235 * a)), width=3)
    # Browser traffic lights + URL bar
    draw.ellipse([x + 12, y + 11, x + 22, y + 21], fill=(239, 68, 68, int(230 * a)))
    draw.ellipse([x + 28, y + 11, x + 38, y + 21], fill=(250, 204, 21, int(230 * a)))
    draw.ellipse([x + 44, y + 11, x + 54, y + 21], fill=(34, 197, 94, int(230 * a)))
    fu = get_font(FONT_BOLD, 16)
    draw.text((x + 68, y + 7), url_label, font=fu, fill=(*EMERALD, int(250 * a)))

    web_im = load_img_fit(img_path).resize((pw - 8, ph - 6), Image.Resampling.LANCZOS).convert("RGBA")
    web_im.putalpha(int(255 * a))
    ov.paste(web_im, (x + 4, y + header_h), web_im)

    return np.asarray(Image.alpha_composite(im, ov).convert("RGB"), dtype=np.uint8)


def blend_trans(prev: np.ndarray, curr: np.ndarray, alpha: float, style: str = "wipe") -> np.ndarray:
    a = ease_io(max(0.0, min(1.0, alpha)))
    if style == "wipe":
        cut = int(W * a)
        out = prev.copy()
        out[:, :cut] = curr[:, :cut]
        if 4 < cut < W - 4:
            out[:, cut - 3:cut + 3] = np.clip(
                out[:, cut - 3:cut + 3].astype(np.float32) * 0.35 + np.array(EMERALD, dtype=np.float32) * 0.65,
                0, 255
            ).astype(np.uint8)
        return out
    elif style == "slide":
        sh = int(W * (1.0 - a))
        out = prev.copy()
        if sh < W:
            out[:, sh:] = curr[:, :W - sh]
        return out
    return (prev.astype(np.float32) * (1.0 - a) + curr.astype(np.float32) * a).astype(np.uint8)


def build_promo_30s_v2(manifest: dict):
    print("\n=== RENDERING V2 VIDEO 1: 30s COMMERCIAL (WINNECONNE HOLE 1 REAL GAMEPLAY) ===")
    total = manifest["promo_total"]
    p = lambda fn: os.path.join(BASE_DIR, fn)
    w = lambda fn: os.path.join(WEB_IMG_DIR, fn)

    # Preload REAL gameplay video clips!
    winne_frames = load_clip_frames(p("clip_winneconne_hole1.mp4"), 0.0, 12.0)
    loft_frames = load_clip_frames(p("clip_minigame_loft.mp4"), 0.4, 4.0)
    ctp_frames = load_clip_frames(p("clip_minigame_ctp.mp4"), 0.8, 4.0)
    putt_frames = load_clip_frames(p("clip_minigame_putting.mp4"), 0.2, 3.5)

    scenes = [
        # 0.0 - 1.8s: Fast energetic intro card
        {
            "type": "card", "dur": 1.8,
            "kicker": "FREE TO PLAY  •  NO SUBSCRIPTIONS",
            "headline": "HECKLE GOLF SIMULATOR",
            "subtitle": "Real Courses. Brutal Heckles. Pure Golf.",
            "show_logo": True, "accent": EMERALD,
        },
        # 1.8 - 10.6s (8.8s): REAL GAMEPLAY — Hitting booming 301-yd Driver on Winneconne Hole 1!
        {
            "type": "frames", "dur": 8.8, "frames": winne_frames,
            "pill": "LIVE GAMEPLAY • WINNECONNE HOLE 1 (LAKE BREEZE GC)",
            "pill_pos": "bottom_left", "accent": EMERALD, "trans": "wipe",
        },
        # 10.6 - 11.7s: Flash card — 6,800+ Real Courses
        {
            "type": "card", "dur": 1.1,
            "kicker": "OFFLINE CACHED & ONLINE OSM",
            "headline": "6,800+ REAL COURSES",
            "subtitle": "Play Your Home Course or Any Major Venue",
            "accent": GOLD, "trans": "slide",
        },
        # 11.7 - 14.9s: Course Downloader + Course Selector crisp showcase
        {
            "type": "static", "dur": 1.7, "path": p("ui_osm_downloader.png"),
            "pill": "OSM WORLD COURSE DOWNLOADER", "pill_pos": "bottom_left", "accent": GOLD, "trans": "fade",
        },
        {
            "type": "static", "dur": 1.5, "path": p("ui_course_selector.png"),
            "pill": "READY-TO-PLAY COURSE SELECTOR", "pill_pos": "bottom_left", "accent": EMERALD, "trans": "wipe",
        },
        # 14.9 - 19.3s: Profile Shot Analysis & Bag Yardage Ladder + Web Portal
        {
            "type": "card", "dur": 1.0,
            "kicker": "CLUB TELEMETRY & ANALYTICS",
            "headline": "FULL SHOT ANALYSIS",
            "subtitle": "Bag Yardage Ladder • Dispersion • Web Portal",
            "accent": CYAN, "trans": "slide",
        },
        {
            "type": "static", "dur": 1.8, "path": p("ui_players_clubs.png"),
            "pill": "PROFILE SHOT ANALYSIS & CLUB GAPS", "pill_pos": "bottom_left", "accent": CYAN, "trans": "fade",
        },
        {
            "type": "static", "dur": 1.6, "path": p("ui_history.png"),
            "pill": "SCORECARDS & SHOT REVIEW", "pill_pos": "bottom_left", "accent": EMERALD, "trans": "wipe",
        },
        # 19.3 - 26.4s: Career Mode + Multiplayer + REAL LIVE MINI-GAMES!
        {
            "type": "static", "dur": 1.5, "path": w("career_broadcast.png"),
            "pill": "3-TIER TOUR CAREER MODE", "pill_pos": "bottom_left", "accent": GOLD, "trans": "slide",
        },
        {
            "type": "static", "dur": 1.4, "path": p("ui_multiplayer.png"),
            "pill": "LIVE ONLINE MULTIPLAYER & LEADERBOARDS", "pill_pos": "bottom_left", "accent": CYAN, "trans": "wipe",
        },
        {
            "type": "frames", "dur": 1.5, "frames": loft_frames,
            "pill": "LIVE MINI-GAME • LOFT CONTROL", "pill_pos": "bottom_left", "accent": GOLD, "trans": "wipe",
        },
        {
            "type": "frames", "dur": 1.4, "frames": ctp_frames,
            "pill": "LIVE MINI-GAME • CLOSEST TO PIN", "pill_pos": "bottom_left", "accent": EMERALD, "trans": "wipe",
        },
        {
            "type": "frames", "dur": 1.3, "frames": putt_frames,
            "pill": "LIVE MINI-GAME • PUTTING CHALLENGE", "pill_pos": "bottom_left", "accent": CYAN, "trans": "wipe",
        },
        # 26.4 - 30.0s: Bold CTA Outro Card
        {
            "type": "card", "dur": 3.6,
            "kicker": "PC  •  MAC  •  ANDROID  •  100% FREE",
            "headline": "TEE IT UP FREE TODAY",
            "subtitle": "Heckle Golf Simulator — No Subscriptions Ever",
            "show_logo": True, "accent": EMERALD,
            "cta_url": "heckle-golf-sim.web.app", "trans": "fade",
        },
    ]

    # Normalize exact 30.00s duration
    raw_sum = sum(s["dur"] for s in scenes)
    scale = total / raw_sum
    for s in scenes:
        s["dur"] *= scale

    bounds = []
    cur = 0.0
    for s in scenes:
        bounds.append((cur, cur + s["dur"], s))
        cur += s["dur"]

    out_mp4 = os.path.join(OUT_DIR, "heckle_golf_commercial_30s.mp4")
    cmd = [
        FFMPEG, "-y",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
        "-i", manifest["promo_master"],
        "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart",
        out_mp4
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

    def eval_sc(sc, t_loc):
        t = sc["type"]
        if t == "card":
            return render_title_card(
                t_loc, sc["dur"], sc.get("kicker", ""), sc.get("headline", ""),
                sc.get("subtitle", ""), accent=sc.get("accent", EMERALD),
                show_logo=sc.get("show_logo", False), cta_url=sc.get("cta_url", "")
            )
        elif t == "frames":
            fr = sc["frames"]
            frame = fr[min(len(fr) - 1, int(t_loc * FPS))]
        else:
            frame = np.asarray(load_img_fit(sc["path"]), dtype=np.uint8)
        if sc.get("pill"):
            frame = add_corner_pill(frame, sc["pill"], t_loc, accent=sc.get("accent", EMERALD), pos=sc.get("pill_pos", "bottom_left"))
        return frame

    total_frames = int(round(total * FPS))
    trans_d = 0.25
    for fi in range(total_frames):
        t = fi / FPS
        si = len(bounds) - 1
        for i, (t0, t1, _) in enumerate(bounds):
            if t0 <= t < t1:
                si = i
                break
        t0, t1, sc = bounds[si]
        tl = t - t0
        frame = eval_sc(sc, tl)
        if si > 0 and tl < trans_d:
            _, _, psc = bounds[si - 1]
            pf = eval_sc(psc, psc["dur"] - 0.01)
            frame = blend_trans(pf, frame, tl / trans_d, style=sc.get("trans", "fade"))
        if t < 0.25:
            frame = (frame.astype(np.float32) * (t / 0.25)).astype(np.uint8)
        elif t > total - 0.50:
            frame = (frame.astype(np.float32) * max(0.0, (total - t) / 0.50)).astype(np.uint8)
        proc.stdin.write(frame.tobytes())

    proc.stdin.close()
    err = proc.stderr.read().decode("utf-8", errors="ignore")
    if proc.wait() != 0:
        raise RuntimeError(f"Promo ffmpeg failed: {err[-500:]}")
    print(f"  [DONE] {out_mp4} ({os.path.getsize(out_mp4)/1048576:.1f} MB, {total:.1f}s)")


def build_walkthrough_single_cut_v2(manifest: dict):
    print("\n=== RENDERING V2 VIDEO 2: SINGLE-CUT CONTINUOUS LIVE GAMEPLAY WALKTHROUGH ===")
    ts = manifest["tour_timestamps"]
    t0 = ts["tour_start"]
    def rel(k): return max(0.0, ts[k] - t0)

    total = manifest["walk_total"]
    raw_avi = os.path.join(BASE_DIR, "raw_live_tour.avi")
    out_mp4 = os.path.join(OUT_DIR, "heckle_golf_walkthrough.mp4")

    # Define popup cards (start, end, tag, title, desc, accent, corner) — ZERO video cuts!
    popups = [
        (0.4, rel("career_start") - 0.6,
         "LIVE TOUR", "Heckle Golf Simulator", "100% Free • Real-Time Live Gameplay Walkthrough", EMERALD, "bottom_left"),
        (rel("career_start"), rel("career_standings") - 0.3,
         "STEP 1 • CAREER", "Tour Central & 3-Tier Circuit", "Amateur → Development → Pro Tour • OWGR Rankings & Earnings", GOLD, "bottom_left"),
        (rel("career_standings"), rel("courses_start") - 1.5,
         "STEP 1 • CAREER", "Standings, Rivals, Caddie Lab & Vault", "Full season schedules, head-to-head rivalries & championship trophies", GOLD, "bottom_left"),
        (rel("courses_start"), rel("osm_cached") - 0.3,
         "STEP 2 • COURSES", "Play Any Real or Custom Course", "Select ready-to-play courses, set wind & green speeds", EMERALD, "bottom_left"),
        (rel("osm_cached"), rel("osm_search_online") - 0.2,
         "STEP 2 • OFFLINE CACHED", "6,883+ Offline Cached Courses", "PGA Tour, Majors & local gems like Lake Breeze (Winneconne) — zero internet!", GOLD, "bottom_left"),
        (rel("osm_search_online"), rel("multiplayer_start") - 1.8,
         "STEP 2 • ONLINE OSM", "Live OpenStreetMap Search", "Search & download virtually any golf course on Earth straight from OSM", CYAN, "bottom_left"),
        (rel("multiplayer_start"), rel("multiplayer_join") - 0.2,
         "STEP 3 • MULTIPLAYER", "Host Live Online Matches", "Choose any course, 9 or 18 holes, wind, green speed & visibility", CYAN, "bottom_left"),
        (rel("multiplayer_join"), rel("profile_start") - 1.8,
         "STEP 3 • MULTIPLAYER", "Join by Code, Public Rooms & Tournaments", "Share a 6-character code so friends hop right into your round!", CYAN, "bottom_left"),
        (rel("profile_start"), rel("profile_clubs") - 0.2,
         "STEP 4 • PROFILE", "Player Locker Room & Cloud Sync", "Personal records, longest drive/putt & 1-click Email Profile Report", EMERALD, "bottom_left"),
        (rel("profile_clubs"), rel("profile_trends") - 0.2,
         "STEP 4 • SHOT HISTORY", "Bag Yardage Ladder & Club Telemetry", "Expand any club to inspect carry, rollout, gaps, ball speed & spin", EMERALD, "bottom_left"),
        (rel("profile_trends"), rel("achievements_start") - 0.2,
         "STEP 4 • COACHING", "Swing Recommendations & Trends", "Track monthly swing tendencies and improvement over time", CYAN, "bottom_left"),
        (rel("achievements_start"), rel("history_start") - 1.5,
         "STEP 5 • ACHIEVEMENTS", "32 Unlockable Achievements", "First Par, Birdie, Eagle, Ace Master, Sub-90 Club & Scratch Golfer", GOLD, "bottom_left"),
        (rel("history_start"), rel("leaderboards_start") - 1.8,
         "STEP 4 • HISTORY + WEB", "Session Archive & Online Player Portal", "Resume rounds in-app OR view full stats & shot history on the web!", EMERALD, "bottom_left"),
        (rel("leaderboards_start"), rel("minigames_start") - 1.8,
         "STEP 5 • LEADERBOARDS", "Global Leaderboards (App + Web)", "Daily, Weekly, Monthly & All-Time records synced live to the website", GOLD, "bottom_left"),
        (rel("minigames_start"), rel("minigames_live") - 0.2,
         "STEP 6 • MINI-GAMES", "5 Arcade & Skills Challenges (1–8 Players)", "Putting, Chipping, Loft Control, Shape Practice & Closest to Pin", CYAN, "bottom_left"),
        (rel("minigames_live"), total - 0.4,
         "LIVE MINI-GAME", "Loft Control — Live 3D Gameplay!", "Shatter the 3×3 glass wall 100 yds out • Free at heckle-golf-sim.web.app", EMERALD, "bottom_left"),
    ]

    # Floating Website Browser PiP cards (pop in seamlessly over the single continuous game!)
    web_pips = [
        (rel("history_start") + 1.0, rel("leaderboards_start") - 1.8,
         os.path.join(BASE_DIR, "web_portal.png"), "heckle-golf-sim.web.app/portal", EMERALD),
        (rel("leaderboards_start") + 3.8, rel("minigames_start") - 1.8,
         os.path.join(BASE_DIR, "web_leaderboards.png"), "heckle-golf-sim.web.app/leaderboards", GOLD),
    ]

    # Stream single-cut raw AVI frames directly through ffmpeg decoder -> composite popup cards -> ffmpeg H.264 encoder!
    dec_cmd = [
        FFMPEG, "-i", raw_avi,
        "-ss", f"{t0:.3f}",
        "-vf", f"scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},fps={FPS}",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
    ]
    enc_cmd = [
        FFMPEG, "-y",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
        "-i", manifest["walk_master"],
        "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart",
        out_mp4
    ]
    dec = subprocess.Popen(dec_cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    enc = subprocess.Popen(enc_cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

    fb = W * H * 3
    total_frames = int(round(total * FPS))
    last_frame = CARD_BG.copy()

    for fi in range(total_frames):
        t = fi / FPS
        raw = dec.stdout.read(fb)
        if len(raw) == fb:
            frame = np.frombuffer(raw, dtype=np.uint8).reshape((H, W, 3)).copy()
            last_frame = frame
        else:
            frame = last_frame.copy()

        # Composite active popup card(s)
        for s_t, e_t, tag, title, desc, acc, corner in popups:
            if s_t <= t <= e_t:
                fade_in = min(1.0, (t - s_t) / 0.35)
                fade_out = min(1.0, (e_t - t) / 0.35)
                frame = draw_popup_card(frame, tag, title, desc, min(fade_in, fade_out), accent=acc, corner=corner)
                break

        # Composite floating Website PiP card when active
        for s_t, e_t, wpath, wurl, acc in web_pips:
            if s_t <= t <= e_t:
                fade_in = min(1.0, (t - s_t) / 0.45)
                fade_out = min(1.0, (e_t - t) / 0.45)
                frame = draw_web_pip(frame, wpath, wurl, min(fade_in, fade_out), accent=acc)

        # Gentle fade-in at 0s & fade-out at end
        if t < 0.35:
            frame = (frame.astype(np.float32) * (t / 0.35)).astype(np.uint8)
        elif t > total - 0.80:
            frame = (frame.astype(np.float32) * max(0.0, (total - t) / 0.80)).astype(np.uint8)

        enc.stdin.write(frame.tobytes())
        if fi % (FPS * 15) == 0:
            print(f"    Single-cut walkthrough: {t:.1f}s / {total:.1f}s")

    dec.stdout.close()
    dec.wait()
    enc.stdin.close()
    err = enc.stderr.read().decode("utf-8", errors="ignore")
    if enc.wait() != 0:
        raise RuntimeError(f"Walkthrough ffmpeg failed: {err[-500:]}")
    print(f"  [DONE] {out_mp4} ({os.path.getsize(out_mp4)/1048576:.1f} MB, {total:.1f}s)")


def main():
    mpath = os.path.join(BASE_DIR, "audio_v2", "manifest_v2.json")
    with open(mpath, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    mode = sys.argv[1] if len(sys.argv) > 1 else "all"
    if mode in ("all", "promo"):
        build_promo_30s_v2(manifest)
    if mode in ("all", "walkthrough"):
        build_walkthrough_single_cut_v2(manifest)


if __name__ == "__main__":
    main()
