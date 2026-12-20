import asyncio
import json
import math
import os
import subprocess
import wave
import numpy as np
import edge_tts
import imageio_ffmpeg

FFMPEG = imageio_ffmpeg.get_ffmpeg_exe()
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
AUDIO_DIR = os.path.join(BASE_DIR, "audio_v2")
os.makedirs(AUDIO_DIR, exist_ok=True)
REPO_ROOT = os.path.abspath(os.path.join(BASE_DIR, "..", ".."))
SFX_DIR = os.path.join(REPO_ROOT, "assets", "audio", "sfx")

# LOCKED SINGLE VOICE — NEVER switches voice across retries!
LOCKED_VOICE = "en-US-AndrewMultilingualNeural"

PROMO_SEGMENTS = [
    ("p01_tee_shot",
     "Step up to the first tee at Winneconne — rip it down the fairway with real-time launch monitor tracers and brutal heckling!",
     "+14%"),
    ("p02_courses",
     "Play over six thousand eight hundred real-world courses — cached offline or downloaded live!",
     "+14%"),
    ("p03_analysis",
     "Dial in every club with full shot analysis and your bag yardage ladder.",
     "+14%"),
    ("p04_modes",
     "Chase the championship in Career Mode, challenge friends online, and shatter targets in five wild mini-games!",
     "+14%"),
    ("p05_outro",
     "Heckle Golf Simulator. Completely free to play. Tee it up today!",
     "+10%"),
]


def probe_duration(path: str) -> float:
    res = subprocess.run([FFMPEG, "-i", path], capture_output=True, text=True)
    for line in res.stderr.splitlines():
        if "Duration:" in line:
            t = line.split("Duration:")[1].split(",")[0].strip()
            h, m, s = t.split(":")
            return int(h) * 3600 + int(m) * 60 + float(s)
    return 0.0


async def synth_locked(segments, prefix_dir):
    os.makedirs(prefix_dir, exist_ok=True)
    results = []
    for seg_id, text, rate in segments:
        mp3_path = os.path.join(prefix_dir, f"{seg_id}.mp3")
        wav_path = os.path.join(prefix_dir, f"{seg_id}.wav")
        if not os.path.exists(wav_path):
            last_err = None
            for attempt in range(10):
                try:
                    comm = edge_tts.Communicate(text, voice=LOCKED_VOICE, rate=rate)
                    await comm.save(mp3_path)
                    if os.path.getsize(mp3_path) < 1024:
                        raise RuntimeError("Empty audio file")
                    subprocess.run(
                        [FFMPEG, "-y", "-i", mp3_path, "-ar", "44100", "-ac", "2", wav_path],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True
                    )
                    last_err = None
                    break
                except Exception as e:
                    last_err = e
                    print(f"  [RETRY {attempt+1}/10] {seg_id} (locked voice {LOCKED_VOICE}): {e}")
                    await asyncio.sleep(1.5 * min(attempt + 1, 4))
            if last_err is not None:
                raise last_err
            await asyncio.sleep(0.30)
        dur = probe_duration(wav_path)
        results.append({"id": seg_id, "text": text, "wav": wav_path, "duration": round(dur, 3), "voice": LOCKED_VOICE})
        print(f"  [TTS {LOCKED_VOICE}] {seg_id}: {dur:.2f}s")
    return results


