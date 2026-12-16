# 美术资源工具

下面的命令从项目根目录运行。日常打开工程、测试和导出游戏都不需要重新生成这些资源。

| 工具 | 输入与用途 | 写入位置 |
| --- | --- | --- |
| [像素字体](build_pixel_font.py) | Python 3 和 fontTools，使用本地的三个字体包。[来源与校验步骤](../../docs/像素字体.md) | `assets/ui/pixel/` |
| [角色目录](convert_character_catalog.py) | Python 3，默认读取同级的 `TunShiTianDi.Unity` 工程。用 `--unity` 和 `--godot` 指定源和目标 | `assets/resources/World/CharacterCatalog.json` 和缺少的角色贴图 |
| [战斗背景](bake_fc2_battle.cjs) | Node.js，使用本地提供的原始文件。默认只生成预览，传入 `--install` 才安装图集 | 预览在 `build/fc2-battle/`，游戏资源在 `assets/resources/Rom/Battle/Panoramas/` |

地图和图块的烘焙脚本需要 Godot，保留在上一级目录。运行时不读取这个目录。
