# Android 触屏版

启动游戏直接进入新游戏和存档菜单。横屏左侧用方向盘走路、转向和选择菜单项。手指按住后可以直接滑向另一个方向，移到圆心或抬手即停止。A 键用于确认、对话和调查，B 键用于打开野外菜单和返回。虚拟按键开启时，系统返回键也映射为 B。

`game/ui/touch_controls.tscn` 独立于地图、对话、战斗和转场。按键图案在 `assets/ui/touch/`，使用半透明墨色底和细金边，按下时亮起。方向键和 A、B 键从系统安全区向内留出手指边距，A 在右上，B 在左下。行军菜单中 B 键淡化，便于阅读资源数值。菜单和对白只避让系统安全区。桌面默认隐藏触控层。

安卓和 Windows 均可在「设置 → 按键映射」自定义键盘、手柄按键和摇杆方向。默认十字键或左摇杆移动，A 确认，B 打开菜单或返回。触屏版还可以在此交换虚拟 A、B 的位置。

安卓和桌面触控预览默认显示虚拟按键。游戏不检查手柄连接状态，手柄和触屏可以同时使用。需要隐藏时，进入「设置 → 虚拟按键」关闭。该设置在重启后保留，双指同时轻点屏幕即可重新开启。

## 纯 2D 渲染

Windows 和 Android 都使用 `canvas_field.tscn` 和 `canvas_battlefield.tscn`，项目默认采用 `gl_compatibility`。主窗口、动态地图、战场和转场快照都关闭 3D。桌面只需要传入 `-- --touch-controls` 就可以预览触控布局。

两个版本共用水格标记、岸线、波光、动态云影和天气计算。在线性空间计算水色和光照，用物件轮廓生成高度图和投影，最后按物件高度和地平线位置计算景深。角色菜单、对白和触摸键不参与虚焦。调整露天场景的云量时，同时检查大地图、楼桑村、城镇和雪地。室内和洞窟没有云影。

地面光照按原画每个像素计算一次，精灵、粒子、脚底阴影和景深保留四倍画布。移动镜头多采样一行一列，按四分之一像素定位。底图视口嵌在光照视口内，让同一帧的水纹和地形先于光照绘制。河流八帧共用同一份水格，材质只切换图集列。地图修改、剧情切换和开箱时会使相关缓存失效。

## 导出与签名

安卓包仅支持 64 位 ARM 系统（`arm64-v8a`）。仅支持 32 位应用的设备无法安装此版本。导出预设只启用 ARM64，签名后脚本会用 `aapt` 核对 APK 中的实际架构。

使用 Godot 4.8 标准 Android 导出模板、JDK 17、Android SDK Platform 36、Build Tools 36.1.0 和 Command-line Tools (latest)。编辑器的 Android 导出设置需要指向已安装的 JDK 与 SDK。项目内的 Android 预设输出未签名的中间包，发布用脚本在导出后签名并检查签名、对齐、架构、包名和版本。不要把未签名的中间包发给玩家。

在工程根目录的 Windows PowerShell 里运行以下命令。本机已创建签名，后续版本沿用同一把密钥。

```powershell
.\tools\build_android.ps1
```

- 脚本支持 `-Godot`、`-Sdk`、`-Jdk`，也读取 `GODOT`、`ANDROID_HOME` 和 `JAVA_HOME`。测试和双端打包共用同一个 Godot 4.8 编辑器。请在首次导出前确认 4.8 编辑器的 Android SDK、JDK 和调试密钥库路径。
- 安装包及 SHA-256 文件在 `build/android/`。包名为 `com.quantumlinks.tunshitiandi`。覆盖更新前提高 `export_presets.cfg` 中 Android 的 `version/code`，同步 `version/name`。
- 仅在首次为全新应用生成密钥时使用 `-CreateSigningKey`。签名文件在 `%USERPROFILE%\.android\TunShiTianDi\`，包括 `release.p12` 和当前 Windows 用户加密保存口令的 `release.dpapi`。不要提交或分发这两个文件。迁移电脑或重装前，需要在原 Windows 账户下将密钥和可恢复的口令安全离线备份。单独复制 DPAPI 文件无法保证换机后可解密。
- 存档放在应用专属的 `user://Records`，卸载或清除应用数据前请注意存档。桌面版的存档不会自动同步到手机。

## 窗口测试

以下命令分别启动鼠标预览、触控事件测试和纯 2D 画面测试。测试使用独立存档，触控截图在 `build/android/preview/`，画面测试截图默认在 `user://hd2d_check/`。画面测试分开验证波光和云影的运动，并检查是否意外创建了三维节点。

```powershell
godot --path . --windowed --resolution 1440x648 --rendering-method gl_compatibility -- --touch-controls --hd2d-tour
godot --path . --windowed --resolution 1440x648 --rendering-method gl_compatibility -s res://tests/smoke/android_touch_smoke.gd -- --touch-controls
godot --path . --windowed -s res://tests/smoke/gamepad_smoke.gd
godot --path . --windowed -s res://tests/smoke/gamepad_smoke.gd -- --touch-controls
godot --path . --windowed -s res://tests/smoke/input_mapping_smoke.gd
godot --path . --windowed -s res://tests/smoke/input_mapping_smoke.gd -- --touch-controls
godot --path . --windowed --resolution 1440x648 --rendering-method gl_compatibility -s res://tests/smoke/hd2d_smoke.gd -- --touch-controls
godot --path . --windowed --resolution 2340x1080 --rendering-method gl_compatibility -s res://tests/smoke/hd2d_scroll_smoke.gd -- --touch-controls
```

滚动测试在八个地点比较实时移动首帧、静止帧和按原始水格重新绘制的快照，覆盖水面八帧、跨格与折返。实机验收时检查横屏翻转后的刘海和手势区、双指同时按键、锁屏恢复、过门转场、战斗界面、保存并重新启动读档。测试 60 帧时在设备上持续跑图和战斗，观察发热后的帧间隔和掉帧情况。桌面触控窗口只能验证画面、交互和桌面性能。
