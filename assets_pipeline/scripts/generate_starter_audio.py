"""Generate tiny CC0 retro RPG PCM WAV SFX for single-threaded WebGL 2 Sample playback."""
from __future__ import annotations

import math
import struct
import wave
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
AUDIO_DIR = REPO_ROOT / "godot_project" / "assets" / "audio"
SR = 22050


def write_wav(path: Path, samples: list[float]) -> None:
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        raw = b"".join(struct.pack("<h", max(-32767, min(32767, int(s * 24000)))) for s in samples)
        wf.writeframes(raw)


def synth_ui_chime() -> list[float]:
    notes = [(523.25, 0.08), (659.25, 0.08), (783.99, 0.14)]
    out: list[float] = []
    for freq, dur in notes:
        n = int(SR * dur)
        for i in range(n):
            t = i / SR
            env = (1.0 - i / n) ** 1.4
            out.append(math.sin(math.tau * freq * t) * 0.55 * env)
    return out


def synth_hit() -> list[float]:
    n = int(SR * 0.16)
    out: list[float] = []
    seed = 12345
    for i in range(n):
        t = i / SR
        seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
        noise = ((seed / 0x7FFFFFFF) * 2.0 - 1.0)
        thump = math.sin(math.tau * (160.0 - 95.0 * (i / n)) * t)
        env = (1.0 - i / n) ** 2.2
        out.append((noise * 0.45 + thump * 0.55) * env)
    return out


def synth_heal() -> list[float]:
    notes = [(440.0, 0.07), (554.37, 0.07), (659.25, 0.07), (880.0, 0.15)]
    out: list[float] = []
    for freq, dur in notes:
        n = int(SR * dur)
        for i in range(n):
            t = i / SR
            env = math.sin(math.pi * (i / n)) * (1.0 - 0.3 * (i / n))
            val = (math.sin(math.tau * freq * t) + 0.35 * math.sin(math.tau * freq * 2.0 * t)) * 0.42
            out.append(val * env)
    return out


def main() -> None:
    write_wav(AUDIO_DIR / "sfx_ui.wav", synth_ui_chime())
    write_wav(AUDIO_DIR / "sfx_hit.wav", synth_hit())
    write_wav(AUDIO_DIR / "sfx_heal.wav", synth_heal())
    print("Generated CC0 WebGL2-safe WAV SFX in assets/audio/.")


if __name__ == "__main__":
    main()
