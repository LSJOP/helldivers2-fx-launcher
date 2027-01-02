# 网络诊断与系统 IPv6 · Network diagnostics and system IPv6

## 总览网络详情

v1.9.0 分开显示 HELLDIVERS 2 服务、Steam、UDP 和已连接 FX 的观测。网络状态仅供参考，不阻止启动。缺少有效回包或对局数据时保留未知状态和趋势空缺。地区测速移到详细诊断，NAT 映射、出口位置和探测往返时间只描述所测路径，不能据此判定队友延迟、整队掉线原因或某个加速器的收益。

前台概览与网络详情的常规采样间隔分别为 120 秒和 60 秒。主动查看地区对照时可短时缩短到 5 秒，仍遵守节点限制及失败退避。不同诊断项目有各自的冷却时间。启动游戏后暂停主动采样，保留网络路径变化和手动标记。结束后可回看最近 8 次游戏记录。启动器保留标准 FX 网络后端。

## 异常时间线

不连接 NAS 也可以标记掉线。在「网络 → 详细网络诊断 → 异常时间线」中，可选取本地 FX Network Center 记录器生成的 `dashboard.json` 作对照。仅使用当前用户私有目录内权限受限、非链接且未过期的文件。连接期间每 5 秒检查本地文件，过期后不再显示旧读数。标记先保存在本机，记录器可用时才写入它的私有目录。可随时断开，重启后需重新选择。对照数据不决定游戏是否在运行。

## Mac 系统 IPv6

查看状态不会更改设置。退出游戏后，在网络详情中选择操作并确认，按 macOS 提示授权。只处理支持的物理网络服务。关闭前保存原配置，写入后回读。恢复仅适用于仍与备份匹配的服务。配置不一致时跳过冲突项。没有可用备份时，如提供「自动」选项，它采用自动配置，无法还原原有手动参数。此操作影响 Mac 上共享该网络服务的应用。回滚到旧版前可先在这里恢复。

## SteamOS IPv6

原有 SteamOS 本地事务及其身份校验、快照和恢复与 Mac 系统设置分开处理。总览中的系统 IPv6 控件只修改 Mac。Guest 诊断仅按需复用经过认证且空闲的会话，探测不会改写系统网络。

## English

The Dashboard separates game services, Steam, UDP and FX evidence. Regional tests are available under detailed diagnostics. Each measurement applies to its destination. Missing samples leave gaps. A probe cannot identify the cause of a disconnect, establish a player's RTT or block game launch. FX retains the standard backend.

The foreground sampler normally runs every 120 seconds on the overview and every 60 seconds in details. Regional comparisons can temporarily use five-second intervals subject to endpoint limits. Active sampling pauses during play. Mark disconnects and review path changes across the last eight sessions.

The timeline works without a NAS. To compare observations, select a fresh, private local `dashboard.json` from FX Network Center. The launcher checks the selected file every five seconds and drops stale readings. It saves your marker locally before forwarding a marker to an available recorder's private directory. Disconnect at any time. Selection lasts for this process only.

System IPv6 applies to supported physical network services on your Mac. Reading it is passive. Quit the game before changing it. Confirm the action and authorize it in macOS. Disabling saves settings first and verifies the result. Restore skips externally changed services. Automatic configuration, when offered without a matching backup, cannot reconstruct manual values. Other apps on the same service are affected. Restore before downgrading if needed. Guest diagnostics use the authenticated idle session on demand. SteamOS has a separate configuration and recovery path.

**Catalog maintenance** uses the existing Native CI workflow weekly and on dispatch with `stun_maintenance=true`. It imports the full eligible Tailscale DERP IPv4 STUN directory and merges it with the explicit candidates. It sends one Binding request per newly approved endpoint that lacks existing validation and keeps the checked-in approvals and last valid directory on source failure. Twilio publishes free unlimited STUN lookups and documents its fixed edge names. Repeated probes use only enabled targets and honor their minimum intervals.

[Twilio STUN policy](https://www.twilio.com/en-us/stun-turn) · [Official Twilio regions](https://www.twilio.com/docs/stun-turn/regions) · [Tailscale candidate directory](https://controlplane.tailscale.com/derpmap/default) · [Linux IPv6 sysctl semantics](https://www.kernel.org/doc/html/latest/networking/ip-sysctl.html) · [STUN RFC 8489](https://www.rfc-editor.org/rfc/rfc8489.html) · [Historical network audit](audits/HOST_NETWORK_AND_MULTIPLAYER_AUDIT_20261130.zh-CN.md)
