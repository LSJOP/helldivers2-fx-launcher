# FX Launcher MOD 图片资源库 / MOD artwork library

本目录仅维护在线 MOD 清单对应、具有明确授权的真实效果图片及来源记录；不随 Launcher 安装包分发 MOD 文件或第三方素材。图片按需加载。目录状态以 [mods-v1.json](../mods-v1.json) 为准。

## 已核查资源 / Artwork status

截至 2026-12-31 UTC：在线目录 13 项，真实封面 0、缩略图 0、预览图 0；实际图片文件 0（0 B）。下表记录首次核查的来源与暂缺原因，不将表中作者页面的公开可访问性视为图片复用许可。前置组件和无适合效果图的项目继续使用客户端分类图案。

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

来源核对参考：[项目公开验收报告](../../docs/reports/v1.7.0-mod-manager.md)；[Nexus Mods 内容及授权规范](https://help.nexusmods.com/article/28-file-submission-guidelines)。Nexus 的文件级许可不能自动扩展到页面图库。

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

没有合适图片或授权不明，保持图片字段为空。不创建图片占位符。发现临时网络错误时保留之前有效资源。

图片变更时按图片摘要更新对应独立版本（`thumbnailVersion`、`coverVersion`、`previewVersions`），同步共享 `imageVersion` 和 `imageUpdatedAt`，再更新目录顶层 `updatedAt`。预览版本数量、顺序与 `previewImages` 一致；版本字段采用 1–80 B 字符串，时间统一 UTC ISO 8601 秒级格式。无实际变化不修改时间戳或提交文件。维护图片不能更改 MOD 版本、包摘要、下载链接、依赖、安装与兼容验证记录。
