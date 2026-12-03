# Localized Native screenshots / 本地化原生截图

## v1.4.0 sidebar review · 2026-12-04

Local arm64 Release build 2026120402 supplied the two Simplified Chinese dark window captures and the 12-second App-only recording indexed in the [manifest](manifest.json). The Mac review also covered wide light and compact dark layouts. The sidebar artwork and brand held their positions during page and detail transitions. Published README images retain their release provenance.

## v1.4.0 UI candidate · 2026-12-04

The Mac review used local arm64 Release build 2026120401. The five real windows and the interaction recording are indexed under the candidate review in the [manifest](manifest.json). The profile reads live host telemetry with no selected FX. UDP measurements were unavailable and the Proton-FX choice was pending application. Published README images retain their release provenance.

## v1.3.1 Dashboard

The README uses Actions-built arm64 v1.3.1 build 2026120302 in real Simplified Chinese dark and English light windows. The capture profiles use independent preferences, live Mac readings and a disconnected Guest.

README 的 v1.3.1 截图来自同一 Actions arm64 构建 2026120302 的真实窗口，覆盖简体中文深色宽窗和英文浅色窄窗。隔离副本读取实时 Mac 监测值，SteamOS 显示未连接。

## v1.3.0 Dashboard

The README shows the Memory and Network panels in actual arm64 App windows. A separate capture bundle used the Actions-built App, with a wide dark Simplified Chinese window and a narrow light English window. Both used macOS memory readings and live host probes. The SteamOS and IPv6 fields reflect the disconnected Guest. Capture provenance and PNG hashes are in [manifest.json](manifest.json).

README 的内存与网络详情来自实际 arm64 App 窗口。独立采集副本使用 Actions 构建，分别检查简中深色宽窗与英文浅色窄窗。内存和宿主网络为实时值，SteamOS 与 IPv6 显示未连接状态。

## v1.2.0 Stable / 正式版

The archived v1.2.0 dashboard images come from the signed arm64 build `2026113002`, tag `v1.2.0`. Both languages use the actual App window and live host network probes with FX stopped. The review also covered six Simplified Chinese pages, the narrow dashboard, the update settings and the status-light recording. The reminder capture uses a separate fixture with the signed Stable release metadata.

归档的 v1.2.0 总览图来自签名 arm64 正式构建 `2026113002`，对应 `v1.2.0` 标签。中英文都使用实际 App 窗口，FX 已关闭，网络为现场宿主探测。另核对简体中文六页、窄窗总览、更新设置和状态灯录屏。提醒窗口以隔离副本读取的正式签名元数据展示，属于受控截图。

## v1.1.1 Stable / 正式版

The homepage uses six pages per language from the unmodified, mounted v1.1.1 Stable DMG (build `2026112906`, commit `7a0e2b1`). Captures use the native 1179×775 window at 2× in Dark appearance, separate temporary App data and no saved credentials. The viewports were checked for language, primary artwork, and personal information. Status tiles are idle and unverified. These are UI captures.

首页使用 v1.1.1 正式 DMG 挂载后原样运行的中英文各六个页面（构建 `2026112906`，提交 `7a0e2b1`）。深色主题，原生窗口 1179×775，2×，使用独立临时 App 数据，无已保存凭据。已检查界面语言、主要插画和隐私内容。状态卡是空闲未验证状态，截图仅展示界面。

The [social preview](../assets/social-preview.png) combines the project icon, English Dashboard capture and authorized MOTR7 artwork, attributed on the image.

## Historical captures / 历史截图

The historical DX11 captures reuse real windows from the FX 1.9.15 acceptance on 2026-11-28. The English windows are from two isolated Release candidates. The Simplified Chinese windows are from an earlier isolated Debug candidate. Individual records identify each source snapshot. The screenshots retain their original v1.0.8 build labels. The reviewed UI fingerprint includes the DXMT views carried forward into v1.1.0.

历史 DX11 截图复用 2026-11-28 FX 1.9.15 实机验收的真实窗口。英文图取自两次隔离 Release 候选，简体中文图取自较早的隔离 Debug 候选。逐图记录标明来源，保留原有 v1.0.8 构建号。审阅的界面指纹覆盖 v1.1.0 沿用的 DXMT 页面。

