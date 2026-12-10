# SteamOS network settings and diagnostics

## 总览网络详情

总览「网络」用 Mac 原生 IPv4 UDP STUN 的同一个响应计算节点 RTT、丢包、抖动和出口。常规每五秒发送一次。节点要求更长间隔时遵守该限制。采样复用一个当前节点的套接字。离线 GeoIP 以映射 IPv4 判断国家或地区，再按代表坐标选择最近可用区域。手动选择限定在指定地区。可在同一菜单添加自有或获准探测的节点。内部候选目录保留给维护流程。没有合格节点或有效响应时显示未测得。SteamOS 路径使用已有认证连接按需判断，网络结果仅供参考。

图表和指标共享 720 个采样周期，默认显示最近五分钟。超时、路径变化和节点切换保留断层。只有发出的请求才可能计为丢包。连续三轮失败后按顺序尝试备用节点，全部失败后退避。公共 IPv6 和 HTTP 出口查询已移除。

## SteamOS IPv6

「SteamOS IPv6」位于总览网络详情底部。选择已有 FX 与 SteamOS 会话后自动读取 `all`、`default`、`eth0`、`lo` 的运行时 `disable_ipv6`。0 允许，1 禁用。配置不一致时单独显示状态。无法验证连接时停用控制。SSH 和 sudo 凭据由设置页管理，切换开关使用已有会话授权。

写入前核对 FX、磁盘、SSH 端点、Guest boot、当前状态和授权。保存完整接口快照，修改四项配置并保留其他接口的原值。特权命令还核对接口和值是否漂移，以及游戏是否空闲。读取验证后更新界面。失败时按真实残留值展示，原有身份绑定收据及有界恢复保留。运行时设置可能随 SteamOS 重启改变。此开关的范围是 SteamOS Guest。

## English

**Network** shows Mac IPv4 UDP STUN measurements when an approved node responds. The mapped IPv4 is looked up offline. Automatic selection tries the closest approved region first, using verified destination city coordinates when available and country representative coordinates otherwise. Manual selection stays within the chosen region. An owned or permitted custom endpoint is saved locally and is available only by explicit choice. A Guest check is on demand over the authenticated connection. These results describe the tested paths and are advisory for launch.

**SteamOS IPv6** reads and writes the four existing Guest settings through the verified connection. The transaction reuses the established authorization and validates the resulting local values.

**Catalog maintenance** uses the existing Native CI workflow weekly and on dispatch with `stun_maintenance=true`. It imports the full eligible Tailscale DERP IPv4 STUN directory and merges it with the explicit candidates. It sends one Binding request per newly approved endpoint that lacks existing validation and keeps the checked-in approvals and last valid directory on source failure. Twilio publishes free unlimited STUN lookups and documents its fixed edge names. Repeated probes use only enabled targets and honor their minimum intervals.

[Twilio STUN policy](https://www.twilio.com/en-us/stun-turn) · [Official Twilio regions](https://www.twilio.com/docs/stun-turn/regions) · [Tailscale candidate directory](https://controlplane.tailscale.com/derpmap/default) · [Linux IPv6 sysctl semantics](https://www.kernel.org/doc/html/latest/networking/ip-sysctl.html) · [STUN RFC 8489](https://www.rfc-editor.org/rfc/rfc8489.html) · [Historical network audit](audits/HOST_NETWORK_AND_MULTIPLAYER_AUDIT_20261130.zh-CN.md)
