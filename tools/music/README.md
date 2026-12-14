# 中式交响乐版配乐

在行军菜单的「设置 → 背景音乐」中选「新版」即可听到中式交响编曲。游戏仍默认使用 FC 版。切换时沿用当前曲号和播放位置，音效与计策声音独立播放。

## 曲目与配器

两版各 19 首。曲号用十六进制表示，20 至 2e 分首遍和循环段，2f 至 32 是胜利、败北、宿屋和升级短曲，共 34 个文件。新版位于 `assets/resources/Rom/Audio/music_*.ogg`，采用 48 kHz 双声道。FC 版单声道文件存放在同目录下的 `FC/`。

| 场景 | 编配 |
| --- | --- |
| 标题、序章、守关战 | 唢呐与铜管进入，弦乐和堂鼓交错推进，锣钹在乐句转折处落点 |
| 大地图、结局 | 大提琴与小提琴交替领奏，二胡、笛箫和笙穿插应答 |
| 城镇、民宅、宿屋 | 古筝和琵琶伴奏，笛箫与弦乐保持轻声 |
| 宫殿、洞窟 | 宫殿用编钟与琵琶轮指开场，洞窟由大提琴和中阮在低音区起句 |

每段都有小提琴与大提琴声部。民乐由 `instruments.py` 合成，管弦与部分打击乐使用 [Versilian Studios Chamber Orchestra 2 Community Edition](https://versilian-studios.com/vsco-community/) 的 CC0 采样，感谢 Versilian Studios、Sam Gossner 和 Simon Dalzell。原始录音取自 [VSCO-2-CE 固定版本](https://github.com/sgossner/VSCO-2-CE/tree/440300901dfe9275fd84e0b7763af1f8443ae62e)。运行游戏和导出项目都只需成品音频。

## 调整乐谱

- `score.json` 保存原谱的旋律、伴奏、低音及打击乐。前三轨记录起止采样、MIDI 音高和力度，打击乐轨记录起始采样、鼓点类型及力度。
- `charts.py` 为每首曲子指定拍长、引子、五声音阶、和声、领奏和力度。和弦每两拍一格，领奏每八拍一格。D 是笛子，X 是箫，P 是琵琶，S 是唢呐，E 是二胡，V 是小提琴，C 是大提琴。
- `arrangement.py` 按乐句选择音区，分配独奏、弦乐长弓与跳弓、琵琶轮指、古筝刮奏和鼓点。`sample_bank.py` 读取采样、校正音高并处理起音。
- `render.py` 将民乐、弦乐、管乐和打击乐分组混音。循环末尾的余音回叠至起点，首遍尾部也过渡到相同的衰减段。
- FC 原声由 WAV 录音转码。原始文件校验值和采样数见 `audio_catalog.json`。FC 文件按 48 kHz 单声道以 FFmpeg 的 `-c:a libvorbis -q:a 6` 编码。新版沿用目录中的 `loopStartSamples`、`loopEndSamples` 和 `recordedSamples`。

## 重新渲染

从工程根目录运行以下 PowerShell 命令。首次运行 `fetch_samples.py` 会按 `orchestra.json` 取回约 277 MB 采样，逐个核对文件大小与 Git 对象哈希，存入 `build/music-samples`。已有缓存可离线复用。

```powershell
py -3.12 -m venv build/music-env
build/music-env/Scripts/python.exe -m pip install numpy==2.5.5 scipy==1.18.1 pyloudnorm==0.2.0 imageio-ffmpeg==0.8.2 soundfile==0.14.0 soxr==1.2.0
build/music-env/Scripts/python.exe tools/music/fetch_samples.py
build/music-env/Scripts/python.exe tools/music/render.py --out build/music-preview
build/music-env/Scripts/python.exe tools/music/check_mix.py build/music-preview --report build/music-preview/checks.json
```

单独试听可在 `render.py` 后面加曲号，例如 `22 26`，加 `--stems` 可另存四组干声。全套检查会比对每个文件的采样数、声道、响度、峰值以及首遍接循环和循环自接的边界。

确认试听结果后，只替换音频目录顶层的同名 Ogg，保留 `.ogg.import` 和 `FC/` 目录，再重新导入 Godot。音频自检位于 `tests/unit/audio/audio_selfcheck.gd`。
