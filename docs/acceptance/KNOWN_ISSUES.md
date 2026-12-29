# 已知问题与验收缺口

## v1.6.3 Stable

性能优先模式可能在快速转镜、近景遮挡和细小文字处产生伪影或模糊，也可能短暂退回原帧。开启前请确认[适用条件](../COMPATIBILITY.md#metalfx163)。若暂不需要插帧，在总览的帧率记录卡片关闭即可。

同一实现的 Beta.15 在关闭插帧后记录到 303 条原帧正回执，其中 6 个时间戳重复、7 个帧号缺失。回执连续性未通过，无法据此判定画面实际丢帧，交由 Beta.16 继续调查。开启不保证原始 FPS、操作延迟或内存表现改善。

## v1.6.2 与 Beta.15

Stable 延续下述舰桥转场风险，未据此认定游戏性能或稳定性提升。若选择的磁盘被替换或无法唯一核对，启动将停止，请确认已选的原文件。Beta.15 关闭插帧时未增加生成帧，但直通回执含重复时间戳和缺口，连续性验收未通过。Stable 不含这条实验路径。

使用自定义 `umask 077` 时，macOS 解压更新包可能改变文件权限。校验会在替换应用前停止。遇到此情况，请用 [v1.6.2 DMG](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.2) 更新。 [复测记录](../testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable162)

**当前范围。** Proton-FX v0.3.2 暂停研发与实机复跑，原 [Issue #2](https://github.com/LSJOP/Proton-FX/issues/2) 与完整性／ABI 拦截继续保留，不再作为 Beta.3 的发布阻塞，无需代用户移交。FX 厂商的 x86-64 DXMT 是另一条独立对照；测试必须记录实际工具及结果，无法运行则不是发布阻塞。官方 Proton 10.0 可能重建跨版本 Prefix，应先证明原 JE Prefix 可以保护和恢复，不能把只恢复 Steam 映射当作回滚。见[兼容档案](../COMPATIBILITY.md#fx-厂商官方-steammac-dxmt独立对照路线)。

## v1.6.1 舰桥转场

构建 2026121013 在 FX 1.10.1 原盘完成 Thin JE／DX11 冷、热启动、交互及正常退出，转场仍可见停顿。历史间歇性无响应在下方保留，本次运行未重现，尚无根因结论。FX 帧率记录是单次会话统计。FX 自动回收保持原有配置，macOS Swap 由系统管理。

## Beta.5 舰桥转场

基准出现 WMTR 最长呈现间隔 5,456 ms；FX 同段报告 GPU idle、Guest 仍存活且宿主内存压力 warning。它确认转场停顿，不证明根因是着色器、PSO、磁盘或内存；不把此值等同精确屏幕冻结时长。冷/热和重启后对照需同条件、从末段动画到可操作舰桥，并带有时间关联的 CPU/GPU、磁盘 I/O 与内存记录。

Beta.4 本机 ad hoc 签名的指定要求随 cdhash 变更，TCC 记录显示已有授权要求不匹配并对该候选弹出移动卷宗请求。Beta.5 移除被动历史盘扫描，不规避显式访问时的 macOS 授权。实机复验空闲无请求，显式启动才触发。候选在原盘出现 5,494 ms 转场间隔及舰桥画面后 82.9 s GPU idle，游戏可操作与正常退出验收未通过；SteamOS 有序关闭，没有强退。

原 Beta.4 后续同盘也持续停止呈现，修订 1009 候选在短时可操作舰桥后重现。游戏／Wine 线程等待只记录观测，不解释锁等待原因；转场改进与正常退出仍是阻塞。见[同盘复验](../GAME_PERFORMANCE.md#p0-复验beta4-基准也出现持续性-present-停止)。

本版定位为启动器功能修复预览：转场未提速，Thin JE + DX11 长时间无响应仍可能出现，稳定性验收未通过。不同条件下 CPU 短测不可作为明确收益；macOS Swap 主动回收不在本版支持范围。保留 FX 官方自动回收与既有渲染默认值。

## Beta.4 统计边界

- FX 的本地记录是宿主全局集合，无法单凭日志/JSON 归属于某一物理镜像；只有已独立验证的单目标、同一会话、范围唯一的读数可计入。未验证、读取越界、轮换或 FIFO 不返回正证据。
- 完整会话的数据源不标注 WMTR 或 scanout；Guest 聚焦 surface 不等于宿主输出或游戏内部渲染尺寸。保留 F2 辅助，不合并跨窗分位数。
- FX 官方自动回收不提供生产手动入口；不能由 Guest MemFree 或 FX footprint 变化推定同量物理内存已返还，也不能保证 Swap 清零。宿主前台闭环 UI 保留，分时记录内存、压力与系统 Swap I/O。实际触发条件见[性能档案](../GAME_PERFORMANCE.md)。

## 当前复查与防回归索引

“已修源码/夹具”不自动关闭实机项。发布状态以[当前状态](../DEVELOPMENT_STATUS.md)和[台账](../DEVELOPMENT_TASKS.md)为准；历史和现行环境分别查[兼容档案](../COMPATIBILITY.md)和[性能档案](../GAME_PERFORMANCE.md)。优先扩展既有 Native 测试框架。

**2026-12-10 原盘复验补记。** 旧 JE 注册别名 DX12 过场停滞不计入新基础 JE 路径，后者已在 `2026121002` 完成正常舰桥及退出。Thin JE/DX11 首轮实际渲染舰桥后冻结，定向结束恢复控件；同构建关闭宿主定期采样后的稀疏 F2 复测通过移动、菜单、正常退出及控件恢复，冻结未重现，不能由此归因。重开未知状态仍受保护；严格已有密钥的原目标在该 Release 已证实恢复空闲和双主题动画，合成优化另验。Proton-FX 层不匹配维持拦截。

| 回归项 / 适用范围 | 实际现象及已确认成因 | 防回归、当前状态或关闭条件 |
|---|---|---|
| FX 进程拓扑、实例与镜像证明（Beta.2/3） | UI “进程拓扑不明确”实为 selected_image_unavailable；未证实真实拓扑异常。按路径/固定 Worker 数量不能唯一证明持盘。 | Beta.3 1f089f4 / a45865d 保留实际原因、核对 FX 签名、祖先/持盘 FD 与监听。FXIdentityChecks、FXSelectionChecks 加原镜像验证；不换盘重试。 |
| 外盘原 FX 冷启动卡在「正在准备 FX」（Beta.3，1002） | 10 GiB 对照前，FX 正常关机后两次未派发启动；真实 macOS 采样在 FX 身份读取的 Foundation `attributesOfItem → getxattr` 阻塞，未证实是 RAM 或 TCC 限制。 | 身份读取改为非跟随末端符号链接的 `lstat`，不请求扩展属性；保留原卷 UUID、inode、创建时间位值及实际开盘、签名和身份守卫。37 项 arm64 夹具通过。新候选 GPT 子进程仍须取得 macOS 可移动宗卷授权；系统确认旧代码签名要求不匹配，合法授权晚于第一个 5 s 探测，先报 GPT 未验证；未绕过。授权后在原外盘实机以 10 GiB 冷启动成功，JE DX11 可进入舰桥并正常退出。 |
| SteamOS/Steam 未就绪（v1.5.0+） | SSH 可达不等于 SteamOS 已登录或 Steam 能派发；旧失败日志不足以解释每个失败。 | 已有依启动周期和认证会话的有界等待。steam_readiness_checks.py；Guest、Steam 派发和实际渲染/游戏单列。 |
| 旧 Steam 映射使 Proton/图形启动漂移（Beta.2/3） | 缺匹配记录时旧 fx_auto 沿用旧映射，能误启 Proton-FX。已配置也不等于实际加载。 | Beta.3 捕获明确启动工具/API，不自动切换/覆盖/部署；beta3_launch_intent_checks.py、LaunchChecks、graphics_mode_checks.py 验错路与失败事务不重放。 |
| Legacy、Thin、重命名、版本与 Prefix（Beta.3） | 原盘由 FX 恢复到 JE 时留下无活动收据的旧注册 ID；守卫正确拒绝。验证六项已装基础 JE 摘要后，只在 Steam 更正单一映射，Thin DX11 恢复舰桥。历史独立盘另有休眠 Prefix 的不同故障。 | 保留内部 ID、休眠目录、映射/启动项与回滚；按真实能力确认。graphics_mode_checks.py 对应旧证据、守卫和回退；名称版本的 Steam 回读及原 Prefix 复验分开。 |
| Proton-FX 兼容性与崩溃（FX 1.10.1） | 历史 v0.3.0 在舰桥前报错；v0.3.2 的实际层与签名合约有三项摘要不符，当前原盘已装组合也舰桥前崩溃；校验条件确证，不把摘要当作崩溃调用点。 | 5095f76 启动前拦截，同原盘只读复验；graphics_mode_checks.py、beta3_launch_intent_checks.py。见 [Issue #2](https://github.com/LSJOP/Proton-FX/issues/2)，需可信新签名制品及实际舰桥，不绕过。 |
| JE/DX12 舰船过场停滞（原盘 Beta.3） | 已核实际 D3D12/VKD3D/Vulkan，约 249 s 仍无可操作舰桥。观察到旧 JE 注册别名，不算新版基础 JE 通过；成因未确认。 | 后续基础 JE 明确使用 stock ID 的 DX12 已完成进舰桥、互动和退出；不以旧别名冻结原因已定位收口。持续区别映射、Prefix 与加载链。 |
| 崩溃/异常退出后控件锁（Beta.3） | FX/DX11 崩溃或 JE/DX12 停止推进后，核对本次精确测试进程并定向结束，控件恢复。后续基础 JE/DX12 与 Thin JE/DX11 都已完成原盘游戏内正常退出及控件恢复。 | LaunchChecks、beta3_launch_intent_checks.py、原盘退出码 0。断线不能推断退出，定向终止不计正常退出。 |
| 稳定同盘授权错误清除（Beta.5–8+） | 正常进程/端口变化曾误判授权失效；另有旧镜像 FX 标记下发但 Guest 实际拒绝的独立问题。 | CredentialChecks、PersistentCredentialChecks、FXIdentityChecks 与 [Beta.8 独立盘历史冷/热验收](../reports/v1.6.0-beta.8-AUDIT.md)；按物理盘、Host Key、账号隔离，限定拒绝后的单次复取，无密码重置。 |
| 游戏期后台检查、联机、内存及性能回退 | 多人冻结有用户历史体验但并非每例都有根因；网络状态、代理/隧道变化或整机 Swap 快照不能证明多人行为或 App 资源回收。 | product_requirements_checks.py 与 [网络审计](../audits/HOST_NETWORK_AND_MULTIPLAYER_AUDIT_20261130.zh-CN.md)、[性能档案](../GAME_PERFORMANCE.md)。用同场景条件验证实际回退；本轮不复测多人。 |
| 动画开关开启而实窗暂停（Beta.3） | 重开候选不能确认当前 Guest 空闲，未知状态触发保护；静态图不能证明动效恢复；后来同源 Release 重开已确认可信空闲。 | 本地 1005 实窗双主题连续帧、两个开关及最小化恢复验证，并比较 Beta.2 同窗口 CPU。1006 继承同一动效源码及游戏保护；保留 VisualEffectsChecks。 |
| 更新简介内部标记（Beta.2） | 错误发布路径或旧解析把内部标记作为简介显示。 | 保留本地/签名清单摘要同源和旧客户端兼容；走现有更新/发布签名检查与真实设置页验收。 |

## 2026-11-05 历史验收（保留原口径）

验收日期：2026-11-05（Asia/Shanghai）。源码基线 `8ba547c390d52971a7740a1970411c9e153c44b7`；验收分支 `audit/full-acceptance-20261105`。修复构建提交及 SHA-256 以候选目录的 SOURCE-COMMIT.txt / executable-sha256.txt 为准。基线 App 0.1.0 / 2026110411；修复构建 App 0.1.0 / 2026110501。未声称已发布 v1.0.0。

证据根：`native-app/evidence/`（本地忽略，交付时复制到候选 Evidence）。PASS 只适用于记录的范围；单元/隔离替身结果不代表真实 Guest 或游戏。未执行的真实项目一律 NOT TESTED，缺少前提的项目 BLOCKED。截图为真实 Debug App 窗口，非模拟 UI；抽查不代表全部交互已验收。

数量按“发布门禁问题及证据缺口”计，非已确认代码 bug 数：开放 P0=2、P1=5、P2=2；另已修复 P2=2。

| ID | 级别 | 问题 | 状态 | 证据/处理 |
|---|---|---|---|
| P0-01 | P0 | 正式分发缺 Developer ID、已验证公证/安装链与正式 DMG | OPEN | ad-hoc TeamIdentifier 未设置；这是发布阻断，不是凭据缺陷 |
| P0-02 | P0 | Native启动到主菜单/舰桥已获用户确认；单人/多人及完整异常矩阵仍缺真实证据 | OPEN / NOT TESTED | 核心发布验收缺口；不声称代码已证实损坏 |
| P1-01 | P1 | 首次部署审核 FEX/Proton 制品缺失 | BLOCKED | 维持 ARTIFACT_UNAPPROVED |
| P1-02 | P1 | FX 1.9.9 性能写入/部署 profile 不支持 | OPEN | 拒绝写入正确；须独立兼容开发与验证 |
| P1-03 | P1 | 真实 SSH/独立 sudo/Guest/IPv6/配置恢复未验收 | NOT TESTED | 等待 FX 启动及逐项授权 |
| P1-04 | P1 | 自动更新无生产签名包及隔离升级验收 | BLOCKED | 禁止把集成 Sparkle 当可升级 |
| P1-05 | P1 | 安全停止/重启 FX/VM 后端缺失 | OPEN | 不以强杀替代 |
| P2-01 | P2 | FX 扫描与选定提示重复候选 | FIXED / RETEST PASS | 保留失败和实际复测；63 Core checks |
| P2-02 | P2 | 双语文档仍要求原脚本目录/六页面 | FIXED | 改为内置资源/七页面，发布记录仍为开发预览 |
| P2-03 | P2 | 八语言视觉、完整 GUI 交互及稳定性覆盖不足 | NOT TESTED | 20窗口捕获和静态键检查不能替代 |

未验证没有强制映射为 FAIL：项目实际状态详见台账。公开分发前还需解决仓库统一源码许可/组件再分发来源审核；不得擅自选许可证或取得私钥。

| P2-04 | P2 | 首页 ui.180 十语言仍要求指定既有运行目录，与 Native 内置资源行为矛盾 | OPEN | 修复版 Release 真实截图 release-window.png；不阻止代码执行，但 GUI 验收 FAIL；需修正文案并更新截图 |

### Beta.3 动效试验接续

- 2026121002 已在原 FX 成功严格复用已有凭据确认空闲并恢复双主题连续动效，最小化后暂停并可恢复。同视口短测全关/开约为单核 2.60%/23.28%；不是 Beta.2 同口径保证。2026121003 试验可绘制但未证明全开 CPU 改善（热态 24.45%），且新一轮宿主运行绑定未确认；试验源不作为阶段交付。后续在原 FX 重启与窗口重开后分别验证、确认已信任且身份一致才观测，不改凭据、不把无法确认当成空闲，按同视口四种组合复测成本。
