# Persistent development ledger / 开发任务台账

后续启动器任务从最新 `dev/dot` 接续，核对包含 `35c1019`。按[统一基线规则](../BETA_DEVELOPMENT_RULES.md#开发与验收)接入变更，历史版本只用于查证和回滚。

<a id="mods190"></a>
## v1.9.0 · 网络与 MOD 管理

[2027-01-02T13:07:54Z](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.9.0) · [源码 9bc8936](https://github.com/LSJOP/helldivers2-fx-launcher/commit/9bc893620058e4a994188cd43f5de6a9181d15e2) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53298108681) · [发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53301065159) · [更新验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable190)

- 从公开基线 `ac2ee79` 独立接续。共享规则 V1.2.0 见 `e56448b` 和[交付规范](mods/MOD-RELEASE.md)，受管 HUD 1.3.1 候选为 `7c2c22f`，启动器功能为 `40fdb13`。交付记录为 `a943213`。
- 网络来源 `a39693c`，报告 `93997e9`，从公开基线采用 `network-only-ac2ee79.patch`，独立合入 `12a032b`。两项交付仅语言表重叠，逐键核对未发现同键异值。十种语言各保留 13 项 MOD 改动，另有网络改动各 152 项（简体中文、英文）、162 项（德文）或 163 项（其余七种语言）。详见[网络与系统 IPv6](STEAMOS_NETWORK_SETTINGS.md)。
- 复用网络回环、97 项网络检查、50 项系统 IPv6 隔离断言和无 NAS 记录器检查。未验证此轮真实对局、多人 P2P、实体 NAS 或 Mac IPv6 实写。正式版沿用标准 gvproxy-eim 和包装脚本，实验转发器、物理桥接、共享网络及双网卡留在独立研发分支。
- 原 GameBanana #558725 v2 记录为下载已校验、未请求安装。现在把检查后的安装请求交给原导入及事务引擎，按 FX 环境、游戏构建、来源、版本、包摘要及前置约束恢复。失败、取消和等待均与部署成功分开。仅精确匹配的已管文件可显式原版本重装。受限来源保留作者入口和授权选取。
- 隔离 macOS / FX 1.15.1 / 游戏 Build 27243501。真实缓存副本通过 Finder 定位，离线任务恢复和取消已检查。连接后自动部署三个文件并启用，单独卸载后 MDL3、Data Hub 和 Ping Overlay 的八个补丁及原游戏文件匹配原记录。运行中拦截、故障回滚及重试用事务夹具验证。未变更正式游戏配置。
- 断网或无可装版本时，精选推荐及 FX 官方仍显示唯一原创 HUD。只有受信任的适配版本能提供安装权限。隔离 DEV 通过签名 1.3.0-dev.1 的下载、排队、安装、启停设置、配置与卸载保留配置。1.3.0 手动版 `watch` 不具备受管 `run` 契约。1.3.1 候选仅完成本地构建和接口检查。正式客户端上架、实际随游戏启停、全屏连续性及战斗避让待验证。未开放 Stable 受管安装。在线目录及两份独立 HUD Release 的内容均与启动器发布前一致。
- 复用本地忽略目录 `evidence/managed-hud-131/` 的运行截图、回执和定向检查。实测后补充队列唤醒、过期任务隔离、重试及按钮提示，已增量编译，未重复启动虚拟机。
- 集成测试模拟了十次游戏启停，包括进程短暂消失、主动探测暂停与恢复、离线标记、最近八场保存及 MOD 安装条件。启动资源、图形模式脚本、官方性能读取和更新助手均与 v1.8.2 相同。相关自动化检查通过，本次未运行游戏或实测帧生成。
- 签名版在隔离、断网、未运行 FX 的环境截取 15 张中英文实窗。[网络摘要](images/zh-CN/v1.9.0/network.jpg)显示证据不足，[详细诊断](images/zh-CN/v1.9.0/diagnostics.jpg)及[异常时间线](images/zh-CN/v1.9.0/timeline.jpg)可进入，[FX 官方筛选](images/zh-CN/v1.9.0/official.jpg)显示唯一 HUD。图像资源 44 项和映射 33 项通过校验。
- v1.7.0 固定坐标检查报告了 HUD 插入后的封面换位和总览下移。新增网络操作行后，启动按钮和 FX 控件均下移 26 pt，启动按钮仍高 40 pt，切换网络和内存时位置相同。按实际位置复核 21 处，封面与已发布的 v1.8.1 原图比较，结果均在原阈值内。保留旧检查结果与基准。私有证据在统一工作树的 `evidence/delivery-190/`，含 `merged.json`、`check-integration.log`、`visual*.log` 和 `layout-evidence.json`。

<a id="mods182"></a>
## v1.8.2 · MOD 独立交付与来源

从 dev/dot 的 83bdafe、16ad7fb 提取 MOD 改动。撤回四个错误的原创归类与包，保留历史指纹。自动安装默认关闭，运行游戏时禁止替换。参见[专项规则](mods/AGENTS.md)。沿用全部五项外部共享 Skill。

[Actions 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53284422391)与[独立发布](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53284584387)对应 cc439fb。DEV 1.3.0-dev.1 通过真实 GitHub 下载、客户端验签、摘要及隔离安装，默认停用，Stable 不接收。兼容参数为隔离测试输入。新版宿主游戏生命周期、全屏持续读数和战斗遮挡未完成实测，不能提升为 Stable。保留原版 Ping Overlay。

<a id="mods181"></a>
## v1.8.1 · 2027010102 · MOD 浏览、下载与管理

- [v1.8.1](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.1) 已发布并设为 Latest。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53132494377)与[公开更新检查](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable181)通过。GitHub 浅色、深色和窄屏布局已核对，语言入口、图片和正式下载地址有效。

- 2027-01-01（UTC+8），`feature/mod-manager` 客户端源码 `c6bb2f0e9280d17f8363774c61f56aad4c002092`。沿用 v1.8.0 与 `6762d06`。卡片精修及离线能力保留，补齐分页、合规直连下载、装备与资源冲突、本地匹配、分享、更新提醒、最近浏览和空间管理。同步中英文说明和 10 种语言。
- [研发与验收记录](reports/v1.7.0-mod-manager.md#v181-针对性验收)包含两个真实 GameBanana 包的隔离安装、失败恢复、重复识别、卸载及离线实窗。`evidence/mod-181/browse/verified.json` 汇总 53 项检查和 10 个视觉区域。`pin-assets.log` 记录最后一次纯平台逻辑变动后的应用包保护检查。
- [目录字段](reports/v1.7.0-mod-manager.md#v181-可选识别字段)向后兼容，正式候选沿用 `142ae9d` 的原始 JSON。已验证目录引用的 GameBanana JPEG。自托管 Raw WebP 尚缺真实样本，本机未安装英译简中语言包。未启动 FX 或游戏。
- [首次构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53129800707)发现目录去重测试把不同的 GameBanana 原帖计作同一个样本。已改为按原帖核对去重、热度和兼容性，目录测试六组通过。修复仅涉及测试，未改动客户端和目录数据。
- 已获正式发布授权。[源码 39eea34](https://github.com/LSJOP/helldivers2-fx-launcher/commit/39eea3447904d685052cb58a1ee462cee9524224) · [ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53130899376) · [签名、增量与回退](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable181) · [中英文实窗](reports/v1.7.0-mod-manager.md#build181)。沿用本版已有验收。

<a id="mods180"></a>
## v1.8.0 · 2027010101 · MOD 管理、界面设置、首次引导和环境检查

- [v1.8.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.8.0) 正式发布并设为 Latest。[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53042660189)与[公开更新检查](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable180)通过。已匿名打开英文浅色、中文深色和窄屏中文版 GitHub 页面，核对下载链接、语言定位及实际 MOD 图片。

- 沿用 v1.7.0 的工作区、主题资源和受管安装事务。`df9cb2b` 恢复双主题，记录已验收的旧版窗口和资源。`a2536a2` 合并界面设置，接入在线推荐和图片缓存。`cfc84e2` 分开保存安装快照、验证证据和版本备份。`56ea625` 统一三个标签的工具栏和状态，增加多包预览、逐项安装、恢复及重试。
- [MOD 验收与限制](reports/v1.7.0-mod-manager.md#mod-library-v180)包含真实下载、临时文件系统安装、失败恢复、离线重启、切换镜像以及定时与缓存检查。使用隔离窗口与既有实测证据，未修改日常游戏环境。

- 从 `56ea625` 接入 `d72159b`，`0065a62` 修正 Esc 焦点，`083ec96` 保留原总览选择并验证同版重启。七步引导临时定位真实控件，退出即恢复。首次安装、已有用户升级和普通重启共用一次启动判断。
- 沿用「检查环境」和日志。离线只读最近有效记录。写入前展示变更，确认后复核镜像、会话和配置，仅处理匹配的缺项或受管冲突。保留已有备份与回滚机制。无可靠证据时不修复，不以历史记录证明当前插帧已启用。
- `083ec96` 隔离 Debug 构建通过。两套主题、中英文和两档窗口共 28 处高亮、90 处保护区域比对通过。验证七步跳过、返回、完成、Esc 及升级弹窗。环境 72 项、部署与恢复 212 项、更新管理 45 项通过。实窗和资源证据保留在本地 `native-app/evidence/startup/` 下的 `window-checks.log`、`comparison.json` 和 `bundle-verify.log`。
- [源码 c36cbeb](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c36cbebdcb47b3d70b598e9d1b213a5eeb76da4b)使用[ARM64 构建](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/53040052226)的同一套输入。[增量校验](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable180)及[正式包实窗](reports/v1.7.0-mod-manager.md#build180)通过。原始截图、窗口尺寸和摘要保存在本地 `evidence/mod-180/comparison/FX-Launcher-v1.8.0-UI/`，双语 README 只引用逐张复核过的发布窗口。
- 两项开发合到 `091fd54` 后，按[发布日志 Skill](../.agents/skills/hd2fx-release-notes/SKILL.md)将五条更新写入同一版本的离线索引、十种语言及双语日志。本次未启动 FX 或游戏，未做 Beta 原地升级、舰桥、退出恢复、联机或性能复测。

<a id="mods170"></a>

## v1.7.0 · 2026123172 · MOD 管理 · Stable 已发布

- [v1.7.0](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.7.0) 的[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52993704247)通过，首页同步提交 [0f72038](https://github.com/LSJOP/helldivers2-fx-launcher/commit/0f72038c799d037f1842f63f9a2954fb5b585f3b)。检查 GitHub 浅色、深色和窄窗口、语言跳转及下载入口。保留 v1.6.6 完整回退包和 Beta.16、Beta.17。
- 管理与恢复 `e1c3d64`，三分类和 HUD 初版 `d642033`，共享前置、资源入口及归档导入 `fb05e83`。独立分支 `feature/mod-manager` 继承 `699224c` 的应用名称与更新迁移，初始独立回退点 `554baed`。[研发与验收报告](reports/v1.7.0-mod-manager.md)记录版权、构建、安装与恢复边界。
- 所有项目默认未安装。两个第三方 HUD 当时共用一个内置前置，合计 8,743 B。用户按需获取的作者原件不进入发行包。只支持旧构建的候选移出产品清单。25 项导入及事务用例通过，早期独立 DEV 实测可复用的部分见报告。
- 正式源 `45d4d3f` 包含依赖检查 `8b9ba3b` 及兼容性筛选 `f2c451e`。DMG 构建 `2026123172` 在[隔离环境](NATIVE_DEVELOPMENT.md#dev-disk-isolation)完成中英文实窗、原版前置合包、两款 HUD 安装与受管卸载。五项部署共 14 个文件，前置各一份。正式盘与原有 Ping 未改动。
- [签名、体积和回退](reports/v1.7.0-mod-manager.md#build170)及[更新检查](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable170)见对应记录。最终构建按本次范围未启动游戏。舰桥、游戏退出后恢复及任务内数值仍未在新增前置的组合上复验。参见[已知限制](acceptance/KNOWN_ISSUES.md#mods170)。

<a id="stable166"></a>

## v1.6.6 · 2026123104 · Stable 已发布

- [v1.6.6](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.6) 的[发布校验](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52983416611)和公开下载复核已通过。复用同一份 ARM64 制品，未重复启动游戏。实拍包括简体中文系统的 Dock 悬停、访达、只读 DMG、三种语言的菜单栏与关于窗口，以及两条安装路径重启后的界面。本机的 Dock 在指定应用语言后仍按系统语言显示简体中文。
- [源码 699224c](https://github.com/LSJOP/helldivers2-fx-launcher/commit/699224c58c9cf61b5432aa7af1a149e2b7c3cfb5) 使用[统一名称和迁移策略](NATIVE_UPDATES.md#product-identity)。[更新验收](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable166)记录安装、注册和恢复。保留 v1.6.5 的十项交付、Beta.17 和 Beta.16 原发布物。按[启动器规则](https://github.com/LSJOP/helldivers2-fx-launcher/commit/764448a266bc1f51353b8fd69c979ff66a76e112)和 [Proton-FX 规则](https://github.com/LSJOP/Proton-FX/commit/de82fef2f9ebb5430f9190d204cdc3fb839628dc)暂停 Beta 迭代。
- [显示实测版本 db892ed](https://github.com/LSJOP/helldivers2-fx-launcher/commit/db892ed9664cb524e16df2d18689963290a6d710) 之后仅调整产品标识、更新交付、名称显示和相关验证。保持图形逻辑、原有十语言界面和三套音效。复用已验证的实机结果。
- [2026123102](https://github.com/LSJOP/helldivers2-fx-launcher/commit/7019b8d8acff72ee30dc23e85f06e3ae7f9b059e) 签名界面核对三档 Native 预设、独立超分自定义及 DX12 限制。流畅优先和画质均衡分别为 1080p、1440p 加官方 2×，画质优先为原生 4K。均关闭超分。仅在能力满足时允许应用。八组历史 DX11 结果沿用原显示环境，未写入预期帧率。超分与插帧组合存在帧间隔不均，当前不开放。
- 2026123102 的 1080p 舰桥实测与 2026123103 的同会话统计回放继续有效。两份真实配置副本配合模拟模式列表验证多档预设、超分、尺寸冲突拒写和逐字节恢复。偏好测试覆盖外部修改、中断及恢复。
- 可枚举 4K 的隔离 DEV 盘保留了缺少前缀身份字段的旧 JE 配对记录，Steam 已使用 Compatible。比对只读参考盘、两套前缀、配置和旧标记后，仅在副本按旧版记录恢复原版 JE，保留独立 Compatible 前缀，归档旧 DX11 前缀、钩子与记录。沿用原校验，复核正式版 Compatible 0.3.3 的 54 个固定文件。
- 2026123103 在 FX 1.14.0、游戏构建 27243501、DX11 和 DXMT 下取三段约 30 秒的单人舰桥样本。SteamOS 桌面保持 1080p，Steam 全局游戏分辨率保持 4K，无单游戏分辨率覆盖。1440p 原生、4K 原生、1440p 原生加 DXMT 1.5 倍超分的可见游戏层依次为 1440p、4K、4K，各 6 次记录一致。后两段共用同一台预启动的签名 FX，开启官方 WMTR 呈现日志。普通分辨率变更未重启 FX。
- 候选在 FX 停止时写入单游戏插帧项。开启后 FX 与启动器有同一条原始 39、屏幕 78 FPS 快照，不代表平均值。关闭后两段分别显示 739、1,353 个原帧，生成帧及生成请求均为 0。未测运行中热关闭。客户区和超分由独立采样核验，启动器仍可能显示未获取。诊断会话的独立日志不更新上次游戏卡片。
- 候选随附的 Guest 程序回滚至原生 4K，再恢复原有 1080p 和超高画质，清除受管超分脚本。启动器回读一致。游戏重写三个小数的文本，Float32 值一致。关闭插帧时临时 DEV 偏好从三个键变为一个，隔离偏好服务的合成测试也观察到缓存与文件不一致。未测试生产偏好域。
- DX12 首次切换时，旧 FX 正常退出，新进程等待系统钥匙串提示，切换超时。用户取消提示后验证隔离盘并重新连接，重选 DX12，从 Compatible 切至原版 JE。第一次游戏进程 45 秒后提前退出，原因未明。同一实例复验到达舰桥，SteamOS 前台 30 秒，确认 JE、D3D12、Vulkan 和 VKD3D 队列、交换链活动，DX11 控件禁用。macOS 未持续前台，着色器仍在编译，不评估性能和长期稳定性。游戏、Wine、FX 和本次候选均正常退出。离线核对参考盘、Steam 设置、云存档与缓存未变，临时偏好已归档并恢复为原先不存在的状态。未重置钥匙串或改动凭据。
- [音效及来源](development/THEME_AND_SOUND.md)包含三套独立主题，每套十个 48 kHz PCM16 文件。保留静音和音量，默认星舰指挥终端。选择和试听复用同一播放通道，游戏运行期间静音。十语言经自动检查，两套视觉主题用中英文签名窗口核对单组控件、禁用状态及中文试听中断。压缩包内音效净增 1,054,242 字节。
- 本地构建证据按构建号保留。3104 的验收目录包含签名制品、应用和系统实拍、更新安装日志。3103 下的 checks/4k/index.html、原始显示数据与回退记录继续作为图形验收证据。

## v1.6.5 · 2026123009 · Stable

- [源码 e414035](https://github.com/LSJOP/helldivers2-fx-launcher/commit/e414035e0ca5e95d9caf986c7d97595bc59e0d66) 与 [Beta.17](#beta17) 共用已验证的功能。沿用独立签名、更新通道和磁盘身份保护。发布和回滚见[开发状态](DEVELOPMENT_STATUS.md)。

<a id="beta17"></a>

## v1.6.4-beta.17 · 2026123008 · 统一官方 MetalFX

- 基于已发布的 Beta.16 和 v1.6.4 正式版历史。最低 FX 1.14.0，停用自研插帧专用链路。仅保留[当前组件](environment/ENVIRONMENT_COMPONENT_MANIFEST.md)和必要的迁移及回滚。
- 两种模式统一在实际启动前核对映射。DX12 切换需处理旧 DX11 参数，禁止覆盖不同账户、未知工具或并发修改。实机与发布结果见[版本状态](DEVELOPMENT_STATUS.md)。
- 首个候选 `595b406`（2026123005）在隔离 DEV 的图形迁移前停止，未发布。当前映射已是 Compatible，Guest 仍留有 JE 的配对 Prefix。修订后仅允许在当前 Vulkan 主机或有对应恢复记录时移交，先核对机器、Prefix、映射和启动参数，遇到冲突保留原环境。

- `dfe3b42`（2026123006）已验证 DX11 舰桥、官方插帧启停与麦克风。首次组件准备被拒，重试成功。DX12 载入时自行退出。FX 诊断自动发送了一份 SteamOS 无响应报告。启动器错过了延迟写入的 DX11 记录。该候选未发布。后续私有启动显式关闭诊断，仅在准备期等待 Steam 探测进程退出，并在原有 30 秒归属限制内复查记录。
- `e999705`（2026123007）一次启动进入单人舰桥，完成官方插帧启停、DX12 短测及资源释放。DX12 的 JE 内嵌 VKD3D 未被识别，DX11 记录在请求关闭后约 85 秒才结束，该候选未发布。2026123008 只修订观察逻辑。按同一进程的 JE、Vulkan 和游戏 D3D12 模块确认路径。只有进程、渲染器和会话已绑定时才允许在 120 秒内关联延迟记录，仍核对唯一日志、时长及统计。两次 DX11 和一次 DX12 记录及模块映射隔离回放通过。
- [发布构建 2453cf7](https://github.com/LSJOP/helldivers2-fx-launcher/commit/2453cf7bcc6bbcc1e3984799a8b26bf97165511f) 复用 2026123007 的独立 DEV 冷启动、DX11 舰桥、开关恢复、DX12 出画（聚焦 102 秒）及释放证据。相同游戏、渲染和音频组件下，2026123006 的 32 个 1 Hz 有效样本分为 21 秒及 11 秒两段，原始约 59.7 FPS，FX 报告屏幕约 116.0 FPS。麦克风 12 个窗口中 9 个有真实输入。未验证多人语音或操作输入延迟。
- 2026123008 使用原始采集数据和模拟绑定，验证 JE 模块识别、延迟记录重试和隔离设置持久化。此次修订没有重新运行游戏。旧候选失败证据及发布回滚包均保留。

<a id="beta16"></a>

## v1.6.4-beta.16 · 2026123004 · 官方 MetalFX 已发布

- [实机证据与交接](handoff/beta-metalfx-ui.md#beta16)支持方案 A。FX 1.14.0 使用官方 MetalFX，旧偏好只在 FX 1.12.1 生效。暂停重复算法、调度和 Presenter 开发。DX11 继续默认。独立 DX12 短测只证明可运行。A3、A4 和 GPTK 保持冻结。
- 保留 [41e1653 麦克风权限修复](https://github.com/LSJOP/helldivers2-fx-launcher/commit/41e1653ef3eb144664cbfa0906ca3cbf3416d7d6)、十种用途说明、磁盘硬隔离与 [Beta 发布规则](../BETA_DEVELOPMENT_RULES.md)。[Native CI #340](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52606424287) 排队超时后，本地按 [be1991b](https://github.com/LSJOP/helldivers2-fx-launcher/commit/be1991bffa0902650bc27fa5787b74a6c9caa307) 和相同的锁定输入编译。[Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4-beta.16) 复用原候选和冷启动验收，公开资产、签名与 Beta 更新通道已核对。

## v1.6.1-beta.15 · 2026122904 · 已发布

[Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) 已按 [启动器 c6f9c25](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c6f9c251724b73a4a61f72c24f94c617867cdbde) 的同一份已验签候选发布。Beta 通道已更新，保留 Beta.14 完整回滚。[联合验证](handoff/beta-metalfx-ui.md#beta15)包括局部画质改善、未证实的原帧及延迟收益和未通过的直通连续性检查。

## v1.6.1-beta.14 · 2026122903 · 已发布

[Beta.14](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.14) 对应 [4db62d3](https://github.com/LSJOP/helldivers2-fx-launcher/commit/4db62d36641ab7f587b97f53d2806e7b4efe1feb)。本机 arm64 产物通过[一键冷启动及实际显示验证](handoff/beta-metalfx-ui.md#cold-isolation)，同件发布并验签。[交付状态](DEVELOPMENT_STATUS.md)保留数据、回滚及下一版范围。#320 仅供事故取证。

## v1.6.1-beta.13 · 2026122901 · 已发布

[d170214 的发布与验证记录](DEVELOPMENT_STATUS.md)覆盖 FXFG 0.1.0-beta.3 的纯 VT 优化、签名验收件、实显与 Beta 更新通道。回滚点为 Beta.12 `35c1019`。保留实验路线冻结状态。

## v1.6.1-beta.12 · 2026122802 · 已发布 Pre-release，统一研发基线

`refactor/launcher-beta11` 从 `2141db7` 继续，保留首轮 `26c6f43`、第二轮 `3b6a0fd` 和 `e686d15`，发布回滚点 `e33e00b`。第三轮 `47ee3c9` 优化运行观察、任务取消和视图刷新。`35c1019` 解决历史截图指纹差异，[一次构建及签名](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52258876159)与同件校验通过。一次单人舰桥实机验收已完成，主动退出时的游戏报错按现行规则不阻塞。[Beta.12](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.12) 已同步 Beta 更新通道，见[实机及同件发布记录](DEVELOPMENT_STATUS.md)。

## v1.6.1-beta.11 · 2026122801 · 已发布

[当前状态及验收证据](DEVELOPMENT_STATUS.md)记录候选 e33e00b 的实机范围、同件发布与已知限制。[Beta.11 更新清单](https://github.com/LSJOP/helldivers2-fx-launcher/releases/download/v1.6.1-beta.11/beta-update-manifest.json)使用现有 Beta 信任根。

## v1.6.1-beta.10 · 2026122701 · 已发布

启动器 7ad6db3，Proton-FX fa2c5d4，FX 1.12.1，tail1121 576e13f / 3ff62aa。隔离 Guest 的空目录安装、Windows 进程启动、复用、修复、0.3.2 升级及故障回滚已验证。[签名输入](https://github.com/LSJOP/Proton-FX/actions/runs/52078045934)通过。已完成后续签名、实机和发布。详见[交接](handoff/beta-metalfx-ui.md)。

## Beta.10 · tail1121 · FX 1.12.1 DEV

启动器 Core e430792 在内部验收构建中按签名清单选择 Proton-FX 576e13f / 3ff62aa，默认关闭。签名组件与保留的 Guest 文件、租约、430 条状态回放、负例和事务夹具通过。普通构建拒绝该 DEV 清单。见 Proton-FX 私有证据 beta10-1121/stage6/launcher。独立游戏会话 6 次交接成功，瞬时零回执仍保留。后续验证启动器 UI 到游戏的端到端启停和回退，画质仍为实验。未发布。

## Beta.9 · FX 1.11.0 · 2026-12-14

从启动器 c03b121、Proton-FX f24bcb5 续测。[记录与规范](testing/FX_BENCHMARK_PROTOCOL.md)。官方 ARM64 路径 EAC 206，暂停 B。原厂 DXMT 在两版 FX 退出均出现 PartyWin / WINHTTP 执行访问异常后 409，菜单退出亦复现。FXFG DEV 同场景 120 秒 OFF / ON 去重呈现 59.14 / 116.75 FPS。尚缺签名集成、启动器联动与异常回退实机验证。未发布 Beta.9。 画质续测（1841fec / e92a219）发现近景快转块状破碎。DEV 回退有效但过于频繁，保持默认关闭。启动器 Guest 层校验已在实机通过。

<a id="fx-mic"></a>
## v1.6.4 Stable · 2026123001 · microphone access

[v1.6.4](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.4) is the Stable update. The [hosted verification](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52582225426) waited more than ten minutes for a runner. The same release checks ran locally before publication and README synchronization. Both public manifests passed signature checks. The v1.6.3 update service found v1.6.4 on the live Stable channel and rebuilt the app from the public Core download. The [v1.6.3 rollback](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3) retains all ten assets.

The [Stable source](https://github.com/LSJOP/helldivers2-fx-launcher/commit/d04fafdca2c28836b5cffc0d97979376e18d6d9c) includes [41e1653](https://github.com/LSJOP/helldivers2-fx-launcher/commit/41e1653ef3eb144664cbfa0906ca3cbf3416d7d6). The [Beta.16 baseline](https://github.com/LSJOP/helldivers2-fx-launcher/commit/efeaac94cbf7d0c8e96ada9759cb0982f999980f) carries the same permission strings and regression check. Its [ARM64 build and checks](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52576954599) passed. The published Beta.15 release is unchanged. [Delivery and rollback](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable164) are tracked separately from the hardware results below.

**Hardware evidence from the patch test.** The isolated test app reused the v1.6.3 build 2026122906 executable and payload from `3d55642`. The only product changes were the microphone purpose string in Info.plist and ten localized InfoPlist.strings files. The test bundle was signed locally and checked against the frozen inputs. The bundle check rejected the old app for the missing key and passed on the patched app. Locale checks, plist lint, signature and resource verification passed.

- **Read-only diagnosis.** The live v1.6.2 launcher was responsible for FX 1.12.1 microphone requests. macOS recorded 31 refusals for missing `NSMicrophoneUsageDescription`. The game held an active Wine recording stream, yet all 192,000 input values were zero over two seconds while playback had signal. ALSA exposed both directions. PipeWire was unmuted on `output:stereo-fallback+input:stereo-fallback` with the VirtIO input selected. The playback monitor was a separate endpoint.
- **History.** The [earlier output-only workaround](environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md) addressed [FX #177](https://github.com/fxgl/steamac/issues/177). [PR #203](https://github.com/fxgl/steamac/pull/203) covers asynchronous startup. No matching legacy receipt or pending recovery was present. Keep `restore_audio()` and `duplex_audio()` scoped to existing recovery paths. No device, volume, mute or migration changes ship in this patch.
- **Steam.** On the existing isolated v1.6.3 writable DEV copy, the desktop voice test bound steamwebhelper capture and playback. Two four-second windows showed input peaks of 20,910 and 27,318 in signed 16-bit PCM, meter movement and playback signal. Temporary desktop graphics flags avoided a black window and Zink failure. The test changed DEV gain automatically and it was restored from 89% to the original 130%. This run used the development host's permission context.
- **Game.** With the launcher as the responsible process, macOS prompted once and recorded approval. FX opened the DualSense input at 48 kHz stereo after 6,519 ms including user response, then in 57 ms. HELLDIVERS 2 used open mic through Proton-FX and WinePulse. The same capture stream stayed bound to input 48. The in-game voice indicator responded to speech. Four-second meters on the bound source and separate playback monitor yielded the following counts. No audio recordings were retained.

| Live state | Nonzero input / 384,000 | Nonzero playback / 384,000 | Presentation change |
| --- | ---: | ---: | --- |
| Off | 330,120 | 382,855 | 445 original, 0 generated |
| Performance | 377,237 | 382,536 | 280 generated |

**Restart.** A new launcher process and Guest boot retained approval without prompting. FX opened the same device in 81 ms and 279,892 of 288,000 input values were nonzero in three seconds. After the [DEV launch selection issue](acceptance/KNOWN_ISSUES.md#fx-mic), selecting Performance through the existing launcher returned the game to the bridge with the same Steam Proton-FX mapping. FX reopened capture in 85 ms without a prompt. In two new four-second samples the same game stream had 380,251 nonzero input values with generation active (+270 presentations) and 381,427 after restoring Off (+494 original, 0 generated). Playback had 382,552 and 382,792 nonzero values respectively.

**Scope.** The signed FX worker, its physical writable image, read-only layer, listener and authenticated Guest were checked under the [DEV isolation policy](NATIVE_DEVELOPMENT.md#dev-disk-isolation). The game, FX and test launcher exited normally. The disk lock and listener were released. AppID 553850 Cloud sync stayed disabled with no transfers or conflicts. Local evidence set `fx-microphone-20261230` includes `levels.txt`, `tcc.txt`, `first/steamMic{1,2}.log`, `second/{off,actualon}-{mic,mode}.log`, `fourth/aggregate.txt` and `replay/cold-{game,off}-results.log`. See [remaining limits](acceptance/KNOWN_ISSUES.md#fx-mic) and the [separate DEV compatibility issue](acceptance/KNOWN_ISSUES.md#dev-tool-choice).

## v1.6.3 Stable · 2026122906

[v1.6.3 Stable](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.3) shipped from [3d55642](https://github.com/LSJOP/helldivers2-fx-launcher/commit/3d55642adde4b0491618a1d4848044f1b5bfe15c), based on v1.6.2 and the production tree at `ebfa287`. The Mac mini took over after the hosted arm64 queue exceeded ten minutes. [Release verification #48](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52529534521) verified the signed draft, promoted it to Latest and synchronized both README files. The 10 public assets matched the approved sizes and SHA-256 digests. The v1.6.2 rollback and Beta.15 assets are unchanged.

The Performance switch defaults to Off. The paired payload, including all 34 files, matches [Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/commit/c6f9c251724b73a4a61f72c24f94c617867cdbde). Quality remains exclusive to Beta. The [component notes](NATIVE_UPDATES.md#metalfx-in-stable-core) describe update and rollback. [Targeted checks](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable163) covered both upgrades, preference persistence, real generated presentations, live Off and On, and cleanup after exit. The [passthrough receipt issue](acceptance/KNOWN_ISSUES.md) remains with Beta.16. A3, A4, DX12 and GPTK stay frozen.

## v1.6.2 Stable · 2026122905

[v1.6.2](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.2) shipped from [39d6cb7](https://github.com/LSJOP/helldivers2-fx-launcher/commit/39d6cb71c49f0fb3240870258e76a96971f22374) with the v1.6.1 architecture and selected changes from `47ee3c9`, `3b6a0fd`, `38a34ec` and `45ee32a`. [Native CI #326](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/52504804811) built the release archives and ran the UI checks. The Mac verified the complete Actions artifact and signed the update manifests with the existing Stable key. The Mac also ran targeted regression tests for disk binding and process I/O (30), same-GPT file isolation and task observation (22), FX identity (43), session credentials (77), the update manager (45), network observation and AppKit log edits. The diskless Swift fixtures redirected temporary paths without modifying production sources. No game performance or stability gain was measured.

The Stable client recognizes the signed v1.6.2 update and ignores Beta. [Installation evidence and restrictive file modes](testing/COMPONENT_UPDATES_ACCEPTANCE.md#stable162) cover both packages and rollback. [Beta.15](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.15) remains separate. See the [Beta.16](https://github.com/LSJOP/helldivers2-fx-launcher/blob/9328d0fbe043aca8026bfbf4da6ccf0233efa5db/docs/DEVELOPMENT_TASKS.md#beta16) handoff for outstanding work.

## Historical Beta ledger

Beta.5, Beta.6 and the restricted Beta.7 public signed Pre-releases are delivered. The production public update service and full fallback passed; the exact Beta.5 GUI discovered a signed Beta.6 candidate; historical installation/restart and runtime evidence remain recorded below; current Beta acceptance follows [Beta rules](../BETA_DEVELOPMENT_RULES.md). The Beta.4 notes below are a historical baseline, not current certification. Scope includes the original §1–59 and all later additions. Code presence, fixture results, on-device observation and public delivery are separate. Links use public source or CI evidence; no local account names, credentials or test image paths are recorded.

- Repository: `LSJOP/helldivers2-fx-launcher`, `dev/dot`, [PR #24](https://github.com/LSJOP/helldivers2-fx-launcher/pull/24).
- Baseline: [Beta.3 / 44db25c](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.0-beta.3), [macOS CI #178](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47909933708), [reused PR validation #179](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47909949824).
- Resume: read this ledger and the most recent version audit before editing. Retain outstanding rows and validated evidence when resuming or publishing.
- Historical Beta.4 update blocker (superseded by independent provisioning below): authenticated repository metadata on 2026‑12‑07 UTC reports zero Actions secrets and zero deployment environments; there is no provisioned independently trusted Beta signing key. Never use Stable trust, disable verification or claim public in-app installation. Keep the manual bootstrap until a trusted Beta feed has actually been validated.

- Public evidence: [Beta.4 build 2026120801](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.0-beta.4), [Native CI #184](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47919334183), [PR check #185](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47919347482) and the [complete audit](reports/v1.6.0-beta.4-AUDIT.md).
- On-device Stop/Restart passed on signed FX 1.10.1, isolated SteamOS 0.4.5, local M4 Pro Debug build. Inherited clone graphics restoration, Beta.4 bridge/normal exit, raw resource return, shipping UTC log clocks and production signed updates remain explicit gaps.

## MetalFX Beta.7 · 授权受限发布

| ID | 当前结果 |
|---|---|
| BFXFG-UI | 复用已完成卡片；默认关闭、Beta 持久化、等待兼容组件和缺失数据投影保留。 |
| BFXFG-RELEASE | 1.6.1-beta.7 / 2026121103，源码 `5c741ca`；[Native CI / 签名](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48781823714)、[同件发布](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48785386259)及[Pre-release](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.1-beta.7)均已完成。制品及状态双门禁关闭，无已批准组件。 |
| BFXFG-ACCEPT | Beta.8 接入至 `0195db9`。签名 FX 1.10.1 层和 DEV WineMetal 配对不符，保留拒绝。实机和签名交付见[当前交接](handoff/beta-metalfx-ui.md#beta8-delivery)。 |

本轮用户明确允许发布受限成果，覆盖历史“不得预装实验组件／不发布”中的发布限制；依然不预装未经验证组件。开发范围见[现有交接](handoff/beta-metalfx-ui.md)，Stable / Latest / main / dev/core 不变。

Beta.6 的 BFXFG-UI / BFXFG-ACCEPT 接续到上述同一任务。最终 Release 中英实窗通过实验标签、等待状态、关闭隐藏生成数据、缺失值及重开保留；App 文件树与独立签名清单相同，复用 CI 的最终 DMG 挂载和安装器边界验收。本机按签名 Core 与精确匹配的原模块组装验收，无重复本地 App 构建。Beta.3 隔离副本在 GitHub 限流冷却后已发现并验证 Beta.7；用户取消 Agent 的原地升级测试（隔离副本未进入安装事务），随后独立确认“升级测试通过”并提供当前 App 为 Beta.7 的截图；按用户确认记录升级通过，不冒充 Agent 安装／重启实测，不再复测。Stable / Latest 仍为 v1.6.1，main / dev/core 的 refs 已复核不变。

## Beta.5 本地专项

- B5-P0 转场：基准与候选重现 WMTR 长间隔；候选到舰桥画面后又停住约 83 秒，已安全关闭 SteamOS。根因未定位，未更改默认图形路线，热启动验收未通过。
- B5-P0 复验：原 Beta.4 复现约 79.3 s；无附加采样的修订候选复现约 80.5 s。已纠正镜像别名作用域与外置 FX 宿主运行提示；未宣称渲染停滞已修复。
- B5-P0 缓存 / P1 帧调度：核查实际组件与固定上游版本；保留同版缓存及现有调度，未做无证据调参。
- B5-P1 Thin JE：补齐逻辑体积和 ABI / 可写模板职责，不创建空版本。
- B5-本地优化：收紧浅扫范围并保留显式核验；趋势图悬停状态局部化；WMTR 统计口径修正。有界诊断手动触发，不增加 Guest 轮询。
- B5-交付：仅本地 arm64 候选与审核；不得推送、发布或修改 Stable。

## Beta.4（1.6.1） · 本地性能与内存审核

| ID | 验收范围 |
|---|---|
| B164-01 | 本地 FX 会话统计、独立 WMTR 舰桥 60 秒；无 FIFO、上传、额外 SSH 或 FPS 页面。 |
| B164-02 | 官方回收与宿主、Guest 指标分开；记录正常退出和 15/30/60/120/180 秒。 |
| B164-03 | 合并宿主采样，保留即时压力与游戏保护；不调用调试回收。 |
| B164-04 | Release 四种动效与实际游戏期间资源对照；不重复兼容矩阵或联机。 |
| B164-05 | 提供本地构建、提交、证据和审核结果，不对外发布。 |

本地 B164 验收见[官方 FPS、回收与启动器开销](GAME_PERFORMANCE.md#beta4--fx-1101-官方统计和宿主内存)。保留构建源码和实机证据的独立提交；未推送或更新远端。Beta.3 游戏期无同等 CPU 样本；SSH 维持原观察，不报未测性能。

## Beta.3（1.6.1） · 原地兼容与视觉回归

**范围修订优先于下文旧门槛。** B163-04 复用基础 JE/DX12 并重新验 Thin JE/DX11；新增官方 FX x86-64 对照，必须记录结果，但官方工具失败不阻塞。B163-07 重采 Thin JE/DX11 的帧率及资源作为官方对照和 12 GiB 内存基线；旧 1001/1002 不覆盖。B163-09 Proton-FX 暂停、保留 Issue #2 和实际签名/ABI 门槛，不部署、不测试、不移交，不再阻塞发布。B163-03/10 保留视觉与生命周期、分四种开关状态做同口径实测；1003 未获收益不重复。B163-11 完成仅一次 12→10→8 GiB RAM 设置研究（或记录安全阻塞与现有数据），记录自动 GPU 预算与恢复原 FX 设置。B163-05 仅在新门槛满足后发布；不把单组低内存不稳定记为发布阻塞。

| ID | 验收门槛 |
|---|---|
| B163-01 | 使用当前 FX 1.10.1、原镜像、原 Steam 与凭据，仅备份必要配置；不克隆、不迁移。独立证实进程、磁盘、受信网络及登录状态，不降低写入门槛。 |
| B163-02 | 选择、待应用和已验证后端分别记录；启动不自动换 Proton 或图形后端、不重放失败事务。明确记录实际崩溃或异常退出证据与控件恢复。 |
| B163-03 | 保留美术及窗口原生控制；两个主题实窗逐帧验证上延、按钮流光、增强顶部粒子及侧栏火星，验证暂停与恢复；日志只移除独立诊断展示。 |
| B163-04 | 同一 FX 与镜像重新验 Thin JE/DX11，复用基础 JE/DX12 已有效结果；记录官方 DXMT 对照。Proton-FX 按 B163-09 暂停。不测联机，恢复原有效配置。 |
| B163-05 | 依既有安全流程将获授权阶段源码保存到 dev/dot 草稿 PR，不代表验收或发布；全部合格后才冻结并启动候选签名、验证同批 DMG/Core/完整更新包和 Beta.2 发现新版。Stable、历史标签和 PR 草稿状态不变。 |
| B163-06 | 两条专用 JE 路线分别建立 v1.0.0 初版、版本清单/回滚记录及显示名；验证原内部 ID、映射/Prefix、健康工具不重装、仅有效组件变更递增。 |
| B163-07 | 当前原盘按[舰桥规范](GAME_PERFORMANCE.md)重采 Thin JE/DX11，区分原有 DX12 HUD；官方 DXMT 未进舰桥则不可测。只报告真实可比数据。 |
| B163-08 | 完成共享[兼容性档案](COMPATIBILITY.md)、[文档职责](README.md)、[故障防回归](acceptance/KNOWN_ISSUES.md)、长期规则以及状态/交接/索引同步；区分当前/历史/部分/未验/不兼容。 |
| B163-09 | Proton-FX 上游 [Issue #2](https://github.com/LSJOP/Proton-FX/issues/2)复用已证实不匹配，待可信 ABI 及签名候选；不改其仓库、不替换摘要、不重跑已知同一故障。 |
| B163-10 | 实窗重开、不可见、游戏启动/运行/正常退出与动画停复原互相独立核验；先从既有可信轻量观察确认空闲，不为动效降低凭据或运行保护。 |
| B163-11 | 实机对照 12/10/8 GiB 与自动 GPU 预算、分清前轮 Swap 存量；恢复原自动设置。8 GiB 低内存场景不稳定不阻断 Beta。 |

已有证据（本地 `5095f76` / `2026121001`，M4 Pro，原 FX 1.10.1 和原镜像）：B163-01 原盘绑定与同一现场已核对，未创建副本；B163-02 源码修正沿用旧 Steam 映射与镜像证明错误文字，Mac scoped LaunchChecks/FXIdentityChecks 通过，原层已知不匹配只读拦截；B163-03 静态双主题已观察，重开后动效暂停，非完整验收；B163-04 Thin JE/DX11 舰桥交互通过但非正常退出，JE/DX12 舰船过场卡住，Proton-FX/DX11 舰桥前崩溃；B163-06 单一版本源、显示名字段事务和显式基础 JE 恢复路径已实现在源码，真实 Steam 标签/运行待核；B163-07 尚无当前有效舰桥 FPS；B163-09 阻塞未解除。阶段源码启用 HD2_BETA_STAGE_ONLY=YES，只允许既有源码检验，不进入候选签名或发布。来源与历史对照见兼容档案和已知问题；未将本机回归当作发布完成。

续证 `8d440e3` / `2026121002`：B163-03/10 真机双主题持续运动、关闭区零差异、严格受信重开、最小化停止与重显恢复通过，合成优化和游戏态待对应复验；B163-04 基础 JE/DX12 和 Thin JE/DX11（稀疏复测）均通过真实舰桥、移动、菜单、游戏内正常退出（包装器 0）和控件恢复，Proton-FX 层不匹配仍拦截；最终原 FX/原盘维持已验证 JE/DX11 空闲；B163-06 两个新名实际验证，双锁确保 ID/路径/映射/启动参数/Prefix inode 不变且无部署/重启；B163-07 DX11/DX12 各 7 个有效平滑 F2 HUD 点，同场景均值 74.787/16.900 FPS；Proton-FX 不可测；B163-05 未推送，未签名发布。见[舰桥档案](GAME_PERFORMANCE.md)。

续证 2026121006：原盘 Thin JE/DX11 两窗口平均 92.75（12 GiB）/ 86.55（10 GiB）/ 87.75（8 GiB）FPS；前两档正常退出，8 GiB 有效窗口后呈现冻结、定向结束后控件复位。恢复 CPU / RAM 自动并确认 FX 实报 8 vCPU、12 GiB、GPU 预算 6 GiB；不强清 Swap。官方 x86-64 DXMT 在 EAC 210 停止，不可测，原 JE Prefix/映射回滚已核。动效 1005 同窗口全开 15.09% 单核，Beta.2 为 23.55%，1006 继承完全相同动效源码；手动回收在游戏期保护并于实际异常退出后可用。见[舰桥与资源档案](GAME_PERFORMANCE.md)、[当前状态](DEVELOPMENT_STATUS.md)。

## Beta.2（1.6.1） · 视觉修复及性能

| ID | 范围和验收 |
|---|---|
| B162-01 | 当前／最新版本简介无内部标记，维护十语回退及旧读取器兼容；签名清单和双语发布说明一致。 |
| B162-02 | 独立动效、选中卡流光转移、受控游戏锁、不可见暂停；Release 实际连续帧加关闭对照，不以开关或 Debug 日志代替。 |
| B162-03 | 同视口四种动画开关组合的资源采样；整机 GPU 不当作 App 占用。 |
| B162-04 | 共享全宽舰桥、原图不变；主视图五页及图形／主题／更新局部只交付一张简体中文双主题实拍汇总。 |
| B162-05 | 首次或无历史默认 DX11，保留含义不明的旧值与明确 DX12；独立 Proton／DirectX 组选项，配置与实际渲染分开。 |
| B162-06 | 原样 arm64 候选、签名与 SHA-256、公版更新发现；Stable、历史 Beta 和现有 PR 基线不变。 |

## Beta.1（1.6.1） · 沉浸式视觉

| ID | 范围 |
|---|---|
| B161-01 | 原生透明窗口装饰、滚动渐隐及两套总览原图 |
| B161-02 | 双主题共享舰桥页头、首配征兵海报不变、全局 Tactical Glass |
| B161-03 | 单一卡片流光、Vortex 粒子、独立偏好，窗口及游戏状态门控 |
| B161-04 | 同机中英实拍、实际窗口录像和采样，严格区分受控运行状态与真实游戏验收 |
| B161-05 | 现有 Actions 签名交付，新独立 Beta 不影响 Stable |

## Beta.10 · 本地音效、节点、日志、更新及美术专项

| ID | 用户范围 | 验收边界 |
|---|---|---|
| B10-01 | §II、IV 游戏原声、原声事件对应和试听 | [已执行公开索引及宿主核验](reports/beta10-game-ui-audio-research.md)。未获得独立资产提取许可、未取波形；不可报告原声听感、映射或据原声制作的 V4。 |
| B10-02 | §III、IV V3 本地接入、可切换比较、保持播放策略 | 候选中只装八条原创 V3 WAV；独立试听文件不进入 App 或仓库。 |
| B10-03 | §V–VII 19 个节点、中文命名及地区回退 | 11 个既有节点加 8 个运行时准入；可达性与许可分别记录，无新增公网逐项验收。 |
| B10-04 | §VIII–X 美术、主题预览及日志 | 保留已清权美术；候选图及徽章衍生权限仍待确认。预览完整 fit；六级日志、回绕与原文导出回归见审计。 |
| B10-05 | §XI、XII 更新提示及底层保护 | 仅 Beta 限流行为，不改 Stable；无可用的受信 Beta 静态发现清单，不探测已知 404。 |
| B10-06 | §XIII–XV 规范、必要本机验收和 Git | [验收报告](reports/v1.6.0-beta.10-AUDIT.md)；只本地提交，明确不发布，等待用户选定音效。 |

## Beta.9 · 双主题及界面音效专项

| ID | 范围 | 状态和证据 |
|---|---|---|
| B9-01 | Beta.8 遗留稳定性 | 沿用 Beta.8 实机和原账本；不宣称关闭上游兼容、离线新盘首配及历史边界。 |
| B9-02 | 双主题、原布局保护、HUD、Bento 交互 | 同一 SwiftUI 组件树；色板、静态装饰和美术按选择更换；原黑金主视觉不改。 |
| B9-03 | 八种原创音效、开关、音量、任务结果与静默 | 八条 V2 替换 V1；AVAudioPlayer 单通道，默认 25%，沿用游戏锁；格式、解码及策略有专项测试。 |
| B9-04 | 深色实拍、浅色/窄窗、持久化、性能和听感 | 逐项以 [Beta.9 审计](reports/v1.6.0-beta.9-AUDIT.md)为准。 |
| B9-05 | 美术来源、体积及长期规范 | 见[主题及音效资源规范](development/THEME_AND_SOUND.md)；公开候选采用独立原创高清图、原生字标和银白徽记，过滤权限未确认的 V1/V2 图及其衍生截图。 |
| B9-06 | Git 与交付 | 已授权必要门槛通过后发布 Beta；签名、安装、产物完整性、Stable 隔离及旧 Beta 发现更新按既有流程验证。 |

## Source-only correction after public Beta.4

The shipping Beta.4 screenshot remains the historical UTC evidence. On dev/dot, the log renderer now displays the Mac’s local time (explicit offset and original timestamp precision); chronological order and complete UTC export are unchanged. A targeted native AppKit fixture passed, including positive and negative time zones, date rollover, fractional seconds, retained export and invalid input. This correction is not inside the published Beta.4 binary or screenshots. A follow-up commit on an already-tagged Beta validates the changed source but cannot repackage or republish that tag.

## Beta.5 independent-audit remediation

The Beta.4 snapshot above is historical; do not count unchanged screenshots or the Beta.3 bridge as a new Beta.5 pass. The new [Beta.5 audit](reports/v1.6.0-beta.5-AUDIT.md) carries all original and additive IDs. Maintain original requirements while working through the matching implementation and actual evidence.

- [Beta.5 public signed release](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.0-beta.5) and [Native CI #192](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47937905089) are verified. [Native CI #194](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47941663834) is the signed update successor.
- Production Beta trust: separately generated Ed25519 key, recovery held in the owner's macOS Keychain and encrypted Actions environment limited to `dev/dot`. Production build receives the pinned public key only. Exact bytes are verified before the signing and publishing jobs. No Stable private key or trust rule was accessed or modified.
- Restored bundle input scope: publisher-signed public Stable RF FEX and Proton-JE, exact hashes, both required, with approved corresponding source included as a separate release asset. Runtime 4 remains Steam-managed; no build from source or removal of necessary components for size.
- Runtime acceptance: only objective ownership and current Steam state may authorize retirement of a legacy DXMT transaction; retain rollback proof. Actual M4 Pro JE/DXMT entered the bridge, moved the character, responded to menu input and exited through the game UI. Active-game switching was refused. JE/Vulkan also reached the bridge and quit normally. JE/DX modes and JE↔Proton-FX selection were switched both ways. Actual Proton-FX 0.3.0 crashed before the bridge; v0.3.2 sees publisher-pinned renderer mismatches on FX 1.10.1, with an early fail-closed guard in the successor. Cross-channel deployment still requires separate actual Mac evidence.
- Two signed releases and new package registration are separate from the existing isolated-signature fixture; verify source, installation/relaunch and selected transfer counters before reporting production update success.

## Active release checks and remaining acceptance

These rows retain historical version evidence and gaps. Current Beta release gates follow [BETA_DEVELOPMENT_RULES.md](../BETA_DEVELOPMENT_RULES.md); historical install/game matrices are not repeated automatically.

| ID | Scope | Current evidence | Open evidence |
|---|---|---|---|
| B5-A1 | Beta production trust | Independent pin and branch-restricted signing configured; exact source [2a071cf](https://github.com/LSJOP/helldivers2-fx-launcher/commit/2a071cf61abea591b3756508120a5c6b895bb120) | Live public Beta.5→Beta.6 verification, Core-only transfer and full fallback passed; install/relaunch on the actual old Beta remains separate. |
| B5-A2 | Shared component delivery | Online and offline cache assembly passed for exact signed RF FEX and Proton-JE; no rebuild | Verify published package and actual first Guest installation offline |
| B5-A3 | Legacy DXMT refusal on the isolated clone | Receipt absent, no active managed mapping or service override, old parked prefix intact. Follow-up scope keeps it untouched; real isolated JE DXMT configuration passed in 26,521 ms | Real JE/DXMT bridge and in-game exit verified; other routes and switching vary by later evidence |
| B5-A4 | Local log clock | Native TextKit, time zones and UTC export fixtures pass | Packaged Chinese/English screenshots |
| B5-A5 | Native FX resource return | Official automatic FX mechanism retained; no supported production manual endpoint established | Guest/GPU and Host observations after real game exit |
| B5-A6 | Configuration and credentials | Existing FX image-selection and identity safeguards exercised in scoped fixtures | Stable/Beta initial migration, real external-volume reconnect, old Stable shared-image safety and private credentials end-to-end |
| B5-A7 | Pending reproducible runtime acceptance | M4 Pro console was locked during follow-up configuration evidence | JE DXMT, JE DX12 and Proton-FX bridge/checklist, actual exit/recovery, cold/hot metrics and player-facing captures |
| B5-A8 | Release and completion deltas | [Native CI #192](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/47937905089) and [PR #24](https://github.com/LSJOP/helldivers2-fx-launcher/pull/24) | See the version audit for final release verification; publication is not task completion |

## Original numbered ledger

| 编号 | 要求 | 实现状态 | 源码/提交 | 自动化证据 | 实机/阻塞 |
|---|---|---|---|---|---|
| §1 | 继续此前 Beta 开发 | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 已核对分支和基线 | 复用 dev/dot、PR #24、独立工作目录及缓存；未写 main/dev/core。 |
| §2 | 本地 Mac 开发能力 | 已完成且已验证 | [`.github/workflows/native-ci.yml:120`](../.github/workflows/native-ci.yml#L120)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 本地 Debug 构建与隔离 VM | 本地 M4 Pro arm64/Xcode 27.2 可构建，隔离镜像已启动。 |
| §3 | 最高优先级开发原则 | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 文档检查 | 保留已有实现及原始验收要求，补规则与持久账本。 |
| §4 | FX 上游变更专项研究 | 部分实现 | [`native-app/Core/GraphicsModeService.swift:447`](../native-app/Core/GraphicsModeService.swift#L447)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 没有全量重测旧版渲染、网络和资源机制 | 复用官方 FX 1.10.1 代码与 Beta.3 研究；新版原生回收边界补查。 |
| §5 | 优先解决 Beta.2 实际故障 | 部分实现 | [`native-app/Core/NativeCoreService.swift:1023`](../native-app/Core/NativeCoreService.swift#L1023)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 并非此前所有症状的唯一根因；Beta.4 实机证据见实机表 | 保留真实 JE/DXMT 修复，补已认证签名层的原生 DXMT 连接就绪观察。 |
| §6 | FX 启动及连接机制 | 部分实现 | [`native-app/Core/NativeCoreService.swift:1023`](../native-app/Core/NativeCoreService.swift#L1023)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 端点真实变化和新镜像保存凭据回归待验证 | 区分 FX/SSH/Guest/Steam；源码含同镜像端点重绑保护。 |
| §7 | 多版本 Profile | 已完成且已验证 | [`native-app/Core/EnvironmentDeployment.swift:82`](../native-app/Core/EnvironmentDeployment.swift#L82)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 现有语义版本与部署夹具；仅发布包层 | 一个共享 Profile；兼容差异按能力识别。 |
| §8 | 未来 FX 版本自动兼容 | 已完成且已验证 | [`native-app/Core/EnvironmentDeployment.swift:82`](../native-app/Core/EnvironmentDeployment.swift#L82)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 夹具，未知版本未装 | 精确、范围、临近及边界语义版本回退。 |
| §9 | 删除不必要的部署限制 | 部分实现 | [`native-app/Core/EnvironmentDeployment.swift:82`](../native-app/Core/EnvironmentDeployment.swift#L82)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 没有重复并逐模块移除全部历史前置检查 | 不因未知版本拒绝正常流程；保留签名、安全、ABI 和目标证明。 |
| §10 | 禁止覆盖 CPU 及内存配置 | 已完成且已验证 | [`native-app/Core/GraphicsModeService.swift:447`](../native-app/Core/GraphicsModeService.swift#L447)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Beta.3 隔离进程参数证据，Beta.4 相关代码未另引入资源覆盖 | 保留 Beta.3 CPU/RAM/GPU 不覆盖及旧回执过滤。 |
| §11 | FX 实例记忆 | 部分实现 | [`native-app/Services/FXSelectionManager.swift:133`](../native-app/Services/FXSelectionManager.swift#L133)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 无法验证的现有老记录不直接恢复为已配置；首启迁移待实机 | 历史、Tool/Mode/镜像/状态按可信实际关联。 |
| §12 | App 启动自动扫描一次 | 已完成且已验证 | [`native-app/Stores/AppState.swift:776`](../native-app/Stores/AppState.swift#L776)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 源码+Host 夹具；实际读取和时间另列 | 启动一次共享 Host 元数据扫描；加载窗口不再自动起 Guest 观察。 |
| §13 | FX 列表增量更新 | 已完成且已验证 | [`native-app/Services/FXSelectionManager.swift:133`](../native-app/Services/FXSelectionManager.swift#L133)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 34 项 FXSelection macOS 夹具（编译运行） | 可靠重命名，异步增量、顺序、旧条目和不可用保留。 |
| §14 | 实例发现与环境检查彻底独立 | 已完成且已验证 | [`native-app/Stores/AppState.swift:776`](../native-app/Stores/AppState.swift#L776)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Host 夹具；启动不会自动认证 Guest | 自动/手动发现仅本地；显式选择/检查/启动另有入口。 |
| §15 | 各镜像独立保存环境状态 | 已完成且已验证 | [`native-app/Services/FXSelectionManager.swift:133`](../native-app/Services/FXSelectionManager.swift#L133)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 同版本、复制与替换、不同模式夹具 | 绑定镜像、工具、模式、Profile 和共享 generation。 |
| §16 | 环境状态显示及更新规则 | 部分实现 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 仍需实机确认长期断线、挂载恢复和所有状态 | 增加配置未完成；可用性与验证状态分开显示。 |
| §17 | 部署记录自动迁移 | 部分实现 | [`native-app/Services/FXSelectionManager.swift:133`](../native-app/Services/FXSelectionManager.swift#L133)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 跨卷复制不等同移动；无独立可信连续性凭据时拒绝自动继承 | 同卷移动在持久文件身份匹配时迁移；克隆/替换拒绝继承。 |
| §18 | 游戏启动与环境扫描彻底分离 | 部分实现 | [`native-app/Core/NativeCoreService.swift:1023`](../native-app/Core/NativeCoreService.swift#L1023)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 缺 FX 原生渲染回执时拒绝假成功；完整实机四种组合待验收 | 配置派发按镜像加锁比对 generation 和实际 Steam 映射；JE/FX 冷热可在可信证据时选快路径。 |
| §19 | FX 控制卡片最终布局 | 已完成且已验证 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 选择/进度实机情况另列；生命周期原生夹具 | 真实 Stop/Restart 绑定按钮，保留布局和唯一检查入口。 |
| §20 | 检查环境及按需修复 | 部分实现 | [`native-app/Core/EnvironmentAdapters.swift:737`](../native-app/Core/EnvironmentAdapters.swift#L737)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 并非各操作都仅重验变更文件；全三类实机修复尚未覆盖 | 同镜像单次显式维护，按实际计划和已有能力处理。 |
| §21 | 检查环境按钮交互 | 部分实现 | [`native-app/Stores/AppState.swift:776`](../native-app/Stores/AppState.swift#L776)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 动态布局与较窄窗口未全测 | 增加实际成功反馈并短时还原；保留任务与选择的锁。 |
| §22 | 部署失败断点续接 | 部分实现 | [`native-app/Core/EnvironmentAdapters.swift:737`](../native-app/Core/EnvironmentAdapters.swift#L737)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 多组件失败后继续的完整实机链未验收 | 复用带目标和阶段的回执；真实写入失效跨 App 历史。 |
| §23 | 统一任务协调 | 部分实现 | [`native-app/Core/GuestMutationCoordinator.swift:7`](../native-app/Core/GuestMutationCoordinator.swift#L7)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 旧 Stable、Guest 外部写入及双 App 同时操作不能假定全部受控 | 原生部署/恢复/图形/启动与生命周期共享物理镜像互斥。 |
| §24 | 已配置环境优先 | 部分实现 | [`native-app/Stores/AppState.swift:1482`](../native-app/Stores/AppState.swift#L1482)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 验证记录不足不跳过关键校验 | 可信且已配置时不重复部署；签名层条件仍适用。 |
| §25 | 统一共享组件资源池 | 部分实现 | [`native-app/Core/ComponentDeploymentAdapters.swift:320`](../native-app/Core/ComponentDeploymentAdapters.swift#L320)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 尚无所有组件离线池覆盖或可写环境合并 | 同一 Profile/可验证缓存及工具按既有池复用。 |
| §26 | 组件部署优先级 | 部分实现 | [`native-app/Core/ComponentDeploymentAdapters.swift:320`](../native-app/Core/ComponentDeploymentAdapters.swift#L320)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 其他组件仍部分复用原路径，未证明全链统一 | 保留健康原生/已装，然后内置、核验压缩缓存、可信源的 JE 路线。 |
| §27 | 组件缓存自动复用 | 部分实现 | [`native-app/Core/ComponentDeploymentAdapters.swift:320`](../native-app/Core/ComponentDeploymentAdapters.swift#L320)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 不共享可写前缀；未做全组件解压或跨 Guest 的设备实测 | 内容寻址已验证 JE 只读压缩包，复用相同文件描述符。 |
| §28 | 组件体积优化 | 已完成且已验证 | [`script/component_size_report.py:344`](../script/component_size_report.py#L344)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 26 项 CI 脚本夹具包括统计/回退 | 实际测包并复用体积基线；没有声称新删 Stable 大载荷。 |
| §29 | 非通用组件专项统计 | 已完成且已验证 | [`script/component_size_report.py:344`](../script/component_size_report.py#L344)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | CI 正式结果须等发布；历史未知不是零 | 按通用/非通用、重复和未引用归档报告实际包范围。 |
| §30 | 组件体积长期追踪 | 已完成且已验证 | [`script/component_size_report.py:344`](../script/component_size_report.py#L344)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 已读验证 Beta.3 及 Stable 公开元数据；三项报告夹具 | 上一 Beta 与 Stable 双基线，缺失报告为空。 |
| §31 | Proton-JE / Proton-FX 兼容 | 部分实现 | [`native-app/Core/GraphicsModeService.swift:447`](../native-app/Core/GraphicsModeService.swift#L447)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 目标环境升级后 JE↔FX、JE DX11↔DX12 双向链未全跑 | 保留 Proton-JE 和 Proton-FX 路线，Beta.3 真 JE 舰桥保留；Beta.4 增加隔离与冷路径。 |
| §32 | 新版原生内存管理 | 客观阻塞 | [`native-app/Stores/AppState.swift:95`](../native-app/Stores/AppState.swift#L95)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 唯一手动宿主 FIFO 是 opt-in 测试控制（同时允许模拟输入/Guest 事件）；没有安全生产 API，不接入 GPU/缓存清除 | 官方自动压力/空闲回收保留；App 回收仍明确自己的缓存。 |
| §33 | 极低资源占用 | 部分实现 | [`native-app/Stores/AppState.swift:776`](../native-app/Stores/AppState.swift#L776)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 断线/重开全套、压力及长期后台计数没有覆盖 | Host 扫描、快路径及运行锁的改动减少自动维护。 |
| §34 | 保留现有视觉体系 | 已完成且已验证 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Beta.3 实际发布画面；Beta.4 截图待记 | 黑金/Bento/顶部主视觉保留，改动限于目标 UI。 |
| §35 | 全宽启动按钮与进度条融合 | 已完成且已验证 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Beta.3 已有实机进度；Beta.4 未重设计 | 启动按钮原位转为真实进度。 |
| §36 | 左侧插画渐隐 | 已完成且已验证 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Beta.3 发布截图已有证据 | 保留左侧静态渐隐。 |
| §37 | 右侧顶部主视觉保护 | 已完成且已验证 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 源码改动未涉及该资源 | 未换右侧顶部美术、构图及比例。 |
| §38 | 状态及错误展示精简 | 部分实现 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 未重做所有页面的错误和进度边界 | 配置未完成、区域限定成功或出错；实际渲染和配置证据分开。 |
| §39 | 面向玩家的 FX 术语 | 已完成且已验证 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 10 语言静态检查通过；以实际截图作进一步校验 | 沿用现有 FX 玩家文案与 Steam 技术分层。 |
| §40 | 联机状态修复 | 已完成且已验证 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Host 夹具；绿灯非联机验收 | 复用 Beta.3 IPv4 与 UDP 联机判定，非强制无增加探测。 |
| §41 | 双版本独立运行 | 已完成且已验证 | [`native-app/Core/CoreSupport.swift:161`](../native-app/Core/CoreSupport.swift#L161)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 更新隔离夹具；不称生产双实例同时运行已覆盖 | 沿用共同构建和独立 Bundle/偏好/数据；迁移不跨装凭据。 |
| §42 | 双通道自动更新 | 客观阻塞 | [`native-app/script/package_beta_update.sh:3`](../native-app/script/package_beta_update.sh#L3)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 仓库无受批准的独立 Beta 生产密钥配置；增量及公开签名更新未交付 | 独立签名路径及安装回滚已实现并用测试签名运行；公开只读发现+手动 DMG。 |
| §43 | 更新目标严格隔离 | 已完成且已验证 | [`native-app/UpdateHelper/UpdateInstaller.swift:25`](../native-app/UpdateHelper/UpdateInstaller.swift#L25)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 真实 macOS 更新助手隔离夹具，非公网已签名更新 | 绑定实际 App 身份/路径，分别拒绝跨通道。 |
| §44 | 正式版及测试版入口 | 部分实现 | [`native-app/Services/AppUpdateManager.swift:153`](../native-app/Services/AppUpdateManager.swift#L153)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 不自动跨通道；对应 Stable 发布时间提示及真实磁盘多安装路径仍待验收 | 保留返回 Stable 和获取 Beta，精简重复提示/入口。 |
| §45 | 日志页面优化 | 部分实现 | [`native-app/Views/LogsView.swift:53`](../native-app/Views/LogsView.swift#L53)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 真实 AppKit 夹具含阅读暂停、到边缘重新跟随 | 恢复结构化行、标签、时间和分页交互；保留倒序/正序导出、搜索、复制和选区。 |
| §46 | 真实失败诊断 | 部分实现 | [`native-app/Stores/AppState.swift:776`](../native-app/Stores/AppState.swift#L776)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 各故障分支/窗口没有全量实机重测 | 复用任务诊断，保留失败原因，补 Host 扫描/实际派发时间。 |
| §47 | 云端必要验证 | 部分实现 | [`.github/workflows/native-ci.yml:120`](../.github/workflows/native-ci.yml#L120)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 实际运行 ID 在发布核对后补录 | 作用域测试、安装助手和原有 Native CI；实机证据单列。 |
| §48 | 本地 Mac 必要实机验证 | 部分实现 | [`native-app/Core/FXLifecycleService.swift:57`](../native-app/Core/FXLifecycleService.swift#L57)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Beta.4 本地过程须与发布构建、夹具分开 | 本机 arm64 与隔离双 VM 排除；保留 Beta.3 真舰桥证据。 |
| §49 | 必要 UI 验证 | 部分实现 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 窄窗口、动画及所有本地化并非均已实测 | 日志与升级、副本状态和局部按钮待实际打包验证。 |
| §50 | 禁止无关重复测试 | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 只执行改动范围内验证 | 复用已有实机与缓存，未重跑联机和性能矩阵。 |
| §51 | 启动耗时及资源统计 | 部分实现 | [`native-app/Stores/AppState.swift:776`](../native-app/Stores/AppState.swift#L776)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 缺可比冷/热及完整 SSH/部署/缓存实机表时标为未知 | 记录启动恢复、Host 扫描及真实派发时间钩子，读取操作实际计数。 |
| §52 | GitHub Actions 与本地开发分工 | 已完成且已验证 | [`.github/workflows/native-ci.yml:120`](../.github/workflows/native-ci.yml#L120)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 26 项脚本夹具；发布只使用验证的实际提交 | 已有 Native CI 与相同输入复用；给纯报告更新增加严格文件白名单。 |
| §53 | GitHub README | 部分实现 | [`README.md:23`](../README.md#L23)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Beta.4 实际链接及截图在发布后仅更新报告/README | 保留 Stable 和双语 Beta 入口。 |
| §54 | 中英文 UI 截图 | 部分实现 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | Beta.4 画面在有实际产物后补 | 只采用实际 App 深色截图，不用设计模拟图。 |
| §55 | 实际更新仓库开发规范 | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 没有现有子目录 AGENTS 可更新；所有遗留互相冲突条目未单独扫除 | 根 AGENTS、持久账本与受影响发布规范已更新。 |
| §56 | 固化长期开发原则 | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 已落源码/文档政策 | 明确禁止自行删项、发布≠结束、按证据恢复、签名禁降级。 |
| §57 | 分支管理 | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 此前明确历史分支另行维护 | 沿用四长期分工和原 PR；未删历史分支/Tag。 |
| §58 | 发布 v1.6.0-beta.3 | 部分实现 | [`.github/workflows/native-ci.yml:120`](../.github/workflows/native-ci.yml#L120)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 不可根据成功编译预认公开交付 | 版本与构建号已设定；发布结果之后由实际流水线核对。 |
| §59 | 仅汇报实际结果 | 部分实现 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 在候选产物和 CI 确认可用后补最终链接 | 覆盖原始编号、追加项、偏差与阻塞。 |

## Later requirements (additive, not replacement)

| 编号 | 要求 | 实现状态 | 源码/提交 | 自动化证据 | 实机/阻塞 |
|---|---|---|---|---|---|
| B4-I | Durable task ledger, preservation, execution rules and resumption | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 已写入并保留原文，具备逐项证据 |
| B4-II.1 | Independent Beta signed feed, update download/progress/install/rollback/restart, delta and full fallback | 客观阻塞 | [`native-app/script/package_beta_update.sh:3`](../native-app/script/package_beta_update.sh#L3)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 受保护的生产 Beta key 未配置；全 ZIP 安装/回滚通过本地测试签名，生产增量未开通 |
| B4-II.2 | Installed-state retention; Stable/Beta identity isolation; Stable availability notice and clean channel entries | 部分实现 | [`native-app/Services/AppUpdateManager.swift:153`](../native-app/Services/AppUpdateManager.swift#L153)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 独立目录与事务，精简重复；对应 Stable 主动提示及真实双 App 迁移未全测 |
| B4-III.1 | Upstream reuse, Profiles, safety checks and no unnecessary version gate | 部分实现 | [`native-app/Core/EnvironmentDeployment.swift:82`](../native-app/Core/EnvironmentDeployment.swift#L82)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 共用语义回退、实际能力优先；未重审所有历史门槛 |
| B4-III.2 | Per-instance/image configuration/selection, trustworthy moves vs clones, temporary removal, incomplete state, startup Host-only scan | 部分实现 | [`native-app/Services/FXSelectionManager.swift:133`](../native-app/Services/FXSelectionManager.swift#L133)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 路径不能充当镜像；可靠同卷移动可恢复，跨卷必须重证；设备重新挂载待实测 |
| B4-IV.1 | Unified secure SSH/sudo with identity-scoped endpoint reuse | 部分实现 | [`native-app/Services/LocalCredentialStore.swift:11`](../native-app/Services/LocalCredentialStore.swift#L11)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 官方凭据新实机；手动保存、端点/镜像变化实测未全面完成 |
| B4-IV.2 | Configured JE/FX cold/hot dispatch without repeated maintenance | 部分实现 | [`native-app/Core/NativeCoreService.swift:1023`](../native-app/Core/NativeCoreService.swift#L1023)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 源码按可信映射和代数派发，不冒充四条实机链全通过 |
| B4-IV.3 | Scoped selective repair, resume, coalescing, rollback and success feedback | 部分实现 | [`native-app/Core/EnvironmentAdapters.swift:737`](../native-app/Core/EnvironmentAdapters.swift#L737)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 为实际来源标记成功状态；未实现所有路径的仅变更项核验 |
| B4-IV.4 | Functional exact-target stop and restart | 已完成且已验证 | [`native-app/Core/FXLifecycleService.swift:57`](../native-app/Core/FXLifecycleService.swift#L57)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 实现经过身份/空闲/boot 验证；隔离 FX 1.10.1 实测 Stop 与 Restart，见审计实机表 |
| B4-V.1 | Native/bundled/cache/download priority, immutable shared cache, offline and Beta/Stable size comparisons | 部分实现 | [`native-app/Core/ComponentDeploymentAdapters.swift:320`](../native-app/Core/ComponentDeploymentAdapters.swift#L320)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | JE 缓存和实测双基线接通；全组件离线覆盖未证 |
| B4-V.2 | Same build architecture, scoped one-way Stable migration and image-level cross-App isolation | 部分实现 | [`native-app/Core/GuestMutationCoordinator.swift:7`](../native-app/Core/GuestMutationCoordinator.swift#L7)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 可信新格式才可导入；旧 Stable 不发 generation；跨版本实机待验 |
| B4-VI | JE/FX and JE DX11/DX12 round trips, prefix/mapping rollback and runtime lock on rejoin | 部分实现 | [`native-app/Core/GraphicsModeService.swift:447`](../native-app/Core/GraphicsModeService.swift#L447)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 共享锁和独立 Prefix；真实双向、异常中断和重连未完全验收 |
| B4-VII | Verified FX/Guest/GPU/cache reclamation and low-overhead runtime; preserve native sizing | 客观阻塞 | [`native-app/Stores/AppState.swift:95`](../native-app/Stores/AppState.swift#L95)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 上游自动机制可用性不等于项目实测；没有安全公开的手动回收接口 |
| B4-VIII.1 | v1.5.1 structured log rows in current layout; preserve selection/copy/export and follow controls | 部分实现 | [`native-app/Views/LogsView.swift:53`](../native-app/Views/LogsView.swift#L53)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | AppKit 最小原生夹具及本地化通过 |
| B4-VIII.2 | Preserve dashboard/navigation design and scoped states/errors, localization and accessibility | 部分实现 | [`native-app/Views/DashboardView.swift:338`](../native-app/Views/DashboardView.swift#L338)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 沿用设计，关键 UI 仍需实际发布画面及缩窗复核 |
| B4-IX.1 | Focused on-device matrix, including shipping App and true gameplay, and real operational counts | 部分实现 | [`native-app/Stores/AppState.swift:776`](../native-app/Stores/AppState.swift#L776)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 不伪造冷/热和未发生操作；仅有证据的试验另列 |
| B4-IX.2 | Reuse scoped native CI, do not retest unaffected paths | 已完成且已验证 | [`.github/workflows/native-ci.yml:120`](../.github/workflows/native-ci.yml#L120)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 复用现有脚本、缓存、独立发布 lane；运行链接随后核对 |
| B4-X | Immutable next Beta, same PR/branches, Stable unchanged, no claim of task completion from publication | 部分实现 | [`.github/workflows/native-ci.yml:120`](../.github/workflows/native-ci.yml#L120)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 等待验收与候选发布工具结果 |
| B4-XI | Independent report with each original ID, source lines, commits, CI, live evidence, deviations and direct artifacts | 已完成且已验证 | [`AGENTS.md:13`](../AGENTS.md#L13)；[Beta.4 build `14b3b4f`](https://github.com/LSJOP/helldivers2-fx-launcher/commit/14b3b4f665748d4a0618877f85c6cc415cd4709a) / stated baseline | 见原始编号与验证记录 | 本报告保留原始编号、源码、提交关联、证据和缺口 |

## Appendix: original requirements (verbatim)

# 绝地潜兵 2 FX 启动器 v1.6.0-beta.3

## FX 多版本兼容、实例记忆、共享组件、快速启动、UI 优化及长期开发规范

GitHub 仓库：
https://github.com/LSJOP/helldivers2-fx-launcher

FX 官方项目：
https://github.com/fxgl/steamac

FX 官方网站：
https://fxgl.github.io/steamac/

开发负责人：豆包（Dot）

开发分支：`dev/dot`

开发基准：现有 v1.6.0-beta.2 及最新有效源码。

目标版本：`v1.6.0-beta.3`，如已存在则使用下一个未占用的 Beta 版本号。

直接执行开发、本地实机验证、开发规范更新及 Beta 发布，无需等待用户审核。

---

# 一、开发基准及执行原则

## 1. 继续此前 Beta 开发

目前已经具备连接本地 Mac 的条件。

继续此前 v1.6.0 Beta 开发任务，不从头重新开发。

直接复用：

- 现有 dev/dot 分支。
- 现有 PR #24。
- 已完成的有效开发成果。
- 已完成的 FX 上游研究。
- 已有测试及隔离夹具。
- GitHub Actions。
- 可信组件及构建缓存。
- 已有部署及发布机制。

此前 Beta.1、Beta.2 已经实现的功能，在确认仍然有效后直接保留。

存在实际问题的部分进行针对性修复。

不重新实现已经正常工作的功能。

不修改 dev/core，不合并 main，不影响现有 Stable 版本。

不创建新分支或 Worktree。

正式版代码审查、分支合并及 Stable 发布由 Codex 后续负责。

## 2. 本地 Mac 开发能力

利用已经建立的本地 Mac 连接，确认能够实际执行：

- 本地 ARM64 命令。
- Xcode 及 Swift 编译。
- 本地项目源码读取及修改。
- FX 虚拟机启动及控制。
- Guest SSH 连接。
- 组件部署及环境配置。
- 游戏实际启动。
- 游戏运行日志及截图采集。
- 必要的 UI 操作及运行状态验证。

已经确认的能力不重复验证。

本地开发使用明确独立的 dev/dot 工作目录，不覆盖 Codex 原有工作目录及未提交成果。

不得为了建立开发环境而无条件重装 Xcode、FX、虚拟机或游戏。

如果个别本地操作仍然存在权限或连接限制，如实记录具体阻塞，不虚构执行结果。

## 3. 最高优先级开发原则

开始前针对性检查现有源码、AGENTS.md、开发手册及相关功能。

统一遵循：

- 已实现的功能直接复用。
- 部分实现的功能仅补充缺失部分。
- 未实现的功能进行最小必要改造。
- 正常工作的模块不重构、不重写。
- 不创建重复管理系统。
- 不增加无实际用途的限制及部署前置条件。
- 不为完善架构而扩大开发范围。
- 不重复研究、开发、检测、测试、构建及汇报。

如果仅涉及版本、路径、识别规则或配置参数变化，只修改对应内容。

核心目标：

提高 FX 兼容性及部署成功率，提高游戏启动速度，完善实例及环境状态记忆，改善 UI 体验，减少 App 体积、运行资源及长期维护成本。

---

# 二、FX 新版兼容适配

## 4. FX 上游变更专项研究

以此前已经正常运行游戏的 FX 1.9.17 为基准，对比：

- FX 1.9.15。
- FX 1.9.17。
- FX 1.10.0。
- FX 1.10.1。
- 开发时官方最新版本。

复用此前已完成的研究。

结合官方更新说明、公开源码、提交记录、Issues、本机安装资源及真实运行日志，重点检查：

- FX 实例及运行进程识别。
- 虚拟机启动及连接机制。
- SSH 监听地址、端口及认证。
- SteamOS 用户会话及 Steam 登录机制。
- Host / Guest 目录及环境变量。
- FEX 运行环境。
- Proton 兼容工具管理。
- 新版独立 DXMT 兼容工具。
- WineMetal / WMTR 接口。
- DX11 / DX12 图形运行机制。
- 游戏启动及退出机制。
- Guest 内存归还。
- GPU 资源释放。
- 着色器缓存管理。
- 与当前故障直接相关的网络及虚拟网卡变化。

将具有明确证据的上游变化直接应用至源码。

清理已经失效的旧版检测条件、重复功能及与新版 FX 冲突的部署机制。

不根据更新公告推断未经验证的内部实现。

不重复研究未发生变化的组件，不进行全仓库重新审计。

## 5. 优先解决 Beta.2 实际故障

用户此前实际测试发现：

- FX 已经正常运行，但启动器提示 SteamOS 启动异常。
- 设置页面持续等待 FX / SteamOS 启动。
- sudo 授权未检查。
- 图形运行时未验证。
- 图形模式切换失败。
- 正常连接目标变化导致原有凭据被清除。
- IPv4、UDP 均为绿色，但联机状态为灰色。
- 已配置环境仍然重复执行环境检查。

历史诊断证据：

- App：1.6.0（2026120601）。
- FX：1.10.1（62e3371f3a）。
- Operation：graphics_apply。
- Technical reason：steam_login_not_observed。
- Elapsed：约 105 秒。

Beta.2 实际提示：

「当前 FX 需要其他 DirectX 11 兼容工具，未改动现有 Proton。」

以上仅为故障线索，不代表已经确认根因。

此前 Beta.2 主要通过识别新版独立 DXMT 并阻止旧版注入保护现有环境，但尚未解决用户实际需要的 DX11 游戏运行问题。

本次必须利用本地 Mac 定位并修复真实原因。

优先完成：

FX 1.10.1 + Proton-JE + DX11 + DXMT 实际进入游戏。

不能仅通过增加等待时间、增加轮询、阻止 DX11 配置、要求降级 FX 或强制更换 Proton 解决问题。

## 6. FX 启动及连接机制

正确区分：

- FX 应用进程。
- 虚拟机运行状态。
- SSH 可连接及认证状态。
- Guest 用户环境。
- Steam 用户会话。
- Steam 登录状态。
- 图形配置。
- 游戏启动指令。
- 游戏实际运行。

FX 已运行时直接复用当前实例，不重复启动。

FX 已启动但 SSH 尚未就绪时，显示实际连接状态，不误报 FX 启动失败。

不同操作仅等待实际需要的就绪条件。

检查 graphics_apply 等环境操作是否存在不必要的 Steam 登录前置条件。

自动识别实际 SSH 监听地址及端口。

复用已有 SSH 连接、任务及就绪状态。

同一可信 Guest 的正常 SSH 地址或端口变化，不得无条件清除有效凭据。

不同 Guest 保持认证隔离。

保留 SSH 与 sudo 统一凭据及安全持久化机制。

不增加高频轮询或额外常驻检测服务。

## 7. 多版本 Profile

检查现有 Profile 实现，已实现则直接复用。

保留现有有效版本配置，并完成新版适配。

多个 FX 版本允许共用一个 Profile。

Profile 仅保存实际存在的差异：

- 版本范围。
- 实例识别及目录规则。
- SSH 与用户会话策略。
- 组件引用及部署策略。
- Proton 及图形配置。
- 游戏启动及退出策略。
- 原生内存管理能力。
- 必要兼容补丁。

公共配置及运行逻辑统一复用。

禁止为每个 FX 版本复制完整部署代码。

## 8. 未来 FX 版本自动兼容

FX 版本号仅用于选择配置，不作为强制部署门槛。

匹配优先级：

1. 完全对应的 Profile。
2. 覆盖当前版本的 Profile。
3. 不高于当前版本的最近内置 Profile。
4. 高于全部内置版本时，使用最新 Profile。
5. 低于全部内置版本时，使用最早 Profile 尝试部署。

使用语义版本比较。

假设内置配置为 1.9.15、1.9.17、1.10.1，且无其他覆盖范围：

| 实际 FX 版本 | 使用 Profile |
|---|---|
| 1.9.16 | 1.9.15 |
| 1.10.0 | 1.9.17 |
| 1.10.2 | 1.10.1 |
| 1.11.0 | 1.10.1 |
| 1.12.0 | 1.10.1 |
| 未来更高版本 | 最新内置 Profile |

未知版本直接尝试正常部署。

不增加额外检测、兼容性确认弹窗、手动 Profile 选择、多级解锁或后台兼容服务。

不要求用户等待 App 更新或降级 FX。

允许尝试运行不代表已经完成对应版本实机验证。

## 9. 删除不必要的部署限制

针对性删除或放宽：

- 严格版本白名单。
- 人为版本上限。
- 强制完全匹配 Profile。
- 非关键文件指纹限制。
- 重复环境检测。
- 无关完整性校验。
- 非必要部署前置条件。
- 多级解锁。
- 强制推荐版本要求。
- 非必要网络检测限制。
- 缺少历史验证记录造成的限制。

长期遵循：

未知版本不等于不兼容。

未验证不等于禁止部署。

推荐版本仅作为建议。

保留真正必要的组件来源、完整性验证、架构及 ABI 兼容、写入目标、权限、环境隔离、游戏运行锁定及事务回滚。

不增加额外安全检查层级。

---

# 三、FX 原生设置保护

## 10. 禁止覆盖 CPU 及内存配置

用户此前发现 FX 高级设置显示启动器通过命令行覆盖：

- `--cpus 8`
- `--mem 12288`

检查现有所有 FX 启动路径，删除启动器主动传入的 CPU 及内存覆盖参数，包括但不限于 `--cpus`、`--mem`。

统一要求：

- 不强制指定虚拟 CPU 核心数量。
- 不强制指定虚拟机内存容量。
- 不根据 Mac 硬件自动计算并传入资源分配参数。
- 不修改 FX 原生 CPU、内存及 GPU 预算设置。
- 不通过配置文件、环境变量或其他方式间接覆盖用户设置。
- 不在启动器内新增 CPU 或内存分配选项。

首次配置、启动 FX、重启 FX、检查环境、Proton 切换、图形模式切换及启动游戏均遵循上述规则。

CPU 及内存分配完全交给 FX 原生设置，尊重用户选择的自动或手动配置。

保留启动器的内存监控、内存压力及资源回收功能。

SSH 等实际必要的连接参数继续遵循最小必要原则。

不重新引入此前已经删除的网络强制启动参数。

---

# 四、FX 实例记忆及自动发现

## 11. FX 实例记忆

App 默认保存：

- 已发现的全部 FX 实例。
- 安装路径、版本及实例身份。
- 对应虚拟机镜像路径及身份。
- 上次选中的 FX 及镜像。
- 对应 Profile。
- 各镜像已有部署记录。
- 已有 Proton 及图形配置。

复用现有持久化机制，不创建重复状态系统。

下次启动时立即恢复历史列表、上次选择及环境状态，不等待自动扫描完成。

记忆功能默认启用，不增加设置开关。

## 12. App 启动自动扫描一次

执行流程：

打开 App → 恢复历史 FX 列表及选择 → 显示 UI → 后台自动扫描一次本机 FX → 增量更新列表 → 保存结果。

自动扫描与手动重新扫描复用同一机制。

扫描范围：

- 已知 FX 安装目录。
- macOS 应用程序目录。
- 历史安装路径。
- 系统已有应用索引。
- 已知外置磁盘位置。
- 现有发现机制支持的其他合理位置。

不遍历整个硬盘，不递归扫描整个用户目录，不读取无关大型文件。

支持相同版本的多个独立 FX 实例，不按照版本号去重。

仅在 App 进程完整启动时自动扫描一次。

窗口重新打开、切换前台、页面切换、展开列表、状态刷新、FX 或游戏启动退出均不重复触发。

自动与手动扫描同时触发时复用当前任务。

不阻塞 UI 或游戏启动，不增加周期扫描、目录常驻监控或额外后台进程。

## 13. FX 列表增量更新

- 已有实例：保留选择及有效配置记录。
- 新实例：加入列表，不自动切换或部署。
- 实例升级：更新版本，继承有效配置。
- 实例移动：可靠识别后更新路径及记录。
- 外置磁盘未连接：保留记录，标记暂不可用。
- 扫描失败：保留上次有效列表。
- 扫描无变化：不重建列表。

异步扫描结果不得覆盖用户在扫描期间进行的新选择。

保持列表排序及布局稳定。

## 14. 实例发现与环境检查彻底独立

「重新扫描」只负责本机 FX 实例发现。

禁止因此启动 FX、连接 SSH、进入 Guest、扫描 FEX/Proton/DXMT、校验组件、下载、部署或重新验证环境状态。

「检查环境」负责当前选中镜像及运行路径的环境维护。

两种任务的状态及结果独立管理，不允许间接相互触发。

---

# 五、环境状态持久化及快速启动

## 15. 各镜像独立保存环境状态

每个实际镜像独立关联：

- FX 实例身份。
- 镜像及 Guest 身份。
- FX 版本及 Profile。
- 已配置 Proton。
- 已配置图形模式。
- 实际配置完成结果。
- 最近一次有效配置记录。

同版本不同实例、不同镜像不得错误共享配置状态。

同一个镜像被不同 FX 版本使用时，可靠确认后允许继承有效记录。

不得仅凭用户选择 DX11 或安装 FX 就标记环境已配置。

## 16. 环境状态显示及更新规则

FX 实例列表及当前选中实例使用同一份状态数据。

| 中文 | 英文 | 状态 |
|---|---|---|
| 环境已配置 | Configured | 绿色 |
| 未配置 | Not Configured | 灰色 |
| 配置未完成 | Configuration Incomplete | 对应异常样式 |
| 暂不可用 | Unavailable | 独立可用性状态 |

环境已配置表示此前已经成功完成配置，不代表实时完整性检测结果。

App 或 FX 重启、实例扫描、镜像切换、页面刷新、SSH 短暂断线、缓存过期及游戏启动退出，只读取已有历史状态。

不自动重新扫描或清除有效记录。

首次配置、检查环境、Proton 或图形模式切换，根据实际结果更新记录。

普通游戏启动失败或网络异常不直接清空环境状态。

明确发现配置失效时，仅标记实际受影响部分。

## 17. 部署记录自动迁移

以下情况尽可能继承有效记录：

- App 更新或重新安装。
- FX 更新。
- Profile 更新。
- 镜像移动目录或磁盘。
- 内置组件发布新版。

正确区分原镜像移动、升级、新建、克隆及替换。

不得仅凭路径、版本号或可能重复的单一标识继承记录。

原有记录丢失或无法可靠关联时，通过用户主动检查环境恢复。

不增加启动前环境扫描。

## 18. 游戏启动与环境扫描彻底分离

已经完成环境及图形配置的镜像，点击启动游戏后直接执行：

1. 启动或连接当前 FX。
2. 等待实际必要的用户会话。
3. 调用已配置的 Steam 游戏入口。
4. 更新实际游戏运行状态。

禁止重复执行：

- 环境扫描。
- FEX、Proton、DXMT 扫描。
- 全量 SHA-256 校验。
- 组件版本核验。
- DX11 重复配置。
- Steam 兼容工具重新映射。
- 自动修复。
- 重复组件部署。

即使 App 或 FX 刚刚重启，只要存在对应有效配置记录，仍然直接启动。

本机 FX 自动扫描不得成为游戏启动前置条件。

首次尚未配置的镜像沿用现有首次配置流程。

游戏启动失败时显示真实原因，不自动全量修复。

游戏退出后不补跑环境扫描及完整性校验。

---

# 六、FX 控制卡片及环境维护

## 19. FX 控制卡片最终布局

保留现有 FX 控制大卡片及各 FX 实例子卡片。

顶部仅保留 FX 图标及「FX 控制」标题。

中部各 FX 实例子卡片显示：

- FX 名称。
- FX 版本。
- 对应镜像环境配置状态。
- 当前选择标识。

选中实例使用黄色边框及右上角黄色勾选图标。

删除重复的「已选择」「当前操作目标」及重复未验证文字。

底部操作区域：

左侧：

- 启动 FX。
- 停止 FX。
- 重启 FX。
- 检查环境。

右侧：

- 重新扫描。
- 手动定位 FX。

将原有顶部的重新扫描及手动定位按钮移动至底部。

窗口宽度不足时允许自然换行，不截断或溢出。

保持现有按钮风格及间距。

整个 FX 控制大卡片仅设置一个公共检查环境按钮。

禁止每个 FX 实例分别设置检查按钮。

检查环境始终作用于当前选中的 FX 实例、镜像、Proton 及图形模式。

不新增独立环境管理卡片或页面。

## 20. 检查环境及按需修复

按钮名称：

检查环境 / Check Environment。

使用简洁扫描图标。

点击后：

检查当前镜像及运行路径 → 识别实际问题 → 仅配置受影响部分 → 核验实际修改 → 保存结果。

仅检查当前选中的：

- Proton-JE + DX11。
- Proton-JE + DX12。
- Proton-FX 固定 DX11。

不同时扫描全部 Proton、Profile 或历史组件。

处理原则：

- 环境正常：不修改、不部署。
- 组件缺失：只部署缺失组件。
- 配置缺失：只恢复对应配置。
- 组件损坏或实际不兼容：只处理受影响部分。
- 仍然兼容的旧版组件：继续保留。

安全情况下优先局部修复。

必须整体替换时沿用事务及回滚机制。

修复完成仅核验实际修改部分，不触发全量扫描。

不修改其他游戏设置。

FX 尚未运行时，复用现有 FX 启动及连接流程。

不要求用户手动启动 FX 后再次点击检查。

## 21. 检查环境按钮交互

| 状态 | 中文 | 英文 |
|---|---|---|
| 默认 | 检查环境 | Check Environment |
| 检查中 | 检查中… | Checking… |
| 配置中 | 配置中… | Configuring… |
| 环境正常 | 环境正常 | Environment Ready |
| 修复成功 | 配置完成 | Configuration Complete |
| 失败 | 重新检查 | Check Again |

成功后短暂显示结果，随后恢复默认文案。

检查及配置进度统一在 FX 控制卡片内部展示。

保持按钮宽度及布局稳定。

不新增进度弹窗、大段说明及技术详情。

重复点击复用当前任务。

检查期间锁定存在实际冲突的启动、Proton、图形及镜像切换操作。

游戏运行期间锁定检查环境按钮。

配置成功后立即持久化，并同步更新各实例显示状态。

## 22. 部署失败断点续接

复用现有事务记录及失败恢复机制。

例如：

FEX 部署成功、Proton 部署成功、DXMT 配置失败、Steam 映射尚未执行。

重新操作时，只处理失败、未完成或受影响部分。

不重新下载、解压或部署已成功且仍有效的组件。

必须保持整体一致性的切换操作继续使用事务回滚。

保留原有可用环境。

不因单次失败永久标记整个 FX 版本不兼容、强制重装虚拟机或禁用整个 App。

## 23. 统一任务协调

首次配置、检查环境、Proton 切换、DX11/DX12 切换、组件部署、配置恢复及回滚，统一复用现有协调机制。

任务绑定实际目标镜像。

同一个 Guest 不允许存在冲突的并发写入。

重复任务合并或复用。

避免重复 SSH、下载、解压、部署、配置写入及校验。

本机实例发现作为独立轻量只读任务。

不创建常驻任务服务，不增加不必要的全局锁。

---

# 七、共享组件及体积优化

## 24. 已配置环境优先

检查不等于升级。

配置不等于重装。

App 更新不等于运行环境更新。

已经正常工作的 FEX、Proton-JE、Proton-FX、DXMT 及其他依赖优先保留。

不因新版组件、新 Profile 或新版 FX 发布自动覆盖。

用户主动切换 Proton 或图形模式时，只处理目标路径实际需要的变化。

不得静默替换用户选择的专用 Proton。

## 25. 统一共享组件资源池

检查现有组件共享及去重机制，已实现则复用。

管理实际内置的 RF FEX、Proton-JE、Proton-FX（如已内置）、DXMT、WineMetal、WMTR、必要补丁及辅助工具。

不要求额外内置尚未包含的组件。

不同 Profile 通过组件 ID、版本约束及资源清单引用共享载荷。

相同组件、架构及实际内容，在 App Bundle 内只保存一份。

仅在实际 ABI、架构、接口或运行能力存在差异且无法安全复用时增加独立组件。

禁止为每个 FX 版本复制完整组件资源。

新增 Profile 原则上仅增加轻量配置。

## 26. 组件部署优先级

已经正常工作的已部署组件优先保留。

对于尚未部署或实际需要修复的组件：

1. FX 或 SteamOS 已有且满足需求的原生组件。
2. App 内置兼容共享组件。
3. 本地已验证缓存。
4. 现有可信下载机制。

启动器只补充实际缺失的运行能力。

不为了满足旧版检测规则覆盖新版 FX 原生组件或恢复旧目录结构。

## 27. 组件缓存自动复用

复用现有下载、解压、清单及构建缓存。

相同组件在不同 Profile、镜像及任务之间复用可信载荷。

避免重复下载、解压、复制、校验及临时目录生成。

按照实际内容、版本及架构管理缓存。

已验证且未发生变化的缓存不重复全量校验。

失效时仅处理受影响组件。

不得跨环境共享可写运行目录或破坏 Prefix 隔离。

不增加常驻缓存扫描、高频维护或无条件清理。

保留必要离线部署及回滚能力。

## 28. 组件体积优化

清理确认无用的：

- 重复组件归档。
- 非必要归档及解压双份资源。
- 无引用历史组件。
- 测试及临时资源。
- 开发构建产物。

相同内容的归档只保存一次。

不同版本但内容完全相同且兼容的组件允许共享资源。

不为未来未知 FX 版本提前内置大量备用组件。

不破坏首次配置、离线部署、旧版兼容、回滚、权限、符号链接、签名及许可证义务。

非必要低频大型组件确实需要时才考虑按需下载。

继续由 Guest Steam 管理 Steam Linux Runtime。

不设置强制压缩比例。

## 29. 非通用组件专项统计

按照实际内置组件分类：

| 类别 | 定义 |
|---|---|
| A 类 | 所有内置 FX Profile 通用 |
| B 类 | 部分 FX Profile 共享 |
| C 类 | 单独 FX Profile 专用 |

逐项报告 B、C 类组件：

- 名称及版本。
- CPU 架构。
- 适用 FX 或 Profile。
- 实际内置文件路径。
- 实际内置大小。
- 解压部署大小。
- 无法通用的具体技术原因。
- 能否由 FX 原生组件替代。
- 是否可以进一步复用。

汇总：

- A、B、C 类各自总占用。
- B+C 非通用组件总占用及比例。
- 重复组件实际占用。
- 无引用资源占用。
- 多版本兼容额外增加的实际空间。

同一物理载荷仅统计一次。

区分 App Bundle、解压部署、DMG 及更新包压缩大小。

额外占用必须明确比较基准，不能直接将全部非通用组件视为新增空间。

如果全部通用，报告非通用占用为零。

不强行合并不兼容组件，不使用估算代替实际测量。

## 30. 组件体积长期追踪

纳入现有 GitHub Actions 构建及发布流程。

每次发布自动记录：

- App Bundle 大小。
- DMG 大小。
- 自动更新包大小。
- 内置组件总大小。
- 通用及非通用组件大小。
- 重复及无引用组件大小。
- 相较上一版本的变化。

新增非通用组件必须说明技术必要性及空间占用。

明确区分 Beta 与 Stable 的比较基准。

只统计及报告，不因体积增长本身阻止发布。

不创建重复工作流或重复构建组件。

---

# 八、Proton、内存及运行资源优化

## 31. Proton-JE / Proton-FX 兼容

适配新版 FX 独立 DXMT 兼容工具与现有专用 Proton 的实际映射。

检查 DXMT 实际安装位置、兼容工具注册、运行环境变量、WineMetal 及 WMTR 接口。

优先复用新版 FX 已提供且实际兼容的原生能力。

清理已经失效的旧版 DXMT 注入及映射逻辑。

保留：

- Proton-JE 独立环境。
- Proton-FX 独立环境。
- 各自 Prefix 及配置。
- JE 的 DX11/DX12 切换。
- Proton-FX 固定 DX11。
- 游戏运行期间切换锁定。
- 原有事务及失败恢复机制。

不可变组件载荷可以共享，实际可写运行环境必须保持隔离。

不通过跨环境可写目录或硬链接强行合并。

优先完成 Proton-JE + DX11/DXMT 的真实游戏适配。

不得仅通过阻止旧版 DXMT 注入作为修复结果。

如果问题属于 Proton-FX 底层研发，提供具体接口变化及错误证据，交给 Proton-FX 核心研发 Codex。

不擅自修改 Proton-FX 独立仓库及其 dev/core、dev/fxfg 分支。

## 32. 新版原生内存管理

检查 FX 1.10.x 的实际原生能力：

- Guest 内存归还 macOS。
- DXMT 及 GPU 资源释放。
- 文件缓存回收。
- 着色器缓存管理。
- 渲染线程退出。

识别现有 App 回收机制是否与新版 FX 重复或冲突。

旧版 FX 保留有效策略。

新版优先复用已经确认可用的原生机制，停止被替代的重复操作。

保留：

- 内存卡片。
- 内存压力监控。
- 手动内存回收。
- 退出游戏后自动回收开关。

根据实际 Profile 自动选择策略。

不强制清理 macOS Swap，不关闭交换内存，不使用破坏系统稳定性的命令。

Guest 内存归还不等于 macOS Swap 已释放。

## 33. 极低资源占用

复用已有 SSH、组件清单、指纹、校验缓存及部署记录。

以下操作不得间接触发 Guest 环境扫描：

- App 启动及重启。
- 本机 FX 实例扫描。
- FX 重启。
- 实例或镜像切换。
- 展开 FX 列表。
- 已配置镜像启动游戏。
- 页面切换及状态刷新。
- SSH 重连。
- 游戏退出。
- 软件更新检查。
- 日志及诊断复制。
- 后台定时任务。

唯一新增的自动实例扫描是 App 启动时一次本机 FX 实例发现。

不增加常驻组件扫描、版本检测、高频 SSH、完整性校验、缓存维护或兼容检测服务。

从游戏启动到确认退出期间暂停非必要维护。

短暂断线不得错误解除维护锁定。

App 重启后如果游戏仍在运行，恢复必要的低负载监控及锁定。

游戏退出后不补跑积压的全量检查。

保留现有必要的网络、内存、游戏及图形状态监控。

---

# 九、全局 UI 及交互优化

## 34. 保留现有视觉体系

继续使用现有：

- 黑金战术风格。
- Bento Grid。
- 原生动画。
- 黄色主操作按钮。
- 左侧导航。
- 内存及网络详情切换。
- 图形运行模式操作卡片。
- FX 控制卡片。
- 全宽游戏启动按钮。

顶部四张状态卡片保持：

内存、图形运行模式、网络、联机。

默认显示内存详情。

内存与网络详情每次只展示一个。

侧边栏不因导航点击产生位置跳动。

不新增无关页面、卡片、设置开关或技术说明。

兼容 Reduce Motion。

## 35. 全宽启动按钮与进度条融合

当前启动后会出现灰色禁用按钮，并在下方额外显示独立进度条、阶段文字及百分比。

改为同一个全宽组件完成状态切换。

默认：

保留现有黄色全宽「启动 HELLDIVERS 2」按钮。

启动中：

- 按钮原地平滑转换为进度条。
- 保持原有位置、宽度、高度及圆角。
- 黄色进度从左向右填充。
- 未完成部分使用深色背景。
- 当前真实启动阶段在按钮内部居中显示。
- 有真实可计算进度时，可在内部显示百分比。
- 无法确定进度时使用轻量不确定进度动画。
- 不虚构进度或按固定时间模拟完成。

阶段文案根据实际操作显示：

- 正在启动 FX…
- 正在连接 FX…
- 正在等待 Steam…
- 正在启动游戏…
- 等待游戏响应…

首次配置时允许展示实际环境配置阶段。

已配置镜像不应出现重复环境检查阶段。

游戏运行中：

同一位置显示实际游戏运行状态，可使用低饱和绿色，停止启动动画。

启动失败：

恢复可操作状态，使用暗红色重试样式，并仅展示一处真实错误。

游戏退出：

平滑恢复原有黄色启动按钮。

删除按钮下方原有独立进度条、重复阶段文字、独立百分比及空白占位。

不改变周围卡片位置，不推动下方 FX 控制卡片。

直接复用现有任务进度及状态机制，不新增轮询、进度管理系统或动画服务。

## 36. 左侧插画渐隐

保留现有左侧士兵、旗帜及超级地球插画。

保留原有构图、品牌标识及文字。

延续现有自然渐隐设计，仅在存在生硬边界时进行必要优化：

- 使用自然、连续的透明度渐变。
- 消除明显图片硬切线。
- 保持士兵、旗帜及品牌标识清晰。
- 不遮挡导航文字。
- 保持不同窗口高度下的布局稳定。

优先使用原生静态渐变遮罩，不重新生成美术资源。

不增加模糊、动态粒子或高开销特效。

## 37. 右侧顶部主视觉保护

右侧顶部 HELLDIVERS 2 士兵及旗帜主视觉完全保持现状。

禁止：

- 更换图片。
- 重新生成图片。
- 修改裁切及构图。
- 修改渐隐范围。
- 修改横幅高度。
- 修改顶部黄色线条。
- 修改原有背景及布局。

底部城市插画保持现状。

不进行无关美术资源重构。

## 38. 状态及错误展示精简

删除重复的：

- 已选择。
- 当前操作目标。
- 未验证与未配置的重复展示。
- 相同错误的多处重复文字。
- 无实际用途的技术说明。

顶部图形运行模式状态必须依据实际游戏及渲染证据。

游戏未运行时显示灰色「游戏未运行」。

配置完成不等于游戏正在使用对应图形后端。

准备、启动及必要切换中使用对应等待状态，实际运行后显示真实 DX11/DXMT 或 DX12。

明确进度职责：

- 图形配置切换进度：图形运行模式卡片。
- 环境检查进度：FX 控制卡片。
- 游戏启动进度：全宽启动按钮。

不跨区域重复显示同一进度。

## 39. 面向玩家的 FX 术语

面向普通玩家的相关 UI 中，优先使用 FX：

- 等待 FX 启动。
- 正在连接 FX。
- FX 镜像。
- FX 连接失败。
- FX 启动异常。

根据实际失败阶段选择准确文案。

实际 Steam 登录及游戏操作继续使用 Steam 名称。

日志、源码及开发文档保留 SteamOS、Guest、SSH 等必要技术术语。

不能只修改文字而不修复实际状态识别问题。

## 40. 联机状态修复

恢复统一状态规则：

| IPv4 | UDP | 联机状态 |
|---|---|---|
| 绿色 | 绿色 | 绿色，可联机 |
| 任意一项实际失败 | — | 红色 |
| 尚未取得有效结果 | — | 灰色 |

联机状态表示网络条件满足情况，不代表已经完成真实多人匹配。

不依赖 FX 或游戏是否正在运行。

网络状态不得成为游戏启动强制门槛。

保留现有 STUN 测速架构、全球节点目录、5 秒刷新周期及真实趋势机制。

不填充虚假趋势数据。

如中文界面仍存在 Mumbai 等未本地化名称，仅修正显示文案，例如孟买，不修改节点身份及选择逻辑。

不恢复外部 IPv6 检测。

保留现有 FX 本地 IPv6 配置开关。

---

# 十、Stable 与 Beta 更新机制

## 41. 双版本独立运行

复用现有 Beta 开发成果，完善长期 Stable/Beta 双通道机制。

两个通道使用同一源码、Xcode 工程、构建流程及兼容的不可变组件资源。

Stable：

- 中文：绝地潜兵 2 FX 启动器。
- 英文：HELLDIVERS 2 FX Launcher。
- App 文件名：HELLDIVERS 2 FX Launcher.app。
- 保留现有正式版 Bundle ID。

Beta：

- 中文：绝地潜兵 2 FX 启动器 Beta。
- 英文：HELLDIVERS 2 FX Launcher Beta。
- App 文件名：HELLDIVERS 2 FX Launcher Beta.app。
- 独立 Bundle ID。
- 图标包含简洁 BETA 标识。

两者分别管理：

- 软件设置。
- 窗口状态。
- FX 实例及镜像选择。
- Proton 及图形配置。
- 环境部署记录。
- 日志。
- 自动更新状态。
- 临时目录及更新事务。

允许共享实际 FX、虚拟机镜像、Steam 游戏文件、可信不可变组件及下载缓存。

不强制复制大型虚拟机镜像或游戏。

涉及同一 Guest 的环境写入、兼容工具映射及游戏运行锁定必须跨通道协调。

一个通道实际修改 Guest 后，另一通道不得错误使用已经失效的配置记录。

利用已有事务及变更信息处理，不增加常驻环境扫描。

首次启动 Beta 时，可以安全、一次性、只读继承 Stable 的兼容历史记录。

不修改 Stable 原有数据。

凭据迁移遵循现有安全授权及 Keychain 机制，不保存明文密码。

## 42. 双通道自动更新

Stable 与 Beta 默认开启自动检查更新。

保留用户主动关闭自动检查的选择。

两者均保留手动检查入口。

支持各自通道的应用内下载、安装、进度、失败恢复及重新启动。

Stable 仅检查正式版本。

Beta 仅检查测试通道版本。

正确比较正式版本及 Beta 版本号。

Beta.2 已经实现自动及手动更新检查，但尚不支持应用内安装。

本次重点补齐安全的 Beta 应用内更新。

使用独立可信更新清单及签名配置，复用已有更新框架。

不泄露正式版私钥，不将私钥提交至仓库。

不绕过 Ed25519、SHA-256 或现有必要签名校验。

如果 Beta 签名权限仍然不可用，提供经过验证的独立 DMG 安装方式，并如实报告阻塞。

不得将仅提供 DMG 下载链接宣称为应用内更新已经完成。

不得修改 Stable 更新清单。

## 43. 更新目标严格隔离

用户从某个 App 内发起更新，只允许更新该 App 本身。

即使电脑中存在两个相同旧 Bundle ID、不同名称或不同路径的历史 App，也不得更新错误目标。

更新事务必须绑定：

- 实际发起更新的 App 路径。
- 可靠应用身份。
- 当前发布通道。
- 对应更新资源。
- 本次更新事务。

执行替换前再次确认目标身份。

下载、临时目录、锁定、备份、替换、回滚、重新启动及清理均限定在实际目标。

禁止根据默认安装路径、App 名称或 Bundle ID 搜索结果随意替换其他 App。

禁止批量退出或删除其他 App。

不得修改另一个 App 的名称、路径、版本、文件、配置、日志及更新状态。

目标不明确时停止更新，不自动选择其他 App。

旧测试 App 无法安全迁移至新 Beta 身份时，提供独立 DMG，不覆盖其他 App。

## 44. 正式版及测试版入口

设置中的软件更新区域展示：

- 当前版本及通道。
- 自动检查更新开关。
- 手动检查更新。

Stable 提供：

获取测试版 / Get Beta。

Beta 提供：

返回正式版 / Return to Stable。

仅在用户点击对应入口时查找目标 App。

已安装一个对应 App 时直接打开。

存在多个对应 App 时才让用户选择。

未安装时提供独立下载入口。

对应正式版本尚未发布时，返回当前最新可用 Stable。

不长期显示 App 选择下拉菜单。

不通过切换通道覆盖当前 App。

不自动关闭、删除或替换另一版本。

---

# 十一、日志及问题诊断

## 45. 日志页面优化

复用现有 Beta.2 日志功能。

确保：

- 最新日志显示在顶部。
- 相同时间戳保持真实事件顺序。
- 原始日志存储及导出保持时间正序。
- 支持原生跨记录文本选择。
- 支持 Command+C、Command+A。
- 支持双击及右键复制。
- 保留搜索、筛选、刷新及导出。
- 保留跟随最新日志功能。

跟随最新日志不得打断用户正在阅读或选择的内容。

复制日志优先复制选中内容，无选区时复制当前筛选结果。

保留实际时间、等级、来源、正文、JSON 及换行。

完整导出不受当前界面筛选影响。

删除非必要开发说明及冗余提示。

不新增日志上传、服务器、反馈 SDK 或远程收集机制。

## 46. 真实失败诊断

诊断报告优先展示实际失败操作、阶段、错误码、原因及耗时。

附带现有的：

- App 版本、构建号及通道。
- macOS 及设备信息。
- FX 实例、版本及 Profile。
- 当前镜像及 Proton。
- 选择的图形模式及实际运行证据。
- 环境配置状态。
- FX、SSH、Guest、Steam 及游戏运行状态。
- SSH 及会话复用情况。
- 任务 ID。
- 相关任务及关键日志。

正确区分：

已通过、实际失败、尚未执行、未验证及不适用。

不将所有错误统一归类为 GAME_START_FAILED。

不将历史成功结果伪装为当前运行证据。

诊断及复制功能仅使用现有数据，不额外触发 SSH、组件扫描、网络检测或 FX 启动。

隐藏密码、令牌、私钥及其他敏感凭据。

---

# 十二、开发验证及 GitHub Actions

## 47. 云端必要验证

优先复用此前 Beta 已有测试、夹具及历史证据。

仅验证实际新增或发生变化的逻辑：

- FX 识别及 Profile 匹配。
- 未知版本自动回退。
- FX 实例记忆及一次自动发现。
- 列表增量更新。
- 同版本不同镜像记录隔离。
- 外置磁盘暂不可用时保留记录。
- 实例发现与 Guest 环境检查解耦。
- 已配置镜像直接启动。
- 部署记录迁移及继承。
- 缺失组件按需修复。
- 部署结果持久化。
- 失败断点续接。
- 并发任务协调。
- 组件共享、去重及缓存复用。
- 正常组件不被自动覆盖。
- 游戏运行期间维护锁定。
- CPU 及内存覆盖参数移除。
- Stable/Beta 更新目标隔离。
- 同 Bundle ID 不同路径的历史 App 隔离。
- 更新签名及失败回滚。
- 日志排序及复制。
- 诊断不触发额外检测。

优先使用隔离测试夹具，不反复修改用户实际安装的 App 或虚拟机。

## 48. 本地 Mac 必要实机验证

这是本次 Beta 开发与此前云端开发的关键区别。

利用本地 Mac M4 Pro 进行真实 FX 运行验证。

优先完成：

1. FX 1.10.1 实际识别及启动。
2. 已运行 FX 实例正确复用。
3. 实际 SSH 连接及 sudo 认证。
4. 必要的 Guest 用户会话及 Steam 登录。
5. Proton-JE + DX11/DXMT 实际配置。
6. 首页一键启动游戏。
7. 进入舰桥。
8. 角色移动及菜单响应。
9. 确认实际 DX11/DXMT 图形后端。
10. 正常退出游戏。
11. 验证本次修改涉及的原生内存管理。
12. 确认 FX CPU 及内存原生配置未被覆盖。

必要时使用开发时官方最新 FX 版本验证实际变化。

优先使用已有安全测试环境，不破坏用户正常使用的镜像。

UI 进度、游戏运行及退出状态验证合并至同一次必要游戏测试。

仅在实际修改 JE/FX 双向切换或 DX11/DX12 切换逻辑时，才验证对应受影响路径。

无法观察实际画面或获取充分运行证据时，不得宣称已完成舰桥实机验收。

## 49. 必要 UI 验证

- FX 控制卡片底部按钮布局。
- 窄窗口自适应。
- 检查环境按钮唯一性及目标绑定。
- 各实例环境状态。
- 黄色选中边框及选择图标。
- 检查环境动态文案及进度。
- 游戏启动按钮原地转换为进度条。
- 实际启动阶段显示。
- 启动失败及重试。
- 游戏运行及退出状态恢复。
- 启动过程布局稳定。
- 左侧自然渐隐。
- 右侧顶部主视觉未发生变化。
- Reduce Motion 兼容。
- IPv4、UDP 与联机状态一致。

不为 UI 修改单独重复启动游戏。

## 50. 禁止无关重复测试

不进行：

- 全仓库重新审计。
- 大量旧版 FX 安装测试。
- 长时间游戏测试。
- 多人联机测试。
- 性能测试矩阵。
- 无关 UI 及网络测试。
- 无关动画及美术审计。
- 自动更新重复实机测试。
- 未变化组件重复构建。

旧版 FX 优先复用历史实机证据。

未知未来版本使用模拟版本号验证。

未实际验证的路径不得标记为通过。

## 51. 启动耗时及资源统计

优先使用已有日志及本次必要实机验证。

记录：

- App 打开至恢复历史列表耗时。
- 本机 FX 自动扫描耗时。
- 点击启动至发出游戏启动指令耗时。
- 环境扫描次数。
- 全量完整性校验次数。
- 重复部署次数。
- DX11 重复配置次数。
- SSH 请求次数。
- 重复下载及解压次数。

目标：

| 操作 | 次数 |
|---|---:|
| App 启动自动发现 FX | 1 |
| App 启动自动 Guest 环境扫描 | 0 |
| 已配置镜像启动环境扫描 | 0 |
| 已配置镜像启动全量校验 | 0 |
| 已配置镜像启动重复部署 | 0 |
| 已配置镜像启动重复 DX11 配置 | 0 |

区分启动器自身耗时、FX 启动、Steam 用户会话等待及游戏加载。

区分冷启动与 FX 已运行状态。

没有有效历史对照时标记不可用。

不虚构性能提升比例，不为统计进行大量重复测试。

不增加常驻性能监控或 UI 统计区域。

## 52. GitHub Actions 与本地开发分工

复用现有 Native CI、PR #24、构建缓存及发布流程。

云端主要负责：

- 逻辑验证。
- Swift 编译及必要单元测试。
- 组件引用及完整性检查。
- 重复组件检测。
- 通用及非通用组件统计。
- 历史版本体积对比。
- arm64 Release App 构建。
- DMG 及更新包生成。
- Beta 更新签名及 SHA-256 校验。

本地主要负责：

- 实际 FX 虚拟机。
- SSH 及 Guest 环境。
- DXMT 与 Proton 兼容。
- 真实游戏运行。
- 必要故障定位。
- 最终 UI 及截图。

未变化组件直接复用可信产物。

已有增量更新机制直接使用。

不因 Profile 数量重复构建组件。

不创建重复工作流，不增加不必要的 Actions 消耗。

---

# 十三、README 及项目展示更新

## 53. GitHub README

更新 dev/dot 中现有中英文 README。

仓库：
https://github.com/LSJOP/helldivers2-fx-launcher

保持现有 GitHub 首页黑金品牌风格及简洁布局。

根据本次 Beta 实际完成情况更新：

- Beta 版本及下载入口。
- FX 官方下载入口。
- 实际推荐 FX 版本。
- FX 多版本兼容机制。
- FX 实例自动发现及记忆。
- 环境配置状态记忆。
- 检查环境及按需修复。
- 已配置环境快速启动。
- 全宽动态启动进度按钮。
- 新版 FX 控制卡片。
- Proton-JE / Proton-FX 支持情况。
- 共享组件及资源优化。
- CPU 及内存由 FX 原生设置管理。
- Stable/Beta 独立安装及更新机制。
- 实际验证的兼容范围。
- 安装及使用说明。
- 必要问题排查及已知问题。

中英文内容保持一致。

不将开发技术报告直接堆放在 README。

不虚构游戏性能、多人联机或未验证的兼容结果。

保留有效历史游戏截图及性能证据。

Beta 下载入口独立展示，不替代正式版下载入口。

本次仅更新 dev/dot 中的 README，为后续 Codex 合并做好准备。

不修改 main 中的正式版 README、Stable 下载链接及正式更新清单。

Beta Release 页面同步提供最新使用说明及实际兼容信息。

## 54. 中英文 UI 截图

使用最终 Beta 构建的实际 App 截图。

重点展示：

- 总览页面。
- 新版 FX 控制卡片。
- 多个 FX 实例及配置状态。
- 底部操作按钮。
- 检查环境按钮。
- 必要的启动进度状态。
- 左侧插画渐隐。

只采集深色界面截图。

不采集浅色界面。

未发生变化且仍然准确的页面截图直接复用。

最终报告提供中文及英文各一张代表性截图即可。

README 与最终报告复用同一批截图。

如需动态启动状态证据，优先复用必要实机验证过程中的截图。

不为截图额外重复启动游戏。

不使用模拟设计图代替真实 App 截图。

截图不得包含敏感路径、密码或其他认证信息。

---

# 十四、长期开发规则更新

## 55. 实际更新仓库开发规范

必须更新 dev/dot 中现有：

- AGENTS.md。
- 相关子目录 AGENTS.md。
- 开发手册。
- Profile 维护规范。
- FX 实例发现规范。
- 组件管理规范。
- 环境部署及启动规范。
- UI 设计规范。
- 自动更新规范。
- 日志及诊断规范。
- 构建与发布规范。
- 必要共享开发记录。

删除、替换或合并过时及冲突规则。

不只在旧规则末尾追加新要求。

不创建大量重复规范文件。

## 56. 固化长期开发原则

### 开发效率

- 已实现功能直接复用。
- 正常模块不进行无关重构。
- 不增加无实际用途的限制。
- 避免重复开发、检测、测试、构建及汇报。
- 云端负责适合自动化的工作，本地负责真实运行验证。

### FX 兼容

- 推荐版本不是强制版本。
- 未知版本不等于不兼容。
- 未验证不等于禁止部署。
- 无对应 Profile 时使用最近内置配置。
- 新版优先复用实际可用的原生能力。
- 不以禁止运行代替真实兼容适配。

### FX 原生设置保护

- 不覆盖 FX 原生 CPU、内存及 GPU 预算。
- 不传入 --cpus、--mem 等资源覆盖参数。
- 不间接修改用户原生资源配置。
- 不新增启动器资源分配选项。
- FX 启动参数遵循最小必要原则。

### 实例及环境记忆

- 默认记忆全部 FX 实例及上次选择。
- App 启动只自动发现一次本机 FX。
- 自动与手动发现复用同一机制。
- 实例发现与 Guest 环境检查彻底独立。
- 每个实际镜像独立保存配置记录。
- 实例扫描、重启及切换不触发环境扫描。
- 外置磁盘暂不可用时保留记录。
- 版本及路径变化尽可能继承有效记录。

### 快速启动及环境维护

- 已配置镜像直接启动。
- 正常启动不执行全量校验。
- 不重复应用 DX11 或覆盖 Proton。
- 主动检查环境是主要维护入口。
- 仅修复实际缺失、损坏或不兼容部分。
- 部署失败从有效断点继续。
- 环境写入任务统一协调。
- 游戏退出不补跑全量检查。
- 检查不等于升级，配置不等于重装。

### 共享组件

- 多个 FX 版本允许共享 Profile。
- 不同 Profile 最大程度共享组件。
- 相同物理载荷只保存一份。
- 新增 FX 版本优先修改轻量配置。
- 可信缓存自动复用。
- 不重复编译、下载、解压及打包。
- 保留必要完整性、离线部署、隔离及回滚。

### UI 设计

- 保持黑金、Bento Grid 及原生动画。
- 保留左侧插画自然渐隐。
- 右侧顶部主视觉完全保持现状。
- 不随意更换美术资源。
- FX 控制卡片统一提供一个检查环境按钮。
- 各实例独立展示必要环境状态。
- FX 操作按钮统一放置于底部。
- 启动按钮原地转换为进度条。
- 不新增独立启动进度区域。
- 不虚构进度百分比。
- 不增加重复状态、错误、弹窗及技术文字。
- 保持界面布局稳定。
- 兼容 Reduce Motion。

### 软件更新及日志

- Stable 与 Beta 独立通道及应用状态。
- 更新仅作用于实际发起更新的 App。
- 不跨通道覆盖其他 App。
- 默认自动检查更新，保留用户主动关闭的选择。
- 不降低更新签名及完整性验证要求。
- 日志最新记录在顶部。
- 支持原生文本选择及复制。
- 诊断不触发额外环境检查。
- 不新增日志上传服务。

### 体积及发布

- 非通用组件必须说明技术必要性及实际占用。
- 持续统计 App、DMG 及更新包体积。
- 不因体积增长本身阻止发布。
- 复用 GitHub Actions 及构建缓存。
- 启动优化报告实际数据。
- README 与对应发布版本保持一致。
- UI 截图默认使用深色界面。

### 开发分工

- 豆包继续负责 dev/dot 开发及 Beta 发布。
- Codex 负责 dev/core、最终审查及 Stable 发布。
- 不同时修改同一工作目录。
- 不未经授权合并其他开发分支。
- 实际运行结论必须有真实本机证据。
- 不将云端编译通过等同于游戏实机通过。

确保后续豆包及 Codex 接手时直接继承上述规则。

以现有 AGENTS.md 及开发手册作为统一规则来源。

---

# 十五、Git 分支及 Beta 发布

## 57. 分支管理

长期保留：

- main：正式版本及 Stable 发布。
- dev/core：Codex 主开发分支。
- dev/dot：豆包主开发分支。
- legacy-script：历史脚本归档。

本次继续使用 dev/dot 及 PR #24。

不创建新分支或 Worktree。

不修改 dev/core。

不合并 main。

不删除历史 Tag、Release 或回退资源。

其他历史分支的清理交由后续统一仓库维护处理，不作为本次 Beta 发布任务。

## 58. 发布 v1.6.0-beta.3

本次开发优先级：

**P0：实际兼容修复**

FX 1.10.1、SSH、Steam 会话及 Proton-JE + DX11/DXMT。

**P1：核心功能**

多版本 Profile、取消过度限制、CPU 及内存配置保护、实例记忆、环境状态、快速启动、按需修复及断点续接。

**P2：优化及完善**

共享组件、缓存、体积、原生内存管理、UI、双通道更新、日志及诊断。

**最终：**

必要验证、开发规范、README、截图及 Beta 发布。

完成必要开发及关键兼容路径验证后：

- 更新 Beta 版本号及构建号。
- 根据实际结果更新推荐 FX 版本。
- 提交并推送 dev/dot。
- 更新现有 PR #24。
- 复用 GitHub Actions 构建 arm64 Beta App。
- 生成及上传 Beta DMG。
- 生成兼容 Beta 更新资源。
- 更新 Beta Ed25519 签名及 SHA-256。
- 更新 Beta 自动更新清单。
- 更新 Beta 中英文 README 及深色 UI 截图。
- 更新 CHANGELOG。
- 更新关于页面及软件更新简介。
- 发布 v1.6.0-beta.3。

如果 Beta.3 已存在，使用下一个未占用的 Beta 版本号。

Beta 必须标记为 GitHub Pre-release。

不得设置为 Latest。

不得修改正式版更新源。

不得覆盖 Beta.1、Beta.2 等历史版本。

不为每项修改单独发布 Beta。

无需等待用户审核。

不因非关键问题、体积增长或缺少无关测试阻止 Beta 发布。

如果实际 DX11 游戏运行仍存在关键阻塞，优先继续修复，不将仅通过云端验证的版本标记为完成实机验收。

仍无法解决时，如实报告阻塞及实际完成范围，保留现有可用版本。

正式版最终审查、合并 main、同步 dev/core 及 v1.6.0 Stable / Latest 发布，由 Codex 后续负责。

---

# 十六、精简最终报告

## 59. 仅汇报实际结果

优先使用简洁表格。

必须包含：

### 本地 Mac

- 实际连接及开发能力。
- 本机 ARM64、Xcode 及 FX 验证结果。
- 尚存在的连接或权限限制。

### 兼容及运行

- FX 新版不兼容的实际根因。
- 实际修复及上游变化。
- 各 FX 版本对应的 Profile。
- Proton-JE + DX11/DXMT 舰桥实机结果。
- 新版原生内存管理适配。
- CPU 及内存覆盖参数删除结果。
- 尚未解决的实际问题。

### 实例及环境

- Beta.2 已有成果复用情况。
- 本次实际新增及修复功能。
- FX 列表恢复及自动发现。
- 各镜像独立配置状态。
- 实例发现与环境检查解耦。
- 已配置镜像直接启动。
- 部署记录迁移。
- 按需修复及断点续接。
- 缓存及任务协调复用。
- 删除或放宽的不必要限制。

### 组件及体积

- 通用组件清单及实际占用。
- 非通用组件完整明细及技术原因。
- 非通用组件总占用及比例。
- 多版本兼容实际额外占用。
- 重复及无引用资源占用。
- 修改前后 App Bundle、DMG、更新包及组件大小对比。

空间统一使用 MiB 或 GiB，保留必要实际字节数。

### 启动效率

- App 打开及历史列表恢复耗时。
- 本机 FX 自动发现耗时。
- 游戏启动耗时。
- 环境扫描、完整性校验、重复部署、DX11 重复配置及 SSH 请求次数。

### UI 及更新

- FX 控制卡片最终布局。
- 启动按钮进度融合。
- 左侧插画渐隐。
- 右侧顶部主视觉保护。
- Stable/Beta 更新隔离。
- Beta 应用内更新是否实际可用。
- 联机状态修复。
- 日志及诊断优化。
- 中文及英文深色 UI 截图各一张。

### GitHub

- 已更新的开发规范。
- README 更新结果。
- Git 提交地址。
- PR #24 更新情况。
- GitHub Actions 地址。
- 最新 Beta Release 地址。
- DMG 下载地址。
- 交给 Codex 后续审查的必要事项。

明确区分历史证据、云端验证、本次本地 Mac 实机验证及尚未验证的路径。

不输出冗长开发计划。

不重复汇报历史成果。

不虚构未实际测量的数据。

直接执行开发、本地必要实机验证、规则更新及 Beta 发布。

### Beta.5 GUI 实机补验（12 月 8 日）

生产签名客户端在隔离 Mac 副本中检测到 Beta.6；GitHub 匿名 API 初次 403，额度恢复后复查通过。安装仍被隔离沙箱中的 FX 宿主进程观察限制阻断，未执行替换或重启；Stable 摘要及文件身份未变。原 §42 保留「部分实现」。实际中文日志、中英文更新截图及阻塞证据见[交付审计](reports/v1.6.0-beta.5-AUDIT.md#published-beta5-gui-follow-up-m4-pro-8-december-2026)。


## Beta.7 追加：冷启动授权恢复与全局控件统一（12 月 8 日）

| 编号 | 要求 | 当前状态 | 验收证据与边界 |
|---|---|---|---|
| B7-XII.1 | 同一可信 FX 镜像冷启动、PID 或 SSH 端点变化后自动恢复授权并继续原任务；真实身份变更、坏凭据和认证失败仍保护 | 实现及定向测试通过；待实机 | 用户 Beta.5 明确复现：FX 确实启动，随后提示「连接目标已变化，本次授权已清除」。区分瞬态端点、认证、物理镜像与 Guest 身份；不延长超时或重复部署。 |
| B7-XII.2 | 已保存凭据的环境冷、热各一次：从启动按钮到进入舰桥；核对旧提示消失及日志 | 待必要实机验收 | 只用获准独立测试 FX／镜像；记录点击、认证、Steam 就绪、进程及进入舰桥各阶段。FX 或游戏已运行时不得擅自停止用户环境；未跑通不推送候选。 |
| B7-XIII.1 | 统一共享按钮、选择器、开关、链接、图标；深浅色、交互状态与中英文等本地化 | 实现及本地编译通过 | 主按钮限区域关键动作；普通链接可识别，Bento／插画／已验收六级日志描边不改。 |
| B7-XIII.2 | 设置的软件更新与配置备份控件统一、更新入口改为「打开正式版」／未安装时获取、窄窗口适配 | 实现及本地视觉复核部分通过 | 保留实际更新功能、进度和可信替换边界；用实际中英文设置界面及 850 pt 缩窗验收，不为单独改动重新发版。 |
| B7-XIV | 合并以上改动并完成本地验收和按影响范围回归，冻结后统一推送；产物验收再独立发布 | 未到冻结阶段 | 继续用 dev/dot 和 PR #24，不触动 main、dev/core、Stable。保留应用内更新重试，不阻塞并行开发。 |

12 月 8 日补充：系统日志在 15:09:59（UTC+8）记录一次 `CREDENTIAL_SCOPE_CHANGED`，未暴露具体阶段。来源路径已修正，实机冷热到舰桥保持待验。中英文 Debug 控件评审见 [Beta.7 新增验收矩阵](reports/v1.6.0-beta.7-AUDIT.md#追加整改验收矩阵)，不是已发布产物。


## Beta.7 阶段独立审核追加整改

| 编号 | 当前阶段 | 证据及发布前要求 |
|---|---|---|
| B7-XV.1 App 内置检查 HTTP 403 | 修复已编译和定向验证；历史版本真实升级已通过 | 同一 Mac 的相同地址、请求头及默认代理下，16:07:31 URLSession 和 curl 均为 HTTP 403，匿名剩余额度为 0；不能据此解释此前非同步的 CLI 200。Beta 增加脱敏诊断、合并、短时缓存及退避。arm64 整合编译和 33 项更新管理测试通过，16:56，已发布 Beta.5→Beta.6 的实际下载、替换与自动重启通过，签名目标树摘要匹配；Stable 和隔离状态标记不变。全部 FX 配置迁移、生产回滚注入与 Beta.7 最终产物验收未测。 |
| B7-XV.2 固定签名 Beta 索引 | 设计研究 | [GitHub REST 限流规则](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api#exceeding-the-rate-limit)。可独立发布 HTTPS 索引，只指向通过验收后公开发行的不可变签名清单；客户端验证独立 Beta 信任及防降级。未开通入口，不修改 Stable；旧 Beta.5 不支持此索引。 |
| B7-XV.3 同镜像冷热 GUI 进入舰桥 | 待实机 | 保留 22/48 项身份与凭据回归。隔离 FX App 副本与日常 FX 共用上游 Bundle ID；现有 FX `diskImage` 未指向已确认的测试克隆。macOS 实测 `CFFIXED_USER_HOME` 不隔离持久偏好域。未启动目标、不修改日常偏好或游戏镜像；需可信的隔离镜像选择及由设置界面保存的有效凭据。 |
| B7-XV.4 日志控件与六级标签居中 | 源码和本地定向验证通过 | `5eee071` 复用灰色选择器和单层描边，TextKit 定向测试核对实际字形居中、等尺寸、右对齐、缩窗及原生选择。实际 Beta 通道本地 Debug 已实拍中文日志和设置，最终仍需验收发布候选。 |
| B7-XV.5 Proton-FX 研发交接 | 已提交到项目 | [Proton-FX #2](https://github.com/LSJOP/Proton-FX/issues/2) 已开立，记录三项图形层摘要差异和接手验收；无发行者确认或可信候选，不能宣称核心兼容已修正。 |
| B7-XV.6 离线首配、迁移、跨 App 互斥、原生资源管理 | 存在待补实机与上游限制 | Stable→Beta 偏好迁移补六项临时偏好域检查；没有 Stable 时不消耗迁移、拒绝畸形与非白名单数据、保留 Beta 选择。外置盘重新挂载可能重新分配设备号，不能复用旧写入凭证；跨 App 实机与空白镜像尚未验收，旧证据不冒充。 |
| B7-XV.7 验收及发布 | 未进入冻结 | 本地提交，全部必要本地验收过后统一推送；CI 打包和发布分离，验收同一份实际签名产物才可以公开发布。 |

## Beta.7 长期产品约束追加

| 编号 | 要求 | 源码与验证 | 剩余门槛 |
|---|---|---|---|
| B7-XVI.1 | 普通 FX、游戏、环境、图形操作单击，进度、失败及重试就地反馈，冲突时禁用 | Dashboard、AppState、ContentView 移除二次确认及失败弹出回退；Core 仍强制底层同意标志、FX/镜像身份、空闲和权限检查 | 真实界面冷/热测试仍不能以编译证据替代 |
| B7-XVI.2 | 普通更新状态和诊断不得弹窗 | 更新提醒移入软件更新卡片，保留签名、延后、跳过；性能预览内嵌，保留令牌、应用和取消 | 最终签名产物核对单击、窄窗、样式与真实状态 |
| B7-XVI.3 | 选择镜像失效或切换时不得误启动其它盘 | LaunchService 对明确选择但不可验证的镜像拒绝默认回退；同时核验请求已绑定物理身份。仅 Debug 验收可额外钉住同一逻辑中的预期身份，不提供重定向或绕过 | 绑定目标、缺失盘、异 inode 克隆三项 Swift 测试通过；已实证单击打开获准镜像，自动凭据被拒绝，随后独立 FX 1.9.17 空库自动 SSH/sudo 和 App 重启后复用实测通过；真实舰桥仍待验 |
| B7-XVII.1 | 需求继承和防回归长期规范 | PRODUCT_REQUIREMENTS.md 是永久功能与安全约束索引；UI_DESIGN_GUIDELINES.md 持有视觉及交互细则；AGENTS.md 规定开发前读取、发现回归先修实现 | 后续版本持续维护有证据的约束，不给未执行的测试记通过 |
| B7-XVII.2 | 永久约束接入原测试、发布前复核 | 三项防弹窗、单击入口和 Core 保护检查接入 run_checks 与 Native CI 的现有 scoped lane，无新增 Job；其余约束复用凭据、组件、资源、更新、日志、运行锁的定向检查 | 实际候选和最新源码冻结后走原 CI；本轮没有推送或云端构建 |

## Beta.7 自动凭据获取与多镜像授权

| 编号 | 要求 | 当前证据 | 待验 |
|---|---|---|---|
| B7-XVIII.1 | 对照 Stable 和 FX 1.10.1 定位自动连接失败 | Stable v1.5.1 与旧 Beta.7 的官方接口调用、返回解析及签名门相同。指定 `steamos-1.img` 上，已验签 FX 命令成功返回匹配 GUID 的 applied 记录；独立 OpenSSH 用同一个官方账号及返回密码连接已核验镜像、已固定主机密钥和独占回环监听，Guest 拒绝。已核实两份实验克隆共用 GUID；提示供应商记录可能和某个克隆的 Guest 实际状态不同，不据此编造覆盖历史。 | 需要官方凭据确实能登录的独立镜像；不旋转已有共享 GUID 的密码、不使用手动输入冒充验收 |
| B7-XVIII.2 | 缓存优先、官方回退、AES-GCM 成功后保存、按物理镜像及账号隔离 | SessionCredentialManager 复用现有加密存储，自动获取的秘密只在 SSH 已确认后保存；对明确的新鲜密码挑战拒绝允许当前绑定一次官方重读，不重复投递同一已拒密码，不把超时当失效。既有强制 POSIX 权限与通道分离不变；Core 自动模式只用绑定的官方账号和密码协议，手动设置保持原行为。 | 空库真机自动认证、App 重启后读取、A/B/A、多通道及升级全部待实证 |
| B7-XVIII.3 | 原启动链继续、背景不发起认证、旧错误清除 | 被动 Host 及旧 SSH master 观察不获取密码、不新建认证。镜像更换取消旧观察并清除旧会话状态，保留库。仅只读认证路径、或 Core 明确尚未运行 Steam/部署时，允许在同镜像范围继续原操作；SSH/sudo 仍分别核实。 | 同镜像端点变化、复用冷热到舰桥、真实过期恢复及错误清除待实机 |
| B7-XVIII.4 | 永久要求、现有 CI、审计 | PRODUCT_REQUIREMENTS.md、AGENTS.md 和原检查流程已更新；48 项会话、46 项加密凭据、4 项产品结构规则检查通过。 | 不推送、不发布，最终本地验收和实际签名产物门槛不变化 |

| B7-XVIII.5 | GPT 相同不是同一镜像，也不自动禁止实机 | `steamos_test.img` 和日常盘同 GPT、不同 dev/inode、无硬链接/打开文件/hdiutil 挂载；未启动。比较历史 FX 1.9.15 成功与当前 SteamOS 拒绝；NativeCoreIntegration 的实际 APFS clonefile 夹具 6/6，验证 Core 和 AES-GCM 跨镜像隔离。 | 真实 Guest 文件绑定、SSH/sudo 认证及冷热舰桥仍待独立验收；不改 Guest 密码、不要求手动密码替代。 |

| B7-XIX.1 | 同 FX、同物理盘、同启动、同空库条件的 Stable/Beta 真实界面 A/B | 1.5.1 副本 2026120505 与 Beta.7 Debug 2026120804，分别使用独立数据目录/偏好，FX 1.10.1 同一 VM，正确盘及 SSH 回环 2222；两端 SSH 同样拒绝，均无加密记录、sudo 未执行；正式 Stable 包体未变。| 未证实 Beta 独有回归；Guest 拒绝根因及可成功镜像仍待证据，不手输或重置。 |
| B7-XIX.2 | 处置 FX 发现中的陈旧实时镜像证明 | 完整扫描缺失、替换及改名撤销旧实时观察，保留历史；部分扫描漏报不撤销。4 类新回归、定向共 45 项通过。| 实机跨卷、空镜像离线首配不能由夹具推定。 |

| B7-XIX.3 | 同通道 RF FEX 受信在线恢复 | 修复 Beta 误走 Stable 清单和 ZIP 根，验证独立公钥及当前版本/build；本地优先、签名和摘要保持。10 项定向 Swift 通过。 | 没有在线下载或空白镜像实机；离线首配还依赖 Guest Steam 提供的 Runtime 4。 |

| B7-XX.1 | 已确认安装和物理镜像冻结；缺失/替换禁止回退 | 界面固定安装和已见文件戳，只读预检固定盘文件身份，派发/重绑/启动前验证。实际 APFS 套件 12/12、产品防回归 4/4，本机整合编译；不加确认弹窗。 | FX 冷热完整游戏启动未执行。 |
| B7-XX.2 | 找可接受官方凭据的隔离环境，不重跑原失败 | 历史 FX 1.9.17 独立盘已实际空库自动 SSH/sudo，1 条加密记录；App PID 变化后同 Guest 再连 SSH/sudo，密文未变；已正常关闭隔离 FX。 | 两个镜像和 FX 版本相异，不能单独归因；FX 1.9.15 新实机/冷热舰桥、更新后凭据和离线首配未执行。 |
| B7-XX.3 | 跨通道入口非模态 | 多 App 目标/缺失时的安装备选在软件更新卡内；单一已安装 App 正常打开；安全找目标不变。 | 多实例窄窗目标选择实拍和最终签名产物未测。 |

## Beta.7 自主执行与验收调度

长期原则分别见 [AGENTS.md](../AGENTS.md)、[永久产品要求](../PRODUCT_REQUIREMENTS.md)、[界面设计](UI_DESIGN_GUIDELINES.md)。用下面的当前状态调度，不覆盖原始 §1–59 和追加行的历史证据。每完成或阻塞一项，检查其余；恢复条件达成时接续。暂时阻塞只冻结对应任务。以下是开发阶段的记录。用户已对本次 Beta.7 授权推送、构建及验收通过后的发布；通用规则仍按 AGENTS.md，未放宽后续版本的权限。

| 工作 | 当前状态 | 已有证据 / 下一步或恢复条件 |
|---|---|---|
| B7-XXI.1 自主执行规则和持久化调度 | 已完成且已验证 | 合并现有四份规范；已授权的可逆工作自行执行，扩大范围才询问，交付仍有双授权门槛。 |
| 镜像绑定、同 GPT 隔离、历史实例及无弹窗 | 待验收 | 最新源码及定向实文件校验通过；下一次真实目标上验证当前 Beta 构建，不把历史截图当最终签名产物。 |
| 官方凭据空库与已保存复用（FX 1.9.17） | 已完成且已验证 | 既有实机两次 SSH/sudo 与加密记录；作为凭据路径证据，不外推至其他镜像或游戏。 |
| FX 冷/热启动到舰桥和实际耗时/计数 | 待验收 | 隔离盘 Steam 更新已核对。重启宿主后 FX 1.9.17 以隔离参数启动，再由启动器单击启动 JE DX11/DXMT；派发 20.08 秒、104 秒舰桥，映射、部署、文件修复均 0。交互和游戏内退出尚未通过；FX 1.10.1 经明确检查恢复，热启动 7.59 秒派发并实测舰桥移动、菜单；1.10.1 游戏内退出与启动按钮恢复已核对；完全停机后一键启动约 3 秒打开测试盘、15.59 秒派发并见舰桥过场。 |
| 全新镜像首配及离线组件 | 暂时阻塞 | 需要已授权的新测试盘及 Guest Steam 提供的 Runtime 4；可先验证缺失组件的安全恢复与可信缓存。 |
| Stable/Beta 迁移、共享写入及任务协调 | 待验收 | 原有继承和锁定夹具可复用；旧 Stable 全面跨 App 写入保护及跨卷恢复需单独证据。 |
| 共享组件策略及各通道完整性 | 开发中 | 保留 RF FEX 签名恢复和 JE 缓存夹具；只修实际发现的残留缺口，不重新编译 Proton。 |
| 双通道 UI、日志、增量更新和失败恢复 | 待验收 | Beta.5→6 和 Beta.6→7 真实升级、最新版中文日志与设置实拍已核实；多实例窄窗、生产失败回滚及升级后 Guest 复连尚待验收。 |
| Proton-FX 与 FX 原生资源接口 | 暂时阻塞 | 上游可信图形层兼容候选、可公开验证的资源回收机制缺失；不重复已知失败或越权更改。 |
| Beta.7 最终推送、签名、产物及发布 | 已完成且已验证 | `2aca2c8` 推送 dev/dot；Native CI #200 通过；Mac 上验收同一签名产物后公开为 Pre-release，Stable Latest 不变。Beta.6→7 应用内自动升级、重启及隔离配置和密文保留通过。[最终审计](reports/v1.6.0-beta.7-AUDIT.md#最终发布与实际升级验收)。 |

| B7-XXI.2 同盘跨 FX 版本官方认证 | 已完成且已验证 | 物理盘 inode 3608119，1.9.17 与 1.10.1 都成功使用官方凭据 SSH/sudo，1.10.1 使用独立空库并保存一条密文；旧盘拒绝不因版本单独复现。 |
| B7-XXI.3 游戏文件先决条件与清晰失败 | 待验收 | 实际缺失已安装 EXE 后新增 Steam 安装或更新提示，启动路径在配置写入之前停止；197 项部署夹具、十语言及整合编译通过。未用缺失盘假报游戏。 |
| B7-XXI.4 离线缓存和写锁 | 待验收 | 经独立签名恢复取得的 RF FEX 内容址缓存，9 项定向；共享租约拒绝宽权限、硬链接、FIFO 及已被替换的锁，219 项定向。实际空盘部署及未参与协议的旧 Stable 仍不能推定已验证。 |

| B7-XXII.1 更新后双版本实机验收及计量 | 待验收 | 已实证测试盘安装完成、1.9.17 JE DX11/DXMT 带 HUD 舰桥；1.10.1 初次被换层保护拦截；主动检查后热启动实测舰桥移动、Esc 菜单。用户现场从游戏菜单退出；同一 FX 仍在线时已核对 Guest 游戏进程消失与启动按钮恢复。详见 Beta.7 审计。 |

## Beta.7 公开版交付补录

| 编号 | 当前状态 | 最新证据 / 恢复条件 |
|---|---|---|
| B7-XXIII.1 | 已完成且已验证 | [Pre-release](https://github.com/LSJOP/helldivers2-fx-launcher/releases/tag/v1.6.0-beta.7) 构建 2026120806，与冻结提交 `2aca2c8` 及验收摘要对应；签名、隔离安装、Beta 通道和 Stable 不变已核对。 |
| B7-XXIII.2 | 已完成且已验证 | Beta.6 `2026120803` → Beta.7 `2026120806` 实际应用内升级，约 8 秒检测到替换，自动重启确认；隔离配置、加密凭据文件和密钥逐字节不变。全量配置迁移、升级后实际认证、生产回滚分别仍待验证。 |
| B7-XXIII.3 | 已完成且已验证 | 最终版本、[双语 README](../README.md)、[PR #24](https://github.com/LSJOP/helldivers2-fx-launcher/pull/24)、[审计报告与中文实拍](reports/v1.6.0-beta.7-AUDIT.md#最终发布与实际升级验收) 可独立核对；没有改应用源码、Stable 或发布标签。 |

## Beta.8 实际使用反馈与验收账本

基线：公开 Beta.7 `2aca2c8`（`2026120806`）、审计 `746f461`、PR #24。以下为本地实现及证据检查点的分层状态。按用户最新范围，旧涉事盘暂停，独立获准镜像作为 Beta.8 主验收。用户已明确批准达到门槛后推送、打包和发布 Beta.8；截至本段更新尚未执行。

- **原始 §1–59（继承 Beta.7 审计，非 Beta.8 逐项复验）**：已完成且已验证 **27** 项，部分实现 **31** 项，客观阻塞 **1** 项（§32 新版原生内存管理）；合计 **59** 项，按[基线逐项审计](reports/v1.6.0-beta.7-AUDIT.md#原始-159-逐项审计)的原状态列统计。追加项与这一组不相加。
- **Beta.8 新增 B8-I–XI**：部分验证 **8** 项（I、II、IV、V、VI、VII、VIII、IX），待本地验收 **1** 项（III），当前受阻 **1** 项（XI），交付门槛待验证 **1** 项（X）；合计 **11** 项，**0** 项整项关闭。单项可有通过的子验收，不上调整项状态。§十二、§十三是下列开发与交付约束，单独保留，不计为功能验收项。

| 编号与工作 | 当前状态 | 当前证据与恢复条件 |
|---|---|---|
| B8-I 实际镜像 SSH 自动认证（P0） | 部分验证 | 已批准的独立物理盘（inode `3608119`）在验签 FX 1.10.1 上由当前生产服务自动获取官方值，真实通过 SSH 和 sudo；候选 App 一键冷启动从隔离空库自动取得认证并创建密文；独立设置入口仍可另验。旧盘另案保留，不占本项发布门槛。 |
| B8-II 统一连接与凭据保存（P0） | 部分验证 | 真实 Guest 认证前为空库，认证后新增一条 0600 AES-GCM 密文；重开独立原生进程复用，不访问官方接口，密文不变且 SSH/sudo 都重新认证通过。候选 App 重开后同盘冷启动无须输入，已有一条密文且摘要未改变。 |
| B8-III 镜像选择及显式绑定（P0） | 待本地验收 | 同盘身份及显式绑定已确认。M4 Pro 生产身份方法在两个一次性 APFS 卷验证缺失对象无身份、同卷换挂载点保留身份、跨卷字节相同副本不继承，3/3；实际 App 点击已证实路径不符会在准备阶段停住，不会以另一盘继续；同盘恢复、物理外置卷重挂及跨镜像重新授权仍待验。 |
| B8-IV 图形切换与失败恢复（P0） | 部分验证 | 实际 App DX11↔DX12、DXMT/Vulkan、JE 映射与 Prefix 比对通过。实际缺 Host 收据时，Guest 后端、映射、三个 Prefix 与 Guest 收据不变；补回原收据后 Retry 成功。写入后 Steam 故障只用工作器夹具，不作实机宣称。 |
| B8-V 去重和永久交互规则（P0） | 部分验证 | 在真实图形卡片看到重复句并修复。复验仅一条提示、原选择保留、Retry 可用、启动锁定；恢复后错误消失并解锁。先前 850 pt 中英文夹具另保留。 |
| B8-VI 公开版与候选实机验收 | 部分验证 | M4 Pro 修复版在同一独立盘一键完成冷／热启动至可交互舰桥，两轮都验证角色移动、菜单和正常退出，启动按钮均恢复。冷启动实测 DX11 · DXMT，热启动复用同一 FX；未测试联机、其他 FX 版本或公开签名候选。详见[脱敏时间线](reports/assets/beta8-local/primary-app-gameplay.txt)。 |
| B8-VII 多镜像、共享组件及数据 | 部分验证 | 同卷受信 FX 历史继承夹具 50 项及 APFS 身份行为 3 项通过；确认旧 Stable 和 Beta 共享启动/图形 Host 锁及 6 个 Guest 部署锁入口，已加守卫；取两版本原样锁核心在 Mac 的两个独立临时进程验证双向 BUSY 与释放复用，不覆盖所有旧版写入。待实际 App 迁移与双 App 并发，离线空镜像仍须受信可用的干净镜像和 Steam 管理的 Runtime 4。 |
| B8-VIII 性能与资源 | 部分验证 | 内存压力事件已携带等级时省去一次重复 sysctl，事件路径 0 次、轮询 1 次，间隔及原统计不变；Mac arm64 定向测试和 Debug 构建通过。未测 CPU、能耗或 Swap 收益。Beta.7 已有真实派发、进程和舰桥基线，Beta.8 同盘探针约 2 秒观察到受控磁盘与监听，不是 Steam 登录、派发或舰桥耗时。仅对受影响链路记录实际分段及操作计数；没有可验的原生生产回收接口，不绕开 FX。 |
| B8-IX 全局 UI、日志及窄窗 | 部分验证 | 未改现有皮肤、日志分级、硬件/网络卡片或已移除交互；新增中英文 850 pt Mac Debug 模拟图形认证故障截图。待实际全页/交互、键盘和候选特定状态验收，不将单一卡片夹具当完整审核。 |
| B8-X 更新、签名与发布 | 交付门槛待验证 | 用户已授权全部必要门槛通过后直接推送 dev/dot、复用现有 Actions 签名打包及发布 Beta.8，不再等待额外用户或 GPT 确认。实际包信任链、同一产物安装验收和 Beta.7 客户端发现待完成；不改 Stable 或其他分支。 |
| B8-XI Proton-FX 与原生资源接口 | 当前受阻 | Proton-FX Issue #2 当前审计未见新公开兼容候选；无可信生产原生回收接口。不重测已知不兼容候选，不接入调试接口，不将 Guest 可用内存与宿主 GPU/Swap 回收混称。 |

### Beta.8 持久化执行与交付门槛

完整任务 §十二、§十三已并入现有开发规范：独立工作按文件或环境分工，单项受阻继续其他可执行工作。原始 §1–59 和历史证据保留，继续区分源码、自动化、开发构建实机与公开版实机。**最新指令解除 Beta.8 暂缓交付：必要开发及技术门槛通过后直接执行已授权的 Beta.8 推送、打包和 Pre-release 发布。仅在 Beta.8 发布后、有已确认的独立 Beta.9 指令时衔接。**

- **主验收与旧案分开**：M4 Pro 上以既经授权且已通过真实 NativeCore SSH/sudo 的独立物理盘（inode `3608119`）运行 Beta.8 候选。首轮以隔离的空凭据状态验证官方自动读取、实际认证后加密保存、重启后复用和 sudo；然后在同盘完成 Proton-JE 两向切换、冷/热启动到舰桥及正常退出，并验证故障提示、重试和恢复。上述新验收尚未执行完毕，不能用历史 SSH/sudo 探针代替。
- **暂停旧案**：`steamos-1.img` 与 FX 官方凭据回执不一致，作为独立历史问题继续保留，**不阻塞 Beta.8**，也不宣称已修好。现在停止任何同盘诊断、读取、启动、复验或变更；以后仅按用户另行指令重启该专项。其与主验收盘共用 FX 官方 GPT 记录，主验收也不得生成/重置密码或改共享凭据、GPT GUID。

- 本地代码续作：`0d3a369`（端点变化与凭据刷新可连续恢复且分别限一次；在已证明未发出写操作时，准备失败不会误锁图形恢复；SSH 证明不能替 sudo 消错）；`08db0f0`（窄窗文字与操作按钮换行）；`c7d939f`（同卷 FX 改名的有证据配置继承）。
- 分层证据：M4 Pro / Xcode 27.2 arm64 Debug 整合编译通过；分批记录 Native SSH **61/61**、会话凭据 **63/63**、AES-GCM 持久化 **57/57**、FX 历史选择 **50/50**、产品守卫 **9/9**，图形夹具 **31 通过 / 1 跳过**；不是声称同一提交复跑全套。Mac 开发环境实测包括受信同盘的密码挑战、受控 UI 与 APFS 行为。没有 Beta.8 公开版或签名产物，没有实际双 App 写入验收。
- 历史涉事盘探针结束后，测试 FX 已正常停机并释放磁盘与监听。保留原错误边界和不向旧盘重发密码的约束；下列旧案记录是时间点证据，当前不得继续实施其中记载的复验方案。
- 上一公开版仍是 Beta.7；Stable Latest 仍 v1.5.1。PR #24 继续保留，未更改正式分支、Beta.7 标签及资源。

- B8-V/B8-IX 新增证据：使用本地 arm64 Debug 在 **850×780 pt** 全总览外壳渲染中英文同一故障的双来源夹具；截图确认只有图形卡片显示失败及重试，顶部无重复反馈。[本轮记录与截图](reports/v1.6.0-beta.8-AUDIT.md#b8-v--b8-ix窄窗口错误归属)。这是 Mac 上的模拟 UI，不是候选实际认证或成功恢复，不能关闭同盘实机项。

- **B8-I / II / IV 实机与修复补录**：用户已永久批准该测试使用范围，已写入 AGENTS.md。03:36（UTC+8），在已验签 FX 1.10.1/真实涉事物理镜像上，官方凭据接口为 applied，而实际 SSH 为 SSH_AUTH_FAILED；sudo 及图形事务未执行，测试 FX 已正常停机并释放测试盘。发现 Core 脱敏丢弃重试必需的布尔证明并已修复；目标 Guest 的失败原因、实际凭据刷新成功及双向切换仍待同盘证明，不能使用其他盘替代。[分层证据与环境恢复](reports/v1.6.0-beta.8-AUDIT.md)。不再将单纯未运行视为需用户介入；只在确有安全条件和新证据时自行续验。

- 后续实机（B8-I / II / IV）：同一 FX 1.10.1 与同一物理盘的全新、无密码探针完成协议协商并收到密码挑战。未读取或重发凭据；sudo 和图形未执行。测试 FX 已停止、盘和端口已释放、共享 FX 偏好语义未变。继续寻找可信 Guest 端证据或已证实不同的官方凭据；此项没有关闭。
- 后续独立复核（B8-VII / X / XI）：新增两项旧 Stable 共享锁防回归检查（总计 9/9），范围限启动、图形和现有部署锁，不代表所有旧版 Guest 写入安全。全离线空盘仍缺 Steam Runtime 4 预置条件；更新信任路径无源码差异；公开 Proton-FX Issue #2 无回复、无新公开兼容候选。详见 [Beta.8 审计](reports/v1.6.0-beta.8-AUDIT.md)。
- 后续源码修复（B8-I / II / IV）：首次官方凭据被明确拒绝时不再因尚未持久化而禁止合法的一次官方刷新；仍要求先前已核验的相同物理镜像/账号、相同官方读取预约、未开始图形写入，且不重发相同密码。旧逻辑可重现失败；修复后会话 63/63、持久化 57/57、产品 9/9，arm64 Debug 构建通过。仍不计为同盘自动认证、sudo 或实际图形切换验收。
- 阶段反馈后的续作（B8-III / VII）：M4 Pro 上使用两只一次性 APFS 卷跑生产身份方法，缺失无身份、同卷换挂载点身份保持、跨卷字节相同复制身份不同，三项实测通过；临时卷均卸载。尚需实际 App 历史重连、物理外置盘及重新授权的端到端验收。

- 历史执行状态：P0 当时已完成 Guest 端日志取证；实机密码复验暂缓，等待能确认官方值不同或可信修复证据，不用重复密码触发 PAM。Host 压力优化与定向测试已完；独立锁进程和离线基线复核完成，未启动 FX/Guest，UI 的真实恢复与完整交互仍待验。远端 `dev/dot` 仍为 `746f461`；本地证据检查点预期领先 12 个提交，提交后以真实 Git 结果为准；禁止推送、打包或发布。
- 新增 **B8-XII（独立专项，不改上方 B8-I–XI 分母）**：终端主机密钥冲突已在活跃涉事盘复现并修复。正确的已有同镜像 App pin 验证通过，错误镜像 alias 仍被拒绝；用户级文件已备份，仅修改该回环端口三个旧条目以使用一条已核验 pin，其余字节不变。此前诊断仅写各自临时记录，历史 pin 至今一致。用户已确认关闭此终端冲突专项，不再重复主机密钥测试。App 独立信任策略与错误分类保留；真正的自动 SSH / sudo / 图形事务归 B8-I/II/IV/VI，继续开放。见 [专项证据](reports/v1.6.0-beta.8-AUDIT.md#b8-xii终端-ssh-主机密钥冲突与信任恢复)。
- B8-XII App 反馈已与网络 / 密码 / sudo 失败区分；主机密钥错误无密码设置入口、不自动进入凭据刷新。会话凭据 66/66、十语言检查及产品守卫 9/9。尚未复验新版应用在真实密钥冲突下的 UI 交互。

- B8-I / II：已核对 FX 1.10.1 固定发布者源码。官方 `applied` 是先前 boot 配置回执，不是当前 Guest 账户验证；已应用状态的普通重启不会重新下发。当前运行中的串口和两次历史串口均未发现新下发成功/失败事件，但有本机 `steamos` 会话。不能由本机会话推断密码、账户锁定或过期状态。Guest 已验证旧密码被拒这一不一致；目前没有新可验凭据。官方再生成需改当前 GPT GUID 记录并下次启动写入两个 Guest 槽，可能影响相同 GPT GUID 的克隆；按用户要求未执行，也未改任何连接机制。
- B8-VII 续作：NativeCore arm64 231/231（3 项独立子进程实测同盘占用拒绝／复制盘独立／改名后代数可见），不等同于安装版 Stable/Beta 两个 App 真实 Guest 并发验收。
- B8-I / II 续证：同盘 A/B 官方路径均存在账户覆盖文件，只读 inode mtime 均为 11 月 14 日，未读内容。04:29–04:55（UTC+8）持久日志只见 preauth 退出及一条其他 SSH 事件，无新密码结果或锁定/过期提示。没有可复验新凭据，密码根因及后续 sudo / 图形仍未验收；B8-XII 已关闭、不回归无关主机密钥。
- B8-III / VII 续证：M4 Pro 双独立进程生产服务验证 **7/7**（隔离偏好迁移、pre-scan 历史恢复、同卷改名、字节相同复制盘拒认、写入代数令收据失效）。真实 App 生命周期、外置盘及 Guest 验收仍欠；离线静态门槛夹具 **5/5**，没有可证实的新干净 FX 1.10.1 + 预置可信 Runtime 4 独立盘。
- B8-VIII 续证：真实 Host 内核读数单次采样中位由全量轮询 **3.52 μs** 对比携带等级的事件 **1.90 μs**（一次交错微基准），非整 App CPU、耗电或游戏性能；保留原定时策略与独立五秒网络采样。
- B8-IX 续证：真实总览外壳中 850×780 pt 浅色窄窗的英文等待／中文下载 Debug 夹具已审核，进度留在图形卡片、当前 JE/DX12 保持、导航如实收缩；未测试键盘、VoiceOver 和真实图形切换。
- B8-VIII 本地改进：观察到相同显示镜像路径时不重复发布，每轮仍核对实际物理标记；arm64 Combine 生产片段夹具在 8 次观察中只发布 3 次并逐轮通过，产品守卫 10/10、Debug 编译通过。无实际 App 能耗／重绘量或游戏帧率结论。
- B8-I 下次诊断先用留存证据；确有合适的同盘会话且缺该次启动日志时，可使用 FX 官方本地报告预览（不截图、不填写邮箱、不发送），仅核对当前槽、应用事件与 PAM。当前无新密码证据；不启动镜像只为重复既有采样。
- 12 月 9 日早先的条件发布授权已被最新「暂不推送、打包或发布」覆盖；本轮不改 dev/core、main 或 Stable，不启动 Beta.9。
- B8-I / II 新增同盘只读状态证据：A/B 两槽的 steamos 条目均存在，未见储存的常规锁定标记、强制改密或过期状态；不等于运行中的 PAM 判定，不证明旧密码有效或官方记录有新值。不读出或保存密码材料，未重试。B8-IV 仍未执行。
- B8-I / II / IV / X 最新：涉事盘与已验签 FX 官方回执的当前口令做两槽单候选只读比对，均不匹配（仅保留结果）。同一原生 Beta.8 Core 在另一块已批准物理盘真实通过 FX 1.10.1 SSH/sudo；该盘与涉事盘共用官方 GPT 键，不可不经授权直接转动。涉事盘未启动、未重试、未验收 sudo/图形。Beta arm64 Debug `2026120901` 与双语发布材料已通过本地检查，尚未推送、正式打包或发布；Beta.9 按阶段顺序不启动。


## FXFG independent update checkpoint · dev/dot

User authorized launcher-only architecture and push, no new Beta release. Signed independent feed/compatibility/staging policy and waiting-state Software Update item implemented; production delivery and complete transport/activation/rollback/control lifecycle remain open. Targeted signature rejection and existing performance fixtures/localization passed; reuse Native CI for full build. See existing beta-metalfx-ui handoff. No game/FX/Guest changes.


### BFXFG continuation — Beta.8 transaction/runtime implementation

2026-12-13 · [Compatible Beta deployment](handoff/beta-metalfx-ui.md#beta8-delivery) passed on a temporary SteamOS tree. First signed candidate admission, live acceptance and delivery remain open.

b5ae5e2 CI is user-confirmed passed; prior manifest/localization/compatibility work was reused. Added the independent download/commit/recovery/lease/control paths and focused transaction fixture to existing Native CI. Production loading is closed: owner 9f22328 is only an early contract and the user confirmed no formal key/feed/package. No underlying FXFG edits, game acceptance repetition, VM launch, installed-app mutation or release. This supersedes the earlier list of unimplemented launcher transactions; real package/control acceptance still requires owner delivery. Current evidence and protocol uncertainties stay in the existing beta-metalfx-ui handoff.

Verification closeout: implementation `a24d913`, repository whitespace correction `38d2797`; [Native CI 48852796203](https://github.com/LSJOP/helldivers2-fx-launcher/actions/runs/48852796203) passed affected fixtures and full arm64 Release App/bundle validation. Signing/publication skipped; owner-delivery and real-component acceptance remain open.
