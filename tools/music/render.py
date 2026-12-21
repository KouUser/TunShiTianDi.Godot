"""Render the alternate in-game BGM. The FC recordings and event clock are read-only."""

from __future__ import annotations

import argparse
import json
import subprocess
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import imageio_ffmpeg
import numpy as np
import pyloudnorm
import soundfile as sf
from arrangement import WAR, Stage
from charts import RIFT_LOOPS, SCORES
from enhancement import desk_gains, normalize, read_lead, rhythm
from instruments import RATE, band, seconds, taper
from scipy import signal

HERE = Path(__file__).resolve().parent
MUSIC = HERE.parents[1] / "assets/resources/Rom/Audio"

# Front soloists, split strings, rear brass and percussion each have a
# separate early-reflection send. Bass fundamentals stay close to centre.
BALANCE = {
    "folk": (1.26, 0.68, 54),
    "strings": (1.01, 0.87, 38),
    "winds": (0.86, 1.09, 71),
    "drums": (1.03, 0.94, 31),
}


def hall(stage, stems):
    rng = np.random.default_rng(29044 + int(stage.k, 16))
    dry = np.zeros_like(stage.tracks["folk"])
    send = np.zeros_like(dry)
    gains = desk_gains(stage.k)
    for name, (level, distance, cutoff) in BALANCE.items():
        x = band(stage.tracks.pop(name), cutoff, 16400)
        x *= level
        if stems:
            label = "loop" if stage.start else "intro"
            sf.write(
                stems / f"{stage.k}_{label}_{name}.wav",
                x[: stage.end - stage.start] * 0.06,
                RATE,
                subtype="FLOAT",
            )
        x = normalize(x, gains[name], stage.end - stage.start)
        dry += x
        send += distance * x
    rhythm(stage, dry)
    send = band(send, 147, 7200)
    t = seconds(2.83)
    for c in range(2):
        ir = rng.standard_normal(len(t), dtype=np.float32)
        ir *= taper((t - 0.035) / 0.080) * np.exp(-t * (3.22 if stage.grand else 3.72))
        ir /= np.linalg.norm(ir)
        for delay, strength in zip((0.019, 0.034, 0.052, 0.073, 0.111), (0.53, 0.40, -0.33, 0.27, 0.19)):
            ir[round(RATE * (delay + rng.uniform(-0.004, 0.004)))] += strength
        source = send[:, c] * 0.65 + send[:, 1 - c] * 0.63
        dry[:, c] += (0.30 if stage.grand else 0.27) * signal.oaconvolve(source, ir)[: len(dry)]
    return dry


def stage_mix(key, score, start, end, stems):
    stage = Stage(key, start, end)
    if key in RIFT_LOOPS:
        # The sequel's two upper voices are already present in the FC track.
        # Give the sampled desks an independent answer on the bass changes.
        stage.orchestrate()
        stage.percussion([])
    else:
        stage.play_score(score)
    for kind in ("violin", "cello"):
        if stage.counts[kind] == 0:
            raise ValueError(f"Missing string desk {kind} in {key} at {start}")
    return hall(stage, stems), dict(stage.counts)


