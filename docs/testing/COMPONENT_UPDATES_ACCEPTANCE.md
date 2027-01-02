# 组件级 App 更新验收

当前专项触发条件见[发布规则](../NATIVE_UPDATES.md#update-acceptance-scope--更新专项验收)。复用下列历史结果前核对更新机制、输入和测试环境。

<a id="stable190"></a>

## v1.8.2 → v1.9.0 · 2027010202

[2027-01-02T13:07:54Z](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.9.0) · [源码 9bc8936](https://github.com/LSJOP/helldivers2-fx-launcher/commit/9bc893620058e4a994188cd43f5de6a9181d15e2) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53298108681) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53301065159)

- 复用同一 ARM64 候选。GitHub 上 11 项资产的字节数及 SHA-256 与签名阶段一致。匿名核对小文件全文和大文件起始片段、总长度。Stable 公钥沿用 v1.8.2，兼容清单与组件清单均通过 Ed25519 验证。应用为 ad hoc 签名，未做 Apple 公证。
- v1.8.2 更新服务从公开源识别了 Stable 构建 `2027010202`、组件清单和五条双语摘要。隔离测试拒绝篡改的清单，仅请求 47,820,884 B 的 Core 包，复用 RF-FEX 和 Proton-JE。重建结果与 402,982,676 B 完整包的 287 个路径、文件类型、权限、内容、六个符号链接目标和签名一致。完整包回退另行验证。
- 第一次隔离测试使用非默认 `umask 077`，仅提供 Core 的测试环境在请求回退包时返回 `missingAsset`。同一制品在 `022` 下通过测试，未验证其他自定义权限设置。未更改系统设置或用户安装，未执行原地升级。[v1.8.2 回滚包](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.2)与历史 Beta 资产保留。
- 本地证据见 `evidence/delivery-190/v1.9.0-2027010202/` 内的 `acceptance.json`、`checks/probe-staged*.log`、`checks/tree.log`、`checks/public-client.log` 和 `verify-public.log`。

<a id="stable181"></a>

## v1.8.0 → v1.8.1 · 2027010102

- [v1.8.1](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.1) 通过[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53132494377)。公开的 11 份文件大小及 SHA-256 均与签名阶段一致。匿名读取小文件全文和大文件起始片段，核对响应总长度。v1.8.0 更新服务从公开索引与签名清单识别同一 Core 和五条双语摘要。上一正式版、Beta.17 和 Beta.16 发布资产均保持原样。

- [源码 39eea34](https://github.com/LSJOP/helldivers2-fx-launcher/commit/39eea3447904d685052cb58a1ee462cee9524224) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53130899376)。沿用 Stable Ed25519 公钥，两种清单及归档签名通过。已核对产品身份、麦克风说明、十种语言、内置组件、发布摘要和 SHA-256。DMG 404,437,276 B，完整 ZIP 400,843,689 B。
- 隔离环境中的 v1.8.0（2027010101）更新解析器拒绝改动过的清单。从有效索引读到五条中英文摘要，仅取 45,681,897 B 的 Core，复用 RF-FEX 与 Proton-JE，重建 450,632,407 B 完整目标文件树。签名和完整包回退均通过，重建与完整 ZIP 的 App 签名一致。
- 复用[MOD 管理验收](../reports/v1.7.0-mod-manager.md#build181)。未执行原地升级，未启动 FX 或游戏，未改动已有安装。回退保留 [v1.8.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.0)。私有证据位于 `evidence/mod-181/v1.8.1-2027010102/` 下的 `acceptance.json`、`sign.log`、`checks/probe-staged.log` 和 `size-delta.json`。

<a id="stable180"></a>

## v1.7.0 → v1.8.0 · 2027010101

- [v1.8.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.0) 已通过[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53042660189)。GitHub 返回的 11 项资产摘要及长度均与签名阶段一致。匿名核对所有小文件全文及大文件起始片段和总长度。v1.7.0 客户端实际读取公开更新索引、清单和签名，识别同一 Core 包及五条双语摘要。v1.7.0、Beta.17 和 Beta.16 保留原发布记录、标签和资产。

- [源码 c36cbeb](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c36cbebdcb47b3d70b598e9d1b213a5eeb76da4b)由[ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53040052226)产出。使用原有 Stable 公钥核对 Ed25519 签名、两份清单、完整包与 Core 包、DMG 及 SHA-256。核对程序入口、Bundle ID、十语言资源、麦克风说明和随包组件。RF-FEX 与 JE 模块不变。
- 隔离环境中的 v1.7.0（2026123172）更新解析器收到五条双语摘要。测试中改动清单后，解析器在传输前拒绝。有效清单选择 45,174,103 B Core，复用原组件重建 448,659,448 B 的完整目标文件树。通过目标签名、文件树和完整包回退校验。没有覆盖个人安装或执行 Beta 升级。
- 第一次隔离复制将 95 个目录、6 个符号链接的权限从 0755 收紧到 0700。288 项内容相同，但 RF-FEX 清单因权限不符需要额外下载 6,843,391 B。由已核对公开摘要的旧 ZIP 按原权限解压后，复用两个完整模块并完成 Core 重建。保留了首次不匹配证据，未放松权限或签名检查。
- 本地留存 `evidence/mod-180/v1.8.0-2027010101/` 下的 `sign.log`、`checks/probe-staged.log`、`checks/name-core.log`、`size-delta.json` 与 `acceptance.json`。参见[实窗与验收边界](../reports/v1.7.0-mod-manager.md#build180)。

<a id="stable170"></a>

## v1.6.6 → v1.7.0 · 2026123172

- [v1.7.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.7.0) 的[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52993704247)通过。11 项资产在 GitHub 上的 SHA-256 及长度与本地完全匹配。匿名访问逐一核对清单、签名、声明和校验文件全文，大文件核对分段内容和总长。公开 Latest 指向同一版本。v1.6.6 解析器通过真实网络读取签名清单，识别 43,965,427 B 的 Core 包和三条双语摘要。此步仅检查更新，不下载或替换已安装的 App。既有 Beta 发布记录和资产未改变。
- [源码 45d4d3f](https://github.com/LSJOP/helldivers2-fx-launcher/commit/45d4d3f0135667db356a4442f1fdef2771b3419f) 的[ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52987464197)与正式签名制品使用相同输入。沿用既有 Stable 公钥。核对两份更新清单、Ed25519 签名、SHA-256、DMG 及三类更新包。归档目标、可执行文件、Bundle ID、麦克风说明、十语言资源和组件出处一致。
- 隔离使用签名的 v1.6.6（2026123104）基线和该版更新解析器。发布前索引返回 schema 3 和三条双语摘要，只需 43,965,427 B Core 即可重建 444,074,171 B 的目标文件树。核对现代完整包回退，篡改的清单在下载前被拒绝。此次为 MOD 导入复用 ZIP 目录解析，保留更新路径和链接约束。未执行个人安装的原地替换、重启、回滚或 Beta 升级。
- 本地证据在 `evidence/mod-170/v1.7.0-2026123172/` 的 `sign.log`、`checks/accept-zip.log`、`checks/probe-staged.log` 和 `acceptance.json`。详见[正式包与回退](../reports/v1.7.0-mod-manager.md#build170)。

<a id="stable166"></a>

## v1.6.5 → v1.6.6 · 2026123104

- [v1.6.6](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.6) 的[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52983416611)通过。11 个公开下载文件的长度与 SHA-256 逐项匹配，原 Stable 公钥验证两份清单和旧协议完整包的 Ed25519 签名。新协议完整包和 Core 均已与签名清单中的散列核对。公开索引用真实 v1.6.5 解析器识别一次完整升级。新解析器以同一旧版为基线识别 Core。两者均取得三条双语摘要。此处未对个人安装原地升级。历史 v1.6.5、Beta.17、Beta.16 的发布记录与文件保持不变。
- [源码 699224c](https://github.com/LSJOP/helldivers2-fx-launcher/commit/699224c58c9cf61b5432aa7af1a149e2b7c3cfb5)。原先的兼容打包步骤在已签名产品上改写入口和迁移标志，再次签名。旧检查允许 DMG 和更新目标的入口不同。现在从一个签名产品制作三种传输归档，签名后不改 App。名称检查拒绝旧版 3103，核对十种语言、Bundle ID、麦克风描述、组件来源和原有公钥。
- 真实 v1.6.5 更新解析源码读取本地发布索引，选择 schema 2 完整迁移包（398,615,422 字节）。新版解析器读取独立的组件清单，在相同的 1.6.5 基线上复用 RF-FEX 和 Proton-JE，只传输 Core（43,471,602 字节）。完整包 398,633,394 字节。两个解析器都拒绝篡改的清单。
- 在私有主目录和隔离测试宿主运行两个原签名安装助手。分别用已发布的旧助手处理完整包、新助手处理已重组目标，检查真实目录交换、应用重启、确认回执、LaunchServices 与签名。挂载 DMG、完整包、旧协议传输包和 Core 组装结果对应同一 App。未覆盖用户的安装，未修改凭据或重置系统权限。
- 失败恢复覆盖启动崩溃、回执后崩溃、超时、目录不可写、旧版签名入口回退及跨通道拒绝。中断恢复首次暴露了助手自身入口与 App 入口的差异。修复后新旧两种目录的恢复都通过，并行同标识安装与 Beta 副本未被替换。3103 的旧版增量分发结果已失效。

<a id="stable165"></a>

## v1.6.4 → v1.6.5 · 2026123009

- [正式版功能源码 e414035](https://github.com/LSJOP/helldivers2-fx-launcher/commit/e414035e0ca5e95d9caf986c7d97595bc59e0d66) 直接继承 [Beta.17](../DEVELOPMENT_TASKS.md#beta17)。[Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52709940923) 的仓库检查通过。ARM64 排队超过十分钟，确认未接单后取消，Mac mini 使用 Xcode 27.3 和相同的固定组件完成打包。
- 使用原 Stable 公钥验证两份清单和签名。再用 v1.6.4 的更新服务、签名应用副本和隔离索引检查组件清单及下载选择。复用 JE 与 RF-FEX，Core 下载量为 42,208,859 字节。重建后的 256 项与完整包逐一匹配，覆盖权限、符号链接和文件内容。签名应用返回启动成功回执。
- 验证已保存的 DX12、Compatible 的 DX11、按环境覆盖、一次性迁移及失败恢复。新用户默认 DX11。隔离启动器识别 FX 1.14.0，中英文界面显示两种图形模式及默认关闭的 MetalFX。选择签名的 FX 1.11.0 副本时，启动器显示升级提示并禁止启动。没有替换正式安装、读取游玩盘或再次启动游戏。
- [云端校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52714032015)排队超过十分钟，改用 Mac mini 校验同一标签的签名、发布包及分发材料。本地用 `hdiutil` 只读挂载 DMG，与完整包比对。[v1.6.5](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.5) 已设为 Latest，中英文 README 已同步。发布事件触发的[重复校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52715890102)在运行器接单前取消。
- 匿名下载的 10 项资产与签名构建的大小和 SHA-256 一致。v1.6.4 更新服务通过公开索引识别 Stable 2026123009，验签通过，选中相同的 Core 包。Beta.16 更新服务独立识别并验证 Beta.17 2026123008 和更新包。v1.6.4、Beta.16 和 Beta.17 的标签与发布资产保持不变。

<a id="stable164"></a>

## v1.6.3 → v1.6.4 · 2026123001

- 源码 [d04fafd](https://github.com/LSJOP/helldivers2-fx-launcher/commit/d04fafdca2c28836b5cffc0d97979376e18d6d9c)。[Native CI](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52576618869) 云端 ARM64 完成构建和检查。原有 Stable Ed25519 信任根验证两份更新清单，核对 arm64、DMG、完整 ZIP、Core ZIP、SHA-256、构建号和提交。
- 用 v1.6.3 的更新服务代码和签名应用副本核验待发布索引。Core 增量包为 46,691,415 字节，重建结果与完整 ZIP 的 303 项内容及权限逐项一致，包括 6 个符号链接。两者均包含默认麦克风用途说明、十种本地化和离线更新摘要。在隔离的 macOS 测试进程中分别指定十种系统语言，重建应用的 `Bundle` 均返回对应的用途说明。FXFG 清单与 34 个负载文件、RF-FEX 和 Proton-JE 模块沿用 v1.6.3。
- 复用[麦克风实机记录](../DEVELOPMENT_TASKS.md#fx-mic)，未再次启动游戏，未验证远端收听。更新验证覆盖解析、下载准备与重建，未在用户的应用目录执行原位安装。v1.6.3 的十项回滚资产、签名与应用包已核验。
- [云端发布检查](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52582225426)排队超过十分钟，本地按同一流程验证签名和资产后发布，同步中英文 README。[v1.6.4](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4) 为 Latest。GitHub 的十项资产大小及 SHA-256 与签名后的交付记录匹配。核对公开清单、签名和校验文件，并抽查大型资产的公开下载。
- v1.6.3 更新服务通过公开索引发现 Stable 2026123001。从公开下载地址获取 Core 包并重建，303 项内容、权限和符号链接与发布前结果一致。核对 [v1.6.3](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3) 和 Beta.15 的标签、说明及资产未变。

<a id="stable163"></a>

## v1.6.2 → v1.6.3 · 2026122906

- 源码 [3d55642](https://github.com/LSJOP/helldivers2-fx-launcher/commit/3d55642adde4b0491618a1d4848044f1b5bfe15c)。[Native CI #329](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52523749062) 的仓库检查通过，macOS 作业排队 603 秒后切换到 Mac mini，同一提交按现有脚本完成 arm64 发布构建。已核对 DMG 405,477,062 字节、全量更新 401,750,278 字节、Core 46,589,942 字节、双清单签名及 SHA-256。复用 RF-FEX、Proton-JE 和原 Stable 更新公钥。
- 从原版 v1.6.2 公开 ZIP 还原隔离安装。旧版更新逻辑验证预发布索引的签名和组件树，另模拟 Core 下载中断，验证全量回退。由测试父进程交接给 v1.6.2 未修改的安装助手。两种路径在常规权限掩码 022 下均完成原位交换、真实窗口启动和正常退出。检查配置、选盘、隔离凭据和模拟存档标记未变。原版 v1.6.2 恢复副本可正常启动。未使用正式游玩盘，未模拟安装故障触发的自动回滚。
- 两条升级路径的「帧率记录」均仅显示性能优先开关，初始为关闭。在独立的偏好域内，用同一份组件代码跨进程验证开启和关闭都能保存。正式包的 FXFG 清单及 34 个负载文件与已验收的 Beta.15 完全一致。沿用统一完整性校验。
- 使用只读 DEV 快照的独立写时复制盘，父子进程的镜像仅含该副本及只读厂商层。云同步在游戏启动和退出时均关闭。FX 1.12.1、DX11/DXMT、1920 × 1080，在舰桥核对实际映射的四个 Guest 模块与 Beta.15 一致。同一进程内开启、关闭、再开启，两个独立的约 4 秒区间分别有 252 和 254 个生成帧时间落在相邻原帧之间。直通回执的[连续性问题](../acceptance/KNOWN_ISSUES.md)留给 Beta.16。这些数据仅用于确认显示路径。
- 开启时从游戏菜单正常退出。FX 仍运行时，游戏、Wine 和会话验证进程已退出，目标与意图文件已清除，画面层为空，生成计数不再增加，偏好仍为开启。随后正常关闭 DEV FX 和启动器，副本句柄及 SSH 监听均释放。未重复完整性能、画质或联机测试。
- [发布工作流 #48](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52529534521) 通过。发布后核对十项公开资产的长度和 SHA-256。使用 GitHub 当前发布索引，v1.6.2 更新器验证正式签名并从公开地址下载 Core，重建的 303 项与验收树逐项一致，含 6 个符号链接和文件模式。Beta.14 仍选中已签名的 Beta.15。旧版 v1.6.2、Beta.15 的 Release 标识、正文和资产保持不变。

<a id="stable162"></a>

## v1.6.1 → v1.6.2 · 2026122905

- 用 v1.6.1 原更新器逻辑和正式公钥验证签名清单。匿名公开索引选中 42,287,152 字节的 Core 包，已通过正式下载逻辑获取并复用相同的 RF-FEX、Proton-JE。重建后的签名文件树通过校验，启动器可执行文件与隔离安装一致。已签名全量包为 397,447,488 字节，DMG 为 400,833,914 字节。
- 发布前在隔离目录直接运行签名 v1.6.1，使用测试父进程将安装请求交给该版未修改的 Helper。正常权限掩码 `022` 下，组装后的 Core 与全量包均通过签名树校验、原位交换、真实 v1.6.2 窗口重启确认和正常退出。单独恢复完整 v1.6.1 副本，启动确认成功。未将此记录当作从用户界面点击下载或故障触发的自动回滚。
- 拦截外接卷、启动镜像、用户目录和 FX 启动。隔离的 settings.json、选择偏好文件、模拟存档标记及加密凭据保持一致，凭据可解密。偏好服务被隔离，仅核对偏好文件。没有读取正式游玩磁盘或真实存档。
- 额外设置 `umask 077` 时，v1.6.1 与 v1.6.2 完整包解压后都有 6 个符号链接从 0755 变为 0700，内容一致。此时 Core 重组失败会回退至全量包，完整包的签名摘要验证通过，Helper 在替换前拒绝权限不符的文件树。保留校验，受影响用户可通过已核验的 DMG 手动更新。

## 早期组件验收

> 2026-11-27 · 正式 v1.0.7 → v1.0.8 实机增量为 PASS。通过 GitHub Stable 服务仅下载 App Core 23.95 MB，复用 RF FEX、Proton-JE。旧进程退出，Update Helper 校验完整签名、交换 App 并在 8 秒内确认重启。正式证据见[基线验收](FX199_FRESH_USER_BASELINE.md)。以下为早期隔离验收。

本轮基于 `fix/first-run-ssh-access` 的 `c15b3afd9ab46be193954688e578560319e7bfde`，保留远端 main 的 Dashboard V003。长期自动更新归 `dev/core`。本轮使用现有环境分支联调，因为当前 `dev/core` 不含三项 Bundle 资源。使用隔离的测试 Bundle ID、单次本机测试密钥和环回 HTTP。未修改生产信任根或真实安装。协议和发行流程见[更新文档](../NATIVE_UPDATES.md#component-update-schema-3)。

## 真实 App 安装验收

| 场景 | 本机网络记录 | ZIP 请求至启动确认 | 实际结果 |
| --- | --- | ---: | --- |
| Core 独立更新，.1 → .2 | 1 个 Core，25,497,616 B，三个组件 0 请求 | 9 s | PASS，Helper 原子替换，新版确认启动，签名与目标树通过 |
| Proton-JE 独立变化，.2 → .3 | 2 个包，共 373,816,354 B | 10 s | PASS，Core + Proton-JE，RF 与 Runtime 复用 |
| 签名 Core 与目标签名树不一致，.3 → .4 | 1 个 Core 25,497,698 B，随后 1 个全量 574,082,635 B | 12 s | PASS，丢弃临时组装，回退并确认启动 |
| 新版主可执行文件立即退出，.4 → .5 | 1 个 Core，25,490,675 B | 9 s | PASS，安装后启动失败，Helper 自动恢复并确认 .4 |
| RF 独立变化，.4 → .6 | 2 个包，共 32,342,732 B | 9 s | PASS，Core + RF，Proton 与 Runtime 复用 |
| Runtime 4 独立变化，.6 → .7 | 2 个包，共 218,923,874 B | 9 s | PASS，Core + Runtime，RF 与 Proton 复用。Helper 清理本轮请求，既有历史日志保留 |
| RF 和 Runtime 同时变化，.7 → .8 | 3 个包，共 225,767,074 B，Proton 复用 | 10 s | PASS，英文设置单按钮执行并自动进入新版总览 |
| 旧正式版跨过渡版本升级 | 无生产桥接制品 | — | BLOCKED，Schema 2 路径保留，旧客户端仍受 512 MiB 限制。正式用户需已获批的过渡版或完整 DMG |

组件独立变化使用隔离标记文件，原始三项运行归档和二进制字节未改动。版本对使用实际签名 arm64 App。初始尝试的真实 Sparkle 目录链接暴露了扫描器跳过子目录的问题，随后修复并补充回归。外置卷隔离安装的 Helper 卡在创建事务目录，本机验收改用用户缓存目录内的隔离安装。未修改系统权限。

表内耗时由本机 HTTP 首个制品请求和 Helper 的启动确认或回滚确认时间计算。Proton 单组件轮按 0.5 秒间隔采样隔离安装与共享测试请求缓存，两处基线之上的峰值为 **1,201,196 KiB**。HTTP 下载临时区不在此采样范围。初版 Helper 在旧 App 退出后曾留有请求缓存。加入身份绑定清理后，Runtime 和多组件轮不再增加请求缓存目录。未主动清理早期证据。

Core-only 签名测试 App 的逻辑大小为 **614,695,000 B**。其完整 ZIP **574,082,203 B**，DMG **577,637,507 B**，Core ZIP **25,497,616 B**，下载制品节省 **95.56%**。请求数和字节数不含少量签名清单及发布列表。签名完整 App 使用三项未改动的内置资源。两次纯 Core 情形下，UI 与 Swift 逻辑变更均由同一 Core 包承载。没有分别制作 UI-only 和 logic-only 两份制品。

## 自动化与剩余工作

- 发布服务测试覆盖单组件、多组件、完整复用、本地指纹不匹配、较旧的基础构建、全量优先、签名、哈希与中断处理。ZIP 测试覆盖路径、符号链接和大于 2 GiB 的稀疏文件。大于旧上限的 **574,082,635 B** 全量 ZIP 已在实际回退中通过。
- 错误签名不进入全量备用。已签名的制品按长度、哈希及路径校验，Helper 继续使用原有事务记录、旧版备份、启动确认及交换恢复。实际磁盘写满、临时目录不可建、强制关机或重启中断均为 NOT_TESTED。下载中断、损坏摘要和恶意路径的结果来自自动化夹具。没有连接生产更新 feed。
- Release 与 CI 的受控资源禁用规则保留。组件工具拒绝私有输入进入正式制品，隔离环回 transport 仅编译在 Debug 并限测试 Bundle ID。中英文设置页与更新后总览、首次配置入口均通过 App 交互复核。三个组件仍未批准公开分发。
- Guest 任务仍开放。只读探测确认目前仅 FX 1.9.9 独立副本被运行实例持有，SSH 前置监听返回 banner。之前认证后检测的 TIMEOUT 根因未确认。真实缺失安装、离线、两次重启和游戏验收未从此次 App 更新推断。见[环境验收](RF_FEX_BUNDLED_DEPLOYMENT_ACCEPTANCE.md)。

[隔离验收 App](</Users/sunsan/Library/Caches/HD2-component-live.wE1JC8Ka/HD2FXNative.app>)。本机测试制品保持在 Git 忽略目录内。
