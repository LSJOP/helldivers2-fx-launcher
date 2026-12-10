# Beta.10｜真实游戏原声研究：本机边界与已确认的公开索引

## 已执行（不含游戏音频字节）

- 本机：检查宿主 Steam 与已挂载 Thunderbolt2TB 的 SteamLibrary 常规 steamapps 位置。两目录存在，但都没有 553850 的 manifest 或游戏安装目录。测试 FX 应用存在；检查时测试 FX VM 不在线、未见 SteamOS 宿主挂载。没有启动 FX、登录 Guest、挂载磁盘或检查已停用旧盘；没有触碰游戏文件、设置、反作弊或凭据。Beta.8 的独立盘已进舰桥属于历史证据，不等于 Beta.10 从该盘成功读取真实文件。
- 核对 [此 Steam AppID 指向的 SIE EULA](https://store.steampowered.com/eula/553850_eula_0) §1.4(b)(g)(h) 与 §3.4：私下正常游玩许可不可推断成对独立音频资产进行复制、逆向分析或绕过的授权。内建分享例外的适用范围不同。在当前没有明确授权或其他已核实许可依据时停止在公开元数据；不主张任何国家的法律例外或对其适用性下结论。社区工具的 BSD 许可不授权游戏素材。无私下或公开声轨复制、切片、上传、分发。
- 从作者的 [Filediver](https://github.com/xypwn/filediver) 说明核对实际工具类别：Stingray 资源解析、Wwise BNK/WEM；这是候选工具，不是官方资产授权或当前版本验证。未安装/执行社区代码，未下载他人打包的银行库或音频。继续沿用 Beta.9 所核对的开发者访谈与 Wwise/Stingray 研究。
- 对 [Dekr0 元数据 SQLite 发布件](https://github.com/Dekr0/hd2_audio_db/releases/tag/v.0.0.1-alpha) 的单个 hd_audio_db.db 实际做只读查询；SHA-256 `cbfb8264f6f4af337321aaaa331f20bffc36fdf4124afa610809837e12021831`。查询 archive/name 两表，并以逗号分隔的完整 archive ID 字段对 source 表 27,270 条做精确匹配，不把部分字符串算匹配。只保留统计及源链接；未读取转录表、未取游戏声音。与 Beta.9 的名称哈希线索性质不同，这里得到社区数据库两个独立归档和来源计数。

| 公开标签 | 社区数据库归档 ID | 关联来源 ID 数 | 只关联此归档 | 证据边界 |
| --- | --- | ---: | ---: | --- |
| content/audio/menu | 2e24ba9dd702da5c | 1,060 | 575 | 旧社区数据的关联，并非具体游戏事件 |
| content/audio/menu | 83fa1822be1891ab | 493 | 0 | 485 个与上一行重叠 |
| content/audio/ui_ship、content/audio/ui_mission | 此版 SQLite 无匹配 | — | — | Beta.9 社区名称索引存在桶名称，但无此快照归档映射 |

全库有归档、名称、来源及语音转录元数据，但没有菜单动作对应的 Wwise 事件表，也没有这些事件的媒体波形、时长和游戏版本实机绑定。不能把两条归档 ID 或历史名称哈希当作触发 ID；按钮、悬停、返回、设置、战术终端、选任务、新动画等本轮均未完成事件映射。没有实际原声文件，无法定量比较原声与原创、不制作“按原声测量优化”的 V4 或原声试听合集。
