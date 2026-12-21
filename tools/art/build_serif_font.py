"""Build the optional serif font using the same character set as the pixel font.

Run with Python 3 and fonttools from the project root.
The original OTF is kept for future localization. See licenses/SourceHanSerif-OFL.txt.
"""
import json

from fontTools import subset
from fontTools.ttLib import TTFont
from build_pixel_font import ROOT, characters

SOURCE = ROOT / "assets/resources/Presentation/NostalgicUi/SourceHanSerifSC-Heavy.otf"
OUTPUT = ROOT / "assets/ui/tstd_serif.otf"


def build():
    font = TTFont(SOURCE, recalcTimestamp=False)
    # Keep names used in game data, including uncommon Hanzi outside GB 2312.
    required = set(characters())
    # ROM atlas entries encode characters as integers, including kana and Greek letters.
    for path in (ROOT / "assets/resources").rglob("*.json"):
        data = json.loads(path.read_text(encoding="utf-8-sig"))
        if isinstance(data, dict):
            required.update(g["unicode"] for g in data.get("glyphs", []) if "unicode" in g)
    for path in (ROOT / "game").rglob("*"):
        if path.suffix in {".tscn", ".gd"}:
            required.update(map(ord, path.read_text(encoding="utf-8-sig")))
    source_map = font.getBestCmap()
    widths = {cp: font["hmtx"][name] for cp, name in source_map.items() if cp in required}
    options = subset.Options()
    options.name_IDs += [13, 14]  # Keep copyright and license information.
    options.layout_features = ["kern", "liga", "locl", "ccmp", "mark", "mkmk"]
    sub = subset.Subsetter(options=options)
    sub.populate(unicodes=widths)
    sub.subset(font)
    # The original family has a reserved name. Use a separate identity for the subset.
    names = {1: "TSTD Serif", 2: "Heavy", 3: "TSTDSerif-Heavy", 4: "TSTD Serif Heavy",
             6: "TSTDSerif-Heavy", 16: "TSTD Serif", 17: "Heavy"}
    for record in font["name"].names:
        if record.nameID in names:
            record.string = names[record.nameID].encode(record.getEncoding())
    cff = font["CFF "].cff
    top = cff.topDictIndex[0]
    cff.fontNames[0] = names[6]
    top.FamilyName, top.FullName = names[1], names[4]
    for i, fd in enumerate(top.FDArray):
        fd.FontName = f"TSTDSerif-Heavy-{i}"
    font.save(OUTPUT)
    with TTFont(OUTPUT) as result:
        cmap = result.getBestCmap()
        assert widths.keys() <= cmap.keys()  # The subsetter also includes mirrored glyphs.
        assert all(result["hmtx"][cmap[cp]] == width for cp, width in widths.items())
    print(f"{len(widths)} code points, {SOURCE.stat().st_size} -> {OUTPUT.stat().st_size} bytes")


if __name__ == "__main__":
    build()
