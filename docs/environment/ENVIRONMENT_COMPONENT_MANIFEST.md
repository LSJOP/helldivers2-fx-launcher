# Environment component manifest

现代工具版本、实际支持条件及运行证据参见[兼容档案](../COMPATIBILITY.md)。本页保存组件来源/摘要及历史实施阶段，不把历史清单当作现行兼容放行；JE 独立版本沿用项目内既有清单与回滚事务。

> 2026-11-27 · 运行时只读取完整性清单。构建负责制品来源、许可、声明和对应源码。正确的内置 RF FEX 与 Proton-JE 由同一套 Debug / Release 服务自动部署、修复和复用。Steam 安装或校验 4183110，保留 4185400 和原始 ARM64 环境。下文带日期的 Debug 与 RC 限制为历史记录。

2026-11-26 当前策略。RF FEX 和 Proton-JE 内置优先，获批固定来源备用。Guest Steam 管理 Steam Linux Runtime 4.0（steamrt4，AppID 4183110）；历史基准 4.0.20261021.265997、Build ID 26116036。构建与更新不分发 Runtime 归档。原有 ARM64 Runtime（4185400）保持独立。Steam 下载后的实际版本、架构和容器兼容性必须重新验收。

v1.0.7 审核状态：RF 的 MIT 权利已确认，但从 Steam 安装中回收且无授权证明的 wrapper 和 `unshare.py` 不进入候选包；使用项目自有 wrapper 和 MIT 声明替代。Proton-JE 已对上游标签、SHA-256/SHA-512 及 62 个递归子模块完成锁定。详细权利和义务见 [RF 审核](../audits/RF_FEX_Redistribution_Audit.md)、[Proton-JE 审核](../audits/Proton_JE_Redistribution_Audit.md) 与 [许可清单](../audits/Third_Party_License_Inventory.md)。Stable 仍要求 Proton 对应源码同地发布及真实 Guest/游戏验收。下文旧策略保留为历史记录。

The [2026-11-24 acceptance record](../testing/RF_FEX_BUNDLED_DEPLOYMENT_ACCEPTANCE.md) confirms that the opt-in arm64 Debug Bundle still contains all 41 verified files after the Dashboard V003 integration. The isolated FX 1.9.9 copy passed runtime checks with its existing managed installation over two normal reboots. Bundle upload on a missing installation and public payload approval remain open.

The three-component policy now prefers the App Bundle. The [deployment catalogue](../../native-app/Resources/deployment-components-v1.json) pins original and bundled archive identities, sizes and runtime probes. The historical Runtime depot archive includes the ARM64 pressure-vessel executable used on FX while targeting the separate SteamLinuxRuntime_4 directory. Public redistribution of the exact archives and RF tree remains unapproved.

| Component | Source / identity | Integrity | Automatic action |
|---|---|---|---|
| FEX RF candidate | StonkGuy FEX PR 20, head `97583564c7983321f974f867eeab52bf25702079` | successful executable SHA-256 is locked in the baseline | **Blocked**: PR is open and no reviewed release archive exists |
| Proton-JE | `https://github.com/jegglest/proton-je/releases/download/proton-je-11.0-20261014-3/proton-je-11.0-20261014-3.tar.xz` | size 348245820; SHA-256 `aa5430696ca39451299e2f007ef652bc030e6419242776343d48947e21827485`; SHA-512 `fca903662898b5b117c926a7fa52f8053ff3c099a687c16851b15a81b2ad69bdecc4305962e67ddce2d0ec682c80ceffe59d601878894ef70a43529364747f25` | Enabled only for a matching baseline and a missing target; fixed HTTPS download, exact size/hash, bounded extraction, 5609 regular-file/1896 link inventory, critical hashes, atomic move and retained rollback |
| Vulkan / KosmicKrisp | FX 1.9.4 successful settings snapshot | exact strings plus successful session evidence | Detect and report; do not silently overwrite a nonmatching future FX layout |
| Launch options | successful runtime records | two managed assignments only | Additive merge with conflict stop and rollback receipt |
| IPv6 | diagnostic result | no success dependency established | Diagnostic only; never an automatic operation |

No alternate FEX, Proton, renderer, or network proxy is an approved substitute.

## 内置优先实施清单 · 2026-11-16

上表保留现有实现状态。新版目标为 RF FEX 与配置模板内置优先，RF 允许受信下载备用；Proton-JE 和 SteamLinuxRuntime_4 自动下载，原有 SteamLinuxRuntime_4-arm64 保留。

