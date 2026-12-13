# 古风立体声配乐

游戏直接播放 `assets/resources/Rom/Audio/music_*.ogg`。运行游戏、编辑场景或导出时无需安装音乐工具。

音乐编号沿用十六进制。20 至 2e 各有首遍和循环段，2f 至 32 是胜利、败北、宿屋与升级短曲。共 19 首、34 个 48 kHz 双声道 Ogg 文件。音效和计策声音走独立的 SFX 总线。

## 调整配器

`render.py` 的 `PARTS` 按曲目设置音区、各声部增益、混响和亮度。笛箫、弓弦、琵琶、筝和鼓锣音色由程序合成，未使用外部采样包。主旋律靠近中央，筝与琵琶分居左右，低音和大鼓居中。长音跨循环点时保留延音，混响尾音回叠到循环开头。

`score.json` 保存从原曲音符记录整理出的四个声部。前两轨为旋律与伴奏，第三轨为低音，每个音符依次记录起始采样、结束采样、MIDI 音高和力度。第四轨为打击乐，记录起始采样、鼓点类型和力度。时间从首遍开始计算。

`audio_catalog.json` 保留原始录音的单声道信息、校验值与时序。渲染器按其中的 `loopStartSamples`、`loopEndSamples` 和 `recordedSamples` 确定各段长度。当前配乐文件的声道和格式以 Ogg 文件为准。

## 重新渲染

在工程根目录用 PowerShell 执行。示例只输出楼桑村和守关战，移除 `20 26` 可以渲染全部曲目。

```powershell
py -3.12 -m venv build/music-env
build/music-env/Scripts/python.exe -m pip install numpy==2.5.3 scipy==1.18.1 pyloudnorm==0.2.0 imageio-ffmpeg==0.8.2
build/music-env/Scripts/python.exe tools/music/render.py 20 26 --out build/music-preview
```

试听后将选定曲目的首遍与循环段一起替换到 `assets/resources/Rom/Audio`，保留同名的 `.ogg.import` 文件。重新导入 Godot 后即可播放。
