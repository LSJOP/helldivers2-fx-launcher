# 宿主探测与历史联机环境审计

2026-11-30（Asia/Shanghai）。基线为 v1.1.2、开发起点 `e46ec99`。本报告按证据时间和作用范围记录结果。

## 历史成功环境

| 证据 | 观察 |
| --- | --- |
| 2026-10-26 首次多人任务完成 | FX 1.9.4 HUD 测试副本、D3D12/Vulkan/KosmicKrisp、RF FEX、Proton-JE、独立 `gvproxy-eim`。Guest 设为 IPv4-only，临时 HTTPS 反向代理恢复了 EAC 模块通信。EAC 日志有正常 301/退出码 0，用户确认四人落地、结算和下一局。 |
| 2026-10-28 后续成功快照 | 同类组件与 EIM，Steam 走当时保存的宿主代理，游戏/PlayFab 走当时的实际通路。临时 17890 转发已不在这份快照中。两份快照各自的代理方式不可互换归因。 |
| v1.0.8 公开四人小队，2026-11-27 | 隔离 FX 1.9.9 测试镜像、现有 RF/Proton/Runtime 4，观察到 EAC 301、四人落地、角色移动、任务进度、正常退出与新进程重开。该次多人只验证至地面操作。该镜像在此前记录的四个 IPv6 控制值均为 0。 |
| FX 1.9.15 图形基线 | 同一类隔离镜像已实测 DX12 与 DX11/DXMT 舰桥、操作及两种图形模式间恢复。v1.1.2 再次实测 DX11。 |

原始证据位置见本机存档 `审计资料/FX_PREVIOUS_OPERATIONS_AUDIT.md` 的 E04、E05、E07 和「B. 10-26 后续」。归档可追溯至 `legacy-script` 的历史脚本、EIM wrapper、日志路径及 Codex 记录。发布库中的历史实现见 `c93c8a9` 和 `ac307d9`，Swift 网络迁移见 `104beaa`。[FX 1.9.9 实机记录](../testing/FX199_FRESH_USER_BASELINE.md) · [DX11 与 DX12 成功基线](../environment/HD2_SUCCESSFUL_ENVIRONMENT_BASELINE.md)

| 能力 | 当前 Swift 实现及证据范围 |
| --- | --- |
| IPv4-only | 早期成功时设置 Guest `all`、`default`、`eth0`、`lo` 的 `disable_ipv6=1`。历史缺少逐项撤除的对照。当前独立开关按 Guest 身份绑定，具备完整快照、确认和恢复，游戏启动项中没有 IPv6 配置。 |
| EIM | 原 wrapper 设置 `GVPROXY_UDP_PORT_MAPPING=endpoint-independent` 并执行同目录候选二进制。现有 App 保留同哈希资源、受验证的进程绑定和官方 gvproxy 兼容入口。EIM 复用同源 UDP 映射，宿主 NAT 和上游运营商仍决定外部行为。 |
| Guest IPv4 与 Linux UDP | 现有环境流程记录 Guest IPv4 默认路由和进程身份。主动诊断走已绑定的 Guest 会话，向 Cloudflare 和 Google 各发两次 UDP STUN 请求，记录应答、耗时、UDP 计数及已发现的游戏 socket 数量。 |
| Steam TLS、PlayFab | Steam TLS 通过已配置的宿主回环代理检查。PlayFab TLS 走 Guest 直连与网关代理两条通路。两者各自保留证书验证、超时及独立结果。 |
| EAC / 实际联机 | 历史 EAC 成功来自当次正常保护式 Steam 启动后的官方日志；实际联机由任务证据确认。当前代码保留保护式启动、进程和 scoped 诊断记录。EAC 当前启动日志自动判定仍保守标为未验证，已验证的宿主探测不会给它赋值。 |

## FX 版本与原生网络能力

