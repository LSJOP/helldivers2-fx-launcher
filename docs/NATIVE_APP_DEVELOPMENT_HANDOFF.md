# 绝地潜兵2 FX启动器接续开发交接

## v1.6.0 Dot 候选 · dev/dot

- 云端候选更新已关闭，正式分发信息未改。此分支只向 `dev/core` 提交 PR。候选 Actions 的组件报告基于实际构建产物；不把内部包省略的载荷算作节省。
- 共用部署 Profile 的兼容版本入口采用语义版本回退；版本号不阻止部署。FX 1.10.0 上游文档确认独立 DXMT 工具、统一着色器缓存和 Guest 内存归还，1.10.1 修复上游复现的 DXMT 退出问题。这些变化不是本项目失败的已证实根因。当前手动回收仅清理 App 自身缓存，不修改 Guest 原生回收，不将 Guest 内存归还写成 Swap 释放。
- Mac 接管时使用隔离镜像检查：多个本机 FX 的一次发现、重启恢复及各镜像状态，1.10.1 的实际失败阶段或部署结果，检查环境只处理缺失项，配置后的冷、热启动，DX11 舰桥进入并正常退出，原生内存策略及中英文 FX 卡片。冷启动 Proton-FX 仍使用原有可回滚的图形事务；禁止把云端夹具、进程存在或上游修复写成游戏验证。不跑联机、性能矩阵或无关升级。

## 当前 v1.5.1 Stable · 2026-12-05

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
