"""Offline arrangements for the Godot soundtrack. No runtime DSP or sample library."""

from __future__ import annotations

import argparse
import json
import subprocess
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import imageio_ffmpeg
import numpy as np
import pyloudnorm
from scipy import signal

HERE = Path(__file__).resolve().parent
MUSIC = HERE.parents[1] / "assets/resources/Rom/Audio"
RATE = 48000
TAU = np.float32(2 * np.pi)
# Pitch transpositions, dizi, bowed lead, pipa, zheng, bowed harmony,
# bass, percussion, ambience, brightness, and gong accents.
PARTS = {
    "20": (-12, -12, 0.97, 0.23, 0.45, 0.71, 0.13, 0.64, 0.00, 0.27, 0.53, 0.00),  # 村庄
    "21": (-12, -12, 0.31, 0.63, 0.39, 0.66, 0.31, 0.68, 0.00, 0.31, 0.33, 0.00),
    "22": (-12, -12, 0.65, 0.42, 0.56, 0.67, 0.38, 0.85, 0.85, 0.23, 0.86, 0.65),  # 序章
    "23": (-12, -12, 0.54, 0.50, 0.84, 0.71, 0.31, 0.90, 1.0, 0.17, 0.94, 0.47),
    "24": (-12, 0, 0.50, 0.53, 0.88, 0.74, 0.28, 0.88, 1.0, 0.18, 0.90, 0.48),
    "25": (0, 0, 0.55, 0.55, 0.80, 0.65, 0.37, 0.86, 1.0, 0.18, 0.86, 0.52),
    "26": (-12, -12, 0.62, 0.53, 0.85, 0.72, 0.36, 0.91, 1.26, 0.20, 0.96, 0.68),  # 守关
    "27": (-12, -12, 0.74, 0.29, 0.48, 0.73, 0.23, 0.74, 0.69, 0.23, 0.76, 0.25),
    "28": (0, 0, 0.54, 0.51, 0.56, 0.69, 0.27, 0.82, 0.73, 0.26, 0.66, 0.31),
    "29": (-12, -12, 0.92, 0.32, 0.37, 0.66, 0.27, 0.62, 0.44, 0.31, 0.53, 0.00),  # 城镇
    "2a": (-12, -12, 0.51, 0.53, 0.64, 0.66, 0.30, 0.83, 0.86, 0.25, 0.66, 0.36),
    "2b": (-12, -12, 0.56, 0.15, 0.55, 0.72, 0.15, 0.62, 0.28, 0.25, 0.51, 0.00),
    "2c": (-12, -12, 0.51, 0.29, 0.72, 0.80, 0.29, 0.72, 0.00, 0.30, 0.68, 0.39),
    "2d": (0, 0, 0.47, 0.58, 0.37, 0.67, 0.32, 0.69, 0.39, 0.31, 0.46, 0.24),
    "2e": (-12, -12, 0.39, 0.31, 0.48, 0.65, 0.16, 0.72, 0.54, 0.39, 0.26, 0.17),  # 洞窟
    "2f": (0, 0, 0.60, 0.34, 0.75, 0.71, 0.29, 0.75, 0.00, 0.22, 0.90, 0.66),
    "30": (-12, -12, 0.28, 0.69, 0.24, 0.69, 0.32, 0.76, 0.00, 0.34, 0.31, 0.18),
    "31": (-12, -12, 0.51, 0.15, 0.52, 0.70, 0.16, 0.63, 0.00, 0.34, 0.40, 0.00),
    "32": (0, 0, 0.55, 0.21, 0.78, 0.77, 0.21, 0.59, 0.00, 0.24, 0.75, 0.42),
}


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
    vib = (32 if bow else 19) * taper((t - 0.051) / 0.206)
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
            body *= 0.78 + 0.47 * np.exp(-(((i * f - 1160) / 430) ** 2))
        wave = np.sin(p * i + rng.uniform(-2.5, 2.5) + 0.02 * i * drift)
        y += wave * (weight * body) * (brill if i > 1 else 1)
    y += air * (0.019 if bow else 0.042) * (0.74 + 2.5 * np.exp(-t / 0.033))
    if not bow:
        y += noise(rng, t, f * 0.84, f * 1.18) * 0.076
        y += noise(rng, t, f * 1.89, f * 2.12) * 0.023
    env = taper(t / rise) * (1 - taper((t - dur) / (0.183 if bow else 0.108)))
    env *= 0.94 + 0.06 * drift + cycle * (0.042 if bow else 0.026)
    if not bow:
        env *= 0.86 + 0.14 * np.exp(-t * 8) - 0.11 * taper((t - dur * 0.64) / max(0.06, dur * 0.36))
    return y * env


