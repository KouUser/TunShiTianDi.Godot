"""Offline sample playback for the orchestral desks. All notes use concert MIDI pitch."""

from collections import defaultdict
from functools import lru_cache

import numpy as np
import soundfile as sf
import soxr
from fetch_samples import CACHE, FILES
from scipy import signal

RATE = 48000
BANK = defaultdict(lambda: defaultdict(list))
for record in FILES:
    BANK[record["section"]][record["layer"]].append(record)

# The slowest string swells have several seconds of lead-in. Retain the bow
# attack for shorts and take the resonant part of the recording for legato.
SUSTAINED = {"violin", "cello", "viola", "bass"}


@lru_cache(maxsize=110)
def load_wave(sha, kind):
    src = CACHE / (sha + ".wav")
    if not src.is_file():
        raise FileNotFoundError("Run tools/music/fetch_samples.py before rendering: " + str(src))
    x, sr = sf.read(src, dtype="float32", always_2d=True)
    if sr != RATE:
        x = soxr.resample(x, sr, RATE)
    block = RATE // 200
    power = np.mean(x[: len(x) // block * block].reshape(-1, block * x.shape[1]) ** 2, axis=1)
    env = np.sqrt(np.maximum(0, np.convolve(power, np.ones(4) / 4, "same")))
    start = np.argmax(env >= max(env) * (0.035 if kind == "rise" else 0.05))
    if kind in SUSTAINED:
        # Skip the very quiet part of a crescendo. The score shapes each bow.
        start = max(start, np.argmax(env > max(env) * 0.44) - 8)
    start = max(0, start - 1)
    limit = 7 if kind in SUSTAINED else 5
    x = x[start * block : start * block + limit * RATE]
    if x.shape[1] == 1:
        x = np.repeat(x, 2, axis=1)
    low = 32 if kind in ("drum", "drum2", "bass", "rumble") else 48
    x = signal.sosfilt(signal.butter(2, low, fs=RATE, btype="highpass", output="sos"), x, axis=0).astype(
        "f"
    )
    # Keep natural stereo ambience, centre the source before positioning on stage.
    mid = x.mean(axis=1)
    side = (x[:, 0] - x[:, 1]) * 0.34
    x[:, 0] = mid + side
    x[:, 1] = mid - side
    return x


@lru_cache(maxsize=144)
def pitched(kind, key, soft, variation):
    layers = BANK[kind]
    pool = layers[min(layers) if soft else max(layers)]
    nearest = min(abs(key - v["note"]) for v in pool)
    group = [v for v in pool if abs(key - v["note"]) == nearest]
    v = group[variation % len(group)]
    x = load_wave(v["sha"], kind)
    ratio = 2 ** ((key - v["note"] - v["cents"] * 0.01) / 12)
    return soxr.resample(x, RATE * ratio, RATE, quality="HQ") if ratio != 1 else x


def play(kind, note, duration, soft, rng):
    percussive = 0 not in BANK[kind] and kind.endswith("_sp")
    one_shot = 0 in BANK[kind]
    rr = rng.integers(2) if percussive else 0
    src = pitched(kind, note, soft, int(rr))
    attack, release = 0.011, 0.084
    if kind in SUSTAINED:
        attack = min(duration * 0.36, rng.uniform(0.060, 0.118))
        release = min(0.205, duration * 0.26 + 0.056)
    elif one_shot or percussive:
        attack, release = 0.0007, 0.32 if one_shot else 0.103
    offset = int(rng.uniform(0, 0.28) * RATE) if kind in SUSTAINED else 0
    n = min(len(src) - offset, round((duration + release) * RATE))
    x = src[offset : offset + n].copy()
    # A local reference avoids changing apparent note weight with the raw
    # recording level. Long tails must not raise the level of a drum hit.
    body = x[: min(n, round(RATE * (0.15 if one_shot or percussive else 0.88)))]
    if kind == "rise":
        body = x
    power = float(np.mean(body * body))
    level = min(0.56 / max(power, 1e-9) ** 0.5, 2.85 / max(1e-7, abs(body).max()))
    x *= np.float32(level)
    a = min(n // 2, max(2, round(attack * RATE)))
    b = min(n // 2, max(2, round(release * RATE)))
    x[:a] *= np.linspace(0, 1, a, dtype="f")[:, None]
    x[-b:] *= np.linspace(1, 0, b, dtype="f")[:, None] ** 1.55
    if kind in SUSTAINED and duration > 0.38:
        x *= (0.83 + 0.22 * np.sin(np.linspace(0, np.pi, n, dtype="f")))[:, None]
    return x
