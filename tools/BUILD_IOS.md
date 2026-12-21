# iOS 构建与 IPA 打包

iOS 版与安卓版共用 `gl_compatibility` 渲染器、触控方向盘和 A、B 键。项目默认横屏，使用屏幕安全区避让刘海和手势条；接入手柄后自动隐藏虚拟按键，断开最后一只手柄后恢复。运行时代码用 `OS.has_feature("mobile")` 判断手机平台，因此 iOS 与安卓走同一套触控和布局逻辑。

iOS 的 IPA 只能在安装完整 Xcode 的 macOS 上编译。Windows 和 Linux 可以继续导出 Windows、安卓版本；需要 IPA 时，把改动推到 GitHub，用仓库里的 Actions 工作流在 macOS 运行器上打包。

## 预设与产物

`export_presets.cfg` 中的 `iOS` 预设：

| 项目 | 值 |
| --- | --- |
| 包名 | `com.quantumlinks.tunshitiandi`，与安卓相同 |
| 版本 | `application/short_version="1.0.0"`，`application/version="1000"` |
| 设备 | iPhone 和 iPad，仅 arm64，最低 iOS 15.0 |
| 图标 | 沿用 `res://icon.png`，导出时自动生成各尺寸并补齐不透明底 |
| 方向 | `project.godot` 的 `display/window/handheld/orientation=4`，支持左右横屏 |
| 导出内容 | 仅生成 Xcode 工程（`application/export_project_only=true`） |

预设中的 `application/app_store_team_id="XXXXXXXXXX"` 是占位值。Godot 导出 iOS 工程时要求 Team ID 非空，签名用的真实 Team ID 由打包脚本在 `xcodebuild` 阶段传入，因此不必把个人或团队的 Team ID 写进仓库。预设只导出 Xcode 工程，这样在未登录 Apple 账号的机器和 CI 上也能先生成工程，再由脚本决定未签名还是签名打包。

## 本机 macOS 打包

前置条件：

- macOS 和完整 Xcode（不是只有 Command Line Tools）。首次使用先执行 `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`，并在 Xcode 的 Settings → Components 中装好 iOS 平台。
- Godot 4.7.2 标准版，以及同版本的导出模板。可在编辑器「管理导出模板」里安装，也可以把官方 `Godot_v4.7.2-stable_export_templates.tpz` 中的 `templates/ios.zip` 和 `templates/version.txt` 放到 `~/Library/Application Support/Godot/export_templates/4.7.2.stable/`。

### 未签名 IPA

不需要 Apple 开发者账号。脚本先用 Godot 导入资源并导出 Xcode 工程，再以 `CODE_SIGNING_ALLOWED=NO` 编译归档，最后把 `.app` 装进 `Payload/` 压成 IPA。

```bash
bash tools/build_ios.sh --godot /Applications/Godot.app
```

未签名 IPA 不能直接安装到 iPhone 或 iPad，需要用 Sideloadly、AltStore 等工具以你自己的证书重签后安装；也可以直接使用下面的签名打包。

### 签名 IPA

本机 Xcode 已登录开发者账号时，默认使用自动签名，由 Xcode 按 Team ID 创建或下载描述文件：

```bash
IOS_TEAM_ID=ABCDE12XYZ bash tools/build_ios.sh --signed --method development --godot /Applications/Godot.app
```

`--method` 可选值：

| 值 | 用途 |
| --- | --- |
| `development` | 真机调试，默认值。免费 Apple ID 的个人团队也可使用 |
| `ad-hoc` | 分发给描述文件中登记过 UDID 的设备 |
| `app-store` | 导出后上传 App Store Connect |
| `enterprise` | 企业内部分发，需要企业开发者账号 |

需要指定描述文件时使用手动签名。描述文件要先安装到本机（双击 `.mobileprovision` 即可）：

```bash
IOS_TEAM_ID=ABCDE12XYZ \
IOS_CODE_SIGN_IDENTITY="Apple Distribution" \
IOS_PROVISIONING_PROFILE_SPECIFIER="TunShiTianDi AdHoc" \
bash tools/build_ios.sh --signed --method ad-hoc --godot /Applications/Godot.app
```

也可以写成 `--team ABCDE12XYZ --identity "Apple Distribution" --profile "TunShiTianDi AdHoc"`，或把 `IOS_PROVISIONING_PROFILE_UUID` 设为描述文件的 UUID。`--profile` 或 `--identity` 会切换到手动签名。

脚本参数与环境变量：

