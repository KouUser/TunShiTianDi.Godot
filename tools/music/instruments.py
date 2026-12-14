"""Chinese ensemble voices: resonant strings, air columns, drums and metals."""

import numpy as np
from scipy import signal

RATE = 48000
TAU = np.float32(2 * np.pi)


def seconds(duration):
    return np.arange(round(RATE * duration), dtype=np.float32) / RATE


def taper(x):
    k = np.clip(x, 0, 1)
    return k * k * (3 - 2 * k)


def band(x, lo, hi):
    sos = signal.butter(2, [lo, hi], "bandpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, x, axis=0).astype(np.float32)


def noise(rng, t, lo, hi):
    a = band(rng.standard_normal(len(t), dtype=np.float32), lo, hi)
    return a / (a.std() + 1e-8)


def phase(hz, cents):
    delta = np.exp2(cents / 1200) * (hz / RATE)
    return np.cumsum(delta, dtype=np.float64).astype(np.float32) * TAU


def hz(note):
    return 440 * 2 ** ((note - 69) / 12)


def sustain(rng, f, dur, color, bow=False, grace=0):
    # Air column vs bowed string. Slide in, settle, vibrato after the attack.
    t = seconds(dur + (0.19 if bow else 0.115))
    long = min(1, dur / 0.28)
    rise = 0.012 + 0.043 * long if bow else 0.009 + 0.015 * long
    vib = (27 if bow else 14) * taper((t - 0.051) / 0.206)
    rate = rng.uniform(4.7, 5.85)
    cycle = np.sin(TAU * rate * t + rng.uniform(0, 3) + 0.31 * np.sin(t * 11))
    bend = grace if grace else -rng.uniform(27, 76) * long
    cents = bend * np.exp(-t / (0.043 if bow else 0.022)) + cycle * vib
    if not bow and dur > 0.35 and rng.random() < 0.39:
        # Short upper grace note before a sustained flute tone.
        cents += 189 * taper((t - 0.012) / 0.014) * taper((0.073 - t) / 0.016)
    cents += rng.uniform(-3, 3) - (12 if bow else 22) * taper((t - dur) / 0.096)
    p = phase(f, cents)
    air = noise(rng, t, 1700, 7300)
    drift = np.sin(9 * t + rng.uniform(0, 6))
    if bow:
        weights = (1, 0.64, 0.43, 0.25, 0.26, 0.12, 0.11, 0.095, 0.056, 0.051, 0.037, 0.028)
    else:
        weights = (1, 0.11 + color * 0.17, 0.08 + color * 0.10, 0.078, 0.038, 0.022, 0.016)
    y = np.zeros_like(t)
    brill = 0.77 + 0.23 * color + 0.085 * cycle + 0.085 * drift
    for i, weight in enumerate(weights, 1):
        if f * i > 11800:
            break
        body = 1 / (1 + (f * i / (1900 + 1800 * color)) ** 2)
        if bow:
            body *= 0.60 + 0.98 * np.exp(-(((i * f - 1160) / 430) ** 2))
        wave = np.sin(p * i + rng.uniform(-2.5, 2.5) + 0.02 * i * drift)
        y += wave * (weight * body) * (brill if i > 1 else 1)
    y += air * (0.019 if bow else 0.035) * (0.74 + 2.5 * np.exp(-t / 0.033))
    if not bow:
        y += noise(rng, t, f * 0.84, f * 1.18) * 0.076
        y += noise(rng, t, f * 1.89, f * 2.12) * 0.023
    env = taper(t / rise) * (1 - taper((t - dur) / (0.183 if bow else 0.108)))
    env *= 0.94 + 0.06 * drift + cycle * (0.042 if bow else 0.026)
    if not bow:
        env *= 0.86 + 0.14 * np.exp(-t * 8) - 0.11 * taper((t - dur * 0.64) / max(0.06, dur * 0.36))
    if not bow and color > 0.55:
        # 笛膜的沙响跟随气压，箫声保留柔和的气息。
        buzz = np.tanh((y - 0.28) * 3.9) - np.tanh(y * 1.9)
        y += band(buzz, 1600, 6700) * (color * 0.31)
    return y * env


def pluck(rng, f, dur, color, kind, slide=0):
    # Inharmonic string modes, short pick transient and wood resonance.
    zheng, bass = kind == "zheng", kind == "bass"
    tone = 0.95 if zheng else (0.58 if bass else 0.32)
    tau = tone * (260 / max(f, 120)) ** 0.34
    damp = 0.76 if zheng else 0.18
    length = min(2.6 * tau, dur + damp)
    t = seconds(length)
    attack = 0.0018 if zheng else (0.0045 if bass else 0.0015)
    strike = rng.uniform(0.089, 0.16) if not bass else 0.24
    cents = rng.uniform(10, 19) * np.exp(-t / 0.022) + rng.uniform(-2.5, 2.5)
    if slide:
        cents += slide * taper((t - 0.09) / 0.105) * (1 - taper((t - 0.21) / 0.125))
    p = phase(f, cents)
    y = np.zeros_like(t)
    stiff = 0.000065 if zheng else 0.00016
    for i in range(1, 19):
        if i * f > 13500:
            break
        amp = np.sin(np.pi * i * strike) / (np.sin(np.pi * strike) * i ** (1.24 if bass else 1.19))
        body = 0.9 + 0.42 * np.exp(-(((i * f - (720 if zheng else 1060)) / 300) ** 2))
        amp *= body / (1 + (i * f / (1900 + 2500 * color)) ** 2)
        dt = tau / (1 + (i - 1) * (0.49 if bass else 0.224) + 0.026 * i * i)
        partial = p * (i * (1 + stiff * (i * i - 1)) ** 0.5) + rng.uniform(-0.29, 0.29)
        wave = np.sin(partial)
        if zheng and i <= 4:
            wave = 0.73 * wave + 0.27 * np.sin(partial * 1.0023 + 0.21)
        y += wave * np.exp(-t / dt) * np.float32(amp)
    strike_noise = noise(rng, t, 1250, 8500) * (0.065 if bass else 0.14)
    y += strike_noise * np.exp(-t / 0.008)
    y += 0.14 * np.exp(-t / 0.018) * np.sin(TAU * (141 if bass else 427) * t)
    env = taper(t / attack) * taper((length - t) / min(0.084, length * 0.38))
    env *= 1 - 0.85 * taper((t - dur) / damp)
    return y * env


def percussion(rng, kind, pitch):
    if kind in ("gu", "tang"):
        low = kind == "gu"
        t = seconds(0.92 if low else 0.56)
        f = (75 if low else 142) * pitch
        y = np.zeros_like(t)
        for i, a, decay in (
            (1, 1, 0.186),
            (1.59, 0.52, 0.138),
            (2.08, 0.39, 0.103),
            (2.92, 0.27, 0.072),
            (4.12, 0.21, 0.048),
            (6.7, 0.14, 0.025),
        ):
            p = TAU * f * i * (t + 0.014 * (1 - np.exp(-t / 0.018)))
            y += np.sin(p) * a * np.exp(-t / (decay if low else decay * 0.63))
        y += noise(rng, t, 280, 3800) * 0.30 * np.exp(-t / 0.015)
        y += noise(rng, t, 130, 750) * 0.22 * np.exp(-t / 0.079)
    elif kind == "clack":
        t = seconds(0.16)
        y = sum(
            a * np.sin(TAU * f * pitch * t) * np.exp(-t / decay)
            for f, a, decay in [
                (654, 0.96, 0.032),
                (1253, 0.62, 0.027),
                (1767, 0.26, 0.017),
                (2393, 0.15, 0.011),
            ]
        )
        y += noise(rng, t, 1000, 7000) * 0.37 * np.exp(-t / 0.008)
    elif kind == "gong":
        t = seconds(2.6)
        y = np.zeros_like(t)
        for i, a in [
            (1, 0.54),
            (1.49, 0.39),
            (1.52, 0.31),
            (2.04, 0.26),
            (2.73, 0.21),
            (3.61, 0.17),
            (4.87, 0.17),
            (6.8, 0.14),
            (7.91, 0.1),
            (10.3, 0.1),
            (15.1, 0.064),
        ]:
            v = t + 0.008 * (1 - np.exp(-t / 0.125))
            y += a * np.sin(TAU * 260 * i * pitch * v) * np.exp(-t * (1.29 + i * 0.54))
        y += 0.18 * noise(rng, t, 2300, 10500) * np.exp(-t / 0.36)
    else:
        t = seconds(0.54)
        y = noise(rng, t, 4600, 13200) * np.exp(-t / 0.093)
    return y * taper(t / (0.011 if kind == "gong" else 0.0012)) * taper((t[-1] - t) / 0.03)


def reed(rng, f, dur, suona):
    """唢呐有滑入和强烈的簧片共振。笙保留较稳定的和音。"""
    t = seconds(dur + 0.13)
    long = min(1, dur / 0.37)
    wobble = np.sin(t * TAU * rng.uniform(5.1, 6.3) + rng.uniform(0, 5))
    cents = rng.uniform(-3, 3) + wobble * (23 if suona else 5) * taper((t - 0.06) / 0.14)
    if suona:
        cents -= rng.uniform(45, 128) * long * np.exp(-t / 0.027)
        cents += 21 * np.sin(t * 23) * np.exp(-t / 0.082)
        cents -= 48 * taper((t - dur + 0.02) / 0.11)
    p = phase(f, cents)
    air = noise(rng, t, 2300, 6600)
    y = np.zeros_like(t)
    # Shape the double reed's bell and the quieter free reeds independently.
    for i in range(1, 23):
        h = f * i
        if h > 10200:
            break
        if suona:
            formant = (
                0.28
                + 1.5 * np.exp(-(((h - 1380) / 685) ** 2))
                + 0.82 * np.exp(-(((h - 3020) / 785) ** 2))
            )
            weight = formant * i**-0.61 * (0.85 if i % 2 == 0 else 1.0)
        else:
            weight = (1 if i % 2 else 0.54) * i**-0.80 / (1 + (h / 2300) ** 2)
        y += np.sin(p * i + 0.03 * air + rng.uniform(-1.3, 1.3)) * np.float32(weight)
    y *= np.float32(0.53 / max(0.001, y.std()))
    y += air * (0.026 + 0.08 * np.exp(-t / 0.018))
    envelope = taper(t / (min(0.028, dur * 0.24) if suona else 0.076)) * taper((dur + 0.122 - t) / 0.135)
    return y * envelope * (0.93 + 0.06 * wobble + 0.08 * np.sin(4.1 * t))


def struck(rng, f, dur, bell=False):
    """扬琴的双弦拍频和编钟的非整数倍泛音。"""
    length = min(3.2, dur + (1.5 if bell else 0.47))
    t = seconds(length)
    y = np.zeros_like(t)
    if bell:
        modes = (
            (0.5, 0.24),
            (1, 1),
            (1.496, 0.38),
            (2.013, 0.44),
            (2.68, 0.19),
            (3.73, 0.29),
            (5.51, 0.17),
            (6.44, 0.18),
            (8.76, 0.09),
            (10.17, 0.06),
        )
    else:
        modes = [(i * (1 + 0.000092 * i * i), np.sin(i * 0.47) * 1.7 / i**1.02) for i in range(1, 17)]
    p = t * np.float32(TAU * f)
    for mode, amp in modes:
        if f * mode > 14400:
            break
        decay = (1.21 if bell else 0.48) / (1 + mode * 0.15)
        wave = np.sin(p * np.float32(mode) + rng.uniform(-0.17, 0.17))
        if not bell:
            wave = 0.56 * wave + 0.44 * np.sin(p * np.float32(mode * 1.0038) + 0.4)
        y += wave * np.float32(amp) * np.exp(-t / decay)
    y += 0.19 * noise(rng, t, 1650, 7850) * np.exp(-t / 0.011)
    return y * taper(t / 0.0015) * taper((length - t) / 0.12)
