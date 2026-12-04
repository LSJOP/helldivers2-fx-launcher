# 绝地潜兵2 FX启动器接续开发交接

## 当前 v1.4.1 候选 · 2026-12-04

- 在现有 `dev/core` 接续。候选构建 2026120406，应用源码 `87d3880`，工程为 `native-app/HELLDIVERS 2 FX Launcher.xcodeproj`。内部构建通过 Native CI。游戏五轮实机与快速匹配使用 2026120404。旧安装器升级演练和完整兼容包校验使用 2026120405。
- [开发状态](DEVELOPMENT_STATUS.md#v141-候选--2026-12-04)记录两套 Prefix、GUI 鉴权恢复、真实渲染器、退出异常、旧版升级验证范围及正式发布门槛。实拍和脱敏样本位于本机构建目录 `v1.4.1-2026120403/Live`。Stable 下载保留 v1.4.0。

## v1.4.0 Stable · 2026-12-04

- 发布源码 `d1bda8e`，构建 2026120303。沿用现有固定分支和工作树。Xcode 工程为 `native-app/Helldivers2FXLauncher.xcodeproj`。
- Proton-FX Compatible 独立管理 DX11。启动器负责经验证的 Guest 部署及 Steam 映射。更新 ZIP 保留旧客户端所需的根目录和可执行文件名，更新助手沿用用户安装路径。
- 签名发布、独立 DEV 上舰桥与切回 Proton-JE、隔离旧版通过公开 feed 原位升级成功的范围见[当前开发状态](DEVELOPMENT_STATUS.md#v140-stable--2026-12-04)。
- 全空缓存下的 JE 依赖传输待实测。涉及这条路径时，在绑定 DEV 环境验证缓存未命中和失败恢复；其他任务从当前源码和已验证基线接续。

[开发指南](NATIVE_DEVELOPMENT.md) · [发布与更新](NATIVE_UPDATES.md) · [功能索引](FEATURE_REGISTRY.md) · [历史交接快照](https://github.com/LSJOP/helldivers2-fx-launcher/blob/6b9b1a7da02cfc3cc306d7f8f217883a835affad/docs/NATIVE_APP_DEVELOPMENT_HANDOFF.md)