def render_one(args):
    key, track, score, target, stems, pcm, hashes = args
    start = track["loopStartSamples"]
    end = track["loopEndSamples"] or track["recordedSamples"]
    rift = key in RIFT_LOOPS
    intro, events = stage_mix(key, score, 0, end if rift else start or end, stems)
    mix = np.zeros((end, 2), "f")
    if rift:
        mix[:] = intro[:end]
        tail = intro[end:]
        mix[start : start + len(tail)] += tail
        mix += read_lead(MUSIC, None, hashes, key, end, False)[:, None]
        # The one-file FC2 stream crosses this point both on first play
        # and on repeat. Land at zero on either side of the loop marker.
        w = taper(np.linspace(0, 1, 96, dtype="f"))[:, None]
        mix[start - len(w) : start] *= w[::-1]
        mix[start : start + len(w)] *= w
        mix[-len(w) :] *= w[::-1]
        loop_events = {}
    elif start:
        mix[:start] = intro[:start]
        del intro
        repeat, loop_events = stage_mix(key, score, start, end, stems)
        length = end - start
        loop = mix[start:]
        loop[:] = repeat[:length]
        tail = repeat[length:]
        loop[: len(tail)] += tail
        # Both transitions land in the same held strings, gong and room tail.
        n = round(0.18 * RATE)
        w = taper(np.linspace(0, 1, n, dtype="f"))[:, None]
        mix[start - n : start] *= 1 - w
        mix[start - n : start] += loop[-n:] * w
        mix[:start] += read_lead(MUSIC, pcm, hashes, key, start, True)[:, None]
        loop += read_lead(MUSIC, pcm, hashes, key, length, False)[:, None]
        ramp = taper(np.linspace(0, 1, 144, dtype="f"))[:, None]
        mix[start - len(ramp) : start] *= ramp[::-1]
        loop[: len(ramp)] *= ramp
        loop[-len(ramp) :] *= ramp[::-1]
        del repeat, tail
    else:
        mix[:] = intro[:end]
        mix += read_lead(MUSIC, pcm, hashes, key, end, False)[:, None]
        n = round(0.16 * RATE)
        mix[-n:] *= taper(np.linspace(1, 0, n, dtype="f"))[:, None]
        loop_events = {}
    mix[:96] *= taper(np.linspace(0, 1, 96, dtype="f"))[:, None]
    meter = pyloudnorm.Meter(RATE)
    goal = (
        -20.5 if key in WAR | {"22", "2f"} else -22.9 if key in ("21", "2b", "2e", "30", "31") else -21.6
    )
    mix *= 10 ** ((goal - meter.integrated_loudness(mix)) / 20)
    mix = 0.88 * np.tanh(mix / 0.88)
    if not np.isfinite(mix).all():
        raise ValueError(f"Invalid mix for track {key}")
    outputs = [("", mix if rift else mix[start:])]
    if rift:
        target = target / "Rift"
        target.mkdir(exist_ok=True)
    elif start:
        outputs.append(("_intro", mix[:start]))
    for suffix, data in outputs:
        dest = target / f"music_{key}{suffix}.ogg"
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
                "5.2",
                str(dest),
            ],
            input=data.astype("<f4", copy=False).tobytes(),
            check=True,
        )
        check = sf.info(dest)
        if (check.samplerate, check.channels, check.frames) != (RATE, 2, len(data)):
            raise ValueError(f"Unexpected stream format or length at {dest}")
    return key, {"intro": events, "loop": loop_events, "target_lufs": goal}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tracks", nargs="*", choices=None, help="hexadecimal song IDs, e.g. 22 26")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--fc-wav", type=Path, help="optional directory of verified lossless campaign masters")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--stems", action="store_true", help="write the four dry submixes for review")
    args = parser.parse_args()
    if args.out.resolve().is_relative_to(MUSIC.resolve()):
        parser.error("Render into a separate directory and audition before replacing game audio.")
    catalog = json.loads((MUSIC / "audio_catalog.json").read_text("utf-8-sig"))
    table = {f"{t['id']:02x}": t for t in catalog["tracks"] if t["kind"] == "music"}
    hashes = {x["file"]: x["sha256"] for x in catalog["files"]}
    for key, offset in RIFT_LOOPS.items():
        info = sf.info(MUSIC / "FC2" / f"music_{key}.ogg")
        table[key] = {"label": "时空错乱 " + key, "loopStartSamples": offset, "loopEndSamples": info.frames}
    scores = json.loads((HERE / "score.json").read_text("utf-8"))
    args.out.mkdir(parents=True, exist_ok=True)
    stems = args.out / "stems" if args.stems else None
    if stems:
        stems.mkdir(exist_ok=True)
    work = [
        (k, table[k], scores.get(k), args.out, stems, args.fc_wav, hashes)
        for k in (args.tracks or SCORES)
    ]
    report = {}
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        for k, stats in pool.map(render_one, work):
            print(k, table[k]["label"], flush=True)
            report[k] = stats
    (args.out / "instrumentation.json").write_text(json.dumps(report, indent=2), "utf-8")


if __name__ == "__main__":
    main()
