<p align="center"><img src="docs/assets/app-icon.png" width="128" alt="HELLDIVERS 2 FX Launcher"></p>

<h1 align="center">HELLDIVERS 2 FX Launcher</h1>

<p align="center">Apple Silicon · macOS 14+ · arm64</p>

<p align="center"><a href="#简体中文">简体中文</a> | <a href="#english">English</a></p>

<!-- stable-version:start -->
<p align="center">Stable Release · v1.6.3</p>
<!-- stable-version:end -->

<!-- stable-download:start -->
<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.3/HELLDIVERS2-FX-Launcher-v1.6.3-arm64.dmg"><img src="docs/assets/download-dmg.png" width="192" alt="Download DMG"></a></p>
<!-- stable-download:end -->

<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases">Release history</a> | <a href="CHANGELOG.md">Changelog</a></p>

## English

An unofficial community launcher for HELLDIVERS 2 on Apple Silicon Macs with FX Steam Launcher.

### What's new in v1.6.4

- Fixed a missing macOS permission prompt that could leave the microphone silent in HELLDIVERS 2.
- To use voice chat, allow microphone access when macOS asks on behalf of the launcher.
- We verified microphone input in the game. We have not verified whether other players can hear you.

If you previously denied access, open System Settings → Privacy & Security → Microphone and enable HELLDIVERS 2 FX Launcher. The patch leaves your audio devices and mute settings unchanged.

### MetalFX 2× Performance

With FX 1.12.1, the Steam voice test and in-game microphone input responded to a physical microphone. Game audio and microphone input worked with MetalFX 2× Performance both on and off. Frame generation remains off by default and keeps your saved choice.

The verified setup uses FX 1.12.1, a Mac with MetalFX frame interpolation support on macOS 26 or later, DX11/DXMT and a 1920 × 1080 game surface. Switch on before launching to prepare the matching Compatible tool. The launcher may restart FX. If you see “On next launch”, relaunch the game when ready.

Stable bundles FXFG 0.1.0-beta.5 and Proton-FX Compatible 0.3.3-beta.2 from [Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15). The Stable update signature and file checks cover the pair. Enabling it can switch the selected tool to Compatible. Turning it off stops generation and keeps the selected tool.

### Everyday use

- **One-click launch** configures supported environments on first use, repairs verified problems when possible, and reuses ready configurations. After an FX reconnect, the launcher can resume the same task once it verifies the original image.
- **Proton-JE and DX11** are the defaults. Compatible FX versions use Thin Proton-JE v1.0.0. Existing graphics and compatibility tool choices are preserved.
- **Wings of Annihilation** is the default theme. Switch to Super Earth any time. Border flow and Vortex particles can be controlled independently.
- **Four pages** put launch and environment controls in the Dashboard. Its left and right detail panels switch independently and remember your selections.
- **FX frame rate records** appear after the game exits, with no extra in-game sampling. The launcher keeps the last verified result. The interface follows macOS language preferences and supports ten languages.

### Launcher overview

The second image shows the v1.6.3 Performance switch in **Frame rate record**. The other screenshots are from v1.6.1.

![Dashboard with graphics mode and memory management](docs/images/en/v1.6.1/dashboard.jpg)

![MetalFX 2× Performance turned off in the Frame rate record panel](docs/images/en/v1.6.3/dashboard-fps-network.jpg)

For the first run, turn **MetalFX 2× · Performance** on before launching the game. Return to the game window to let the launcher verify the active picture.

| Game Performance | Logs | Settings |
| --- | --- | --- |
| [![Game Performance](docs/images/en/v1.6.1/performance.jpg)](docs/images/en/v1.6.1/performance.jpg) | [![Logs](docs/images/en/v1.6.1/logs.jpg)](docs/images/en/v1.6.1/logs.jpg) | [![Settings](docs/images/en/v1.6.1/settings.jpg)](docs/images/en/v1.6.1/settings.jpg) |

### Install or update

