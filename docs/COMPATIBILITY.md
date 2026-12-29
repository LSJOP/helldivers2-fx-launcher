# FX、Proton 与 HELLDIVERS 2 兼容性档案

<a id="metalfx163"></a>

## v1.6.3 Stable · MetalFX 2×

当前验证范围为支持 MetalFX 帧插值的 Apple Silicon、macOS 26 或更高、FX 1.12.1、1920 × 1080 和 DX11/DXMT。选用性能优先后，启动器在启动时核对原厂 WMTR、实际磁盘、所选兼容工具和 Guest 组件，必要时准备内置 Compatible 并重启 FX。只有已验证的前台游戏窗口才能开始生成，失去目标时回退原帧。启动时未准备插帧组件的会话需下一次启动才能使用。普通 JE 和独立 Compatible 路径保留。

关闭插帧保留当前兼容工具。需要回滚启动器时，先关闭插帧并退出游戏，按需切回先前的工具，再用 [v1.6.2 完整 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.2) 覆盖正式版应用。不要删除应用数据、游戏存档或磁盘。

本档是 Dot 与 Codex 共用的技术入口，不是支持白名单。组件完整摘要与来源见[组件清单](environment/ENVIRONMENT_COMPONENT_MANIFEST.md)；[运行时 profile](architecture/NATIVE_ENVIRONMENT_PROFILE_MATRIX.md)描述部署策略，不能代替兼容验收。[成功环境](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)和[原始验收](README.md#历史报告)保持原样；[性能](GAME_PERFORMANCE.md)及[已知问题](acceptance/KNOWN_ISSUES.md)各自记录实测和故障。记录时钟以测试记录为准，来源日期不是验证日期。

## v1.6.1 Stable 候选兼容状态

FX 1.10.1 原盘、游戏 01.008.001（19724）在构建 2026121013 上通过 Thin JE v1.0.0／DX11 冷、热启动、舰桥移动、菜单及游戏内正常退出。新版优先按已验证能力选择 Thin JE，较旧 FX 继续保留 Legacy JE。基础 JE／DX12 仍可用，沿用其历史实机记录。舰桥转场仍有停顿，早期运行偶发长时间无响应。独立 Proton-FX 继续使用签名、ABI 和图形层匹配保护。见[开发状态](DEVELOPMENT_STATUS.md#v161--devcore-集成与候选验收)。

## Beta.5 兼容边界

原盘 FX 1.10.1／Thin JE v1.0.0／DX11 路线保留，基准实际到舰桥并完成移动和菜单响应。本专项没有换装 Wine、DXMT、WineMetal、WMTR、FEX 或 Runtime 4；其他 FX/JE/DX12 路线复用已有证据，不算本轮实测。没有经当前实际制品和实机对照证实的缓存参数、帧数上限或异步编译设置进入默认配置。

原版 Beta.4 和修订 Beta.5 均已复现此路径上的持续停止呈现；不要把阶段性到舰桥画面当作当前可保证兼容。历史 DX12 样本不代替当前同条件对照。

## 工具、独立版本与回滚

| 显示名称 | 内部 Steam ID | 技术路线 |
|---|---|---|
| Proton-JE DXMT v1.0.0 | `steamac-dxmt-hd2fx-je` | Thin JE。由启动器以可信已安装基础 JE、FX 签名运行层及实际 Thin 构建能力生成；不是 FX 厂商的官方专用工具。 |
| Proton-JE DXMT Legacy v1.0.0 | `proton-je-11.0-20261014-3-dxmt-local` | Legacy JE。历史可验证的独立 DXMT 工具与 Prefix；只对能证明旧适配能力与布局的 FX 使用。 |
| 原名称不变（基础 Proton-JE） | `proton-je-11.0-20261014-3` | Steam 选择基础 JE，走 Vulkan/VKD3D；保留原 DX12 Prefix。 |
| 原名称不变（Proton-FX Compatible） | `proton-fx-compatible-reclaim` | [独立 Proton-FX](https://github.com/LSJOP/Proton-FX/releases) 制品与签名、独立 Prefix 与回滚；不等于 Thin JE 或 Legacy。 |

前两个名称是 Beta.3 的**新版本管理基线**，不是历史发布或改名后验收声明。统一版本定义和显示名生成位于 [Guest worker 的 MANAGED_JE_SERIES](../native-app/Resources/graphics-mode-guest.txt)。已安装受管工具仅在证明归属标记、原名称及安装布局一致后，事务更新登记文件的显示字段；修改前后核对 Steam 映射、回读字段并可恢复原字节。未知、外部或不符合契约的工具保留，早期检查点尚未实装；后续原盘结果见下节。两个 JE 路线分别使用语义化版本；PATCH 是兼容补丁，MINOR 是 FX 图形层、基础 Proton 或组件适配更新，MAJOR 是不兼容变更或重大架构调整。仅工具实现、实际有效载荷或有效组件组合变化才递增；纯启动器 UI、FX/GAME 版本数字变化不递增，但需对照组件变更并追加实测。相同工具版本的不同 FX/Game Build ID 不覆盖既有记录；不同组件组合不得静默用相同标签。保留可恢复制品、旧名称与版本的可追溯记录、迁移条件和回读过的回滚结果。基础 Proton、FX 官方工具和 Proton-FX 的发布与命名归各自来源。

启动器仍只有 JE/FX 和 DX11/DX12，不显示内部路线。DX11 先核查选中的签名 FX、物理镜像、Guest 启动周期和真实图形层/工具构建能力，再优先可信 Thin、其后有验证证据才用 Legacy；未知时保留现有配置，给出原因。DX12 目标为基础 JE。显式切到 JE/DX12 的 restore_je_stock 与故障恢复 restore 分开：前者核查已有基础 JE 并仅提交目标游戏的映射；后者在身份和原值匹配后仍恢复精确旧映射。旧历史曾在 Vulkan 下出现 Legacy 注册 ID，不能把该 ID 当作已加载 DXMT。新显式切换路径有夹具及下述原盘实机证据。对于 Proton-FX，先核验独立发布的签名清单、实际层兼容及组件。无论何种路线，选择、待应用、已配置、已观测渲染和达到舰桥都分别记录。检查环境不代表游戏通过；普通启动不重写 Steam 映射、不重放已回滚事务、不偷偷选另一套 Proton 或图形 API。

部署和更新通过现有事务维护受管 Steam AppID 553850 映射、允许的启动参数和 Prefix。先核对并备份必要字段，写入互斥，确认加载实例及原始镜像身份、Guest/用户会话与 Steam 就绪，提交后读回；故障只恢复有身份和原值证明的准备阶段。保留原游戏文件、旧工具、休眠 Prefix、用户存档、无关 Steam 项目和可用资源。重命名不得导致重装组件、迁移 Prefix 或改内部 ID。

## FX 厂商官方 SteamMac DXMT（独立对照路线）

| 路线 | Steam 显示名 / 内部 ID | 基础及归属 |
|---|---|---|
| FX x86-64 | SteamMac DXMT (x86-64) / `steamac_dxmt_x86_64`（目录 `steamac-dxmt-x86-64`） | FX 发布与生成的 Thin 工具，基础为 Valve Proton 10.0（`proton_10`，Steam AppID 3658110）；x86-64 Wine/DXMT 经 FEX，WineMetal 客户端连接 FX 的 WMTR/宿主 Metal。不是 Valve 发布的 DXMT，也不是本项目 JE。 |
| FX ARM64EC（非本轮对照） | SteamMac DXMT (ARM64EC) / `steamac_dxmt_arm64ec` | FX 工具基于 Valve Proton 11.0 (ARM64)，Wine 与 DXMT 原生运行，FEX 翻译游戏；不要把它当 x86-64。 |

[FX v1.10.0 发布说明](https://github.com/fxgl/steamac/releases/tag/v1.10.0)引入基于 Proton 10.0 的 x86-64 独立工具；[v1.10.1](https://github.com/fxgl/steamac/releases/tag/v1.10.1)记录《死亡之门》触发的 DXMT 退出挂起修复，不代表本游戏与这条路径已验收。[固定版本构建器](https://github.com/fxgl/steamac/blob/v1.10.1/guest/layer/usr/lib/steamac/steam-dxmt-tool#L7-L32)从现有 Valve Proton 做链接树，在独立工具目录放入 FX 提供的 DXMT/WineMetal，不在原地修改 Valve Proton。Guest 层与工具必须实际满足完整性及能力约束；仅凭版本、安装、名字或选中“DXMT”不算实际加载。[固定版本映射器](https://github.com/fxgl/steamac/blob/v1.10.1/guest/layer/usr/lib/steamac/steam-compat-default#L2-L16)会优先 ARM64EC，随后才考虑 x86-64；如需下载 Valve Proton 10.0，最初以基础工具运行的是 DXVK，不计官方 DXMT。测前读实际映射，测中回读 Proton/DXMT/WineMetal/FEX，不由工具名推断。

Valve Proton 10.0 能重建其他版本的 Prefix，单独恢复 Steam 映射不等于恢复 Prefix。让原 JE Prefix 保持原位或在明确授权的目标范围内安全隔离，只允许必要的游戏兼容数据；核对每游戏映射、LaunchOptions、原 Prefix 与用户存档，归还可用 JE+DX11。不能证明可逆则不做破坏性试验。不修改官方 Proton、图形载荷或 FEX，不新增 UI 或默认选择。原盘官方实跑：Steam 与进程实认 `steamac_dxmt_x86_64`、Proton `10.0-4b`、Wine 10.0、FEX + Runtime 3.0；EAC 下载请求 HTTP 200，Wine 模块映射后报 210 / `Unexpected error. (#1)`，未进游戏主进程，不能测舰桥性能。未绕过反作弊，已恢复原 JE Prefix、映射、启动参数及配置。见[本轮性能档案](GAME_PERFORMANCE.md#beta3-再测--fx-1101游戏-build-26926980)。

## Beta.4 原盘性能回归（本地 2026121007）

没有改变图形路由、Proton/FEX/DXMT、选盘或设置。沿用原 FX 1.10.1、镜像和 Steam Build 26926980，实际运行时 Thin JE v1.0.0 的内部工具 ID、D3D11/DXGI/WineMetal 和 Guest surface 1816×1022 已核对。完成可玩舰桥及正常菜单退出（Steam 包装器 0），没有重新测 Proton-FX、厂商 DXMT 或基础 JE/DX12。详见[本地性能档案](GAME_PERFORMANCE.md)。

## 当前原盘复验：`8d440e3` / `2026121002`

实际 Steam Build 26926980，仍用 M4 Pro、原 FX 1.10.1 及原镜像。两个 Steam 显示名 Thin/Legacy v1.0.0 已实装核对，双锁改名保留 ID、路径、映射、LaunchOptions 和 Prefix inode；无部署、无重启。显式基础 JE/DX12 证实 stock ID、Vulkan/Venus、VKD3D 3.1.0 与 D3D12；舰桥移动、菜单、游戏内正常长按退出、包装器退出 0、控件恢复。旧别名停滞不是新路径结果。Thin JE/DX11 首轮渲染后冻结并定向清理；同一构建稀疏 HUD 复测通过移动、菜单、游戏内正常退出（包装器 0）及控件恢复。原盘 stock ↔ Thin 切换保留 Prefix；冻结未重现，原因未证实。最终原 FX 保持已验证的 JE/DX11 空闲。Proton-FX v0.3.2 的层不匹配仍拦截，不重复已知失败。数据见[舰桥档案](GAME_PERFORMANCE.md)。

## Proton-JE 实测矩阵

“历史通过”只适用于证据所列源、硬件及镜像；“部分”不是兼容承诺。未测和已知失败分开。

| FX | DX11 | DX12 / Vulkan | 证据及范围 |
|---|---|---|---|
| 1.9.4 | 未证实 | 基础 JE，历史冷启动、移动及多人记录 | [原环境基准](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)，历史记录非本轮复验。 |
| 1.9.9 | 未证实 | 初期未配置/安装实验；另有独立母本部署、单人、联机历史成功 | [未配置对照](environment/FEX_ENVIRONMENT_COMPARISON_FX199_VS_FX1912.md)、[v1.0.8 首配验收](testing/FX199_FRESH_USER_BASELINE.md)；不能将另一张盘的组件指纹混用。 |
| 1.9.12 | 未证实 | 基础 JE + Vulkan 历史会话；本次归档只读、不等于重跑 | [1.9.12 原始归档](environment/FEX_SUCCESS_ENVIRONMENT_REPORT_FX1912_20261115.md)。 |
| 1.9.15 | Legacy 独立工具 + DXMT，历史舰桥、移动/菜单 | 基础 JE + VKD3D/Venus/KosmicKrisp，历史同盘恢复后进入舰桥 | [基准和 v1.1.0](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md#dx11--dxmt-已验证成功环境--2026-11-28)；M4 Pro 24 GB、SteamOS 0.4.5、游戏 Build 26568081，条件和摘要见原文。 |
| 1.9.16 | 发布说明证实音频行为变化；本项目完整游戏未证实 | 未证实 | [上游 1.9.16](https://github.com/fxgl/steamac/releases/tag/v1.9.16)；不借用 1.9.17 验收。 |
| 1.9.17 | Legacy 历史实机进入舰桥、W/Esc、冷启动，游戏音频独立有证据 | 基础 JE 为历史路线；不能依据恢复/映射或 upstream 查询池修复认定本组合完整接受 | [v1.2.0 基准](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)、[图形组件来源](environment/ENVIRONMENT_COMPONENT_MANIFEST.md#v120-兼容组件审计)。GE-Proton 的预图形异常是另一组合。 |
| 1.10.1 历史隔离盘 | Thin JE：舰桥、移动/菜单、正常退出与双向切换历史通过 | Proton-JE/Vulkan：同隔离盘舰桥、移动/菜单及正常退出历史通过 | [Beta.5 后续实机](reports/v1.6.0-beta.5-AUDIT.md#m4-pro-follow-up-isolate-the-dormant-dx11-prefix-without-altering-it)、[Beta.8](reports/v1.6.0-beta.8-AUDIT.md)；Beta.5 后续源码包括 `17986be`，不是本轮原盘。 |
| 1.10.1 当前原盘 | Thin JE v1.0.0，实认 DXMT、D3D11 FL12.1 与 WineMetal；默认 12 GiB 与 10 GiB 都可舰桥互动、移动、打开菜单、正常退出。8 GiB 进入舰桥但随后呈现停滞，未通过退出。 | 基础 JE 实认 stock ID、Vulkan/Venus、VKD3D 3.1.0，完成移动、菜单、正常退出；旧注册别名过场停滞仅保留为历史。 | M4 Pro 24 GiB、原 FX/原盘、Build 26926980；2026121002 的 DX12 证据、12 GiB 原始采样和 2026121006 后续复验见[舰桥档案](GAME_PERFORMANCE.md)。 |
| 后续版本 | 按实际能力核查 | 按实际兼容性核查 | 不按版本数字直接套用结论；未知不是失败，也不是自动批准写入。 |

## Proton-FX 实测矩阵（独立）

| FX 与范围 | Proton-FX | 状态与证据 |
|---|---|---|
| 1.9.15 | 未证实 | 不从 Legacy JE 的历史通过类推。 |
| 1.9.17/早期 DEV | 具体 FX/制品组合待核 | [v1.4.0 DEV](DEVELOPMENT_STATUS.md#v140-stable--2026-12-04)确认 Compatible v0.3.1 官方 Steam 舰桥、真实 D3D11/WineMetal、正常关闭与 JE 恢复；该段没有足以固定 FX 版本的证据，不将它直接计作 FX 1.9.17。 |
| 1.10.1 历史隔离盘 | v0.3.0 | Steam 发现进程且加载 DXMT，舰桥前游戏报错；[Beta.5](reports/v1.6.0-beta.5-AUDIT.md)与[独立交接](handoff/proton-fx-beta7.md)，无确定调用点。 |
| 1.10.1 历史隔离盘与当前原盘 | v0.3.2 | 官方签名组件契约与实际层三项不符（`dxgi.dll`、`winemetal.dll`、`winemetal.so`）。历史安装先例安全拒绝；当前原盘已装工具的复测产生舰桥前崩溃，随后 `5095f76` 在同层只读验证拦截，不重放游戏。摘要解释**兼容校验拒绝**，不单凭摘要认定游戏的栈级崩溃点。[官方清单](https://github.com/LSJOP/Proton-FX/blob/v0.3.2/manifests/compatible.json)、[Issue #2](https://github.com/LSJOP/Proton-FX/issues/2)。 |

## 运行架构与证据维护

- 宿主 ARM64 FX/Metal/WMTR 负责虚拟机、呈现和资源；Guest AArch64 SteamOS/Steam/Gamescope/PipeWire 持有游戏、数据与 Steam Runtime；AArch64 FEX 执行 x86_64 游戏/EAC、Proton/Wine 与相关 DXMT/WineMetal 用户态组件。DX11 经 DXMT/WineMetal/WMTR 呈现到宿主 Metal；DX12 经 VKD3D-Proton、Vulkan/Venus 与实际 FX 宿主驱动。DXVK 是不同的 D3D 路径，不据此替换 FX 图形层。相关源码基线见[组件清单](environment/ENVIRONMENT_COMPONENT_MANIFEST.md)和[历史成功环境](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)。
- Steam 管理 x86 Runtime 4（AppID 4183110，历史基准 Build 26116036）；保留 ARM64 Runtime 4185400。Steam、FEX/RF/RootFS、Runtime、Proton、DXMT、WineMetal、DXVK/Vulkan 等记录观测版本、加载位置角色及完整 SHA-256 与制品来源。不得把历史值、缺失值或另一张盘的配置伪填为当前，私有绝对路径及原始日志不进入仓库。
- 授权先绑定实际 FX 程序、实例、物理镜像、SSH 回环监听和 Guest/账号/启动周期，再复用同目标保存凭据；按[产品要求](../PRODUCT_REQUIREMENTS.md)独立核验 SSH/sudo，保留重认证条件和切换/回滚保护。FX 已运行、SSH 可达、SteamOS 会话就绪、Steam 登录及游戏派发、进程渲染、可玩是独立状态。游戏阶段按已确认的进程生命周期暂停维护与装饰动效，不以连断线或窗口状态假定退出。
- IPv4/UDP 与 STUN 仅诊断网络出口和质量，不证明实际多人；仅在原用户授权、代理/TUN 状态和测试模式已记录时复用多人证据。[网络审计](audits/HOST_NETWORK_AND_MULTIPLAYER_AUDIT_20261130.zh-CN.md)区分实际联机、历史代理配置与环境指标。本轮不测多人。音频按进程绑定、真实输入/输出与实际联机语音分别记录。
- 每个记录追加：路线及独立版本、内部 ID、基础 Proton 归档及补丁、实际 FX 签名/能力与图形组件指纹、SteamOS/Steam/FEX/Runtime、游戏 Build ID、映射/参数/Prefix 关系、硬件/日期/原盘或隔离盘、启动/呈现/移动/菜单/正常退出、[性能条件与样本](GAME_PERFORMANCE.md)、源码/构建/CI/日志证据、恢复规则与已知限制。签名版本、Build ID、文件组合或运行环境变动时增量记录，禁止覆盖别的组合或混用历史通过、当前通过、部分、未验、已知不兼容、弃用状态。Proton-FX 底层档案只引用上游，不复制维护。
