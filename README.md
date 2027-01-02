<p align="center"><img src="docs/assets/app-icon.png" width="128" alt="HELLDIVERS 2 FX Launcher"></p>

<h1 align="center">HELLDIVERS 2 FX Launcher</h1>

<p align="center">Apple Silicon · macOS 14+ · arm64</p>

<p align="center"><a href="#简体中文">简体中文</a> | <a href="#english">English</a></p>

<!-- stable-version:start -->
<p align="center">Stable Release · v1.9.0</p>
<!-- stable-version:end -->

<!-- stable-download:start -->
<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.9.0/HELLDIVERS2-FX-Launcher-v1.9.0-arm64.dmg"><img src="docs/assets/download-dmg.png" width="192" alt="Download DMG"></a></p>
<!-- stable-download:end -->

<p align="center"><a href="https://github.com/LSJOP/helldivers2-fx-launcher/releases">Release history</a> | <a href="CHANGELOG.md">Changelog</a></p>

## English

An unofficial community launcher for HELLDIVERS 2 on Apple Silicon Macs with FX Steam Launcher.

### Network diagnostics in v1.9.0

On the Dashboard, open **Network** to check HELLDIVERS 2 services, Steam and UDP separately. Detailed diagnostics show connection type, NAT mapping, P2P indicators and regional tests. The launcher pauses active probes during play. Mark a disconnect to find it later in the last eight sessions. A service probe cannot measure latency to another player.

[Network and IPv6](docs/STEAMOS_NETWORK_SETTINGS.md) explains how to read the timeline, optionally connect a local FX Network Center file and restore IPv6 settings on your Mac. The launcher works without a NAS. FX keeps its standard network backend.

![Network Status on the Dashboard with separate game service, Steam and UDP indicators](docs/images/en/v1.9.0/network.jpg)

[Detailed network diagnostics](docs/images/en/v1.9.0/diagnostics.jpg) · [Event timeline](docs/images/en/v1.9.0/timeline.jpg)

The card shows “Inconclusive” because network access was disabled during capture.

### Mod Manager in v1.9.0

Press **⌘3** to open **Mod Manager**. With FX closed you can browse the last synced installation, check compatibility records, save favorites and download to your Mac. Connect to the same FX environment and quit the game before changing files. All mods and components are optional.

Select **Install** to reuse a verified package or download it. **Local Import → Download cache** lets you show the archive in Finder, install it, retry or delete the cached copy. An install request waits for FX to connect and the game to exit. You can cancel it. Confirm unverified versions or package choices on the card. A download alone does not mean the mod is installed.

