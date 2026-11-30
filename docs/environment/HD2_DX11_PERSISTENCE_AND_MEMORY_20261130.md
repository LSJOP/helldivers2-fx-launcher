# FX 1.9.17 DXMT recovery and memory study

## 实机复现与修复

2026-11-30，M4 Pro、24 GB 统一内存，FX 1.9.17，既有独立 SteamOS 测试镜像。HD2FXNative v1.2.1 和测试镜像均已有启用的 DX11 事务，Guest 回执为 Revision 1。

15:35 从 FX 自身入口启动。Guest 内核参数为 `steamac.gfx=vulkan`，FX 使用发布者包内的 gvproxy。此前在同一镜像观察到游戏参数仍有 `--use-d3d11`，但进程没有映射 WineMetal 或 DXMT 版 D3D11。v1.2.1 首页在绑定网络进程时拒绝已经运行的官方 FX。签名 FX 只读层的 `steam-gfx-path` 在 Vulkan 分支恢复它曾改写的 Proton DLL，并撤销活动 prefix 的 DXMT 标记、WineMetal 和已标记的 DLL 副本。Guest 回执记录应用事务，FX 的实际启动入口决定本轮内核图形模式。

本地 arm64 候选 `314c1e1` 从首页连接同一官方 FX 和镜像，通过原有 SSH 主机密钥及 Guest 身份约束，核对空闲状态后正常关闭该实例。15:42 重开后，Guest 读回 `steamac.gfx=dxmt`。真实游戏 PID 5227 映射专用 JE 工具目录的 WineMetal 和专用 prefix 的原生化 DXMT D3D11。两者 SHA-256 前缀分别为 `187eb37633f1` 和 `139a2752b292`。Wine 日志记下 WMTR 连接和 D3D11 FL12.1 设备初始化。实际进入舰桥，前移、菜单与游戏播放均经观察。采集流在非 monitor 声源上与游戏 PID 匹配。本轮未单独验证实体麦克风采样音量。

修复延续 Revision 1。已配置的应用内 FX 启动走已绑定的图形事务。首页也可接管从 FX 自身入口启动的官方实例，并按实际图形状态恢复。每次从当前启动读回设置。Steam 登录或修复后再次就绪时核对生效配置。专用 prefix 的 D3D11 被覆盖时替换目标 DLL，校验 FX 官方载荷派生的摘要。图形运行结论另行要求已映射模块、设备与 WMTR 证据。新版处理不再为启用 DX11 设置新的声卡 profile。

## 实际组件

| 组件 | 本轮读回 |
| --- | --- |
| FX | 测试实例 1.9.17，主机普通安装 1.9.12；只测试 1.9.17 |
| SteamOS | 0.4.5，Build 20261022.6150929，内核 7.2.9-steamac，aarch64 |
| Runtime 4 | x86_64 与 ARM64 均为 4.0.20261021.265997；压力容器 0.20261007.0，x86_64 Runtime 有 Python 3.13 |
| Proton-JE | 1792806463 proton-je-11.0-20261014-3，原工具 ntdll.dll 摘要前缀 `a699b73899f8`，源锁定 Wine `d360cd46d58b` |
| FEX | 游戏进程实际执行 RF FEX，摘要前缀 `ce93cadae7b7`。Steam 的独立常规 FEX depot 为 `FEX-2607-76-g37265b1` |
| DXMT / WineMetal | 来自 FX 签名只读层。D3D11 原始载荷摘要前缀 `c6e454aede67`，原生化后 `139a2752b292`，WineMetal `187eb37633f1` |
| JE 内置 DXVK / VKD3D-Proton | `a78a467cadb2`（v3.1.1-97）和 `0bb64c56c8f0`（vkd3d-1.1-5656） |

## GE 对照

[GE-Proton 11-15 x86_64 实验](GE_PROTON_11_15_FX_1917_EXPERIMENT.md) 记录了与 11-14 一致的早期 Wine 断言和 fsync 单变量复验。

## 内存诊断

10 秒采样按不同计量边界保留进程占用、系统压缩与交换、Guest PSS/RSS/VSZ、线程、描述符和映射。macOS VM footprint、Guest 内存和图形分类可能重叠，数据不相加。FX 中 IOAccelerator、IOSurface 和未映射图形分配是 macOS 公开进程分类，专属 Metal 实际物理占用未取得。

JE 舰桥从 15:48:27 到 15:53:07 共观察 28 个有效样本。游戏 PSS 从 4,760,691 KiB 升到 4,827,375 KiB，匿名 PSS 增量同为 66,684 KiB。短窗线性拟合约为 913 MiB/h，虚拟地址空间拟合约为 34.1 GiB/h。映射数 18,718 → 24,226。30 秒细查中存活线程固定 137 个。两类符合 Wine 历史说明的连续一 MiB 匿名区间增长 137 和 138，和该固定 Wine 源码缺失的线程退出回收路径吻合。未得到 Linux 内核内存泄漏的证据。因异常可稳定复现，本轮提前结束游戏长测。

