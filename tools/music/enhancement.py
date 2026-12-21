"""Studio balance for FC lead, chamber ensemble and the low rhythm section."""

import hashlib

import numpy as np
import soundfile as sf
from arrangement import WAR
from charts import RIFT_LOOPS
from instruments import RATE, TAU, band, hz, noise, percussion, seconds, taper

# RMS per desk before the final loudness pass. Sparse scenes use softer
# entrances. Normalizing a lone gong over a long quiet passage would swamp it.
FRONT = WAR | {"22"}
MARCH = {"27", "28", "2a"}
LEVELS = {
    #            folk, strings, winds, drums
    "battle": (0.022, 0.060, 0.029, 0.039),
    "march": (0.022, 0.047, 0.021, 0.026),
    "room": (0.024, 0.033, 0.011, 0.006),
    "2c": (0.022, 0.048, 0.019, 0.017),
    "2d": (0.029, 0.068, 0.013, 0.009),
    "2e": (0.014, 0.038, 0.008, 0.006),
    "2f": (0.023, 0.050, 0.025, 0.025),
    "30": (0.015, 0.042, 0.010, 0.006),
    "31": (0.020, 0.026, 0.005, 0.000),
    "32": (0.017, 0.036, 0.017, 0.018),
}


def desk_gains(key):
    kind = "battle" if key in FRONT else "march" if key in MARCH else "room"
    return dict(zip(("folk", "strings", "winds", "drums"), LEVELS.get(key, LEVELS[kind])))


def normalize(x, level, length):
    rms = np.sqrt(np.mean(np.square(x[:length]), dtype=np.float64))
    if rms < 1e-7:
        return np.zeros_like(x)
    gain = min(level / rms, 0.38 / (np.max(np.abs(x)) + 1e-7))
    return x * np.float32(gain)


def read_lead(root, wav_dir, hashes, key, length, intro):
    """Use the unmodified ROM recording. Optional PCM masters must match the catalog."""
    if key in RIFT_LOOPS:
        path = root / "FC2" / f"music_{key}.ogg"
    else:
        stem = f"music_{key}" + ("_intro" if intro else "")
        path = root / "FC" / (stem + ".ogg")
        if wav_dir:
            path = wav_dir / (stem + ".wav")
            if hashlib.sha256(path.read_bytes()).hexdigest() != hashes[path.name]:
                raise ValueError(f"Unexpected FC recording: {path}")
    y, sr = sf.read(path, dtype="float32")
    if sr != RATE or y.shape != (length,):
        raise ValueError(f"Wrong FC clock or channel layout: {path}")
    # Preserve the centre image on mobile speakers. A mild shelf takes the edge
    # off the square waves without delaying or retuning the lead.
    y = band(y, 55, 10500)
    y = 0.65 * band(y, 50, 7150) + 0.35 * band(y, 65, 4200)
    return normalize(y, 0.103, len(y))


def snare(rng):
    t = seconds(0.42)
    wire = noise(rng, t, 650, 11600) * np.exp(-19 * t)
    body = np.sin(TAU * 187 * (t + 0.002 * (1 - np.exp(-t / 0.007))))
    return wire + 1.17 * body * np.exp(-24 * t)


def rhythm(stage, mix):
    """Follow the score's pickup, beat and chord clock, including the short last bar."""
    key = stage.k
    if key not in FRONT | MARCH | {"2c", "2d", "2e"}:
        return
    beat = stage.beat
    size = stage.end - stage.start
    rng = stage.rng

    def hit(start, sound, gain, pan):
        count = min(len(mix) - start, len(sound))
        if start >= size or count <= 0:
            return
        signal = sound[:count] * (gain / max(1e-6, np.max(np.abs(sound))))
        mix[start : start + count] += signal[:, None] * np.sqrt(np.array([1 - pan, 1 + pan], "f"))

    harmony = [(i * 2 - stage.upbeat, c) for i, c in enumerate(stage.intro)]
    harmony.extend((i * 2, c) for i, c in enumerate(stage.changes))
    for b, chord in harmony:
        start = round(stage.offset - stage.start + (b + stage.upbeat) * beat)
        duration = min(2 * beat, size - start) / RATE
        if not chord or duration < 0.08:
            continue
        _, velocity = stage.cue(b)
        gain = 0.49 + 0.53 * velocity
        root = 36 + chord[0]
        freq = hz(root if root <= 42 else root - 12)
        t = seconds(duration)
        phase = TAU * freq * t
        bass = np.sin(phase) + 0.29 * np.sin(phase * 2 + 0.47) + 0.10 * np.sin(phase * 3 + 0.22)
        bass *= taper(t / 0.028) * taper((duration - t) / 0.115) * (0.64 + 0.36 * np.exp(-3 * t))
        level = 0.114 if key in FRONT else 0.081 if key in MARCH else 0.051
        hit(start, bass, level * gain, 0)
        if key == "2d":
            t = seconds(1.94)
            pluck = sum(np.sin(TAU * freq * 4 * j * t) * np.exp(-(1.9 + 0.55 * j) * t) / j**1.63
                        for j in range(1, 6))
            hit(start, pluck * taper(t / 0.007) * taper((1.94 - t) / 0.22), 0.066, -0.26)
        if key not in FRONT | MARCH:
            continue
        amount = gain * (1.0 if key in FRONT else 0.56)
        hit(start, percussion(rng, "gu", 0.75 if b % 4 == 0 else 0.85), 0.34 * amount, 0.04)
        if b % 4 == 0 and key in {"22", "26", "06"}:
            hit(start + round(1.5 * beat), percussion(rng, "gu", 0.93), 0.165 * amount, -0.10)
        if key in FRONT or (key in {"27", "28"} and b >= 32):
            hit(start + round(beat), snare(rng), 0.25 * amount, -0.13)
            if b % 16 == 14:
                for j in range(3):
                    hit(start + round((1.25 + 0.25 * j) * beat), snare(rng),
                        (0.085 + j * 0.036) * amount, 0.14)