**FX Official** identifies work by the FX Launcher team. It implies no endorsement by the game publisher. [FX Performance HUD](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/mod-performance-hud-v1.3.0) is available as a [standalone Mac download](native-app/Mods/performance-hud/README.md) for FX 1.15.1. The manual v1.3.0 build is a troubleshooting option. The card now appears in Featured and FX Official. Managed installation remains unavailable pending checks of startup, exit, full-screen continuity and visibility during combat. Session Clock, Supply HUD, HUD Kit and Reminder are third-party mods. Their existing installations and history stay in place. Distribution is paused pending [source and license verification](THIRD_PARTY_NOTICES.md#mod-catalog).

![Featured mods with search, sorting, source filters and the Mod sites menu](docs/images/en/v1.9.0/mods.jpg)

[FX Official filter](docs/images/en/v1.9.0/official.jpg) · [Installed](docs/images/en/v1.9.0/installed.jpg) · [Local Import](docs/images/en/v1.9.0/import.jpg)

1. **Find a mod.** Open **Featured Mods**, choose **Featured**, **Popular** or **New & updated**, then search, filter by site or sort. Search by equipment name or model and choose 12, 24 or 48 mods per page. Expand a card to see its previews, requirements and verification history. Get [HD2 Ping Overlay](https://www.nexusmods.com/helldivers2/mods/17434) from its author. **Mod sites** opens [Nexus Mods](https://www.nexusmods.com/helldivers2/mods/top?offset=-1), [GameBanana](https://gamebanana.com/mods/games/20276), [GitHub](https://github.com/search?q=%22Helldivers+2%22+HUD+archived%3Afalse&type=repositories) or the [Modding Wiki](https://boxofbiscuits97.github.io/HD2-Modding-Wiki/user/overview.html) in your browser.
2. **Review and install.** Download eligible GameBanana and GitHub files in the launcher. For other sources, use the author’s page. In **Local Import**, drop or select multiple archives, folders and patches with their companion files. Preview them even when FX is off. Check local matches and replacement targets, choose variants, review dependencies and conflicts, then select the mods to install. Connect to FX with the game closed to install the batch. Identical files are skipped and failed items can be retried separately. The launcher can download and verify [MDL3 and HD2 Data Hub](https://github.com/Zer0TheObserver/MDL3-preview/releases/tag/A8FQ) on demand or import the original ZIP. After initial MDL3 setup, quit the game fully and launch again.
3. **Manage or remove.** Under **Installed**, filter by **Updates available**, update individually or in batches, skip a version or roll back to a saved copy. Use **More actions** to share a profile without mod files or review storage use. **Vanilla mode** disables managed mods. Existing manual installations stay read-only until you explicitly take them over.

After the first visit, the launcher checks for recommendations every 12 hours and pauses during play. Manual refresh has a 60-second cooldown. Automatic installation of compatible updates is off by default. Turn it on in More to update when idle. Site totals and your verified downloads are separate. Download history and local compatibility observations stay on your Mac. See the [guide to compatible downloads, profiles and recovery](docs/reports/v1.7.0-mod-manager.md#mod-library-v181).

**Third-party mods may cause game crashes or account bans. Only install files from trusted sources.** Earlier in-game checks used build 27243501. During v1.9.0 development, we queued, installed and removed a cached mod in an isolated FX environment with the game closed. Recheck compatibility after game updates. Only supported resource patches and verified versions of listed plugins can be installed. See the [catalog, installation examples and recovery notes](docs/reports/v1.7.0-mod-manager.md).

### Graphics and frame generation

**DirectX 11** uses DXMT with Proton-FX Compatible. Choose Performance (1080p), Balanced (1440p) or Quality (2160p). All three keep Native 100% with upscaling off. The first two request FX MetalFX 2×. Quality uses original frames. You can also customize the game resolution and render scale. The next DX11 launch applies your changes. The launcher leaves the FX desktop, Steam settings and other graphics options alone.

DXMT upscales the game picture. FX display settings affect the Guest desktop. Uneven frame pacing limits upscaling and 2× to separate use. On supported Macs running macOS 26 or later, set 2× before starting FX. If FX is open, use **Settings → Games → HELLDIVERS 2** in FX. Per-game settings take precedence. Turning 2× off restores original frames.

**DirectX 12** selects stock Proton-JE. Switching modes can restart FX. DX11 display presets and DXMT upscaling are unavailable in DX12. Game Performance keeps the last verified FX snapshot. Missing measurements may appear as unavailable.

### Everyday use

- On first launch, take the short tour or skip it. Finishing the tour leaves FX and the game closed. After an upgrade, you can read what changed even when offline.
- **Check Environment** shows which parts of your setup need attention. Review proposed repairs before applying them. You can also open Mod Manager if a launch fails.
- **One-click launch** configures supported environments on first use, repairs verified problems when possible, and reuses ready configurations. After an FX reconnect, the launcher can resume the same task once it verifies the original image.
- For voice input, allow the launcher to access the microphone when macOS asks. Keep your preferred input device selected.
- Open **Settings** to choose language and appearance, preview the default **Wings of Annihilation** or Super Earth theme, adjust border flow and Vortex particles, and try, adjust or mute the three sound themes.
- The **Dashboard** brings launch and environment controls together. Its left and right detail panels switch independently and remember your selections.
- **FX frame rate records** may take a minute or two to appear after you quit. The launcher keeps the last verified result if it cannot match the report to your session. The interface follows macOS language preferences and supports ten languages.

### Launcher overview

![Game resolution, render scale and MetalFX options on the Dashboard](docs/images/en/v1.8.0/graphics.jpg)

![Interface Settings with language, appearance, theme previews and visual effects](docs/images/en/v1.8.0/settings.jpg)

The Network and Mod Manager screenshots show v1.9.0. The graphics and interface settings screenshots show v1.8.0. All were taken in an isolated profile with FX off and network access disabled. Memory and swap cover the entire Mac.

### Install or update

1. Use an Apple Silicon Mac with macOS 14 or later. Install [FX Steam Launcher] 1.14.0 or later and install your licensed copy of HELLDIVERS 2 in Steam inside FX.
2. Open the DMG and drag HELLDIVERS 2 FX Launcher to Applications. With Stable already installed, open **Settings → Software Update** to check for an update.
3. Select your FX installation in the Dashboard and click **Launch HELLDIVERS 2**. Use **Check Environment** to verify or repair the setup without starting the game. Enter credentials in Settings if automatic authentication cannot complete.

Upgrading from v1.6.5 requires one full download. Starting with v1.6.6, verified local components can be reused. When upgrading from v1.8.2 to v1.9.0, the updater downloads only the 45.6 MiB Core package if RF-FEX and Proton-JE pass verification.

Compare the downloaded DMG with the published SHA-256. The App uses ad-hoc signing. If macOS blocks the verified download, use **System Settings → Privacy & Security → Open Anyway**. [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt)

### Compatibility and known issues

Bridge transitions can still pause. One DX12 launch exited early. The retry reached the ship. If that happens, switch to DirectX 11. The official screen rate can include generated frames. It does not measure input latency. [Compatibility notes](docs/COMPATIBILITY.md)

To roll back, restore any Mac IPv6 settings you changed in v1.9.0 and cancel pending mod installations before replacing the app. Quit the game before changing installed mods. Restore adopted files and disable or uninstall the remaining managed mods before closing FX and the launcher. Replace the app with the [v1.8.2 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.2). Keep your settings, game data and backups. Replacing the app alone does not undo changes inside the VM.

If a custom `umask 077` changes permissions while macOS extracts an update, verification stops before the installed app is replaced. Use the [latest DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) in this case.

### Changelog

<!-- stable-build:start -->
Build `2027010202` · [Release commit `9bc8936`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/9bc893620058e4a994188cd43f5de6a9181d15e2)
<!-- stable-build:end -->

[Release notes](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [Full changelog](CHANGELOG.md)

### Beta channel and project links

Beta installs alongside Stable with separate settings, credentials and updates. [Beta.17](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.17) uses the same graphics and compatibility code as v1.6.5. [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) remains available for rollback.

Maintained by LSJOP. Launcher artwork by **MOTR7**, used with permission. Game names and marks belong to their owners. [Third-party notices](THIRD_PARTY_NOTICES.md) · [Documentation](docs/README.md) · [Feedback](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

## 简体中文

绝地潜兵 2 FX 启动器是面向 Apple Silicon Mac 的第三方社区启动器，通过 FX Steam Launcher 启动《绝地潜兵 2》。

### v1.9.0 的网络诊断

打开「总览 → 网络」，可分别查看游戏服务、Steam 和 UDP 状态。详细诊断提供网络环境识别、NAT 映射、P2P 联机线索和地区测速。游戏期间暂停主动探测，可手动标记掉线，赛后回看最近 8 场的异常时间线。服务探测延迟不能代表队友延迟。

[网络与 IPv6 说明](docs/STEAMOS_NETWORK_SETTINGS.md)介绍了时间线、本机 FX Network Center 文件的可选接入方式和 Mac 的 IPv6 设置恢复。无需 NAS 也能独立使用。FX 继续使用标准网络后端。

![总览中的网络状态、游戏服务、Steam 和 UDP 分项](docs/images/zh-CN/v1.9.0/network.jpg)

[详细网络诊断](docs/images/zh-CN/v1.9.0/diagnostics.jpg) · [异常时间线](docs/images/zh-CN/v1.9.0/timeline.jpg)

截图时已关闭网络访问，因此卡片显示「证据不足」。

### v1.9.0 的 MOD 管理

按 **⌘3** 打开「MOD 管理」。即使 FX 已关闭，也可看上次同步的安装列表、查看兼容记录、收藏和下载。连接原来的 FX 并退出游戏后，才能更改游戏文件。所有 MOD 和前置组件默认不安装、不启用。

点击「安装」会优先复用校验通过的安装包。在「本地导入 → 下载缓存」可定位 Finder 中的文件、安装、重试或删除缓存。安装请求会等待 FX 连接和游戏退出，可随时取消。未验证版本或包含多种方案的包需要在卡片内确认。请以已安装列表为准，单独下载不会安装。

**FX 官方**仅指 FX Launcher 团队自主开发维护，不代表游戏官方认证。唯一的自研 MOD [FX Performance HUD](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/mod-performance-hud-v1.3.0) 已发布 [1.3.0 独立版](native-app/Mods/performance-hud/README.md)，仅供 FX 1.15.1 手动排障和高级备用。「精选推荐」和「FX 官方」均可查看该卡片。受管安装暂未开放，仍需验证随游戏启停、全屏连续性和战斗避让。Session Clock、Supply HUD、HUD Kit 和 Reminder 为第三方 MOD，原安装和验证记录保留。[来源和授权](THIRD_PARTY_NOTICES.md#mod-catalog)确认前暂停分发。

![精选 MOD、搜索、排序、来源筛选和 MOD 网站入口](docs/images/zh-CN/v1.9.0/mods.jpg)

[FX 官方筛选](docs/images/zh-CN/v1.9.0/official.jpg) · [已安装](docs/images/zh-CN/v1.9.0/installed.jpg) · [本地导入](docs/images/zh-CN/v1.9.0/import.jpg)

1. **找 MOD**。打开「精选 MOD」，切换精选推荐、热门 MOD 或最新 MOD，再按平台筛选、搜索或排序。可按装备名称或型号搜索，每页显示 12、24 或 48 项。展开卡片即可查看预览、依赖和验证记录。[HD2 Ping Overlay](https://www.nexusmods.com/helldivers2/mods/17434) 请从作者处下载。点击「MOD 网站」可在浏览器中打开 [Nexus Mods](https://www.nexusmods.com/helldivers2/mods/top?offset=-1)、[GameBanana](https://gamebanana.com/mods/games/20276)、[GitHub](https://github.com/search?q=%22Helldivers+2%22+HUD+archived%3Afalse&type=repositories) 或 [Modding Wiki](https://boxofbiscuits97.github.io/HD2-Modding-Wiki/user/overview.html)。
2. **预览并安装**。符合条件的 GameBanana 和 GitHub 文件可在启动器内下载。其他资源请前往作者页面。在「本地导入」拖入或多选压缩包、文件夹、补丁及配套文件。离线也能预览。核对本地匹配结果及替换对象，遇到互斥方案时选定一项，检查依赖和冲突，再勾选要安装的 MOD。退出游戏，启动并连接 FX 后批量安装。已安装的相同文件会跳过，失败项可单独重试。缺少 [MDL3 或 HD2 Data Hub](https://github.com/Zer0TheObserver/MDL3-preview/releases/tag/A8FQ) 时可按需下载并校验，也可导入作者原版 ZIP。首次配置 MDL3 后，请完全退出游戏再启动一次。
3. **管理与卸载**。在「已安装」筛选「有更新」的 MOD，逐个或批量更新，忽略指定版本，或回滚到保留的版本。通过「更多操作」分享不含 MOD 文件的配置方案或查看存储空间。「原版模式」可一键停用全部受管 MOD。已有手动安装在你明确接管前保持只读。

目录在首次打开后按 12 小时周期检查，手动刷新间隔 60 秒，游戏期间暂停。自动安装兼容更新默认关闭，可在「更多操作」开启，游戏运行时不会替换文件。平台下载量和本机下载次数分开显示。本机历史与实测记录保存在 Mac 上。详见[下载范围、配置分享与恢复说明](docs/reports/v1.7.0-mod-manager.md#mod-library-v181)。

**第三方 MOD 可能导致游戏崩溃或账号封禁，请仅安装可信来源的文件。** 此前的游戏实测对应构建 27243501。v1.9.0 开发期间，我们在隔离的 FX 环境中用已缓存的真实资源包验证了排队安装和卸载，未启动游戏。游戏更新后请重新检查兼容性。仅支持可识别的资源补丁及通过校验的指定版本插件。详见[精选清单、安装演示与恢复说明](docs/reports/v1.7.0-mod-manager.md)。

### 图形模式与插帧

默认的 **DirectX 11** 使用 DXMT 和 Proton-FX Compatible。流畅优先（1080p）、画质均衡（1440p）和画质优先（2160p）均使用原生 100% 并关闭超分。前两档请求 FX 官方 MetalFX 2×，画质优先显示原帧。也可自定义游戏分辨率和渲染比例。下次启动 DX11 时应用修改，保留 FX 桌面、Steam 及其他画质设置。

DXMT 超分作用于游戏画面，FX 显示设置作用于 Guest 桌面。因叠加后帧间隔不均，超分与插帧暂时只能单独使用。使用 macOS 26 或更高版本且 Mac 支持插帧时，可在启动 FX 前设定 2×。如果 FX 已打开，请在 FX 的「设置 → 游戏 → HELLDIVERS 2」中调整。单游戏设置优先，关闭后恢复原帧。

**DirectX 12** 自动选择原版 Proton-JE。切换图形模式可能重启 FX。DX12 下不提供 DX11 显示预设及 DXMT 超分。「游戏表现」保留上次核实的 FX 快照，缺少数据时可能显示未获取。

### 日常使用

- 首次打开可跟随引导熟悉常用功能，也可跳过。完成引导不会启动 FX 或游戏。升级后可离线查看本版变化。
- 「检查环境」会列出需要处理的问题。涉及文件或设置的修复可先查看，再确认。启动异常时也可打开「MOD 管理」排查。
- **一键启动**。首次运行自动配置支持的环境，发现可验证的问题时按需修复，环境就绪后快速启动。FX 重新连接时，启动器可在核对原镜像后继续原任务。
- 如需语音输入，请在 macOS 提示时允许启动器使用麦克风，并保留你选择的输入设备。
- 在「设置」的「界面设置」中切换语言和外观，预览默认的**湮灭之翼**或超级地球，调整边框流光及 Vortex 粒子，试听三套音效、调整音量或静音。
- **总览**集中管理启动与环境检查，左右详情可以独立切换并记住各自的选择。
- **FX 官方帧率记录**可能在退出游戏一两分钟后才出现。无法确认记录归属时，启动器保留上次有效结果。界面跟随 macOS 语言偏好，支持十种语言。

### 启动器总览

![总览中的游戏分辨率、渲染比例和 MetalFX 选项](docs/images/zh-CN/v1.8.0/graphics.jpg)

![界面设置中的语言、外观、主题预览和动态视觉效果](docs/images/zh-CN/v1.8.0/settings.jpg)

网络和 MOD 管理截图来自 v1.9.0，图形设置和界面设置截图来自 v1.8.0。均在隔离环境中拍摄，FX 未运行，网络访问已关闭。内存和交换空间显示整台 Mac 的用量。

### 安装或更新

1. 使用运行 macOS 14 或更新系统的 Apple Silicon Mac。安装 [FX Steam Launcher] 1.14.0 或更新版本，并在 FX 内的 Steam 安装正版《绝地潜兵 2》。
2. 打开 DMG，将绝地潜兵 2 FX 启动器拖入「应用程序」。已安装 Stable 的用户可在「设置 → 软件更新」检查更新。
3. 在总览选择 FX 实例，点击「启动 HELLDIVERS 2」。「检查环境」可在游戏未运行时验证或修复环境。无法自动认证时，可在设置中输入凭据。

从 v1.6.5 升级需要一次完整下载。v1.6.6 起可复用本机已验证的组件。从 v1.8.2 升级至 v1.9.0 时，若 RF-FEX 和 Proton-JE 均通过校验，只需下载 45.6 MiB 的 Core 增量包。

下载后请核对 DMG 的 SHA-256。App 使用临时签名（ad-hoc）。如果 macOS 拦截了已核验的下载，可在「系统设置 → 隐私与安全性 → 仍要打开」继续。 [SHA256SUMS.txt](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest/download/SHA256SUMS.txt)

### 兼容性与已知问题

舰桥转场仍可能停顿。一次 DX12 启动提前退出，重试后进入舰桥。如遇此问题可切回 DirectX 11。FX 记录的屏幕帧率可包含生成帧，不能据此推断操作输入延迟。[兼容性说明](docs/COMPATIBILITY.md)

如需回滚，请先退出游戏。如在 v1.9.0 更改过 Mac 的 IPv6 设置，可在替换应用前恢复。取消待安装任务，交还已接管的文件，再停用或卸载其余受管 MOD。退出 FX 和启动器后，使用 [v1.8.2 完整 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.2) 替换应用。保留用户设置、游戏数据和备份。替换启动器本身不会撤销虚拟机内已完成的更改。

使用自定义 `umask 077` 时，macOS 解压更新包可能改变文件权限。校验会在替换应用前停止。遇到此情况，请用[最新正式版 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) 更新。

### 更新日志

[查看正式构建号及发布提交](#changelog)

[发布说明](https://github.com/LSJOP/helldivers2-fx-launcher/releases/latest) · [完整更新日志](CHANGELOG.zh-CN.md)

### Beta 通道与项目链接

Beta 与 Stable 可同时安装，设置、凭据和更新相互独立。[Beta.17](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.17) 与 v1.6.5 使用相同的图形及兼容功能源码，保留 [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) 供回滚。

项目由 LSJOP 维护。启动器美术由 **MOTR7** 提供并授权使用。游戏名称与标志归权利人所有。 [第三方许可](THIRD_PARTY_NOTICES.md) · [文档](docs/README.md) · [问题反馈](https://github.com/LSJOP/helldivers2-fx-launcher/issues/new/choose)

[FX Steam Launcher]: https://github.com/fxgl/steamac/releases
