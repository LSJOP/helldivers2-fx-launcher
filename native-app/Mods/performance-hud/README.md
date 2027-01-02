# FX Performance HUD

## 1.3.1 · 受管候选 / Managed candidate

供 FX Launcher v1.8.2 及更高版本通过 MOD 管理发现、安装、启用和配置。受管包使用会话绑定的 `run` 接口，启用后随游戏启停。仅在正式目录提供兼容版本时开放安装，当前等待受管实机及战斗验证。此前手动版只供排障和高级备用，请勿同时运行两个版本。

Designed for MOD Manager in FX Launcher v1.8.2 or later. When enabled, the managed host follows the game through the session-bound `run` interface. Installation requires a compatible release in the official catalog. Managed gameplay and combat checks are pending. The older manual build is for troubleshooting and advanced use only. Do not run both versions together.

## 1.3.0 · 手动备用 / Standalone fallback

[下载独立版 / Download](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/mod-performance-hud-v1.3.0)

Apple Silicon · macOS 14+ · FX 1.15.1 · HELLDIVERS 2 Build 27243501

### 简体中文

这是手动运行的 Mac 进程外 HUD。无需 MDL3，启动器 v1.8.2 不会自动安装它。仅识别当前用户已打开的官方 FX 1.15.1 窗口和之后产生的游戏事件。窗口身份不明确时拒绝启动。不会启动 FX、修改游戏文件或操作反作弊。

1. 从上面链接下载 `fx.performance.hud-1.3.0.bin` 到下载文件夹。按下方命令核对摘要并安装。该可执行文件采用本地 ad hoc 签名，未经 Apple 公证。遇到系统拦截时请停止，勿关闭系统安全保护。
2. 打开 FX 并保持一个主窗口可见。在启动游戏**之前**执行下方 `watch` 命令，保留终端，在 180 秒内正常启动游戏。游戏启动后将其保持在前台。每轮游戏重复此步骤。需要停止时在终端按 Control+C。
3. Control+Option+H 显隐，Control+Option+J 在极简、标准、详细间切换，Control+Option+K 切换舰桥和任务布局。菜单、聊天或地图触发隐藏后可手动恢复。战斗时若有遮挡请立即隐藏。窗口识别、快捷键和 FX 面板读取受 macOS 隐私权限影响。
4. 数字表示游戏提交与实际总呈现帧率。MetalFX 的 2× 是目标倍率。数据缺失或过期显示未知。此前原型仅有舰桥实测，本独立入口、战斗避让和全屏连续性未完成实机验证。游戏 Build 为适配目标，独立入口不自动读取或验证游戏文件。第三方工具存在使用风险，不代表游戏官方认证。

### English

This is a manual macOS overlay for the FX version and target game build above. It needs no MDL3. Launcher v1.8.2 will not install it. The HUD observes a visible, signed FX window and new game events only. It cannot start FX, modify game files or control anti-cheat.

1. Download `fx.performance.hud-1.3.0.bin` to Downloads and verify it as shown below. This executable is ad hoc signed and not notarized. If blocked by macOS, stop and leave security protections on.
2. Open FX with one main window visible. Run `watch` **before** starting the game. Keep Terminal open, launch the game normally within 180 seconds and bring it to the front. Repeat for each session. Control+C stops the HUD.
3. Control+Option+H toggles visibility, J cycles modes and K switches between ship and mission layouts with the same modifiers. Restore the HUD manually after a menu, map or chat. Hide it if it obscures game information. macOS privacy permissions may limit window detection, panel access and hotkeys.
4. The HUD distinguishes submitted and presented frames. MetalFX 2× is a target. Expired readings show as unknown. Bridge observations apply to the earlier prototype. The standalone entry, combat clearance and continuous fullscreen readings have not been verified in game. The build is a target. The HUD does not inspect game files or certify compatibility.

### 安装与运行 / Install and run

先执行第一组命令，核对发布页公示的 SHA-256，摘要不一致时停止。Run the first block and compare the SHA-256 with the release page. Stop if it differs.

```sh
cd "$HOME/Downloads" && shasum -a 256 fx.performance.hud-1.3.0.bin
```

核对通过后执行一次。Run once after verification.

```sh
HUD="$HOME/Library/Application Support/FX Performance HUD/versions/1.3.0/FXPerformanceHUD"
mkdir -p "$(dirname "$HUD")" &&
    test ! -e "$HUD" && test ! -L "$HUD" &&
    install -m 700 "$HOME/Downloads/fx.performance.hud-1.3.0.bin" "$HUD" &&
    "$HUD" --version
```

每次启动游戏前执行。Run before each game.

```sh
"$HOME/Library/Application Support/FX Performance HUD/versions/1.3.0/FXPerformanceHUD" watch
```

退出后可将 `watch` 换成 `config reset` 恢复默认值，或用 `config standard opacity=0.25` 调整。卸载时仅移除上述版本目录内的可执行文件。设置在同一独立目录的 `Settings/performance.json`，可留作恢复。

After exiting, replace `watch` with `config reset` to restore defaults or `config standard opacity=0.25` to adjust settings. To uninstall, remove just that version’s executable. Keep `Settings/performance.json` for later use.

## 构建和离线检查

在 Apple Silicon Mac 上使用 Swift 6 和 macOS SDK。从本目录运行以下命令。

```sh
out=$(mktemp -d)
./build.sh "$out/FXPerformanceHUD" --standalone
./checks.sh "$out/FXPerformanceHUD"
```

产物是一个 arm64 可执行文件。ad hoc 签名用于检查本机代码完整性。发布者身份和摘要由启动器已有的可信更新机制校验。检查使用临时目录、合成日志和本机配置命令，不启动 FX 或游戏。

## 启动器受管协议 1（与独立包分开）

以下 `run` 协议供受管构建使用。1.3.0 独立发布包只提供 `watch`，不接受外部 PID、日志路径、图形模式声明或启动器安装指令。

- 安装位置为受管根下的 `versions/<VERSION>/FXPerformanceHUD`。单实例锁、退出标记和设置属于同一根的 `Settings/`。版本替换不迁移或覆盖 `Settings/performance.json`。
- `--version` 供部署前检查。安装后 `card` 返回完整对象，`card-apply` 从标准输入读取最多 8192 字节的完整设置。只允许 [Model.swift](Sources/Model.swift) 中协议 1 的字段。传入的对象不能指定路径、程序或命令。
- 宿主只接受已确认游戏会话的启动器父进程发起的 `run <workerPID> <windowID> <FX可执行文件> <FX日志> --session=<设备号>:<inode>:<启动前字节偏移> [--verified-dxmt]`。0 表示在该进程中匹配唯一前台游戏窗口。启动器负责验证发布方、映像和会话归属。宿主复核进程与文件身份，保留隔离根，拒绝重定向到其他日志。初次读取只建立生命周期，等待首次游戏焦点最多 45 秒。
- 启动器写入 `Settings/show` 用于恢复预防性隐藏，写入 `Settings/stop` 请求退出。更新、回滚或卸载前须核实游戏和宿主均已退出。Control + Option + H 显隐，J 轮换档位，K 切换舰桥与任务保护区。保护区手动选择，不能自动识别战况。
- 帧生成读数来自同一会话的新增 FX 事件或 FX 自有设置标签的变化。全屏的原生值变更通知仅提示提前重读，相同值不延长三秒时效。提交与实际总呈现各自取值。2× 代表目标倍率。无可靠读数时显示未知。窗口或空间切换后重新建立基线。

受管通道仍要求核心功能实测。独立发行不授予启动器安装、自动更新或实测兼容标记。
