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
AUDIO_DIR = os.path.join(BASE_DIR, "audio")
os.makedirs(AUDIO_DIR, exist_ok=True)
REPO_ROOT = os.path.abspath(os.path.join(BASE_DIR, "..", ".."))
SFX_DIR = os.path.join(REPO_ROOT, "assets", "audio", "sfx")

# Voice: warm, energetic, broadcast-quality English narrator
VOICE_PROMO = "en-US-AndrewMultilingualNeural"
VOICE_WALK = "en-US-AndrewMultilingualNeural"

PROMO_SEGMENTS = [
    ("p01_intro", "Heckle Golf Simulator — real courses, brutal heckles, 100% free!", "+16%"),
    ("p02_range", "Live launch monitor telemetry and pro ball tracers.", "+16%"),
    ("p03_courses", "Sixty-eight hundred real courses, offline or online!", "+16%"),
    ("p04_career", "Rise through three-tier Career Mode.", "+16%"),
    ("p05_multi", "Play live online multiplayer and global leaderboards.", "+16%"),
    ("p06_mini", "Five wild arcade mini-games for friends and family!", "+16%"),
    ("p07_stats", "Track every swing in your profile and on the web.", "+16%"),
    ("p08_outro", "Heckle Golf Simulator. Tee it up free today!", "+12%"),
]

WALKTHROUGH_SEGMENTS = [
    ("w00_intro",
     "Hey golfers! Welcome to Heckle Golf Simulator — the free-to-play golf simulator packed with real-world courses, live launch monitor telemetry, hilarious heckling commentary, and tons of ways to play. Let's take a quick step-by-step tour of everything inside!",
     "+4%"),
    ("w01_career_hub",
     "Step one: Career Mode! Start in Tour Central to manage your rise from the Amateur Circuit all the way to the Pro Tour. Track your Official World Golf Ranking, season points, and earnings.",
     "+4%"),
    ("w02_career_rivals",
     "Follow your full season schedule, battle head-to-head against fierce tour rivals, and step onto the tee in full broadcast tournament play.",
     "+4%"),
    ("w03_career_vault",
     "Fine-tune your game in the Caddie Lab, and show off your trophies and career milestones inside your personal Trophy Vault.",
     "+4%"),
    ("w04_courses_select",
     "Step two: Real-World Courses! Open the Course Selector to browse your ready-to-play real and custom courses, tweak wind simulation and green speeds, or preview any hole before you tee off.",
     "+4%"),
    ("w05_courses_osm",
     "Need a new track? Tap the OSM World Course Downloader! Over six thousand eight hundred PGA Tour, Major, and local courses are already cached offline for instant play with zero internet — or search online to download virtually any course on Earth straight from OpenStreetMap!",
     "+4%"),
    ("w06_courses_play",
     "Once loaded, enjoy lush fairways, realistic hazards, and a tactical overhead GPS map to plan every shot.",
     "+4%"),
    ("w07_multi_host",
     "Step three: Online Multiplayer! Host a live match or tournament on any course, choose nine or eighteen holes, set wind and green speeds, and make it public or private.",
     "+4%"),
    ("w08_multi_join",
     "Share your six-character join code so friends can hop right into your lobby from anywhere and compete stroke for stroke!",
     "+4%"),
    ("w09_profile_overview",
     "Step four: Your Player Profile and Shot History! In the Player Locker Room, sync your profile to the cloud, check your personal bests like longest drive and longest putt, and even email yourself a full performance report.",
     "+4%"),
    ("w10_profile_clubs",
     "Switch to Club Distances to see your complete Bag Yardage Ladder — tracking carry, rollout, club gaps, ball speed, and spin across every club in your bag.",
     "+4%"),
    ("w11_history",
     "In the Session Archive, inspect past scorecards, review individual shots, or resume any round right where you left off.",
     "+4%"),
    ("w12_web_portal",
     "Best of all, your stats sync directly to the Heckle Golf website! Sign in to the Player Portal from any phone or computer to view your full round history, hole-by-hole scorecards, club distances, and scoring trends anytime.",
     "+4%"),
    ("w13_achievements",
     "Step five: Achievements and Leaderboards! Unlock thirty-two in-game achievements — from your first par and birdie all the way to Ace Master and Scratch Golfer.",
     "+4%"),
    ("w14_leaderboards",
     "Then see how you stack up on the Global Leaderboards — daily, weekly, monthly, and all-time — across longest drive, longest putt, lowest scores, and wins, both inside the app and live on the web!",
     "+4%"),
    ("w15_minigames_hub",
     "Step six: Arcade Mini-Games! When you want fast, party-style fun for up to eight players, jump into five skill challenges.",
     "+4%"),
    ("w16_minigames_action",
     "Dial in your wedges in Closest to Pin, shatter a three-by-three wall of glass panes in Loft Control, land floating island greens in Chipping Practice, curve shots in Shape Practice, and race your friends on the Putting green!",
     "+4%"),
    ("w17_outro",
     "That's Heckle Golf Simulator — completely free to play with no subscriptions. Visit heckle-golf-sim.web.app to download, sign in to your Player Portal, and tee it up today!",
     "+3%"),
]