从游戏窗口请求正常关闭后，画面变黑，进程卡在 Wine 退出路径，日志持续报告 breakpoint。约一分钟后仅向已核验的本次游戏 PID 发送 TERM。游戏与其 Guest PSS 消失，Steam 和 FX 保持运行。游戏退出期间，FX 的未映射图形分类从约 2.86 GiB 降到约 42 MiB，后续降到约 19 MiB。IOAccelerator (graphics) 与 IOSurface 仍有分配。缺少对象级证据证明残留是持续泄漏。测试环境曾短暂出现系统 warning 级内存压力。窗口关闭后的退出故障和运行期的线程栈增长分别保留证据。

[Wine 线程栈问题与上游样本](https://github.com/jegglest/proton-je/blob/je-11.0/docs-je/killed-thread-stacks.md) · [当前固定 Wine 源码](https://github.com/jegglest/wine/blob/d360cd46d58bf6d2601dba414e0f84ad3ec0bd98/dlls/ntdll/unix/thread.c) · [GE 回收补丁](https://github.com/GloriousEggroll/proton-ge-custom/commit/3ee12a1b8d543881ed72d36cf3681bdcee49ba51) · [避免回收队列重复入队](https://github.com/GloriousEggroll/proton-ge-custom/commit/82731612d05a1a0912f7ec4fdeb8ea0b8919152d)

## v1.2.2 补充验收

- 正式 arm64 构建 `2026113004` 对应 `1e6aacc`。v1.2.1 到候选换包后仍保留显式 DX11。候选从首页自动恢复受控覆盖的专用 prefix DLL，实际游戏验证 WMTR 和 FL12.1。
- 3 次 FX 完全退出后复测实际 DXMT，分别观察到新的启动 ID。前两次使用候选首页。第三次使用同提交的 Native Core 探针。另一次在原版 FX 自身入口恢复成 Vulkan 后，候选 Core 新建图形事务，启动游戏前经 Steam 重启后的再核验，随后实测 FL12.1 与 WMTR。
- 切回 DX12 时恢复了原 JE 及其 prefix。Guest 读回 Vulkan，短暂启动的游戏记录 VKD3D-Proton 3.1.0。后来 Wine `timerqueue.cs`／`threadpool.cs` 锁等待超时，未进入舰桥。独立 Guest reboot 被进行中的 Steam 启动任务保护拒绝。完整 macOS 重启、独立 Guest reboot、DX12 舰桥和多人未完成。
- 带线程栈回收的官方 JE `11.0-20261027b-2` 也复现 `0x0070010000000f`。原版 JE 和 GE 都通过隔离配置进行试验。原 JE 与原 DX12 prefix 复原，两个试验工具均移回私有实验目录。回收补丁与单元测试已应用至当前锁定 Wine 的隔离源码，当前 Guest 缺 x86_64 开发环境，未产出可运行的移植构建。
- 同 FX 五轮测试在首轮开始前因 warning 级内存压力、约 10.7 GiB Swap 停止。正常关闭测试 FX 后其进程与图形分类消失。系统 Swap 当下有残留，无法归到单一 FX 或 Metal 对象。没有可比的 GE／JE 帧率和实体麦克风结果。
- Stable / Latest 已通过正式 Actions 发布。两份 Ed25519 清单、公开资源与 README 下载入口已核验。以 v1.2.1 的更新代码和该 App 的固定公钥，从公开 Stable 成功识别 v1.2.2。未执行本轮跨版本安装。

[GitHub Stable](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.2.2) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/46417532975) · [main CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/46415803968)

## English summary

The saved DX11 transaction survived the failure. FX started with its Vulkan backend and reverted its managed DXMT files. v1.2.1 refused takeover through the publisher-bundled network process. The candidate accepted that verified endpoint, restarted the same FX and image with DXMT, and launched the game to the bridge. The running process, sealed DXMT DLL fingerprint, WineMetal mapping, WMTR connection and D3D11 FL12.1 initialization were observed.

With the approved JE build, live thread count was steady while Wine's user and kernel stack-shaped mappings accumulated. The current source lock predates the TEB and stack cleanup. The local data showed a short-window game PSS slope of about 913 MiB/h. The tested exit requested by the window manager removed the window but hung in Wine. The stuck game process ended after SIGTERM, and the largest host graphics allocation category dropped during shutdown. The remaining host categories did not establish a separate FX leak.