1. Use an Apple Silicon Mac with macOS 14 or later. Install [FX Steam Launcher] and install your licensed copy of HELLDIVERS 2 in Steam inside FX.
2. Open the DMG and drag HELLDIVERS 2 FX Launcher to Applications. With Stable already installed, open **Settings → Software Update** to check for an update.
3. Select your FX installation in the Dashboard and click **Launch HELLDIVERS 2**. Use **Check Environment** to verify or repair the setup without starting the game. Enter credentials in Settings if automatic authentication cannot complete.

Compare the downloaded DMG with the published SHA-256. The App uses ad-hoc signing. If macOS blocks the verified download, use **System Settings → Privacy & Security → Open Anyway**. [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt)

### Compatibility and known issues

Some frames may pass through unchanged. After disabling generation, earlier tests recorded repeated presentation timestamps and gaps in frame IDs. These receipts alone cannot establish dropped frames. Investigation continues in Beta.16. No improvement in original FPS, input latency or memory use has been established.

To roll back, exit the game and quit FX and the launcher. Replace the Stable app with the [v1.6.3 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3). Keep your application data and game files. The microphone issue may return on v1.6.3.

In v1.6.1, FX 1.10.1 with Thin JE／DX11 completed cold and warm launches, movement on the ship bridge, menu interaction and normal exit on the same existing image. Bridge transitions can pause, and earlier sessions sometimes became unresponsive. Stock Proton-JE／DX12 and independently signed Proton-FX Compatible remain available when supported. [Compatibility](docs/COMPATIBILITY.md) · [Known issues](docs/acceptance/KNOWN_ISSUES.md)

If a custom `umask 077` changes permissions while macOS extracts an update, verification stops before the installed app is replaced. Use the [latest DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) in this case.

### Changelog

<!-- stable-build:start -->
Build `2026122906` · [Release commit `3d55642`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/3d55642adde4b0491618a1d4848044f1b5bfe15c)
<!-- stable-build:end -->