def generate_music_bed(out_wav: str, duration: float, bpm: float = 122.0, energy: str = "promo"):
    sr = 44100
    n = int(duration * sr)
    t = np.arange(n, dtype=np.float64) / sr
    beat_dur = 60.0 / bpm

    chords = [
        [130.81, 196.00, 246.94, 329.63, 392.00],  # Cmaj7
        [110.00, 164.81, 220.00, 261.63, 329.63],  # Am7
        [87.31,  174.61, 220.00, 261.63, 329.63],  # Fmaj7
        [98.00,  196.00, 246.94, 293.66, 392.00],  # G6
    ]
    left = np.zeros(n, dtype=np.float64)
    right = np.zeros(n, dtype=np.float64)

    bar_dur = beat_dur * 4.0
    num_bars = int(math.ceil(duration / bar_dur))

    for bar in range(num_bars):
        chord = chords[bar % len(chords)]
        b_start = int(bar * bar_dur * sr)
        b_end = min(n, int((bar + 1) * bar_dur * sr))
        if b_start >= n:
            break
        lt = t[b_start:b_end] - bar * bar_dur
        env = np.minimum(1.0, lt / 0.08) * np.exp(-lt * 0.24)

        pad = np.zeros_like(lt)
        for freq in chord:
            pad += (0.65 * np.sin(2 * np.pi * freq * lt) + 0.25 * np.sin(2 * np.pi * freq * 2.0 * lt)) / len(chord)
        left[b_start:b_end] += pad * env * 0.20
        right[b_start:b_end] += pad * env * 0.20

        for step in range(8):
            s_start = b_start + int(step * (beat_dur / 2.0) * sr)
            s_len = min(n - s_start, int((beat_dur * 0.45) * sr))
            if s_len <= 0:
                continue
            st = np.arange(s_len, dtype=np.float64) / sr
            note_f = chord[(step + 1) % len(chord)] * (2.0 if energy == "promo" else 1.0)
            pluck = np.sin(2 * np.pi * note_f * st) * np.exp(-st * (8.5 if energy == "promo" else 6.0))
            pan = 0.35 if (step % 2 == 0) else 0.65
            amp = 0.14 if energy == "promo" else 0.08
            left[s_start:s_start + s_len] += pluck * amp * (1.0 - pan)
            right[s_start:s_start + s_len] += pluck * amp * pan

        for beat in range(4):
            k_start = b_start + int(beat * beat_dur * sr)
            if energy == "promo" or beat in (0, 2):
                k_len = min(n - k_start, int(0.14 * sr))
                if k_len > 0:
                    kt = np.arange(k_len, dtype=np.float64) / sr
                    f_sweep = 115.0 * np.exp(-kt * 26.0) + 46.0
                    phase = 2 * np.pi * np.cumsum(f_sweep) / sr
                    kick = np.sin(phase) * np.exp(-kt * 18.0) * (0.30 if energy == "promo" else 0.16)
                    left[k_start:k_start + k_len] += kick
                    right[k_start:k_start + k_len] += kick

            bn_len = min(n - k_start, int(beat_dur * 0.85 * sr))
            if bn_len > 0:
                bt = np.arange(bn_len, dtype=np.float64) / sr
                bf = chord[0] * (0.5 if chord[0] > 100 else 1.0)
                bass = (0.8 * np.sin(2 * np.pi * bf * bt) + 0.2 * np.sin(2 * np.pi * bf * 2 * bt)) * np.exp(-bt * 3.0)
                amp = 0.21 if energy == "promo" else 0.13
                left[k_start:k_start + bn_len] += bass * amp
                right[k_start:k_start + bn_len] += bass * amp

            if energy == "promo":
                h_start = k_start + int((beat_dur / 2.0) * sr)
                h_len = min(n - h_start, int(0.035 * sr))
                if h_len > 0:
                    rng = np.random.default_rng(bar * 10 + beat)
                    ht = np.arange(h_len, dtype=np.float64) / sr
                    noise = rng.standard_normal(h_len)
                    hp = np.diff(noise, prepend=0.0)
                    hat = hp * np.exp(-ht * 70.0) * 0.055
                    left[h_start:h_start + h_len] += hat * 0.7
                    right[h_start:h_start + h_len] += hat * 1.0

    fade_in = int(0.5 * sr)
    fade_out = int(1.6 * sr)
    left[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
    right[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
    left[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)
    right[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)

    peak = max(np.max(np.abs(left)), np.max(np.abs(right)), 1e-6)
    scale = 0.78 / peak
    stereo = np.stack([left * scale, right * scale], axis=1)
    pcm = np.clip(stereo * 32767.0, -32768, 32767).astype(np.int16)

    with wave.open(out_wav, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def load_wav_float(path: str, sr: int = 44100) -> np.ndarray:
    tmp = path + ".tmp44k.wav"
    if not path.endswith(".wav"):
        subprocess.run([FFMPEG, "-y", "-i", path, "-ar", str(sr), "-ac", "2", tmp],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        use_path = tmp
    else:
        use_path = path
    with wave.open(use_path, "rb") as wf:
        frames = wf.readframes(wf.getnframes())
        ch = wf.getnchannels()
        arr = np.frombuffer(frames, dtype=np.int16).astype(np.float64) / 32768.0
        if ch == 1:
            arr = np.stack([arr, arr], axis=1)
        else:
            arr = arr.reshape(-1, ch)[:, :2]
    if use_path != path and os.path.exists(use_path):
        os.remove(use_path)
    return arr


def mix_track(music_wav: str, vo_placements: list, sfx_placements: list, total_dur: float,
              out_wav: str, music_vol: float = 0.34, duck_vol: float = 0.12):
    sr = 44100
    n = int(total_dur * sr)
    music = load_wav_float(music_wav, sr)
    if len(music) < n:
        music = np.vstack([music, np.zeros((n - len(music), 2), dtype=np.float64)])
    else:
        music = music[:n]

    duck = np.full(n, music_vol, dtype=np.float64)
    vo_mix = np.zeros((n, 2), dtype=np.float64)

    for item in vo_placements:
        arr = load_wav_float(item["wav"], sr)
        start = int(item["start"] * sr)
        end = min(n, start + len(arr))
        if start < n and end > start:
            vo_mix[start:end] += arr[:end - start] * 0.95
            d_s = max(0, start - int(0.15 * sr))
            d_e = min(n, end + int(0.22 * sr))
            duck[d_s:d_e] = duck_vol

    win = int(0.18 * sr)
    duck_smooth = np.convolve(duck, np.ones(win) / win, mode="same")
    mix = music * duck_smooth[:, None] + vo_mix

    for sfx_path, t_sec, vol in sfx_placements:
        if not os.path.exists(sfx_path):
            continue
        arr = load_wav_float(sfx_path, sr)
        start = int(t_sec * sr)
        end = min(n, start + len(arr))
        if start < n and end > start:
            mix[start:end] += arr[:end - start] * vol

    mix = np.tanh(mix * 1.05) * 0.92
    pcm = np.clip(mix * 32767.0, -32768, 32767).astype(np.int16)
    with wave.open(out_wav, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    print(f"  [MIX] Wrote {out_wav} ({total_dur:.2f}s)")


async def main():
    ts_path = os.path.join(BASE_DIR, "tour_timestamps.json")
    with open(ts_path, "r", encoding="utf-8") as f:
        ts = json.load(f)

    t0 = ts["tour_start"]
    def rel(k):
        return max(0.0, ts[k] - t0)

    walk_total = round(rel("tour_end"), 2)
    print(f"Loaded live tour timestamps! Continuous clip duration: {walk_total:.2f}s")

    # Build walkthrough VO anchored directly to the real live click timestamps!
    walk_specs = [
        ("w01_intro", 0.3,
         "Welcome to Heckle Golf Simulator! Let's take a live, uncut tour through the real app — starting right here on the Clubhouse Main Menu.",
         "+6%"),
        ("w02_career", rel("career_start") - 0.3,
         "First up: Career Mode! Start in Tour Central to track your world ranking, points, and earnings across the Amateur, Development, and Pro Tours. Click through Standings, head-to-head Tour Rivals, Caddie Lab, and your personal Trophy Vault!",
         "+6%"),
        ("w03_courses", rel("courses_start") - 0.3,
         "Next, let's head into Courses! Browse your ready-to-play real and custom courses — then tap Download Real-World Course to open the OSM World Course Downloader.",
         "+6%"),
        ("w04_osm", rel("osm_cached") - 0.2,
         "Over six thousand eight hundred PGA Tour, Major, and local courses like Lake Breeze in Winneconne are cached offline for instant play with zero internet — or type any course name to search and download live straight from OpenStreetMap!",
         "+6%"),
        ("w05_multi", rel("multiplayer_start") - 0.2,
         "Ready to play with friends? Click Online Multiplayer to host a live match on any course, customize wind and green speeds, share a six-character join code, browse public matches, or enter tournaments!",
         "+6%"),
        ("w06_profile", rel("profile_start") - 0.2,
         "Now let's open the Player Locker Room! Check your cloud-synced records, then click Club Distances to see your complete Bag Yardage Ladder — expand any club to inspect your full shot history, swing recommendations, and improvement trends.",
         "+5%"),
        ("w07_achievements", rel("achievements_start") - 0.2,
         "Right inside your profile, track thirty-two unlockable Achievements — from your first par and birdie all the way to Ace Master and Scratch Golfer!",
         "+5%"),
        ("w08_history_web", rel("history_start") - 0.2,
         "In the Session Archive, inspect full scorecards and resume any round. Even better, your stats sync directly to the Heckle Golf website — sign in to the Player Portal from any phone or browser to view your shot history and club averages anytime!",
         "+6%"),
        ("w09_leaderboards", rel("leaderboards_start") - 0.2,
         "Click Global Leaderboards to see how you rank across longest drive, longest putt, lowest scores, and most achievements — both right here in-app and live on the website!",
         "+6%"),
        ("w10_minigames", rel("minigames_start") - 0.2,
         "Finally, jump into five Arcade Mini-Games for up to eight players — Putting, Chipping, Loft Control, Shape Practice, and Closest to Pin! Let's launch Loft Control live and fire a shot right at the three-by-three glass wall!",
         "+5%"),
    ]

    print(f"\nGenerating Promo 30s TTS (LOCKED VOICE: {LOCKED_VOICE})...")
    promo_vo = await synth_locked(PROMO_SEGMENTS, os.path.join(AUDIO_DIR, "promo"))

    print(f"\nGenerating Live Walkthrough TTS (LOCKED VOICE: {LOCKED_VOICE})...")
    walk_vo = await synth_locked([(s[0], s[2], s[3]) for s in walk_specs], os.path.join(AUDIO_DIR, "walkthrough"))

    # Place Promo VO strictly within 30.00s
    # 0.0-10.5s: Winneconne Hole 1 real tee shot gameplay!
    promo_starts = [
        0.35,  # p01_tee_shot (0.35 - 7.14s over Winneconne Hole 1 real tee shot!)
        7.60,  # p02_courses  (7.60 - 13.17s)
        13.50, # p03_analysis (13.50 - 17.46s)
        17.80, # p04_modes    (17.80 - 24.69s)
        25.10, # p05_outro    (25.10 - 29.25s — finishes cleanly before 30.00s!)
    ]
    promo_plan = []
    for seg, st in zip(promo_vo, promo_starts):
        # Prevent overlap
        if promo_plan:
            prev_end = promo_plan[-1]["start"] + promo_plan[-1]["duration"] + 0.25
            st = max(st, prev_end)
        promo_plan.append({**seg, "start": round(st, 3)})
    promo_total = 30.00
    print(f"Promo voice end: {promo_plan[-1]['start'] + promo_plan[-1]['duration']:.2f}s / {promo_total:.2f}s")

    # Place Walkthrough VO anchored to live tour timestamps without overlapping
    walk_plan = []
    for seg, spec in zip(walk_vo, walk_specs):
        st = max(0.2, spec[1])
        if walk_plan:
            prev_end = walk_plan[-1]["start"] + walk_plan[-1]["duration"] + 0.35
            st = max(st, prev_end)
        walk_plan.append({**seg, "start": round(st, 3)})
    walk_final_dur = max(walk_total, round(walk_plan[-1]["start"] + walk_plan[-1]["duration"] + 1.5, 2))
    print(f"Walkthrough total duration: {walk_final_dur:.2f}s (live clip: {walk_total:.2f}s)")

    promo_music = os.path.join(AUDIO_DIR, "music_promo_v2.wav")
    walk_music = os.path.join(AUDIO_DIR, "music_walk_v2.wav")
    generate_music_bed(promo_music, promo_total + 1.0, bpm=124.0, energy="promo")
    generate_music_bed(walk_music, walk_final_dur + 1.0, bpm=106.0, energy="walkthrough")

    drive_sfx = os.path.join(SFX_DIR, "ball_hit_drive.ogg")
    cup_sfx = os.path.join(SFX_DIR, "cup_drop.mp3")
    ding_sfx = os.path.join(SFX_DIR, "ready_ding.wav")

    # Time real drive whack SFX right to Winneconne Hole 1 tee launch!
    # In Winneconne clip: tee_ready=3.4s, shot=4.7s -> impact is 1.3s into clip, plus 1.8s intro card = 3.1s!
    promo_sfx = [
        (drive_sfx, 3.10, 0.70),
        (ding_sfx, 10.20, 0.25),
        (cup_sfx, 23.80, 0.50),
    ]
    promo_master = os.path.join(AUDIO_DIR, "promo_v2_master.wav")
    mix_track(promo_music, promo_plan, promo_sfx, promo_total, promo_master, music_vol=0.38, duck_vol=0.14)

    walk_sfx = [
        (ding_sfx, rel("career_start"), 0.20),
        (ding_sfx, rel("courses_start"), 0.20),
        (ding_sfx, rel("multiplayer_start"), 0.20),
        (ding_sfx, rel("profile_start"), 0.20),
        (ding_sfx, rel("leaderboards_start"), 0.20),
        (ding_sfx, rel("minigames_start"), 0.20),
        (drive_sfx, rel("minigames_shot"), 0.60),
    ]
    walk_master = os.path.join(AUDIO_DIR, "walk_v2_master.wav")
    mix_track(walk_music, walk_plan, walk_sfx, walk_final_dur, walk_master, music_vol=0.28, duck_vol=0.10)

    manifest = {
        "voice": LOCKED_VOICE,
        "promo_total": promo_total,
        "promo_master": promo_master,
        "promo_segments": promo_plan,
        "walk_total": walk_final_dur,
        "walk_clip_dur": walk_total,
        "walk_master": walk_master,
        "walk_segments": walk_plan,
        "tour_timestamps": ts,
    }
    mpath = os.path.join(AUDIO_DIR, "manifest_v2.json")
    with open(mpath, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
    print("Saved manifest_v2.json cleanly!")


if __name__ == "__main__":
    asyncio.run(main())