当前建议使用已在本机实测两种图形模式的 **FX 1.9.15**。1.9.17 是上游当前正式版，继承 1.9.16 的 libkrun 网络修复，并修复 KosmicKrisp 特定查询触发的 VM 崩溃。1.9.17 的发布源码仍固定上游 gvproxy 0.8.9，UDP 转发器按远端地址和端口拨号。FX 的 LAN Remote Play 转发属于 Steam Link 入口。现有证据不足以认定该分发包提供历史 EIM 的等效行为，因此保留验证过的 wrapper 路径。1.9.17 在本机的 HELLDIVERS 2 仍待验收。[FX 1.9.17](https://github.com/fxgl/steamac/releases/tag/v1.9.17) · [FX 1.9.16](https://github.com/fxgl/steamac/releases/tag/v1.9.16) · [固定 gvproxy](https://github.com/fxgl/steamac/blob/v1.9.17/host/launcher/fetch-gvproxy.sh) · [上游 UDP 转发](https://github.com/containers/gvisor-tap-vsock/blob/v0.8.9/pkg/services/forwarder/udp.go)

## 本轮实机复核

FX 测试副本从 1.9.15 更新到上游签名的 1.9.17 后，仍打开同一 SteamOS 测试镜像。v1.1.3 从总览启动 DX11 被既有 `GRAPHICS_FX_UNSUPPORTED` 检查拦截。该检查限定已验证的 FX 版本及 WMTR 库指纹。保留 1.9.17 安装和磁盘事务。当时另观察到该镜像内 HELLDIVERS 2 进程，缺少可归为本次启动器冷启动的渲染器与舰桥证据。

v1.1.3 实测两项宿主探测通过、主备容错、最小化期间刷新及隔离进程网络拒绝。两轮失败后显示「网络异常」，启动按钮仍能响应。已观察到的 Guest IPv4 默认路由、四项 IPv6 值与游戏进程记录仅适用于当次会话。真实切换 Wi-Fi、以太网、VPN 以及物理休眠恢复未覆盖。已按交付约定省略 30 分钟性能报告。

09:18 补测本机安装的正式构建 `2026113001`。整个观测窗口均无 FX VM、gvproxy 或 gvproxy-eim 进程。两项宿主探测在 09:18:21 成功，09:18:36 自动刷新并继续通过，UDP RTT 分别为 174.6 ms 和 174.2 ms。联机卡片在两个采样点均显示「可联机」。

## 节点和判定

| 探测 | 主节点 | 备用节点 | 判定依据 |
| --- | --- | --- | --- |
| 宿主 IPv4 | Cloudflare `1.1.1.1:443` | Quad9 `9.9.9.9:443` | 固定外网 IPv4 地址上的 TLS 握手，验证公开服务名与证书。无 HTTP 请求或游戏 API。 |
| 宿主与 Guest UDP | `stun.cloudflare.com:3478` | `stun.l.google.com:19302` | IPv4 宿主使用 UDP 和 RFC 8489 Binding Request。响应必须匹配事务 ID、类型、cookie 和长度；Guest 复用协议检查。 |

Cloudflare 将 STUN 标为公开、免费且不限量。Google 在 WebRTC 的公开源码中使用该节点，本次未找到针对第三方探测的可用性承诺或配额，因此仅作备用。IPv4 节点来自服务商列出的公共 IPv4 DNS 服务，探测只建立 443 TLS 连接。透明代理下无效域名一度收到 TCP 握手成功，正式实现以系统 TLS 信任与服务名验证排除这类误报。一次本机抽测两个历史 STUN 节点分别在 117.6 ms 和 243.1 ms 返回匹配事务的响应，二者均只有 XOR-MAPPED-ADDRESS。Twilio 的公开 STUN 样本同样没有 RFC 5780 行为标记，未纳入 App。[Cloudflare STUN](https://developers.cloudflare.com/realtime/turn/faq/) · [Google WebRTC](https://webrtc.googlesource.com/src/+/31f1596c7cbc92f648599d5cba4d8e9f02d43219/examples/peerconnection/client/defaults.cc) · [IPv4 服务地址](https://docs.quad9.net/Setup_Guides/Miscellaneous/Cloudflared_and_Quad9/) · [RFC 8489](https://www.rfc-editor.org/rfc/rfc8489.html)

发布 App 内的 NAT 映射和过滤均为 **未验证**。单次维护测量使用公开 Stuntman 服务器，以经核对的两个服务地址、绑定事务 ID 和同一 UDP 套接字测得此 Mac 当时路径为端点无关映射和过滤。该服务器面向个人使用和演示，维护者记录过规模化请求带来的成本和限流，因此发行版不自动使用它。这次宿主测量不会给任意 Guest 或游戏会话赋值。[服务说明](https://www.stunprotocol.org/) · [维护者的使用说明](https://github.com/jselbie/stunserver/issues/50#issuecomment-1428416301)

首次、路径变化或手动诊断时检查 RFC 5780 能力标记。正式测定需要已审核的双地址、双端口服务，在同一 UDP 源套接字上运行映射测序与先于映射流量的过滤测序，验证实际回包源并处理服务不支持与网络丢包。普通 Binding、两个独立节点的映射地址、EIM wrapper 的状态及成功率都只提供各自范围内的证据。[RFC 5780](https://www.rfc-editor.org/rfc/rfc5780.html)

维护要求见 [SteamOS 网络设置](../STEAMOS_NETWORK_SETTINGS.md)。
