# Game Performance / 游戏性能配置

## Beta.5 转场与缓存

原路 Thin JE v1.0.0 + DX11、FX 1.10.1 及原物理镜像。2026-12-10 本机基准不跳过动画，实际到舰桥并验证移动和菜单。转场覆盖的 WMTR 30 秒窗口平均 108.2 FPS、P50 103.9、1% Low 46.8、>50 ms 计数 7、独立 150–2000 ms 计数 3、最长 5,456 ms；此混合窗口不与舰桥 FPS 当作同一指标。前一稳定画面窗口最长 12 ms，下一舰桥窗口平均 86.3 FPS、P50 86.0、1% Low 72.1、最长 19 ms。采样中 FX worker footprint 约 17.95–18.72 GiB，宿主压力 warning；FX GPU idle 同一段从 2.3 到 3.8 秒，记录 Guest 活跃（约 3.9 CPU 核）。缺少该间隔同步的磁盘延时、PSO、编译和逐帧显示记录；不能将同时存在的内存压力误作因果。没有精确记录基准末段起点到可操作终点的耗时。

复用原 WMTR 行：直方图 >50 ms 不覆盖 >1,000 ms，独立长帧计数的范围为大于 150、小于 2,000 ms，最长间隔另报告。开发 CLI `fx-performance transition` 由操作员标记起止，单次文件书签和一次读尾；标记耗时与节流的长帧行分列。>=2 s 间隔不会有对应的单条长帧行，用覆盖窗口的最长值与 FX stall 日志佐证；即使没有返回长帧行也不是没有卡顿。只对已独立核实的同一 FX／游戏使用，不能据此归因具体线程或逐帧显示，不接触 FIFO。

