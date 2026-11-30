# GE-Proton 11-15 on FX 1.9.17

The FX test image retained its approved JE tool, original DX12 prefix and Steam-managed Runtime 4. The Steam title was mapped briefly to the verified GE x86_64 archive, a separate prefix and isolated DXMT injection paths. The archive passed the published SHA-512 checksum and GitHub asset SHA-256 `d02ff775a640943edbdea1d9b65b0f112e9e590eb317909ab7f0388a166cdeb2`. The tested Wine loader was ELF x86-64. The tool requested Runtime AppID 4183110 and ran on Runtime 4 `4.0.20261021.265997` using pressure-vessel `0.20261007.0`. The archive also has an official aarch64 counterpart. This experiment used x86_64.

| Component | 11-14 → 11-15 |
| --- | --- |
| Valve Wine | `a47c73f52f` → `0be231deb6` |
| FEX source submodule | `490bb02f6e` → `d663eb8ed8`; this test used the image's existing external emulator |
| DXVK | `f90f1bf180` → `1011dd9747` (v3.2) |
| VKD3D-Proton | `71cae091b0` in 11-15 |
| protonfixes | `4e4f13bc11` → `89b49b5c49`; 11-15 requires Python 3.13, present in Runtime 4 |

[Official release](https://github.com/GloriousEggroll/proton-ge-custom/releases/tag/GE-Proton11-15) · [Source comparison](https://github.com/GloriousEggroll/proton-ge-custom/compare/GE-Proton11-14...GE-Proton11-15)

The earlier FX 1.9.15 evidence shows the same `0x0070010000000f` Wine assertion with GE 11-14 in its DX12 and DX11 attempts. On FX 1.9.17, GE 11-15 completed the fresh-prefix Steam installer phase. FEX, Runtime 4 and GE Wine ran. With the sealed FX DXMT payload installed in the GE tool, the AppID 553850 Steam launch reached `start_protected_game.exe` and failed at the same Wine assertion before the game process or D3D11 device appeared. An otherwise identical retry with `PROTON_NO_NTSYNC=1` reported fsync active and reached the same failure. The fault occurred while Wine was handling the launcher syscall. These observations narrow the startup incompatibility to that Wine/FEX boundary. They do not identify a specific faulty call implementation.

The release retains the TEB and killed-thread stack patches, the duplicate-queue follow-up and the stale request-status fix. The two releases use byte-identical copies of the stack and duplicate-queue patches. The stale status fix addresses Wine server-side handle leakage when an inflight request receives a stale file descriptor. The game data path did not run far enough to measure GE memory growth, rendering, audio, physical capture or frame timing. Keep the verified JE configuration in the stable package. [GE patch application](https://github.com/GloriousEggroll/proton-ge-custom/blob/GE-Proton11-15/patches/protonprep-valve-staging.sh#L696) · [Thread-stack fix](https://github.com/GloriousEggroll/proton-ge-custom/commit/3ee12a1b8d543881ed72d36cf3681bdcee49ba51) · [Duplicate queue correction](https://github.com/GloriousEggroll/proton-ge-custom/commit/82731612d05a1a0912f7ec4fdeb8ea0b8919152d)

## 简体中文

GE-Proton 11-15 x86_64 通过官方归档校验，在 FX 1.9.17 既有独立测试镜像上使用单独 Wine prefix 和 DXMT 注入目录。Steam Runtime 4、FEX、Wine 和首次安装脚本均有运行证据。实际仍在 `start_protected_game.exe` 的 Wine 启动链复现 11-14 的同一断言。将 ntsync 改为 fsync 的单变量对照也复现，故障出现在图形初始化之前。11-15 保留终止线程的 TEB、线程栈回收及防止重复入队的修正。游戏进程和设备未出现，无法比较 GE 的内存、声音、麦克风和帧率。稳定组件继续采用已核验的 Proton-JE。
