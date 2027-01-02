# 绝地潜兵 2 FX 启动器接续开发交接

## v1.9.0 Stable · 2027010202

[2027-01-02T13:07:54Z](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.9.0) · [源码 9bc8936](https://github.com/LSJOP/helldivers2-fx-launcher/commit/9bc893620058e4a994188cd43f5de6a9181d15e2) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53298108681) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53301065159)

从包含 `9bc8936` 的远端 `dev/dot` 接续，保留尚未合入的本地网络研究历史。见[集成台账](DEVELOPMENT_TASKS.md#mods190)和[签名更新验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable190)。标准网络未切换后端。本次未验证真实对局、实体 NAS 或系统 IPv6 实写。HUD 保留 v1.3.0 手动版，受管 1.3.1 在完成随游戏启停、全屏连续性、战斗避让和正式客户端安装更新验证后再按独立流程评估上架。

## v1.8.1 Stable · 2027010102

[v1.8.1](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.1) 已发布。[源码 39eea34](https://github.com/LSJOP/helldivers2-fx-launcher/commit/39eea3447904d685052cb58a1ee462cee9524224) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53132494377) · [公开更新检查](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable181) · [本版台账](DEVELOPMENT_TASKS.md#mods181)。后续从包含以上成果的最新 `dev/dot` 接续。豆包独立维护目录，保留 v1.8.0 回退。自托管 WebP 上线后再补该项验证。

## v1.8.0 Stable · 2027010101

[v1.8.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.0) 已正式发布。[源码 c36cbeb](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c36cbebdcb47b3d70b598e9d1b213a5eeb76da4b) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53042660189) · [公开更新检查](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable180)。下一次开发从包含上述交付成果的最新 `dev/dot` 接续。目录独立维护，更新目录不需要重新打包。签名、回退资产和用户的实际游戏环境保持独立。

从[当前状态](DEVELOPMENT_STATUS.md)和[同版台账](DEVELOPMENT_TASKS.md#mods180)接续。访问游戏文件前须取得与当前镜像、游戏库匹配的新扫描结果。目录缺项、缓存清理和切换配置时保留[历史实测记录](reports/v1.7.0-mod-manager.md#mod-library-v180)。保留 v1.7.0 的[已验收视觉基准](visual-baselines/v1.7.0/manifest.json)，单独记录新版本实际窗口和授权调整区域。

## v1.7.0 Stable · 2026123172

从[正式源 45d4d3f](https://github.com/LSJOP/helldivers2-fx-launcher/commit/45d4d3f0135667db356a4442f1fdef2771b3419f)及[任务台账](DEVELOPMENT_TASKS.md#mods170)接续。保留[磁盘隔离](NATIVE_DEVELOPMENT.md#dev-disk-isolation)和既有更新信任根。正式构建完成共享前置和两项 HUD 部署，未启动游戏。游戏升级后先复核适配构建、作者版本、重分发条款和资源摘要。回退到 v1.6.6 前先交还接管文件并停用受管内容。见[正式包和已知限制](reports/v1.7.0-mod-manager.md#build170)。

启动器研发统一从含 [Beta.12](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.12)（`35c1019`）的最新 `dev/dot` 开始。按[最新状态](DEVELOPMENT_STATUS.md)和[任务台账](DEVELOPMENT_TASKS.md)接续。Beta 通用流程见 [BETA_DEVELOPMENT_RULES.md](../BETA_DEVELOPMENT_RULES.md)，统一组件交付见[专项交接](handoff/beta-metalfx-ui.md)。下文仅保留历史版本事实和当时的任务范围，不沿用旧版发布授权、分支安排或测试门槛。

## v1.6.6 Stable · 2026123104

[源码 699224c](https://github.com/LSJOP/helldivers2-fx-launcher/commit/699224c58c9cf61b5432aa7af1a149e2b7c3cfb5)。下次开发保持[正式产品名称与更新兼容](NATIVE_UPDATES.md#product-identity)。从[实机结果与限制](DEVELOPMENT_TASKS.md#stable166)接续，保留 [v1.6.5](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.5) 作为完整回退点。

## v1.6.4 Stable · 2026123001

见[当前状态](DEVELOPMENT_STATUS.md#fx-mic)及[更新核验](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable164)。保留 v1.6.3 完整回滚包。Beta.16 从含 [efeaac9](https://github.com/LSJOP/helldivers2-fx-launcher/commit/efeaac94cbf7d0c8e96ada9759cb0982f999980f) 的 `dev/dot` 继续。对[独立 DEV 启动问题](acceptance/KNOWN_ISSUES.md#dev-tool-choice)单独核对冷启动选择和 Steam 映射，保留磁盘身份及工具校验。

## v1.6.2 Stable · dev/core

以[当前状态](DEVELOPMENT_STATUS.md)和[台账](DEVELOPMENT_TASKS.md)为准。任何可启动 FX 的验证都遵守 [DEV 磁盘隔离](NATIVE_DEVELOPMENT.md#dev-disk-isolation)，不访问正式游玩磁盘。保留 v1.6.1 回滚及独立签名通道。Beta 的实验插帧不进入正式包。

已发布 [v1.6.2](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.2)（2026122905，[39d6cb7](https://github.com/LSJOP/helldivers2-fx-launcher/commit/39d6cb71c49f0fb3240870258e76a96971f22374)）。续作从最新 main 与 dev/core 对齐后的源码开始，不把文档提交当作制品源码。更新回归及 `umask 077` 限制见[组件验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable162)。实验性功能和后续验证移交 [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/blob/9328d0fbe043aca8026bfbf4da6ccf0233efa5db/docs/DEVELOPMENT_TASKS.md#beta16)。

## v1.6.1 · dev/core

继续使用现有 dev/core 工作目录。将 [Beta.5 精确标签](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.5) 从 [PR #24](https://github.com/LSJOP/helldivers2-fx-launcher/pull/24) 接入。按[当前开发状态](DEVELOPMENT_STATUS.md)核对云端候选与正式版门槛。先复用历史 DX12 和 Thin JE 最相关证据，以现有物理盘和原 FX 配置验证受影响路径，维持 Proton-FX 独立保护。

## v1.6.1-beta.3 · dev/dot / PR #24

- 从[当前状态](DEVELOPMENT_STATUS.md)和[台账 B163](DEVELOPMENT_TASKS.md)恢复上下文，再按影响读取[兼容档案](COMPATIBILITY.md)、[帧率档案](GAME_PERFORMANCE.md)、[故障和回归入口](acceptance/KNOWN_ISSUES.md)。不重做历史成功路径；双方以同一文档为事实基准，Dashi HD2-6 管任务。
- 维持同一授权原镜像、游戏设置和保留下来的 JE/DX11，不克隆、重装、复测联机或重放已证实崩溃。分开补当前正常退出及性能；DX12 对照已验历史会话与当前过场停滞。Proton-FX 候选需上游签名/ABI 核对且实机成功；不得混用旧 ABI 或替换摘要。
- 阶段性源码/档案与正式发布分开。仅在可操作舰桥、正常退出、真实采样、实窗动效及产物门禁完成后发布 Beta.3，不碰 Stable，不自行开始 Beta.4。

## Beta.9 · 主题及音效本地验收

[专项审计](reports/v1.6.0-beta.9-AUDIT.md)提供界面、音频验证、体积和素材使用限制。接续沿用同一 `dev/dot`；继续使用现有 Beta 发布流程。八种 V2 原创音效取代 V1；本版公开素材采用独立程序化高清图和原生图形，来源待补件的场景与改色标识仅保留于本地历史。不得把含旧候选宣传图的未推送提交变成远端祖先。不要重复全游戏实机，只验证受修改影响的路径。

## Beta.8 · dev/dot → PR #24

- 复用[独立测试盘实机证据](reports/v1.6.0-beta.8-AUDIT.md)和[完整范围核对](reports/beta8-final-scope-matrix.md)。该阶段的签名与隔离安装证据见专项审计；后续 Beta 按公共规范选择受影响验收，不以 Debug 代替正式产物。
- 已暂缓的旧镜像不是发布门槛，不重新认证或重置 FX 共享记录。Proton-FX 与原生内存回收保留各自的上游条件；JE 双向通过不替代它们。


## Beta.3 resource and FX 1.10.x handoff

The Beta work stays on dev/dot. Use the independent Stable branch as directed by the owner. For FX 1.10.x, validate current services and layer capabilities rather than relying on version constraints; the sealed thin JE tool is separate from stock Proton, and the loaded Steam unit owns graphics preparation. Respect the original image and FX sizing preferences on ordinary boot and on transaction replay. See the current development status for actual Mac acceptance. Legacy absent-signature Beta builds retain DMG fallback and do not share Stable trust.


## v1.6.0 Beta · dev/dot

- 现有 PR #24 交付至 dev/core。Dot 使用同一源码和 Native CI 发布独立 Beta Pre-release，不更新 Stable 或 Latest；Codex 继续负责 Mac 验证和 Stable。历史分支删除不作为 Beta 门槛。
- Beta 首次只读取可移植的非敏感 Stable 偏好，不复制 AES-GCM 密文、Host keys 或未能证明绑定的旧部署记录。Beta 可重用已有兼容 Guest 环境，但要实际检查确认；回归时优先选择专用测试 FX 实例。实机恢复仍以实际磁盘和会话证据为准。
- 本候选在独立签名与安装证据齐备前只允许手动安装，不读取 Stable feed，不运行 Stable 更新恢复。必须区分 ad-hoc 签名和安全的 Ed25519 自动更新。
- 历史专项实机范围（非新 Beta 默认门槛）：两个 App 并存；旧偏好单向继承；同镜像 SSH 地址或端口变更后重连；新镜像不继承凭据；检查环境后状态持久化；单次 FX 1.10.1 冷启动和舰桥正常退出。如失败保留同会话日志，不加联机或性能矩阵。


### 历史分支审查

- 16 个历史分支相对于 main 与 dev/core 均无独有提交、无开放 PR。清理前核对远端头未变化。保留四个长期分支、历史 Tag 和 Release。
- FX 1.9.12 的两个历史报告与 main 字节一致，无需复制。dev/environment 的 FEX 诊断、引导部署及确认绑定已在现行代码；其本地打包记录（`1079c06`）曾核对 Proton-JE 归档，但缺少可验收的 RF FEX 与 Runtime 4，未成功构建。后续 `b6ee432` 因 RF FEX 载荷不可用而在 Steam 派发前停止。保留结论，不接回旧的私有 Runtime 4 打包流程。
- 旧 Native 审计 `a96acac` 仅为未完成快照，未做实机验收。后续加密凭据和启动、UI 路径由现行实现接替；审计中的阶段区分和隔离测试原则已保留，不移植旧的权限及兼容逻辑。
- `fix/simplify-update-button` 仍是开放草稿 [PR #8](https://github.com/LSJOP/helldivers2-fx-launcher/pull/8) 的来源，保留。其他未确认独有提交的历史分支先保留。


## v1.5.2 Stable · 2026-12-10

- 已发布构建 2026121001，标签源码 `936e1f1`。继续使用现有 `dev/core` 工作目录。
- [开发状态](DEVELOPMENT_STATUS.md#v152-stable--2026-12-10)记录双语截图、节点排序、发布证据及准入缺口。大陆或香港端点只有在获得可靠使用政策依据后才进入新的 Binding 验证。

## v1.5.1 Stable · 2026-12-05

- 已发布构建 2026120505，标签源码 `20f7951`。继续使用现有 `dev/core` 工作目录。
- 启用目录、候选覆盖、频率限制及验证见[开发状态](DEVELOPMENT_STATUS.md#v151-stable--2026-12-05)。中国大陆与香港的持续探测准入尚需提供方许可。

## v1.5.0 Stable · 2026-12-05

- 已发布构建 2026120504，标签源码 `f90fbeb`。继续使用现有 `dev/core` 工作目录。
- SteamOS 就绪、Proton 切换、IPv4 UDP 服务和正式节点准入见[开发状态](DEVELOPMENT_STATUS.md#v150-stable--2026-12-05)。节点维护沿用 Native CI。固定区域的上线取决于节点许可、部署地区和可用性证据。

## v1.4.2 Stable · 2026-12-05

- 已发布构建 2026120503，标签源码 `5668e55`。继续使用固定 `dev/core`。游戏状态、SSH 复用和 Proton-FX 文件失效规则见[开发状态](DEVELOPMENT_STATUS.md#v142-stable--2026-12-05)。

## v1.4.1 Stable · 2026-12-05

- 在现有 `dev/core` 接续。正式构建 2026120502 在游戏运行期间暂停环境校验与组件维护。旧安装器继续使用兼容更新资源。
- [开发状态](DEVELOPMENT_STATUS.md#v141--2026-12-05)记录已验证的 Prefix、渲染器、升级路径及遗留异常。联机、正常退出及历史故障根因按最新用户指令记录为未完成验证。

## v1.4.0 Stable · 2026-12-04

- 发布源码 `d1bda8e`，构建 2026120303。沿用现有固定分支和工作树。Xcode 工程为 `native-app/Helldivers2FXLauncher.xcodeproj`。
- Proton-FX Compatible 独立管理 DX11。启动器负责经验证的 Guest 部署及 Steam 映射。更新 ZIP 保留旧客户端所需的根目录和可执行文件名，更新助手沿用用户安装路径。
- 签名发布、独立 DEV 上舰桥与切回 Proton-JE、隔离旧版通过公开 feed 原位升级成功的范围见[当前开发状态](DEVELOPMENT_STATUS.md#v140-stable--2026-12-04)。
- 全空缓存下的 JE 依赖传输待实测。涉及这条路径时，在绑定 DEV 环境验证缓存未命中和失败恢复；其他任务从当前源码和已验证基线接续。

[开发指南](NATIVE_DEVELOPMENT.md) · [发布与更新](NATIVE_UPDATES.md) · [功能索引](FEATURE_REGISTRY.md) · [历史交接快照](https://github.com/LSJOP/helldivers2-fx-launcher/blob/6b9b1a7da02cfc3cc306d7f8f217883a835affad/docs/NATIVE_APP_DEVELOPMENT_HANDOFF.md)
