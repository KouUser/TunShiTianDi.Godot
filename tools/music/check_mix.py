"""Decode the candidate arrangements, compare time bases and check both loop joins."""

import argparse
import json
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import pyloudnorm
import soundfile as sf
import soxr

RATE = 48000
MUSIC = Path(__file__).resolve().parents[2] / "assets/resources/Rom/Audio"


def check(pair):
    root, name = pair
    path = root / name
    audio, rate = sf.read(path, dtype="float32", always_2d=True)
    original = sf.info(MUSIC / "FC" / name)
    errors = []
    if (rate, audio.shape) != (RATE, (original.frames, 2)):
        errors.append("format or sample count changed")
    if not np.isfinite(audio).all() or np.any(audio.std(axis=0) < 0.002):
        errors.append("invalid or silent channel")
    peak = max(
        float(np.abs(soxr.resample(chunk, RATE, RATE * 4)).max())
        for chunk in np.array_split(audio, 1 + len(audio) // (RATE * 6))
    )
    if peak >= 0.99:
        errors.append("insufficient peak headroom")
    loudness = pyloudnorm.Meter(RATE).integrated_loudness(audio)
    if not -26 <= loudness <= -18:
        errors.append("unexpected loudness")
    seam = 0.0
    if int(name[6:8], 16) <= 0x2E:
        next_sample, _ = sf.read(root / name.replace("_intro", ""), frames=1, dtype="float32")
        seam = float(np.max(abs(audio[-1] - next_sample[0])))
        if seam > 0.01:
            errors.append("abrupt boundary")
    return {
        "file": name,
        "samples": len(audio),
        "LUFS": round(loudness, 2),
        "dBTP": round(float(20 * np.log10(peak)), 2),
        "join_step": round(seam, 7),
        "errors": errors,
    }


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("directory", type=Path)
    cli.add_argument("--jobs", type=int, default=4)
    cli.add_argument("--report", type=Path)
    args = cli.parse_args()
    names = sorted(p.name for p in (MUSIC / "FC").glob("music_*.ogg"))
    if len(names) != 34 or {p.name for p in args.directory.glob("music_*.ogg")} != set(names):
        raise SystemExit("Expected all 34 arrangements matching the originals")
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        rows = list(pool.map(check, [(args.directory, n) for n in names]))
    if args.report:
        args.report.write_text(json.dumps(rows, indent=2), "utf-8")
    for row in rows:
        if row["errors"]:
            print(row)
    print(len(rows), "segments;", sum(bool(r["errors"]) for r in rows), "with issues")
    for field in ("LUFS", "dBTP", "join_step"):
        print(field, min(s[field] for s in rows), max(s[field] for s in rows))
    raise SystemExit(int(any(r["errors"] for r in rows)))


if __name__ == "__main__":
    main()
