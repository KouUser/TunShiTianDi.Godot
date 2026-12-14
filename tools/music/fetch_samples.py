"""Download just the CC0 VSCO 2 CE recordings used by the offline arrangement."""

from __future__ import annotations

import argparse
import hashlib
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from time import sleep
from urllib.parse import quote
from urllib.request import urlopen

HERE = Path(__file__).resolve().parent
CACHE = HERE.parents[1] / "build/music-samples"
MANIFEST = json.loads((HERE / "orchestra.json").read_text("utf-8"))
FILES = MANIFEST["samples"]


def checked(data, sample):
    header = f"blob {len(data)}\0".encode()
    return len(data) == sample["size"] and hashlib.sha1(header + data).hexdigest() == sample["sha"]


def get_sample(sample):
    dest = CACHE / (sample["sha"] + ".wav")
    if dest.is_file() and checked(dest.read_bytes(), sample):
        return True
    path = quote(sample["path"])
    base = "https://raw.githubusercontent.com/sgossner/VSCO-2-CE/"
    url = base + MANIFEST["revision"] + "/" + path
    for trial in range(4):
        try:
            with urlopen(url, timeout=35) as response:
                data = response.read()
            if not checked(data, sample):
                raise ValueError("WAV file does not match pinned Git object")
            dest.write_bytes(data)
            print(sample["section"], sample["note"], dest.name, flush=True)
            return True
        except (OSError, ValueError) as exc:
            print("retry", trial, sample["path"], exc, flush=True)
            sleep(2**trial)
    return False


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--jobs", type=int, default=6)
    opts = cli.parse_args()
    CACHE.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(max_workers=opts.jobs) as pool:
        total = sum(pool.map(get_sample, FILES))
    print(f"Verified {total}/{len(FILES)} recordings")
    raise SystemExit(0 if total == len(FILES) else 1)
