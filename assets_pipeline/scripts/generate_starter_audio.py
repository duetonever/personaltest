"""Generate CC0 retro storybook JRPG audio pack (WebGL 2 Sample-safe WAV SFX + seamless OGG BGM).

All waveforms are 100% deterministically synthesized from scratch (CC0-1.0 / Public Domain):
  - SFX (22050 Hz 16-bit mono PCM WAV, WebGL 2 Sample-safe):
      sfx_ui.wav, sfx_hit.wav, sfx_heal.wav,
      sfx_step.wav, sfx_blip.wav, sfx_break.wav, sfx_victory.wav
  - BGM (seamless bar-aligned loop with wrapped echo tails, encoded via ffmpeg to OGG Vorbis):
      bgm_town.ogg   — Cozy F-major pastoral hamlet & inn theme (104 BPM, 16 bars)
      bgm_battle.ogg — Driving E-minor 16-bit JRPG battle loop (144 BPM, 16 bars)
"""
from __future__ import annotations

import math
import shutil
import subprocess
import tempfile
import wave
from pathlib import Path

import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[2]
AUDIO_DIR = REPO_ROOT / "godot_project" / "assets" / "audio"

SFX_SR = 22050
BGM_SR = 32000


def midi_to_hz(note: float) -> float:
    return 440.0 * (2.0 ** ((note - 69.0) / 12.0))


def write_wav_mono(path: Path, samples: np.ndarray, sr: int = SFX_SR, gain: float = 0.85) -> None:
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    arr = np.asarray(samples, dtype=np.float64)
    peak = float(np.max(np.abs(arr))) if arr.size else 1.0
    if peak > 1.0:
        arr = arr / peak
    pcm = np.clip(arr * gain * 32767.0, -32767, 32767).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def write_wav_stereo(path: Path, left: np.ndarray, right: np.ndarray, sr: int = BGM_SR) -> None:
    stacked = np.stack([left, right], axis=1)
    peak = float(np.max(np.abs(stacked))) if stacked.size else 1.0
    if peak > 0.92:
        stacked = stacked * (0.92 / peak)
    pcm = np.clip(stacked * 32767.0, -32767, 32767).astype("<i2")
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())