| 参数 | 环境变量 | 说明 |
| --- | --- | --- |
| `--godot PATH` | `GODOT` | Godot 4.7.2 可执行文件或 `Godot.app` 路径 |
| `--signed` / `--unsigned` | | 签名打包或未签名打包，默认未签名 |
| `--debug` | | 使用 Debug 配置和 Godot 调试导出 |
| `--method NAME` | `IOS_EXPORT_METHOD` | 签名导出的分发方式 |
| `--team ID` | `IOS_TEAM_ID` | Apple Team ID，10 位字母数字 |
| `--profile NAME` | `IOS_PROVISIONING_PROFILE_SPECIFIER`、`IOS_PROVISIONING_PROFILE_UUID` | 手动签名的描述文件 |
| `--identity NAME` | `IOS_CODE_SIGN_IDENTITY` | 手动签名的证书名称，默认 `Apple Distribution` |
| | `IOS_SIGNING_STYLE` | `automatic` 或 `manual` |
| | `IOS_AUTH_KEY_PATH`、`IOS_AUTH_KEY_ID`、`IOS_AUTH_KEY_ISSUER_ID` | App Store Connect API 密钥，自动签名时供 `xcodebuild` 使用 |

### 输出位置

所有产物都在 `build/ios/`：

- `TunShiTianDi-HD2D-v1.0.0-iOS.ipa`：签名包；未签名包文件名带 `-iOS-unsigned`，调试包带 `-debug`。
- 同名的 `.ipa.sha256` 校验文件。
- `xcode/TunShiTianDi.xcodeproj`：Godot 导出的 Xcode 工程，可直接用 Xcode 打开继续调试或手动归档。
- `TunShiTianDi.xcarchive`：本次归档。
- `import.log`、`export.log`、`archive.log`、`export-ipa.log`：各阶段日志。

脚本会检查包名、版本号、构建号、arm64 架构、`.pck` 是否打进应用，以及 IPA 内的 `Payload/TunShiTianDi.app`。签名包还会检查签名并执行 `codesign --verify`。

## GitHub Actions 打包

`.github/workflows/build-ios.yml` 在 macOS 运行器上安装 Godot 4.7.2 和 iOS 导出模板并调用同一个脚本，缓存的 Godot 与模板在后续构建中直接复用。

- 在 Actions 页面选择 **Build iOS IPA** → **Run workflow**，保持 `signed` 关闭即可得到未签名 IPA。运行结束后在该次运行的 Artifacts 中下载 `TunShiTianDi-iOS-<运行编号>`，压缩包里包含 IPA 和 SHA-256 文件。
- `runner` 默认选 `macos-15-intel`（x64），产出的仍是 arm64 真机 IPA；GitHub 的 arm64 托管运行器排队紧张时可避开拥堵。需要原生 arm64 运行器时改为 `macos-15`。
- 推送 `v` 开头的标签（如 `v1.0`）会自动执行一次未签名构建，不会自动创建 Release。

### 在 Actions 中签名

在仓库 Settings → Secrets and variables → Actions 中添加以下 Secrets，然后运行工作流时勾选 `signed` 并选择 `export_method`：

| Secret | 说明 |
| --- | --- |
| `IOS_TEAM_ID` | Apple Team ID，10 位字母数字 |
| `IOS_SIGNING_CERT_P12_BASE64` | 含签名证书和私钥的 `.p12` 文件，Base64 编码 |
| `IOS_SIGNING_CERT_PASSWORD` | `.p12` 的密码 |
| `IOS_PROVISIONING_PROFILE_BASE64` | 对应包名的 `.mobileprovision` 文件，Base64 编码 |
| `IOS_PROVISIONING_PROFILE_SPECIFIER` | 可选，描述文件名称；留空时读取描述文件里的 `Name` |
| `IOS_CODE_SIGN_IDENTITY` | 可选，默认 `Apple Distribution` |

在 macOS 上生成 Base64 文本：

```bash
base64 -i certificate.p12 | pbcopy
base64 -i profile.mobileprovision | pbcopy
```

工作流会把证书导入临时钥匙串，把描述文件复制到 `~/Library/MobileDevice/Provisioning Profiles/`，构建结束后删除临时钥匙串。未配置这些 Secrets 时不要勾选 `signed`，未签名构建不需要任何密钥。

## 版本与发版注意

- 发版前同步提高 `export_presets.cfg` 中 iOS 的 `application/short_version` 与 `application/version`，并与安卓的 `version/name`、`version/code` 保持一致。`application/version` 是 iOS 的构建号，提交 App Store Connect 时每次上传都必须递增。
- 包名 `com.quantumlinks.tunshitiandi` 需在 Apple Developer 账号中注册为显式 App ID，签名用的描述文件必须与该包名匹配。
- 存档位于应用沙盒的 `user://Records`，与桌面版不互通；卸载或删除应用会清除存档。
- 最低系统为 iOS 15.0，只构建 arm64。模拟器运行仍受 Godot 兼容渲染器限制，实机验收请用真机签名包。
