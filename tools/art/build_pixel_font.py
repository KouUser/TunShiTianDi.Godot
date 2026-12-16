"""Build the three native grid sizes for the in-game pixel font (Python 3 + fonttools).

Pass a directory containing the monospaced otf.woff ZIPs for 8, 10 and 12 px:
https://github.com/TakWolf/fusion-pixel-font/releases/tag/2026.11.10
Run from the Godot project with: py -3.12 tools/art/build_pixel_font.py <directory>
"""
import argparse
import hashlib
import json
import re
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/ui/pixel"
DIGEST = {
    8: "0e4b2c46135da55271bcd751db87ab4e3d79b95c26852e93f324003efd531a61",
    10: "d8375922045d7534309886fd3af23b54d91b52a124e82e76a3dcff554d19a7e2",
    12: "ddab62f3e62b5cd437e375ccbf44ef38e4202e64485e792fe66d4f548b9b8d1b",
}


def characters():
    chars = set(chr(i) for i in range(32, 127))
    # Keep all level 1 and level 2 GB 2312 Hanzi as well as the project's rare names.
    for lead in range(0xB0, 0xF8):
        chars.update("".join(bytes([lead, trail]).decode("gb2312", errors="ignore")
                             for trail in range(0xA1, 0xFF)))
    chars.add("　")
    for path in (ROOT / "assets").rglob("*.json"):
        data = json.loads(path.read_text(encoding="utf-8-sig"))
        chars.update(json.dumps(data, ensure_ascii=False))
        if path.name == "reference_zh.json":
            chars.update(chr(g["unicode"]) for g in data["glyphs"])
    for path in (ROOT / "game").rglob("*"):
        if path.suffix in (".gd", ".tscn"):
            text = path.read_text(encoding="utf-8-sig")
            for literal in re.findall(r'"([^"\n]*)"', text):
                chars.update(literal)
    return sorted(ord(c) for c in chars if c.isprintable() or c == "　")


def load_sources(directory):
    sources, licenses = {}, {}
    for size, digest in DIGEST.items():
        path = directory / f"fusion-pixel-font-{size}px-monospaced-otf.woff-v2026.11.10.zip"
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Unexpected release archive: {path}")
        with ZipFile(path) as z:
            for name in z.namelist():
                if name.endswith(".txt"):
                    content = z.read(name)
                    if licenses.setdefault(name, content) != content:
                        raise ValueError(f"Inconsistent license: {name}")
            font = TTFont(BytesIO(z.read(f"fusion-pixel-{size}px-monospaced-zh_hans.otf.woff")))
            assert font["head"].unitsPerEm == size * 100
            sources[size] = (font, font.getBestCmap(), font.getGlyphSet())
    for name, content in licenses.items():
        file = OUT / name
        file.parent.mkdir(exist_ok=True, parents=True)
        file.write_bytes(content)
    return sources


def make_font(size, sources, codes):
    # Every dot is 100 units square. Preserve contours exactly, with no resampling.
    src = sources[size][0]
    asc, desc = src["hhea"].ascent, src["hhea"].descent
    cmap = {code: f"uni{code:04X}" for code in codes}
    glyphs, metrics, extra = {}, {}, []
    for code, name in [(None, ".notdef"), *cmap.items()]:
        native = size
        if code is not None and code not in sources[size][1]:
            # Some names (瓒、阚、贲…) only have a smaller strike. Center whole dots.
            native = next(s for s in (8, 10, 12) if code in sources[s][1])
            extra.append(chr(code))
        font, lookup, glyph_set = sources[native]
        glyph = glyph_set[lookup[code] if code is not None else ".notdef"]
        width = glyph.width * size // native
        pen = T2CharStringPen(width, None)
        dx = ((width - glyph.width) // 200) * 100
        dy = asc - font["hhea"].ascent - (size - native) * 50
        glyph.draw(TransformPen(pen, (1, 0, 0, 1, dx, dy)))
        glyphs[name] = pen.getCharString()
        metrics[name] = width, glyph.lsb + dx

    family = f"Three Kingdoms Grid {size}"
    psname = f"ThreeKingdomsGrid{size}-Regular"
    fb = FontBuilder(size * 100, isTTF=False)
    fb.setupGlyphOrder(list(glyphs))
    fb.setupCharacterMap(cmap)
    fb.setupCFF(psname, {"FullName": family, "FamilyName": family, "Weight": "Regular"}, glyphs, {})
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=asc, descent=desc, lineGap=0)
    fb.setupNameTable({
        "familyName": family, "styleName": "Regular", "psName": psname,
        "fullName": family, "uniqueFontIdentifier": f"{psname}-1.0",
        "copyright": src["name"].getDebugName(0),
        "licenseDescription": src["name"].getDebugName(13),
        "licenseInfoURL": "https://openfontlicense.org/",
        "description": "Game subset of Fusion Pixel Font, zh-Hans, v2026.11.10",
    })
    fb.setupOS2(sTypoAscender=asc, sTypoDescender=desc, sTypoLineGap=0,
                usWinAscent=asc, usWinDescent=-desc)
    fb.setupPost()
    fb.font.recalcTimestamp = False
    fb.font["head"].created = fb.font["head"].modified = 3877113600
    path = OUT / f"grid_{size}.otf"
    fb.save(path)
    assert set(TTFont(path).getBestCmap()) == set(codes)
    print(f"{size}px: {len(codes)} characters, {len(extra)} using an alternate strike")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    inputs = load_sources(parser.parse_args().directory)
    charset = characters()
    for grid in DIGEST:
        make_font(grid, inputs, charset)