def pluck(rng, f, dur, color, kind, slide=0):
    # Inharmonic string modes, short pick transient and wood resonance.
    zheng, bass = kind == "zheng", kind == "bass"
    tone = 0.72 if zheng else (0.51 if bass else 0.27)
    tau = tone * (260 / max(f, 120)) ** 0.34
    damp = 0.68 if zheng else (0.18 if bass else 0.18)
    length = min(2.6 * tau, dur + damp)
    t = seconds(length)
    attack = 0.003 if zheng else (0.0045 if bass else 0.0015)
    strike = rng.uniform(0.089, 0.16) if not bass else 0.24
    cents = rng.uniform(10, 19) * np.exp(-t / 0.022) + rng.uniform(-2.5, 2.5)
    if slide:
        cents += slide * taper((t - 0.09) / 0.105) * (1 - taper((t - 0.21) / 0.125))
    p = phase(f, cents)
    y = np.zeros_like(t)
    stiff = 0.00012 if zheng else 0.00021
    for i in range(1, 19):
        if i * f > 13500:
            break
        amp = np.sin(np.pi * i * strike) / (np.sin(np.pi * strike) * i ** (1.24 if bass else 1.19))
        body = 0.9 + 0.42 * np.exp(-(((i * f - (720 if zheng else 1060)) / 300) ** 2))
        amp *= body / (1 + (i * f / (1900 + 2500 * color)) ** 2)
        dt = tau / (1 + (i - 1) * (0.49 if bass else 0.31) + 0.026 * i * i)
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


