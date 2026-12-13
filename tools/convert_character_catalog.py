# -*- coding: utf-8 -*-
# tools/convert_character_catalog.py
# CC 批：Unity Assets/Resources/World/CharacterCatalog.asset（240 entries，
# walking/fieldWalking/portrait = GUID+fileID 引用）→ Godot
# assets/resources/World/CharacterCatalog.json 的资源转换。
#
# 口径（stubs_SDB.md R3 / character_catalog.gd 决策 2 销账）：
# - 全 Assets 下 .meta 建 GUID→路径索引；只展开被 entries 实际引用的资产
#   （prefab 变体 / 头像 png），不做全库展开。
# - walking/fieldWalking 引用 = Assets/World/Characters/Appearances外观/*.prefab
#   （CharacterBase人物基础.prefab 的 PrefabInstance 变体）：
#   frames.Array.data[N] 覆盖 → 六帧 Sprite 引用；sideFramesFaceLeft 覆盖缺省
#   取基件 MonoBehaviour 默认（1）。
# - Sprite 引用 fileID = png .meta spriteSheet.sprites[].internalID（Multiple 图集
#   region）；fileID 21300000 且 meta 未列该 internalID → Single 主精灵 = 全幅。
# - Unity rect 为底向上（纹理 (0,0)=左下）；UnitySprite.rect 现网约定顶向上
#   （native_battle_sprite_view.gd L225 先例）→ y_gd = pngH - (y + h)。
#   pngH 读 PNG IHDR，不吃导入缓存（禁 --import 纪律）。
# - 纹理路径映射：Assets/Resources/<rel> → res://assets/resources/<rel>。
#   目标已在 GD 工程内的不复制；缺的复制到
#   assets/resources/World/CharacterCatalog/（保持文件名）。
# - name 的 \uXXXX 转义还原为真实字符（json.loads 语义）。
#
# 运行（无第三方依赖）：
#   python tools/convert_character_catalog.py
# 参数（默认即现网双工程根）：
#   --unity <Unity 工程根> --godot <Godot 工程根>
import argparse
import json
import os
import re
import shutil
import struct
import sys

GUID_RE = re.compile(r"^guid: ([0-9a-f]{32})\s*$", re.M)
REF_RE = re.compile(r"\{fileID: (-?\d+)(?:, guid: ([0-9a-f]{32}))?(?:, type: \d+)?\}")
ENTRY_ID_RE = re.compile(r"^  - id: (\d+)\s*$")
FIELD_REF_RE = re.compile(r"^    (walking|fieldWalking|portrait): (\{.*\})\s*$")
NAME_RE = re.compile(r"^    name: ?(.*)$")
PROP_PATH_FRAMES_RE = re.compile(r"^      propertyPath: '?frames\.Array\.data\[(\d+)\]'?\s*$")
PROP_PATH_FACE_LEFT_RE = re.compile(r"^      propertyPath: '?sideFramesFaceLeft'?\s*$")
VALUE_RE = re.compile(r"^      value: ?(.*)$")
OBJ_REF_RE = re.compile(r"^      objectReference: (\{.*\})\s*$")
SOURCE_PREFAB_RE = re.compile(r"^  m_SourcePrefab: (\{.*\})\s*$")
SPRITE_ITEM_RE = re.compile(r"^    - serializedVersion: \d+\s*$")


def read_text(path):
    with open(path, "r", encoding="utf-8-sig") as f:
        return f.read()


def read_lines(path):
    with open(path, "r", encoding="utf-8-sig", newline="") as f:
        return f.read().replace("\r\n", "\n").replace("\r", "\n").split("\n")


def png_size(path):
    """PNG IHDR 宽高（不依赖导入缓存）。"""
    with open(path, "rb") as f:
        head = f.read(24)
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        raise ValueError("not a PNG: " + path)
    w, h = struct.unpack(">II", head[16:24])
    return int(w), int(h)


def build_guid_index(unity_root):
    assets = os.path.join(unity_root, "Assets")
    idx = {}
    for dirpath, _dirs, files in os.walk(assets):
        for fn in files:
            if not fn.endswith(".meta"):
                continue
            meta = os.path.join(dirpath, fn)
            m = GUID_RE.search(read_text(meta))
            if not m:
                continue
            rel = os.path.relpath(meta[: -len(".meta")], assets).replace("\\", "/")
            idx[m.group(1)] = rel
    return idx


def parse_ref(s):
    m = REF_RE.search(s)
    if not m:
        return None
    fid = int(m.group(1))
    guid = m.group(2)
    return None if fid == 0 or not guid else (fid, guid)


