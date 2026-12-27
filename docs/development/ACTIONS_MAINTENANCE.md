# GitHub Actions 资源维护

Actions 临时工件不是发布归档。根据用途在现有 `actions/upload-artifact` 步骤显式设置 `retention-days`，不新增定时清理工作流。

| 资源 | 保留 | 适用范围 |
|---|---:|---|
| 普通 CI 临时产物 | 3 天 | 未签名 Stable 中转包（`unsigned-stable-arm64`）；源码、摘要和拟发布资产均须在到期前核对和归档 |
| 内部测试 DMG | 7 天 | `internal-arm64-package` 的 DMG、配套 ZIP、校验清单；隔离的 Wine 实验测试工具同为 7 天 |
| 签名候选更新包 | 14 天 | `signed-beta-update`；Stable 签名产物沿用既有发布与归档路径 |
| 测试及诊断证据 | 14 天 | `native-check-logs`、STUN 检查报告、Wine 实验构建证据 |
| 正式 Release 资源 | 长期 | GitHub Releases 正式及历史 Beta 资源不参与 Actions 清理 |

仓库默认保留期是独立设置，并非上述逐工件规则。逐工件规则不会追溯修改已有工件，也不会修改 GitHub 自带的工作流运行日志保留期。正式/预发布所需原件、必要的失败证据和回滚依据应在过期前归档到相应发布或既有验收记录；不把含密钥、凭据或未经脱敏的诊断日志入库。

## 清理与容量

- 盘点工件真实字节数、对应 run、commit、任务状态、候选消耗方和到期时间。只删除明确废弃的中间结果；当前发布、活跃/排队任务、待签名/待验收候选、最近有效构建和回滚证据一律保留。用途不明先保留。
- 缓存先看分支、键/版本、字节数和最后访问时间；保留有效的 Swift 编译、依赖与组件下载缓存。仅清理明确失效、重复或退役分支的缓存，不以存储归零为目标。缓存最后访问时间是复用迹象，不等于精确命中率。
- GitHub 报告 ARM64 容量不足时，先检查启动器和 Proton-FX 两个仓库的排队与运行任务。核对分支、工作流、提交关系、构建参数、产物及验收覆盖范围，确认新任务完整替代后再取消旧的重复研发任务。保留当前候选、签名、发布、回滚及独有证据。没有旧任务时直接保留当前排队项。只补跑未完成的工作，同一候选不并行占用多台 Mac。
- 单独核算存储占用。删除工件或缓存无法增加托管 Runner 容量。保留有效缓存，不新增定时清理，不启用付费 Runner。
- 构建、打包、签名验证优先使用现有云端流程及可信缓存；仅在必要时串行本地编译，且不与 FX 游戏验收并行，以减少宿主内存压力及 Swap。

## 路由与并发

- README、文档和文档截图变更走 Linux 文档、截图索引和安全检查，不启动非必要 Mac 编译。App 自身的美术资源、源码及配置不属于纯文档更新，继续完整或原有分级检查。
- 普通 Native CI 的 Mac 作业只在同一 ref 上由后续普通作业取代。手动验证、内部打包及发布候选各自按 run ID 隔离，不会被后来的普通 CI 替换。验收、签名、摘要校验、正式发布和已有候选复用仍遵循原流程。
- 同仓库 `maintenance/actions → dev/core` PR 的精确允许路径集仅跑 Linux 静态检查；出现额外路径仍按正常规则路由。分支 push 不匹配 Native CI 的 `main` / `dev/**`，不额外触发 Mac 作业。其他 PR、主线和手动运行保持原验收范围。
- 保留 Wine 实验的既有触发与 ABI 核验；若实验脚本或工作流合入 `dev/core`，原有 Linux 构建仍将运行。复用同件候选，不复制上传已有 Release 资产。

参考：[GitHub 工件保留](https://docs.github.com/en/actions/tutorials/store-and-share-data#configuring-a-custom-artifact-retention-period)、[并发组](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency)。
