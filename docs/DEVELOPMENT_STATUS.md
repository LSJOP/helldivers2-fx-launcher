# 绝地潜兵 2 FX 启动器开发状态

## v1.9.0 · 2027010202 · Stable 已发布

[2027-01-02T13:07:54Z](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.9.0) · [源码 9bc8936](https://github.com/LSJOP/helldivers2-fx-launcher/commit/9bc893620058e4a994188cd43f5de6a9181d15e2) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53298108681) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53301065159)

网络诊断与 MOD 管理合并发布，已核实 GitHub Latest 指向 v1.9.0。[v1.8.2](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.2) 可回滚，从 v1.8.2 升级且两个组件可复用时，[增量更新](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable190)只需 47,820,884 B。保留标准 FX 网络和原 MOD 目录。HUD 受管安装仍待独立验收。见[集成台账与限制](DEVELOPMENT_TASKS.md#mods190)及[中文实窗](images/zh-CN/v1.9.0/network.jpg)。

## FX Performance HUD 1.3.0 · 独立发布

[2027-01-02T11:22:44Z](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/mod-performance-hud-v1.3.0) · [源码 b321b89](https://github.com/LSJOP/helldivers2-fx-launcher/commit/b321b897afa91e468ed696088f52fc31aa3e8658) · [云端任务](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53289231027)排队超过十分钟后取消，按现有规则改用 Mac mini 构建并以原项目密钥签署清单 · [手动安装与运行](../native-app/Mods/performance-hud/README.md)。公开包 458384 字节，SHA-256 `3f145ffef01b7bd2a1c99dada3f2e24b65c41990ff848d8657016328a63700ac`。公开下载、签名、隔离安装与配置检查通过。

该独立 Release 发布时保留了当时的 v1.8.2 Latest 和旧版 DEV。独立命令只观察已打开的 FX 1.15.1 和之后出现的游戏事件。兼容级别 `targeted`，入口、战斗避让与全屏连续性尚未获实机验证。独立包不进入启动器受管目录，不能据此授予 Stable 安装或自动更新。后续按实机证据单独评估受管版本。

## v1.8.2 · 2027010201 · Stable 已发布

[正式版](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.2) · [源码 10a19de](https://github.com/LSJOP/helldivers2-fx-launcher/commit/10a19deff11d8cb11dd775ed524e6370329cb7ae) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53285653912) · [发布验证](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53286916965) · [校验清单](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.8.2/SHA256SUMS.txt)。公开时间 2027-01-02T10:53:57Z。已核实 Latest、11 项资产、两种更新清单及签名、旧版保留、双语说明和 README。v1.8.1 的更新检查器从公开接口识别到 v1.8.2。未执行旧版原地升级。

[FX Performance HUD 1.3.0-dev.1](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/mod-performance-hud-v1.3.0-dev.1) 是当前唯一 FX 官方 MOD，独立预发布，清单已验签。隔离下载及安装通过。DEV 与 Stable 渠道分离，战斗避让、宿主集成实机回归待测。四个第三方旧包停止分发，保留校验记录和安装标识。见[专项台账](DEVELOPMENT_TASKS.md#mods182)与[归属规范](mods/AGENTS.md)。

## v1.8.1 · 2027010102 · Stable 已发布

2027-01-01（UTC+8），[v1.8.1](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.1) 已设为 Latest。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53132494377)通过。11 项公开资产摘要与签名制品一致。v1.8.0 从公开索引识别 Core 更新，双语 README 和更新日志已同步。

[源码 39eea34](https://github.com/LSJOP/helldivers2-fx-launcher/commit/39eea3447904d685052cb58a1ee462cee9524224) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53130899376) · [签名与增量包](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable181) · [MOD 管理实窗](reports/v1.7.0-mod-manager.md#build181)。[本版台账](DEVELOPMENT_TASKS.md#mods181)记录已复用的验收、目录范围和待验证项。

## v1.8.0 · 2027010101 · Stable 已发布

2027-01-01（UTC+8），[v1.8.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.0) 已设为 Latest。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53042660189)通过。11 项发布资产的长度和摘要与签名制品一致。v1.7.0 更新程序从公开索引识别 Core 增量包。中英文 README 已同步，Beta 与上个正式版保留。

[源码 c36cbeb](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c36cbebdcb47b3d70b598e9d1b213a5eeb76da4b)的[ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53040052226)、正式签名、[增量更新](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable180)和[双主题实窗](reports/v1.7.0-mod-manager.md#build180)已核对。本版包含批量导入、在线推荐、离线安装列表、历史验证、集中界面设置、环境检查和离线更新说明。参见[本版台账](DEVELOPMENT_TASKS.md#mods180)与[MOD 使用和验收](reports/v1.7.0-mod-manager.md#mod-library-v180)。

## v1.7.0 · 2026123172 · Stable 已发布

2026-12-31，[v1.7.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.7.0) 已设为 Latest。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52993704247)通过。11 项公开资产的摘要和大小与签名阶段一致。v1.6.6 客户端从公开索引识别 Core 增量更新。中英文首页已同步，Beta 通道保持原状。

[源码 45d4d3f](https://github.com/LSJOP/helldivers2-fx-launcher/commit/45d4d3f0135667db356a4442f1fdef2771b3419f) 基于 v1.6.6 正式版。[ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52987464197)、正式签名检查、[增量重建](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable170)和[独立 DEV 安装](reports/v1.7.0-mod-manager.md#build170)通过。游戏保持关闭，本构建未复测舰桥和退出恢复。见[任务台账](DEVELOPMENT_TASKS.md#mods170)。

## v1.6.6 · 2026123104 · Stable 已发布

2026-12-31，[v1.6.6](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.6) 正式发布。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52983416611)通过。匿名下载的 11 项资产与签名制品一致，两个版本的更新解析器均已验证公开索引。

[源码 699224c](https://github.com/LSJOP/helldivers2-fx-launcher/commit/699224c58c9cf61b5432aa7af1a149e2b7c3cfb5) 已通过 [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52977548221) 和隔离验收。名称修复统一了本地开发、DMG、更新包与实际启动入口。从 v1.6.5 需要一次完整下载。保留 v1.6.5 回滚、独立 Beta 更新和签名根。见[显示及音效实测](DEVELOPMENT_TASKS.md#stable166)与[更新验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable166)。

## v1.6.5 · 2026123009 · Stable 已发布

[正式版源码 e414035](https://github.com/LSJOP/helldivers2-fx-launcher/commit/e414035e0ca5e95d9caf986c7d97595bc59e0d66) 直接继承 [Beta.17 2453cf7](https://github.com/LSJOP/helldivers2-fx-launcher/commit/2453cf7bcc6bbcc1e3984799a8b26bf97165511f)。功能源码和 Compatible 安装包相同，仅调整发布配置和说明。[Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52709940923) 排队超时后转本地 Mac mini 构建。[升级验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable165)覆盖配置迁移、旧版提示、签名、重建和启动。[已知限制](acceptance/KNOWN_ISSUES.md#fx114-limitations)保留 DX12 和统计边界。[v1.6.5](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.5) 已设为 Latest，已核对 Stable 索引、10 项公开下载和更新签名，v1.6.4 客户端更新服务已识别正式版。保留 [v1.6.4](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4) 供回滚。

## v1.6.4-beta.17 · 2026123008 · 已发布 Pre-release

[Beta.17](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.17) 使用 FX 1.14.0 及以上版本的官方 MetalFX，默认关闭。DX11 默认走 DXMT 和 Proton-FX Compatible，DX12 使用原版 Proton-JE。公开 Beta 索引、12 项资产的匿名下载、长度、SHA-256 和更新签名已核对。[实机与修订范围](DEVELOPMENT_TASKS.md#beta17)。保留 [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) 回退。

## v1.6.4-beta.16 · 2026123004 · 已发布 Pre-release

[be1991b](https://github.com/LSJOP/helldivers2-fx-launcher/commit/be1991bffa0902650bc27fa5787b74a6c9caa307) 为本地 ARM64 候选。[Native CI #340](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52606424287) 排队超过十分钟，已在运行器接单前取消。参见[方案 A、实机证据与完整性记录](handoff/beta-metalfx-ui.md#beta16)。FX 1.14.0 仅用官方 MetalFX，默认关闭。DX11 继续默认。自研开关和 Presenter 仅供 FX 1.12.1 回退。稳定负载下自研帧间隔更均匀，官方呈现延迟估计更短。[Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) 复用已验收的签名产物。公开 Beta 索引、12 个资产的匿名下载、SHA-256 和更新签名均通过。发布时 Latest 为 v1.6.4。

## v1.6.1-beta.15 · 2026122904 · 已发布 Pre-release

[Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) 使用 [c6f9c25](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c6f9c251724b73a4a61f72c24f94c617867cdbde)、FXFG 0.1.0-beta.5、Compatible 0.3.3-beta.2、[组件锁 3ef9ba9](https://github.com/LSJOP/Proton-FX/commit/3ef9ba9bc930290d1ce937b6a92b52853ba43987)。[同场对照](handoff/beta-metalfx-ui.md#beta15)支持实验画质局部修正和较低的生成 GPU 中位耗时。没有确认原始 FPS、1% Low、操作延迟、稳定性或内存改善。薄字、近景遮挡和低帧率下的显示节奏仍有限制。Stable 不包含实验插帧。

[Native CI #324](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52487705933) 的 arm64 任务连续排队超过十分钟，Mac mini 接手后取消了尚未执行的同源任务。本地 Release 经 DMG、完整 ZIP、303 项应用内容、34 项组件、Beta Ed25519 签名与 12 项交付文件核对。最终 DMG 在强制隔离副本上一键进入单人舰桥。实验画质窗口核实 193 组严格交替实显，关闭后恢复原帧直通。关闭窗口有 6 个重复时间戳和 7 个帧号缺口，不能确认逐帧连续。测试资源已释放。

已核对 12 项公开附件的长度和 SHA-256、签名清单、源码标签与回滚文件。Beta.14 更新器使用 GitHub 发布索引和公开签名清单识别 2026122904。完整回滚保留 [Beta.14](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.14) 的 `4db62d3` 和组件锁 `7161dc3`。详见[交付记录](handoff/beta-metalfx-ui.md#beta15-delivery)。

## v1.6.1-beta.14 · 2026122903 · 已发布 Pre-release

[Beta.14](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.14) 使用启动器 [4db62d3](https://github.com/LSJOP/helldivers2-fx-launcher/commit/4db62d36641ab7f587b97f53d2806e7b4efe1feb)、[FXFG 0.1.0-beta.4](https://github.com/LSJOP/Proton-FX/commit/7161dc3b35f02a853c0dd04e10e08d196581d951) 和 Compatible 0.3.3-beta.2，Guest 仍为 0.1.0-beta.2。组件清单构建号保持 2026122902。主题图片保留整组校验，解码后尽早释放临时对象。完整回滚用 [Beta.13](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.13) `d170214`。

[同场对照](handoff/beta-metalfx-ui.md#beta14)支持生成 GPU 耗时下降和实验画质的局部边缘改善。未确认原始 FPS、1% Low、操作延迟或宿主内存稳定改善。#320 因[选盘事故](handoff/beta-metalfx-ui.md#cold-isolation)永久停用。保留原盘现状、只读备份、定向校验记录及硬性 DEV 隔离。修复后的一键冷启动已通过，独立副本单人舰桥开启窗新增 180 张有效生成帧，关闭稳定窗原帧正回执增加 294、生成增加 0。游戏、FX、磁盘句柄与 SSH 监听均已释放。

[云端 #322](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52463350430) 报告执行器不足，Mac mini 接手后仅取消尚未执行的同源 [#323](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52465641003)。发布直接使用本机 arm64 Release 产物。DMG 与完整 ZIP 内应用的 303 项内容、34 项组件、公开的 12 项资产、Beta Ed25519 签名和旧版客户端发现均已核验。DMG SHA-256 为 `553432834f6b51ca623df438c9d35fbfd7caec047e8bc200433ebc54f2ea43d1`，清单为 `86d23480a9faa29b37e282fbf06ebc75a5dd2ea09d47f2504bdc33570408b29b`。Stable、Latest、main 与正式更新通道保持原状。

## v1.6.1-beta.13 · 2026122901 · 已发布 Pre-release

[Beta.13](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.13) 源码 [d170214](https://github.com/LSJOP/helldivers2-fx-launcher/commit/d17021445219b3d454e899bbcd491ddc3d868d52)，从包含 Beta.12 重构的 `dev/dot` 接续。[Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52347740294) 构建 ARM64 安装包。macOS 执行器不足时仅重排未开始的签名任务，[发布任务](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52353304264) 直接复用已验证的产物。回滚时安装完整的 [Beta.12](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.12)（`35c1019`，2026122802）及内置包 `3bac7c7`。

- [Proton-FX 121401a](https://github.com/LSJOP/Proton-FX/commit/121401a9b8cdf5d8484314f5d6266888d118a866) 的 [统一包](https://github.com/LSJOP/Proton-FX/actions/runs/52346068717) 只更新宿主 FXFG 0.1.0-beta.3、Metal 库、版本锁和源码说明。Compatible 0.3.3-beta.2、Guest 0.1.0-beta.2 和其余文件保持原样。宿主租约与 Guest 清单分别核对，旧租约不能授权新宿主。
- [四文件优化](https://github.com/LSJOP/Proton-FX/commit/94c0d67feee28820d068e72ece89f812ec7912f6) 限于 1080p 画质优先（实验）。第二阶段在 M4 Pro 上交换测试顺序，每个窗口 30 秒，四个窗口共实显 7,163 张中间帧。两次对照中，完整生成命令缓冲的 GPU 耗时中位数分别降低 17.6% 和 11.4%。少用一张约 8 MiB 的纹理。独立画质测试中，112 对输入的 232,243,200 个运动矢量逐位一致。性能优先、旧内核回退、HUD 和呈现逻辑保持原样。没有稳定的帧率、1% Low 或宿主内存收益结论。
- DMG 内的最终候选在 FX 1.12.1 历史环境冷启动进入单人舰桥。DX11/DXMT 及四个实际加载的渲染文件已核对。画质优先前台 1920×1080 图层在 4.04 秒内新增 240 次有效中间帧实显，启动器确认帧生成运行中。关闭后 2.08 秒内确认 200 次原帧直呈，生成回执增量为零。退出后游戏、FX、磁盘、端口均已释放，设置和图形事务与启动前一致。实机状态曾记录运动场超时或缺失及呈现超期回退，短测无法据此计算超期率。未重复性能对照，未执行原地升级或多人测试。
- DMG 内 App 与完整更新 ZIP 的 303 个文件树条目一致，完整更新 ZIP 与手动 ZIP 逐字节一致。已核对 App 代码签名、Beta Ed25519 签名及 [12 项公开资产](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.13) 的摘要。使用 Beta.12 的公钥和更新服务验证了新版本发现和签名。Stable、Latest、main 与正式通道保持原样。本版沿用 ad-hoc 签名，未公证。实验画质在快速转镜及近距离遮挡时仍可能出现块状伪影。
- [校验表](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.1-beta.13/SHA256SUMS.txt) 中 DMG 为 `8c4dcb54b08599d2cb6857f6f0c15a8d7cb3a5ef4a3ca650cb8465140297dddc`，[更新清单](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.1-beta.13/beta-update-manifest.json) 为 `818c68351080919a51707d574178de464f85261f93bb0272db3291e34798022d`。私有验收摘要在 Proton-FX 的 `.local/evidence/beta13-1121/acceptance.json`。

## v1.6.1-beta.12 · 2026122802 · 已发布 Pre-release，统一研发基线

从独立工作树 `refactor/launcher-beta11` 的 `2141db7` 接续两轮重构。冻结源码 [35c1019](https://github.com/LSJOP/helldivers2-fx-launcher/commit/35c10191f3f942b2505b0375726b6e69a9a588df)，发布回滚点为 [Beta.11](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.11)（`e33e00b`）。[Beta.12](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.12) 通过[同件发布](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52271962110)完成 Beta 通道同步。Stable 和 Latest 保持 v1.6.1，main、正式更新通道及已发布 Beta.11 未动。

### 第三轮 · 后台观察和构建复用

- `47ee3c9` 只在同一份进程表内共享 FX 主管进程、子进程和路径判断。查询前后分别复核实际磁盘、监听归属和进程身份。已验证连接的单次未知结果清除旧进程证据并维持游戏锁，不立即重复查询。FX 已停止时，游戏状态查询只返回主机和磁盘显示信息，不能授权。显式操作保留完整身份、凭据、恢复与事务校验。
- AppState 复用前台任务的忙闲通知，取消观察不会终止部署。派发与运行、待确认退出、普通空闲间隔分别保持 3、2、10 秒。完全被遮挡时合并网络界面通知，继续每 5 秒采样，恢复显示时发布最新值。应用退出停止监听。仍只在确认退出后读取 FX 官方帧率。
- 668 行进程表加两条模拟 FX 进程，优化编译下每轮前后各筛选一次。对比 `2141db7` 的 6 轮 CPU 中位数从 67.21 降到 32.85 毫秒。另用 Beta.11 源码与第三轮源码挂载隔离的 arm64 DEBUG SwiftUI 窗口，各 20 秒，窗口隐藏，回放 7 次进程观察与 4 个网络事件。应用 CPU 从 3.459% 降到 1.393%（单核口径），RSS 中位数 154.89 → 155.39 MiB，物理占用中位数 115.24 → 115.95 MiB。隐藏期间两张相关视图各从 4 次刷新降到 0 次，恢复时各刷新 1 次。此对照未连接 Guest，未观察到内存下降。
- 复用共享 Core。Swift 组件校验器在同一暂存进程编译一次，来源和副本独立验证。对照已安装 Beta.11 的内置清单和 34 个文件全部一致。应用绑定新构建号和原包锁，不改变 Compatible 0.3.3-beta.2、FXFG 0.1.0-beta.2、FX 1.12.1 或渲染实现。完整更新包使用已校验的 arm64 ZIP，保留签名、来源、ABI、旧模块和回滚校验。
- README 展示已发布 Stable 1.6.1。复核十张中英文图、15 处引用和来源。保留原图、原始哈希及来源指纹，记录新审核指纹并移除 dev/dot 豁免。十语言每种新增 3 条更新摘要。证据位于独立工作树的 `native-app/evidence/beta12/`。

#### 构建与同件校验

- [Native CI 52258876159](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52258876159) 首次运行通过，发布跳过。与 [Beta.11 的运行](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52235240240) 同用 macOS 26。Sparkle 和 Swift 模块缓存均命中。8 个程序共编译一次 Core，夹具步骤 381 → 208 秒，内部打包 346 → 279 秒，整个 arm64 任务 878 → 623 秒。签名步骤 46 → 40 秒，包含下载与解包的签名任务 118 → 222 秒。均为两次实际任务耗时，不含排队，受运行器及传输波动影响。
- 两个 Actions 归档的完整摘要、arm64 架构、App 签名、Beta Ed25519 签名与旧模块来源校验通过。DMG 和更新包的 303 个文件树条目逐项一致，完整更新包与手动 ZIP 逐字节一致。更新目标隔离、异常恢复和回滚通过自动化验证。安装事务未变，本次不覆盖已安装的 Beta.11。

| 产物 | SHA-256 |
| --- | --- |
| arm64 DMG | `3ff1648f028859f674b30221e22cbd54dbd8427a9bf46b2d4a5f363f634924d2` |
| 完整更新 ZIP | `88eee6eee77ca18cd1625710e8041cdc1b43949fdcc0344fe3359f206c1ac0d4` |
| Beta 更新清单 | `226eab2addf8abfb1c7005fc9e0148e84615ba254f872d87143bcfa81128480d` |

#### 实机验收与交接

2026-12-28，和 A3、A4 错开机时。使用上述 DMG 的独立副本，从 FX 停止状态一键启动历史环境。游戏提示驱动版本时选择继续。单人舰桥已确认，游戏 Build 27243501 使用 DX11 和独立的 Compatible Prefix，进程映射的 D3D11、DXGI、WineMetal DLL 和 SO 均与 Beta.11 一致。未进行联机测试。

下表每行仅采样一次，每次 20 秒。CPU 为单个逻辑核百分比，内存为中位数，单位 MiB。主进程与其回收的子进程 CPU 分列，不包含 FX 虚拟机和游戏。两款应用分别启动 60 秒后开始空闲采样，采样时窗口隐藏，舰桥时游戏前台且完全遮挡启动器。呈现数是同一工作进程、同一 1920×1080 图层的计数增量，不换算游戏 FPS。

| 场景 | 启动器 CPU | 子进程 CPU | RSS | 物理占用 | 生成 / 原始直呈回执增量 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Beta.11 空闲 | 1.605% | 0% | 326.22 | 167.27 | — |
| Beta.12 空闲 | 0.410% | 0% | 317.91 | 236.74 | — |
| Beta.12 性能优先 | 2.377% | 4.045% | 97.67 | 189.24 | 1,200 / 0 |
| Beta.12 关闭插帧 | 2.759% | 5.197% | 154.88 | 169.89 | 0 / 2,079 |
| Beta.12 画质优先（实验） | 2.858% | 4.085% | 177.78 | 159.19 | 1,214 / 0 |

空闲 CPU 本次减少 1.195 个百分点。两次空闲采样分处游戏运行前后，物理占用反而上升 69.47 MiB，未证实节省内存。缺少 Beta.11 同条件舰桥样本，不推断游戏期间的相对降幅。官方 FPS 无可用记录。

两种模式在总览可见后均显示帧生成运行中。焦点切换后曾短暂等待目标回执，确认恢复后才采样。动态关停恢复原始呈现，再启用画质模式和切回性能模式均取得新回执。游戏菜单退出时出现错误提示，选择不发送报告，按[现行规则](../BETA_DEVELOPMENT_RULES.md#开发与验收)不影响本次验收。游戏与 Wine 进程结束，启动控件恢复。通过 FX 菜单关闭 SteamOS，核对工作进程、SSH、监听、事务锁和磁盘均已释放。已恢复原有 Beta.11、窗口位置和性能优先开关，图形事务和所核对偏好保持不变。证据见 `native-app/evidence/beta12/acceptance.json`。

首次使用外置磁盘可能需要 macOS 授权。实验画质模式在快速转镜和近距离遮挡时仍可能出现块状伪影。

已核对 12 个公开资产，8 个小文件完整下载，4 个大文件核对 GitHub 全量 SHA-256 和公开分段数据。复核[发布摘要](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.1-beta.12/SHA256SUMS.txt)、[清单](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.1-beta.12/beta-update-manifest.json)和[签名](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.1-beta.12/beta-update-manifest.sig)。用 Beta.11 同版更新服务、已安装版本公钥和公开地址验证 2026122801 可发现并验签 2026122802，未实际安装。App 使用 ad-hoc 签名，未经 Apple 公证。

从包含 `35c1019` 的最新启动器 `dev/dot` 接续。独立分支保留三轮重构、实机验收与回滚记录。两个仓库按[统一基线规则](../BETA_DEVELOPMENT_RULES.md#开发与验收)交接，A3、A4 独立研究，产品化时按新架构接入。

### 第二轮 · 工作流、刷新和编译复用

- `3b6a0fd` 将游戏进程判定、兼容工具选择与恢复、部署后验证、FXFG 回执显示及诊断组装移到对应模型。AppState 保留同一份运行状态，按原顺序执行环境探测、修复、复查、重启和派发。更新进度与剩余字节取自同一次采样，取消或重试后舍弃旧回调。退出停止被动观察，保留已发出的启停命令。未改动渲染组件。
- AppState 从 4,017 降至 3,759 行，环境工作流入口从 621 降至 427 行，`@Published` 从 90 降至 86 项。按首轮口径，生产 Swift 从 59 个文件、28,302 有效行变为 61 个文件、28,429 有效行。日志与进度改用 Swift Observation，复用时间格式化器和固定脱敏规则。TextKit 在 200 行基础上追加 18 条时，格式化行数从 3,771 降至 18，满缓冲滚动时从 3,600 降至 36。保留 200 条会话和 500 条运行日志。修复整份任务诊断误用单条消息 4,000 字符上限的问题，601 条事件测试可解析保留的 250 条记录及已脱敏的错误。
- `e686d15` 将 8 个测试程序的 Core 编译合并为同一作业内的一次，仍独立运行。临时模块与本次源码、arm64、SDK 和 Swift 5 模式绑定，结束清理。保留独立更新检查入口、Swift 6 检查、组件和更新签名验证。复用模块缓存，合并路径不重复验证资源与发布历史。本机 Swift 6.4.4 热缓存下，8 个目标串行编译与链接总计 85.007 秒降至 12.193 秒。未运行云端 Actions。

#### 窗口测量与专项验收

以 `26c6f43` 对照 `e686d15`。独立 arm64 DEBUG 窗口挂载实际 ContentView，使用固定事件和隔离数据，关闭装饰动态效果。记录对应视图的 body 执行次数与整组事件的进程 CPU 毫秒数，均取三轮中位数。此数据仅描述启动器窗口负载。

| 场景 | 视图 | body 次数 | CPU 毫秒 |
| --- | --- | ---: | ---: |
| 总览收到 30 条日志 | DashboardView | 60 → 0 | 1,279.1 → 18.6 |
| 性能页收到 30 条日志 | GamePerformanceView | 30 → 0 | 89.4 → 18.9 |
| 日志页收到 18 次切换进度 | LogsView | 18 → 0 | 492.3 → 10.2 |
| 日志页追加 18 条记录 | LogsView | 18 → 18 | 940.6 → 343.3 |

- 可见进度控件响应全部 18 次进度事件。模拟 FXFG 启停、过期、生成、回退与未确认等 9 种状态，重复 20 次有效回执未触发 AppState 发布。覆盖首次配置、组件修复、派发宽限期、断连、进程短暂消失、确认退出、取消重试、异常回滚与锁释放。15 个隔离安装场景覆盖签名测试包从 1.6.0-beta.9 升至 1.6.0-beta.10、完整与模块化更新、跨通道拒绝、崩溃、超时及中断恢复。
- 复用首轮 1,007 项结果。共享 Core 的 8 个目标共 1,074 项断言通过，含重叠覆盖。另通过启动、凭据、更新服务及签名、ZIP、原生日志、产品约束与十语言检查（各 662 键，内容未改）。图形 37 项通过，缺少指定 FX 1.10.1 辅助程序，1 项跳过。独立 Release 构建仅用来验证 Xcode 集成，主程序与更新助手均为 arm64，本地临时签名通过，更新关闭，未制作用于部署的发行包。
- README 15 个图片引用和摘要有效。第二轮的严格截图校验曾失败（第三轮已复核），记录的源码指纹来自 Stable `v1.6.1`，Beta.11 已有 9 个输入不同，首轮再改 7 个，本轮涉及 3 个视图。保留原图、清单及校验。中英文窗口六组对照中，后两轮的性能页、中英文设置和错误页逐像素一致。首轮比对还出现焦点高亮差异，总览和日志的时钟与时间戳有差异。
- 本地证据在 `native-app/evidence/round2/`，包括 `summary.json`、`metrics.json`、`compared.txt`、`fingerprint.txt`、`upgrade.log` 和 `ReleaseQA-summary.txt`。未接管 A3、A4 设备或执行真实 Guest、游戏与插帧测试。AppState 仍协调凭据、Guest 与环境事务，进一步改变异步边界前需补足真实恢复证据。若后续作为新候选发布，按 [Beta 规则](../BETA_DEVELOPMENT_RULES.md)验证真实冷启动、受影响的部署和原地升级。

### 首轮 · 清理与锁释放

- `ac3fd4f` 移除无调用的旧配置、操作网格、装饰视图和 GUI 快照。部署与 FEX 修复共用事件处理，启动及图形切换共用进程确认。三条派发路径统一处理激活回执，六处 FX 检测在同一快照内只解析一次目标路径。仅在统一包已验证后去除不可达的旧版分支。保留逐文件核验、会话身份、实际 Prefix、恢复与回滚。退出时防止观察和更新任务重启，取消冷却定时任务并保留重试期限。
- `0872f21` 修复图形事务在异常回滚或成功返回时依赖垃圾回收关闭锁文件的问题。离线用例保留文件引用，修复前可复现，修复后原路重试通过，未再出现资源警告。
- 对照发布标签，59 个生产 Swift 文件有效行从 28,829 降至 28,302，计入图形 Guest 脚本合计从 30,575 降至 30,052。按文件语言排除空行及单行注释，测试、构建脚本与语言目录另计。AppState 从 4,190 行降至 4,017 行，`@Published` 从 99 项降至 90 项。十种语言各移除 22 个闲置键，保留文案未改。清理重复工作规则，旧独立交付方案保留在固定提交中。仓库没有单独跟踪的 CHECKPOINT。
- 首轮验证记录位于本工作树的 `native-app/evidence/`。arm64 常规与 DEBUG 源码类型检查通过。Core 292、部署 461、FX 身份 43、启动 46、性能配置 17、更新 40、仪表盘 108 项通过。FXFG 事务、正式候选 34 项文件、启动意图、Steam 就绪、产品约束、界面、凭据与十语言检查通过。图形 37 项通过，缺少历史 FX 1.10.1 指定辅助程序，跳过 1 项。README 的 15 个图片引用与摘要通过，发布标签和本分支均与历史截图源码指纹不同，未更新截图或做窗口实测。

## v1.6.1-beta.11 · 2026122801 · 已发布 Pre-release

[Proton-FX 3bac7c7](https://github.com/LSJOP/Proton-FX/actions/runs/52170742835) 已通过 34 项载荷核验。启动器通过原生签名和更新签名分发内置组件，取消独立签名、目录及审批。该版本统一绑定 Compatible 0.3.3-beta.2 与 FXFG 0.1.0-beta.2，目标 FX 1.12.1。修复历史 Prefix 漏检、Host 首次状态晚于派发准备和实际呈现状态判定。启动器 cf705d9 已从 Beta.10 原地升级并自动补齐历史 Prefix 的 WineMetal。9ce9fbb 已修复 Host 回执中的数字布尔值。[该构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52171002619) 在用户 FX 1.12.1 冷启动后进入舰桥，确认 DXMT、两种模式的生成帧回执和关停后的原始呈现。该候选在启动器取得焦点后重新开启时会偶发错误。

[正式候选 e33e00b](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52235240240) 保留 e32f7c5 的失焦交接修复，并解决已切换 DXMT 的历史环境冷启动误拒。仅当独立记录缺失时，统一包可按原 FX、磁盘与可执行文件身份复用已就绪的 DXMT 记录，不改变回滚归属。DMG、完整更新包、Core 包和 Beta 签名校验通过，实装 App 与签名更新归档的 303 项一致。

2026-12-28 在 macOS 外置盘授权弹窗关闭后，从未运行的 FX 通过启动器直接进入真实历史环境的单人舰桥。核实 DX11 参数及进程内 D3D11、DXGI、WineMetal 映射。关闭时原始呈现增加 935 次，生成数不变。启动器在前台重新开启时显示「等待游戏画面」，返回游戏后实验画质和性能模式均取得新的呈现回执。游戏退出后虚拟机正常关机。这些是选定区间的回执增量，不作性能或画质评测。窗口完全遮挡时暂停状态刷新，初次授权耗时过长可能需要重新点击启动。

[Beta.11](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.11) 已通过[同件发布](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52241703177)同步 Beta 更新通道。公开 [SHA256SUMS](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.1-beta.11/SHA256SUMS.txt)、Beta Ed25519 签名、DMG、完整包、Core 及复用模块与候选匹配。Stable / Latest 仍为 v1.6.1。画质优先模式快速转镜和近距离遮挡仍有块状伪影风险。

## v1.6.1-beta.10 · 2026122701 · 已发布 Pre-release

[启动器 cacaefc](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.10) 内置 [Proton-FX Compatible 0.3.3-beta.1 · ca94f4c](https://github.com/LSJOP/Proton-FX/releases/tag/compatible-v0.3.3-beta.1)。保留 FX 1.12.1、tail1121 576e13f / 3ff62aa。独立 Guest 安装及 Windows 进程启动、0.3.2 升级与回滚、旧签名选择迁移和 DMG 单人舰桥启停已验证。画质仍为实验功能，保留已知的遮挡及转镜伪影、瞬时回执偏差和 DXMT 退出问题。见[交接](handoff/beta-metalfx-ui.md)。

## Beta.10 · tail1121 · FX 1.12.1 DEV

启动器 Core e430792 在内部验收构建中按签名清单选择 Proton-FX 576e13f / 3ff62aa，默认关闭。签名组件与保留的 Guest 文件、租约、430 条状态回放、负例和事务夹具通过。普通构建拒绝该 DEV 清单。见 Proton-FX 私有证据 beta10-1121/stage6/launcher。独立游戏会话 6 次交接成功，瞬时零回执仍保留。后续验证启动器 UI 到游戏的端到端启停和回退，画质仍为实验。未发布。

## Beta.9 · FX 1.11.0 · 2026-12-14

从启动器 c03b121、Proton-FX f24bcb5 续测。[记录与规范](testing/FX_BENCHMARK_PROTOCOL.md)。官方 ARM64 路径 EAC 206，暂停 B。原厂 DXMT 在两版 FX 退出均出现 PartyWin / WINHTTP 执行访问异常后 409，菜单退出亦复现。FXFG DEV 同场景 120 秒 OFF / ON 去重呈现 59.14 / 116.75 FPS。尚缺签名集成、启动器联动与异常回退实机验证。未发布 Beta.9。 画质续测（1841fec / e92a219）发现近景快转块状破碎。DEV 回退有效但过于频繁，保持默认关闭。启动器 Guest 层校验已在实机通过。

## Beta.8 FXFG integration — unreleased

2026-12-13 · 启动器 `afaa28d` 和 Proton-FX `35f874e`。内置候选 1303 进入 1080p 舰桥，未获窗口准入，生成帧为零。1304 增加进程生命周期核验和拒绝分类，等待隔离实机复核。详见[交接](handoff/beta-metalfx-ui.md#beta8-delivery)。未签名发布。


## v1.6.1-beta.7 · MetalFX 受限发布

- 已发布 1.6.1-beta.7 / 2026121103，App 源码 `5c741ca`，沿用 dev/dot 已完成的游戏表现卡片。Beta 专属 MetalFX 偏好默认关闭并持久化；开启时显示等待兼容组件。
- 已核对 Proton-FX `794f57b` 的 P0 状态：五分钟、画质、安全回退、游戏流绑定及独立退出统计未全部验收。没有可内置的合格组件，不将开发提交或旧 CI 成功冒充发布组件。
- 发布门禁同时限制运行状态投影和制品内容。当前无自定义 WMTR、无底层命令或额外后台服务；官方运行链路及 Stable v1.6.1 保持不变。实际组件接入、动态控制及 UI 独立统计仍待底层验收和协议完成。
- 本轮用户授权发布受限 Beta，替代下方历史 UI 阶段的不发布约束；源码、CI、同件更新及发布证据以[任务台账](DEVELOPMENT_TASKS.md)当前条目为准。见[现有交接](handoff/beta-metalfx-ui.md)。

## MetalFX 联合研发 · Beta 界面准备

- 基于已发布的 Beta.6，在现有「游戏表现」详情中加入默认关闭的 MetalFX 2× 请求开关，沿用主题配色及状态灯。开关仅保存到 Beta 域；组件未验收时显示「等待兼容组件」，不加载组件、不向底层发请求。
- 仍只使用最近一次已核验的 FX 退出记录。现有 FX 记录未提供最低／最高 FPS；无法确认的值显示「—」，开启时才显示独立的原始／生成／最终 FPS 行。没有接受 Proton-FX 的聚合数据，未添加定时读数。
- [Beta 帧生成交接](handoff/beta-metalfx-ui.md)列出实际接入门禁。此阶段不变更 Stable、更新、FX、游戏或 SteamOS，不发布版本。

## v1.6.1-beta.6 · dev/dot UI 发布候选

- 版本 v1.6.1-beta.6／2026121101，基于 v1.6.1 Stable 同步点。只改游戏表现和主题动效界面，不改 FX、游戏运行链路或 Stable 更新信任配置。
- 用户已通过独立 Mac 窗口 UI 验收。[湮灭之翼游戏表现](images/reviews/v1.6.1-beta.6/wings-game-performance.jpg)和[主题调节](images/reviews/v1.6.1-beta.6/wings-theme-controls.jpg)为真实候选窗口，帧率使用夹具。实际拖动亮度及粒子密度、即时预览、重开保留及五项恢复默认通过；未重复启动游戏。
- 正式候选仍由原 Native CI 构建及签名；仅在独立 Beta 的制品验收完成后通过同一冻结提交发布。不合并 main。

<a id="fx-mic"></a>
## v1.6.4 Stable · 2026123001

[正式版](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4) 已设为 GitHub Latest，Stable 自动更新指向 2026123001。[v1.6.3 完整包](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3)及签名均保留。

源码 [d04fafd](https://github.com/LSJOP/helldivers2-fx-launcher/commit/d04fafdca2c28836b5cffc0d97979376e18d6d9c) 在 v1.6.3 上集成 `41e1653`，补齐启动器的 macOS 麦克风用途说明。保留 MetalFX 2× 性能优先，默认关闭并沿用已保存的选择。[游戏语音输入已验证](DEVELOPMENT_TASKS.md#fx-mic)，远端收听未验证。Beta.16 研发基线已同步 [efeaac9](https://github.com/LSJOP/helldivers2-fx-launcher/commit/efeaac94cbf7d0c8e96ada9759cb0982f999980f)。另见[更新与回滚核验](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable164)及[独立 DEV 启动问题](acceptance/KNOWN_ISSUES.md#dev-tool-choice)。

## v1.6.3 Stable · 2026122906

[v1.6.3](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3) 已发布为 Latest，Stable 自动更新指向构建 2026122906，源码 [3d55642](https://github.com/LSJOP/helldivers2-fx-launcher/commit/3d55642adde4b0491618a1d4848044f1b5bfe15c)。[发布工作流 #48](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52529534521) 完成校验、发布和中英文 README 同步。v1.6.2 的十项资产和签名保留用于回滚。

「总览 → 帧率记录」新增 MetalFX 2× 性能优先，首次升级默认关闭，之后记住选择。沿用 Beta.15 的 FXFG 0.1.0-beta.5 和 Compatible 0.3.3-beta.2。实验画质模式仍限 Beta，Beta.15 和 Beta 更新通道未变。[隔离升级及 DEV 舰桥验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable163)通过。原帧直通回执仍有重复时间戳和帧号缺口，交由 Beta.16 继续排查，详见[已知问题](acceptance/KNOWN_ISSUES.md)。

## v1.6.2 Stable · 2026122905

从已发布的 v1.6.1（`f68107e`）选择性移植 Beta 的磁盘校验、进程观察、日志、主题加载和更新取消修复。启动 FX 前核对实际文件与已验证的可执行文件。保留独立的 Stable 配置、更新信任根和既有 Proton 工具，插帧关闭，不含实验性 FXFG。筛选范围和回归见[台账](DEVELOPMENT_TASKS.md)。

[v1.6.2](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.2) 是 v1.6.3 的正式版回滚点，构建 2026122905，源提交 [39d6cb7](https://github.com/LSJOP/helldivers2-fx-launcher/commit/39d6cb71c49f0fb3240870258e76a96971f22374)。[Native CI #326](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52504804811) 生成 arm64 DMG、完整更新包和 Core 增量包，Mac mini 核对制品摘要后使用已有 Stable 密钥签名。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52508502839) 验证签名、来源和全量 SHA-256，发布后同步双语 README。已核对 10 项公开附件，保留 [v1.6.1](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1) 全部回滚文件。v1.6.1 更新器从公开通道验签、选择 42,287,152 字节的 Core 包。隔离安装与已知权限限制见[组件验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable162)。

[Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) 独立发布，源提交 `c6f9c25`，构建 2026122904。Beta.14 可发现签名更新。实验插帧关闭后直通回执连续性未通过。剩余六项研发任务移交 [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/blob/9328d0fbe043aca8026bfbf4da6ccf0233efa5db/docs/DEVELOPMENT_TASKS.md#beta16) 和 [FXFG 交接](https://github.com/LSJOP/Proton-FX/blob/82348e22591769f58e217ac78f0428fad922a865/docs/handoff/fxfg.md#beta16-handoff)，A3、A4、DX12 和 GPTK 继续冻结。正式版未复跑游戏、联机或 EAC，不沿用先前游戏实测作为新版本验收。

## v1.6.1 · dev/core 集成与候选验收

- Stable v1.6.1／2026121013 已发布为 Latest。Tag 指向 `f68107e1f9c02d9dbe71eda5b6f7ed6f414e35c6`，保留原 Stable Bundle ID、数据目录、更新源和 Ed25519 公钥。[Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48618628842) 生成 arm64 DMG、完整和 Core 更新包。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48627483846) 验证签名、SHA-256、制品等价性并同步中英文 README。隔离的原签名 v1.5.2 App 在 GitHub 公共索引配额恢复后，从「软件更新」发现并下载 v1.6.1 Core 包（42,242,669 字节），通过完整性验证、重启确认及设置和加密凭据保留。发布前也通过了签名完整包移植验证。
- README 使用同构建真实湮灭之翼窗口的十张双语截图。FX 帧率来自已验收的原盘会话。工作流维护 PR #25 保留在 `dev/core`，发布源按已验收的制品元数据锁定。

- 本轮在 `dev/core` 本地完成运行恢复和总览调整。实测 arm64 Release 构建为 2026121013，源码 `47972382470c4ff0956283079673697d480addc0`。按需重验同一镜像并复用现有修复事务。首次默认 Proton-JE／DX11、湮灭之翼与系统语言，兼容 FX 使用 Thin JE v1.0.0。
- FX 1.10.1／原盘／游戏 01.008.001（19724）完成 Thin JE／DX11 冷、热启动。两次均进入舰桥、移动、打开菜单并由游戏正常退出，启动控件恢复。检查环境显示现场进度和「环境正常」，同一配置无重新部署、映射写入或文件修复。转场仍可见停顿，两次实测不足以排除历史长时间无响应。
- 两次退出后导入 FX 官方记录。热启动记录平均 125.9 FPS、中位数 115.9 FPS、1% Low 68.4 FPS，4 分钟有效 WMTR 窗口内 3 次长帧。实窗核对四页面、中英文和四个独立详情组合，重开保留选择和最近记录。上述帧率覆盖本次会话，未作为性能对比。FX 已正常关机，Stable 测试前偏好已逐项还原。
- 同目标连接变化和部署修复沿用受控检查；本轮实机未重现连接目标误报，也未制造组件损坏或改写旧镜像来强制迁移。Stable 迁移和签名安装已在隔离副本核对。DX12 冷热及退出缺口不构成独立门槛。

- Stable 升级基线为 v1.5.2／2026121001（`936e1f1`）。合并基准为 GitHub 已发布的 v1.6.1-beta.5／2026121009（`03a7e9e`）。保留两个父提交和 v1.5.2 的英文超级地球侧栏、STUN 地名及城市坐标。
- Stable 打包复用已批准的六份主题资源和 V3 音效。沿用 Beta.5 的 19 项节点和故障转移，其中 8 项使用运行时准入、服务方持续探测授权未确认；目录检查不会主动探测这 8 项。
- 原盘实测发现 DX12 图形切换已启动游戏，旧外层路径随后重复启动并报 `GAME_RUNNING`。统一 DX12 图形切换和无待恢复记录的 Vulkan 路径，各自只派发一次，保留基础 JE 映射校验、运行结果和锁。
- 原盘 Beta.5／2026121009 在 FX 1.10.1 上完成基础 JE／DX12 与 Thin JE v1.0.0／DX11 的舰桥、移动、菜单和游戏内退出。DX12 外层误报已定位，DX11 一次实测仍见转场停顿。单次通过无法排除历史长时间无响应。
- [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48521358851) 的 Stable 身份候选 2026121012（`b6b9705`）通过 arm64 测试、DMG、ZIP 和 SHA-256。本机深度验签并核对 Stable 身份、公钥、主题、V3 音效、Vortex。原盘冷启动成功且只派发一次，游戏 01.008.001/19724 进入舰桥、移动和打开菜单。尝试退出时 FX 记录 GPU 空闲 31.2 秒且 Guest 存活，之后通过 FX 正常关闭 SteamOS。此前游戏为 01.008.000/19645，且本次 Swap 约 25 GiB，根因和热启动仍未验证。复原同一镜像的 JE／DX11 并核验 Revision 3；恢复 Stable 用户测试前的偏好并正常关闭 FX。候选中英文双主题实窗及缓存清理文案已核对。
- 此前候选补齐了无图形恢复记录时的已配置 Vulkan 派发，对应的 [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48564123043) 已取消。见[已知问题](acceptance/KNOWN_ISSUES.md#beta5-舰桥转场)。
- Beta 基准证据：[发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.5) · [同源码构建与签名](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48506347779) · [制品发布](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48511085429)。

## v1.6.1-beta.5 · Thin JE 转场本地审核

本地候选保留 Thin JE v1.0.0、DX11 及 FX 自动资源配置。启动发现不再扫描历史移动卷宗或读取镜像元数据；按需校验当前目标。修复 WMTR 较长区间被误拒问题，加入手动起止的本地长帧诊断；未更改 DXMT 缓存、渲染或帧调度默认值。续测原盘冷启动时，空闲打开无移动卷宗请求，显式访问才提示；DXMT 出现舰桥但随后停止呈现约 83 秒，SteamOS 已有序关闭。转场 P0 未解决，不能据此宣称性能改善，不推送或发布。见[性能档案](GAME_PERFORMANCE.md#beta5-转场与缓存)及[已知问题](acceptance/KNOWN_ISSUES.md)。

复验本地候选 `2026121009 / ef4ef13`，已绑定待应用配置的物理镜像身份并保留外置 FX 的只读宿主运行提示。原 Beta.4 和新候选都复现长期停止呈现，未证实是 Beta.5 新回归；舰桥可操作与正常退出的整套验收未通过。保留两份旧产物。新版 arm64 Release、签名与定向检查（身份 40、启动意图 9、产品约束 14）通过，未推送、发布或更改原配置。

## v1.6.1-beta.4 · 本地审核专项

基于已公开 [Beta.3 / 2026121006](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.3)。本轮只允许本机源码、arm64 构建、原盘实机验收及审核报告，不允许对外推送、发布、更新或改动 Stable。动效及页面保持不变；新增本地 FX 性能数据复用并减少宿主内存采样。

本地候选运行源码 b632b4e / 2026121007，arm64 校验通过，候选与实机测试 App 可执行文件相同。原盘 90 秒 WMTR 舰桥、正常退出、官方自动回收、退出后 180 秒样本及双动效恢复均已完成。四态短测不能证明空闲 CPU 改善，确证收益为更低探测次数；详见[实机和对照采样](GAME_PERFORMANCE.md)。

## v1.6.1-beta.3 · 当前工作与发布阻塞

**本轮范围更新（阶段基线 `f9a13aa`）。** 历史 `2026121001` / `2026121002` 保留，不替代新 JE DX11 采样；基础 JE DX12 复用已有效的实机结果。必须完成 FX 官方 x86-64 DXMT 的对照并记录真实结果，但它不兼容不阻止发布。Proton-FX 暂停研发，由用户自行安排，不测试、不交接、不改仓库；原 Issue #2、安全拦截与 UI 保留，不再阻塞本轮 Beta。另须完成现有动效性能验收及 12/10/8 GiB 单设置对照（或记录真实安全阻塞），之后再冻结及走同件候选发布；不把史料记为本轮成果。

- 已公开 Beta.2，Stable v1.5.1。本轮沿用 `dev/dot` 与草稿 [PR #24](https://github.com/LSJOP/helldivers2-fx-launcher/pull/24)。本机证据基线 `5095f76` / `2026121001` 是 arm64 Release 验证候选，不是已发布 DMG 或签名更新。
- 原 FX 1.10.1 与原镜像：Thin JE DX11 真正进入舰桥、可移动和打开菜单；上轮游戏内退出确认未完成。JE DX12 真实加载 Vulkan/D3D12 但舰船过场卡住。已装 Proton-FX v0.3.2 在舰桥前崩溃且当前 FX 层三项不匹配；候选只读拦截已观察，栈级原因仍待确认。保持原机器与可用 JE/DX11 配置。
- 重开候选时尚不能确认 Guest 空闲，保护性暂停不能当作动效通过。顶部背景上延及日志页精简已有双主题静态实窗证据；动态连续帧、重开/退出恢复与资源验收分开。
- 先看[兼容档案](COMPATIBILITY.md)、[性能档案](GAME_PERFORMANCE.md)、[已知问题](acceptance/KNOWN_ISSUES.md)及[任务台账](DEVELOPMENT_TASKS.md)。Dashi HD2-6 管理当前阻塞；仓库管长期事实。该阶段按旧三路线门槛未发布；当前门槛以上方范围更新为准。

本地 Release `8d440e3` / `2026121002` 新证据：原盘基础 JE/DX12、真实 Vulkan/Venus/VKD3D 3.1.0/D3D12、舰桥移动、菜单、正常退出（包装器 0）及控件恢复通过，F2 平滑 HUD 均值 16.900 FPS；同构建 Thin JE/DX11 首轮冻结，稀疏复测通过实际移动、菜单、正常退出（包装器 0）及控件恢复，同场景均值 74.787 FPS。现有 FX 与原盘已恢复到验证可用的 JE/DX11 空闲。Proton-FX v0.3.2 仍因实际层不匹配拦截。两个 Steam 新显示名核对通过，双锁内只改标签，无部署或重启。双主题 Release 严格受信 SSH 重开确认空闲、连续帧、静止关闭区、最小化和重显恢复已实测；同视口关闭/开启动画分别耗单核 2.60% / 23.28%，中位 RSS 增 0.75 MiB。后续合成优化仍待实测，未推送或发布。

本轮原盘 JE DX11 已重新采样：8 vCPU / 12 GiB / FX GPU 6144 MiB，两个完整舰桥窗口均值 92.75 FPS，正常退出。官方 FX DXMT `steamac_dxmt_x86_64` 在 EAC 210 停止，已恢复原 Prefix、游戏配置和 Steam 映射；该结果不是 Beta.3 阻塞。[口径与采样](GAME_PERFORMANCE.md)。本轮发现手动内存回收按钮没有服从游戏保护，现已让入口和按钮复用游戏运行／就绪守卫，8 项源级回归通过，候选实窗另验。

动效采用保留原 Vortex 的双流光局部合成方案：相同 1378×891 红色总览，FX 停止的同口径短测，已安装 Beta.2 / 1002 / 1005 全开 23.55% / 27.62% / 15.09% 单核，RSS 中位 257.00 / 254.83 / 251.25 MiB；1005 全关/仅流光/仅粒子 1.78% / 2.28% / 10.55%，中位 RSS 224.25 / 251.33 / 224.39 MiB。有双主题连续帧、两个开关、导航与同窗最小化恢复证据；整机 GPU 波动 18–65%，未以整机数据给启动器归因。1006 继承相同动效源码和门控，额外把身份探测改为不读取扩展属性，保留物理身份位值和写保护。厂商启动对照与临时内存配置见性能档案。

已完成原盘内存对照：12 / 10 / 8 GiB 的两窗平均 92.75 / 86.55 / 87.75 FPS。8 GiB 在样本之后停滞，不能认为通过退出；定向结束后启动与内存回收控件自动恢复。原 FX 已恢复自动 12 GiB、自动 8 vCPU、GPU 预算 6 GiB，1006 在原物理镜像再次冷启动到舰桥，经菜单正常退出及恢复控件。保留 8 GiB 与过场短时停顿的证据，不作长时间稳定性保证。源码冻结后才进入独立 Beta 签名/产物验收，公开发布状态仍由 GitHub Release 和签名清单核实。

## 历史进度索引

- 2026121003 是本机动效性能试验，不作为暂存源码的运行基线。相同红色总览的短测仍有实际动效，但热态全开约占单核 24.45%（全关 1.74%），未证明比 2026121002 全开 23.28% 改善；RSS 样本不证明因果。该试验重新启动时也未建立已验证的候选专属 SSH 会话，不能判定空闲恢复。保留已通过两条 JE 舰桥路径和双主题动效复验的 2026121002 源码，后续继续验证重开条件和动画开销。不把未通过的试验打包或发布。

## v1.6.1-beta.2 · 视觉与图形选项修复

- 更新简介区分当前与最新版本。中英审核摘要同时进入签名清单和 GitHub Release，旧版读取器仍能正确取到各语言要点。
- 保留双主题原图与布局。非总览复用全宽舰桥页头；流光跟随实际选中卡片，粒子限于可见区域，独立开关及原有游戏／辅助功能门控保持生效。
- Proton 与 DirectX 分组显示。全新、无历史或重置后回到 DX11，明确或无法归类的旧 DX12 偏好保留。FX 固定 DX11；已选、待应用及真实运行证据分开，不跳过已有验证和回滚。
- 发布只走 `dev/dot` 的独立 Beta 工作流；使用两套主题的实际 Release 简体中文汇总图，动画需另外通过连续帧验证。

## v1.6.1-beta.1 · 沉浸式视觉升级

- 在 Beta.10 基础上开发：原生透明标题栏、轻渐隐、独立双主题舰桥、共享战术面板、单一卡片流光及 Vortex 粒子。保留 V3 与现有运行机制。
- 取消 v1.6.0-beta.11 规划；独立 Beta 发布不更改 Stable 更新通道。

## v1.6.0 Beta.10 · 本地候选 · 2026-12-09

- 在本机隔离副本追加 V2 美术审阅与独立 3:1 预览，保留 V3；另有未内置的原创 V4 试听。公版仍保留已清权替代图。
- 构建 `2026120908` 已验收用户随后发送的独立旗帜顶图与飞碟底图，保留 V3。项目方已补充新增独立美术的来源和分发授权；正式 Beta 继续使用经核验的同一字节，保留第三方品牌归属。
- 基于已发布的 Beta.9，以本地音效试听与受影响界面验收为准。只提交到本机 `dev/dot`；未推送、正式打包、发布或修改 Stable 更新通道。
- [Beta.10 专项审计](reports/v1.6.0-beta.10-AUDIT.md)区分本地候选、节点实测与权限、原声研究与试听证据。

## v1.6.0 Beta.9 · 高清主题及 V2 音效候选 · 2026-12-09

- 从已发布的 Beta.8 `9d6f14a` 续作。限定现有 `dev/dot` 和 PR #24。待确认的红黑美术与改色字标改用原创可分发资源；最终包与 Beta.8 更新发现沿用现有签名门槛。
- [专项接续及证据](reports/v1.6.0-beta.9-AUDIT.md)分列本机、自动化、历史证据及分发限制。

## v1.6.0 Beta.8 · 本地候选验收 · 2026-12-09

- 独立测试盘、M4 Pro／FX 1.10.1：候选 App 的冷／热启动、舰桥交互、退出、Proton-JE DX11↔DX12、实际 Prefix 和映射回读已通过。
- 真实图形故障经过原配置保留、卡片单条提示、Retry、消错和解锁验收。写入后回滚只按工作器夹具单列，不作为实机故障注入。
- [最终源码审计](reports/v1.6.0-beta.8-AUDIT.md) · [原始及新增要求](reports/beta8-final-scope-matrix.md)。公版发布另由同一冻结 SHA 的签名候选与下载证据证明；Stable Latest 仍为 v1.5.1。


## v1.6.0 Beta.4 · scoped integration

See [the full Beta.4 audit](reports/v1.6.0-beta.4-AUDIT.md) and [persistent requirements ledger](DEVELOPMENT_TASKS.md). Dispatch verifies the physical mirror, recorded Proton/graphics choice, and matching Guest mutation generation. The Host-only startup scan is separate from Guest work. Stop and Restart require an authenticated idle Guest; no forced relaunch is substituted. Public Beta distribution is manual unless independent production Beta signing has been provisioned and proven. A candidate or release does not close the unresolved items.

## v1.6.0 Beta.3 · Mac validation · 2026-12-07

- Work is isolated on `dev/dot`. Stable, `dev/core` and historical Beta releases are unchanged.
- Local Mac mini (M4 Pro, 24 GiB, arm64, Xcode 27.2): signed FX 1.10.1 booted an APFS CoW copy of an existing test image. The bound forward, publisher-issued SSH authentication and sudo challenge passed. The first App launch reused that instance, reached Steam and dispatched the game under its pre-existing **Proton-FX** mapping. This is not JE or ship-bridge acceptance.
- A real Proton-FX → JE attempt recovered the original mapping after the old standalone graphics-unit stop failed. The running Guest reports that unit not found and the graphics hook in `steam.service` ExecStartPre. The fix probes installed units and keeps the verified Steam stop before mapping mutation; the verified FX thin-tool path does not require the absent unit.
- After correcting parent creation for the isolated thin tools directory, the launcher completed the JE/DXMT path and reached the actual HELLDIVERS 2 ship bridge. Live Guest evidence: active mapping `steamac-dxmt-hd2fx-je`, managed WineMetal loaded, approved Proton-JE runtime and Guest graphics `dxmt`. The launch reported a detected game process, no mapping writes, deployments or file repairs. This validation used a local arm64 development build on an isolated clone, not the distribution DMG. An interactive menu/normal in-game exit and post-exit resource reclamation are not asserted.
- No launcher CPU, RAM or GPU budget argument was present after the observed graphics reboot. Legacy argument replay and preferences restore cover these fields in native fixtures.

## v1.5.2 Stable · 2026-12-10

- Stable / Latest 构建 2026121001，标签源码 `936e1f1`。arm64 DMG、兼容更新 ZIP、Ed25519 签名和 SHA-256 已通过发布校验。[正式发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.5.2) · [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48513353416) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48517029104)
- 中文保留现有品牌与插画，英文使用独立 Logo 和插画。隔离 App 验证运行中切换到英文。中英文菜单显示正式区域、全球备用和自定义入口，两种语言均实际选过东京并恢复自动。十套界面语言目录通过检查。[中文总览](images/zh-CN/v1.5.2/dashboard-network.png) · [英文总览](images/en/v1.5.2/dashboard-network.png)
- 目录共 118 项，正式启用 11 个，内部候选 107 个。已复用 11 个正式端点的 Binding 证据。大陆五个域名和香港三个域名均解析出 IPv4。大陆服务商没有找到允许持续探测的可靠公开依据。Tailscale 官方目录确认香港节点，公开资料未确认本用法的许可。台湾与韩国在当前目录暂无候选。[节点维护报告](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48513353377)
- 用大陆 GeoIP 坐标重现了旧排序。印度国家质心比日本质心更近。改用有出处的城市坐标后，该样本先选东京，故障时再按顺序回退。历史日志不足以确认东京或新加坡当时是否探测超时。默认单常驻任务、单复用 UDP Socket、五秒一轮，各节点最短间隔继续独立限制。跨区域公网故障转移未实测。

## v1.5.1 Stable · 2026-12-05

- Stable / Latest 构建 2026120505，标签源码 `20f7951`。arm64 DMG、兼容更新 ZIP、两套 Ed25519 更新签名和 SHA-256 清单已通过验证。 [正式发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.5.1) · [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47486772811) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47488072144)
- 内置目录共 118 项，其中 Tailscale 官方目录提供 93 个符合 IPv4 STUN 条件的候选。启用 Cloudflare 与 Twilio 两个全球引导，以及东京、新加坡、孟买、法兰克福、都柏林、阿什本、尤马蒂拉、悉尼、圣保罗九个区域，覆盖八个国家。维护工作流对 11 个正式端点各发一个 Binding 并全部通过。 [节点维护](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47486773347)
- 大陆五个域名及香港 derp20b、derp20c、derp20d 仍为候选，持续探测许可未确认。Google 与 Nextcloud 同样保留为候选。Twilio 的 jp1、sg1、us1、us2 解析地址位于官方对应地区网段，使用已完成独立 Binding 验证的正式地名入口。候选数据与正式准入分离，来源不可用时保留已打包的目录。
- 隔离 App 验证东京选择重启保留、自定义地址保存及移除。夹具验证去重、区域排序、顺序回退及采样边界。普通采样仍复用一个常驻任务和一个 Socket，每五秒至多一轮，额外遵守端点最短间隔。未测跨公网区域的实机切换与游戏表现。

## v1.5.0 Stable · 2026-12-05

- Stable / Latest 构建 2026120504，标签源码 `f90fbeb`。arm64 DMG、兼容 ZIP、两套 Ed25519 更新签名和 SHA-256 清单已完成发布校验。 [正式发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.5.0) · [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47441958712) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47443602617)
- 原失败的完整日志未找到。源码证实旧流程可在 SSH 可用后提前进入 Steam 用户服务操作。首配、切换和启动现按需等待已绑定的 SteamOS 本地用户会话。隔离 Guest 在已就绪状态完成 JE → 已安装的 Proton-FX v0.3.0。延迟登录、自动继续、超时、取消和目标更换使用夹具验证。图形夹具验证双向映射、Prefix 保留和注入 Steam 启动失败时的回退。未实机注入失败或启动游戏。
- 图形卡片直接显示目标、实际阶段和可测量的字节进度。已检查中英文总览窗口。确认前保留实际选择，恢复未确认时锁定启动。
- 常规测速统一为每五秒一个 IPv4 UDP STUN 请求。回环夹具验证 Socket 复用、应答校验、GeoIP、区域排序和顺序故障转移。移除公网 IPv6 和 HTTP 出口查询。SteamOS IPv6 保留本地读写。正式目录含 1 个 Cloudflare 全球引导节点和 0 个固定区域节点，大陆和香港暂无固定节点。公共引导节点的云端 Binding 通过，本机网络路径超时。 [节点维护](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47440968839)
- 实机延迟登录、失败回退、跨区域公网故障转移与整 App 资源占用未测。未进行 EAC、舰桥或联机测试。

## v1.4.2 Stable · 2026-12-05

- Stable / Latest 构建 2026120503，标签源码 `5668e55`。arm64 DMG、旧版兼容 ZIP、两套 Ed25519 签名更新清单及 SHA-256 清单已通过工作流验证。 [正式发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.4.2) · [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47434004146) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47436344420)
- 游戏、启动和退出确认共用状态。暂时断线保持维护锁定。复用经绑定的 SSH Master，合并游戏与渲染查询，Steam 映射低频按需读取。网络五秒采样间隔不变。
- Proton-FX 复用同一 Guest 与配置下已校验的文件。文件或版本变化时重新计算摘要。图形夹具验证冷校验、命中、单文件失效及摘要不匹配拒绝。
- 启动时优先读已选 FX，异步核验本地 App 签名。连接瞬断按上限退避重试。无本版游戏计时样本。

## v1.4.1 · 2026-12-05

- Stable 构建 2026120502（`1eb70d0`）。[正式发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.4.1) · [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47390736783) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47392998666)。
- 两套 Proton 在游戏启动请求发出后暂停完整性校验、组件维护和非必要 Guest 探测。活跃期间复用绑定的 SSH 连接查询游戏进程及实际加载的渲染模块。游戏退出后按需维护。
- 最新发布范围采用源码检查和现有 CI，沿用此前确切适用的迁移与回退证据。多人、正常退出及历史卡死根因为已知问题。

### 候选验证记录 · 2026-12-04

- 2026120406（`87d3880`）移除 DXMT 技术选择与确认弹窗。JE 在卡片内直接切换并在验证后保存选择。FX 选择后自动准备 DXMT，启动仍验证实际组件。切换运行中的锁定、卡片进度及失败回退沿用已绑定的 FX、磁盘与 Guest。图形检查和 Native CI 已通过，内部 DMG 和 ZIP 的 SHA-256 已比对。独立测试 App 实测游戏运行中锁定，正常退出后在本机直接完成 JE DX11 → JE DX12 → FX DXMT → JE DX12 → JE DX11。逐次核对 Guest 后端与 Steam 映射。四次均显示卡片进度且无弹窗。FX Prefix inode 1574258 保持。JE DX11 Prefix inode 405258 在 DX12 时归档，重新启用 DX11 后回到原位。 [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47304641371)
- 2026-12-05 在原隔离盘复验 0406。JE 一键启动至舰桥，通过读回确认 WineMetal、D3D11 及两套保留的 Prefix。快速匹配停在「正在建立上链以加入主办者舰船」超过两分钟，取消匹配成功。退出确认未能结束进程。正常窗口关闭请求后 FX 黑屏并提示 Guest 仍响应，SSH 与游戏进程继续存活，直至按 FX 菜单关闭本次隔离 SteamOS。v1.3.1 正式构建的隔离对照副本在同盘及相同 gvproxy 字节下尝试启动，重新连接仍缺少可用 SSH 凭据，未能进入对照联机。本次未完成多人联机和正常退出。
- 2026120404（`de0d49e`）用于同一隔离 FX 1.9.17 / SteamOS 盘的实机验收。隔离 GUI 副本触发 macOS 可移动卷授权。系统记录授予访问后，现有「重新连接」流程确认 SSH 与 sudo 成功，无需重填或重新保存凭据。连接设置与 Proton 切换沿用同一目标绑定。
- 同一 Guest 的 JE → FX → JE → FX → JE 映射读回已完成，两套 Prefix inode 保持。实际游戏分别用 JE 和 FX 进入舰桥，两套控件运行期间均保持锁定。两套引导日志均记录 EAC 301。JE 首次退出阶段出现 `0xc0000005` 游戏崩溃。FX 已进舰桥，窗口关闭后出现呈现停滞、SSH 和 Guest 心跳继续，随后通过隔离 FX 的正常重启菜单恢复。重启保留 FX 映射与两套 Prefix。按 GUI 切回 JE 后，确认实际加载 JE Wine、RF FEX、WineMetal 与 JE Prefix D3D11，进程环境指向 JE，成功进入舰桥，并通过游戏菜单退出，Steam 启动进程退出码 0，控件恢复可用。五轮实机启动已覆盖 JE → FX → JE → FX → JE。两轮 FX 都进入舰桥，第二轮在退出确认窗口未确认游戏关闭。最终 JE 加载 EAC 301 后，游戏显示无法连接 Easy Anti-Cheat。沿用同一隔离实例复验，App 重启后自动认证并读回原 JE 映射，无需重填凭据。复验进入舰桥、快速匹配并加入两名玩家的任务准备界面。未完成实际部署或整场任务。五轮连续正常退出及多人联机稳定性未验证。
- `b623be8` 构建 2026120405。Guest 切换先检查空闲和目标，再只在 Steam 停止时更新 AppID 映射，同时验证重启后的读回。失败恢复写入前的映射。FX 单独启用 DXMT 的回切增加目标预检和宿主图形恢复。20 项图形检查通过，Steam 重启失败注入路径通过。实际异常注入回退未执行。 [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47297870097)
- 两版旧更新器均检查 ZIP 根和主可执行文件名。新的更新资源保留旧入口，DMG 采用正式名称。发布脚本校验两个包的完整签名、除迁移字段外的相同元数据、相同主程序与资源，并复用签名清单对应的 RF FEX 和 JE。0405 的完整本地候选过 ZIP、DMG、签名和 SHA-256 检查。隔离测试身份使用旧版安装器和实际 0405 App，通过签名 Schema 2 安装、确认启动以及原位改名。改名启动失败回退与目标重名保护通过独立演练。两版旧客户端的 ZIP 预检、正式候选 Schema 3 库存与目标签名均通过。真实生产 Feed、生产 Keychain 保留和旧客户端通过 Schema 3 下载安装未完成验收。
- v1.4.0 联机卡死尚未定因。同盘 v1.3.1 历史对照与 0404 回切均采用 JE、RF FEX 与 DXMT；旧卡死期间缺少同场景数据。0404 观测到 FX 帧呈现停滞和可响应 Guest。JE 舰桥邻近采样显示 FX 呈现间隔峰值约 2.14 秒，宿主 Swap 约 29 GB。初测宿主和 Guest 的两个 UDP 节点各 5 次均无响应。0406 工具卡片在游戏退出后读回探测 RTT 182 ms、抖动 6 ms、丢包 0.0%。游戏服务器的有效丢包与 FX 转发故障未证实。0406 的内存与网络卡片分开显示，标题栏以下侧栏区域逐像素一致。

## v1.4.0 UI 候选 · 2026-12-04

- arm64 Release 构建 2026120402，源码 e5d43a2。dev/core 原工作树。本地 ad hoc 签名、构建元数据和资源完整性通过。正式 v1.4.0 Stable / Latest 继续使用构建 2026120303。
- 侧栏使用用户提供的白色翼状 Logo、黄标和纵向士兵／旗帜素材。宽窗固定底部插画，紧凑窗优先五项导航。侧栏与右侧页面及监控分开布局。图形配置与当前详情在宽窗对齐，状态摘要和 FX 容器使用同组卡片样式。
- 中文深色内存和网络两张实拍及 12 秒 App 窗口录屏见[截图清单](images/manifest.json)。浅色宽窗和最小宽度 850 pt 另行复核。页面、详情、Proton、DX 开关和手动刷新前后，导航及版本坐标一致。录屏比较 340 帧，品牌和插画位置均为零像素偏移。IPv4 检测通过，UDP 暂无有效测量。本轮范围为界面。
- 上一候选 2026120401 的实拍及证据保留在同一图像清单中。远端检查见 [dev/core Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions?query=branch%3Adev%2Fcore)。

## v1.4.0 Stable · 2026-12-04

发布源码 `d1bda8e`（构建 2026120303）。当前接续见[交接](NATIVE_APP_DEVELOPMENT_HANDOFF.md)。本节保留可复用的发布、实机及升级证据，旧版本按问题查阅。

- 图形卡片按内容布局。Proton-JE 保留 DX11 开关。Proton-FX 显示固定的 DX11 图形模式，运行证据由顶部状态卡和日志报告。关于页面提供 Proton-FX 项目入口。
- Xcode 工程、Target、Scheme 和 Swift 模块迁移至 Helldivers2FXLauncher。新安装镜像使用 `HELLDIVERS2-FX-Launcher-v1.4.0-arm64.dmg`，镜像内为 `HELLDIVERS 2 FX Launcher.app`。已有安装由原更新助手原位替换。更新 ZIP 根目录及可执行文件保留已发布 v1.3.1 更新客户端所需的名称，应用身份及数据路径依旧兼容。隔离安装的原位升级证据见下。
- 版本行读取当前 FX Guest 的 Proton-JE 注册信息和 Proton-FX 安装收据，区分未安装与未验证。现有 FX 观察任务同步 Steam 映射及运行时变动。软件更新独立核对 Proton-FX 的公开签名版本清单，首页仅在确认有较新版本时提示「可更新」；关于页显示 Guest 已安装版本。安装后的完整性检查及运行证据仍由原有流程负责。
- Proton-FX Compatible v0.3.1 已公开发布，匿名下载、签名、SHA-256 和包内清单核验通过。GitHub 匿名 REST 限流时可使用公开 Latest 的固定 Tag 跳转，随后验证签名清单。独立 DEV 镜像实测 v1.4.0 App 经 SSH 安装公开包，读回 v0.3.1、53 项校验及 Steam 映射。首次缓存缺失时依赖 JE 下载缓慢，实测用同 Guest 内已有且摘要匹配的官方 JE 归档缓存后完成。候选已加入复用 App 内获准 JE 归档的路径。
- 最终首页对齐 DX11 开关、固定启用标签和全宽启动按钮，保留深浅主题和 Reduce Motion。图形状态灯区分等待、应用中、成功和失败，已验证当前游戏进程才显示绿灯。游戏、一键冷启动和旧版升级的验收状态按实际结果单独记录。 [Proton-FX Stable](https://github.com/LSJOP/Proton-FX/releases/tag/v0.3.1)
- DEV 副本实测首页一键由 Vulkan 冷启动状态自动重启同一镜像并启用 DXMT，再经官方 Steam 启动 Compatible v0.3.1。EAC 返回 301，已到舰桥，实际进程加载该工具的 Wine、WineMetal 和独立 Prefix 的校验匹配 D3D11。Steam 启动日志记录 Cloud 同步关闭。该次登录一度出现其它会话提示，未选择继续断开其它会话。启动器即时校验未捕获迟到的渲染器证据。增加同一连接中的观察后，候选从仍运行的同一进程读回 DXMT 验证，顶部状态灯转绿。实际游戏运行中，Proton-JE 和 Proton-FX 控件均禁用。
- 到达舰桥后通过正常窗口关闭流程退出游戏，Steam 保持运行。启动器随后切回 Proton-JE，Steam 映射读回 Proton-JE，Guest 恢复 Vulkan，Proton-FX 独立 Prefix 仍存在。Compatible v0.3.1 → v0.3.0 运行时回退沿用上游 DEV 验收。
- 隔离 Mac 安装使用 v1.3.1 旧版代码的内置更新器下载签名测试包，经原更新助手同路径换包、重启并收到确认。中文、DX11 偏好、凭据模式、FX 实例选择保持，隔离加密凭据仍可解密且密文和本地安装密钥未变。此次使用回环服务、测试身份和测试密钥，验证全量 ZIP 替换；生产 Stable 签名和线上下载使用独立发布门禁。
- GitHub Actions 发布 v1.4.0 Stable / Latest（构建 2026120303）。正式 DMG 与更新 ZIP 的 App 签名一致，公开下载和中英文 README 入口已核验。正式 v1.3.1 的隔离副本经公开 Stable 获取并验证 schema 3 组件更新，原位替换、自动重启且 Journal 记录 `confirmed`。启动后仍选中同一 FX 实例。首次安装尝试恢复了旧版，排除并行测试进程后重试成功。 [正式发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.4.0) · [发布工作流](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47181543831)

> 以下条目保留各阶段的历史证据和当时的待办。当前接续范围以上方 v1.4.0 及现行项目规范为准。

## Proton-FX 独立运行时接入 · 2026-12-03

- 启动候选沿用总览图形运行模式卡片。读取 Steam 的 553850 映射和工具版本。切换前核对游戏进程，安全停启 Steam 并只更新该游戏。Proton-FX 启动前重新核对映射和所装组件。DX11 的环境和游戏参数由 Proton-FX 入口管理。
- 独立版 v0.3.0 在 DEV 完成官方 Steam 启动、EAC 301、舰桥、采购菜单和正常关闭。候选启动器可使用已核验的本地私有安装包。安装所需的 JE 归档和 RF FEX 由 DEV 或部署方分别预置。启动前核对 FX 的 D3D11 on Metal 宿主能力。尚未验收从未启用 Metal 的 FX 冷启动自动切换，以及完整的启动器 SSH 链路与实时状态截图。保留原 Proton-JE 和 Native Experimental 路线。 [Proton-FX 接口和部署记录](https://github.com/LSJOP/Proton-FX/blob/dev/core/docs/integration/launcher-integration.md)

## Proton-FX Compatible 接续 · 2026-12-03

- 总览现有的图形运行模式卡片承载 Proton-JE / Proton-FX 控件、运行时版本和配置状态。读取已连接 Guest 的 Steam AppID 553850 配置与注册信息，Steam 指向其它工具时展示其实际标识。用户尝试选择 Proton-FX 时，DX11 显示开启并锁定。返回 Proton-JE 选项后重新显示之前保存的 DX11 偏好。配置、已安装目录和进程验证各自独立呈现。
- Proton-FX v0.2.0 Compatible 为已记录实机验证的内部候选。包内 SHA-256 核对通过，工具 ID 为 `proton-fx-compatible-reclaim`。其管理脚本的写入路径只支持绑定的离线 DEV。两条 Proton-FX 分支目前均缺少 `docs/integration/launcher-integration.md`。本阶段交付界面和 Steam 只读观察。启动器遇到实际 Proton-FX 映射时暂停其启动流程，防止进入 Proton-JE 专用配置。等待交接定义部署、完整性核验、注册、更新、启动参数所有权及回退事务。 [Proton-FX 实机记录](https://github.com/LSJOP/Proton-FX/blob/v0.2.0/PROJECT_STATUS.md) · [Wine 构建](https://github.com/LSJOP/Proton-FX/actions/runs/46868331330)
- 本阶段不安排发版。控件截图使用隔离窗口；实机双向写入、官方 Steam 游戏启动、EAC、舰桥、退出及 Proton-JE 回退等待完整接入后的 DEV 验收。

## v1.3.1 正式发布 · 2026-12-03

- v1.3.0 在系统代理开启时把 UDP 通过隧道作为前提，HTTPS 还要求代理与隧道侧取证同时通过。系统代理、无 TUN 的路径因此会被弃用。旧图表灰色同时涵盖缺采样、被取消、服务失败、无回包和解析失败。历史时点没有逐轮日志可证明 04:38 的 UDP 是新采样。后续单请求直连复测中，旧端点 ipify 连接失败，1.1.1.1 超时。替换端点 v4.ident.me、ipv4.icanhazip.com 在相同测试路由均返回 HTTP 200。
- 候选使用系统 HTTPS 会话与独立 UDP socket。5 秒一轮，路由与睡眠切换沿用系统通知并取消旧代任务。切换 IPv4 端点前，当前 Mac 在系统代理开启、默认 IPv4 物理路由下采样约 130 秒，独立取得 IPv4、IPv6 HTTPS 与 Cloudflare STUN IPv4 映射。观察到约 168–186 ms 的 STUN RTT。最终有效样本窗口为 0% 丢包、约 6.5 ms 抖动。该采样使用生产监测代码与无 Guest 的测试进程，不属于实机游戏或 App 升级验收。
- 最终端点实测分别记录到 25 轮系统代理无 TUN、26 轮 TUN、25 轮完全直连。各模式均持续出现 IPv4 HTTPS 和 Cloudflare STUN IPv4 成功，直连 IPv6 保持未验证。相同监测进程在恢复原设置后重新取得 IPv6。两种窗口尺寸的 App 实拍覆盖中英文与深浅色，三种网络模式有独立原像素截图。
- 固定游戏代理来自历史 Python 启动器的 `PROXY_LAUNCH` 模板。仅迁移有明显归属的历史完整模板。独立设置及修改到无法确认归属的启动命令交由用户保留。已有无代理多人匹配为用户亲测证据。
- DX11 Revision 3 检查实际 Steam 选择、配置、Prefix 绑定和关键文件身份。正常配置使用只读检查。首次、Revision 或文件变化继续验证完整性。用户自选工具为未验证，可从总览恢复推荐。生产工具仍为 Proton-JE + DXMT。
- GitHub Actions 继续复用现有 Native CI、Stable 校验发布与独立 Wine Lab。候选构建受保护，普通过时检查可取消。系统 Swap、VirtIO Balloon 与实验渲染组件仍在研究。

- Stable / Latest 发布了 2026120302。两套 Ed25519 更新清单、arm64 DMG、Core ZIP、完整 ZIP 和校验清单已通过发布工作流。公开 v1.3.0 隔离副本通过直连发现并完成安装，助手确认新版启动、代码签名和发布二进制一致。代理出口的 GitHub 匿名额度耗尽，且第一次安装在交换前回滚。清除同路径的测试进程后重试通过，已恢复原网络配置。[发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.3.1) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47047909569)
- FX 1.9.17 一键启动到舰桥，观察到 DXMT 运行证据。对现有镜像只读核对了 Revision 3、专用 Proton、Prefix 绑定与启动参数。固定代理缺省，FEX 和 DX11 参数保留。普通退出操作未结束该游戏，随后只结束本次测试游戏进程。App 确认退出并触发自动回收，当时没有可回收资源，Swap 读数未变。首次部署、用户自选工具和损坏修复分支沿用自动化证据。未重复多人匹配。

## v1.3.0 总览、网络与内存

v1.3.0（2026120301）为 Stable / Latest。arm64 构建与打包由 Native CI 完成，本地保管的 Ed25519 密钥签署同一份产物。发布工作流验证了公开 DMG、Core ZIP、完整 ZIP、两套更新清单和 SHA-256。总览实拍覆盖简体中文深色宽窗和英文浅色窄窗。FX 1.9.17 实机进入 DX11 舰桥，启动进度条结束后隐藏。SteamOS IPv6 通过总览切换四项运行时值并恢复原值。普通窗口关闭和 Steam 停止未退出本次游戏，测试以本次游戏进程的 TERM 结束。手动和自动回收均报告当时没有可回收的启动器资源。[Stable](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.3.0) · [Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/46932988864) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/46934997810)

相同英文深色宽窗各约 40 秒的整 App 实测中，v1.2.8 内存页为 0.0147% 单核 CPU 和 79.34 MiB footprint 中位数，v1.3.0 内存页为 0.0144% 和 83.99 MiB。v1.3.0 网络页显示 60 分钟范围时为 0.0341% 和 89.49 MiB，观察到 188.52 MiB 的短时峰值，网络共收 82,293 B、发 31,071 B。720 点 Canvas 离屏渲染中位数 0.068 ms、p95 0.157 ms。实际多人与 NAT 类型未验证。系统 Swap 主动回收与实验性 Wine 优化维持原范围。[交接记录](NATIVE_APP_DEVELOPMENT_HANDOFF.md#v130-dashboard-and-release-handoff--2026-12-03)。


v1.2.8 正式 App 的独立安装副本于 13:27（北京时间）通过公开 Stable 入口发现 v1.3.0，完成组件下载、签名和组装验证、原子替换及启动确认。新进程运行 2026120301，二进制与已验签的发布产物一致。首次测试遇到 GitHub 公开 Releases 列表短时未收录新版本，随后遇到本机代理出口的匿名限流。列表收录、限额恢复后重试通过。

## 2026-12-02 · v1.2.8 host memory and one-click launch

The Dashboard uses one workflow progress display and the existing automatic game observation. It starts or reuses FX before resolving live credentials. The memory monitor reads physical capacity and page size once, then uses Mach VM counters, Darwin sysctl and Dispatch pressure events. It samples at 5, 30 or 60 seconds, keeps one rate baseline and applies sustained-load hysteresis. Used memory is estimated from nonpurgeable anonymous memory, wired pages and physical compressor storage. The monitor itself starts no process or SSH session. The manual and automatic actions release the reusable launcher inspection cache when present, recording immediate host readings without promising system Swap release.

Reviewed source candidates at their active GitHub branches on 2026-12-02. Leftovers (MIT, Swift/macOS 14+, Apple Silicon and Intel) and Auto Pause Mac Apps (MIT, Swift/14+, universal) independently confirm the native query pattern. Leftovers also samples process and disk space, while Auto Pause includes process-tree suspension. mac-free (MIT, C/macOS 10.12+) uses native Mach and sysctl with a CLI polling mode. Dusty (MIT, Swift/macOS 13+) uses native VM stats and an advisor and cleanup app. Boost (GPL-3.0, Swift/macOS 14+, universal) includes process suspension and optional privileged purge. mCLEAN (MIT, Swift/macOS 14+) includes app-management heuristics, suspension and extra scanning. The source review did not run these tools or measure their full-app overhead. HD2FXNative uses Apple APIs directly and ships no code from these candidates. See the [project links and licenses](../THIRD_PARTY_NOTICES.md#host-memory-references).

The arm64 Debug build, focused launch and native memory fixtures and ten catalogs passed. Actual Dashboard windows were reviewed in Simplified Chinese dark at 1180 × 800 and English light at 850 × 560. The 30-second control and 30-second native probe windows applied an identical five-second cadence. The probe added about 0.0012 percentage points of one core and 16 KiB physical footprint in that small harness. Individual native samples took 10–86 µs. This measures the sampler, excluding the whole launcher and SwiftUI rendering.

On the same Mac, the Debug candidate started the signed production FX 1.9.17 from a stopped host, used only the intended production image, authenticated and detected the Steam game process and DXMT mappings. The next launch reused the same FX worker, gvproxy and Guest boot while observing a new game PID. Both games were closed through their own window protocol. The launcher then observed exit automatically. Its reclaim log recorded that no eligible launcher resources were held, and Swap stayed at the same value across that immediate reclaim sample. A separate capture copy preserved the disabled auto-reclaim choice across restart and still ran manual reclaim. Only the test-owned SteamOS was subsequently shut down through FX’s ordinary menu.

The preserved 7,740-second game log shows FX footprint falling from about 35,535 to 26,202 MiB and Metal allocations from 7,646 to 1,014 MiB around game exit, with the Guest remaining active and host swap still about 221 MiB in that window. This is game-exit teardown evidence, with no attribution of subsequently retained RAM or swap to any one layer.

The no-visible-VM host sample at 18:01:19–18:02:20 held 3,537.38 MiB of Swap Used and had zero swap-in and swap-out increments. This is a short sample of the restarted user host. Earlier swap growth after FX exit has two separate confirmed intervals. Recalculation from the preserved counters corrects 13:27:08–13:31:03 to 189,548 swap-out pages, or 12.60 MiB/s page-equivalent. The user's two-hour observation with the game closed and FX still active reported 11.84 GB physical compressor storage and warning pressure while swap was only 3.10 GB. No matched lifecycle comparison or retention attribution follows from those measurements.

The isolated Proton-FX Wine backport reached the DXMT bridge. The previous short comparison recorded lower virtual-size growth and similar average frame rates. It did not establish sustained PSS, physical footprint or a frame-time improvement on the production launcher. The backport remains experimental with its independent tool and prefix. No safe Swap clearing or FX-host memory reclamation method has been verified.



## 2026-12-02 · Post-acceptance FX and Proton evidence

- The Mach-O bytes before the code-signature payload in the installed 1.9.15 and 1.9.17 WMTR libraries have the same SHA-256, `297e372b8e37f0d17958914f9a6caf08c105033f46ce8068122359ac7a5f5542`. The two libraries' complete-file fingerprints differ because the code-signature payloads differ. The launcher, libkrun, virglrenderer and both Vulkan drivers have different machine-code sections. Those changes and differences in process pressure remain candidates for a matched run.
- On the original image, 1.9.15 booted DXMT at a Guest display of 1816×1022. The host reported warning pressure and swapped out 23,076 16 KiB pages during about eight seconds while the Guest was idle. We shut down before starting the game. The six sampled stable Proton files still matched manifest hashes after both versions' sequential boots and the 1.9.17 game sessions.
- Post-session inspection found the active DX11 prefix's Wine DLL symlinks resolve into its own DXMT tool. A full system32/syswow64 link inventory found 936 links into the dedicated DXMT tool in the active prefix. The parked older prefix contains 936 links into stable JE and 12 live links into a previously selected GE-Proton tool. None of the six affected filenames occurs in the approved JE inventory. Proton's builtin refresh walks the target tool's template entries, so entries absent in the target can survive a tool switch. Future App-owned transitions should bind the active prefix to the chosen tool identity, archive pre-existing links with the old prefix and validate that active managed Wine DLL links cannot write into a different tool. A lab run needs separate tool files and a separate prefix on the isolated image. These checks do not require making the tool directory read-only. Actual writer attribution and lab runtime verification remain open.

## 2026-12-02 · v1.2.5 live acceptance

On the original shared SteamOS disk, the home workflow detected the three DLL mismatches and completed the approved Proton-JE replacement. An authenticated readback after installation matched all six sampled files, including both manifests, with an intact rollback backup. FX 1.9.17 launched the game in DX11 + DXMT with the regular driver warning confirmed in the game UI. Bridge visuals, W movement and FX-only host playback were observed. Steam's initial DX11 installation delayed game-process detection past 120 seconds. The candidate extends the wait to 240 seconds. On the same disk the updated candidate subsequently completed the home workflow, and FX logged two DXMT game sessions.

The FX 1.9.15 switch preserved the six sampled file hashes and reported a verified full Proton inventory. It initially returned PROFILE_INVALID, then GAME_RUNNING during a later transition. The separate recorded 1.9.15 run used Vulkan and is excluded from the DXMT comparison. On 1.9.17 the game exited while SteamOS remained active. FX footprint fell from 27.2G to 22.6G, and unmapped graphics footprint from about 2459 MB to 179 MB. The Shutdown SteamOS menu powered off the Guest and the FX processes exited, so the stock lifecycle did not provide a persistent FX-only interval. The sampled bridge window recorded zero swap I/O. The Wine lab artifact remains separate from Stable.

## 2026-12-01 · Proton-JE startup recovery candidate

- Read-only ext4 inventory of the affected shared SteamOS disk found 535 regular files differing from the approved Proton-JE inventory. 532 had mode-only drift. Three had different bytes and modes, specifically i386 and x86-64 `winegstreamer.dll` and i386 `wineopenxr.dll`. The two Steam manifests, stable x86-64 `ntdll.so`, entry inventory and package identity files matched. All three DLL hashes match the checksum-verified Proton-JE 20261027b-2 archive recorded as installed on the same disk on November 5. The DLLs are mixed into the stable 20261014-3 directory. The operation that wrote them into the older directory remains unverified. [Proton-JE 20261027b-2](https://github.com/jegglest/proton-je/releases/tag/proton-je-11.0-20261027b-2)
- The old probe required exact files and modes. Its repair classifier rejected the tree because it contained normal `__pycache__/filelock.cpython-313.pyc`, and it also capped the total size at the original payload size. The new classifier includes bounded, owned Python caches in the rollback fingerprint. Replacement still requires the approved archive and full post-install inventory. One-click launch refreshes the inventory when running the general environment setup. The pre-existing graphics-transaction resume path continues to use its scoped graphics worker.
- Follow-up ext4 inspection narrowed the overwrite window. The three old DLLs still occupy their October 26 inodes. Their November 5 ctime and mtime are 18:03:07–18:03:10 (Asia/Shanghai), immediately after the newer tool was extracted at 18:02:25 and Steam logged registration at 18:02:53. The newer directory has separate inodes and its original archive modes. The existing game's prefix exposes symlinks into the old tool for the affected filenames. Wine SetupAPI contains an in-place builtin DLL update path, so a prefix refresh following these links is a plausible mechanism. The filesystem records do not identify the calling process. Both FX builds' graphics helper names DXVK, VKD3D and WineMetal files, with no entries for the three overwritten DLLs. Preserve fresh staging and whole-directory activation for stable deployments. For Wine comparisons, use a tool and prefix owned by the experiment and verify its DLL symlinks stay within that tool before starting Steam. [Wine SetupAPI source](https://github.com/jegglest/wine/blob/7b3ceaf864/dlls/setupapi/fakedll.c) · [FX 1.9.15 graphics helper](https://github.com/fxgl/steamac/blob/862e991347/guest/layer/usr/lib/steamac/steam-gfx-path) · [FX 1.9.17 graphics helper](https://github.com/fxgl/steamac/blob/30db882e36/guest/layer/usr/lib/steamac/steam-gfx-path)
- The active FX process exited before the new process-map sample. During the next ten seconds, macOS recorded ten 16 KiB swap-ins and zero swap-outs, with approximately 25.4 GiB already in swap. A separate preflight still reported warning-level pressure. Earlier FX 1.9.17 evidence recorded a fall in unmapped graphics memory after the game exited while the VM remained active and a return to normal pressure after the FX process exited. A VM-stop sample with the FX UI alive and synchronized frame and memory traces remain pending.
- FX 1.9.15 and 1.9.17 have different installed WMTR hashes. The upstream comparison includes libkrun and display changes. The published WMTR integration patch is a rename with no textual diff. Historical frame rates used different display dimensions and sampled different scenes or time spans. Both local FX versions link libkrun, which links Apple's Hypervisor.framework. Available Apple release notes do not establish an OS regression. [FX source comparison](https://github.com/fxgl/steamac/compare/862e991347...30db882e36) · [Apple Metal accounting](https://developer.apple.com/documentation/xcode/analyzing-the-memory-usage-of-your-metal-app) · [macOS 27.2 notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_2-release-notes) · [macOS 27.2.1 record](https://developer.apple.com/news/releases/?id=11092026d)
- The existing Wine lab artifact was preserved independently of Stable. The startup recovery, same-image FX comparison and lab build all await a suitable real Mac session. [Wine lab build](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/46490051300)

## 2026-12-01 · FX identity verification performance

A live FX 1.9.17 session confirmed DXMT and showed warning-level host memory pressure even with no swap I/O in the sample. FX reported a 25,705 MiB peak footprint and 32.7 FPS average with a 2.1 FPS 1% low during the full user session. This is separate from the controlled historical bridge sample. Process sampling also found Swift SHA-256 work in Guest network identity verification. Streaming CryptoKit produced identical digests with roughly 88% lower CPU time in paired measurements against the exact local binaries. Game frame pacing and Wine leak improvements remain unverified. The Wine workflow runs only on the development branch and its results are separate from the approved stable components.

## 2026-12-01 · v1.2.3 DX11 dashboard and Wine experiment

The Dashboard presents FX, DX11, Network and Multiplayer in one row at default and minimum windows. Both localized native idle windows and the two minimum-size fixture windows were visually reviewed. The card reuses the existing game observation SSH call. Once the launch verifies DXMT/WineMetal, D3D11 and WMTR, its boot/PID/start-time key is compared against the process observed over the existing connection. Missing, exited or replaced processes lose the green state. The game performance preference still controls the selected mode.

The pinned Proton-JE Wine experiment is in `script/labs/build_wine_thread_reclaim.sh`. GitHub rejected adding a separate lab workflow because the current OAuth credential lacks workflow scope. The current host had approximately 14.4 GiB swap at preflight. No new game performance or A/B memory measurements were taken under that condition. Stable uses the existing approved Proton-JE.


## FX 重启图形配置与内存调查

已在 FX 1.9.17 实际复现普通 FX 启动后 Guest 为 Vulkan，以及 v1.2.1 首页接管失败。修复候选在同一测试镜像恢复 DXMT，验证 WineMetal、D3D11 设备初始化、舰桥、移动、菜单和游戏播放。Proton-JE 样本显示 Wine 线程栈映射持续累积。v1.2.2（2026113004）已由正式工作流发布为 Stable / Latest，继续使用既有的已核准 JE。[实机与内存记录](environment/HD2_DX11_PERSISTENCE_AND_MEMORY_20261130.md)

## v1.2.1 DX11 兼容配置与公网出口

- Revision 1 独立于 App 版本。按 FX 路径、镜像文件身份和 SteamOS Guest 绑定实际配置，核对启动参数、应用专属的 DXMT 工具与双工音频。迁移保留个人画质和 Steam 选项。没有明确图形选择时默认 DX11 + DXMT，首次使用仍需确认 FX 的 DXMT 权限。
- 在 FX 1.9.17 隔离盘上，先将 VirtIO 双工受控还原为仅输出，再通过总览一键启动。无版本记录的 DX11 迁移后记录 Revision 1。带游戏 PID 的 PipeWire 播放和采集流同时有信号，宿主 CoreAudio 确认使用实体 DualSense 输入。实机进入舰桥。关闭 FX 后由最终候选从总览重新冷启动，配置回执的字节和修改时间保持一致。
- 宿主实测系统代理和 TUN 同时开启。双栈服务观察到 IPv6，IPv4 专用出口及 TUN 内的 IPv4 TLS 请求仍通过。两个 IPv4 UDP STUN 节点连续无应答，IPv4 绿、UDP 红、联机红。探测发起间隔约五秒，停止后无后续结果。配置文件记录的当时模式为规则代理，IPv6-only 的状态组合通过隔离用例验证。
- 更新提示与下载共用签名组件选择。v1.2.0 已发布 schema 3 Core ZIP 及完整回退资源。旧签名、校验和安装助手边界保留。

## v1.2.0 FX 兼容、宿主网络和自动更新

正式构建为 `2026113002`。测试 Mac 为 M4 Pro、24 GB，在既有 SteamOS 隔离工作镜像上完成 FX 1.9.17 的 DX11 + DXMT 舰桥移动测试（实机候选 `71f80e3`）。新版 FX 通过发布者签名、绑定的只读运行层、ARM64 WMTR、实际 Guest 辅助接口和有效载荷检查。镜像的主机密钥作用域跨 FX 冷启动保留，已保存凭据不因无关偏好修订而丢失。

FX 1.9.16 修复采集停止与启动竞争及冷播放初始化，1.9.17 继承该修复。启动器取消强制仅输出。测试盘旧记录的原配置也是仅输出，实测前在 SteamOS 选回双工，App 随后保留了该设置。舰桥同一窗口采得播放和实体 DualSense 麦克风信号，PipeWire 播放及采集流均与游戏 PID 匹配。冷重启后双工继续有效，FX 再次成功打开同一物理设备，重启后的游戏进程同时产生播放和采集。未做双向多人语音。[FX 1.9.16 音频修复](https://github.com/fxgl/steamac/releases/tag/v1.9.16)

系统代理与 TUN 同时开启时，FX 完全关闭也可验证宿主 IPv4 TLS 和 IPv4 UDP STUN。独立服务实测四轮 0.17、5.21、10.27、15.27 秒，停止后无后续结果。模拟睡眠和唤醒验证任务暂停、旧观察清除和立即刷新。联机灯只反映宿主基础条件。双语总览、简中六页和窄窗均从实际 arm64 Release 复核。

Steam Runtime 4 使用 Steam 管理的 Build 26116036。继续使用现有获准 RF FEX、Proton-JE 和 FX 内置图形载荷。新增上游版本的相关性与保留决定见[兼容组件审计](environment/ENVIRONMENT_COMPONENT_MANIFEST.md#v120-兼容组件审计)。本次没有替换性能组件或比较帧率，三种预设继续保留。

自动更新复用 GitHub Stable 和签名安装助手。实机切换 12 和 24 小时并重开确认设置保留。隔离副本用真实签名 Stable 元数据验证自动、手动检查，模拟到期后重新提醒，跳过后手动仍可发现，并验证关键任务期间延迟提醒。未改动的 v1.1.3 正式 App 副本从公网发现 v1.2.0，实际下载、安装及重启通过，Helper 事务确认构建由 `2026113001` 升至 `2026113002`。公开查询曾遭出口的匿名限流，配额恢复后重试通过。正式 Release 用现有 arm64、SHA-256、Ed25519 双格式和 Actions 流程。GitHub Latest、双语下载入口及十项发行资源的 URL、字节数和摘要已核对。[Stable](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.2.0) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/46339090485)

## v1.1.3 总览与宿主网络

v1.1.3 正式构建为 `2026113001`。总览使用应用级并行检测及同一 STUN 编解码，保留 Guest 诊断独立运行。中英文实拍在 1280×900 与 850×612 点窗口核对。联机卡片的绿色表示 Mac 基础网络通过。检查记录、上游 FX 版本及 NAT 边界见[历史网络审计](audits/HOST_NETWORK_AND_MULTIPLAYER_AUDIT_20261130.zh-CN.md)。

正式 DMG 实装、公开 URL、SHA-256、Schema 2/3 Ed25519 签名及 v1.1.2 实机更新发现均已验证。FX 1.9.17 的新版 DX11 启动在既有版本校验处停止。FX 1.9.15 仍为已验证图形基线，当前修订的全套图形冷启动、物理路径切换、Guest NAT 与实际多人未复验。[正式发布](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.1.3) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/46290257824)

## v1.1.2

正式 arm64 Release 构建为 `2026112908`。中英文各 6 个页面截图取自同一签名 App。使用隔离 FX 1.9.15 实测设置页输入、点击保存、SSH 和 sudo、重启恢复及切回自动后保留手动记录。通过首页在 DX11 启动，确认 DXMT 已加载，舰桥移动和菜单通过。正常退出并恢复测试前的 DX12 配置。官方接口缺失、异常、凭据未生效、权限拒绝及认证失败的回退执行隔离用例。未重测历史 DX12 游戏流程、多人联机或性能。

2026-11-29 · 在 `dev/core` 的 `8b455e9` 之上完成首配与运行环境的四处删除。官方凭据按实际返回判断可用性，系统钥匙串拒绝、异常输出、镜像无法读取和未生效凭据均进入受控回退。自动密码被拒绝后可尝试同镜像不同的手动凭据一次。FX 未启动时保持等待，启动期重试有界。开发阶段复用正式更新信任根和已核准的兼容组件。


正式 Stable 渠道已发布。GitHub 校验工作流验证公开 DMG 和两份更新清单，自动同步双语下载入口。正式 v1.1.1 隔离副本从线上发现、下载并安装 v1.1.2，随后自动重启并确认构建。另一次尝试在替换前中止，旧版自动重启，具体触发原因未确认。[DX11 实机补测](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md#v112-舰桥回归--2026-11-29)

## FX 自动凭据与界面精简

2026-11-29 · 正式标签 `v1.1.1` 位于 `7a0e2b1`，本轮开发基线为同步到 `4253f18` 的远程 main。复用 `bb0bcc9` 的设置页密码管理和 `6aeb2fb` 的 SSH master、同启动周期检测复用。验收候选与正式发布分开。

- 专项 A。通过经过发布者签名校验的 FX 可执行文件调用官方只读密码接口。自动模式优先当前有效会话，其次 FX 已生效的凭据，再用当前镜像的手动记录。手动模式跳过 FX 接口。运行中的镜像以已选 FX 子进程实际打开的文件为依据，停止时参考 FX 已保存的磁盘配置。GPT GUID 与镜像文件身份共同限定凭据与主机密钥，SSH 和 sudo 授权分别核验。加密旧记录在原绑定可识别且实际认证成功后迁移。
- 专项 B。首配页删除高级维护区，运行环境删除连接检测详情和资源详情，保留四张状态卡、检测、手动测试与独立 IPv6。设置按界面、SSH、凭据、更新、运行时、其他设置、关于及鸣谢排列。首个窗口根据屏幕可用区域居中，插画在右侧按比例适配。
- 官方实现核对见 [FX 1.9.15 源码](https://github.com/fxgl/steamac/blob/v1.9.15/host/launcher/Sources/steamac-vm/Provision.swift) 和 [命令入口](https://github.com/fxgl/steamac/blob/v1.9.15/host/launcher/Sources/steamac-vm/main.swift)。本机 FX 1.9.15、1.9.12 和标记为 1.9.9 的副本都返回了包含用户、密码、应用状态和 GPT GUID 的记录，样本为 `applied`。每个调用在限时内返回，未观察到钥匙串授权请求。钥匙串锁定、ACL 拒绝及重签版本仍需按实际结果处理。
- Release 构建 2026112907 在空隔离凭据库从运行环境选择 FX 1.9.15，完成自动 SSH 和 sudo；重复 SSH 复用同一 master。实际并发 SSH 与 sudo 各两次请求也分别返回同一结果。macOS 对隔离候选的宗卷访问经用户确认。FX 官方接口实测无额外钥匙串授权请求。
- 同一 FX 1.9.15 和 SteamOS 测试盘从总览启动到 DX12 舰桥并实际移动，期间确认了一次游戏自己的驱动提示。手动模式以实际认证生成加密记录，隔离 App 重启后自动读取并连接。选中已停止的其他 FX 只显示等待，回选后重新连接。在带有相同 GPT GUID 的 APFS 克隆上，手动模式没有继承原盘记录，自动模式获取 FX 凭据并完成 SSH 和 sudo。恢复原盘后，最终构建从停止的 VM 发起冷启动并观察到舰桥。启动曾出现 Steam 的另一设备会话提示，取消了启动器等待。原生完整回归和十八项双语文档检查通过。实机细节和截图保留在本机审阅包。



> 2026-11-29 · 候选 `2026112905` 完成回切 DX11、舰桥和前台播放信号验收。保留原 FX 偏好域中的 CPU、内存和窗口尺寸。此前 `2026112904` 同盘恢复后重新进入 DX12 舰桥。实体麦克风及双工仍待测，故障用户样本未复现。[详细证据](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)

> 2026-11-29 · 最终候选 `2026112904` 在隔离 FX 1.9.15 实机进入 DX11 舰桥，移动和菜单通过。完成设置页 SSH 认证、独立 sudo、App 重开后复用及同盘 DX12 恢复，最新渲染比例与其余非 TAA 设置逐字节保留。完整验收范围和未验证事项见[成功环境基准](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)。

> 2026-11-29 · v1.1.1 候选在 `dev/core`。基线 `ce92762` 直接继承 `5886b11`，正式核心差异为隔离 SSH 转发端口分配与重试。PR #22 冲突整合 `57f2e75` 的重合并差异集中在 Content、首配、日志和设置视图，SSH/sudo 的双角色服务已在此前存在。源码证据确认旧 Prefix 设置复用和重复检测，用户卡在过场后的原始原因仍未复现。[成功环境及接续记录](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)

> 2026-11-28 · v1.1.0 Stable 源码整合至 `main`，正式构建 `2026112801`。继承 FX 1.9.15 的 DX11/DX12 实机验收，加入隔离 SSH 转发冲突重试。[成功环境与验收](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)

> 2026-11-28 · `dev/core` 候选已在 FX 1.9.15 测试盘通过双向切换及已有游戏环境的 DXMT 首次配置。DX12 恢复原环境并进入舰桥，DX11 回切复用隔离工具和 prefix，舰桥操控、菜单与声音通过。运行中恢复被拦截，退出游戏后可重试。[成功环境与验收](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)

> 2026-11-27 · 正式 v1.0.8（2026112703）为 GitHub Stable / Latest。受保护 FX 1.9.9 母本已建立并多次验证恢复。v1.0.8 修复 Steam 排队入口和 RF 复验，正式首配及 v1.0.7 组件级增量升级均通过。详见[基线验收](testing/FX199_FRESH_USER_BASELINE.md)。

> 2026-11-22 · Dashboard V003 已在 PR #22 的整合候选上验证。见[整合报告](Dashboard_UI_V003_Final_Integration_Report.md)及[六页滚动数据](images/reviews/dashboard-v003/scroll-audit.json)。


> **开发协作规则（2026-11-16）：** 长期分支为 `main`、`dev/environment`、`dev/ui`、`dev/core` 和 `legacy-script`；按 [AGENTS](../AGENTS.md) 及 [功能索引](FEATURE_REGISTRY.md) 先核对对应分支、实际代码和现有证据，再增量开发及更新交接。每个固定开发分支最多一个常驻工作树；历史工作区和未合并成果保留，临时分支须事先获得用户授权。自动更新、发布安全及用户数据保护不因额度优化而降低。

> **当前入口（2026-11-16）：** 以 [功能索引](FEATURE_REGISTRY.md) 和当前 Git/代码为准。v1.0.4（2026111601）已按用户明确决定发布，PR #14 已合并，标签指向 `6987fae`；真实跨版本应用内升级、升级后自动重启及生产环境失败恢复均未验证。`fix/first-run-ssh-access` `c32ce24` 为未合入的开发分支，RF 实际打包、新镜像安装和许可待验证。以下 2026-11-14 章节为历史阶段记录；旧的“main 仅内存凭据”“无正式更新包/服务关闭”等判断不能用于当前主线。后续先核对远端和索引，再按范围更新索引与本交接。


> 2026-11-14：品牌与首页五卡 LED 已整合，状态矩阵及中英文真实 Debug 截图完成检查；真实 EAC／联机成功仍未确认。

> 2026-11-14 日志与启动候选：为启动流程记录有界脱敏事件、任务 ID、耗时及本地时间显示；失败隐藏旧进度。FX 1.9.9 的只读状态与日志更新已验证，日志与首次配置页双语截图已更新；完整启动/EAC/游戏画面尚待验收；以当前任务分支和测试结果为准。

更新：2026-11-14（Asia/Shanghai）。入口：[交接](NATIVE_APP_DEVELOPMENT_HANDOFF.md) · [规则](../AGENTS.md) · [文档索引](README.md)。

## 当前交付：品牌与首页 LED 整合（2026-11-14）

- 已通过系统代理 fetch，远端 main 基线 `a99e1d35e42cd5423372ba909f53ff18a538cae1`，确认应用更名已合入。独立 `integration/brand-led-20261114` 工作树无冲突挑入 LED 候选 `58df1a8`，保留其他工作树与未提交成果；脏工作树补丁及未跟踪归档位于 `Backups/brand-led-20261114`。
- 首页保留 FX、虚拟机、Steam、EAC、联机。共用可测试状态映射：绿色仅表示已观察的进程或通过 Guest 身份验证的连接；进行中黄色、明确阶段失败红色、缺少／过期证据灰色。EAC 与联机无独立成功探测，保持未验证；不从游戏进程、菜单或单人记录推断。修复英文虚拟机标题截断，复用十语言现有 VM 文案。
- 最终整合源码 arm64 Debug 构建通过；真实隔离窗口中英文各十张采集审核，README 引用十四张来源／哈希门禁通过。截图来自 Debug 0.1.0 (2026111401)，不是正式 v1.0.0 的截图。
- 专项验证：55 项首页状态矩阵、23 项启动／GUI 状态回归、十语言静态资源、8 项本地化负例、10 种 bundle／App 品牌一致性、11 项截图门禁负例、15 项文档检查；详见本工作树 `native-app/evidence/`。矩阵检查调用与真实视图相同的映射，属于隔离输入检查，未执行真实 FX／Guest／游戏验收。
- 双语 README／CHANGELOG、截图来源和十语言资源同步；改动归属 Unreleased。正式 v1.0.0 DMG、标签与 GitHub Release 未改动。源码提交及远端确认以最终 Git 输出和 `git log` 为准，不在文档中循环填入自身 SHA。
- 推送前再次 fetch 得到 main `b789642fdb4eadb1d80c6578409e2a5044436fcb`（含同一 LED 候选及 8 项优先级检查）。合并保留远端历史；使用本轮 55 项共享证据映射矩阵替代较窄检查，保留已审核截图及双语页面展示。最终 App Swift／本地化资源与本轮已构建、采集的源码字节一致。其他活动工作树继续原地保留，本轮未写入。
- 待用户实机验收：EAC 加载、多人联机、真实运行状态变化和自动更新完整闭环；下一步仅在明确授权后测试对应项目。历史章节是阶段记录，以本节与最新 Git 为本轮进度。


> 最新远端核验：本轮 `git ls-remote origin refs/heads/main` 已确认 main 为 `954f88e500efc3f59630ccba2968c53cf0405cc4`，状态管理/交接规则已成功推送。此后本文件仅追加本次同步结果；最终文档提交 SHA 用 `git log -1 -- docs/DEVELOPMENT_STATUS.md docs/NATIVE_APP_DEVELOPMENT_HANDOFF.md` 查询并核对远端，避免自身 SHA 循环。
> `integration/native-app-consolidation` 的 `41af2ef890e10e7d636ef31205a4fc3c03845536` 也已普通推送 GitHub，作为候选备份，**尚未合并 main**。下文网络失败说明是先前尝试的历史记录，已被此次成功同步取代；其余截图/差异/更新闭环阻塞仍成立。


## 权威与基线

GitHub main 的源码、AGENTS.md 和本文件/交接文档是权威。聊天不代表进度。最后已知 main：`478d2bfdf0b75b92aaaf7516e5ddcd10d03309af`；本次文档任务不引入未通过门禁的候选代码。网络同步结果需以最终 Git 命令为准，不由本文假定。文档提交 SHA 用 `git log -1 -- docs/DEVELOPMENT_STATUS.md` 查询；接续前 fetch 并核对 origin/main。

## main 已实现（不等于全部实机验收）

| 功能 | 当前实现/边界 |
|---|---|
| 原生界面 | SwiftUI + 窄范围 AppKit，统一 AppState、TaskManager、Native Core；十语言资源、日志与主题 |
| FX | 有界发现、手动选择、签名/文件完整性、目标身份与配置绑定；不能以安装存在推断运行就绪 |
| 启动/首次配置 | 受保护的 FX/SSH/Steam/游戏启动、Guest 识别、部署计划/回执/恢复；候选审核失败必须阻止 |
| FEX/Proton | FEX 能力与候选构建/审核路线、固定 Proton-JE 校验和配置；禁止恢复未知组件 |
| 凭据 | SSH/sudo 独立会话内存、身份绑定及脱敏；main 尚无候选的 AES-GCM store |
| 网络/性能 | IPv6 显式预览/应用/恢复，CPU/RAM/Vulkan 配置及备份；真实兼容矩阵待验收 |
| 更新 | GitHub Release 检测、签名 manifest/下载与 Sparkle；生产分发和完整替换闭环未验收 |
| 构建 | arm64 本地 Release 与包结构检查脚本；ad-hoc 不等于公证/正式发布 |

模块定位见交接文档；历史细项在 FUNCTION_MIGRATION.md，不将其 2026-11-03 状态扩大为当前验收。

## 进行中：全分支整合候选

`integration/native-app-consolidation` 本地 `41af2ef`，尚未合并 main。来源包括 release/v1.0.0-integration、品牌提交 `6e93460`、recovery 的独有探测。已提交共享配置/启动、加密凭据、十语言品牌、更新归档绑定、配置更新源一致性修复。此前推送超时；远端持久化未确认。

源码交付 commit `cd27baa378f3fedb09153c1468bc6a03bbdefb26`（之后的文档提交以 Git log 为准，不将报告提交当构建源码）。本地候选版本 0.1.0；交付目录 `绝地潜兵脚本/APP 版本/Consolidation-20261114-cd27baa`。无公开 Release/标签创建。

备份在 `绝地潜兵脚本/Backups/consolidation-20261114-120725`：各 Worktree 暂存/未暂存 binary patch、未跟踪归档及 refs/log。部分克隆缺历史对象且网络失败，完整 bundle 未成功；不可删除原仓库。development、recovery、release-preparation 脏成果保留，独有差异尚未全部复核。所有活动分支/Worktree 与 legacy-script 保留；本阶段删除数量为 0。

## 已知问题、未完成与优先级

1. **P0：完成整合审查。** 核对候选和三个脏 Worktree 的独有差异、部署安全边界、更新安装失败回滚，不覆盖现有成果。
2. **P0：修复截图验收缺口。** 候选 UI 指纹与旧截图不匹配；完整 run_checks 门禁失败。真实十语言截图、菜单/Finder、文案与裁剪复核未完成，禁止只改指纹冒充通过。
3. **P0：可信更新闭环。** main 尚无候选的归档路径安装接入/更新源修复；候选生产公钥/feed、真实安装/失败恢复/重启仍待验证。不得关闭 SHA-256/Ed25519。
4. **P1：认证及部署实机矩阵。** 新 Guest、独立 SSH/sudo 密码、凭据更新/重启、身份漂移、FEX 自定义/官方版本、恢复及 Proton 缓存重试。
5. **P1：游戏/网络/性能验收。** 真正菜单、单人和多人分别记录；IPv6、FX 版本及 CPU/RAM/Vulkan 实机配置矩阵。历史菜单记录不证明当前包成功。
6. **P2：SteamOS 安全停止/重启。** 缺少可靠后端，保持不可用；不以强杀替代。
7. 所有必要门禁通过后从最新 origin/main 验证合并，再普通推送；保留清理建议，下一阶段才讨论删除。

本轮禁止修改真实 FX/FEX/FEXRootFS/Proton/Steam/macOS 网络，不启动游戏，不发布 Release。实机项目统一标记“待用户实机验收”。

## 测试证据与局限

下列是上一轮候选的本地证据，不是本次 main 重跑：arm64 Debug/Release、ad-hoc 包结构/资源/签名通过；十语言静态及品牌检查通过；SSH 37、privilege 30、network 66、Native Core 100、integration 27、identity 19、launch 23、session credential 29、encrypted credential 31、performance 15、selection 20、deployment 150、update service 36、update manager 23、FEX runtime 9、ZIP 7、docs 15 通过。

完整检查仍因截图门禁失败；功能检查是单独越过该文档门禁运行，不能表述为完整测试全绿。临时 runner 收尾还曾报告 FileNotFoundError，功能测试输出已保留。秘密扫描命中两处生成假凭据 fixture，不能把整个扫描写成无条件 PASS。Python 是隔离/静态测试；App 使用 Swift Native Core，不包含 Python 运行时。

证据：候选 `docs/development/NATIVE_CONSOLIDATION_20261114.md`（未合 main）、候选 worktree 的 `native-app/evidence/` 及交付目录。机器路径不是远端可用性的证明；下次需在实际 commit 重跑必要检查。

## 本次状态管理交付

建立两个当前入口并更新 AGENTS v1.2.19；整理旧开发指南的架构/构建说明，双语 README/CHANGELOG 加入口。纯文档改动，无 App 文案、界面资源或截图字节变化，十语言无需新增键；执行文档、链接、截图路径和 diff 检查，具体结果见本次 Git 提交/最终执行记录。

本次文档验证：双语文档检查 15/15、14 个截图引用的路径/来源/hash 检查、当前入口本地链接检查与 git diff --check 均通过。未更改 UI/本地化资源，未重编译 App。fetch GitHub HTTPS 连接超时；远端更新未确认，必须在网络恢复后重新 fetch/核对并普通推送，不得声称已上 GitHub。

## 本轮交接补充

本轮起点本地 main 为 `3e0539d`，远端仍仅最后已知 `478d2bf`；未完成全分支晋级。AGENTS v1.2.20 已将互相冲突的 Python Bridge/Keychain/旧阶段专用要求收敛为当前长期规则。模块边界、尚未整合分支、实际字节差异及可执行验收标准已补入交接。重新验证现有 cd27baa 候选 App 的 strict/deep 签名通过，未重构建、未修改真实环境。

## 继续整合检查点（2026-11-14）

候选已合入 main `50f3ecae9fd545bc6aacbda6c4665f089db64feb` 的规则/文档，保留双方 README/CHANGELOG。新增安装边界缓存重验（SHA-256、Ed25519、ZIP 路径和拒绝符号链接），增加下载后篡改/链接测试。更新服务 39 项、更新管理 23 项及 ZIP 7 项隔离检查通过。未完成 Sparkle 实际替换/失败回滚/重启隔离闭环；不得将重验测试称为安装闭环完成。

已从当前候选新建 Debug 构建并启动隔离捕获副本，禁用凭据加载和 Guest 操作。捕获未产生请求，CUA getApp 接口 timeoutReached；截图未通过，不改写 provenance 或视觉 PASS。main 晋级继续阻塞。实际最新代码/构建提交通过 Git 和 SOURCE-COMMIT.txt 核对，cd27baa 仅保留历史。App 版本维持 0.1.0，构建号更新为 2026111401。

### 新候选交付与截图后续

最新 Release 源码 `4e104b7936fc20e2e7a5ef763f9ea4af6163525c`，0.1.0 (2026111401)，arm64，source_dirty=false。输出：`绝地潜兵脚本/APP 版本/Consolidation-20261114-4e104b79/HD2FXNative.app`，ad-hoc/资源/来源检查通过；不是 cd27baa 旧包，也不是已合入 main 的包。此前“未产生请求”的说明只适用于首次英文尝试：中文随后捕获成功，原图在候选 worktree `native-app/evidence/capture-resume-zh`，dashboard/settings 已视觉查看，其他图片及英文/其余语言尚未完成审阅。未改写截图 manifest。完整截图门禁依旧失败。

本轮更新测试已通过，不等于 Sparkle 安装/回滚/重启闭环通过。main 仍保持 50f3eca，整合尚未结束；候选已合入 main 的规则，AGENTS v1.2.20 本轮无需规则变更。下一步先解决英文捕获/全语言审阅，再完成真正隔离安装闭环和独有分支差异审查，不能继续以补文档代替这三项工作。

## 跨机器接续检查点（2026-11-14）

已 fetch：main 为 `50f3ecae9fd545bc6aacbda6c4665f089db64feb`，整合基线 `78a9eca99f4475598b77bce0a2de35e93c693197`。新工作树 `Worktrees/HD2-Native-consolidation-resume`；24 个注册工作树中仅 full-audit 有修改，原地保留并将 HEAD、暂存/未暂存二进制补丁及未跟踪文件归档到项目目录 `HD2-native-resume-backup.cTKVBdE4`（私有权限）。旧交付路径位于另一台电脑。

本机源码 `8f4c39601ccc680606bb8b77916f2e952a9b15ce`：隔离捕获工具支持十语言，修复首页整秒时间戳未转换为上海时间。英文及简体中文各七张 README 图来自同一源码的本机 Debug 0.1.0 (2026111401)，完成视图审查和哈希门禁。其余语言的截图、菜单/Finder、窄窗口及动态错误文案仍需审阅。十语言静态资源均为 620/620。新 arm64 ad hoc Release 候选在 `HD2-App-Builds/Candidates/Consolidation-20261114-8f4c396/Products/HD2FXNative.app`，资源、签名、架构与来源核对通过；没有替换已安装 App。

已对照四个未成为祖先的远端 Native 分支：品牌分支的 InfoPlist 本地化文件与候选字节一致；recovery 核心 FEX/Proton 与候选一致，候选另有 SSH 进程隔离、流程重置和性能范围保护，保留较简洁的 FX 卡片，未合入 recovery 固定版本/内存展示。release 分支与候选核心差异为候选额外的 FEX helper 注册检查、启动前能力重验及更长的首次启动等待。release-preparation 的早期更新预检保留在候选，候选新增缓存边界重验、加密凭据和共享首次配置。旧分支与另一台机器的脏成果继续保留；本机 full-audit 未提交差异及异机未跟踪文件仍需逐项处置。

更新服务 39 项、管理器 23 项、资源 5 项、发布历史 10 项、ZIP 7 项通过隔离检查。仍需用独立签名测试 feed 和临时 App 路径验证 Sparkle 自身下载、解压、替换、故障回滚与重启；当前没有完整安装验收。main 不晋级，真实 FX/FEX、Steam、EAC 和联机均未执行。

补充验收：未跳过任何门禁的 `native-app/script/run_checks.sh` 退出 0，共 547 项 Swift 功能检查通过，另含脚本内静态和 Python 检查。十语言各捕获 10 张真实窗口，已浏览页面布局及语言；[捕获清单及哈希](development/NATIVE_UI_CAPTURE_20261114.json)，原图保存在本机候选工作树 `native-app/evidence/resume-current`。长侧栏标题在部分语言会换行；FX 管理和设置图有滚动下方的内容。菜单/Finder、狭窄窗口、错误状态和翻译自然度仍未完成全部验收。

本机 full-audit 的未跟踪加密存储源码与候选字节一致，其凭据测试已被候选的扩展版本覆盖。独有的任务队列续接测试依赖仅该工作树有的 API；候选使用统一环境流程，未搬入旧任务续接。保留该工作树中的 Guest 停机/重启、Proton Guest 缓存续传及 FX 独立性能域实现：分别待隔离生命周期、下载并发/缓存和配置恢复审核，不直接启用。其余旧机未推送文件仍不可在本机核对。Release 候选的生产更新配置为关闭；不通过启用生产源来做故障测试。

## FX 1.9.9 测试机实机验收（2026-11-14）

- 测试 FX 实际路径为 `/Applications/FX Steam Launcher测试用.app`，Bundle ID `es.fxgam.steamtc`，live 进程打开 `steamos_test.img` 并经候选自带 gvproxy 监听 `127.0.0.1:2223`。正式 1.9.12 的 Bundle ID 为 `es.fxgam.steamac`，配置指向独立 inode 的 `steamos.img`，检测时未被打开。
- 已创建测试盘 APFS 写时复制备份和测试偏好导出，位置 `/Volumes/Thunderbolt2TB/FX199-acceptance.Hf7i5ujA`。测试 VM 在比较期间启动，cmp 报原盘与备份不同，备份未达到恢复验证标准。历史清理回执仅用于识别范围，本次没有执行删除或还原，也没有更改 IPv6。
- 通过候选 GUI 启动 FX，已看到启动成功、SteamOS SSH 连接成功、首次配置检测。沿用已有加密凭据，未覆盖或清空凭据，因此尚未验收真正新用户的首次保存或重启后恢复。FEX 通过文件与架构检查，来源未验证，App 出示指纹并请求一次显式同意，停在兼容性执行探针之前。sudo、环境部署、Steam、游戏进程、主菜单、单人任务及多人均未验证。现场截图和进程证据保留在备份目录。
- 在源码 `6a518f09ce7ffb29b744f8d89d14634a0f5a6fdf` 重跑完整检查及更新专项成功，构建独立 arm64 ad hoc App `HD2-App-Builds/Candidates/FX199-20261114-6a518f0/Products/HD2FXNative.app`，版本 0.1.0 (2026111401)，资源、架构和签名校验通过。现场 GUI 使用上一份 `8f4c396` 构建，二者 native-app 源码无差异。此次无 App 源码或十语言资源变更。

### FEX 来源核验修订

实机重新核对了 FX 1.9.9 的测试盘和 2223 监听，正式盘未打开。代码改用预检返回的同一份文件树指纹匹配安装审核回执，并在运行探针之前重新计算和比对，避免两次独立读取得到不同文件树时错误继承信任。回归用例分别验证匹配与不匹配。现有 FEX 尚无已验证的对应回执，仍需可信上游完整安装清单或经审核的替换件，不能将当前指纹直接加入信任。未重置测试盘或配置，后续 sudo、部署和游戏阶段均未执行。

独立 arm64 ad hoc 候选位于 `HD2-App-Builds/Candidates/FX199-provenance-20261114/Products/HD2FXNative.app`，源码 `d40975e2dbde9ec2803cf43240df1be70cc2da6a`。可执行文件 SHA-256 为 `db3e927fed60a38a81f1b19ca61dc8b18c4d8be797d84e4cbcb995c11ded61cf`。此构建用于验证来源逻辑修订，正式验收交付与构建号升级待完成。


### FX 1.9.9 RootFS 启动排查

13:39 启动已生成指向 /usr/share/guestos/fex-mesa 的配置。测试 Guest 证实该目录的 provider 文件与 x86-64 loader 存在。失败子进程在 pressure-vessel 后报告 RootFS 为空。新增 Guest 侧先决条件检查及缺失 loader 回归测试，未改变真实 Guest 配置。下一步使用同一次启动中的容器内环境和实际 FEX 配置定位丢失点，完整游戏验收仍阻塞。此检查仅覆盖 SteamOS 默认 provider，不建立容器内就绪证据。

### FX 1.9.9 容器 RootFS 对照实验

在测试 Guest 用 Steam 的 FEX wrapper 与 Steam Linux Runtime 4 执行动态 x86-64 探针。原始 emulator.json 的 container_environment.FEX_ROOTFS 为空，进入容器后覆盖外层传入的值。只在临时 FEX 副本把该值设置为 /run/gfx/main，容器收到正确值并且动态探针退出 0。核对测试盘和 Guest machine ID 后同样修改测试 Guest 的 emulator.json，原件备份于 /home/steamos/.hd2-rootfs-backup-sfvym6ou，实装探针退出 0。游戏菜单仍需单独验证。文件变动会改变 FEX 文件树审核指纹。App 尚未自动应用此修复，后续需要版本与目标绑定的部署/回滚及容器内探针。


## FX 1.9.9 RF 恢复及 GUI 启动（2026-11-14）

本轮实际证据见 [修复报告](environment/FX199_RF_REPAIR_20261114.md)。正式盘未写入；测试盘十文件有完整备份及回执。GUI 启动/EAC 引导/游戏进程窗口通过，主菜单或飞船由用户确认，单人/多人按用户选择未测。下一步完成新 UI 截图、回归和内部候选；自动更新真实安装闭环与玩法门禁未过，不发布公开 Beta。当前任务分支以 Git 实际 HEAD 为准。

最终内部 RC：1.0.0 (2026111403)，干净构建源码 `4119d65e64468afaa763cf8ffc134a34786bb83f`；DMG `/Volumes/Thunderbolt2TB/绝地潜兵脚本/HD2-App-Builds/Candidates/FX199-RC-20261114-2026111403/HD2FXNative-v1.0.0-macOS-arm64.dmg`，SHA-256 `59730d98f3a4c358ca335da481d170f57c452d075728441147aa38723c50a478`。arm64 Release、ad-hoc、资源/秘密扫描、DMG 校验/只读挂载/安装副本及卸载后实际进程启动均通过。最终完整核心检查 549 项及更新专项通过；末次仅补面板重试入口并重新 Debug/Release 编译，未声称重跑全部核心测试。终态按钮动态交互、真实更新安装/恢复和单人/多人仍待验收；不发布、不合 main。源码分支 `fix/fx199-verified-rf-20261114`，远端以实际 ref 查询为准。


## 用户授权 main 合并（2026-11-14）

用户已明确授权将 FX 修复与 UI／凭据／更新安全候选合并 main 并推送。以最新 origin/main 0eb1f3e 整合候选 7a16400；保留 main 已发布 v1.0.0 的下载入口和发布说明，旧记录中“不合 main／尚未发布”仅描述当时阶段。GitHub API 已确认现有 v1.0.0 为公开稳定版，资产与候选同一 DMG。本次不发布、替换或删除 Release、tag 或安装包。保留全部真实玩法、sudo、凭据及更新完整闭环的未验收限制，不因源码合并而升级状态。

集成冲突仅涉及双语 README/CHANGELOG；Native 代码及资源与已验证候选逐字节一致。full-audit 工作树的未提交成果未改动，其补丁和未跟踪文件另存 Backups/main-merge-20261114。main 工作树原本干净；合并通过必要检查后普通推送，实际提交/远端状态以 Git 为准。

本次 main 整合验证：Debug 构建通过；完整 run_checks.sh 及更新专项均退出 0，549 项 Swift 核心回归通过，更新服务 39／管理器 23 及归档相关检查通过；十语言、14 图来源、双语文档、diff 与暂存秘密扫描通过。整合期间保留远端后续 fa82837 的 README 排序与凭据说明；源码合并不等于新增实机验收，也不重建已发布 DMG。

## 自动更新隔离候选 · 2026-11-14

基于远端 main `cd42dca30c85d5762c5f7cad9270850dc78d4e3d`，独立分支 `feature/native-auto-update-20261114`。候选将「下载并安装」接至既有校验下载再交给 Sparkle，并使原生检测/下载时的取消入口可见；无新增翻译键。现有生产公钥、服务和分发就绪标志仍为空/关闭。v1.0.0 标签配置亦如此，因此该旧版不能安全地自动引导到新信任根，需可信手动安装一个已配置公钥的引导版本。

候选未完成：Sparkle 仍会另行下载并可能弹确认；真实隔离升级、故障注入、重启确认、安装后自动回滚、正式签名密钥和发布链路未完成。不能当作可发布的自动更新功能。不得覆盖 v1.0.0、发布 v1.0.1 或修改游戏环境。接续先设计可信引导及独立辅助程序恢复协议，再进行隔离端到端验收。具体验证和源码 SHA 以本分支 Git 记录及最终报告为准。

截图门禁因更新界面源码变化而失败；中英文真实截图尚未重拍及复核，不应视为已通过。

## 应用名称统一 · 2026-11-14

简体、繁体名称与其他语言英文名称已统一；保留内部 App 文件名、Bundle ID 和数据位置。v1.0.0 更新服务未配置，不能据更名推断自动升级可用；实际升级验收仍待完成。截图为历史构建，更新后的真实截图待采集。

首页 LED 整合：品牌 main 已包含，状态颜色组合隔离验证，中英文首页 Debug 截图已更新；其他页面截图待复核。EAC/联机未做实机验证。

未完成：LED 八种布尔组合仅验证纯逻辑优先级，未完成真实状态注入的界面颜色矩阵及运行时动态验证；FX/Steam 进程检测仅显示灰色“已检测到进程”，不能当作完整就绪。完成矩阵及审核后才可晋级 main。

## v1.0.1 更新接续 · 2026-11-14

已整合包含品牌及 LED 的 main b789642；保留既有更新签名和 ZIP 检查。候选版本 1.0.1/build 2026111404，公钥固定在 Updates.xcconfig。独立 update_signing.swift 以仓库外 0600 文件管理私钥，不访问 Keychain，不打包到 App。原 prepare_native_release.sh 为历史 Keychain/Developer ID 路线，本轮未执行，不适用于本次无 Keychain 交付。

未完成：重复下载/确认消除、独立安装和健康确认/回滚协议、真实 1.0.1→1.0.2 升级及故障矩阵。仅配置公钥不代表服务就绪，保留服务关闭。未发布 Release、未晋级 main。截图与真实安装仍需完成，草稿 PR 必须保持未合并。

本轮验证：1.0.1/2026111404 arm64 Debug 构建通过；更新服务39、管理器24、资源5、历史10、ZIP7检查通过；文件签名工具验证通过；十语言596键、双语文档15项及 App产物秘密扫描通过。真实中英文截图驱动运行成功，但更新区域滚动位置错误，截图待修复重采集。真实安装/回滚未执行，不能晋级 main。

## 独立安装助手候选 · 2026-11-14

Swift 服务保留签名清单原始字节和签名，将已经下载的 ZIP 交给单一 Helper。Helper 从当前 App 读取固定公钥，用复制到私有事务目录的归档复验 SHA-256、Ed25519 和 ZIP 结构，然后提取并校验 App 签名、版本、Bundle ID 和公钥连续性。旧 App 在 Helper 提示准备就绪后正常退出。Helper 使用同卷原子交换保留旧包，新 App 主窗口可见后写出本次启动令牌。未收到令牌或进程提前退出时恢复旧包并确认其启动。事务日志保存在安装目录旁。Sparkle 运行时的安装入口移除，历史打包和框架依赖保留。

隔离测试使用临时密钥和实际 ad-hoc 签名的 AppKit 测试包，不读取正式私钥或用户数据。Helper 若被强制终止，现场、日志及交换后的旧包会保留在 .HD2FXNative-update，后续安装会拒绝覆盖。自动接管中断事务、真实启动器单击跨版本升级和用户配置保留验收仍待完成。生产服务继续关闭。

PR #4 已发布隔离签名更新测试包 v1.0.1-update-test.1 和 v1.0.2-update-test.1，稳定版服务保持关闭。真实设置页升级须以下载日志、启动确认及设置对比验收。

2026-11-14：隔离 GitHub 更新已实测保留真实 FX 测试路径、语言和主题。实际低空间卷、不可写安装目录及中断恢复通过。v1.0.1 构建 2026111406 使用 GitHub Releases 稳定渠道。


## 新镜像首次配置实测 · 2026-11-15

在 steamos-1.img / FX 1.9.9 上，从真实 Debug App 首次配置页点击自动配置。准备 FX、SSH 凭据复用及 Guest 身份核对通过，环境检测返回 FEX_PROTON_INTEGRATED_UNVERIFIED，界面显示具体阻塞并保持配置未完成。未进入下载或 Guest 配置写入，未启动游戏。沿用既有 Proton-JE 下载、校验及安装器；本次未实际执行该安装器。Proton 内置 FEX 的版本、Config.json SHA-256 和库哈希进入只读快照。尚无适用于该结构的经过验证的完整 FEX/RootFS 部署方案，因此不能将首次配置标记成功。十语言文案沿用前一提交，11项 FEX 探针检查、arm64 Debug 构建及双语文档检查通过。当前实际 App 屏幕验收为阻塞路径。


Runtime 自动安装恢复候选：见 docs/testing/NATIVE_FIRST_RUN_ACCEPTANCE.md 的 2026-11-15 Recovery candidate。保留原 6 个未提交文件并备份；Runtime/FEX 本地事务完成，Proton 下载安装、Steam 设置及受控重启已执行。重启后 FEX 与 RootFS 注册回到原版，最终 VERIFY_FAILED，重复配置明确阻塞于 FEX_KNOWN_LAUNCH_INCOMPATIBILITY。未达到 100%，不可宣称公开一键安装完成；RF 再分发及跨重启持久部署仍阻塞。


## 启动诊断进度（2026-11-25）

`dev/core` 基于正式 1.0.5（`b19f23e`）。启动工作流以同一 UUID 关联阶段和失败，Guest 返回 Steam 派发命令退出码。该退出码只描述命令，游戏窗口、游戏进程退出原因和五分钟运行仍需真实 Guest 证据。本机已备份并尝试安装正式 1.0.5，尚未获得关联的实际点击与 Guest 日志。公开 RF 制品和干净镜像验收仍待完成。

正式 1.0.5 本机打开失败。macOS 27.2.1 崩溃报告为 DYLD，Sparkle 已嵌入但 App 和框架均为 ad-hoc hardened runtime 签名且都没有 Team ID。本机回退至备份的 1.0.4。候选发布门禁拒绝 hardened runtime 与 Sparkle 签名队伍不匹配的制品。正式重打包及正常打开验收仍待完成。