[逐文件 JSON 清单](../../native-app/Resources/deployment-components-v1.json) 的 `localTestOnly` 记录已有样本名称、字节数、SHA-256 和已知取样来源。准确构建版本、完整产物来源及公开再分发资格为 **UNVERIFIED**。其中 VERSIONS.txt 有 stage 记录，正式成功环境的安装目录未观察到该文件。现有样本哈希不承诺等同于未来批准的发行资源。

`plannedBundlePath` 是拟议的 Bundle 相对路径，`guestInstallPath` 是 SteamOS 目标。`plannedDeployment` 和 `rollback` 记录预期事务。现行 `bundled` 清单及各样本的 `bundled: false` 仍记录实际交付状态。备用源、完整伴随依赖及最终包清单尚待确认。发布校验不得把新增规划字段当作资源批准。

## 2026-11-22 实现核对

- 公开 App Bundle 携带配置、补丁、许可文本和清单。构建门禁核对已声明的文件大小和 SHA-256，并拒绝未批准的 RF 目录内容。

- 本机受控 Debug 另有完整的 [41 文件清单](../../native-app/Resources/rf-fex-debug-manifest-v1.json)。公开分发仍受许可与来源审核门禁约束。
- FEX 上游及固定 fork 提交的根许可证为 MIT，但这不足以证明历史完整二进制、辅助文件、子模块及依赖的可复现来源和公开再分发资格。PR 20 仍未形成已审核发布归档。因此不得把历史测试盘文件加入公开包。
- 受控 Debug 优先校验固定清单和所有文件，再使用既有备份、切换及回滚事务。已经安装的 App 管理树只有在与受控 Bundle 文件树精确匹配并通过运行探针后，才可跳过重新部署。
- 公开 `APP_BUNDLE` 与 `VERIFIED_DOWNLOAD` 均待批准。无已批准来源时报告 `RF_BUNDLE_PAYLOAD_UNAVAILABLE`。


## v1.2.0 兼容组件审计

FX 1.9.17 的签名安装含 ARM64 WMTR、Guest 运行层和 KosmicKrisp。其 DXMT 仍固定到与 1.9.15 相同的 DXMT `e94c312f` 和 FX 补丁 `17896acc`。1.9.16 重试麦克风时合并停止指令，启动时预先创建播放单元。1.9.17 继承这些修复，并修复 KosmicKrisp 不支持的查询池导致 VM 崩溃的情况。这项 Vulkan 修复本身不证明 DXMT 帧率提高。[FX 1.9.16](https://github.com/fxgl/steamac/releases/tag/v1.9.16) · [FX 1.9.17](https://github.com/fxgl/steamac/releases/tag/v1.9.17) · [DXMT 固定源码](https://github.com/fxgl/steamac/blob/v1.9.17/host/dxmt/pin.env)

- RF FEX `eac-2611.1` 导入上游改进、变更磁盘缓存版本，并有其他游戏的测试证据。缺少本项目在当前 FX 和磁盘的对照。保留已批准的 RF。[RF FEX 上游发布](https://github.com/StonkGuy/FEX/releases/tag/eac-2611.1)
- Proton-JE `11.0-20261027b-2` 报告修复 HELLDIVERS 2 的 Wine 线程资源累积。可作为后续同场景长时内存对照候选，需另行核验与 DXMT/RF 的组合及再分发依据。现有包仍沿用批准版本。[Proton-JE 上游发布](https://github.com/jegglest/proton-je/releases/tag/proton-je-11.0-20261027b-2)
- GE-Proton 11-15 含 Wine 与 DXVK 3.2 更新，已报告的着色器修复来自另一游戏。DXVK 走 Vulkan，FX 的 DXMT 走 Metal。DXMT 上游版本无法直接替代 FX 随包的 WMTR/Guest 组合。保留 FX 拥有的图形载荷。[GE-Proton](https://github.com/GloriousEggroll/proton-ge-custom/releases/tag/GE-Proton11-15) · [DXVK](https://github.com/doitsujin/dxvk/releases/tag/v3.2) · [DXMT](https://github.com/3Shain/dxmt/releases/tag/v0.80)
- Steam 管理 Runtime 4 和原厂 ARM64 Proton/FEX。启动器沿用 Proton/Runtime 的既有体系和作用域，在实际 Guest 验证版本与容器运行。当前发布没有要求用未验证的 Runtime 或缓存策略替换现行组合。[Valve Steam Linux Runtime](https://github.com/ValveSoftware/steam-runtime)