def probe_duration(path: str) -> float:
    res = subprocess.run([FFMPEG, "-i", path], capture_output=True, text=True)
    for line in res.stderr.splitlines():
        if "Duration:" in line:
            t = line.split("Duration:")[1].split(",")[0].strip()
            h, m, s = t.split(":")
            return int(h) * 3600 + int(m) * 60 + float(s)
    return 0.0


async def synth_all(segments, voice, prefix_dir):
    os.makedirs(prefix_dir, exist_ok=True)
    results = []
    fallback_voices = [voice, "en-US-GuyNeural", "en-US-ChristopherNeural"]
    for seg_id, text, rate in segments:
        mp3_path = os.path.join(prefix_dir, f"{seg_id}.mp3")
        wav_path = os.path.join(prefix_dir, f"{seg_id}.wav")
        if not os.path.exists(wav_path):
            last_err = None
            for attempt in range(5):
                v = fallback_voices[min(attempt, len(fallback_voices) - 1)] if attempt >= 3 else voice
                try:
                    comm = edge_tts.Communicate(text, voice=v, rate=rate)
                    await comm.save(mp3_path)
                    subprocess.run(
                        [FFMPEG, "-y", "-i", mp3_path, "-ar", "44100", "-ac", "2", wav_path],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True
                    )
                    last_err = None
                    break
                except Exception as e:
                    last_err = e
                    print(f"  [RETRY {attempt+1}] {seg_id}: {e}")
                    await asyncio.sleep(1.5 * (attempt + 1))
            if last_err is not None:
                raise last_err
            await asyncio.sleep(0.35)
        dur = probe_duration(wav_path)
        results.append({"id": seg_id, "text": text, "wav": wav_path, "duration": round(dur, 3)})
        print(f"  [TTS] {seg_id}: {dur:.2f}s")
    return results


