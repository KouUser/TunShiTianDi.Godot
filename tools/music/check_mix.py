"""Decode the candidate arrangements, compare time bases and check both loop joins."""

import argparse
import json
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
import pyloudnorm
import soundfile as sf
import soxr
from charts import RIFT_LOOPS
from enhancement import read_lead

RATE = 48000
MUSIC = Path(__file__).resolve().parents[2] / "assets/resources/Rom/Audio"


def check(pair):
    root, name = pair
    path = root / name
    audio, rate = sf.read(path, dtype="float32", always_2d=True)
    key = path.stem[6:8]
    rift = key in RIFT_LOOPS
    original = sf.info(MUSIC / ("FC2" if rift else "FC") / path.name)
    errors = []
    if (rate, audio.shape) != (RATE, (original.frames, 2)):
        errors.append("format or sample count changed")
    if not np.isfinite(audio).all() or np.any(audio.std(axis=0) < 0.002):
        errors.append("invalid or silent channel")
    if errors:
        return {"file": name, "errors": errors}
    lead = read_lead(MUSIC, None, {}, key, len(audio), path.stem.endswith("_intro"))
    mid = audio.mean(axis=1)
    similarity = np.dot(mid, lead) / (np.linalg.norm(mid) * np.linalg.norm(lead))
    if similarity < 0.55:
        errors.append("FC lead absent, too quiet or out of sync")
    if (audio[:, 0] - audio[:, 1]).std() < 0.001:
        errors.append("missing stereo accompaniment")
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
    if int(key, 16) <= 0x2E:
        if rift:
            next_sample = audio[RIFT_LOOPS[key]]
        else:
            first, _ = sf.read(root / name.replace("_intro", ""), frames=1, dtype="float32")
            next_sample = first[0]
        seam = float(np.max(abs(audio[-1] - next_sample)))
        if seam > 0.01:
            errors.append("abrupt boundary")
    return {
        "file": name,
        "samples": len(audio),
        "LUFS": round(loudness, 2),
        "dBTP": round(float(20 * np.log10(peak)), 2),
        "join_step": round(seam, 7),
        "fc_correlation": round(float(similarity), 4),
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
    rift = {f"Rift/music_{k}.ogg" for k in RIFT_LOOPS}
    if {p.relative_to(args.directory).as_posix() for p in (args.directory / "Rift").glob("*.ogg")} != rift:
        raise SystemExit("Expected all three time-rift arrangements")
    names.extend(sorted(rift))
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        rows = list(pool.map(check, [(args.directory, n) for n in names]))
    if args.report:
        args.report.write_text(json.dumps(rows, indent=2), "utf-8")
    for row in rows:
        if row["errors"]:
            print(row)
    print(len(rows), "segments;", sum(bool(r["errors"]) for r in rows), "with issues")
    if any("join_step" not in r for r in rows):
        raise SystemExit(1)
    for field in ("LUFS", "dBTP", "join_step", "fc_correlation"):
        print(field, min(s[field] for s in rows), max(s[field] for s in rows))
    raise SystemExit(int(any(r["errors"] for r in rows)))


if __name__ == "__main__":
    main()
