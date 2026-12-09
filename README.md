<p align="center"><img src="docs/assets/app-icon.png" width="128" alt="HELLDIVERS 2 FX Launcher"></p>

<h1 align="center">HELLDIVERS 2 FX Launcher</h1>

<p align="center">Apple Silicon · macOS 14+ · arm64</p>

<p align="center"><a href="#简体中文">简体中文</a> | <a href="#english">English</a></p>

<!-- stable-version:start -->
<p align="center">Stable Release · v1.5.1</p>
<!-- stable-version:end -->

<!-- stable-download:start -->
<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.5.1/HELLDIVERS2-FX-Launcher-v1.5.1-arm64.dmg"><img src="docs/assets/download-dmg.png" width="192" alt="Download DMG"></a></p>
<!-- stable-download:end -->

<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases">Release history</a> | <a href="CHANGELOG.md">Changelog</a></p>

## English

An unofficial community launcher for playing HELLDIVERS 2 with FX Steam Launcher on Apple Silicon Macs.

### Beta testing channel

Beta installs alongside Stable with separate settings and credentials. [Beta.9 downloads and checksums](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.0-beta.9). Beta.4 and earlier need a one-time DMG upgrade; trusted Beta builds can install independently signed updates from Settings → Software Update.

Choose the FX instance in the Dashboard, then use **Check Environment** only when needed. The local scan remembers instances without connecting to the Guest. On setups already configured for that image, Launch avoids an environment sweep. FX itself controls CPU, RAM and GPU sizing.

