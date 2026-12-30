# Environment component manifest

## Beta.17 起的运行组件

| 用途 | 来源及校验 |
|---|---|
| DX11 + DXMT（默认） | [Proton-FX Compatible 0.3.3](https://github.com/LSJOP/Proton-FX/tree/f5a2ee1b8c98960f1e5a3a29fd499189ea110b5f) 使用原 Steam ID 及独立 Prefix。[组装脚本](../../script/stage_compatible.py)验证 v0.3.2 签名源包中的 Wine 模块和固定源码。[安装器](../../native-app/Core/CompatibleInstaller.swift)核对内置 ZIP、Guest 会话和 54 个文件的清单，DXMT 与 WineMetal 取自已验证的 FX 只读层。 |
| DX12 | 自动选择已验证的 Proton-JE 11.0-20261014-3、Vulkan 和 KosmicKrisp。保留原 Prefix 和[完整清单](../../native-app/Resources/proton-je-approved.json)。同一 JE 归档也是组装 Compatible 的输入。 |
| 共同依赖 | RF FEX 及 JE 归档按[部署清单](../../native-app/Resources/deployment-components-v1.json)校验。Steam 管理 Runtime 4。FX 管理 WMTR、官方 MetalFX、显示与统计。应用不附带自研插帧包。 |

保留旧工具和用户数据。只在有可核实记录时迁移旧事务，目标变化时停止。以下带日期的记录只用于历史查证及回滚。

## Thin JE v1.0.0 · Beta.5 本机核对

- 固定基础 JE v11.0-20261014-3 存档 348,245,820 B（SHA-256 与项目 pin 一致）；解包常规文件约 1,471,447,109 B，5,609 个常规文件及 1,896 个软链接。Thin 复用基础 Wine 和不可变工具文件；不另装完整 Proton。
- Thin 私有默认 Prefix 模板 39,739,313 B（309 个常规文件及 1,578 个软链接），另从经签名校验的 FX 1.10.1 x86-64 层取得 D3D11/DXGI/D3D10Core 和 WineMetal PE/ELF 五个文件 7,255,224 B。合计 46,994,537 B（44.82 MiB），为逻辑文件量，未含少量记录／文件系统开销，并非 Guest 实际磁盘块或新增下载量。
- WMTR 属于 FX 宿主，Runtime 4 由 Steam 提供，FEX 为已有 Guest 组件。实际游戏 Prefix 与不同图形/兼容路径必须隔离。健康工具复用现有凭据和组件校验；不把私有模板与基础 Proton 或 EROFS 硬链接。候选无有效组件变更，因此不创建 Thin JE v1.1.0。

## 2026-12-10 · Beta.3 静态清单基准

此快照定位到开发检查点 `8d440e3` 的源码输入。它不证明安装、底层实际加载或当前舰桥表现；实机结果只在[兼容档案](../COMPATIBILITY.md)及[舰桥性能档案](../GAME_PERFORMANCE.md)更新。下列 JSON/代码是逐文件权威清单，避免将摘要手工复制成另一套校验逻辑。

| 工具 | 固定来源及关键指纹 | 现场核验边界 |
|---|---|---|
| Stock Proton-JE (DX12) | [批准的完整 JSON](../../native-app/Resources/proton-je-approved.json) 固定 `11.0-20261014-3`、348,245,820 字节归档、SHA-256 `aa5430696ca39451299e2f007ef652bc030e6419242776343d48947e21827485`、完整 SHA-512，以及 5,609 文件、1,896 符号链接、778 目录；[源码锁](../../native-app/Resources/proton-je-11.0-20261014-3-source-lock.json) 固定 `a69793ad2c48dbdf0299e5ef3264b99edb96eeda` 和 62 子模块。 | 部署校验全部固定清单；显式切换必须核验真实注册和兼容工具映射，随后另验实际 D3D12/Vulkan 及舰桥。 |
| Proton-JE DXMT v1.0.0 | `steamac-dxmt-hd2fx-je`；[Guest 路由与校验](../../native-app/Resources/graphics-mode-guest.txt) 的 `MANAGED_JE_SERIES`、`THIN_JE_INPUTS`、`thin_je_ready` 是权威定义。使用已验证的 FX 只读层工具及同一 JE 基础；锁定基础 `proton`、`toolmanifest.vdf` 和 x86-64 Unix `ntdll.so`。 | 验证安装标记、收据、启动脚本与链接布局，基础 Windows `ntdll.dll` 链接、实际 FX WineMetal DLL/SO 的哈希和 D3D11 部件身份。FX DXMT/WMTR 与 SteamOS 层依实际 FX 安装，不指定跨版本固定值。 |
| Proton-JE DXMT Legacy v1.0.0 | `proton-je-11.0-20261014-3-dxmt-local`；同一基础 JSON 与 Guest 脚本里的 `NTDLL_HASH`。Windows x86-64 `ntdll.dll` SHA-256 `a699b73899f8a3ae464dd5ee237dd1f1f1587287a0941fbab5934698d633cbfe`。 | 核验受管标记、描述中的原 ID、可执行入口及核心哈希。作为已证实旧 FX 能力上的独立工具，不能由显示名、FX 版本号或缺失探测结果触发替代。 |
| Proton-FX Compatible | 与 JE 独立；[上游签名公钥](../../script/proton-fx-release-signers)和 Guest 脚本里的 `COMPATIBLE_INSTALLER`、`VERIFIED_FX_LAYER_CONTRACTS` 固定安装器及 v0.3.2 图形层合约。 | 核验签名和安装器哈希，并比对 FX 封闭层 D3D11、DXGI、D3D10Core、Windows/Unix WineMetal 五项。安装收据不代替层合约；不匹配时拒绝，不能反推旧崩溃堆栈。 |
| RF FEX / Steam Runtime 4 | [RF JSON](../../native-app/Resources/rf-fex-package-v1.json) 固定 41 件及树指纹 `79c051c4e5523513dcb5e030ac466f9b3941551e4f3109132e775b886596fbcd`；Runtime 4 由 Steam 管理 x86 AppID `4183110`，保留独立 ARM64 `4185400`。 | 已有包与运行时仍须各自验证。当前游戏 Build ID、Guest 核心小版本、实际加载组件/来源及帧率以对应回合的真机证据为准；没有证据填「未测」而非沿用旧盘记录。 |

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