def stage(k, notes, start, end):
    tr0, tr1, flute, erhu, pipa, zheng, harmony, bass, drums, room, color, gong = PARTS[k]
    rng = np.random.default_rng(805 + int(k, 16))
    martial = k in ("22", "23", "24", "25", "26", "2a", "2f")
    length = end - start
    # Ties across the repeat point (notably the long bass of track 21) belong
    # to the last attack of the loop. Preserve the full held note and tail.
    ties = {}
    if start:
        for voice, part in enumerate(notes[:3]):
            for s, e, n, _ in part:
                if s < start < e and abs((s + length) - part[-1][0]) < RATE * 0.005 and n == part[-1][2]:
                    ties[voice] = e - start
    audio = np.zeros((length + 5 * RATE + max(ties.values(), default=0), 2), dtype=np.float32)

    def place(x, sample, gain, pan):
        if not gain:
            return
        pos = max(0, sample - start)
        # A sustained note may extend several seconds beyond the first pass.
        x = x[: len(audio) - pos]
        azimuth = (1 + pan) * np.pi / 4
        audio[pos : pos + len(x), 0] += x * np.float32(gain * np.cos(azimuth))
        audio[pos : pos + len(x), 1] += x * np.float32(gain * np.sin(azimuth))

    for voice, part in enumerate(notes[:3]):
        last = None
        for j, (s, e, n, velocity) in enumerate(part):
            if s < start or s >= end:
                continue
            if j == len(part) - 1 and voice in ties:
                e = end + ties[voice]
            dur = max(0.03, (e - s) / RATE)
            length_gain = min(1, 0.77 + dur * 1.5)
            gain = (velocity / 10) ** 0.8 * rng.uniform(0.92, 1.06)
            gain *= 1 + 0.058 * np.cos(s / RATE * 1.47)
            hit = s + rng.integers(0, 210)
            if voice == 2:
                # Bass follows the original triangle, with its lower octave.
                f = hz(n - 12 if n <= 78 else n - 24)
                place(pluck(rng, f, dur, color, "bass"), hit, gain * bass, -0.035)
                if dur >= 0.09:
                    place(sustain(rng, f, dur, 0.24, True), hit + 184, gain * bass * 0.37, 0.06)
                if dur >= 0.26 and k in ("20", "21", "29", "2b", "2c", "2d", "31"):
                    place(
                        pluck(rng, f * 2, dur * 0.7, 0.48, "zheng"), hit + 685, gain * bass * 0.43, -0.53
                    )
                continue
            pitch = n + (tr0 if voice == 0 else tr1)
            # Keep the registration of phrases intact, soften the very high runs.
            if pitch < 42:
                pitch += 12
            f = hz(pitch)
            gain *= min(1.20, (490 / f) ** 0.30)
            long = min(1, dur / 0.21)
            ornament = 0
            if last is not None and dur > 0.27 and abs(last - pitch) in (2, 3, 4, 5, 7):
                if rng.random() < 0.4:
                    ornament = np.sign(last - pitch) * rng.uniform(78, 152)
            last = pitch
            if voice == 0:
                # Let the flute take the opening in its bright register,
                # then hand the high phrases to the lower xiao register.
                lead = f
                high = {
                    "20": (8.51, 7.98),
                    "29": (19.53, 19.53),
                    "2a": (14.7, 14.7),
                    "26": (5.55, 3.7),
                    "22": (5.58, 0.0),
                    "21": (7.8, 7.8),
                }
                if k in high and (s - start) / RATE < high[k][bool(start)]:
                    lead *= 2
                place(
                    sustain(rng, lead, dur, color, False, ornament),
                    hit + 119,
                    gain * flute * length_gain * min(1, (680 / lead) ** 0.51),
                    0.11,
                )
                if dur >= 0.082:
                    # Erhu sits behind, doubling the large melodic leaps an octave down.
                    bow_f = f * (0.5 if pitch >= 77 else 1)
                    place(
                        sustain(rng, bow_f, dur, color, True, ornament),
                        hit + 536,
                        gain * erhu * long,
                        -0.43,
                    )
                pick_f = f * (2 if tr0 < 0 and pitch < 70 and lead == f else 1)
                place(pluck(rng, pick_f, dur, color, "pipa"), hit, gain * pipa * 0.91, 0.62)
                # Pipa lunzhi rolls on sustained accents only.
                if dur > 0.42 and (martial or j % 3 == 0):
                    delay = 0.071
                    while delay < min(0.48, dur - 0.072):
                        pick = pluck(rng, pick_f, 0.07, color, "pipa")
                        place(pick, hit + int(delay * RATE), gain * pipa * (0.54 - delay * 0.37), 0.59)
                        delay += rng.uniform(0.059, 0.078)
            else:
                bend = 0 if dur < 0.34 or rng.random() < 0.48 else rng.uniform(46, 106)
                place(pluck(rng, f, dur, color, "zheng", bend), hit, gain * zheng, -0.66)
                if dur > 0.11:
                    place(sustain(rng, f, dur, 0.47, True), hit + 830, gain * harmony * long, 0.42)
                if dur > 0.40:
                    place(
                        pluck(rng, f * 2, dur * 0.45, 0.56, "zheng"),
                        hit + 1140,
                        gain * zheng * 0.39,
                        -0.46,
                    )
    # Zheng sweeps answer the long notes, following each theme's pentatonic mode.
    ornaments = {
        "20": ((4.27, 8.53, 17.05, 23.97, 32.48), (48, 51, 53, 55, 58)),
        "22": ((5.60, 15.84, 30.75), (45, 48, 50, 52, 55)),
        "27": ((0.48, 7.91, 22.82), (44, 46, 48, 51, 53)),
        "29": ((3.74, 9.33, 18.64, 29.83), (51, 54, 56, 58, 61)),
        "2b": ((2.41, 10.39, 14.38), (43, 45, 47, 50, 52)),
        "2c": ((10.66, 19.17, 25.55), (46, 48, 50, 53, 55)),
        "2f": ((3.41,), (41, 43, 45, 48, 50)),
        "31": ((1.68,), (48, 50, 52, 55, 57)),
        "32": ((1.35,), (48, 50, 52, 55, 57)),
    }
    if k in ornaments:
        cues, scale = ornaments[k]
        for j, cue in enumerate(cues):
            pos = round(cue * RATE) - (start - length if start else 0)
            if not 0.34 * RATE < pos < length:
                continue
            for i in range(9):
                step = 4 + (8 - i if j % 2 else i)
                delay = (0.31 if j % 2 else 0.26) * ((9 - i) / 9) ** 1.31
                pitch = scale[step % 5] + 12 * (step // 5)
                place(
                    pluck(rng, hz(pitch), 0.15, 0.62, "zheng"),
                    start + pos - round(delay * RATE),
                    0.18 + 0.023 * i,
                    -0.75 + 0.10 * i,
                )
    for j, (s, timbre, vol) in enumerate(notes[3]):
        if not start <= s < end:
            continue
        gain = drums * min(1.14, vol / 10) * rng.uniform(0.92, 1.07)
        hit = s + rng.integers(0, 154)
        if timbre >= 9 or (k in ("27", "28", "2d") and j % 4 == 0):
            kind, amp, pan = "gu", 0.91 if martial else 0.62, 0.025
            if j % 4 == 0:
                place(percussion(rng, "cymbal", 1), hit, gain * 0.136, -0.42)
        elif timbre >= 5 or (martial and j % 2 == 1) or (k == "28" and j % 4 == 2):
            kind, amp, pan = "tang", 0.65, 0.32 if j % 4 < 2 else -0.32
            place(percussion(rng, "clack", 0.92), hit, gain * 0.23, -pan)
        elif timbre >= 3 and j % 2:
            kind, amp, pan = "clack", 0.39, 0.49
        else:
            kind, amp, pan = "cymbal", 0.178, -0.55
        place(percussion(rng, kind, rng.uniform(0.946, 1.055)), hit, gain * amp, pan)
    if gong:
        onsets = [n[0] for n in notes[0] if start <= n[0] < end]
        if onsets:
            accents = [onsets[0]]
            if martial and length > 15 * RATE:
                accents += [next((s for s in onsets if s > start + length * 0.50), onsets[-1])]
            if k in ("2f", "32"):
                accents += [onsets[-1]]
            for s in accents:
                place(percussion(rng, "gong", 0.89 if martial else 1.28), s, gong, -0.28)
                if martial or k == "32":
                    place(percussion(rng, "gu", 1), s, 0.86, 0.06)
    return hall(audio, room, k)


def hall(audio, wet, k):
    # Matching first reflections and decorrelated tails, also audible in mono.
    rng = np.random.default_rng(51396 + int(k, 16))
    t = seconds(1.86)
    dry = band(audio, 31, 15100)
    sends = band(dry, 155, 6400)
    for c in range(2):
        ir = rng.standard_normal(len(t), dtype=np.float32)
        ir *= taper((t - 0.025) / 0.048) * np.exp(-t * (6.65 - 7.2 * wet))
        ir /= np.linalg.norm(ir)
        for delay, gain in zip([0.021, 0.037, 0.059, 0.088, 0.114], [0.45, 0.37, 0.33, 0.27, 0.23]):
            ir[round(RATE * (delay + rng.uniform(-0.008, 0.008)))] += gain
        source = sends[:, c] * 0.53 + sends[:, 1 - c] * 0.68
        dry[:, c] += wet * signal.oaconvolve(source, ir)[: len(audio)]
    return dry


def render_one(args):
    k, track, score, target = args
    start = track["loopStartSamples"]
    end = track["loopEndSamples"] or track["recordedSamples"]
    if start:
        first = stage(k, score, 0, start)[:start].copy()
        repeat = stage(k, score, start, end)
        length = end - start
        loop = repeat[:length]
        loop[: len(repeat) - length] += repeat[length:]
        # Intro and loop may use different articulations. Join on the same decay.
        n = int(0.062 * RATE)
        w = taper(np.arange(n, dtype=np.float32) / (n - 1))[:, None]
        first[-n:] *= 1 - w
        first[-n:] += loop[-n:] * w
        # Avoid a click when a player decodes the two Vorbis blocks independently.
        ramp = taper(np.linspace(0, 1, 144, dtype=np.float32))[:, None]
        first[-len(ramp) :] *= ramp[::-1]
        loop[: len(ramp)] *= ramp
        loop[-len(ramp) :] *= ramp[::-1]
        mix = np.concatenate([first, loop])
    else:
        mix = stage(k, score, 0, end)[:end].copy()
        n = int(0.14 * RATE)
        mix[-n:] *= taper(np.linspace(1, 0, n, dtype=np.float32))[:, None]
    meter = pyloudnorm.Meter(RATE)
    loudness = meter.integrated_loudness(mix)
    goal = (
        -21.55
        if k in ("22", "23", "24", "25", "26", "2f")
        else (-23.3 if k in ("2b", "2e", "31") else -22.55)
    )
    mix *= 10 ** ((goal - loudness) / 20)
    mix = 0.90 * np.tanh(mix / 0.90)
    name = "music_" + k
    outputs = [(name, mix[start:])]
    if start:
        outputs.append((name + "_intro", mix[:start]))
    for file, samples in outputs:
        subprocess.run(
            [
                imageio_ffmpeg.get_ffmpeg_exe(),
                "-nostdin",
                "-loglevel",
                "error",
                "-y",
                "-f",
                "f32le",
                "-ar",
                str(RATE),
                "-ac",
                "2",
                "-i",
                "pipe:0",
                "-c:a",
                "libvorbis",
                "-q:a",
                "2.7",
                str(target / (file + ".ogg")),
            ],
            input=samples.astype("<f4", copy=False).tobytes(),
            check=True,
        )
    return k


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("tracks", nargs="*", help="hex track IDs, e.g. 20 29 2f")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    catalog = json.loads((MUSIC / "audio_catalog.json").read_text("utf-8-sig"))
    table = {f"{t['id']:02x}": t for t in catalog["tracks"] if t["kind"] == "music"}
    scores = json.loads((HERE / "score.json").read_text("utf-8"))
    args.out.mkdir(parents=True, exist_ok=True)
    work = [(k, table[k], scores[k], args.out) for k in (args.tracks or PARTS)]
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        for k in pool.map(render_one, work):
            print(k, table[k]["label"], flush=True)


if __name__ == "__main__":
    main()
