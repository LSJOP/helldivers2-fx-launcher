# Documentation / 文档索引

GitHub 仓库保存技术事实、规则和验收证据；Dashi 跟踪进度、阻塞及交付。恢复上下文先读当前状态、任务台账及 [AGENTS.md](../AGENTS.md)，再按影响查证据，不重读全部历史。

| 唯一职责 | 文档 |
|---|---|
| 强制执行、分工、发布门槛与产品约束 | [AGENTS.md](../AGENTS.md) · [Permanent product requirements](../PRODUCT_REQUIREMENTS.md) |
| 正式版研发、范围验收、构建及历史通道维护 | [Stable development rules](../BETA_DEVELOPMENT_RULES.md) |
| FX/Proton 路线、兼容矩阵、实际证据索引 | [Compatibility](COMPATIBILITY.md) · [组件来源与摘要](environment/ENVIRONMENT_COMPONENT_MANIFEST.md) |
| 按影响验收、单人实机及历史性能数据 | [验收矩阵](../BETA_DEVELOPMENT_RULES.md#开发与验收) · [实机协议](testing/FX_BENCHMARK_PROTOCOL.md) · [性能档案](GAME_PERFORMANCE.md) |
| 故障、成因可信度、验证及回归入口 | [Known issues](acceptance/KNOWN_ISSUES.md) |
| 架构和部署策略（不是实机兼容矩阵） | [Architecture](architecture/NATIVE_ENVIRONMENT_PROFILE_MATRIX.md) |
| UI 交互、文案、实拍验收 | [UI design guidelines](UI_DESIGN_GUIDELINES.md) |
| 当前状态、范围与证据、交接、功能查找 | [Status](DEVELOPMENT_STATUS.md) · [Ledger](DEVELOPMENT_TASKS.md) · [Handoff](NATIVE_APP_DEVELOPMENT_HANDOFF.md) · [Feature registry](FEATURE_REGISTRY.md) |
| MOD 共享规则、HUD、跨项目接口与交付 | [MOD 专项入口与版本记录](mods/AGENTS.md) · [正式上架与产品验收](mods/MOD-RELEASE.md#正式上架与产品验收) · [技术研究索引](mods/MOD-RESEARCH.md) |
| MOD 管理、按需组件、在线图片与离线恢复 | [v1.8.0 更新与维护](reports/v1.7.0-mod-manager.md#mod-library-v180) · [v1.7.0 授权与验收](reports/v1.7.0-mod-manager.md#build170) |
| 双主题视觉基准与增量回归 | [已验收窗口](visual-baselines/v1.7.0/manifest.json) · [资源清单](visual-baselines/v1.7.0/resources.json) · [项目 Skill](../.agents/skills/hd2fx-visual-regression/SKILL.md) |
| 工程、构建、签名更新和发布 | [Native development](NATIVE_DEVELOPMENT.md) · [Native updates](NATIVE_UPDATES.md) · [Actions 维护](development/ACTIONS_MAINTENANCE.md) · [Changelog](../CHANGELOG.zh-CN.md) |

补充验收入口：[发布状态](acceptance/RELEASE_READINESS_REPORT.md) · [首次配置 FX 故障分析](environment/FIRST_RUN_FX_RUNTIME_FAILURE_20261122.md)。

## 历史报告

These reports describe their original implementation stage; current support and limitations are documented in the READMEs and acceptance guides.

以下报告保留原阶段的技术结论；当前支持情况以 README 和验收指南为准。

### development

- [CODEX_NATIVE_APP_TAKEOVER_REPORT](development/CODEX_NATIVE_APP_TAKEOVER_REPORT.md)
- [FULL_SWIFT_NATIVE_REGRESSION_REPAIR_REPORT](development/FULL_SWIFT_NATIVE_REGRESSION_REPAIR_REPORT.md)
- [FX_INSTANCE_MISMATCH_REPAIR_REPORT](development/FX_INSTANCE_MISMATCH_REPAIR_REPORT.md)
- [HD2FX_NATIVE_UI_REFINEMENT_REPORT](development/HD2FX_NATIVE_UI_REFINEMENT_REPORT.md)
- [NATIVE_FIRST_RUN_DEPLOYMENT_IMPLEMENTATION](development/NATIVE_FIRST_RUN_DEPLOYMENT_IMPLEMENTATION.md)
- [NATIVE_FIRST_RUN_MAIN_MERGE_REPORT](development/NATIVE_FIRST_RUN_MAIN_MERGE_REPORT.md)

### testing

- [NATIVE_DEPLOYMENT_SECURITY_REVIEW](testing/NATIVE_DEPLOYMENT_SECURITY_REVIEW.md)
- [NATIVE_DEPLOYMENT_TEST_RESULTS](testing/NATIVE_DEPLOYMENT_TEST_RESULTS.md)
- [NATIVE_FIRST_RUN_ACCEPTANCE](testing/NATIVE_FIRST_RUN_ACCEPTANCE.md)
- [NATIVE_SUDO_CANDIDATE_VALIDATION_REPORT](testing/NATIVE_SUDO_CANDIDATE_VALIDATION_REPORT.md)

### architecture

- [FULL_SWIFT_NATIVE_MIGRATION_REPORT](architecture/FULL_SWIFT_NATIVE_MIGRATION_REPORT.md)
- [HD2FX_MEMORY_ONLY_CREDENTIALS_CONSOLIDATION_REPORT](architecture/HD2FX_MEMORY_ONLY_CREDENTIALS_CONSOLIDATION_REPORT.md)
- [NATIVE_ENVIRONMENT_PROFILE_MATRIX](architecture/NATIVE_ENVIRONMENT_PROFILE_MATRIX.md)
- [STEAMOS_NETWORK_MANAGEMENT_MIGRATION_REPORT](architecture/STEAMOS_NETWORK_MANAGEMENT_MIGRATION_REPORT.md)

- [Repository layout and branch inventory / 仓库整理与分支清单](development/REPOSITORY_LAYOUT_20261114.md)