固定 FX 1.10.1 中 [WMTR DXMT 缓存](https://github.com/fxgl/steamac/blob/v1.10.1/wmtr/src/wmtr_store.m#L1-L19)接入已有统一着色器存储，未接通时回退到 DXMT SQLite。全 worker 命中、写入、清退和损坏计数不是 HD2 专属命中率；Vulkan 编译监控不是 DXMT PSO 监控，不能证明转场是否集中编译。 [DXMT 提前提交](https://github.com/fxgl/steamac/blob/v1.10.1/host/dxmt/patches/0020-d3d11-submit-the-frame-s-commands-before-recording-t.patch)默认打开；[宿主窗口呈现](https://github.com/fxgl/steamac/blob/v1.10.1/wmtr/src/wmtr_host.m#L1684-L1700)默认使用两个 drawable，VR 队列选项不用于普通舰桥。保留所有有效缓存，不引入 60 FPS 限定，不修改设置或表现；无帧调度收益主张。

实际提取的签名 FX 层 `d3d11.dll`（SHA-256 前缀 `a1687994`）反汇编确认 shader cache 构造器读取 `DXMT_SHADER_CACHE`、`DXMT_SHADER_CACHE_PATH`，两套 swapchain 构造器读取 `d3d11.preferredMaxFrameRate`。固定 fork 的[缓存构造](https://github.com/StonkGuy/dxmt/blob/17896accb64afa6b06bf1bdbc6183f6d00a35667/src/dxmt/dxmt_shader_cache.cpp#L21-L34)显示只有值 `0` 关闭初始化，绝对路径可覆盖默认值；FX 宿主用传入路径参与缓存键，改路径可能引起冷缓存，并不证明宿主目录被迁移。[帧速率实现](https://github.com/StonkGuy/dxmt/blob/17896accb64afa6b06bf1bdbc6183f6d00a35667/src/d3d11/d3d11_swapchain.cpp#L778-L805)默认 0，正数影响最小呈现间隔，不是队列深度、更不等于实际刷新率。源码/制品支持不代表实机变更生效；本轮保持默认。

本地候选 `46d0eb7`／`2026121008` 已通过 arm64 Release 构建和本地签名校验，Core 234 项、FX 选择 52 项、启动意图 8 项及 WMTR 定向测试通过。未完成 Beta.5 原盘冷／热对照及 TCC 空闲启动回归，不宣称卡顿修复。

启动器趋势图将悬停状态局限于悬停层，不改变图表与动画，保留 Beta.4 宿主采样频率及游戏门控。内存回收按钮仅释放启动器自身就绪计划缓存，不能清理 FX、macOS 或 Swap。此次基准静置舰桥 20.16 秒启动器为 5.84% 单核／116.84 MiB RSS 中位数（全机 GPU 97–99%，非启动器独占），只能与同条件口径的候选测量相比。

### P0 复验：Beta.4 基准也出现持续性 Present 停止

2026-12-10 16:02–16:08（UTC+8），用原封 Beta.4 `b632b4e / 2026121007`、原 FX 1.10.1、原盘、Thin JE v1.0.0 + DX11 冷启动，不跳过过场。转场窗口最长 6,110 ms；稍后最后一帧停在舰船过场，Escape 未弹出菜单，原生日志连续两次记录约 79.3 秒无 Guest 图形工作。Guest 心跳正常，宿主压力 warning（约 8.22 GiB Swap），因此无法与此前 Beta.5 零 Swap 运行作严格性能 A/B，但该现象不需要 Beta.5 才能出现。旧 Beta.3 有类似现象的日志，但未逐一核对画面与操作。FX 菜单有序关闭 SteamOS，文件系统卸载，启动器恢复可用；不计游戏正常退出。

通过已绑定的 SSH master 仅取了两个只读 Guest 快照。短间隔期间游戏主线程处于 `ntsync_schedule`；持续停止后快照主线程为 `futex_do_wait`，各渲染线程在 `ntsync_schedule` 或 `futex_do_wait`，一秒中游戏 `read_bytes` 不变；Guest MemAvailable 约 5.94 GiB。宿主同期 WMTR executor 的 137 个短栈样本都在条件变量等待。它把排查范围缩小到 Guest／游戏未持续提交工作，不定位等待对象、锁所有者或 Metal 命令完成，也不证明 Wine、FEX、DXMT 或游戏线程死锁。未接入调试回收接口，未向游戏注入追踪。

源码复核：Beta.5 的 WMTR 转场采样是手动调用的本地 CLI，正式启动路径没有定时执行它；相对 Beta.4 未新增游戏期 SSH 轮询、Guest 网络或图形提交变更。候选修正镜像别名的待应用配置，使用预检验证的物理身份并在连接后重新核对；外置 FX 的运行提示只查看现有进程表，既不读磁盘也不授予写入权限。两项与长停顿不建立因果关系。

#### 同盘 Beta.5 2026121009 / ef4ef13，未运行转场 CLI 或附加 Guest 采样

候选使用原盘（FX worker 持有同一文件）、原 FX 1.10.1、Thin JE／DXMT；只有原生 FX 日志。播放完整过场，转场覆盖窗口最长 **5,567 ms**，不是精确屏幕冻结时长；可操作的确切转场总耗时未测得。曾到舰桥，验证角色移动；两窗合计 60 s 的平均 **74.5 FPS**，分窗 1% Low **56.7、51.0 FPS**（官方 P99 倒数），最长帧 **30 ms**。其后又出现持续不呈现，FX 报 **80.5 s** 无 Guest 图形工作（截至通过 FX 菜单有序关机）；菜单和游戏内正常退出未通过。停顿后的单次只读 Guest 快照，仍能通过已验证 master 获取：游戏主线程和多条渲染线程在 futex 等待，一秒内实际读取字节无进展；不作为锁归因。最终宿主内存压力恢复正常，保留系统 Swap 状态。此轮宿主 Swap 与旧基准不同，不把结果当作严格性能提升；不在该压力条件下再加测热启动或 DX12，现有日志不能区分 DX12 路径是否会同样复现。

舰桥冻结前同一侧的 20 秒进程 CPU/RSS 口径：先前能操作的 Beta.4 5.84% 单核／116.84 MiB RSS，候选 4.03% 单核／137.31 MiB RSS。单次、不同宿主压力和场景轻微差异，CPU 下降与 RSS 上升仅为观测，不证明因果。FX watchdog 的定义见[官方源码](https://github.com/fxgl/steamac/blob/v1.10.1/host/launcher/Sources/steamac-vm/Stall.swift#L190-L217)。候选空闲无本版本移动卷宗请求；实际点击访问才触发授权。两次失败后均未强退或改变资源、映像及默认兼容配置，控件已恢复。

### Beta.5 原盘冷启动续测（2026-12-10）

重新连入时 FX 已停止且宿主内存压力正常，Swap 0。候选 `46d0eb7 / 2026121008` 空闲打开到点击启动前，TCC 观察窗无移动卷宗请求；首次显式访问外置原盘才提示，系统授权生效后重试启动成功。原镜像与设置不变，候选实测 DXMT，官方 focus surface 1816×1022。未跳过片头。启动画面到实际可操作的精确时长未测得。

- 转场覆盖窗口：最长 **5,494 ms**；直方图 >50 ms 5 个、独立 150–2000 ms 4 个；FX 短时报告 GPU idle 2.2–3.7 s、Guest 仍约 3.9 CPU 核。此前 30 秒窗口最长 11 ms。4 秒宿主采样在短间隔前后为正常压力，FX worker 约 18.1–18.9 GiB，整机 GPU 53–100%（非游戏独占）；外置物理盘 2 秒采样在转场附近 0.49–150.69 MB/s，未测读延时，不能归因磁盘。
- 舰桥画面出现后又停住：WMTR 不再产出完整窗口，游戏菜单未确认响应；FX 最终报告 **82.9 s GPU idle** 至关机、Guest 仍活跃，宿主从正常转为 warning，Swap 仍 0。此段外置物理盘有多个 0 MB/s 样本。短暂 Host 栈样本的缓存 writer 在 136/137 个样本等待队列，不能证明 DXMT 编译阻塞；FX 画面“正在加载或编译着色器”是其空闲启发式提示，不是编译踪迹。
- FX 菜单有序关闭 SteamOS，日志确认文件系统卸载和关机，未强退；游戏报告退出原因是 `shutdown`，不算游戏正常退出。全会话 306 秒、167.4/195.1/77.7 FPS 为官方会话口径，混入片头、可能回退 scanout，不是舰桥指标。着色器缓存全 worker 1207 命中、0 缺失、304 写入、0 清退和损坏；不是 HD2 单独缓存命中，也不证明 PSO 已缓存。
- 关机后启动按钮和 DX11 选择恢复可用。此轮未取得可比的候选稳定舰桥 CPU/RSS；空闲全动效 10.04 秒 15.22% 单核、RSS 249.75 MiB，重启后背景负载与以前不同，不作为优化幅度。由于实机再现长停顿，不继续热启动或反复重启，不更改缓存、资源、画质、Prefix 或默认调度。

## 舰桥性能档案与后续采样

本节是当前验收规范；下方旧版配置编辑器仅保留历史实现，不授权改 FX 的 CPU/RAM/GPU、分辨率、渲染比例、画质、TAA、垂直同步或帧率限制。适用于变更运行链、Proton、FX、图形或性能的版本，不为 UI/文档变更重跑完整游戏。每次新增有效结果请追加，历史结果不覆盖。

1. 使用获准原 FX 与镜像、相同 Mac、游戏 Build ID、相同舰桥位置与视角。记录 FX、SteamOS、游戏输出与渲染比例，核对画质、TAA/VSync/限帧，以及 FX CPU、RAM、GPU 设置，保持不变。若某后端必须采用不同设置，写明差异，不称严格比较。先等游戏舰桥稳定，建议至少连续采样 60 秒；优先复用游戏 HUD、能明确归因的 FX 性能统计或现有可信帧时间机制，不为采样开启不必要的录屏或后台任务。
2. 记录实际兼容工具 ID/版本、FX/SteamOS/DXMT/WineMetal/Vulkan 版本、游戏 Build ID、日期、硬件、原盘/独立盘、候选 Build/Commit、采样时长/来源和受影响设置。报告平均 FPS、最小/最大、平均帧时间与明显卡顿；1% Low 必须有可信逐帧数据及明确算法。低频 HUD 仅报告抽样平均/最低/最高，不能把 1000/平均 FPS 当作实测平均帧时间或伪造 1% Low。整机 GPU 不当作 App 独占；CPU/GPU/内存/Swap 要写明统计口径。
3. 舰桥、角色移动、菜单、游戏进程结束、控件及装饰动效恢复分别验证。主动退出时的游戏报错不影响已取得的有效样本，遵循[退出验收规则](../BETA_DEVELOPMENT_RULES.md#开发与验收)。未进入舰桥的组合注明失败原因和 FPS 不可测；进程存在、窗口、叙事过场、临时终止均不等于通过。可比且已观测两组才算平均差及提升比例，不能向不同 Build ID、画质、尺寸、音频或硬件外推。

| 当前原 FX 1.10.1 / 同一原盘 | 兼容与后端 | 平均 FPS | 1% Low | 可操作舰桥 | 正常退出 |
|---|---|---:|---:|---|---|
| Beta.3 本地 Release 2026121001 | Thin JE / DX11 DXMT | 未采集 | 未采集 | 通过，移动/菜单有效 | 未完成游戏内确认；仅定向结束本次进程并恢复控件 |
| 同轮 | JE / DX12 Vulkan/VKD3D | 不可测 | 不可测 | 过场卡住；旧 JE 注册别名，仅后端证实，不计基础 JE 新通过 | 未通过 |
| 同轮 | Proton-FX Compatible / DX11 | 不可测 | 不可测 | 舰桥前崩溃，后续候选同层安全拒绝 | 未通过 |

此记录只来自 M4 Pro 24 GB 同一物理原盘；未改 FX 资源设置，无有效同场景帧率采样或可比性能差。源码与后续限制见[兼容矩阵](COMPATIBILITY.md)、[台账](DEVELOPMENT_TASKS.md)。控制状态或界面 FPS 不代替游戏 FPS。

### 原盘新增采样 · 2026-12-10

本地 arm64 Release `8d440e3` / `2026121002`，M4 Pro 24 GB、原 FX 1.10.1 与原镜像、Steam 游戏 Build 26926980。基础 JE/DX12 确认为 stock ID、Vulkan/Venus、VKD3D 3.1.0 及 D3D12；舰桥静止朝向超级地球，F2 取样 63.752 s（7 个读数），统一采用 F2 平滑值后，均值/最低/最高为 16.900/16.401/17.350 FPS（先前记录的 16.750/15.380/18.266 为另一个 HUD 读数口径，不纳入对照）；未采 1% Low 和帧时间。Guest 1920×1022、引擎 1480×792，动态分辨率、VSync 和帧率上限关闭，未更改实机分辨率；宿主 Swap 约 12.5 GiB 只作背景。移动、菜单、游戏内长按退出、包装器退出 0 及控件恢复通过。新 Thin JE/DX11 渲染舰桥后冻结，未得有效 60 s；定向清理恢复控件，不算正常退出。随后同构建 Thin JE/DX11 使用稀疏 F2 取样复测，同一舰桥位置、朝向及设置下 62.705 s 取 7 个平滑 HUD 读数，均值/最低/最高 74.787/69.255/79.845 FPS；移动、菜单、游戏内正常退出、包装器退出 0、控件恢复通过。对比上述两次 HUD 取样，DX11 平均高 57.887 FPS（+342.5%，约 4.43×）；不代表逐帧数据、1% Low、帧时间或其他场景。复测未运行宿主定期采样，首轮冻结未重现，不证明成因。

### FX v1.10.1 · 单设置内存实验

[官方 Advanced 设置](https://github.com/fxgl/steamac/blob/v1.10.1/manual/settings.md#advanced)支持以自动或自定义 RAM 重启同一 FX；[实现](https://github.com/fxgl/steamac/blob/v1.10.1/host/launcher/Sources/steamac-vm/VMSizing.swift#L34-L68)以物理 RAM 一半、四舍五入至整 GiB、限制 4–16 GiB 自动配 RAM。自动 vCPU 主要按实际性能核、通常 4–8；以宿主和 FX 的实际生效值为准。宿主预留为物理 RAM 的 25% 或 3 GiB 取大；GPU 预算为余量，以 256 MiB 向下取整并限制在 256 MiB–16 GiB。这是公布的工作集预算，非显存占用或硬性上限，源文档说明 Vulkan/Venus 和 Steam VRAM 报告；不据此假设 Metal/DXMT 的每项真实分配受同一上限约束。

24 GiB 硬件、无 GPU 覆盖时，Guest 12（自动）/10/8 GiB 理论对应 GPU 6/8/10 GiB，均预留宿主 6 GiB。实验只改变 FX 的 Guest RAM 设置，自动联动的 GPU 预算必须记录；不能把结果解读为固定 GPU 预算下的纯 RAM 效应。官方自动值是默认基线，不是 FX 对本游戏的最佳推荐。单独记载每轮实际 CPU/RAM/预算、相同 Build ID 与渲染条件、试前/舰桥/退出后 1–3 分钟的 Guest 可用内存与 Swap、宿主 FX 内存/压缩/压力/Swap 增量及 I/O。Swap 存量可带入下一轮；不要强清、重启宿主或改驱动/缓存。必要时记明不可测。完成后恢复原设置及原盘的 JE/DX11 选择；仅在短期舰桥证据充分时形成此机此版本建议，不自动应用、不泛化。

长期路线保留 FX 官方 DXMT 对照、Thin JE DX11 日常、基础 JE DX12/Vulkan 对照及独立 Proton-FX；旧 Legacy 环境按历史兼容矩阵保留。仅影响相关运行时、图形、内存或回收机制时需要复用受影响的对照。上节 1001/1002 的历史数据不混入本轮重新采样。

### Beta.3 再测 · FX 1.10.1、游戏 Build 26926980

M4 Pro 24 GiB，原 FX、镜像与 Steam，自动 8 vCPU / 12 GiB，FX 实报 GPU 6144 MiB。Steam/FX 此轮最大游戏输出 1920×1080（与前轮 1920×1022 不同），未改游戏画质，F2 确认 DRS 关、比例 1.00。Proton-JE DXMT v1.0.0（`steamac-dxmt-hd2fx-je`）的实进程映射确认 D3D11、DXGI、WineMetal 及 Runtime 4 / FEX。超级地球舰桥静止视角两个完整 30 s FX 游戏呈现窗口为 92.4、93.1 FPS，等长窗口均值 92.75 FPS。FX 分窗报告 1% Low 为 67.2、68.4 FPS，最长帧 21、17 ms，均无 >50 ms 卡顿；不合成全段 1% Low、不把窗口均值的极值当作逐帧极值、不与前轮 F2 平滑值直接算提升。正常移动、菜单和从游戏长按退出，Steam 记录包装器退出码 0，控件恢复。遥控无听音验证；本轮未再遇到持续冻结，未查明历史冻结成因。

同窗稀疏采样：FX 两进程 RSS 合计中位数 7.60 GiB，CPU 合计约 684%（100% = 单核），整机 GPU 97–99%，宿主压缩 7.85–8.19 GiB，宿主 Swap 起点及增量为 0，Swapins/Swapouts 增量 0；Guest 可用约 5.67 GiB，游戏 RSS 3.54 GiB / PSS 3.44 GiB，Guest Swap 约 11–13 MiB。正常退出约 1 分钟后 Guest 可用约 9.55 GiB；宿主压缩并未同步回落到试前，不能用 Guest 回收推定宿主回收。仅短时舰桥，不代表长战斗。

**FX 官方 SteamMac DXMT（x86-64）**：相同 8 vCPU / 12 GiB / 6 GiB，Steam 映射及实进程确认为 `steamac_dxmt_x86_64`，实际 stock Proton `10.0-4b`、Wine 10.0、Steam Linux Runtime 3.0（sniper）+ FEX，官方包装器及 `--use-d3d11`，与 Thin JE 的 Runtime 4 本来就不同。现有 JE Prefix 以同盘原子移动保护，测试只生成 AppID 553850 的必要兼容数据。EAC 连接 HTTP 200，Wine 模块映射后报 210 / `Unexpected error. (#1)`，未出现游戏主进程与舰桥，不能测 FPS，不能归因 DXMT 渲染性能或断言 Proton-JE 普遍必需。未禁用或改动 EAC、Proton、DXMT、WineMetal、FEX。关闭窗口未奏效，仅结束本轮已按 AppID、路径与进程起点核对的失败引导进程。已验证回滚原 JE 映射、选项和原 Prefix inode、游戏配置哈希；Steam 启动验证。临时官方兼容数据隔离保留。

**10 GiB 复验（本地 2026121006 / `7582aa8`）**：同机、同镜像、同 Build、原 JE v1.0.0 / DX11；FX 实报自动 8 vCPU、10240 MiB、GPU 预算 8192 MiB。已验证相同舰桥静止视角，两个完整 30 s 平均 86.0 / 87.1 FPS，等长均值 86.55 FPS；窗口 1% Low 67.2 / 66.1 FPS，最长帧 90 / 20 ms，首窗 1 次 >50 ms、无 >150 ms，未遇持续冻结。游戏音频流两路运行，未做主观听音。移动、菜单、游戏内正常退出（包装器 0）与控件恢复。FX 进程合计 RSS 窗内中位 5.12 GiB，CPU 约 643% 单核口径，整机 GPU 93–100%，宿主压缩 10.50–10.73 GiB，Guest 起始舰桥可用 3.74 GiB、游戏 RSS/PSS 约 3.53 / 3.43 GiB。宿主 Swap 此轮起点 2.15 GiB、退出约 4.84 GiB，增加 2.69 GiB；全程新增 Swap In 约 0.17 GiB，Swap Out 2.86 GiB（16 KiB 页，系统累计差）。12 GiB 前序起点为零，资源状态不同；不把差异只归因于 RAM。

**8 GiB 复验（同一 1006 候选）**：FX 实报自动 8 vCPU、8192 MiB、GPU 预算 10240 MiB。两个完整 30 s 为 87.4 / 88.1 FPS，均值 87.75 FPS；窗口 1% Low 66.1 / 69.6，最长均 20 ms、无 >50 ms。两个窗口之后可移动，随后呈现停滞、菜单与关闭无响应，FX 报 Guest 存活而 GPU 空闲；定向结束本轮已验证的游戏主进程后，Steam 移出运行列表，启动和内存回收控件恢复。不是正常退出，也未证明停滞由 Guest RAM、着色器或任一组件单独引起。无本轮 Guest OOM 日志证据。短窗 FX RSS 中位 5.35 GiB、CPU 677% 单核、整机 GPU 97–99%、宿主压缩 10.21–10.31 GiB；静止舰桥 Guest 可用约 2.03 GiB、游戏 RSS/PSS 3.51 / 3.43 GiB、Guest Swap 约 238 MiB。宿主 Swap 开场约 4.83 GiB、异常结束后约 5.17 GiB，本轮新增约 0.20 GiB Swap In、0.54 GiB Swap Out。资源状态与 GPU 预算不同，短窗帧率不代表稳定性。

**原配置恢复复核。** CPU/RAM 恢复自动，FX 重启动后读回 8 vCPU、12288 MiB、GPU 预算 6144 MiB，确认同一物理镜像和 Thin JE/DX11。1006 冷启动经实际游戏画面进入舰桥，菜单响应、游戏内正常退出，启动、切换和内存回收控件恢复。此时已累积较高宿主 Swap，出现过场短停但能继续；独立复核两窗为 84.1/76.0 FPS，不能与从零 Swap 开始的 92.75 FPS 合并。未强清 Swap。

**本机建议：保留自动 12 GiB。** 12 GiB 的有效样本更快、Guest 余量更充足且正常退出；10 GiB 可作为特定条件的备用，不值得常驻改动；8 GiB 未通过退出，不推荐。仅针对上述 24 GiB M4 Pro、同一镜像、此游戏 Build 和短时单人舰桥。不强清 Swap、不改 CPU/GPU 或其他画质设置。

### Beta.4 · FX 1.10.1 官方统计和宿主内存

官方在游戏结束后原子写入本地 game-stats.json，每游戏最近 20 次。会话 FPS 可能回退到 scanout，JSON 无来源标志；GameStats 的 1% Low 是帧时间 P99 的倒数（按 0.25 ms 桶中点、至少 100 个有效间隔，排除 >1 s 间隔），不是最慢 1% 平均。独立 WMTR 舰桥 30 s 窗口不合成中位数或全段 1% Low；F2 仅作辅助。官方 Proton 是 Guest Prefix 版本，分辨率是聚焦 Guest surface。游戏内存是 Steam scope 匿名峰值，不是游戏进程 RSS；Guest 用量为 MemTotal 减 MemAvailable；宿主峰值是 FX worker 的 phys_footprint。[固定 GameStats 源码](https://github.com/fxgl/steamac/blob/62e3371f3ae2aaa0af12dec304e5cc14e105c345/host/launcher/Sources/steamac-vm/GameStats.swift#L163-L301)

复用 Services/FXGamePerformance.swift，由 checks/FXGamePerformanceCLI.swift 编译开发侧读取工具。先确认单一真实 FX、镜像和活动游戏；只匹配 AppID 553850、实际渲染器与唯一退出时间，拒绝模糊记录和私有字段。FX 日志只在受控舰桥前后读取：固定文件身份及偏移、拒绝轮换和非普通文件、舍弃可能跨界首窗。无 FIFO、上传、常驻观察或额外 SSH。

[官方 MemoryReclaim](https://github.com/fxgl/steamac/blob/62e3371f3ae2aaa0af12dec304e5cc14e105c345/host/launcher/Sources/steamac-vm/MemoryReclaim.swift#L53-L155) 需要压力 warning/critical、Guest agent 就绪及游戏为空；退出后 15 s 复查，成功派发后冷却 120 s。Guest 再确认无 Steam 游戏，释放干净文件缓存并整理内存；FX free-page reporting 可归还空闲大页。DebugControl 不属于生产接口。区分 Guest MemFree、MemAvailable、Cached、FX footprint、整机压缩及 Swap 存量和 I/O；任何一项都不是实测物理回收字节。启动器仅释放自身就绪缓存，不触发 FX 的自动回收。

#### Beta.4 原盘实机 · 构建 2026121007

M4 Pro 24 GiB、FX 1.10.1、原镜像、Steam Build 26926980。不改 CPU/RAM/GPU、分辨率和画质。确认实际 Thin JE 工具、D3D11/DXGI/WineMetal，Guest surface 1816×1022。舰桥起止跨度 96 s，舍弃首窗后获得三段完整 WMTR 30 s：均值 72.8 / 73.7 / 74.1，等时段合计 73.53 FPS；中位数 72.1 / 73.4 / 73.4，1% Low 53.7 / 55.2 / 55.2，最长 33 / 21 / 20 ms，零 >50 ms。官方全会话各为 80.1 平均、76.2 中位、52.3 1% Low；运行 238 s、游戏计时 214 s、4.7 次卡顿/分；三个峰值 Steam scope 3798 MiB、Guest 6162 MiB、FX worker 19167 MiB。F2 保留，未混入。响应移动及菜单，游戏内正常退出、Steam 包装器 0；回收/启动/切换控件和流光粒子恢复。

| 时点 | Guest MemFree / 可用 / Cached (GiB) | FX footprint | Mac 压缩 | Mac Swap | 压力 |
|---|---:|---:|---:|---:|---|
| 启动前 | 4.24 / 9.46 / 5.08 | 10.18 | 7.34 | 8.91 | 正常 |
| 舰桥 | 0.12 / 5.71 / 5.67 | 18.67 | 10.46 | 10.84 | 偏高 |
| 退出 +1 s | 3.88 / 9.44 / 5.52 | 13.09 | 8.89 | 10.92 | 偏高 |
| +15 s | 3.99 / 9.55 / 5.48 | 12.79 | 8.81 | 10.92 | 偏高 |
| +30 s | 9.10 / 9.56 / 0.62 | 8.27 | 5.60 | 10.92 | 正常 |
| +60 s | 9.11 / 9.57 / 0.61 | 5.56 | 3.75 | 10.92 | 正常 |
| +120 s | 9.11 / 9.57 / 0.61 | 5.52 | 3.72 | 10.92 | 正常 |
| +180 s | 9.11 / 9.57 / 0.61 | 5.51 | 3.69 | 10.92 | 正常 |

FX 日志同一请求证实退游后压力偏高触发官方回收：Guest MemFree 4087→9332 MiB、短期 FX footprint 13092→11347 MiB；另表为独立观察，不把差额当作已返还物理字节。宿主全程约 37.7 MiB 换入、2.05 GiB 换出（系统累计计数差、16 KiB 页）；退出后 180 s 内约 6.4 MiB 换入、0 换出，但 Swap 存量几乎不变。未制造压力或触发调试回收。

#### 启动器开销（Beta.3 → Beta.4）

同 Mac 同 1378×891 点红色总览，FX 停止；每种状态约 10 秒进程累计 CPU，100% = 一个核心。RSS 用同窗中位数；整机 GPU 无法归因给启动器。

| 动效 | Beta.3 CPU / RSS（MiB） | Beta.4 CPU / RSS（MiB） |
|---|---:|---:|
| 全关 | 1.40% / 242.62 | 2.42% / 256.33 |
| 仅流光 | 2.93% / 261.45 | 3.10% / 256.34 |
| 仅粒子 | 10.80% / 242.45 | 11.34% / 261.48 |
| 全开 | 12.14% / 242.33 | 16.76% / 261.38 |

整机 GPU 63–70% / 67–73%（受其他进程影响），不能认定显示侧或应用侧变快。Beta.4 游戏期 65.15 s，启动器 CPU 4.72%、RSS 141.59 MiB、footprint 151.06 MiB；没有同采样口径的 Beta.3 游戏期对照，且本轮已有偏高宿主压力，不为补对照再开一局。宿主前台总览游戏期定时探测 5→30 s（不影响即时压力通知），自动相邻触发夹具 3→1，手动仍实时。SSH 观察及游戏保护未改，未新增探测；无可靠独立 CPU/I/O 归因，不报 SSH 降幅。

### 历史帧率样本（不混入当前对比）

| 日期、组合与证据 | 值和口径 | 条件与边界 |
|---|---|---|
| 2026-11-27/28 FX 1.9.15，Legacy JE DX11/DXMT 与基础 JE DX12/Vulkan | 各五个游戏 HUD 样本的中位数 98 与 42 FPS；DXMT 另记宿主 Metal 回调 98.23/s | M4 Pro 24 GB、1280×800、同舰桥视角、原始渲染比例、TAA 关、游戏 Build 26568081；两组音频模式不同，宿主 Swap 约 15.8/25.3 GiB，不算严格提升、平均、极值或 1% Low。[原始条件](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md#验收索引和限界)。 |
| 2026-11-14 FX 1.9.12，基础 JE Vulkan 历史会话 | FX 记录 49.9 FPS，run 83 s、play 66 s、有窗口 | 没有与本标准一致的稳定舰桥条件或逐帧数据；档案复查未重新启动。[原始记录](environment/FEX_SUCCESS_ENVIRONMENT_REPORT_FX1912_20261115.md)。 |
| FX 1.9.17，已存 DXMT 用户会话 | FX 记录 32.7 FPS 平均与 2.1 FPS 1% low；峰值 footprint 25,705 MiB | 来源是 FX 全会话，不是稳定舰桥采样；未独立复算逐帧数据，短窗有警告级内存压力、没有 Swap I/O。与 98/42 的另一次舰桥 HUD 不比较。[历史进度与原口径](DEVELOPMENT_STATUS.md)。 |
| 2026-12-08 FX 1.10.1，Beta.5 后续独立盘 | JE DX11/DX12 可操作舰桥与正常退出；记录任务耗时和内存快照，不是 FPS | 原盘现状不同；DX11 退出后 Guest 可用内存上升而宿主 RSS 上升，Swap 短窗变化约 40 MiB；不据此声称 Host 回收。[实机表](reports/v1.6.0-beta.5-AUDIT.md#m4-pro-follow-up-isolate-the-dormant-dx11-prefix-without-altering-it)。 |

## 2026-11-03 历史配置机制（不代表现行可写权限）

Performance configuration instruction **v2.0.0**, 2026-11-03. The Native page now has a parameter-scoped preference editor, preview, explicit save consent, verified backup/read-back and conflict-guarded restore. Saved preferences are **not** effective Guest configuration or a performance benchmark. Historical M4 Pro / 24 GiB values remain reference records. Stable-profile management is deferred; nothing is automatically labelled stable.

## Audited mechanism

Original pinned Core: `launcher-20261026/performance_profile.py` reads/writes `defaults` domain **es.fxgam.steamac**; `goal-dxmt-20261026/start-hd2.py` verifies the fixed profile and passes `--cpus 8 --mem 8192 --vulkan-driver kosmickrisp --cmdline '… steamac.gpu_mib=6144'`. That broad configure-only backend can change Guest configuration and is deliberately not used by this editor. No CoreSnapshot/submodule/legacy-script changes.

Upstream FX 1.9.4 source commit **87bdb91f76a59f944898a01d1b6cad3d3270bf7d**, under `host/launcher/Sources/steamac-vm/`:

- [Settings.swift](https://github.com/fxgl/steamac/blob/87bdb91f76a59f944898a01d1b6cad3d3270bf7d/host/launcher/Sources/steamac-vm/Settings.swift): UserDefaults domain, known keys, next-start semantics, live display settings and driver enum. Domain's backing file is `~/Library/Preferences/es.fxgam.steamac.plist`; Native uses the system CFPreferences API rather than editing that daemon-owned file.
- [Options.swift](https://github.com/fxgl/steamac/blob/87bdb91f76a59f944898a01d1b6cad3d3270bf7d/host/launcher/Sources/steamac-vm/Options.swift): CLI takes precedence; CPU validation 1–255; CLI memory >=256 MiB, saved positive memory normalized to >=1024 MiB. No custom-memory alignment constraint was found there.
- [VMSizing.swift](https://github.com/fxgl/steamac/blob/87bdb91f76a59f944898a01d1b6cad3d3270bf7d/host/launcher/Sources/steamac-vm/VMSizing.swift): automatic CPU/memory rules, host reserve max(3072 MiB, 25% physical RAM), GPU working-set budget. Automatic ranges are not hard upstream custom limits.
- [Renderer.swift](https://github.com/fxgl/steamac/blob/87bdb91f76a59f944898a01d1b6cad3d3270bf7d/host/launcher/Sources/steamac-vm/Renderer.swift): MetalFX spatial scaler requires `supportsDevice` and only scales when output dimensions exceed input.

Only **1.9.4 plus executable SHA-256 matching the existing Core pin** is writable. Same version with another binary, other versions, missing fields and malformed preferences fail closed. The editor targets the same selected, archive-validated runtime and dedicated FX copy as the existing Native backend; it does not guess another installation.

## Parameters and conservative Native policy

| Parameter | Native editing | Limits / effects |
| --- | --- | --- |
| Virtual CPU count | Yes | Integer 1…min(255, physical CPU cores). This is a Native resource cap inside the confirmed upstream 1…255 range, not an optimal-performance recommendation. |
| Guest memory | Yes | Integer MiB; 256 MiB steps; 4096…min(16384, floor((host MiB − max(3072, host MiB/4) − 6144)/256)×256). The 4096 floor/16384 ceiling and alignment are conservative Native policy, not upstream custom constraints. A 24 GiB host permits 4096–12288 MiB. Unsupported host capacity is rejected. |
| Vulkan driver | Yes | Upstream enum `moltenvk`, `kosmickrisp`; offer only corresponding packaged dylibs and supported OS (15+, 26+ respectively). Library presence does not prove game compatibility. Shader caches may rebuild. No promised speedup. |
| Metal performance HUD | Yes | Boolean. Upstream FX observes its own settings live, but this external writer requires FX stopped. Saved value is loaded at the next FX start. Does not improve performance. |
| MetalFX super resolution | Read-only | Real upstream implementation confirmed; this editor does not yet probe `supportsDevice`. Key existence alone does not enable editing. |
| GPU budget | Read-only, 6144 MiB reference | Original command-line `steamac.gpu_mib`, used by host renderer and Guest reported budget; not an independent UserDefaults setting or an allocation cap. No automatic increase. |

Missing source values are not silently filled from defaults. Upstream automatic defaults (absent CPU/memory keys) follow `VMSizing`; driver default follows availability; HUD/super resolution default false. This first editor requires all five existing values to be readable and within its supported policy, so unsupported/partial configurations remain read-only.

**Original launch limitation:** the unchanged game launch command overrides CPU, memory and driver preferences. Its fixed-profile preflight can reject custom values before launching. Restore the backup before using that path. This task does not loosen launch guards or change the known working command. Merely restarting Guest inside an existing FX process does not establish adoption; FX must read settings afresh, and CLI overrides still win.

## Apply, backup and restore

1. Read hardware/current preferences; select the existing runtime through the existing FX UI; read editable configuration. Current, edited, last-applied, backup and effective states remain separate in AppState/backend snapshots. Effective is always unverified here.
2. Edit, then preview. Backend validates build/host/parameters and requires a stopped FX. The preview binds exact before/after, whole-domain revision, FX version and restore mode into a SHA-256 token. Cancel has no write or backup side effects.
3. Explicit confirmation invokes a serial transaction with a private nonblocking lock. Recheck revision and processes, create and read-verify a 0600 SHA-256 checked receipt, then recheck immediately before writing.
4. One `CFPreferencesSetMultiple` changes only the five owned keys; CFPreferences synchronization/read-back verifies the complete expected domain. Unknown fields remain untouched and are **not copied into backups**, which may otherwise leak credentials. System preference APIs retain ownership of plist format/permissions/metadata. No forced cfprefsd reload or direct daemon-owned plist replacement.
5. Receipts live in the existing App data directory under `native/performance-v2`, private 0700 directory, timestamped original receipts plus `last.json`. They record owned values, FX version, source, creation time, integrity hash and saved-not-effective validation status; no passwords. Receipt files use temporary-file + fsync + atomic replacement.
6. Restore previews the verified last successful save's actual before-values, requires current revision equal to the save's after-revision, creates another protective receipt, then uses the same writer and read-back. External changes to any domain field block restore. Corrupt/missing/unsupported backups cannot restore. Successful restore consumes the one-level restore availability; historical receipts remain.
7. On a failed write/read-back, automatically restore only if the whole observed domain exactly matches this operation's expected after-state. If external changes are visible, preserve them and report conflict. Failed rollback is never reported as success. Cancellation may leave a prepared receipt; re-read actual state rather than infer success.

CFPreferences provides synchronization, not an OS-wide compare-and-swap lock against arbitrary third-party writers. The private lock serializes Native operations; whole-domain checks and refusing any running FX reduce races. A malicious or uncooperative writer in the very small check/write interval cannot be excluded. Detected conflicts fail visibly, and are never forcibly overwritten during recovery.

## Running-state protection and UI

Read-only bounded process enumeration rejects any local `steamac-vm`, `gvproxy`, `gvproxy-eim` or `krun`, including foreign FX copies. Probe errors/empty output block writes. For this supported local VM topology, Guest Steam/game require that VM; their independent runtime state is not asserted. No SSH, process stop, restart, EAC, network or game-file operations occur. Detached/nonstandard VM topologies are outside the writable support scope.

Five tactical panels: hardware, saved current values, reference evidence, parameter editor and apply/restore. Advanced fields collapse by default. Preview/confirmation shows real changes and launch limitations; operation events show checking, backing up, applying/restoring, saved/unverified or failure. User-facing errors are localized; diagnostic codes are collapsed. New strings cover all ten original languages; English fallback does not count as translation.

Current English/Chinese README screenshots now show the real performance page and gated action area in their own language directories; provenance is in `docs/images/README.md`. No generated UI screenshot is used. No real FX configuration was modified for automated testing. Fixture tests include a fresh isolated CFPreferences domain; live game performance, actual Guest adoption and human GUI acceptance remain NOT_TESTED.

本次新增限定参数的安全保存与备份恢复：先读取、编辑、预览并确认，再校验备份、写入和重新读取。真实 FX 运行时禁止保存；不停止或重启任何进程。CPU、Guest 内存、实际可用 Vulkan 驱动和 Metal HUD 可编辑；超分辨率与 GPU 预算保持只读。原启动路径有固定参数和预检，自定义值可能被拒绝，使用该路径前应恢复备份。「已写入」始终不等于 Guest 已生效或游戏性能提升。