def decode_name(raw):
    raw = raw.strip()
    if not raw:
        return ""
    if raw.startswith('"'):
        return json.loads(raw)  # \uXXXX 转义还原
    if raw in ("~", "null"):
        return ""
    return raw.strip('"')


def parse_catalog(path):
    entries = []
    cur = None
    for line in read_lines(path):
        m = ENTRY_ID_RE.match(line)
        if m:
            if cur is not None:
                entries.append(cur)
            cur = {"id": int(m.group(1)), "name": "", "walking": None,
                   "fieldWalking": None, "portrait": None}
            continue
        if cur is None:
            continue
        m = NAME_RE.match(line)
        if m:
            cur["name"] = decode_name(m.group(1))
            continue
        m = FIELD_REF_RE.match(line)
        if m:
            cur[m.group(1)] = parse_ref(m.group(2))
    if cur is not None:
        entries.append(cur)
    return entries


def parse_appearance_prefab(path):
    """变体 prefab：frames.Array.data[N]/sideFramesFaceLeft 覆盖 + 基件默认。

    返回 (frames6, sideFramesFaceLeft)，frames6 元素 = None 或 (fileID, guid)。
    """
    lines = read_lines(path)
    frames = [None] * 6
    face_left = None
    base_guid = None
    pending = None  # ("frame", N) | ("faceLeft",)
    for line in lines:
        m = PROP_PATH_FRAMES_RE.match(line)
        if m:
            pending = ("frame", int(m.group(1)))
            continue
        if PROP_PATH_FACE_LEFT_RE.match(line):
            pending = ("faceLeft",)
            continue
        m = SOURCE_PREFAB_RE.match(line)
        if m:
            ref = parse_ref(m.group(1))
            base_guid = ref[1] if ref else None
            continue
        if pending is not None:
            m = OBJ_REF_RE.match(line)
            if m:
                if pending[0] == "frame" and 0 <= pending[1] < 6:
                    frames[pending[1]] = parse_ref(m.group(1))
                pending = None
                continue
            m = VALUE_RE.match(line)
            if m and pending[0] == "faceLeft" and m.group(1).strip() != "":
                face_left = m.group(1).strip() == "1"
                pending = None
                continue
    # 基件默认（CharacterAppearance MonoBehaviour）由调用方合并（需 GUID→路径解析）。
    return frames, face_left, base_guid


def parse_appearance_plain(path):
    """普通 prefab 内 CharacterAppearance MonoBehaviour：frames: + sideFramesFaceLeft。"""
    lines = read_lines(path)
    frames = [None] * 6
    face_left = True
    in_comp = False
    in_frames = False
    frame_i = 0
    for line in lines:
        if "m_EditorClassIdentifier: Assembly-CSharp::TunShiTianDi.CharacterAppearance" in line:
            in_comp = True
            continue
        if not in_comp:
            continue
        if line == "  frames:":
            in_frames = True
            continue
        if in_frames:
            m = re.match(r"^  - (\{.*\})\s*$", line)
            if m and frame_i < 6:
                frames[frame_i] = parse_ref(m.group(1))
                frame_i += 1
                continue
            in_frames = False
        m = re.match(r"^  sideFramesFaceLeft: (\d+)\s*$", line)
        if m:
            face_left = m.group(1) == "1"
            break
    return frames, face_left


META_INT_RE = re.compile(r"^  (spriteMode|spritePixelsToUnits): (\d+)\s*$")


def parse_png_meta(path):
    """TextureImporter .meta → {mode, ppu, sprites:[{internalID,rect,pivot,border}]}。"""
    lines = read_lines(path)
    meta = {"mode": 0, "ppu": 100.0, "sprites": []}
    i = 0
    n = len(lines)
    while i < n:
        line = lines[i]
        m = META_INT_RE.match(line)
        if m:
            if m.group(1) == "spriteMode":
                meta["mode"] = int(m.group(2))
            else:
                meta["ppu"] = float(m.group(2))
        elif line == "    sprites:":
            i += 1
            while i < n:
                if not SPRITE_ITEM_RE.match(lines[i]):
                    break
                item = {"rect": None, "pivot": (0.5, 0.5), "border": (0, 0, 0, 0),
                        "internalID": None}
                i += 1
                rect = {}
                while i < n:
                    l2 = lines[i]
                    if SPRITE_ITEM_RE.match(l2) or l2.startswith("    vertices:") or \
                            (l2.startswith("  ") and not l2.startswith("      ")):
                        break
                    m2 = re.match(r"^      (\w+): ?(.*)$", l2)
                    if m2:
                        key, val = m2.group(1), m2.group(2).strip()
                        if key == "rect":
                            i += 1
                            continue  # rect.* 子键
                        if key == "pivot":
                            mm = re.match(r"\{x: ([-\d.eE]+), y: ([-\d.eE]+)\}", val)
                            if mm:
                                item["pivot"] = (float(mm.group(1)), float(mm.group(2)))
                        elif key == "border":
                            mm = re.match(r"\{x: ([-\d.eE]+), y: ([-\d.eE]+), z: ([-\d.eE]+), w: ([-\d.eE]+)\}", val)
                            if mm:
                                item["border"] = tuple(float(mm.group(k)) for k in range(1, 5))
                        elif key == "internalID":
                            item["internalID"] = int(val)
                    else:
                        m3 = re.match(r"^        (x|y|width|height): (-?\d+)\s*$", l2)
                        if m3:
                            rect[m3.group(1)] = int(m3.group(2))
                    i += 1
                if rect:
                    item["rect"] = (rect.get("x", 0), rect.get("y", 0),
                                    rect.get("width", 0), rect.get("height", 0))
                meta["sprites"].append(item)
            continue
        i += 1
    return meta


