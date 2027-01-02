# FX Performance HUD

`fx.performance.hud` 是可选的 macOS 进程外宿主，复用 V1.3 的原生绘制、主机采样和三档布局。没有游戏内补丁，也不要求 MDL3、Data Hub、HUD Kit 或 Network HUD。版本从 [VERSION](VERSION) 读取，发布描述在 [fx.performance.hud.json](../releases/fx.performance.hud.json)。

## 构建和离线检查

在 Apple Silicon Mac 上使用 Swift 6 和 macOS SDK。从本目录运行以下命令。

```sh
out=$(mktemp -d)
./build.sh "$out/FXPerformanceHUD"
./checks.sh "$out/FXPerformanceHUD"
```

产物是一个 arm64 可执行文件。ad hoc 签名用于检查本机代码完整性。发布者身份和摘要由启动器已有的可信更新机制校验。检查使用临时目录、合成日志和本机配置命令，不启动 FX 或游戏。

## 宿主协议 1

- 安装位置为受管根下的 `versions/<VERSION>/FXPerformanceHUD`。单实例锁、退出标记和设置属于同一根的 `Settings/`。版本替换不迁移或覆盖 `Settings/performance.json`。
- `--version` 供部署前检查。安装后 `card` 返回完整对象，`card-apply` 从标准输入读取最多 8192 字节的完整设置。只允许 [Model.swift](Sources/Model.swift) 中协议 1 的字段。传入的对象不能指定路径、程序或命令。
- 宿主只接受已确认游戏会话的启动器父进程发起的 `run <workerPID> <windowID> <FX可执行文件> <FX日志> --session=<设备号>:<inode>:<启动前字节偏移> [--verified-dxmt]`。0 表示在该进程中匹配唯一前台游戏窗口。启动器负责验证发布方、映像和会话归属。宿主复核进程与文件身份，保留隔离根，拒绝重定向到其他日志。初次读取只建立生命周期，等待首次游戏焦点最多 45 秒。
- 启动器写入 `Settings/show` 用于恢复预防性隐藏，写入 `Settings/stop` 请求退出。更新、回滚或卸载前须核实游戏和宿主均已退出。Control + Option + H 显隐，J 轮换档位，K 切换舰桥与任务保护区。保护区手动选择，不能自动识别战况。
- 帧生成读数来自同一会话的新增 FX 事件或 FX 自有设置标签的变化。全屏的原生值变更通知仅提示提前重读，相同值不延长三秒时效。提交与实际总呈现各自取值。2× 代表目标倍率。无可靠读数时显示未知。窗口或空间切换后重新建立基线。

本次独立构建的离线验收不能替代真实游戏的启动、战斗避让、全屏连续性和退出检查。无实机证据前保留 DEV 渠道。