def write_bgm(stem: str, left: np.ndarray, right: np.ndarray, sr: int = BGM_SR) -> Path:
    """Encode seamless stereo BGM as compact OGG Vorbis (or fallback 16kHz mono WAV if ffmpeg missing)."""
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg:
        out_path = AUDIO_DIR / f"{stem}.ogg"
        with tempfile.TemporaryDirectory() as td:
            tmp_wav = Path(td) / f"{stem}.wav"
            write_wav_stereo(tmp_wav, left, right, sr=sr)
            cmd = [
                ffmpeg,
                "-y",
                "-v",
                "error",
                "-i",
                str(tmp_wav),
                "-c:a",
                "libvorbis",
                "-q:a",
                "3",
                str(out_path),
            ]
            subprocess.run(cmd, check=True)
        return out_path

    # Fallback compact 16kHz mono WAV if ffmpeg is unavailable
    out_path = AUDIO_DIR / f"{stem}.wav"
    mono = 0.5 * (left + right)
    decim = max(1, sr // 16000)
    write_wav_mono(out_path, mono[::decim], sr=sr // decim, gain=0.88)
    return out_path


def one_pole_lowpass(x: np.ndarray, cutoff_hz: float, sr: int) -> np.ndarray:
    rc = 1.0 / (math.tau * cutoff_hz)
    dt = 1.0 / sr
    alpha = dt / (rc + dt)
    out = np.empty_like(x)
    y = 0.0
    for i in range(len(x)):
        y += alpha * (x[i] - y)
        out[i] = y
    return out


# ---------------------------------------------------------------------------
# WebGL 2 Sample-Safe Retro SFX (WAV 22050 Hz mono)
# ---------------------------------------------------------------------------


def synth_ui_chime() -> np.ndarray:
    notes = [(523.25, 0.075), (659.25, 0.075), (783.99, 0.14)]
    parts = []
    for freq, dur in notes:
        n = int(SFX_SR * dur)
        t = np.arange(n) / SFX_SR
        env = np.minimum(1.0, t / 0.006) * ((1.0 - t / dur) ** 1.45)
        sig = (
            np.sin(math.tau * freq * t)
            + 0.25 * np.sin(math.tau * freq * 2.0 * t)
        ) * 0.52 * env
        parts.append(sig)
    return np.concatenate(parts)


def synth_hit() -> np.ndarray:
    n = int(SFX_SR * 0.16)
    t = np.arange(n) / SFX_SR
    rng = np.random.default_rng(12345)
    noise = one_pole_lowpass(rng.uniform(-1.0, 1.0, n), 2400.0, SFX_SR)
    phase = math.tau * np.cumsum((165.0 - 105.0 * (t / 0.16)) / SFX_SR)
    thump = np.sin(phase)
    env = np.minimum(1.0, t / 0.004) * ((1.0 - t / 0.16) ** 2.1)
    return (noise * 0.48 + thump * 0.62) * env


def synth_heal() -> np.ndarray:
    notes = [(440.0, 0.07), (554.37, 0.07), (659.25, 0.07), (880.0, 0.16)]
    parts = []
    for freq, dur in notes:
        n = int(SFX_SR * dur)
        t = np.arange(n) / SFX_SR
        env = np.sin(math.pi * (t / dur)) * (1.0 - 0.25 * (t / dur))
        sig = (
            np.sin(math.tau * freq * t)
            + 0.35 * np.sin(math.tau * freq * 2.0 * t)
            + 0.12 * np.sin(math.tau * freq * 3.0 * t)
        ) * 0.44 * env
        parts.append(sig)
    return np.concatenate(parts)


def synth_step() -> np.ndarray:
    """Soft muted wooden/cobble footstep tap."""
    dur = 0.068
    n = int(SFX_SR * dur)
    t = np.arange(n) / SFX_SR
    rng = np.random.default_rng(404)
    grit = one_pole_lowpass(rng.uniform(-1.0, 1.0, n), 950.0, SFX_SR)
    body = np.sin(math.tau * np.cumsum((125.0 - 65.0 * (t / dur)) / SFX_SR))
    env = np.minimum(1.0, t / 0.005) * ((1.0 - t / dur) ** 2.6)
    return (grit * 0.42 + body * 0.32) * env * 0.62


def synth_blip() -> np.ndarray:
    """Warm subtle dialogue typewriter blip."""
    dur = 0.046
    n = int(SFX_SR * dur)
    t = np.arange(n) / SFX_SR
    freq = 580.0 + 95.0 * (t / dur)
    phase = math.tau * np.cumsum(freq / SFX_SR)
    tone = 0.75 * np.sin(phase) + 0.22 * np.sin(2.0 * phase)
    env = np.minimum(1.0, t / 0.005) * ((1.0 - t / dur) ** 1.8)
    return tone * env * 0.48


def synth_break() -> np.ndarray:
    """Dramatic crystalline shield shatter + shimmering chime for BREAK!!"""
    dur = 0.64
    n = int(SFX_SR * dur)
    t = np.arange(n) / SFX_SR
    out = np.zeros(n, dtype=np.float64)

    # 1. Punchy sub impact
    imp_n = int(SFX_SR * 0.14)
    ti = t[:imp_n]
    sub_phase = math.tau * np.cumsum((190.0 - 135.0 * (ti / 0.14)) / SFX_SR)
    out[:imp_n] += np.sin(sub_phase) * ((1.0 - ti / 0.14) ** 2.0) * 0.65

    # 2. High-passed crystalline shatter noise burst
    rng = np.random.default_rng(777)
    raw_n = rng.uniform(-1.0, 1.0, n)
    shatter = raw_n - one_pole_lowpass(raw_n, 2800.0, SFX_SR)
    shatter_env = np.exp(-t * 14.0) * np.minimum(1.0, t / 0.003)
    out += shatter * shatter_env * 0.55

    # 3. Glittering glass shard pings + triumphant major-9th bell arpeggio
    shard_notes = [
        (0.00, 1318.5, 0.32, 0.26),  # E6
        (0.03, 1661.2, 0.30, 0.24),  # G#6
        (0.06, 1975.5, 0.36, 0.25),  # B6
        (0.10, 2489.0, 0.38, 0.22),  # D#7
        (0.14, 2637.0, 0.46, 0.28),  # E7
        (0.02, 659.25, 0.52, 0.30),  # E5 resonant bell anchor
        (0.08, 987.77, 0.48, 0.26),  # B5 resonant fifth
    ]
    for onset, freq, ndur, amp in shard_notes:
        s0 = int(onset * SFX_SR)
        ln = min(int(ndur * SFX_SR), n - s0)
        if ln <= 0:
            continue
        tn = np.arange(ln) / SFX_SR
        env = np.minimum(1.0, tn / 0.004) * np.exp(-tn * (5.2 / ndur * 0.45 + 5.0))
        bell = (
            np.sin(math.tau * freq * tn)
            + 0.35 * np.sin(math.tau * freq * 2.01 * tn)
            + 0.15 * np.sin(math.tau * freq * 2.98 * tn)
        )
        out[s0 : s0 + ln] += bell * env * amp

    return np.tanh(out * 1.1) * 0.92


def synth_victory() -> np.ndarray:
    """Uplifting ~1.55s classic 16-bit JRPG victory fanfare in G major."""
    dur = 1.62
    n = int(SFX_SR * dur)
    out = np.zeros(n, dtype=np.float64)

    def add_brass(onset: float, midi: float, ndur: float, amp: float) -> None:
        s0 = int(onset * SFX_SR)
        ln = min(int(ndur * SFX_SR), n - s0)
        if ln <= 0:
            return
        t = np.arange(ln) / SFX_SR
        f = midi_to_hz(midi)
        vib = 1.0 + 0.004 * np.sin(math.tau * 5.8 * t) * np.minimum(1.0, t / 0.18)
        ph = math.tau * np.cumsum(f * vib / SFX_SR)
        # Warm brassy pulse-like harmonic stack (band-limited)
        wave_sig = (
            1.00 * np.sin(ph)
            + 0.48 * np.sin(2.0 * ph)
            + 0.28 * np.sin(3.0 * ph)
            + 0.14 * np.sin(4.0 * ph)
            + 0.07 * np.sin(5.0 * ph)
        ) * 0.55
        atk = np.minimum(1.0, t / 0.015)
        rel = np.minimum(1.0, np.maximum(0.0, (ndur - t) / 0.06))
        decay = 0.72 + 0.28 * np.exp(-t * 4.5)
        out[s0 : s0 + ln] += wave_sig * atk * rel * decay * amp

    # Lead melody: D5-G5-B5-D6! (pause) C6-D6-G6!!
    melody = [
        (0.00, 74, 0.11, 0.44),  # D5
        (0.11, 79, 0.11, 0.46),  # G5
        (0.22, 83, 0.11, 0.48),  # B5
        (0.33, 86, 0.26, 0.52),  # D6
        (0.62, 84, 0.13, 0.46),  # C6
        (0.75, 86, 0.13, 0.48),  # D6
        (0.88, 91, 0.68, 0.54),  # G6 triumphant resolve
    ]
    # Warm harmony + bass cadence
    harmony = [
        (0.00, 67, 0.30, 0.24),  # G4
        (0.33, 79, 0.26, 0.28),  # G5
        (0.33, 74, 0.26, 0.22),  # D5
        (0.62, 76, 0.13, 0.26),  # E5
        (0.75, 78, 0.13, 0.26),  # F#5
        (0.88, 83, 0.68, 0.30),  # B5
        (0.88, 79, 0.68, 0.28),  # G5
        (0.00, 55, 0.58, 0.26),  # G3 bass
        (0.62, 60, 0.13, 0.26),  # C4 bass
        (0.75, 62, 0.13, 0.26),  # D4 bass
        (0.88, 55, 0.68, 0.30),  # G3 bass
    ]
    for onset, m, d, a in melody + harmony:
        add_brass(onset, m, d, a)

    # Sparkle harp arpeggio over final chord
    for idx, m in enumerate([79, 83, 86, 91, 95, 98]):
        add_brass(0.90 + idx * 0.045, m, 0.35, 0.14)

    return np.tanh(out * 0.95) * 0.92


# ---------------------------------------------------------------------------
# Seamless Loopable Chiptune / Storybook BGM Engine
# ---------------------------------------------------------------------------


def add_wrapped(buf_l: np.ndarray, buf_r: np.ndarray, start: int, sig: np.ndarray, pan: float = 0.0) -> None:
    """Mix mono signal into stereo circular loop buffer with wraparound tails."""
    n_loop = len(buf_l)
    gain_l = math.cos((pan + 1.0) * math.pi * 0.25)
    gain_r = math.sin((pan + 1.0) * math.pi * 0.25)
    idx = (start + np.arange(len(sig))) % n_loop
    np.add.at(buf_l, idx, sig * gain_l)
    np.add.at(buf_r, idx, sig * gain_r)


def apply_circular_echo(
    buf_l: np.ndarray,
    buf_r: np.ndarray,
    delay_l: int,
    delay_r: int,
    wet: float = 0.22,
) -> tuple[np.ndarray, np.ndarray]:
    """Ping-pong circular stereo delay so reverb tails loop seamlessly."""
    out_l = buf_l + wet * np.roll(buf_r, delay_l) + (wet * 0.45) * np.roll(buf_l, delay_l * 2)
    out_r = buf_r + wet * np.roll(buf_l, delay_r) + (wet * 0.45) * np.roll(buf_r, delay_r * 2)
    return out_l, out_r


def voice_flute(midi: float, dur: float, sr: int, amp: float = 0.28) -> np.ndarray:
    n = int(dur * sr)
    t = np.arange(n) / sr
    f = midi_to_hz(midi)
    vib = 1.0 + 0.0055 * np.sin(math.tau * 5.2 * t) * np.minimum(1.0, t / 0.18)
    ph = math.tau * np.cumsum(f * vib / sr)
    sig = 0.78 * np.sin(ph) + 0.18 * np.sin(2.0 * ph) + 0.05 * np.sin(3.0 * ph)
    atk = np.minimum(1.0, t / 0.032)
    rel = np.minimum(1.0, np.maximum(0.0, (dur - t) / 0.055))
    return sig * atk * rel * amp


def voice_harp(midi: float, dur: float, sr: int, amp: float = 0.20) -> np.ndarray:
    n = int(dur * sr)
    t = np.arange(n) / sr
    f = midi_to_hz(midi)
    ph = math.tau * f * t
    # Bright initial pluck decaying to warm fundamental
    h2_env = np.exp(-t * 9.0)
    h3_env = np.exp(-t * 15.0)
    sig = np.sin(ph) + 0.45 * h2_env * np.sin(2.0 * ph) + 0.22 * h3_env * np.sin(3.0 * ph)
    env = np.minimum(1.0, t / 0.005) * np.exp(-t * 3.8)
    return sig * env * amp


def voice_warm_bass(midi: float, dur: float, sr: int, amp: float = 0.24) -> np.ndarray:
    n = int(dur * sr)
    t = np.arange(n) / sr
    f = midi_to_hz(midi)
    ph = math.tau * f * t
    sig = 0.80 * np.sin(ph) + 0.24 * np.sin(2.0 * ph) * np.exp(-t * 4.0)
    env = np.minimum(1.0, t / 0.012) * np.exp(-t * 2.2) * np.minimum(1.0, np.maximum(0.0, (dur - t) / 0.03))
    return sig * env * amp


def voice_chip_lead(midi: float, dur: float, sr: int, amp: float = 0.22, duty: float = 0.28) -> np.ndarray:
    """Band-limited retro 16-bit pulse lead with expressive vibrato."""
    n = int(dur * sr)
    t = np.arange(n) / sr
    f = midi_to_hz(midi)
    vib = 1.0 + 0.006 * np.sin(math.tau * 6.4 * t) * np.minimum(1.0, t / 0.14)
    ph = math.tau * np.cumsum(f * vib / sr)
    sig = np.zeros(n, dtype=np.float64)
    for k in range(1, 7):
        if f * k >= sr * 0.42:
            break
        coeff = (2.0 / (k * math.pi)) * math.sin(k * math.pi * duty)
        sig += coeff * np.sin(k * ph)
    atk = np.minimum(1.0, t / 0.008)
    rel = np.minimum(1.0, np.maximum(0.0, (dur - t) / 0.03))
    sustain = 0.72 + 0.28 * np.exp(-t * 5.0)
    return sig * atk * rel * sustain * amp


def voice_drive_bass(midi: float, dur: float, sr: int, amp: float = 0.26) -> np.ndarray:
    """Punchy band-limited sawtooth/square RPG battle bass."""
    n = int(dur * sr)
    t = np.arange(n) / sr
    f = midi_to_hz(midi)
    ph = math.tau * f * t
    bright = np.exp(-t * 9.0)
    sig = (
        0.75 * np.sin(ph)
        + 0.42 * (0.4 + 0.6 * bright) * np.sin(2.0 * ph)
        + 0.25 * bright * np.sin(3.0 * ph)
        + 0.14 * bright * np.sin(4.0 * ph)
    )
    env = np.minimum(1.0, t / 0.005) * np.minimum(1.0, np.maximum(0.0, (dur - t) / 0.02))
    return sig * env * amp


def voice_kick(sr: int, amp: float = 0.34) -> np.ndarray:
    dur = 0.13
    n = int(dur * sr)
    t = np.arange(n) / sr
    freq = 148.0 * np.exp(-t * 28.0) + 46.0
    ph = math.tau * np.cumsum(freq / sr)
    env = np.minimum(1.0, t / 0.003) * np.exp(-t * 22.0)
    return np.sin(ph) * env * amp


def voice_snare(sr: int, seed: int = 99, amp: float = 0.20) -> np.ndarray:
    dur = 0.11
    n = int(dur * sr)
    t = np.arange(n) / sr
    rng = np.random.default_rng(seed)
    noise = rng.uniform(-1.0, 1.0, n)
    noise = noise - one_pole_lowpass(noise, 1100.0, sr)
    tone = np.sin(math.tau * 185.0 * t) * np.exp(-t * 28.0)
    env = np.minimum(1.0, t / 0.002) * np.exp(-t * 24.0)
    return (noise * 0.75 + tone * 0.45) * env * amp


def voice_hat(sr: int, seed: int = 101, amp: float = 0.09) -> np.ndarray:
    dur = 0.04
    n = int(dur * sr)
    t = np.arange(n) / sr
    rng = np.random.default_rng(seed)
    noise = rng.uniform(-1.0, 1.0, n)
    noise = noise - one_pole_lowpass(noise, 5500.0, sr)
    env = np.minimum(1.0, t / 0.001) * np.exp(-t * 70.0)
    return noise * env * amp


def synth_bgm_town() -> tuple[np.ndarray, np.ndarray]:
    """Cozy F-major pastoral storybook hamlet & inn loop (104 BPM, 16 bars = ~36.9s)."""
    bpm = 104.0
    beat_sec = 60.0 / bpm
    total_beats = 64  # 16 bars of 4/4
    n_loop = int(round(total_beats * beat_sec * BGM_SR))
    buf_l = np.zeros(n_loop, dtype=np.float64)
    buf_r = np.zeros(n_loop, dtype=np.float64)

    def b2s(beat: float) -> int:
        return int(round(beat * beat_sec * BGM_SR)) % n_loop

    # 16-bar storybook chord progression (F major / D minor warmth)
    # Each bar: (bass_midi, [chord tones for harp arpeggio])
    chords = [
        (53, [65, 69, 72, 77]),  # 0: F
        (52, [64, 67, 72, 76]),  # 1: C/E
        (50, [62, 65, 69, 74]),  # 2: Dm
        (48, [60, 65, 69, 72]),  # 3: F/C
        (46, [58, 62, 65, 70]),  # 4: Bb
        (45, [57, 60, 65, 69]),  # 5: F/A
        (43, [58, 62, 67, 70]),  # 6: Gm7
        (48, [60, 64, 67, 70]),  # 7: C7
        (53, [65, 69, 72, 77]),  # 8: F
        (57, [64, 69, 72, 76]),  # 9: Am
        (50, [62, 65, 69, 74]),  # 10: Dm
        (46, [58, 62, 65, 70]),  # 11: Bb
        (53, [65, 69, 72, 77]),  # 12: F
        (50, [62, 65, 69, 74]),  # 13: Dm
        (43, [58, 62, 67, 70]),  # 14: Gm7
        (48, [60, 64, 67, 72]),  # 15: C (turnaround to F)
    ]

    arp_pattern = [0, 1, 2, 3, 2, 1, 3, 2]
    for bar, (bass_m, tones) in enumerate(chords):
        bar_beat = bar * 4.0
        # Gentle waltz-lilt bass on beats 1 and 3
        add_wrapped(buf_l, buf_r, b2s(bar_beat), voice_warm_bass(bass_m, beat_sec * 1.9, BGM_SR, 0.25), pan=-0.08)
        add_wrapped(
            buf_l,
            buf_r,
            b2s(bar_beat + 2.0),
            voice_warm_bass(bass_m + 7, beat_sec * 1.6, BGM_SR, 0.16),
            pan=0.08,
        )
        # Flowing 8th-note harp/lute arpeggio
        for step, tone_idx in enumerate(arp_pattern):
            m = tones[tone_idx]
            pan = -0.35 + 0.70 * (step / 7.0)
            add_wrapped(
                buf_l,
                buf_r,
                b2s(bar_beat + step * 0.5),
                voice_harp(m, beat_sec * 1.15, BGM_SR, 0.135),
                pan=pan,
            )

    # Pastoral flute/ocarina melody: (start_beat, midi, dur_beats)
    melody = [
        # Phrase A (bars 0..3)
        (0.0, 77, 1.5), (1.5, 79, 0.5), (2.0, 81, 1.5), (3.5, 77, 0.5),
        (4.0, 76, 1.5), (5.5, 72, 0.5), (6.0, 74, 2.0),
        (8.0, 77, 1.0), (9.0, 81, 1.0), (10.0, 84, 1.5), (11.5, 81, 0.5),
        (12.0, 79, 1.5), (13.5, 77, 0.5), (14.0, 77, 1.5),
        # Phrase A' (bars 4..7)
        (16.0, 82, 1.5), (17.5, 81, 0.5), (18.0, 79, 1.0), (19.0, 77, 1.0),
        (20.0, 81, 1.5), (21.5, 77, 0.5), (22.0, 72, 2.0),
        (24.0, 74, 1.0), (25.0, 77, 1.0), (26.0, 79, 1.5), (27.5, 77, 0.5),
        (28.0, 76, 3.0),
        # Phrase B — warm bridge (bars 8..11)
        (32.0, 81, 1.5), (33.5, 82, 0.5), (34.0, 84, 2.0),
        (36.0, 81, 1.5), (37.5, 79, 0.5), (38.0, 76, 2.0),
        (40.0, 77, 1.0), (41.0, 79, 1.0), (42.0, 81, 1.5), (43.5, 77, 0.5),
        (44.0, 74, 1.5), (45.5, 77, 0.5), (46.0, 79, 2.0),
        # Phrase C — homeward resolve (bars 12..15)
        (48.0, 84, 1.5), (49.5, 81, 0.5), (50.0, 79, 1.0), (51.0, 77, 1.0),
        (52.0, 81, 1.5), (53.5, 77, 0.5), (54.0, 74, 2.0),
        (56.0, 77, 1.0), (57.0, 79, 1.0), (58.0, 81, 1.0), (59.0, 79, 1.0),
        (60.0, 76, 2.0), (62.0, 72, 1.5),
    ]
    for st, m, db in melody:
        add_wrapped(buf_l, buf_r, b2s(st), voice_flute(m, db * beat_sec, BGM_SR, 0.25), pan=0.14)

    # Subtle celesta music-box sparkles on phrase peaks
    sparkles = [(3.0, 89), (11.0, 93), (19.0, 89), (27.0, 88), (35.0, 96), (51.0, 93), (62.5, 88), (63.5, 91)]
    for st, m in sparkles:
        add_wrapped(buf_l, buf_r, b2s(st), voice_harp(m, beat_sec * 1.4, BGM_SR, 0.11), pan=-0.28)

    # Seamless circular stereo echo
    buf_l, buf_r = apply_circular_echo(
        buf_l,
        buf_r,
        delay_l=int(beat_sec * 0.75 * BGM_SR),
        delay_r=int(beat_sec * 0.50 * BGM_SR),
        wet=0.20,
    )
    return np.tanh(buf_l * 0.85), np.tanh(buf_r * 0.85)


def synth_bgm_battle() -> tuple[np.ndarray, np.ndarray]:
    """Energetic driving E-minor 16-bit JRPG battle loop (144 BPM, 16 bars = ~26.7s)."""
    bpm = 144.0
    beat_sec = 60.0 / bpm
    total_beats = 64  # 16 bars of 4/4
    n_loop = int(round(total_beats * beat_sec * BGM_SR))
    buf_l = np.zeros(n_loop, dtype=np.float64)
    buf_r = np.zeros(n_loop, dtype=np.float64)

    def b2s(beat: float) -> int:
        return int(round(beat * beat_sec * BGM_SR)) % n_loop

    # 16-bar driving minor progression: Em - C - D - Bm | Em - C - Am - B7 ...
    chords = [
        (40, [64, 67, 71, 76]),  # 0: Em
        (40, [64, 67, 71, 76]),  # 1: Em
        (36, [60, 64, 67, 72]),  # 2: C
        (38, [62, 66, 69, 74]),  # 3: D
        (40, [64, 67, 71, 76]),  # 4: Em
        (36, [60, 64, 67, 72]),  # 5: C
        (45, [64, 69, 72, 76]),  # 6: Am
        (47, [63, 66, 71, 75]),  # 7: B7
        (36, [60, 64, 67, 72]),  # 8: C (chorus lift)
        (38, [62, 66, 69, 74]),  # 9: D
        (40, [64, 67, 71, 76]),  # 10: Em
        (43, [62, 67, 71, 74]),  # 11: G
        (36, [60, 64, 67, 72]),  # 12: C
        (45, [64, 69, 72, 76]),  # 13: Am
        (47, [63, 66, 71, 75]),  # 14: B7
        (47, [66, 71, 75, 78]),  # 15: B7 turnaround -> Em
    ]

    kick = voice_kick(BGM_SR, 0.34)
    snare = voice_snare(BGM_SR, 55, 0.19)
    hat = voice_hat(BGM_SR, 77, 0.085)

    for bar, (bass_m, tones) in enumerate(chords):
        bar_beat = bar * 4.0
        # Driving octave-pumping 8th-note bassline
        bass_pattern = [0, 0, 12, 0, 7, 0, 12, 7]
        for step, off in enumerate(bass_pattern):
            m = bass_m + off
            add_wrapped(
                buf_l,
                buf_r,
                b2s(bar_beat + step * 0.5),
                voice_drive_bass(m, beat_sec * 0.44, BGM_SR, 0.24),
                pan=-0.05,
            )

        # Fast 16th-note RPG battle arpeggio shimmer
        for step in range(16):
            m = tones[step % 4]
            pan = -0.45 if (step % 2 == 0) else 0.45
            add_wrapped(
                buf_l,
                buf_r,
                b2s(bar_beat + step * 0.25),
                voice_harp(m, beat_sec * 0.36, BGM_SR, 0.085),
                pan=pan,
            )

        # Crisp retro battle drum groove
        for k_beat in (0.0, 1.5, 2.0, 3.25 if (bar % 2 == 1) else 3.5):
            add_wrapped(buf_l, buf_r, b2s(bar_beat + k_beat), kick, pan=0.0)
        for s_beat in (1.0, 3.0):
            add_wrapped(buf_l, buf_r, b2s(bar_beat + s_beat), snare, pan=0.06)
        if bar in (7, 15):
            # Snare fill on turnaround bars
            for fill in (3.25, 3.5, 3.75):
                add_wrapped(buf_l, buf_r, b2s(bar_beat + fill), snare * 0.8, pan=0.08)
        for h_step in range(8):
            add_wrapped(buf_l, buf_r, b2s(bar_beat + h_step * 0.5), hat, pan=-0.18)

    # Heroic minor-key lead melody: (start_beat, midi, dur_beats)
    lead = [
        # Bars 0..3: Urgent Em riff
        (0.0, 76, 0.75), (0.75, 79, 0.75), (1.5, 83, 1.0), (2.5, 81, 0.5), (3.0, 79, 1.0),
        (4.0, 76, 1.0), (5.0, 74, 0.5), (5.5, 76, 0.5), (6.0, 79, 1.5), (7.5, 78, 0.5),
        (8.0, 79, 1.5), (9.5, 81, 0.5), (10.0, 83, 1.0), (11.0, 79, 1.0),
        (12.0, 81, 1.5), (13.5, 79, 0.5), (14.0, 78, 1.5), (15.5, 74, 0.5),
        # Bars 4..7: Driving answer + B7 climb
        (16.0, 76, 0.75), (16.75, 79, 0.75), (17.5, 83, 1.0), (18.5, 86, 0.5), (19.0, 83, 1.0),
        (20.0, 84, 1.5), (21.5, 83, 0.5), (22.0, 79, 1.5), (23.5, 76, 0.5),
        (24.0, 81, 1.0), (25.0, 83, 1.0), (26.0, 84, 1.0), (27.0, 81, 1.0),
        (28.0, 83, 2.0), (30.0, 78, 1.0), (31.0, 83, 1.0),
        # Bars 8..11: Heroic chorus hook!
        (32.0, 84, 1.5), (33.5, 83, 0.5), (34.0, 79, 1.0), (35.0, 84, 1.0),
        (36.0, 86, 1.5), (37.5, 84, 0.5), (38.0, 81, 1.5), (39.5, 83, 0.5),
        (40.0, 88, 1.5), (41.5, 86, 0.5), (42.0, 83, 1.0), (43.0, 79, 1.0),
        (44.0, 86, 1.5), (45.5, 83, 0.5), (46.0, 83, 2.0),
        # Bars 12..15: Climax + turnaround into Em
        (48.0, 84, 1.0), (49.0, 83, 0.5), (49.5, 84, 0.5), (50.0, 88, 1.5), (51.5, 86, 0.5),
        (52.0, 84, 1.0), (53.0, 81, 1.0), (54.0, 79, 1.0), (55.0, 81, 1.0),
        (56.0, 83, 1.5), (57.5, 81, 0.5), (58.0, 78, 1.0), (59.0, 83, 1.0),
        (60.0, 87, 1.5), (61.5, 83, 0.5), (62.0, 87, 1.0), (63.0, 86, 0.75),
    ]
    for st, m, db in lead:
        add_wrapped(buf_l, buf_r, b2s(st), voice_chip_lead(m, db * beat_sec, BGM_SR, 0.23, duty=0.28), pan=0.16)
        # Subtle lower-third/sixth harmony during chorus (bars 8..15)
        if st >= 32.0:
            add_wrapped(
                buf_l,
                buf_r,
                b2s(st),
                voice_chip_lead(m - 5, db * beat_sec, BGM_SR, 0.11, duty=0.50),
                pan=-0.22,
            )

    buf_l, buf_r = apply_circular_echo(
        buf_l,
        buf_r,
        delay_l=int(beat_sec * 0.50 * BGM_SR),
        delay_r=int(beat_sec * 0.75 * BGM_SR),
        wet=0.16,
    )
    return np.tanh(buf_l * 0.88), np.tanh(buf_r * 0.88)


def main() -> None:
    sfx_map = {
        "sfx_ui.wav": synth_ui_chime(),
        "sfx_hit.wav": synth_hit(),
        "sfx_heal.wav": synth_heal(),
        "sfx_step.wav": synth_step(),
        "sfx_blip.wav": synth_blip(),
        "sfx_break.wav": synth_break(),
        "sfx_victory.wav": synth_victory(),
    }
    for fname, samples in sfx_map.items():
        write_wav_mono(AUDIO_DIR / fname, samples, sr=SFX_SR)

    town_l, town_r = synth_bgm_town()
    p_town = write_bgm("bgm_town", town_l, town_r, sr=BGM_SR)
    battle_l, battle_r = synth_bgm_battle()
    p_battle = write_bgm("bgm_battle", battle_l, battle_r, sr=BGM_SR)

    total = sum(p.stat().st_size for p in AUDIO_DIR.iterdir() if p.is_file() and p.suffix in {".wav", ".ogg"})
    print(f"Generated 7 WAV SFX + {p_town.name} + {p_battle.name} in {AUDIO_DIR}")
    for p in sorted(AUDIO_DIR.iterdir()):
        if p.suffix in {".wav", ".ogg"}:
            print(f"  {p.name:18s} {p.stat().st_size / 1024:7.1f} KB")
    print(f"Total audio payload: {total / 1024:.1f} KB ({total / (1024 * 1024):.2f} MB)")


if __name__ == "__main__":
    main()