[Beta.7 verification report](docs/reports/v1.6.0-beta.7-AUDIT.md) distinguishes isolated Mac gameplay from automated checks. See the [Beta changelog](CHANGELOG.md#beta-releases) for changes and known limitations. After changing FX versions, use **Check Environment** if a saved graphics layer no longer matches.

### Launcher overview

These screenshots show v1.3.1.

![Launcher overview](docs/images/en/v1.3.1/dashboard.png)

![Network details](docs/images/en/v1.3.1/dashboard-network.png)

### Release highlights

- Switch between the default Proton-JE and Proton-FX Compatible. The Dashboard shows the version installed in your selected FX instance. Proton-FX uses DX11 (DXMT) and receives signed updates independently. [Proton-FX project](https://github.com/LSJOP/Proton-FX)
- The compact graphics card keeps the DX11 setting and runtime version together. The launch button spans the Dashboard content.
- One-click launch starts or reuses the selected FX and reports verified game process progress in one place. The Dashboard shows native host memory pressure and swap activity.
- DX11 + DXMT is the default for new users. The launcher preserves saved choices and verifies or restores DXMT before launching the game after an FX restart.
- The DX11 card reports whether the current game has verified DXMT rendering. It reuses the existing session observation without a separate polling loop.
- Dashboard Network offers automatic selection, nine verified STUN regions, two global bootstrap nodes and a custom endpoint. IPv4 UDP samples provide probe latency, jitter, loss and the observed exit region. SteamOS IPv6 remains a local setting. Network evidence is advisory.
- Software Update shows offline release highlights and can check Stable automatically. Choose a schedule, snooze or skip reminders, and choose when to download and install.
- The five-page launcher gives the Dashboard one place to select FX, start the game, and switch between Memory, DX11, and Network. Connection credentials are in Settings.

### Core features

- **One-click launch** from the overview after completing setup.
- **Guided first-time setup** checks your environment and automatically configures required components with your approval.
- **FX management** finds installed FX copies and lets you select and open the one you use.
- **Environment checks and repair** help identify missing or damaged components and repair supported configurations.
- **Graphics and performance controls** let you switch between DX11 and DX12 with Proton-JE, or use Proton-FX Compatible with DX11 (DXMT).
- **SteamOS password management** keeps password entry in Settings.
- **App updates, 10 interface languages, logs and diagnostics** are available in the launcher. Check for updates in Settings → Software Update.

### DX11 and DX12 performance

![DX12: 42 FPS. DX11 + DXMT: 98 FPS. Median ship-bridge frame rate.](docs/assets/bridge-fps-en.png)

DX11 + DXMT measured about **2.33×** the DX12 median in this short ship-bridge test. M4 Pro, 24 GB unified memory, FX 1.9.15, 1280×800. Audio configurations and host memory pressure differed. The comparison applies to this Mac and scene. Missions, multiplayer and two-way voice chat remain unverified for this configuration. [Test report and evidence index](docs/environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md#验收索引和限界)

Beta.10 remains a local review build; the flag and fleet artwork have been accepted on the Mac, but redistribution clearance is pending. V2 artwork and screenshots are not public downloads; see the [private review workflow](docs/development/THEME_AND_SOUND.md#local-beta10-visual-review).

#### Beta.9 highlights

Choose **Super Earth** or **Annihilation** under FX controls on the Dashboard. The theme changes immediately and is remembered. Both themes use the same layout, grid and watermark. Annihilation adds high-resolution scenes and matching accents. The eight original V2 sounds can be adjusted or turned off in Settings.

![Super Earth · upper dashboard](docs/images/en/beta9-super-earth-top.png)
![Super Earth theme (English)](docs/images/en/beta9-super-earth.png)
![Annihilation · upper dashboard](docs/images/en/beta9-annihilation-top.png)
![Annihilation theme (English)](docs/images/en/beta9-annihilation.png)

Screenshots are from the app running on Apple Silicon in a controlled review build. The release uses independently drawn red artwork and new native marks; supplied artwork with unverified redistribution rights is excluded.

### Dashboard · v1.5.1

![Dashboard network status](docs/images/en/v1.5.1/dashboard-network.png)

### App screenshots · v1.1.2 archive

| Setup and diagnostics | Launcher controls |
| --- | --- |
| First-Run Setup | Game Performance |
| ![First-Run Setup](docs/images/en/v1.1.2/first-run-setup.png) | ![Game Performance](docs/images/en/v1.1.2/performance.png) |
| Logs | Settings |
| ![Logs](docs/images/en/v1.1.2/logs.png) | ![Settings](docs/images/en/v1.1.2/settings.png) |

### System requirements and compatibility

- Apple Silicon Mac (arm64) with macOS 14 or later.
- Install [FX Steam Launcher]. Automatic credentials depend on the installed FX interface, image access and an applied password. Older FX versions can use a saved or manually entered password. Steam and a licensed copy of HELLDIVERS 2 must already be installed in FX.

| Feature | Status |
| --- | --- |
| DX12 fallback | Earlier v1.1.1 candidate reached the ship bridge on FX 1.9.15 |
| DX11 + DXMT (default) | FX 1.9.17 is the recommended DX11 test baseline. v1.2.0 reached the ship bridge, verified movement and measured playback and physical DualSense input together with SteamOS duplex enabled. |
| Missions, public multiplayer and two-way voice | Outside this release’s live test scope |
| Clean SteamOS installation and production update failure recovery | Outside this release’s live test scope |
| Intel Macs and macOS below 14 | Unsupported |

### Quick start

1. Install [FX Steam Launcher].
2. Install HELLDIVERS 2 in FX.
3. Use the DMG button above, open the disk image and drag HELLDIVERS 2 FX Launcher to Applications.
4. Open the launcher and select your FX installation if prompted. Use manual entry in Settings if credentials are unavailable.
5. Select **Launch HELLDIVERS 2**. Review the proposed setup if prompted.

#### Installation security

Run `shasum -a 256 <downloaded-dmg>` and compare it with [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt). The app is ad hoc signed and has no Apple notarization. If Gatekeeper blocks the verified app, use **System Settings → Privacy & Security → Open Anyway**.

### FAQ and known limits

- **Why does DX11 ask for permission?** DXMT can give the trusted SteamOS guest broader access to the Mac. Review and accept the first-use prompt only if you trust the selected guest. The launcher configures SteamOS duplex audio on supported FX builds. The game may display a driver-version prompt.
- **How do I return to DX12?** Quit the game, then turn DX11 off or select **Restore DX12** in Game Performance.
- **Why won't the game reach the bridge?** Record where it stalls and whether sound continues. If possible, check whether DX12 reaches the bridge. Copy the redacted report from Logs. [Known issues](docs/acceptance/KNOWN_ISSUES.md)

### Changelog

<!-- stable-build:start -->
Build `2026120505` · [Release commit `20f7951`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/20f795116b5287b59ec24ad094098e60ff44c54b)
<!-- stable-build:end -->

[Release notes](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [Full changelog](CHANGELOG.md)

### Feedback

Report launch, setup, update or interface problems, or suggest a feature. Include your Mac model, macOS and FX versions and a redacted diagnostic report where relevant. [Choose a feedback template](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

### Author and credits

Maintained by [LSJOP](https://github.com/LSJOP). First-run and launch artwork by **MOTR7**, used with permission. Thanks to the FX and upstream compatibility projects listed in the notices.

### Third-party licenses and disclaimer

This unofficial community project is unaffiliated with the makers of HELLDIVERS 2. Game names and marks belong to their respective owners. [Third-party licenses, source and artwork notices](THIRD_PARTY_NOTICES.md)

### Developer documentation

[Documentation index](docs/README.md) · [Development guide](docs/NATIVE_DEVELOPMENT.md) · [Screenshot archive](docs/images/README.md)

## 简体中文

绝地潜兵2 FX启动器是面向 Apple Silicon Mac 的第三方社区启动器，通过 FX Steam Launcher 启动和管理《绝地潜兵 2》。

### Beta 测试通道

Beta 与正式版可同时安装，设置和凭据独立。[Beta.9 下载与校验](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.0-beta.9)。Beta.4 及更早版本需通过 DMG 手动升级一次；受信任的 Beta 可在「设置 → 软件更新」安装同通道的独立签名更新。

在总览选择 FX 实例，需要时点击「检查环境」。本机扫描会记住实例，但不连接 Guest。镜像已配置时，启动游戏不重复检查环境。CPU、内存和 GPU 预算由 FX 自主管理。

[Beta.7 实机与交付审计](docs/reports/v1.6.0-beta.7-AUDIT.md) 区分隔离 Mac 实测和自动化检查。各版本变更和已知限制见 [Beta 更新日志](CHANGELOG.zh-CN.md#beta-测试版)。切换 FX 版本后，若启动器提示旧图形配置不匹配，请先检查环境。

Beta.10 旗帜顶图和飞碟底图已完成本机审阅，公开分发授权待补齐；不提供美术或实拍的公共下载。见[本机审阅规范](docs/development/THEME_AND_SOUND.md#local-beta10-visual-review)。

#### Beta.9 新功能

在总览的 FX 控制卡片下方，可即时切换并记住**超级地球**或**湮灭之翼**主题。两套主题共用布局、静态网格与水印。湮灭之翼更新为高清插画和赤红装饰与原创银白徽记；设置中可开关八种 V2 原创音效或调整音量。

![超级地球 · 上半部分](docs/images/zh-CN/beta9-super-earth-top.png)
![超级地球主题（中文）](docs/images/zh-CN/beta9-super-earth.png)
![湮灭之翼 · 上半部分](docs/images/zh-CN/beta9-annihilation-top.png)
![湮灭之翼主题（中文）](docs/images/zh-CN/beta9-annihilation.png)

截图来自本地 Apple Silicon 实机审阅构建。发布候选采用独立原创红黑插画及原生标识，未纳入分发权未确认的素材。

### 软件总览

以下截图来自 v1.3.1。

![启动器总览](docs/images/zh-CN/v1.3.1/dashboard.png)

![网络详情](docs/images/zh-CN/v1.3.1/dashboard-network.png)

### 版本亮点

- 总览可在默认 Proton-JE 和 Proton-FX Compatible 之间切换，并显示所选 FX 实例已安装的运行时版本。Proton-FX 固定使用 DX11（DXMT），按签名独立更新。 [Proton-FX 项目](https://github.com/LSJOP/Proton-FX)
- 精简后的图形卡片将 DX11 设置和版本放在同一处，启动按钮与上下卡片等宽。
- 首页一键启动自动启动或复用所选 FX，并在一处报告游戏进程进度。内存卡独立显示宿主内存压力和交换活动。
- 新用户默认使用 DX11 + DXMT。启动器保留已保存的图形选择，并在 FX 重启后启动游戏时重新核验及恢复 DXMT。
- 总览的 DX11 卡片显示当前游戏是否已确认使用 DXMT，复用现有会话观察，无独立轮询。
- 总览网络支持自动选择、九个已验证区域、两个全球引导节点及自定义节点。有效的 IPv4 UDP 样本用于显示延迟、抖动、丢包率和出口地区。SteamOS IPv6 为独立本地设置，网络检查仅供参考。
- 软件更新自动检查 Stable。可选择周期、稍后提醒或跳过版本，下载和安装由玩家发起。
- 五页启动器将 FX 选择、一键启动及内存、DX11 和网络详情集中在总览。连接凭据在设置中管理。

### 核心功能

- **一键启动**。从总览自动启动或复用所选 FX，检查环境并通过 Steam 启动《绝地潜兵 2》。
- **首次运行引导**。检查环境，经你同意后自动配置必要组件。
- **FX 管理**。识别本机已安装的 FX，选择并打开要使用的实例。
- **环境检测与修复**。定位缺失或损坏的组件，并修复受支持的配置。
- **图形与性能设置**。使用 Proton-JE 在 DX11 与 DX12 间切换，或选择固定 DX11（DXMT）的 Proton-FX Compatible。
- **SteamOS 密码管理**。密码集中在设置中输入。
- **软件更新、10 种界面语言、日志与诊断**。在「设置 → 软件更新」中检查更新。

### DX11 与 DX12 性能

![DX12 42 FPS，DX11 + DXMT 98 FPS，舰桥帧率中位数。](docs/assets/bridge-fps-zh-CN.png)

在这次短时舰桥测试中，DX11 + DXMT 的帧率中位数约为 DX12 的 **2.33 倍**。测试环境为 M4 Pro、24 GB 统一内存、FX 1.9.15、1280×800。两组的音频配置和宿主内存压力不同。结果仅适用于这台 Mac 和这个测试场景。实际任务、多人联机及双向语音在此配置下尚未验证。[测试报告和证据索引](docs/environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md#验收索引和限界)

### 总览 · v1.5.1

![总览网络状态](docs/images/zh-CN/v1.5.1/dashboard-network.png)

### 软件截图 · v1.1.2 归档

| 配置与诊断 | 启动器控制 |
| --- | --- |
| 首次运行环境配置 | 游戏性能配置 |
| ![首次运行环境配置](docs/images/zh-CN/v1.1.2/first-run-setup.png) | ![游戏性能配置](docs/images/zh-CN/v1.1.2/performance.png) |
| 日志 | 设置 |
| ![日志](docs/images/zh-CN/v1.1.2/logs.png) | ![设置](docs/images/zh-CN/v1.1.2/settings.png) |

### 系统要求与兼容性

- Apple Silicon Mac（arm64），macOS 14 或更高版本。
- 安装 [FX Steam Launcher]。自动凭据取决于已安装 FX 的接口、镜像访问权限和密码生效状态。较旧 FX 可使用已保存或手动输入的密码。FX 内须安装 Steam 和正版《绝地潜兵 2》。

| 功能 | 状态 |
| --- | --- |
| DX12 备选模式 | v1.1.1 较早候选版在 FX 1.9.15 上已实测进入舰桥 |
| DX11 + DXMT（默认） |推荐以 FX 1.9.17 为 DX11 测试基线。v1.2.0 实测进入舰桥并移动，在 SteamOS 双工配置中同时采到播放与 DualSense 实体麦克风输入。 |
| 实际任务、公开联机和双向语音 | 本轮实机验收范围未覆盖 |
| 全新 SteamOS 安装和正式更新失败恢复 | 本轮未做实机验收 |
| Intel Mac 和低于 macOS 14 的系统 | 不支持 |

### 快速安装与使用

1. 安装 [FX Steam Launcher]。
2. 在 FX 中安装《绝地潜兵 2》。
3. 点击上方 DMG 按钮，打开磁盘映像，将启动器拖入「应用程序」。
4. 打开启动器，在「设置」中填写 SteamOS 密码。
5. 点击「启动 HELLDIVERS 2」。如有首次配置提示，先确认拟执行的操作。

#### 安装安全

运行 `shasum -a 256 <下载的 DMG>`，与 [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt) 比对。App 采用 ad hoc 签名，未经过 Apple 公证。如果 Gatekeeper 阻止打开已校验的 App，请使用「系统设置 → 隐私与安全性 → 仍要打开」。

### 常见问题与已知限制

- **为什么 DX11 需要确认？** DXMT 可能扩大受信任 SteamOS 虚拟机对 Mac 的访问范围。首次启用时，请阅读提示并在信任所选虚拟机时确认。启动器会在受支持的 FX 中配置 SteamOS 双工音频。游戏可能显示驱动版本提示。
- **如何切回 DX12？** 退出游戏，在「游戏性能配置」关闭 DX11 或选择「恢复 DX12」。
- **游戏进不了舰桥怎么办？** 记录卡住的位置和声音是否继续。条件允许时检查 DX12 能否进入舰桥，再从日志复制脱敏诊断报告。[已知问题](docs/acceptance/KNOWN_ISSUES.md)

### 更新日志

[查看正式构建号及发布提交](#changelog)

[正式发布说明](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [完整更新日志](CHANGELOG.zh-CN.md)

### 用户反馈

可报告启动、配置、更新或界面问题，也可提出功能建议。请提供 Mac 型号、macOS 和 FX 版本，以及适用的脱敏诊断报告。[选择反馈模板](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

### 作者与鸣谢

由 [LSJOP](https://github.com/LSJOP) 维护。首次运行和启动插画由 **MOTR7** 创作，经授权使用。感谢 FX 和第三方声明中列出的上游兼容项目。

### 第三方许可及免责声明

本项目是独立社区项目，与《绝地潜兵 2》制作方没有隶属关系。游戏名称和商标归各自权利人所有。[第三方许可、源代码与插画声明](THIRD_PARTY_NOTICES.md)

### 开发者文档

[独立中文版](README.zh-CN.md#简体中文) · [文档索引](docs/README.md) · [开发指南](docs/NATIVE_DEVELOPMENT.md) · [历史截图归档](docs/images/README.md)

[FX Steam Launcher]: https://github.com/fxgl/steamac/releases