[Release notes](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [Full changelog](CHANGELOG.md)

### Beta channel and project links

Beta installs alongside Stable with separate settings, credentials and updates. [Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) also offers experimental Quality mode.

Maintained by LSJOP. Launcher artwork by **MOTR7**, used with permission. Game names and marks belong to their owners. [Third-party notices](THIRD_PARTY_NOTICES.md) · [Documentation](docs/README.md) · [Feedback](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

## 简体中文

绝地潜兵2 FX启动器是面向 Apple Silicon Mac 的第三方社区启动器，通过 FX Steam Launcher 启动《绝地潜兵 2》。

### v1.6.4 新功能

- 修复了 macOS 未弹出麦克风授权提示，导致《绝地潜兵 2》语音输入无声的问题。
- 如需语音聊天，请在 macOS 提示时允许启动器使用麦克风。
- 已验证游戏语音输入，尚未验证远端玩家能否听到语音。

如果此前拒绝了授权，可在「系统设置 → 隐私与安全性 → 麦克风」中允许「绝地潜兵2 FX启动器」使用麦克风。补丁保留已选的音频设备和静音设置。

### MetalFX 2× 性能优先插帧

在 FX 1.12.1 上，Steam 语音测试和游戏内语音均能接收实体麦克风输入。开启和关闭 MetalFX 2× 性能优先插帧时，麦克风输入和游戏声音输出均正常。插帧仍默认关闭，保留已保存的选择。

已验证的组合为 FX 1.12.1、支持 MetalFX 帧插值且运行 macOS 26 或以上版本的 Mac、DX11/DXMT 和 1920 × 1080 游戏画面。建议在启动游戏前开启，以便准备配套 Compatible 工具，期间可能重启 FX。若提示「下次启动生效」，请在合适时重新启动游戏。

正式版复用 [Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) 的 FXFG 0.1.0-beta.5 和 Proton-FX Compatible 0.3.3-beta.2，由正式版更新签名和统一文件校验覆盖。开启可能切换至 Compatible。关闭插帧后保留当前兼容工具。

### 日常使用

- **一键启动**。首次运行自动配置支持的环境，发现可验证的问题时按需修复，环境就绪后快速启动。FX 重新连接时，启动器可在核对原镜像后继续原任务。
- **Proton-JE 与 DX11** 为默认选项。支持的 FX 优先使用 Thin Proton-JE v1.0.0，保留已有的兼容工具和图形模式选择。
- **湮灭之翼**为默认主题，可切换为超级地球。边框流光和 Vortex 粒子可以独立开关。
- **四页导航**。总览集中管理启动与环境检查，左右详情可以独立切换并记住各自的选择。
- **FX 官方帧率记录**在退出后读取，游戏运行期间没有新增采样。启动器保留最近一次有效结果。界面跟随 macOS 语言偏好，支持十种语言。

### 启动器总览

第二张图展示 v1.6.3「帧率记录」中的性能优先开关。其余截图来自 v1.6.1。

![图形运行模式与内存管理](docs/images/zh-CN/v1.6.1/dashboard.jpg)

![帧率记录卡片中的 MetalFX 2× 性能优先开关处于关闭状态](docs/images/zh-CN/v1.6.3/dashboard-fps-network.jpg)

首次使用建议在启动游戏前打开 **MetalFX 2× · 性能优先**。切回游戏窗口，让启动器确认当前画面。

| 游戏性能配置 | 日志 | 设置 |
| --- | --- | --- |
| [![游戏性能配置](docs/images/zh-CN/v1.6.1/performance.jpg)](docs/images/zh-CN/v1.6.1/performance.jpg) | [![日志](docs/images/zh-CN/v1.6.1/logs.jpg)](docs/images/zh-CN/v1.6.1/logs.jpg) | [![设置](docs/images/zh-CN/v1.6.1/settings.jpg)](docs/images/zh-CN/v1.6.1/settings.jpg) |

### 安装或更新

1. 使用运行 macOS 14 或更新系统的 Apple Silicon Mac。安装 [FX Steam Launcher]，并在 FX 内的 Steam 安装正版《绝地潜兵 2》。
2. 打开 DMG，将绝地潜兵2 FX启动器拖入「应用程序」。已安装 Stable 的用户可在「设置 → 软件更新」检查更新。
3. 在总览选择 FX 实例，点击「启动 HELLDIVERS 2」。「检查环境」可在游戏未运行时验证或修复环境。无法自动认证时，可在设置中输入凭据。

下载后请核对 DMG 的 SHA-256。App 使用临时签名（ad-hoc）。如果 macOS 拦截了已核验的下载，可在「系统设置 → 隐私与安全性 → 仍要打开」继续。 [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt)

### 兼容性与已知问题

运行中可能短暂回退到原帧。此前关闭插帧后，直通显示回执出现重复时间戳和帧号缺口，仅凭这些回执无法确认实际丢帧。Beta.16 将继续排查。尚未证实原始 FPS、操作延迟或内存表现有改善。

如需回滚，请退出游戏、FX 和启动器，使用 [v1.6.3 完整 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3) 覆盖正式版应用，保留应用数据及游戏文件。回滚后麦克风无声问题可能重现。

v1.6.1 使用 FX 1.10.1 与 Thin JE／DX11，已在同一原有镜像完成冷、热启动、舰桥移动、菜单操作和正常退出。舰桥转场仍可能停顿，历史版本曾偶发长时间无响应。支持相应能力的环境仍可使用基础 Proton-JE／DX12 和独立签名的 Proton-FX Compatible。 [兼容性说明](docs/COMPATIBILITY.md) · [已知问题](docs/acceptance/KNOWN_ISSUES.md)

使用自定义 `umask 077` 时，macOS 解压更新包可能改变文件权限。校验会在替换应用前停止。遇到此情况，请用[最新正式版 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) 更新。

### 更新日志

[查看正式构建号及发布提交](#changelog)

[发布说明](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [完整更新日志](CHANGELOG.zh-CN.md)

### Beta 通道与项目链接

Beta 与 Stable 可同时安装，设置、凭据和更新相互独立。[Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) 另提供实验性的画质优先模式。

项目由 LSJOP 维护。启动器美术由 **MOTR7** 提供并授权使用。游戏名称与标志归权利人所有。 [第三方许可](THIRD_PARTY_NOTICES.md) · [文档](docs/README.md) · [问题反馈](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

[FX Steam Launcher]: https://github.com/fxgl/steamac/releases