def main():
    ap = argparse.ArgumentParser()
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--unity", default=os.path.normpath(os.path.join(here, "..", "..", "TunShiTianDi.Unity")))
    ap.add_argument("--godot", default=os.path.normpath(os.path.join(here, "..")))
    args = ap.parse_args()
    unity_root, godot_root = args.unity, args.godot

    print("[cc] unity  =", unity_root)
    print("[cc] godot  =", godot_root)

    guid_idx = build_guid_index(unity_root)
    print("[cc] GUID 索引: %d 条 .meta" % len(guid_idx))

    asset = os.path.join(unity_root, "Assets", "Resources", "World", "CharacterCatalog.asset")
    entries = parse_catalog(asset)
    print("[cc] catalog entries: %d" % len(entries))
    assert len(entries) == 240, "expect 240 entries, got %d" % len(entries)

    meta_cache = {}      # png rel -> parsed meta
    size_cache = {}      # png rel -> (w,h)
    appear_cache = {}    # appearance guid -> (frames6, faceLeft)
    sprite_cache = {}    # (guid, fid) -> sprite dict | None
    unresolved = []
    copied = []

    def png_meta(rel):
        if rel not in meta_cache:
            meta_cache[rel] = parse_png_meta(os.path.join(unity_root, "Assets", rel) + ".meta")
        return meta_cache[rel]

    def png_size_cached(rel):
        if rel not in size_cache:
            size_cache[rel] = png_size(os.path.join(unity_root, "Assets", rel))
        return size_cache[rel]

    def gd_texture_path(rel):
        """Unity Assets 相对路径 → GD res:// 路径；现网缺失 → 复制并返回 World 子目录路径。"""
        if rel.startswith("Resources/"):
            target = os.path.join(godot_root, "assets", "resources", *rel[len("Resources/"):].split("/"))
            if os.path.isfile(target):
                return "res://assets/resources/" + rel[len("Resources/"):].replace("\\", "/"), False
        # 不在现网（或 Resources 外）：复制到 World/CharacterCatalog 子目录，保持文件名
        dst_dir = os.path.join(godot_root, "assets", "resources", "World", "CharacterCatalog")
        os.makedirs(dst_dir, exist_ok=True)
        dst = os.path.join(dst_dir, os.path.basename(rel))
        if not os.path.isfile(dst):
            shutil.copy2(os.path.join(unity_root, "Assets", rel), dst)
            copied.append(rel)
        return "res://assets/resources/World/CharacterCatalog/" + os.path.basename(rel), True

    def resolve_sprite(ref):
        if ref is None:
            return None
        key = ref
        if key in sprite_cache:
            return sprite_cache[key]
        fid, guid = ref
        rel = guid_idx.get(guid)
        out = None
        if rel is None or not rel.lower().endswith(".png"):
            unresolved.append(("sprite", guid, fid, rel))
        else:
            meta = png_meta(rel)
            w, h = png_size_cached(rel)
            sp = next((s for s in meta["sprites"] if s["internalID"] == fid), None)
            if sp is None:
                if fid == 21300000:  # Single 主精灵 = 全幅
                    sp = {"rect": (0, 0, w, h), "pivot": (0.5, 0.5), "border": (0.0, 0.0, 0.0, 0.0)}
                else:
                    unresolved.append(("spriteId", guid, fid, rel))
            if sp is not None and sp["rect"] is not None:
                x, y, rw, rh = sp["rect"]
                texture, was_copied = gd_texture_path(rel)
                px, py = sp["pivot"]
                out = {
                    "texture": texture,
                    # Unity 底向上 → UnitySprite.rect 顶向上（native_battle_sprite_view L225 先例）
                    "rect": [x, h - (y + rh), rw, rh],
                    "pivot": [round(px * rw, 4), round(py * rh, 4)],
                    "pixelsPerUnit": meta["ppu"],
                    "border": [sp["border"][0], sp["border"][1], sp["border"][2], sp["border"][3]],
                }
                if was_copied:
                    pass  # copied 列表已在 gd_texture_path 登记
        sprite_cache[key] = out
        return out

    def resolve_appearance(ref):
        if ref is None:
            return None
        guid = ref[1]
        if guid in appear_cache:
            frames, face_left = appear_cache[guid]
        else:
            rel = guid_idx.get(guid)
            if rel is None:
                unresolved.append(("appearance", guid, ref[0], None))
                appear_cache[guid] = ([None] * 6, True)
                return None
            full = os.path.join(unity_root, "Assets", rel)
            head = read_text(full)[:4000]
            if "PrefabInstance:" in head:
                frames, face_left, base_guid = parse_appearance_prefab(full)
                base_frames, base_face_left = [None] * 6, True
                if base_guid is not None:
                    bref = guid_idx.get(base_guid)
                    if bref is None:
                        unresolved.append(("basePrefab", base_guid, 0, None))
                    else:
                        base_frames, base_face_left = parse_appearance_plain(
                            os.path.join(unity_root, "Assets", bref))
                for i in range(6):
                    if frames[i] is None:
                        frames[i] = base_frames[i]
                if face_left is None:
                    face_left = base_face_left
            else:
                frames, face_left = parse_appearance_plain(full)
            appear_cache[guid] = (frames, face_left)
        out = {"sideFramesFaceLeft": bool(face_left),
               "frames": [resolve_sprite(f) for f in frames]}
        return out

    out_entries = []
    n_walk = n_field = n_portrait = 0
    for e in entries:
        walking = resolve_appearance(e["walking"])
        field = resolve_appearance(e["fieldWalking"])
        portrait = resolve_sprite(e["portrait"])
        if walking is not None:
            n_walk += 1
        if field is not None:
            n_field += 1
        if portrait is not None:
            n_portrait += 1
        out_entries.append({"id": e["id"], "name": e["name"], "walking": walking,
                            "fieldWalking": field, "portrait": portrait})

    # Unity 的 3A 和 3B 共用陈登，Godot 中 3A 对应水镜先生的两次出场。
    sage = out_entries[0x3A]
    sage["name"] = "水镜先生"
    # EC 是武陵和长沙的老虎「汪汪」。替换时复制引用，避免改到共享该精灵的其他人。
    for npc in (sage, out_entries[0xEC]):
        sheet = "res://assets/resources/SanguowaiArt/walk_n%02x.png" % npc["id"]
        npc["walking"]["frames"] = [dict(frame, texture=sheet) for frame in npc["walking"]["frames"]]
        npc["fieldWalking"] = None
    sage["portrait"] = dict(sage["portrait"],
                            texture="res://assets/resources/SanguowaiArt/Portraits/portrait_sima_hui.png")
    out_entries[0xB3].update(name="零陵路人", portrait=None)

    distinct_textures = sorted({s["texture"] for s in sprite_cache.values() if s})
    print("[cc] 引用资产: 外观 prefab=%d, 精灵 png=%d（其中复制进 GD: %d）"
          % (len(appear_cache), len(distinct_textures), len(copied)))
    print("[cc] 解析计数: walking=%d/240 fieldWalking=%d portrait=%d"
          % (n_walk, n_field, n_portrait))
    if copied:
        print("[cc] 复制 PNG 清单:")
        for c in copied:
            print("     - " + c)
    if unresolved:
        print("[cc] 未解析引用 %d:" % len(unresolved))
        for u in unresolved[:20]:
            print("     ! " + repr(u))
        sys.exit(2)

    dst_json = os.path.join(godot_root, "assets", "resources", "World", "CharacterCatalog.json")
    os.makedirs(os.path.dirname(dst_json), exist_ok=True)
    payload = {"schemaVersion": 1,
               "source": "Assets/Resources/World/CharacterCatalog.asset",
               "convertedBy": "tools/convert_character_catalog.py",
               "entries": out_entries}
    with open(dst_json, "w", encoding="utf-8", newline="\n") as f:
        json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))
    print("[cc] 写出 %s (%.1f KB)" % (dst_json, os.path.getsize(dst_json) / 1024.0))


if __name__ == "__main__":
    main()
