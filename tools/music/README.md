# FC 原声与增强配乐

行军菜单的「设置 → 常用设置 → 背景音乐」可以切换「FC版」和「增强版」。默认播放原声，旧设置中的「新版」对应增强版。两版沿用同一组曲号和播放时间。所有伴奏都在制作时混入双声道 Ogg，游戏运行时每首歌只播放一个版本。

## 音频文件

游戏音频位于 `assets/resources/Rom/Audio`，采样率为 48 kHz。下表曲号均为十六进制。

| 场景 | 曲号 | 原声 | 增强版 | 循环 |
| --- | --- | --- | --- | --- |
| 一代地图、剧情与战斗 | 20–2e | FC/ | 音频根目录 | 首遍与循环分开，共 30 段 |
| 胜利、败北、宿屋与升级 | 2f–32 | FC/ | 音频根目录 | 4 首，各播放一次 |
| 时空错乱的野战、剧情战与决战 | 03、05、06 | FC2/ | Rift/ | 各用一个文件，保留前奏和原始循环点 |

## 配器和时序

- 原声放在中央。小提琴、大提琴、笛箫、二胡及弹拨乐分布在两侧。城镇和房间的鼓声较轻，宿屋短曲不额外加鼓。行军配低音，战斗和标题加堂鼓、军鼓和铜管。结局用弦乐和拨弦应答原曲。
- `score.json` 保存一代旋律、伴奏、低音及打击乐的采样位置。`charts.py` 指定每首歌的拍长、引子、和声和力度。二代三首曲子按原始录音的鼓点和低音配置伴奏，保留原有旋律。
- `arrangement.py` 按乐句分配声部。`enhancement.py` 控制原声和乐队比例，并按和弦变化补低音与鼓点。`render.py` 混合室内反射和尾音，使循环的接缝平滑。
- `instruments.py` 合成民乐。`sample_bank.py` 使用 [Versilian Studios Chamber Orchestra 2 Community Edition](https://versilian-studios.com/vsco-community/) 的 CC0 采样。感谢 Versilian Studios、Sam Gossner 和 Simon Dalzell。原始录音来自 [VSCO-2-CE 固定版本](https://github.com/sgossner/VSCO-2-CE/tree/440300901dfe9275fd84e0b7763af1f8443ae62e)。

## 本地生成与检查

在工程根目录运行以下 PowerShell 命令。首次运行 `fetch_samples.py` 会取回约 277 MB 乐器采样，逐个核对大小与 Git 对象哈希，已缓存的文件可离线复用。

```powershell
py -3.12 -m venv build/music-env
build/music-env/Scripts/python.exe -m pip install numpy==2.5.5 scipy==1.18.1 pyloudnorm==0.2.0 imageio-ffmpeg==0.8.2 soundfile==0.14.0 soxr==1.2.0
build/music-env/Scripts/python.exe tools/music/fetch_samples.py
build/music-env/Scripts/python.exe tools/music/render.py --out build/music-preview
build/music-env/Scripts/python.exe tools/music/check_mix.py build/music-preview --report build/music-preview/checks.json
```

默认直接读取工程内的原声 Ogg。制作本版时额外传入 `--fc-wav "../TunShiTianDi.Unity/Assets/Resources/Rom/Audio"` 读取一代的无损录音，逐个核对 `audio_catalog.json` 里的 SHA-256。二代仍读取 `FC2/` 下的原声。

可用 `render.py 22 26 06` 指定曲目，加 `--stems` 导出民乐、弦乐、管乐和打击乐的干声。全量检查需要 37 个文件，检查时长、声道、原声同步、响度、真峰值和循环接缝。

试听后，将音频根目录和 `Rift/` 下同名 Ogg 更新到工程，保留现有的 `.ogg.import`，尤其是二代曲目的循环偏移。重新导入 Godot，运行 `tests/unit/audio/audio_selfcheck.gd`。
