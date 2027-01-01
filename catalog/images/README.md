# FX Launcher MOD 图片资源库 / MOD artwork library

本目录仅维护在线 MOD 清单对应、具有明确授权的真实效果图片及来源记录；不随 Launcher 安装包分发 MOD 文件或第三方素材。图片按需加载。目录状态以 [mods-v1.json](../mods-v1.json) 为准。

## 已核查资源 / Artwork status

2027-01-01 UTC 首次接入真实图片时的目录为 14 项、真实封面 1、缩略图 1、额外预览图 3，均来自同一 MOD 的 GameBanana 官方 CDN（5 个链接，实测共 311,900 B）；实际仓库图片二进制 0（0 B）。第三方原图仅在平台和作者允许展示时引用，不因原页面公开就认定有复用许可。前置组件和无适合效果图的项目继续使用客户端分类图案。

| MOD ID | 功能分类 | 作者与原发布页 | 图片审核状态 |
|---|---|---|---|
| `session` | time | [HD2FX · 原发布](https://github.com/LSJOP/helldivers2-fx-launcher) | 项目原创；目前版本没有已审阅、可公开的真实游戏计时效果图。等待可公开的当前版本截图。 |
| `supplies` | hud | [HD2FX · 原发布](https://github.com/LSJOP/helldivers2-fx-launcher) | 项目原创；目前版本没有已审阅、可公开的真实游戏补给 HUD 效果图。等待可公开的当前版本截图。 |
| `ping` | network | [Fallsa · 原发布](https://www.nexusmods.com/helldivers2/mods/17434) | Fallsa 的文件转载及资源使用受限制；原页面图集未找到适用于外部客户端展示、缓存、裁切或再分发的明确图片许可。 |
| `reminder` | utility | [HD2FX · 原发布](https://github.com/LSJOP/helldivers2-fx-launcher/blob/c4d5686c60cb797eaa0c397707f2d5114eb87ff2/catalog/reminder.lua) | 项目原创；尚无已审阅、可公开的游戏内休息提醒实际触发截图。 |
| `mdl3` | framework | [Zer0TheObserver · 原发布](https://github.com/Zer0TheObserver/MDL3-preview/releases/tag/A8FQ) | 作者 GitHub 发布页；前置加载器，无适合的独立真实效果图，未确认再分发图片许可。 |
| `camo` | weapon | [Code042 · 原发布](https://www.nexusmods.com/helldivers2/mods/19846) | Code042 的文件转载及资源使用受限制；原页面图库没有可确认的外部展示或再分发授权。 |
| `hudkit` | framework | [HD2FX · 原发布](https://github.com/LSJOP/helldivers2-fx-launcher) | 项目原创共享 HUD 绘制前置；没有独立可见效果，保留分类图案。 |
| `hub` | data | [Zer0TheObserver · 原发布](https://github.com/Zer0TheObserver/MDL3-preview/releases/tag/A8FQ) | 与 MDL3 共用作者发布包；数据支持组件无独立可见效果，保留分类图案。 |
| `skaian-stratagem-icons` | hud | [skaianDestiny · 原发布](https://www.nexusmods.com/helldivers2/mods/9356) | skaianDestiny 的文件转载及资源使用受限制；未确认原作者效果图的外部展示或再分发授权。 |
| `helmet-voice-filter-remover` | audio | [FlolfyBat · 原发布](https://www.nexusmods.com/helldivers2/mods/5596) | FlolfyBat 的文件许可不能自动延伸至图库；音效变化无法用静态图片准确展示。 |
| `adaptive-biome-camo-weapons` | weapon | [PseudoAegle · 原发布](https://www.nexusmods.com/helldivers2/mods/19626) | PseudoAegle 原作者页面的文件转载及资源使用受限制；未确认当前主武器效果图的外部展示或再分发授权。 |
| `adaptive-biome-camo-armor-vehicles` | armor | [PseudoAegle · 原发布](https://www.nexusmods.com/helldivers2/mods/20335) | PseudoAegle 原作者独立装甲/载具页面；文件转载及资源使用受限制，未确认其效果图的外部展示或再分发授权。 |
| `jolly-divers` | other | [Garage001 · 原发布](https://www.nexusmods.com/helldivers2/mods/20327) | Garage001 允许署名转载 MOD 文件，不等同于授权图库。作者页面同时含 AI 宣传图和游戏界面图；未确认独立图片许可，不使用宣传图替代真实效果。 |
| `gb-558725` | armor | [ash the medic · 原发布](https://gamebanana.com/mods/558725) | 原作者提交的定制猫耳头盔效果图，原帖公开四张真实预览及 CC BY-NC-ND 4.0 声明；采用原站原图及其官方缩略，不自行转载、转换或裁切。详见下方。 |

来源核对参考：[项目公开验收报告](../../docs/reports/v1.7.0-mod-manager.md)；[Nexus Mods 内容及授权规范](https://help.nexusmods.com/article/28-file-submission-guidelines)。Nexus 的文件级许可不能自动扩展到页面图库。GameBanana 仅在原帖内容真实、官方预览及来源可核实、作者和平台允许展示时引用客户支持的稳定原图链接；不从 MOD 文件授权推定图库可重分发。

## 新图片的目录与规格

- `<mod-id>/thumb.webp`：建议 886 × 172 像素、不超过 150 KB，主体避开卡片左侧分类标签。
- `<mod-id>/cover.webp`：建议 1600 × 900 像素或原始比例，尽量不超过 1 MB。
- `<mod-id>/preview-01.webp`、`preview-02.webp`：保留真实画幅，按内容去重，建议不超过 10 张。

仅允许静态 WebP、JPEG、PNG。单图硬上限 8 MiB，每边不超过 8192 像素，总像素不超过 3200 万。禁止拉伸、过度裁切、叠加主题滤镜、去除水印、虚构效果、替用其它 MOD 画面。转换和裁切同样需要确认许可。

托管文件对应完整 Raw HTTPS 地址：

`https://raw.githubusercontent.com/LSJOP/helldivers2-fx-launcher/refs/heads/dev/dot/catalog/images/<mod-id>/<file>`

先验证匿名 HTTP 200、无登录跳转、无访问限制、Content-Type 为 image/webp、image/jpeg 或 image/png，并验证真实解码，再更新清单。仅获外部展示许可时使用作者认可、客户端支持的稳定 HTTPS 原图地址，不复制至仓库。不得用 `application/octet-stream`、blob HTML、相对路径、临时签名链接、查询参数或 URL 片段替代有效图片地址。

## 许可证及来源记录

每一张实际接入的图片都应在此记录新增资料（仅记录可公开来源及许可证据）：

| MOD ID | 仓库相对路径或获准原图 URL | 原作者与原发布页 | 原图 URL | 允许展示/缓存/再分发/转码/裁切的许可证或明确授权链接、适用条件与核查日期（UTC） | 文件 SHA-256 | 尺寸/字节 |
|---|---|---|---|---|---|---|
| `gb-558725` | [主封面 (API `_sFile`)](https://images.gamebanana.com/img/ss/mods/67474f84c20fb.jpg) | [ash the medic · chaos diver e girl](https://gamebanana.com/mods/558725) | [CDN 原始地址](https://images.gamebanana.com/img/ss/mods/67474f84c20fb.jpg) | [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/)；非商业、不修改，保留署名；[原帖许可](https://gamebanana.com/mods/license/558725)、[官方嵌入入口](https://gamebanana.com/mods/embeddables/558725)，2027-01-01 UTC。 | `9d2bb315eabbd362adfaed2441ccae8c40f2b783dd0db5a2286d28c0842251ba` | 555 × 707 / 72402 B |
| `gb-558725` | [平台缩略 (API `_sFile530`)](https://images.gamebanana.com/img/ss/mods/530-90_67474f84c20fb.jpg) | [ash the medic · chaos diver e girl](https://gamebanana.com/mods/558725) | [CDN 原始地址](https://images.gamebanana.com/img/ss/mods/530-90_67474f84c20fb.jpg) | [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/)；非商业、不修改，保留署名；[原帖许可](https://gamebanana.com/mods/license/558725)、[官方嵌入入口](https://gamebanana.com/mods/embeddables/558725)，2027-01-01 UTC。 | `0cd64c92c05d14fffb02676a750a8307cd99680180ff8be4ea83fac9b3fdafa5` | 530 × 675 / 61843 B |
| `gb-558725` | [预览 1](https://images.gamebanana.com/img/ss/mods/67474f883abe7.jpg) | [ash the medic · chaos diver e girl](https://gamebanana.com/mods/558725) | [CDN 原始地址](https://images.gamebanana.com/img/ss/mods/67474f883abe7.jpg) | [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/)；非商业、不修改，保留署名；[原帖许可](https://gamebanana.com/mods/license/558725)、[官方嵌入入口](https://gamebanana.com/mods/embeddables/558725)，2027-01-01 UTC。 | `be79b79ccc3e94f58fdba096afdeb86e79ff1d45695fa01827a53aabb011ffe8` | 1003 × 501 / 72365 B |
| `gb-558725` | [预览 2](https://images.gamebanana.com/img/ss/mods/67474f961f430.jpg) | [ash the medic · chaos diver e girl](https://gamebanana.com/mods/558725) | [CDN 原始地址](https://images.gamebanana.com/img/ss/mods/67474f961f430.jpg) | [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/)；非商业、不修改，保留署名；[原帖许可](https://gamebanana.com/mods/license/558725)、[官方嵌入入口](https://gamebanana.com/mods/embeddables/558725)，2027-01-01 UTC。 | `60de4e97ef0ed89017944c0ba2d6a3a44696ae4ee2c9766ba588e467b17b4ad9` | 514 × 515 / 47927 B |
| `gb-558725` | [预览 3](https://images.gamebanana.com/img/ss/mods/6760daacd3a21.jpg) | [ash the medic · chaos diver e girl](https://gamebanana.com/mods/558725) | [CDN 原始地址](https://images.gamebanana.com/img/ss/mods/6760daacd3a21.jpg) | [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/)；非商业、不修改，保留署名；[原帖许可](https://gamebanana.com/mods/license/558725)、[官方嵌入入口](https://gamebanana.com/mods/embeddables/558725)，2027-01-01 UTC。 | `ce25cf1849a33ae8a0a16da6be4ee38e668bfd6534d2b2ab6123aca2bd69cabf` | 612 × 621 / 57363 B |

### GameBanana 原图展示依据：`gb-558725`

- 作者及来源：[`ash the medic`](https://gamebanana.com/members/4002068)（原帖标注 Creator / commissioner），作品 [chaos diver e girl](https://gamebanana.com/mods/558725)，官方下载页由站点提供；MOD 版本 2，当前游戏构建未实测。原帖标注无外部移植，未列出额外运行时依赖。MOD 文件的转载需另行许可；本目录不下载、提供或转载其文件。
- [GameBanana 服务条款](https://gamebanana.com/wikis/334) 第 3 节规定提交内容的展示、分发授权给平台，第 4 节要求尊重版权。[官方 API](https://api.gamebanana.com/) 提供面向应用开发者的公开数据，[官方嵌入入口](https://gamebanana.com/mods/embeddables/558725) 允许原帖预览的外部展示。API `_aPreviewMedia._aImages` 中四张 `screenshot` 对应原帖图库，缩略图为平台自己的 `_sFile530` 尺寸，原帖 [CC BY-NC-ND 4.0](https://creativecommons.org/licenses/by-nc-nd/4.0/) 允许保持原样的非商业展示并署名。仅按需引用这些官方 HTTPS 原图，保留作者、原帖入口及许可声明；不上传、不转换、不自行生成缩略、不移水印，不用于商业传播。本条目录明确给出原图 URL；不强行覆盖客户端平台许可识别，不设置 `usePlatformImages: true`。
- 本次云侧匿名 HTTP 请求逐项返回 200，image/jpeg，无重定向；五个文件全部解码，均为静态单帧并符合客户端的边长、像素、字节及 URL 规则。表中的尺寸和 SHA-256 为实测网络原始字节，不是 MOD 安装包。原平台实时下载量独立由客户端读取，不在目录伪造计数。已发布 v1.8.0 可读直接 URL 和共享版本，v1.8.1 还支持独立版本及识别同源平台许可。当前变更未在用户 Mac 上运行验证。

没有合适图片或授权不明，保持图片字段为空。不创建图片占位符。发现临时网络错误时保留之前有效资源。

图片变更时按图片摘要更新对应独立版本（`thumbnailVersion`、`coverVersion`、`previewVersions`），同步共享 `imageVersion` 和 `imageUpdatedAt`，再更新目录顶层 `updatedAt`。预览版本数量、顺序与 `previewImages` 一致；版本字段采用 1–80 B 字符串，时间统一 UTC ISO 8601 秒级格式。无实际变化不修改时间戳或提交文件。维护图片不能更改 MOD 版本、包摘要、下载链接、依赖、安装与兼容验证记录。

## 装备与本地匹配资料（2027-01-01 UTC）

本次在线条目仍为 14 项、10 个功能分类。仅新增展示与内容匹配元数据；原条目 ID、顺序、原作者、来源、版本、依赖、下载地址、包大小、包摘要、Build、兼容性、历史实测、图片字段均不变。原作者页面声明的被替换装备仅作搜索和可能冲突参考，不能取代实际资源匹配。部署指纹按真实导入成员计算，含零字节配套文件及重复摘要，不含说明、图片、作者清单、工具或安装程序。版本和包原始身份不匹配时不得复用指纹。

| MOD id / 版本 | 装备证据及范围 | `fileSHA256` 项数 / `contentSHA256` | 依据与限制 |
|---|---|---|---|
| `session` / 1.1.0 | 无可靠单件装备映射，留空 | 3 / `b6679961eecb78cc7e8770f70819cdb3d6523a3bbb94cba6f6bd4a18dd817806` | 已发布 v1.8.0 与开发 v1.8.1 内置固定成员表逐项一致，并匹配该版本原包 SHA / 作者 / 来源 / 依赖；历史 7 项真实导入门禁已通过。本轮使用固定表，不声称重新取得该 ZIP。 |
| `supplies` / 1.1.0 | 无可靠单件装备映射，留空 | 3 / `afc4edff10373733f3e23b67930f2dfaca8709bb0a658315681c1f0ecac2a11f` | 已发布 v1.8.0 与开发 v1.8.1 内置固定成员表逐项一致，并匹配该版本原包 SHA / 作者 / 来源 / 依赖；历史 7 项真实导入门禁已通过。本轮使用固定表，不声称重新取得该 ZIP。 |
| `ping` / 0.1.3 | 无可靠单件装备映射，留空 | 3 / `24d180a94e1055f14048042e8e61f3e2e571302ce416f8ed88b5c2bbea0a5ded` | 已发布 v1.8.0 与开发 v1.8.1 内置固定成员表逐项一致，并匹配该版本原包 SHA / 作者 / 来源 / 依赖；历史 7 项真实导入门禁已通过。本轮使用固定表，不声称重新取得该 ZIP。 |
| `reminder` / 1.0.0 | 无可靠单件装备映射，留空 | 3 / `a2f09eb89964ffcf50d30efb3a6518aeadef003fdbeb438b02e3abe34b7760ee` | 本次读取原始固定 ZIP（2,293 B），原包 SHA 与旧目录一致，3 成员实测完全吻合；原作者 manifest 的 Name/Author/ModVersion/GUID 匹配。 |
| `mdl3` / 3.6.0-dev.1 | 无可靠单件装备映射，留空 | 2 / `d1303793898fc9847c27af32655cec52759c3f1cccccc1639864d88f7897097c` | 本次匿名读取作者 A8FQ 原 ZIP（15,976,602 B、原包 SHA 与目录一致）；与正式及开发内置清单逐个部署成员和字节数比对。取各自独立部署选项，非整包全部内容。未给共享 GUID 强行分配两个身份。 |
| `camo` / 2 | 32/89（部分，见下文） | — | 原作者 v2 描述及分组原装备列表；没有可确认的单一选项原 ZIP，不能生成指纹或资源键。 |
| `hudkit` / 1.0.0 | 无可靠单件装备映射，留空 | 3 / `2c8cf19623eb4f694bdefba19e5f22538f3624cc5bd717d4c02ed3d8ef63da0d` | 已发布 v1.8.0 与开发 v1.8.1 内置固定成员表逐项一致，并匹配该版本原包 SHA / 作者 / 来源 / 依赖；历史 7 项真实导入门禁已通过。本轮使用固定表，不声称重新取得该 ZIP。 |
| `hub` / 0.7.5 | 无可靠单件装备映射，留空 | 3 / `10c65307350a58442c183d78eb93769d0843bff0e45941a032c3cf61369e8abf` | 本次匿名读取作者 A8FQ 原 ZIP（15,976,602 B、原包 SHA 与目录一致）；与正式及开发内置清单逐个部署成员和字节数比对。取各自独立部署选项，非整包全部内容。未给共享 GUID 强行分配两个身份。 |
| `skaian-stratagem-icons` / 10.0 | 无可靠单件装备映射，留空 | — | 作者 v10.0 为战略配备 HUD 图标重绘，不是实际装备外观替换；没有取得原 ZIP，暂不写装备、指纹或资源键。 |
| `helmet-voice-filter-remover` / 1.6 | 无可靠单件装备映射，留空 | — | 原作者说明为声音滤镜效果，未确认该精确版本的真实部署音频资源或装备，不填。 |
| `adaptive-biome-camo-weapons` / 1.1 | 无可靠单件装备映射，留空 | — | 作者 v1.1 文件页明确替换 Forest Camo，但未列可确认的个别原武器型号；没有取得原 ZIP，不写泛化装备或资源键。 |
| `adaptive-biome-camo-armor-vehicles` / 1.0 | 17 项（8 套装甲、9 辆载具） | — | 作者 v1.0 明列装甲及载具；无合法已取得的同版本部署包，不填内容指纹、资源键。 |
| `jolly-divers` / 1.0.0 | 无可靠单件装备映射，留空 | — | 文本资源，无明确单件装备及可核对的同版本部署文件，暂不填。 |
| `gb-558725` / 2 | 原帖仅说明定制头盔，原被替换型号未知；5 个资源键仅条目级。 | 3 / `db31f70b2ad95424041805b78811abe9281bc8fea6ed0b8b4b6dceae62bede3a` | Codex 已有官方原包下载校验、实际 Swift 导入及隔离安装扫描证据，3 部署成员、5 个资源键；仅文件匹配，游戏兼容性仍未实测。 |

**可核对资料**

- 固定版本成员与历史门禁：正式 [v1.8.0 内置 ModCatalog](https://github.com/LSJOP/helldivers2-fx-launcher/blob/v1.8.0/native-app/Resources/mod-catalog.json) 和 [研发验收](https://github.com/LSJOP/helldivers2-fx-launcher/blob/v1.8.0/docs/reports/v1.7.0-mod-manager.md)。最新 v1.8.1 研发中的固定成员表与正式版相同。四项未重新下载的原包（ping、session、supplies、hudkit）使用既有实际验收及两版本固定成员清单，不伪称本轮解包。
- [W.C.S. Reborn / Code042 原作者 v2](https://www.nexusmods.com/helldivers2/mods/19846?tab=description)：作者发布页列出 89 件游戏原装备，多种文件/迷彩选项。受每条 32 对象限制，按作者分组选择 8 主武器、8 副武器、4 近战、8 背包、4 支援武器；不是完整清单，不推断未列项不支持。不绑定文件或资源键。名称与型号使用作者列出的值；不复制作者 MOD 文件。
- [Adaptive Biome Camo - Some Armor and Vehicles / PseudoAegle v1.0](https://www.nexusmods.com/helldivers2/mods/20335)：原作者明确 8 套装甲、4 机甲、3 FRV、2 坦克的标准涂装。作者页面 Maelstorm 拼写按[游戏官方 TD-110 Maelstrom 和 M-104 Incinerator FRV 名称](https://arrowhead.zendesk.com/hc/en-us/articles/29563053705500-I-didn-t-get-a-campaign-reward)校正。其余车型不猜编号。
- [Adaptive Biome Camo - Primary Weapons v1.1 文件页](https://www.nexusmods.com/helldivers2/mods/19626?tab=files)：原版涂装 Forest Camo 为 v1.1 附件明确替换项，未明确逐件主武器，不将用于启发的 SS-33 装甲写为装备目标；未改变现有简介或版本。
- [gb-558725 原发布页](https://gamebanana.com/mods/558725)：Codex v1.8.1 已保存的实际公共下载校验（研发记录 public-download / VerifyPublicPin）确认原 ZIP 9,838,535 B，SHA-256 `4396f904979b72b8576d84808eeb603a17a5850846dd80b4aad3bb7415c2c965`；与平台原 MD5 `2afc14fb296170245bd47160c776139c`匹配。实际导入包的 3 部署成员为主补丁 33,696 B、GPU 29,016,544 B、空 stream 0 B，隔离安装扫描的文件摘要和 5 个资源类型/ID 键一致；合成摘要为 `db31f70b2ad95424041805b78811abe9281bc8fea6ed0b8b4b6dceae62bede3a`。本轮原下载接口返回 403，不绕过限制；复用同版本现有已校验 Codex 证据。该 SHA 是审核资料，旧清单安装字段 `sha256: null` 及 `downloadURL: null` 不改动；不因此标为已实测游戏兼容，且不猜原头盔型号。
- 原作者 [FX Break Reminder 固定 ZIP](https://raw.githubusercontent.com/LSJOP/helldivers2-fx-launcher/c4d5686c60cb797eaa0c397707f2d5114eb87ff2/catalog/reminder-1.0.0.zip) 的 `manifest.json` 确认原作者 HD2FX / 1.0.0 / FX Break Reminder 对应 GUID `312e1601-9c52-5c42-8978-352565f862fd`。

本次重验已有五个 GameBanana JPEG 原图均为匿名 HTTP 200、无重定向、有效静态解码、对应独立 SHA-256 完全一致；计 311,900 B（仓库图片二进制仍 0 B）。图片许可及URL/时间戳均不改，现有 13 个无图条目的素材/授权缺口仍按上表保留。未收录无可靠当前版本、授权或第三方权利不清的新资源。

## 在线目录扩充第 1 批（2027-01-01 UTC）

新增 5 个独立原作者发布条目：14 → 19。既有项目及图片许可全部保留；新增资源为近期发布的纯外观项目，保持当前游戏兼容性未实测，原发布页按需手动下载。Nexus 页面的文件许可不等于图库外部展示许可；无可信授权、无稳定实图时保留分类图案，不镜像 MOD 文件、图片或素材。

| ID / 功能分类 / 版本 | 作者、原发布及版本依据 | 原装备依据 / 图片缺口 |
|---|---|---|
| nexus-20063 / armor / 2 | [Code042 · Ironclad Democracy - 20 Colors](https://www.nexusmods.com/helldivers2/mods/20063)（2026-12-22，站内公开版本与扫描状态） | 原文明确 BFM-16、BFM-220、BFM-77 装甲与头盔、三条披风。文件转载及资产使用受限，未有独立截图外链授权。 |
| nexus-19860 / armor / 2 | [Code042 · Dune recolor](https://www.nexusmods.com/helldivers2/mods/19860?tab=description)（2026-12-17，站内公开版本与扫描状态） | 作者明确 PS-26 和 PS-01 装甲/头盔与两条披风，来源为原版游戏已发布联动装备配色，不是外部 IP 模型搬运。图片授权未明。 |
| nexus-19517 / weapon / 1.1 | [PseudoAegle · AR-107](https://www.nexusmods.com/helldivers2/mods/19517?tab=files)（2026-12-10，最新公开主文件版本 1.1，原作者说明仅模型变化） | 原装备 AR-2 Coyote；文件转载/资产使用受限，未核实图库外部展示许可。 |
| nexus-19783 / visual / 1 | [Code042 · Mercdivers PMC Stone Burner](https://www.nexusmods.com/helldivers2/mods/19783?tab=description)（2026-12-16，站内公开版本和扫描状态） | BOM-30 箱体外观变化；不是其它爆炸视觉效果 MOD。图片授权未明。 |
| nexus-19896 / visual / 1.0 | [PseudoAegle · BOM-30 Stone Burner Explosion Recolored](https://www.nexusmods.com/helldivers2/mods/19896)（2026-12-18，站内公开版本和扫描状态） | BOM-30 爆炸配色；独立于箱体外观 MOD。作者明确不改变数值或作用范围。图片授权未明。 |

以上五项使用此前核实的作者主页（Code042、PseudoAegle），作者源中可核对装备名的已填写，未获取当前版本完整原 ZIP，故不写包大小、下载直链、文件 SHA 或资源键、不声称实机兼容。AR-107 Legacy 同作者同原武器的近似变体暂不重复收录；尚未完成平台扫描或下载未开放的 Mercdivers 载具涂装不收录。Nexus 目前原作者页面通过公开索引核实，未尝试绕过授权或扫描限制。

## 在线目录扩充第 2 批（2027-01-01 UTC）

新增 14 个独立原始发布条目：19 → 33。旧 ID、安装与兼容性资料逐项保留。新条目兼容未实测，获准有效原图以外不搬图，不把外部工具冒充可直接安装的游戏补丁。

| ID / 功能分类 / 版本 | 作者、原始发布页 | 审核依据与缺口 |
|---|---|---|
| nexus-11239 / armor / 1.1 | [B-01 Tactical Uniformity Project - Helmet Overhaul](https://www.nexusmods.com/helldivers2/mods/11239) · [Strelitzia and Plain Furniture](https://www.nexusmods.com/users/102165173) | 近期 1.1 正式原帖和发布者主页已核查；作者提及配套装甲为推荐而非运行前置。未核实逐件原头盔型号、包/图权限，留空。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-4580 / armor / 2.3 | [Helldiverized Armor Archive](https://www.nexusmods.com/helldivers2/mods/4580) · [HOWLER-1](https://www.nexusmods.com/users/189617007) | 官方近期 v2.3；Arsenal 是作者要求的桌面导入工具而非游戏运行组件，本目录不保证 FX 安装。缺逐件对象/包和图库授权。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-5565 / armor / 2.3 | [Helldiverized Cape Archive](https://www.nexusmods.com/helldivers2/mods/5565) · [HOWLER-1](https://www.nexusmods.com/users/189617007) | 近期 v2.3；与同作者装甲合集作用对象不同，不重复。桌面管理器仅导入流程；未获包/图授权。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-20049 / armor / 1.0.0 | [Decorated Hero - Five Commemorative Capes](https://www.nexusmods.com/helldivers2/mods/20049) · [digitalKaizer](https://www.nexusmods.com/users/32798390) | 正式 1.0.0 原作者原创主题外观；未核实逐个原披风名，不猜。宣传有 AI media 标记，不把宣传图当实际效果图、不搬图。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-13724 / armor / 1.9 | [Jack's Custom Cape Remover - JCCR (December Update)](https://www.nexusmods.com/helldivers2/mods/13724) · [JackR5](https://www.nexusmods.com/users/112096108) | 原作者近期 December Update 1.9；仅本地外观。未取得单套部署原件及独立图许可。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-20400 / visual / 1.1 | [Motor Pool - Vehicle Liveries](https://www.nexusmods.com/helldivers2/mods/20400) · [PseudoAegle](https://www.nexusmods.com/users/264429559) | 原作者公开描述及附件页证实是原创静态载具配色，区别于动态生物群系迷彩；官方匿名 Nexus GraphQL 最新发布 v1.1（旧索引 v1.0），多附件故不猜包大小或指纹，不搬图。 |
| nexus-20491 / 已撤出 | 原条目撤出，不使用附件链接 | 官方 Nexus 文件接口深度核查：源码附件80304 VERIFIED，但另一个主分类演示附件80069（Kessoku Band demo）处于 QUARANTINED。本轮撤出目录且不引导下载隔离附件、不回收旧ID；实际纯浏览器工具另候独立安全来源核验。 |
| nexus-20331 / visual / 1 | [Supply Pack Appearance Mod](https://www.nexusmods.com/helldivers2/mods/20331) · [mlains2](https://www.nexusmods.com/users/240145364) | 近期公开作者说明与扫描状态核实；Nexus 官方匿名 GraphQL userByName 返回作者 memberId 240145364。原装备由原作者指出；没有实际部署包或图库外部展示许可。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-19662 / audio / 1.1 | [WAR TAPES - A Cinematic Reverb Audio Mix](https://www.nexusmods.com/helldivers2/mods/19662) · [VAXIStaa](https://www.nexusmods.com/users/2616663) | 近期 v1.1 原作者公开页与账号核实，原游戏录音重混而非外部受保护录音；纯声音体验。不放音乐、不下载/镜像受限素材，兼容未实测。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-9747 / audio / 1.3.9 | [Better Feedback Sounds](https://www.nexusmods.com/helldivers2/mods/9747) · [SoaringSimurgh](https://www.nexusmods.com/users/240314507) | v1.3.9 近期更新、修复原拾取声音，原作者页确认；只调整旧提示反馈音量，不提供隐藏数据。原资源键未验证，图不适用。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-5887 / hud / 8.0.0 | [WASD Stratagem and Terminal Icons](https://www.nexusmods.com/helldivers2/mods/5887) · [notacaine](https://www.nexusmods.com/users/186691095) | 当前游戏大更新后的 v8.0.0 原作者文件页/用户页核对；仅替换已有方向键图标，与实际按键/自动输入无关。无可靠原包数据或图片展示授权，不写直链或地图/装备键。 官方匿名 Nexus GraphQL v2 已核对 published 状态、精确作者ID及版本和UTC时间。 |
| nexus-20512 / weapon / 1 | [Ceremonial AR-23L Liberator Legacy](https://www.nexusmods.com/helldivers2/mods/20512) · [ECyberboi](https://www.nexusmods.com/profile/ECyberboi) | 原作者近期正式发布和作者主页核对；刺刀外观而非新增玩法。未确认包或图片展示授权。 |
| nexus-10741 / armor / 3.5.2 | [Helldivers II SR-64 Cinderblock Helmet Rework](https://www.nexusmods.com/helldivers2/mods/10741) · [Actius2](https://www.nexusmods.com/profile/Actius2) | 3.5.2 更新后原帖与作者主页核对，原头盔明确、无装备键；图许可未明。 |
| nexus-19490 / armor / 1 | [ChaosDrivers - Helldrivers Armor Overhaul](https://www.nexusmods.com/helldivers2/mods/19490) · [Dragoness573](https://www.nexusmods.com/profile/Dragoness573) | 当日更新 v1、原作者/原帖核对，原装备明确。不重复纳入同作者相同主题近似色变，未取得布料/纹理资源键与图库授权。 |

公开 Nexus GraphQL 对 11 项进行当前正式状态、原作者 ID、版本与 UTC 时间交叉核对，3 项此前通过公开原帖及实际作者主页核对。新增的披风、头盔、装甲、武器、载具、音效、现有方向键图标来自不同发布条目；Cape Studio 是一个跨平台浏览器制作工具，GitHub/Nexus 同项目仅保留一个参考条目。无授权实图则维持分类图案。Nexus 用户主页均为核实的实际发布帐号。旧版本或未查明依赖、增强敌情/瞄准、版权不明的资源暂不收录。

## 在线目录扩充第 3 批（2027-01-01 UTC）

新增 15 个独立原始发布条目：33 → 47。旧 ID、安装与兼容性资料逐项保留。新条目兼容未实测，获准有效原图以外不搬图，不把外部工具冒充可直接安装的游戏补丁。

| ID / 功能分类 / 版本 | 作者、原始发布页 | 审核依据与缺口 |
|---|---|---|
| nexus-19967 / visual / 0.6.1 | [HMMWV (Humvee) Series - FRV Replacer](https://www.nexusmods.com/helldivers2/mods/19967) · [ATUI1](https://www.nexusmods.com/users/233911683) | 官方匿名 API published、v0.6.1 及作者原帖明确原对象；原创模型，未用游戏外搬运资源，没取得本版完整原包或获准图库。与同原载具模型/材质修改可能冲突。 官方文件接口 M102 v0.6.1 与 M103 v0.5 的两个主分类文件均为VERIFIED，保持作品不拆分、不写单一包大小。 |
| nexus-20406 / visual / 1 | [Holster Offset](https://www.nexusmods.com/helldivers2/mods/20406) · [HetM86](https://www.nexusmods.com/users/72860358) | 官方 API published v1/作者ID，公开源安全扫描及近期玩家正常游戏使用反馈；不保证实测，未取包或获准图片。 官方文件接口主附件扫描 VERIFIED；项目版本1与附件文件版本4/名称V1.2不同，保留正式项目版本并不冒称对应单一包校验。 |
| nexus-20345 / armor / 1 | [B-02 Hellrider Armor](https://www.nexusmods.com/helldivers2/mods/20345) · [JRR96](https://www.nexusmods.com/users/46123512) | 作者公开说明原创设计及安全扫描，官方当前 v1，原装甲和头盔明确。两个附件是同一完整 MOD，不拆计数，不猜整包大小。 官方文件接口79548/79549/79809/79943均为VERIFIED。 |
| nexus-20360 / visual / 1 | [Hip Gear Offset](https://www.nexusmods.com/helldivers2/mods/20360) · [HetM86](https://www.nexusmods.com/users/72860358) | 原帖明确仅外观，官方 v1/无运行前置；与枪套位置修改不同。隐藏样本容器可能不易辨认，注明默认方案；不承诺 FX 安装。 |
| nexus-20012 / armor / 2.6 | [Stone-Wrought Corps](https://www.nexusmods.com/helldivers2/mods/20012) · [Venom2953](https://www.nexusmods.com/users/223010538) | 官方匿名 API 确认最新 2.6（搜索旧摘要1/2.4及旧日志2.5不回写），原作者描述为配色，确切单件清单未明不猜。 官方文件接口主附件 80128 v2.6 为 VERIFIED，精确 12,495,608 B，未下载字节因此 SHA 及资源键留空。 |
| nexus-19726 / hud / 1 | [Xbox Button Prompts for DualSens](https://www.nexusmods.com/helldivers2/mods/19726) · [Chen](https://www.nexusmods.com/users/242131571) | 公开官方 v1、页面说明贴图替换，当前 FX DualSense 功能未实测；不使用原站图库。 |
| nexus-7310 / audio / 1 | [Silent Officers and More](https://www.nexusmods.com/helldivers2/mods/7310) · [MrGhostsWildRide](https://www.nexusmods.com/users/77584863) | 官方发布更新在 12-08，作者提及 Arsenal 个性化选项，不是专门运行前置。不搬运音频与图片；无新增战术提示。 |
| nexus-20003 / hud / 1 | [Colorblind Mini-Map and Drop Map](https://www.nexusmods.com/helldivers2/mods/20003) · [ewok69em](https://www.nexusmods.com/users/27699440) | 官方当前 mod 版本1（作者正文旧变更称1.5），原界面配色替换，无新增探测或隐藏敌情。原帖及作者ID核对。 |
| nexus-15529 / hud / 3 | [Hide Kill Counter](https://www.nexusmods.com/helldivers2/mods/15529) · [MSFMiller](https://www.nexusmods.com/users/32721345) | 官方 published 最新v3，既有HUD元素显示调整；无包直链/图库授权。 |
| nexus-19095 / hud / 4.1 | [Quieter Completion Text](https://www.nexusmods.com/helldivers2/mods/19095) · [SirJose501](https://www.nexusmods.com/users/57540906) | 作者公开说明适配 8.0.1；仅任务完成HUD文本变体，不修改玩法、环境遮挡或新增情报。FX未实测。 |
| nexus-14527 / hud / 2 | [Fancy Titles](https://www.nexusmods.com/helldivers2/mods/14527) · [contemporaryy](https://www.nexusmods.com/users/218868993) | 官方 v2、作者原文为现有称号文字和图标表现，不改变等级或解锁。 |
| nexus-19955 / hud / 1 | [Arabic Translation for Helldivers 2](https://www.nexusmods.com/helldivers2/mods/19955) · [ORX35](https://www.nexusmods.com/users/296547681) | 公开 v1、作者主页、无新增信息仅本地化，不再分发字体/文本文件。 |
| nexus-15234 / audio / 2.0 | [SEAF Radio Voice Effect](https://www.nexusmods.com/helldivers2/mods/15234) · [CRONOGEO](https://www.nexusmods.com/users/17672429) | 公开 v2.0 作者原描述为原声滤镜、无外部音乐引用；未取原包，未验证资源键/图库授权。 |
| nexus-4254 / audio / 1.0 | [Talon Shot enhanced](https://www.nexusmods.com/helldivers2/mods/4254) · [Aviator161](https://www.nexusmods.com/users/4349427) | 原帖明确仅现有射击声编辑、无新增感知提示；公开当前v1.0。具体音频资源键/文件SHA未获。 |
| nexus-20222 / audio / 1 | [no gas cough](https://www.nexusmods.com/helldivers2/mods/20222) · [crowni8ght12](https://www.nexusmods.com/users/255376285) | 公开作者原帖、官方published v1；对游戏原有角色音频做静音，不搬运外部素材、不添加战场信息。 |

全部新条目采用近期作者原帖与官方 Nexus 匿名 GraphQL published 状态/精确时间/作者ID；有条件的候选还经官方文件扫描状态与精确字节核查。旧版兼容未知、改变载具载荷、预测弹道、额外敌情/探测、未经证明的他作资源或扫描隔离项目不加入。原作者标明单纯界面表现或已有地图信息配色的资源经单独核对，无新战斗信息，暂不设精选。

已撤出新条目（安全与有效性变更；不回收ID）：
- nexus-20491：官方 Nexus 文件接口深度核查：源码附件80304 VERIFIED，但另一个主分类演示附件80069（Kessoku Band demo）处于 QUARANTINED。本轮撤出目录且不引导下载隔离附件、不回收旧ID；实际纯浏览器工具另候独立安全来源核验。

官方元数据复核校正（只调整本次扩充中的新条目，不改变既有14项、安装或兼容记录）：
- nexus-19517：官方匿名 API 最新 v2.0（已取代先前网页索引 v1.1），主文件80233扫描VERIFIED、精确100,941,957 B；保持原作者页入口、SHA空值及兼容未实测。
- nexus-20063：通过官方API核对原版本/UTC秒级时间，原包与兼容策略不动。
- nexus-19860：通过官方API核对v2及UTC秒级时间。
- nexus-19783：通过官方API核对v1及UTC秒级时间。
- nexus-19896：通过官方API核对v1.0及UTC秒级时间。
- nexus-20512：官方API核对原作者数字ID及UTC秒级时间。
- nexus-10741：官方API核对原作者数字ID及UTC秒级时间。
- nexus-19490：官方API核对原作者数字ID及UTC秒级时间。

## 在线目录扩充第 4 批（2027-01-01 UTC）

新增 15 个独立原始发布条目：47 → 62。旧 ID、安装与兼容性资料逐项保留。新条目兼容未实测，获准有效原图以外不搬图，不把外部工具冒充可直接安装的游戏补丁。

| ID / 功能分类 / 版本 | 作者、原始发布页 | 审核依据与缺口 |
|---|---|---|
| nexus-13031 / weapon / 1.6.0 | [Laser Weapon Replacer AIO](https://www.nexusmods.com/helldivers2/mods/13031) · [Dunlop](https://www.nexusmods.com/users/54012147) | 官方匿名 API published、主附件76040/VERIFIED、183,798,013B；作者使用游戏原有模型组件拼制，原帖明确外观范围。未下载原包、不添直链/哈希。 |
| nexus-12937 / weapon / 1.3.0 | [Plasma Weapon Replacer AIO](https://www.nexusmods.com/helldivers2/mods/12937) · [Dunlop](https://www.nexusmods.com/users/54012147) | 正式 API published 主76041/VERIFIED、162,293,050B，原作者配套素材署名与许可，独立于激光组合；缺原包实取及图许可。 |
| nexus-19706 / weapon / 1.00 | [MG-73 Cutlass Edge - MG-43 Machine Gun Replacer](https://www.nexusmods.com/helldivers2/mods/19706) · [TrulyTurdmanJones](https://www.nexusmods.com/users/19609164) | 官方 published，原作者明确自制建模贴图，仅原始资源链接；暂不写图、原包 SHA、单包大小。 官方当前主附件 77378 VERIFIED，精确72,425,481 B，未获取原包字节所以不写SHA。 |
| nexus-9269 / weapon / 1 | [Slim n' long weapons](https://www.nexusmods.com/helldivers2/mods/9269) · [SPAI](https://www.nexusmods.com/users/79365558) | 公开API近期更新、作者原帖为游戏原网格外形调整，不新增数值或功能；未核实全量逐件目标及部署指纹、图库。 官方主78008 VERIFIED（附件版本3与项目版1有差别，留空大小/校验）。 |
| nexus-19164 / weapon / 1.44 | [Liberator Non-Bullpup](https://www.nexusmods.com/helldivers2/mods/19164) · [randomizer3](https://www.nexusmods.com/users/6982518) | 官方匿名 API published，原作者明确仅视觉网格且保留原声和数据，不与覆盖同一模型的组合同时装；无具体归属键/包。 官方当前主附件 76180 VERIFIED，精确34,441,658 B，未获取原包字节所以不写SHA。 |
| nexus-20134 / weapon / 1 | [CQC-63 Crysknife Sheath Fixed](https://www.nexusmods.com/helldivers2/mods/20134) · [endeavourxj](https://www.nexusmods.com/users/76998168) | 官方公开版本、作者自制皮革贴图，不搬入外部游戏资产，图库未授权。 官方 4K/2K 两款附件78786/78787均VERIFIED；不重复计数或混填单一大小。 |
| nexus-20182 / weapon / 1 | [Gilded Guns](https://www.nexusmods.com/helldivers2/mods/20182) · [Xzoteus](https://www.nexusmods.com/users/301655247) | 官方 API published近期原创涂装，未明确具体全部装备，保持原装备字段空、未取包或获准图。 官方当前主附件 78991 VERIFIED，精确44,204,377 B，未获取原包字节所以不写SHA。 |
| nexus-19369 / visual / 1.0.0 | [SEAF B-2 Supply Pack over B-1 Supply Pack (LUTs)](https://www.nexusmods.com/helldivers2/mods/19369) · [Limit1997](https://www.nexusmods.com/users/24987014) | 作者明确适配12月8日游戏8.0.0、原版背包进度视觉不新增容量。官方主75636 VERIFIED/49,352,880B，未实取。 |
| nexus-19736 / armor / 1.1 | [Super Earth EMS](https://www.nexusmods.com/helldivers2/mods/19736) · [MrMorganator](https://www.nexusmods.com/users/178029648) | 官方 API published主77349与77350均VERIFIED，同作品两附件不拆计数。作者明示外观救援涂装，无医疗数值增益。 |
| nexus-11254 / visual / 1.0 | [Jump Pack Thrusters Swap (VFX)](https://www.nexusmods.com/helldivers2/mods/11254) · [WolfNyan](https://www.nexusmods.com/users/111401813) | 官方近期更新、主80337 VERIFIED/98,136B；投稿者 Ka1ser0 非原作者，原帖链接及官方 userByName 确认 WolfNyan。无新战场信息。 |
| nexus-19606 / armor / 1 | [Chaosdiver 'Star-22'](https://www.nexusmods.com/helldivers2/mods/19606) · [Derpenscruben](https://www.nexusmods.com/users/9360689) | 公开官方发布状态与明确原装备，目标不同于先前混沌黑红银KDM改色；不搬图或把变体拆项。 官方当前主附件 76831 VERIFIED，精确3,534,059 B，未获取原包字节所以不写SHA。 |
| nexus-16527 / character / 1 | [Tau Armor DP 8 Mountain Scaled](https://www.nexusmods.com/helldivers2/mods/16527) · [UnicornModder](https://www.nexusmods.com/users/48809448) | 原作者注明3D模型创作者 Egx7 提供许可（CC BY 4.0）；独立创作模型，不是游戏资产提取。仅保留原发布页、署名，不传播模型或图。 官方主80110 VERIFIED（附件版本3、项目版本1有差别，不混写文件大小/摘要）。 |
| nexus-18739 / hud / 1.2.0 | [Control-Style Stratagem Title MDL3](https://www.nexusmods.com/helldivers2/mods/18739) · [CosmoDz](https://www.nexusmods.com/users/139303308) | 作者要求 MDL3 >=3.0.0-dev.43 与 HD2 Data Hub >=0.6.0；对应现有正式固定前置版本，不擅换，FX未实测。仅显示已存在的信标事件，不额外探测。 官方当前主附件 80339 VERIFIED，精确1,734,571 B，未获取原包字节所以不写SHA。 |
| nexus-20312 / hud / 1 | [HD2_Generator_HP_Fix_Multilingual](https://www.nexusmods.com/helldivers2/mods/20312) · [YomiNoHikari](https://www.nexusmods.com/users/265903402) | 官方公开v1，作者说明仅本地化修复、英文原来就有信息；未取原包或图。 官方当前主附件 79441 VERIFIED，精确623,471 B，未获取原包字节所以不写SHA。 |
| nexus-20473 / visual / 1.0 | [Dune Solid Color Shields](https://www.nexusmods.com/helldivers2/mods/20473) · [FkPhEw](https://www.nexusmods.com/users/248151884) | 官方公开近期 v1.0，作者明示仅色彩；绿色预览作者声明AI编辑，不作为实图收录。不填虚构装备资源键。 官方当前主附件 79962 VERIFIED，精确563,738 B，未获取原包字节所以不写SHA。 |

本批15项的公开 Nexus GraphQL 项目状态与当前主附件平台扫描均已核对为 published/VERIFIED；VERIFIED 是平台安全扫描，不代表本项目已下载、导入或实机验证。只在精确当前单一附件明确时写 fileSize；多文件或项目/附件版本不一致者留空。所有新游戏资源保持原作者页手动入口，SHA及下载直链均空，当前兼容未知。已排除多银行重复键导致本版导入拒绝的 Kai's Special Cape（GitHub/Nexus 同作）、未授权移植及新的敌情/弹道、实时瞄准工具；未引入新运行前置，也未更换已经验证过的 MDL3/Hub 正式版本。

## 在线目录扩充第 5 批（2027-01-01 UTC）

新增 15 个独立原始发布条目：62 → 77。旧 ID、安装与兼容性资料逐项保留。新条目兼容未实测，获准有效原图以外不搬图，不把外部工具冒充可直接安装的游戏补丁。

| ID / 功能分类 / 版本 | 作者、原始发布页 | 审核依据与缺口 |
|---|---|---|
| nexus-19791 / weapon / 1 | [PLAMFORT Weapon System](https://www.nexusmods.com/helldivers2/mods/19791) · [KIMSPY](https://www.nexusmods.com/users/79365558) | 原作者项目与正式主78658 VERIFIED/86,437,433 B；与 Dunlop 等离子组合有同型号潜在冲突，但作者及原创造型独立。未验证实机或原包SHA。 |
| nexus-20296 / visual / 1.0 | [Hall of the Fallen](https://www.nexusmods.com/helldivers2/mods/20296) · [EndFfranxsFf](https://www.nexusmods.com/users/69718803) | 官方主79351 VERIFIED/101,241,684 B，作者原帖为本机舰船内部视觉改造；共用材质可能影响其他房间，和同舰布局修改冲突。无包SHA/图库。 |
| nexus-19695 / armor / 1 | [Better goggles for Dune P-26 Death Commando helmets](https://www.nexusmods.com/helldivers2/mods/19695) · [PlainFurniture](https://www.nexusmods.com/users/23778059) | 作者明确头盔外观材质修改，不改变游戏视野/数据；原游戏型号 PS-26（标题 P-26 为原帖拼写）。主77342 VERIFIED/2,919,225 B。 |
| nexus-20410 / armor / 1 | [Bulwark Helmet Edit](https://www.nexusmods.com/helldivers2/mods/20410) · [Humbug0](https://www.nexusmods.com/users/241898039) | 官方主79750 VERIFIED/595,453 B，原作者说明视觉造型，不编造头盔编号、键及获准图片。 |
| nexus-12693 / audio / 1.5.1 | [The Cat 2 Helldiver Voice Pack](https://www.nexusmods.com/helldivers2/mods/12693) · [SunsBetweenStardust](https://www.nexusmods.com/users/29699120) | 作者明确真人原始录音与团队署名，未调用外部音乐。官方当前项目1.5.1，主RAR附件1.5.2/VERIFIED，不混写包大小和项目版本。 |
| nexus-14887 / audio / 1 | [Fandiver Voice Pack (RU)](https://www.nexusmods.com/helldivers2/mods/14887) · [Olegushka243](https://www.nexusmods.com/users/277626421) | 作者确认自录而非搬运别作录音；项目v1、主附件v6 VERIFIED，留包大小空。无原包/图库，不转载声音。 |
| nexus-19600 / audio / 1 | [Fandiver Dispatcher Voice Pack (RU)](https://www.nexusmods.com/helldivers2/mods/19600) · [Olegushka243](https://www.nexusmods.com/users/277626421) | 正式项目v1、主文件v2 VERIFIED；同作者但真实独立 NPC 声音对象，不把同语音槽变体重复收。作者仅自报HD2MM导入。 |
| nexus-19581 / audio / 1 | [Orbital Strike Warning - Voice Replacement Chinese Alert](https://www.nexusmods.com/helldivers2/mods/19581) · [AVIRSxSirin](https://www.nexusmods.com/users/199360349) | 作者对个人非商业模组包注明署名许可；本次依然只引用原帖，不下载录音，不转载。三个主附件同版本 VERIFIED，单包大小留空。 |
| nexus-20235 / audio / 1 | [Franxs Vanilla Weapons and Stratagems Sound Rework](https://www.nexusmods.com/helldivers2/mods/20235) · [EndFfranxsFf](https://www.nexusmods.com/users/69718803) | 作者原文只重混本作原声音源、Build 27243501；官方主79150 VERIFIED/691,776,647 B。取现有游戏版本的独立作品，HellForge专版不重复；非本项目实测。 |
| nexus-13439 / hud / 3 | [Better Enemy variant Icons UI mod](https://www.nexusmods.com/helldivers2/mods/13439) · [Lazey12](https://www.nexusmods.com/users/163027958) | 原作者公开原图标替换，无新敌人定位/隐藏信息；项目v3，具体主附件v8 VERIFIED，留单包大小空。 |
| nexus-16432 / hud / 1.1 | [Alternative Titles](https://www.nexusmods.com/helldivers2/mods/16432) · [W0LF007](https://www.nexusmods.com/users/62968841) | 官方项目v1.1，主文件v1.3 VERIFIED；纯原有显示文字，和既有称号图标着色方案作用不同，不写包大小。 |
| nexus-2002 / hud / 3.0.9 | [Better Map Markers](https://www.nexusmods.com/helldivers2/mods/2002) · [SoaringSimurgh](https://www.nexusmods.com/users/240314507) | 近版公开 v3.0.9 主75925 VERIFIED/2,137,835 B；作者描述的是既有地图符号改画，不注入新敌情或地图坐标。 |
| nexus-7439 / visual / 7.0 | [Hip Backpack](https://www.nexusmods.com/helldivers2/mods/7439) · [protogenHC](https://www.nexusmods.com/users/214280868) | 原帖作者自称me、实际发布账户 protogenHC；官方主77167 VERIFIED/82,844,010 B，仅改变装备显示位置，原功能容量不变。 |
| nexus-1533 / armor / 1.1 | [Black Sash Cape - Will of the People - Stars and Suffrage](https://www.nexusmods.com/helldivers2/mods/1533) · [StirFriedNoodles](https://www.nexusmods.com/users/68580263) | 版本日期虽旧，[作者置顶FAQ](https://www.nexusmods.com/helldivers2/mods/1533?tab=posts)明确声称 Wings of Annihilation 8.0.1 可用，索引近期可读；不伪造FAQ编辑日期或 FX 实测。两附件4735/4736 VERIFIED、不同原对象同作品。 |
| nexus-6276 / armor / 25.0 | [Helldivers Unified Armoury](https://www.nexusmods.com/helldivers2/mods/6276) · [bangboom5](https://www.nexusmods.com/users/62889976) | 作者原帖明确原版色彩/网格搭配；近期正式主79010 VERIFIED/276,518,978 B，超过旧客户端自动直下256MiB门禁，保留原作者页手动入口。联名辅助包不重复入库。 |

本批15项均来自已逐项核对的原作者发布页，项目日期、版本和必要作者事实由此前的公开官方响应校对。当前主附件核实为VERIFIED（仅平台状态），不声称下载安装、运行或游戏兼容性。所有内容均为编辑筛选及自撰双语简介，链接原作者发布页；不复制平台原文、原素材、统计数据库或第三方图片。因平台明确限制不再新增批量/自动查询，不将批量候选池复制到目录。旧版披风1533由作者FAQ明确仍兼容8.0.1，仍标FX未实测。

## 在线目录扩充第 6 批（2027-01-01 UTC）

新增 15 个独立原始发布条目：77 → 92。旧 ID、安装与兼容性资料逐项保留。新条目兼容未实测，获准有效原图以外不搬图，不把外部工具冒充可直接安装的游戏补丁。

| ID / 功能分类 / 版本 | 作者、原始发布页 | 审核依据与缺口 |
|---|---|---|
| nexus-20234 / character / 1 | [Tetra Group - Black Division](https://www.nexusmods.com/helldivers2/mods/20234) · [Rhuzlavian](https://www.nexusmods.com/users/165700328) | 原作者确认基于原版游戏 Null Cipher/无线电设计自制，非他作游戏提取。最新主79555 VERIFIED/129,565,263B，现版 FX未知，不猜单件映射/图许可。 |
| nexus-19848 / armor / 1.0.0 | [PS-35 Targe replaces PS-01 Interplanetary Soldier](https://www.nexusmods.com/helldivers2/mods/19848) · [Dunlop](https://www.nexusmods.com/users/54012147) | 原帖和正式主77742 VERIFIED/67,845,015B；仅外观拼模，项目当前未实测。 |
| nexus-18400 / armor / 3 | [Accurate DP-00 Tactical Colors](https://www.nexusmods.com/helldivers2/mods/18400) · [Scarpheon](https://www.nexusmods.com/users/139582528) | 作者说明重新配色而非移植初代资产，当前主78597 VERIFIED/1,992,689B；作者采用 Arsenal/Echelon 导入，旧HD2MM不兼容，不保证FX导入。 |
| nexus-18846 / armor / 1 | [Arkturus425's Wrathdiver Armor Emporium](https://www.nexusmods.com/helldivers2/mods/18846) · [Arkturus425](https://www.nexusmods.com/users/198927764) | 当前AIO主77500 VERIFIED，多个独立样式附件同作品，不混用大小或拆分计数。仅作者原始资料。 官网作品字段v1，主要AIO附件标2.0；不把附件版本替代作品版本。 |
| nexus-19692 / armor / 1 | [Super Earth Fire Brigade](https://www.nexusmods.com/helldivers2/mods/19692) · [MrMorganator](https://www.nexusmods.com/users/178029648) | 作者原帖明确四款装备外观，当前主77306 VERIFIED，另包含可选器材/载具配色，不拆不同样式或虚构总包装大小。 官网作品字段v1，主附件标7，保持作品版本，单件大小未写。 |
| nexus-20358 / character / 1 | [Batkiller's Concept Armor](https://www.nexusmods.com/helldivers2/mods/20358) · [ModGamer99](https://www.nexusmods.com/users/228362361) | 原作者自制甲片，AI协助建模，不把宣传渲染冒作实图；主79790 VERIFIED，含其他披风方案不重复。 官网作品字段v1，主附件标3，多个版本选项不虚填单一包版本或大小。 |
| nexus-19765 / armor / 2 | [1918 French Army Styled Entrenched Division LUT](https://www.nexusmods.com/helldivers2/mods/19765) · [RaizerBlade](https://www.nexusmods.com/users/73714228) | 原作者主77726/77449均VERIFIED、两种色彩属于同一作品，安装Arsenal仅桌面导入。未确认逐件装备型号不猜。 官网作品字段v2，主要附件v1及另一个主分类v2两种蓝色均保留作者原页。 |
| nexus-20357 / armor / 1 | [Hoodless PS-01 Interplanetary Solider](https://www.nexusmods.com/helldivers2/mods/20357) · [PlainFurniture](https://www.nexusmods.com/users/23778059) | 保留原作者标题拼写，单主79590 VERIFIED/2,985,806B，独立几何外观修正。无装饰/游戏数据改动。 |
| nexus-19914 / armor / 1 | [DP-40 but SILVER TRIM](https://www.nexusmods.com/helldivers2/mods/19914) · [slimeyz008](https://www.nexusmods.com/users/200111918) | 官方近版主77976 VERIFIED/303,562B，独立原作者精确目标，外观配色无数值变化。 |
| nexus-19916 / armor / 2 | [242nd SEAF A.R.F. Armor](https://www.nexusmods.com/helldivers2/mods/19916) · [AMisteMan](https://www.nexusmods.com/users/103372768) | 作者原帖明确为原创组织主题外观，主78560 VERIFIED/2,217,276B；装备未逐一确认，不虚构键或完整对象清单。 |
| nexus-20519 / character / 1 | [AIF - Apostated SEAF soldiers](https://www.nexusmods.com/helldivers2/mods/20519) · [Furebel and DinkyAxe](https://www.nexusmods.com/users/184711713) | 作者原帖为四类友军角色视觉改造、来源原创；主80189 VERIFIED/36,588,517B，与覆盖同一SEAF角色数据的外观包可能冲突；不新增战术情报或人机性能。 |
| nexus-4749 / weapon / 2.3 | [Helldiverized Weapon Archive](https://www.nexusmods.com/helldivers2/mods/4749) · [HOWLER-1](https://www.nexusmods.com/users/189617007) | 作者公开近期v2.3原帖，作用对象与同作者装甲/披风独立；桌面管理器互选，只保留原发布页。不填不明单选项包大小或资源键。 |
| nexus-13176 / weapon / 1.3.0 | [R-48 Ravager replaces CB-9 Exploding Crossbow (LUT Compatible)](https://www.nexusmods.com/helldivers2/mods/13176) · [TalismanH](https://www.nexusmods.com/users/54012147) | 近期原帖原作者组合游戏内资源的模型设计；原帖公开版本1.3.0，实际附件字节/图授权未明，只引回原作者。 |
| nexus-12189 / weapon / V2.2.2 | [R-64PSR Sentinel Precision Support Rifle (LUTS)](https://www.nexusmods.com/helldivers2/mods/12189) · [Limit1997](https://www.nexusmods.com/users/24987014) | 作者说明针对8.0.0外观修复，目标 R-63CS明确，公开项目V2.2.2。暂不猜包SHA/大小、当前兼容未实测。 |
| nexus-20376 / weapon / 1 | [AC-8M Autocannon - Steel and Canvas](https://www.nexusmods.com/helldivers2/mods/20376) · [yinxingren](https://www.nexusmods.com/users/183121086) | 原作者明确视觉模型/动画，公开近期项目v1，无变更数值声明或运行前置；原图/安装包未授权镜像，包大小留空。 |

本批均为此前已独立核对原作者发布页的15个原创外观设计、配色集合和模型修整；不新发任何 Nexus 自动化请求。区分项目版本与附件版本（18846/19692/20358/19765），不把多选附件大小冒充完整包。保留原发布页手动获取，不自动部署、不改数值或新增运行前置，兼容性未知。拒绝已知可选反作弊不支持组件的 BFA、过大而未核验客户端导入的 Joseon，以及图像重分发未经许可/旧版无近期适配证据的项目。

## 在线目录扩充第 7 批（2027-01-01 UTC）

新增 8 个独立原始发布条目：92 → 100。旧 ID、安装与兼容性资料逐项保留。新条目兼容未实测，获准有效原图以外不搬图，不把外部工具冒充可直接安装的游戏补丁。

| ID / 功能分类 / 版本 | 作者、原始发布页 | 审核依据与缺口 |
|---|---|---|
| nexus-16761 / weapon / 1.2 | [P(roject)-33 Missile Pistol Recolor](https://www.nexusmods.com/helldivers2/mods/16761) · [ThousandShades](https://www.nexusmods.com/users/240346250) | 原作者近期公开版本1.2，官方已核项目状态；九种颜色合一条，精确当前附件未取得，不填包大小、哈希和图。 |
| nexus-17887 / weapon / 1.2.1 | [Pristine Vintages Collection (LUT)](https://www.nexusmods.com/helldivers2/mods/17887) · [ECyberboi](https://www.nexusmods.com/users/32629035) | 官方公开v1.2.1，在本日更新，原作者说明仅原版材质重配色；缺可归属逐件原武器及附件字节、图许可。 |
| nexus-15025 / weapon / 0.1.5 | [LUT Realistic Attachments](https://www.nexusmods.com/helldivers2/mods/15025) · [oikawanazuna](https://www.nexusmods.com/users/72661563) | 官方近日项目v0.1.5，作者公开说明仅附件外观替换，不增加照准或额外战场信息。未核实可绑定资源键或原包。 |
| nexus-19614 / weapon / 1 | [Chaosdiver Primaries](https://www.nexusmods.com/helldivers2/mods/19614) · [Dragoness573](https://www.nexusmods.com/users/176302515) | 该作者公开发布v1，与先前 ChaosDrivers 装甲作品不同，此为武器材质主题；两个样式不拆计数。不虚构逐件键或包大小。 |
| nexus-19777 / weapon / 1.0.0 | [LAS-72 Partisan replaces CE-96 Lasgun](https://www.nexusmods.com/helldivers2/mods/19777) · [TalismanH](https://www.nexusmods.com/users/54012147) | 独立近期原作者发布 v1.0.0，针对 CE-96 的特定新造型，发布时间晚于该作者激光武器合集的12月8日版本；仅原始作品入口、未取得包字节比对，不把同目标包推荐为可同时安装。多个外观目标重叠须择一。 |
| nexus-3665 / hud / 3.8 | [Smaller 3rd Person Reticle Replacements](https://www.nexusmods.com/helldivers2/mods/3665) · [ECHO-505](https://www.nexusmods.com/users/109771893) | 原作者公开更新适配8.0.0，改现有界面图形尺寸而非实际瞄准/命中逻辑，不设精选。FX未实测，未取包/图。 |
| nexus-19486 / character / 1 | [SEAF Trooper Replacement - Divisio XVII](https://www.nexusmods.com/helldivers2/mods/19486) · [easymoney2k4](https://www.nexusmods.com/users/85190073) | 不同作者独立设计且多出玩家CM-09原装备目标，与AIF等SEAF外观件可能冲突；主76099 VERIFIED/1,013,118B。不增加敌情或玩法信息。 |
| nexus-19575 / armor / 1 | [Helldrivers lut edits](https://www.nexusmods.com/helldivers2/mods/19575) · [Flash](https://www.nexusmods.com/users/277289635) | 原作者Flash、同一原帖上传账户flashking12已核；主76627 VERIFIED/353,407B。不同作者与设计材料，非既有ChaosDrivers或统一配色的重复文件；外观目标重叠应择一。 |

达到本轮目录扩容目标。8项为先前逐站核对的正式原作者游戏MOD：关注原游戏模型、现有显示图形及独立配色设计；仅按不同原始作品 ID 计数，近似版本/同一帖的颜色或附件不拆分，同装备替换需择一，未把未经许可或未经当前版本证明的资源计数。Nexus原帖均仅作用户访问入口；本轮之后停止任何未经许可的自动/API大规模取数，也不把平台数据、图片或下载统计作为镜像库再托管。需正式注册或权限的未来平台接入另行评估。外部工具 AnimFixer 及此前存在平台隔离附件的 Cape Studio 暂列待核候选、不算MOD（不运行或自动安装）。已有 GameBanana 原图与全部旧版本校验记录保留；没有新合规图库/仓库图片上传。