The six archived overview candidate pages in **en/** and **zh-CN/** are real, reviewed windows from the 2026-11-22 overview Debug candidate. The capture copy uses a separate bundle identifier, no selected runtime and disabled credential autoload. These are Unreleased development screenshots, not images of a published release. Other images retain their individual historical provenance.

**en/** 与 **zh-CN/** 中归档的六个页面来自 2026-11-22 总览候选的真实 Debug 窗口。采集副本使用独立包标识、未选择运行目录且禁用凭据自动加载；未执行 Guest 操作。这些图展示未发布开发改动，不代表正式发布版。其他图片保留各自的历史来源记录。

Individual source baseline, dirty-source marker, capture timestamp, build, dimensions and SHA-256 are recorded in [manifest.json](manifest.json). The reviewed UI fingerprint identifies the exact UI source used for capture. The model matrix is isolated test evidence; the real captured homepage has no verified runtime and correctly displays gray indicators.

Capture uses macOS `screencapture -x -o -l <this App window ID>` after selecting the actual target language/page. PNG bytes are copied unchanged: no AI-generated UI, text overlays, compositing, cropping or resizing. Generated illustration assets are rendered by the real application itself. Visual inspection checked language, primary labels/buttons, sensitive data and viewport boundaries. Scrollable content naturally extends outside the viewport; supplemental captures show the lower performance and update controls.

### Proton-FX integration review · 2026-12-03

Reviewed six separate Mac App window captures for the existing graphics card. The review covered Simplified Chinese at 1280×900 in dark mode and 850×850 in light mode, plus English at 850×850 in light mode. Each pair shows the Proton-JE selection and the pending Proton-FX selection. The capture profile used an empty runtime selection and credential autoload disabled. These captures are local candidate evidence. The README images continue to document the published releases. Reproduce the pair by adding `--dashboard-graphics` to the existing isolated capture command.

### v1.4.0 compact graphics panel

Candidate window captures cover both runtime selections in Simplified Chinese at 1280×900 (dark) and 850×850 (light), plus English at 850×850 (light). The graphics panel ends immediately below the visible controls. FX controls appear in the opening viewport. Candidate version fixtures exercise the UI with a controlled installed JE version, installed Proton-FX version and a different newer signed-release version. These images are local review material; published README images retain their release provenance.

The final v1.4.0 review also checked the full-width launch button, matching two-runtime rows, a right-aligned JE switch and the highlighted update indicator. The runtime-version fixture controls the displayed version and update state. The PNGs remain in local candidate evidence.

## Reproduce safely

1. Build the current source once with `bash native-app/script/build_and_run.sh --build-only`.
2. For fully separate preference domains, copy the Debug App into ignored evidence storage with `ditto`; use a unique `com.lsjop.helldivers2fx.native.readme.*` bundle identifier and ad-hoc sign **only that copy** for capture isolation. Do not alter the original App or call this distribution signing.
3. Use `native-app/script/capture_readme.py COPY.app NEW_OUTPUT --language zh-CN` or `--language en`. The original Chinese run used process-only preference overrides on the Debug build; the English run used the isolated copy. The driver keeps the target runtime empty and credential autoload disabled via process arguments, performs only read-only host/preference reads, selects real pages and emits their window IDs. The driver attempts one native reopen event when no capture starts; failure to create a window remains a capture failure, never a fabricated result.
4. In this macOS session some cold launches produced no main window. The English run used `--bootstrap-chinese` on the isolated copy, then changed the real in-memory App language to English before capturing. That option is guarded to the unique capture bundle ID; it cannot change the production App's saved preferences. This is real UI localization, not post-processing. Standard menus are outside the captured window; their restart behavior is not acceptance-tested here.
5. Size the window through the capture arguments: README windows use 1180×850 points; the overview review also uses 1180×1000 and 850×700 points in both appearances. Narrow-window FX controls are captured separately after real scrolling. These capture-only window interactions do not modify production preferences.
6. Inspect every exported image for correct language, readable primary text and secrets. Copy only reviewed original PNGs into the corresponding directory, then update the manifest hashes and both READMEs. Do not copy acknowledgements, raw logs or App bundles into Git.
7. Run `python3 -I -B native-app/script/check_readme_screenshots.py`. It checks local image existence, language directories, provenance/hash conventions, UI-source and asset drift, and relative language links. It **cannot identify the actual screenshot language or certify visual quality from a filename/hash**. Native checks also run positive and negative gate tests. UI-source drift also requires review: recapture visible changes; for a verified nonvisual refactor, retain the original capture hash/date and record the new reviewed source digest plus rationale.

No FX/Guest/game start, SSH connection, configuration write, update check/download/install or real credential read is part of capture. Settings deliberately shows credential auto-reuse restricted and the actual unconfigured installation service. The performance action image has no runtime selected, so write/restore controls remain honestly gated. Screenshots do not establish game/Guest health, effective performance, live apply/restore or update installation. Those interactive states remain separate acceptance work, not missing software-page images.

Future top-level pages, important settings and launch/performance/update UI changes must review ten-language translations, both READMEs, corresponding image freshness and documented status together (AGENTS.md). If real captures cannot be obtained, record missing/pending items explicitly and do not substitute another language or stale UI as current. Current required page captures: **none missing**.

中文：中英文各六张当前 README 截图，以及总览深浅色、宽窄窗口审核图，均来自真实原生窗口；三实例布局图单独标明为模拟数据。仅在隔离 Debug 副本中设置语言、窗口尺寸和截图保护参数，不改用户业务偏好或真实 FX 环境。图片原始像素未修改；脚本只检查路径、语言目录和哈希，不能代替视觉检查。

## Overview review · 2026-11-22

[Overview review images and provenance](reviews/overview-20261122/manifest.json) include Chinese and English, dark and light, wide and narrow real windows. The narrow scrolled images expose the FX controls. Two installed FX applications appear from read-only host discovery; their runtime status remains unverified. The separately labelled three-instance image uses synthetic fixture data and is not runtime evidence. Original PNG bytes were not altered. Build 1.0.2 / 2026111501, dirty source based on `e7077bb0b4afeda6752a6ee2f1cdf709318e6641`; UI and asset fingerprint, executable hash and capture times are recorded in the review manifest. No FX/Steam/game launch, shutdown, SSH, Guest action or credential read was performed. The reference artwork did not provide its photographic city as a separate asset: the bottom landscape is the original auxiliary art supplied in the earlier kit and is not a reproduction of that photographic scene.

以下旧日期记录描述当时的采集结果；以当前截图清单及上述审核记录为准。

Integration refresh: both language sets now include the shared FX selection state, scoped performance editor and guarded update UI. All captures use isolated process preferences; matching source digests and exact bytes are retained in the manifest. Settings detail images are scroll viewports; additional update controls remain below the visible region.

本次整合重拍覆盖共享 FX 选择、限定性能编辑与受保护更新界面。两套截图使用隔离进程偏好，来源摘要和原始图片哈希已记录。设置详情图为真实滚动视口，部分更新按钮在视口下方，不拼接或伪造状态。

2026-11-04 Codex takeover: `en/environment.png`, `en/settings.png`, `zh-CN/environment.png`, and `zh-CN/settings.png` refreshed from the actual Debug working snapshot (0.1.0 build 2026110401, baseline 0ba4e20 with uncommitted takeover changes). These capture the Environment SSH button and About section heading; offscreen values are not composited. Other images retain their original provenance and are described as historical in both READMEs. Final diagnostic state plumbing and isolated smoke harness changes do not change the pictured regions.

2026-11-04 global UI simplification: all sixteen current English/Chinese page and detail screenshots were recaptured from the real Debug App at source 34aaf40, build 2026110402. The global FXStatusBar is removed from the shared ContentView; native page content starts at the existing common margin. No backend or sidebar change. Actual pixels are retained, without overlays or compositing.

2026-11-04 全局 UI 精简：十六张中英文页面与详情截图均已使用真实 Debug App 重拍，来源34aaf40，构建2026110402。共享ContentView不再渲染FXStatusBar，页面从原有统一边距开始；后端与侧栏不变，截图保留原像素。

## First-run development captures · 2026-11-04

Build 2026110410: real isolated Debug windows for zh-CN/en First-Run Setup, Dashboard and Settings, including credential section. Unmodified pixels; capture bundle IDs recorded in manifest; metadata-only host refresh, no Guest connection or configuration writes. Visual review checked language, clipping, empty secure fields and honest unknown states. Other README images remain historical. Full ten-language human review and live wizard interaction remain NOT_TESTED.

2026-11-05 SSH settings update: only `en/settings*.png` and `zh-CN/settings*.png` were replaced from the actual dirty Debug candidate (base 6dd08fb, build 2026110501). Visible host, port and user fields reviewed in both languages. Other page captures remain from the prior unchanged layouts. No live SSH or interactive save acceptance.

2026-11-05: FX Manager only recaptured in zh-CN/en from the dirty Debug build2026110505 (base1879f33); both installed1.9.9 copies and the local-test marker are visible. No FX, SSH or game action. Other images retain individual provenance.

2026-11-13: Dashboard and First-Run Setup were recaptured in English and Simplified Chinese from clean Debug build 2026110602 at `8c63609`. The real windows show the current launcher entry and FEX review panel. The capture process disabled credential autoload and performed no Guest actions. Other images retain their individual provenance.

2026-11-14 provenance gate update: referenced screenshots require App version, build, capture bundle identifier, timezone-aware capture time and a source commit (per-image or manifest baseline). Missing provenance fails validation. Final v1.0.0 captures remain pending.

2026-11-14 来源门禁更新：README 引用截图必须包含 App 版本、构建号、采集包标识、带时区的时间和来源提交（逐图记录或清单基线）。缺失即校验失败。v1.0.0 正式构建截图仍待采集。

2026-11-14 integration review: seven pages per language were recaptured from the real integration Debug build (08e58e4 plus FEX changes subsequently committed as 34fff90). Correct-language page pairs were reviewed together. No Guest action or credential autoload occurred. Final v1.0.0 Release captures remain pending.

2026-11-14 整合审核：两种语言各七页已从真实整合 Debug 构建重拍（08e58e4 加随后提交为 34fff90 的 FEX 改动），逐对检查语言。未操作 Guest 或自动加载凭据。正式 Release 截图仍待完成。

2026-11-14 LED integration: only the two Dashboard images are presented in README and visually reviewed for language, clipping, sensitive data and honest unknown indicators. Captured from isolated Debug build 2026111401, base 58df1a8 plus the documented LED priority and title sizing edits; no Guest actions or credential autoload. Other page images remain historical and are not presented pending review. Fingerprint applies to the current source for the displayed Dashboard scope only.

2026-11-14 live logging: English and Simplified Chinese log and first-run captures were refreshed and reviewed from the isolated Debug candidate. Other images retain their original provenance; the shared snapshot footer now renders in local time. Active launch and failure screens were not captured.


## MOTR7 workflow artwork - 2026-11-14

The seven English and seven Simplified Chinese README viewports were recaptured from the isolated Debug App (build 2026111401, dirty source based on `ada4e03`). Supplemental original-window PNGs show [settings attribution](zh-CN/motr7-settings-credit.png), [light welcome](zh-CN/motr7-welcome-light.png), [narrow dark welcome](zh-CN/motr7-welcome-narrow-dark.png), and [narrow light welcome](zh-CN/motr7-welcome-narrow-light.png). All captured PNG bytes are unmodified. The Dashboard hero and shared header implementation match the source base.

Ten language welcome windows and ten settings credit windows were visually reviewed on the preceding candidate with the same visible idle layouts; the subsequent change restricted only the completion-state target binding. The final Chinese and English page captures use the final source. The fingerprint covers the captured idle viewports; it does not certify unobserved states.

**NOT_TESTED:** actual successful setup, live game-launch preparation and their requested screenshots. No FX, SSH, Guest write or game launch was initiated for capture. The manually navigated supplemental windows used a separate bundle ID and no selected FX target; the credential preparation guard therefore returned without loading saved credentials. The completion and progress fixture checks do not replace those live reviews.

## MOTR7 visual review update · 2026-11-15

The fourteen README page images were recaptured from isolated Debug build 2026111401, dirty source based on `5f7c77e`; their original PNG bytes and per-image provenance are recorded in the manifest. The Chinese and English idle windows were reviewed for language, the preserved dashboard artwork and Earth header, and the updated first-run layout. The captures do not establish Guest readiness, successful setup, or game launch. No Guest, FX, SSH, or game action was initiated.

2026-11-15：中英文各七张 README 截图来自隔离 Debug 版本，来源与 SHA-256 见清单。审核覆盖空闲状态的语言、首页主视觉、顶部地球横幅和首次运行布局；截图不证明真实配置或游戏启动成功，也未执行 FX、Guest、SSH 或游戏操作。

2026-11-15 merge review: seven idle pages and the software-update viewport per language were recaptured and visually reviewed from the 1.0.2 / 2026111501 isolated Debug candidate (base `afc1158`, integrating main `b967ccd`). Performance screenshots contain read-only hardware and preference values. Setup completion and game launch remain unverified; no FX, SSH, Guest or game action was performed.

2026-11-15 合并审核：中英文各七页和软件更新视口均从 1.0.2 / 2026111501 隔离 Debug 候选重拍并审核（基于 `afc1158`，整合 main `b967ccd`）。性能截图含只读硬件和偏好值；真实配置完成及游戏启动未验证，采集未执行 FX、SSH、Guest 或游戏操作。

2026-11-15 redesign review: seven idle pages per language were visually reviewed after the setup-first sidebar change; the two welcome pages were recaptured after the final status-label adjustment. Build 1.0.2 / 2026111501, dirty source based on `f862623`. Original window pixels, no FX/SSH/Guest/game action. Separately marked DEBUG fixture previews are in `reviews/motr7-redesign-20261115` and do not establish real setup or launch success.

2026-11-15 重新设计审核：中英文七个空闲页面已按新侧边栏顺序审核；欢迎页在状态标签最后调整后重拍。构建 1.0.2 / 2026111501，基于 `f862623` 的未提交源码。保留窗口原始像素，未执行 FX、SSH、Guest 或游戏操作；模拟完成及启动预览单独标注，不代表真实成功。

The cancellation-label and duplicate-retry follow-up changes only non-idle workflow states; the reviewed idle screenshots above are retained with their original bytes and capture metadata. Live cancellation and retry remain unverified.

2026-11-15 integration review: the ten English and ten Chinese page captures were refreshed from isolated Debug source `6a83b6c08b7ee54dfaa95f3cf33434e4a1da8f6e`. Screenshots show idle states and an unconfigured update service; capture did not connect to or modify FX, SSH, the Guest, or the game. Historical MOTR7-specific images retain their recorded provenance.

Dashboard V002 visual review is indexed in [Dashboard V002 screenshots](reviews/dashboard-v002/README.md). The review includes the final three-action FX area, the gold emblem, the Environment diagnostics and the existing confirmation. The bilingual README windows were recaptured with the shared styling and new sidebar.

The integrated Dashboard V003 captures are indexed in [Dashboard V003 screenshots](reviews/dashboard-v003/README.md). The six bilingual README pages were re-reviewed from the integrated 1.0.4 Debug App. The scroll audit recorded top, middle and bottom offsets for the six pages and nested log view.

2026-12-03 Proton-FX integration review. Isolated App windows were visually reviewed in Simplified Chinese in both themes and in English at a narrow light window size. The two selector states show configuration and renderer evidence as pending or unverified. These candidate images are stored with local evidence and their hashes are in the manifest. The README images document the published v1.3.1 build.

Proton-FX Stable maintenance adds buttons only for an observed update or rollback on the selected Compatible Guest. The isolated idle README captures have neither state and keep their existing provenance. Live maintenance-state capture is pending.
