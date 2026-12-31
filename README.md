<p align="center"><img src="docs/assets/app-icon.png" width="128" alt="HELLDIVERS 2 FX Launcher"></p>

<h1 align="center">HELLDIVERS 2 FX Launcher</h1>

<p align="center">Apple Silicon · macOS 14+ · arm64</p>

<p align="center"><a href="#简体中文">简体中文</a> | <a href="#english">English</a></p>

<!-- stable-version:start -->
<p align="center">Stable Release · v1.6.5</p>
<!-- stable-version:end -->

<!-- stable-download:start -->
<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.5/HELLDIVERS2-FX-Launcher-v1.6.5-arm64.dmg"><img src="docs/assets/download-dmg.png" width="192" alt="Download DMG"></a></p>
<!-- stable-download:end -->

<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases">Release history</a> | <a href="CHANGELOG.md">Changelog</a></p>

## English

An unofficial community launcher for HELLDIVERS 2 on Apple Silicon Macs with FX Steam Launcher.

### Mod Manager in v1.7.0

Open **Mod Manager** (⌘3) to browse **Featured Mods**, **Installed** and **Local Import**. All mods are optional. The launcher leaves your game unchanged until you choose to install one.

1. Choose **FX Session Clock** or **FX Supply HUD**, or open **Mod sites** for [Nexus Mods](https://www.nexusmods.com/helldivers2/mods/top?offset=-1), [GameBanana](https://gamebanana.com/mods/games/20276), [GitHub](https://github.com/search?q=%22Helldivers+2%22+HUD+archived%3Afalse&type=repositories) and the [Modding Wiki](https://boxofbiscuits97.github.io/HD2-Modding-Wiki/user/overview.html). Get [HD2 Ping Overlay](https://www.nexusmods.com/helldivers2/mods/17434) from its author.
2. Drag in a ZIP, 7z, RAR, TAR, folder or patch with its companion files. Review the preview, start FX and connect with the game closed. The launcher reuses existing components and verifies missing ones. The two built-in tools share **FX HUD Kit**. Get [MDL3 and Data Hub](https://github.com/Zer0TheObserver/MDL3-preview/releases/tag/A8FQ) on demand or add the original ZIP. After initial MDL3 setup, quit the game fully and launch again.
3. In **Installed**, toggle mods, repair missing files or replace a version. To play without managed mods, disable all of them. Restore any adopted files before removing the launcher or rolling back. Unknown external files remain untouched.

**Third-party mods may cause crashes or account bans.** Check the tested game build. Only supported data patches and verified versions of listed plugins can be installed. See the [catalog, installation examples and recovery notes](docs/reports/v1.7.0-mod-manager.md).

### v1.6.6 Stable candidate · Unreleased

In **Graphics Mode**, choose Performance (1080p), Balanced (1440p) or Quality (2160p). All three use Native 100% with DXMT upscaling off. The first two request FX MetalFX 2×. Quality disables it. No plan is selected automatically. You can also choose an available game mode and render scale. Display changes apply on the next DX11 launch. If FX is open, change generation in FX or close it before launching again.

In **Settings → Interface Theme**, preview three sound themes independently of the visual theme. The launcher keeps your existing volume and mute settings.

DXMT upscaling targets the game layer. The FX display setting affects the Guest desktop. Combining DXMT upscaling with generation is unavailable due to uneven frame pacing. DX12 keeps its existing automatic Proton-JE path. Game Performance shows the last verified FX snapshot, with unknowns for missing measurements. The download link still refers to the published version. Existing Beta installations keep their separate update channel.

### What's new in v1.6.5

- FX 1.14.0 or later is required. The launcher prompts you to upgrade older versions.
- Choose DX11 or DX12. The launcher manages compatibility tools and defaults to DX11 with DXMT.
- Game Performance now uses FX’s built-in MetalFX 2×. Frame generation is off by default.

### Graphics and frame generation

**DirectX 11** uses DXMT by default. The launcher selects Proton-FX Compatible and verifies its components. Choosing **DirectX 12** selects the stock Proton-JE route. Changing modes can restart FX. When upgrading from v1.6.4, let the launcher complete any pending graphics migration before opening the game.

On a Mac with MetalFX frame interpolation support and macOS 26 or later, open **Game Performance** on the Dashboard and switch on **MetalFX 2×** before starting FX. During play, use the button to switch to FX, then open **Settings → Games → HELLDIVERS 2**. A per-game choice takes precedence over the FX default. Turning generation off returns to the original frames.

### Everyday use

- **One-click launch** configures supported environments on first use, repairs verified problems when possible, and reuses ready configurations. After an FX reconnect, the launcher can resume the same task once it verifies the original image.
- For voice input, allow the launcher to access the microphone when macOS asks. Keep your preferred input device selected.
- **Wings of Annihilation** is the default theme. Switch to Super Earth any time. Border flow and Vortex particles can be controlled independently.
- The **Dashboard** brings launch and environment controls together. Its left and right detail panels switch independently and remember your selections.
- **FX frame rate records** may take a minute or two to appear after you quit. The launcher keeps the last verified result if it cannot match the report to your session. The interface follows macOS language preferences and supports ten languages.

### Launcher overview

![The graphics card with DirectX 11 selected and DirectX 12 available](docs/images/en/v1.6.5/graphics.png)

![The official MetalFX 2× control in Game Performance](docs/images/en/v1.6.5/frame-generation.png)

These v1.6.5 Dashboard screenshots show an isolated launcher with FX stopped and network access disabled. Memory and swap refer to the entire Mac. The page previews below are from v1.6.1.

| Game Performance | Logs | Settings |
| --- | --- | --- |
| [![Game Performance](docs/images/en/v1.6.1/performance.jpg)](docs/images/en/v1.6.1/performance.jpg) | [![Logs](docs/images/en/v1.6.1/logs.jpg)](docs/images/en/v1.6.1/logs.jpg) | [![Settings](docs/images/en/v1.6.1/settings.jpg)](docs/images/en/v1.6.1/settings.jpg) |

### Install or update

1. Use an Apple Silicon Mac with macOS 14 or later. Install [FX Steam Launcher] 1.14.0 or later and install your licensed copy of HELLDIVERS 2 in Steam inside FX.
2. Open the DMG and drag HELLDIVERS 2 FX Launcher to Applications. With Stable already installed, open **Settings → Software Update** to check for an update.
3. Select your FX installation in the Dashboard and click **Launch HELLDIVERS 2**. Use **Check Environment** to verify or repair the setup without starting the game. Enter credentials in Settings if automatic authentication cannot complete.

Compare the downloaded DMG with the published SHA-256. The App uses ad-hoc signing. If macOS blocks the verified download, use **System Settings → Privacy & Security → Open Anyway**. [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt)

### Compatibility and known issues

Bridge transitions can still pause. In an earlier test, the game quit while loading in DirectX 12. If that happens, switch to DirectX 11. The official screen rate can include generated frames. It does not measure input latency. [Compatibility notes](docs/COMPATIBILITY.md)

To roll back, close the game, FX and the launcher. Replace the app with the [v1.6.4 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4). Keep your settings, game data and backups. Replacing the app alone does not undo changes inside the VM.

If a custom `umask 077` changes permissions while macOS extracts an update, verification stops before the installed app is replaced. Use the [latest DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) in this case.

### Changelog

<!-- stable-build:start -->
Build `2026123009` · [Release commit `e414035`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/e414035e0ca5e95d9caf986c7d97595bc59e0d66)
<!-- stable-build:end -->

[Release notes](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [Full changelog](CHANGELOG.md)

### Beta channel and project links

Beta installs alongside Stable with separate settings, credentials and updates. [Beta.17](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.17) uses the same graphics and compatibility code as v1.6.5. [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) remains available for rollback.

Maintained by LSJOP. Launcher artwork by **MOTR7**, used with permission. Game names and marks belong to their owners. [Third-party notices](THIRD_PARTY_NOTICES.md) · [Documentation](docs/README.md) · [Feedback](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

## 简体中文

绝地潜兵 2 FX 启动器是面向 Apple Silicon Mac 的第三方社区启动器，通过 FX Steam Launcher 启动《绝地潜兵 2》。

### v1.7.0 新增 MOD 管理

按 ⌘3 打开「MOD 管理」，可切换「精选 MOD」「已安装」「本地导入」。所有 MOD 都是可选项，默认不安装、不启用。

1. 选择内置的 **FX Session Clock** 游戏计时器或 **FX Supply HUD** 补给面板，也可在「MOD 网站」访问 [Nexus Mods](https://www.nexusmods.com/helldivers2/mods/top?offset=-1)、[GameBanana](https://gamebanana.com/mods/games/20276)、[GitHub](https://github.com/search?q=%22Helldivers+2%22+HUD+archived%3Afalse&type=repositories) 和 [Modding Wiki](https://boxofbiscuits97.github.io/HD2-Modding-Wiki/user/overview.html)。[HD2 Ping Overlay](https://www.nexusmods.com/helldivers2/mods/17434) 需从作者页面下载。
2. 拖入 ZIP、7z、RAR、TAR、文件夹或补丁和配套文件。预览后启动并连接 FX，保持游戏退出再安装。两个内置工具共用 **FX HUD Kit**。缺少 [MDL3 或 Data Hub](https://github.com/Zer0TheObserver/MDL3-preview/releases/tag/A8FQ) 时可按需下载并校验，也可添加作者原版 ZIP。首次配置 MDL3 后，请完全退出游戏再启动一次。
3. 在「已安装」中切换开关、修复缺失文件或更换版本。想暂时恢复原版时可一键停用全部受管 MOD。如曾接管手动安装的文件，移除启动器或回退版本前请先交还原件。未知外部文件保留原位。

**第三方 MOD 可能导致崩溃或账号封禁。** 请核对对应游戏构建。仅支持可识别的资源补丁及通过摘要校验的指定版本插件。详见[精选清单、安装演示与恢复说明](docs/reports/v1.7.0-mod-manager.md)。

### v1.6.6 正式版候选 · 尚未发布

在「图形运行模式」中选择流畅优先（1080p）、画质均衡（1440p）或画质优先（2160p）。三档均使用原生 100% 并关闭 DXMT 超分，前两档开启 FX 官方 MetalFX 2×，画质优先关闭插帧。不会自动套用预设。也可单独选择可用的游戏分辨率和渲染比例。修改在下次启动 DX11 游戏时应用。FX 运行期间请在 FX 中调整插帧，或退出 FX 后再次启动。

在「设置 → 界面主题」中，试听星舰指挥终端、战术全息终端或重型机械控制台。音效与视觉主题可独立搭配，沿用已有音量和静音设置。

DXMT 超分作用于游戏层，FX 设置页的超分作用于 Guest 桌面。因帧间隔不均，暂不开放两种游戏增强功能叠加。DX12 继续自动使用原版 Proton-JE。「游戏表现」显示上次可核实的 FX 快照，缺少证据时显示未获取。下载入口仍指向已发布版本，已有 Beta 安装保留独立更新通道。

### v1.6.5 新功能

- 最低支持 FX 1.14.0。检测到旧版时会提示升级。
- 选择 DX11 或 DX12 后，启动器会自动管理兼容工具。默认使用 DX11 和 DXMT。
- “游戏表现”中的插帧开关改用 FX 官方 MetalFX 2×，默认关闭。

### 图形模式与插帧

默认使用 **DirectX 11** 和 DXMT。启动器自动选择 Proton-FX Compatible 并核对组件。选择 **DirectX 12** 后自动使用原版 Proton-JE。切换时可能需要重启 FX。从 v1.6.4 升级后，请等启动器完成尚未结束的图形配置迁移，再进入游戏。

如果 Mac 支持 MetalFX 帧插值且运行 macOS 26 或更新系统，可在启动 FX 前打开总览的「游戏表现」，启用 **MetalFX 2×**。游戏运行时，点击「切换到 FX」，在「设置 → 游戏 → HELLDIVERS 2」中调整。单个游戏的设置优先于 FX 全局设置。关闭后恢复原帧显示。

### 日常使用

- **一键启动**。首次运行自动配置支持的环境，发现可验证的问题时按需修复，环境就绪后快速启动。FX 重新连接时，启动器可在核对原镜像后继续原任务。
- 如需语音输入，请在 macOS 提示时允许启动器使用麦克风，并保留你选择的输入设备。
- **湮灭之翼**为默认主题，可切换为超级地球。边框流光和 Vortex 粒子可以独立开关。
- **总览**集中管理启动与环境检查，左右详情可以独立切换并记住各自的选择。
- **FX 官方帧率记录**可能在退出游戏一两分钟后才出现。无法确认记录归属时，启动器保留上次有效结果。界面跟随 macOS 语言偏好，支持十种语言。

### 启动器总览

![图形运行模式卡片中已选择 DirectX 11，也可选择 DirectX 12](docs/images/zh-CN/v1.6.5/graphics.png)

![游戏表现详情中的官方 MetalFX 2× 开关](docs/images/zh-CN/v1.6.5/frame-generation.png)

以上两张截图来自 v1.6.5 的隔离环境，拍摄时 FX 未运行，网络访问已关闭。内存和交换空间显示的是整台 Mac 的用量。下方页面预览来自 v1.6.1。

| 游戏性能配置 | 日志 | 设置 |
| --- | --- | --- |
| [![游戏性能配置](docs/images/zh-CN/v1.6.1/performance.jpg)](docs/images/zh-CN/v1.6.1/performance.jpg) | [![日志](docs/images/zh-CN/v1.6.1/logs.jpg)](docs/images/zh-CN/v1.6.1/logs.jpg) | [![设置](docs/images/zh-CN/v1.6.1/settings.jpg)](docs/images/zh-CN/v1.6.1/settings.jpg) |

### 安装或更新

1. 使用运行 macOS 14 或更新系统的 Apple Silicon Mac。安装 [FX Steam Launcher] 1.14.0 或更新版本，并在 FX 内的 Steam 安装正版《绝地潜兵 2》。
2. 打开 DMG，将绝地潜兵 2 FX 启动器拖入「应用程序」。已安装 Stable 的用户可在「设置 → 软件更新」检查更新。
3. 在总览选择 FX 实例，点击「启动 HELLDIVERS 2」。「检查环境」可在游戏未运行时验证或修复环境。无法自动认证时，可在设置中输入凭据。

下载后请核对 DMG 的 SHA-256。App 使用临时签名（ad-hoc）。如果 macOS 拦截了已核验的下载，可在「系统设置 → 隐私与安全性 → 仍要打开」继续。 [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt)

### 兼容性与已知问题

舰桥转场仍可能停顿。早期 DX12 测试曾在载入时退出，遇到该问题时请切回 DirectX 11。FX 记录的屏幕帧率可包含生成帧，不能据此推断操作输入延迟。[兼容性说明](docs/COMPATIBILITY.md)

如需回滚，请退出游戏、FX 和启动器，使用 [v1.6.4 完整 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4) 替换应用。保留用户设置、游戏数据和备份。替换启动器本身不会撤销虚拟机内已完成的更改。

使用自定义 `umask 077` 时，macOS 解压更新包可能改变文件权限。校验会在替换应用前停止。遇到此情况，请用[最新正式版 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) 更新。

### 更新日志

[查看正式构建号及发布提交](#changelog)

[发布说明](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [完整更新日志](CHANGELOG.zh-CN.md)

### Beta 通道与项目链接

Beta 与 Stable 可同时安装，设置、凭据和更新相互独立。[Beta.17](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.17) 与 v1.6.5 使用相同的图形及兼容功能源码，保留 [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) 供回滚。

项目由 LSJOP 维护。启动器美术由 **MOTR7** 提供并授权使用。游戏名称与标志归权利人所有。 [第三方许可](THIRD_PARTY_NOTICES.md) · [文档](docs/README.md) · [问题反馈](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

[FX Steam Launcher]: https://github.com/fxgl/steamac/releases