def generate_music_bed(out_wav: str, duration: float, bpm: float = 120.0, energy: str = "promo"):
    """Synthesize a clean, pleasant, stereo upbeat modern sports/broadcast instrumental."""
    sr = 44100
    n = int(duration * sr)
    t = np.arange(n, dtype=np.float64) / sr
    beat_dur = 60.0 / bpm

    # Chord progression: Cmaj7 - Am7 - Fmaj7 - G6 (warm, uplifting sports broadcast vibe)
    chords_promo = [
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
        chord = chords_promo[bar % len(chords_promo)]
        b_start = int(bar * bar_dur * sr)
        b_end = min(n, int((bar + 1) * bar_dur * sr))
        if b_start >= n:
            break
        lt = t[b_start:b_end] - bar * bar_dur
        env = np.minimum(1.0, lt / 0.08) * np.exp(-lt * 0.25)

        # Warm electric piano / pad chord
        pad = np.zeros_like(lt)
        for idx, freq in enumerate(chord):
            detune = 1.0 + (idx - 2) * 0.0012
            pad += (0.65 * np.sin(2 * np.pi * freq * lt) + 0.25 * np.sin(2 * np.pi * freq * 2.0 * lt)) / len(chord)
        left[b_start:b_end] += pad * env * 0.22
        right[b_start:b_end] += pad * env * 0.22

        # Plucky arpeggio on eighth notes
        for step in range(8):
            s_start = b_start + int(step * (beat_dur / 2.0) * sr)
            s_len = min(n - s_start, int((beat_dur * 0.45) * sr))
            if s_len <= 0:
                continue
            st = np.arange(s_len, dtype=np.float64) / sr
            note_f = chord[(step + 1) % len(chord)] * (2.0 if energy == "promo" else 1.0)
            pluck = np.sin(2 * np.pi * note_f * st) * np.exp(-st * (9.0 if energy == "promo" else 6.5))
            pan = 0.35 if (step % 2 == 0) else 0.65
            amp = 0.14 if energy == "promo" else 0.09
            left[s_start:s_start + s_len] += pluck * amp * (1.0 - pan)
            right[s_start:s_start + s_len] += pluck * amp * pan

        # Kick + soft bass pulse on beats
        for beat in range(4):
            k_start = b_start + int(beat * beat_dur * sr)
            # Kick on 0, 2 (and 0, 1, 2, 3 for promo)
            if energy == "promo" or beat in (0, 2):
                k_len = min(n - k_start, int(0.14 * sr))
                if k_len > 0:
                    kt = np.arange(k_len, dtype=np.float64) / sr
                    f_sweep = 115.0 * np.exp(-kt * 26.0) + 46.0
                    phase = 2 * np.pi * np.cumsum(f_sweep) / sr
                    kick = np.sin(phase) * np.exp(-kt * 18.0) * (0.32 if energy == "promo" else 0.18)
                    left[k_start:k_start + k_len] += kick
                    right[k_start:k_start + k_len] += kick

            # Bass note
            bn_len = min(n - k_start, int(beat_dur * 0.85 * sr))
            if bn_len > 0:
                bt = np.arange(bn_len, dtype=np.float64) / sr
                bf = chord[0] * (0.5 if chord[0] > 100 else 1.0)
                bass = (0.8 * np.sin(2 * np.pi * bf * bt) + 0.2 * np.sin(2 * np.pi * bf * 2 * bt)) * np.exp(-bt * 3.0)
                amp = 0.22 if energy == "promo" else 0.14
                left[k_start:k_start + bn_len] += bass * amp
                right[k_start:k_start + bn_len] += bass * amp

            # Crisp off-beat hi-hat for promo
            if energy == "promo":
                h_start = k_start + int((beat_dur / 2.0) * sr)
                h_len = min(n - h_start, int(0.035 * sr))
                if h_len > 0:
                    rng = np.random.default_rng(bar * 10 + beat)
                    ht = np.arange(h_len, dtype=np.float64) / sr
                    noise = rng.standard_normal(h_len)
                    # Simple high-pass via diff
                    hp = np.diff(noise, prepend=0.0)
                    hat = hp * np.exp(-ht * 70.0) * 0.06
                    left[h_start:h_start + h_len] += hat * 0.7
                    right[h_start:h_start + h_len] += hat * 1.0

    # Fade in & out
    fade_in = int(0.6 * sr)
    fade_out = int(1.8 * sr)
    left[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
    right[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
    left[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)
    right[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)

    # Normalize gently
    peak = max(np.max(np.abs(left)), np.max(np.abs(right)), 1e-6)
    scale = 0.80 / peak
    stereo = np.stack([left * scale, right * scale], axis=1)
    pcm = np.clip(stereo * 32767.0, -32768, 32767).astype(np.int16)

    with wave.open(out_wav, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    print(f"  [MUSIC] Generated {out_wav} ({duration:.1f}s)")


def load_wav_float(path: str, sr: int = 44100) -> np.ndarray:
    tmp = path + ".44k.wav"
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
              out_wav: str, music_vol: float = 0.34, duck_vol: float = 0.13):
    sr = 44100
    n = int(total_dur * sr)
    music = load_wav_float(music_wav, sr)
    if len(music) < n:
        pad = np.zeros((n - len(music), 2), dtype=np.float64)
        music = np.vstack([music, pad])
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
            d_e = min(n, end + int(0.20 * sr))
            duck[d_s:d_e] = duck_vol

    # Smooth duck envelope
    win = int(0.18 * sr)
    kernel = np.ones(win) / win
    duck_smooth = np.convolve(duck, kernel, mode="same")

    mix = music * duck_smooth[:, None] + vo_mix

    # Add SFX
    for sfx_path, t_sec, vol in sfx_placements:
        if not os.path.exists(sfx_path):
            continue
        arr = load_wav_float(sfx_path, sr)
        start = int(t_sec * sr)
        end = min(n, start + len(arr))
        if start < n and end > start:
            mix[start:end] += arr[:end - start] * vol

    # Soft limiter
    mix = np.tanh(mix * 1.05) * 0.92
    pcm = np.clip(mix * 32767.0, -32768, 32767).astype(np.int16)
    with wave.open(out_wav, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    print(f"  [MIX] Wrote {out_wav} ({total_dur:.2f}s)")


async def main():
    print("Generating Promo 30s TTS...")
    promo_vo = await synth_all(PROMO_SEGMENTS, VOICE_PROMO, os.path.join(AUDIO_DIR, "promo"))

    print("Generating Walkthrough TTS...")
    walk_vo = await synth_all(WALKTHROUGH_SEGMENTS, VOICE_WALK, os.path.join(AUDIO_DIR, "walkthrough"))

    # Compute exact Promo timeline (target ~30.0s)
    cursor = 0.35
    promo_plan = []
    for seg in promo_vo:
        promo_plan.append({
            "id": seg["id"],
            "wav": seg["wav"],
            "start": round(cursor, 3),
            "duration": seg["duration"],
        })
        cursor += seg["duration"] + 0.25
    promo_total = max(30.0, round(cursor + 0.8, 2))
    print(f"Promo total timeline: {promo_total:.2f}s")

    # Compute exact Walkthrough timeline
    w_cursor = 0.6
    walk_plan = []
    # Add extra breathing room after chapter openers / transitions
    chapter_gaps = {
        "w00_intro": 1.0,
        "w03_career_vault": 1.1,
        "w06_courses_play": 1.1,
        "w08_multi_join": 1.1,
        "w12_web_portal": 1.1,
        "w14_leaderboards": 1.1,
        "w16_minigames_action": 1.0,
    }
    for seg in walk_vo:
        walk_plan.append({
            "id": seg["id"],
            "wav": seg["wav"],
            "start": round(w_cursor, 3),
            "duration": seg["duration"],
        })
        gap = chapter_gaps.get(seg["id"], 0.65)
        w_cursor += seg["duration"] + gap
    walk_total = round(w_cursor + 1.8, 2)
    print(f"Walkthrough total timeline: {walk_total:.2f}s")

    # Generate music beds
    promo_music = os.path.join(AUDIO_DIR, "music_promo.wav")
    walk_music = os.path.join(AUDIO_DIR, "music_walkthrough.wav")
    generate_music_bed(promo_music, promo_total + 1.0, bpm=124.0, energy="promo")
    generate_music_bed(walk_music, walk_total + 1.0, bpm=104.0, energy="walkthrough")

    # Mix promo with punchy golf SFX
    drive_sfx = os.path.join(SFX_DIR, "ball_hit_drive.ogg")
    cup_sfx = os.path.join(SFX_DIR, "cup_drop.mp3")
    ding_sfx = os.path.join(SFX_DIR, "ready_ding.wav")

    promo_sfx = [
        (drive_sfx, promo_plan[1]["start"] + 0.3, 0.50),
        (ding_sfx, promo_plan[4]["start"], 0.30),
        (cup_sfx, promo_plan[5]["start"] + 1.8, 0.55),
    ]
    promo_master = os.path.join(AUDIO_DIR, "promo_master.wav")
    mix_track(promo_music, promo_plan, promo_sfx, promo_total, promo_master, music_vol=0.38, duck_vol=0.15)

    walk_sfx = [
        (drive_sfx, walk_plan[0]["start"] + 1.2, 0.32),
        (ding_sfx, walk_plan[1]["start"] - 0.3, 0.22),
        (ding_sfx, walk_plan[4]["start"] - 0.3, 0.22),
        (ding_sfx, walk_plan[7]["start"] - 0.3, 0.22),
        (ding_sfx, walk_plan[9]["start"] - 0.3, 0.22),
        (ding_sfx, walk_plan[13]["start"] - 0.3, 0.22),
        (ding_sfx, walk_plan[15]["start"] - 0.3, 0.22),
        (cup_sfx, walk_plan[16]["start"] + 2.5, 0.40),
    ]
    walk_master = os.path.join(AUDIO_DIR, "walkthrough_master.wav")
    mix_track(walk_music, walk_plan, walk_sfx, walk_total, walk_master, music_vol=0.30, duck_vol=0.11)

    manifest = {
        "promo_total": promo_total,
        "promo_master": promo_master,
        "promo_segments": promo_plan,
        "walk_total": walk_total,
        "walk_master": walk_master,
        "walk_segments": walk_plan,
    }
    manifest_path = os.path.join(AUDIO_DIR, "manifest.json")
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
    print(f"Saved manifest: {manifest_path}")


if __name__ == "__main__":
    asyncio.run(main())
