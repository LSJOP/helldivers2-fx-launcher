# SteamOS network settings and diagnostics

## 总览网络详情

点击总览的「网络」卡片可查看探测延迟、丢包率、抖动、实际出口、UDP 探测记录、Mac 与 SteamOS 路径以及 Steam / PlayFab 服务可达性。手动刷新复用应用级监测。网络结果仅供参考，游戏启动独立执行。联机灯为绿色时表示当前探测覆盖的基础 IPv4、UDP 和必要的 SteamOS 路径通过。Steam 登录和真实匹配以游戏内实测为准。

宿主每 5 秒并行验证公网出口与 UDP STUN。有明确代理配置时验证代理与原生套接字路径，证据不足时保留未知。STUN 使用随机事务 ID 校验回复，可在主节点结果不确定时试用备用。得到有效响应才记录延迟，确认探测失败才计入丢包，端点异常或代理无法验证保留灰色。SteamOS 路径和服务可达性复用现有 SSH，按连接和路径变化、手动刷新及低频刷新获取。连接中断或目标变化后丢弃旧范围的状态。

延迟统计针对探测节点。趋势范围支持 1、5、10、15、30 和 60 分钟，默认 5 分钟并保留选择。图表和 UDP 记录共享内存中的 720 个周期，UDP 记录固定展示 5 分钟。断网、休眠和失败以断点呈现。当前质量用独立的 5 分钟窗口，路径或探测目标变化时分段。NAT 探测会检查 RFC 5780 能力。当前公共节点的映射、过滤和穿透结果保持未验证。

## SteamOS IPv6

「SteamOS IPv6」位于总览网络详情底部。选择已有 FX 与 SteamOS 会话后自动读取 `all`、`default`、`eth0`、`lo` 的运行时 `disable_ipv6`。0 允许，1 禁用。配置不一致时单独显示状态。无法验证连接时停用控制。SSH 和 sudo 凭据由设置页管理，切换开关使用已有会话授权。

写入前核对 FX、磁盘、SSH 端点、Guest boot、当前状态和授权。保存完整接口快照，修改四项配置并保留其他接口的原值。特权命令还核对接口和值是否漂移，以及游戏是否空闲。读取验证后更新界面并刷新网络。失败时按真实残留值展示，原有身份绑定收据及有界恢复保留。运行时设置可能随 SteamOS 重启改变。此开关的范围是 SteamOS Guest，出口协议以网络探测结果为准。

## English

Select **Network** on the Dashboard for probe latency, packet loss, jitter, the observed egress protocol, UDP history and separate Mac and SteamOS paths. Network evidence is advisory. Service checks measure TLS reachability. The chart and five-minute UDP strip share a bounded history and leave gaps for missing results.

**SteamOS IPv6** uses the selected FX instance and its authenticated SteamOS connection. The Dashboard reads four Guest runtime settings on connection. A change reuses the established authorization, snapshots the current settings, verifies the result, and refreshes the network observation. Mixed and unverified states remain visible. Manage connection credentials in Settings.

[Linux IPv6 sysctl semantics](https://www.kernel.org/doc/html/latest/networking/ip-sysctl.html) · [STUN RFC 8489](https://www.rfc-editor.org/rfc/rfc8489.html) · [Historical network audit](audits/HOST_NETWORK_AND_MULTIPLAYER_AUDIT_20261130.zh-CN.md)
