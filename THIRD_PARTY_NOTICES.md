# Rights and provenance

This is an unofficial launcher. HELLDIVERS 2 and related marks belong to their respective owners. No official endorsement is claimed. No official game artwork, fonts, runtime binaries, accounts, credentials or Guest images are bundled. The tactical graphic is code-drawn geometry.

The Dashboard illustration in `native-app/Assets.xcassets/HelldiverHero.imageset` is the user-supplied generated soldier image provided for integration on 2026-11-02. It is bundled unchanged, with layout gradients applied in SwiftUI. This records the supplied source and requested use; it does not claim a separate third-party redistribution license or ownership of depicted marks.

The sidebar uses five PNGs supplied by the user in HD2_Separate_Assets.zip on 2026-12-04 (SHA-256 d10e41d823f42f25f2531b776873732bd4a644f2265184e55ac0cca60363b50c). The kit documentation identifies them as independent layers derived from a generated concept, including an approximation of the HELLDIVERS 2 mark. The launcher displays the supplied winged logo, FX badge, soldiers and flag, and the Super Earth crest and wordmark. The file bytes retain the supplied resolution and transparency. The App blends the artwork edges in SwiftUI. All depicted marks remain subject to their respective rights.

A project-wide source license has not been selected. Do not assume redistribution rights beyond the rights actually granted by each owner. The read-only Core snapshot is pinned in the legacy-script submodule; its historical provenance and unresolved licensing notes remain in that archive.

Sparkle 2.10.1 is integrated from the official sparkle-project/Sparkle package, pinned by Package.resolved. Its license and bundled third-party notices are retained in [Sparkle-LICENSE.txt](native-app/Localization/en.lproj/Sparkle-LICENSE.txt) and copied into the App resources. This dependency license does not grant a project-wide license to the Launcher.

The shared `SuperEarthSpaceHeader` artwork was supplied by the user for integration on 2026-11-02. The official project AppIcon was supplied on 2026-11-03 as a 1254×1254 PNG, then proportionally resized into macOS AppIcon slots without an additional rounded mask. The documentation icon is copied from a generated size of this same source. These supplied generated assets are not official game artwork licenses or a claim of ownership of related marks. Actual App screenshots render these assets alongside real UI; no generated UI mockup is presented as a runtime capture.

## Mod catalog

Mod names and credits point to the original authors and their [release pages](docs/reports/v1.7.0-mod-manager.md). The launcher draws its own cover illustrations. FX Session Clock, FX Supply HUD and their shared FX HUD Kit component are original HD2FX source in [native-app/Mods](native-app/Mods). They are part of this project. Each contains only its own display code and metadata. The launcher includes no third-party mod archives, artwork, manager code, loader, game resources, translation patches or sound banks. User imports and explicit downloads remain subject to each author’s terms.

The add-ons use published interfaces in [Zer0TheObserver’s MDL3 and Data Hub release](https://github.com/Zer0TheObserver/MDL3-preview/releases/tag/A8FQ). The build script implements a fixed single-resource Stingray layout. The [archive format description](https://github.com/Reroll24/skip-wait/blob/265823b10c2af19a31305b6854fb76383eefbfe8/tools/hd2_archive.py) credits MrChengl11 and BingusSharedLoader. [Reroll24’s project](https://github.com/Reroll24/skip-wait/blob/265823b10c2af19a31305b6854fb76383eefbfe8/LICENSE) is MIT-licensed. No third-party packaging module or gameplay code is shipped. For local 7z, RAR and TAR imports the launcher uses the [libarchive](https://github.com/libarchive/libarchive) reader provided by macOS. It distributes no copy of the library or external extraction utilities.

## Host memory references

The host monitor uses Apple Darwin, Mach and Dispatch interfaces. No third-party memory-monitor source, executable or dependency is bundled. Thanks to [Leftovers](https://github.com/arpwal/leftovers), [Auto Pause Mac Apps](https://github.com/fazalrshah/auto-pause-mac-apps), [mac-free](https://github.com/techquestsdev/mac-free), [Dusty](https://github.com/yagcioglutoprak/dusty), [mCLEAN](https://github.com/starbudweiser/mCLEAN) (MIT) and [Boost](https://github.com/Kernel-Hunter/boost) (GPL-3.0) for public reference implementations reviewed for v1.2.8.

## RF FEX reviewed payload

The reviewed v1.0.7 candidate pins StonkGuy/FEX commit `87c57f0a5f2a0e87c6b994e9d91f72ac6d512ab8` and the historical PR20 core RF patch (SHA-256 `85999c4f3a82063c66095d5315a661f0eed8369ed7b4b03191ed5dc8521d7926`). The patch retains its original author and attribution. FEX is MIT licensed; the license is bundled as `LICENSE-FEX.txt`. The recovered Steam wrapper and unused `unshare.py` were excluded because no authoritative redistribution grant was established; the candidate uses a project-owned wrapper instead. The exact rights/provenance distinction and dependency notices are recorded in [the RF audit](docs/audits/RF_FEX_Redistribution_Audit.md) and [license inventory](docs/audits/Third_Party_License_Inventory.md). Source: https://github.com/StonkGuy/FEX/pull/20 .

## Proton-JE 11.0-20261014-3

The reviewed archive is the unmodified upstream release asset from `jegglest/proton-je`, tag `proton-je-11.0-20261014-3`, commit `a69793ad2c48dbdf0299e5ef3264b99edb96eeda`. It is 348,245,820 bytes, SHA-256 `aa5430696ca39451299e2f007ef652bc030e6419242776343d48947e21827485`, and upstream SHA-512 `fca903662898b5b117c926a7fa52f8053ff3c099a687c16851b15a81b2ad69bdecc4305962e67ddce2d0ec682c80ceffe59d601878894ef70a43529364747f25`.

The archive retains its consolidated `LICENSE` and `LICENSE.OFL`. Proton's top level is BSD-3-Clause and the archive includes components under LGPL, MPL, zlib, MIT, BSD, SIL OFL and other recorded terms. Any public binary distribution must include the corresponding-source archive fixed by `native-app/Resources/proton-je-11.0-20261014-3-source-lock.json`; external source links alone are not counted as completion of that obligation. See [the Proton-JE audit](docs/audits/Proton_JE_Redistribution_Audit.md) for the exact release identity and remaining Stable gates.

## Proton-FX Compatible

The signed App contains `Contents/Resources/Compatible.zip`. It includes the
[Proton-FX installer sources](https://github.com/LSJOP/Proton-FX), license,
notices and the [v0.3.2 Wine module and source information](https://github.com/LSJOP/Proton-FX/releases/tag/v0.3.2).
See `Wine-COPYING.LIB`, `wine-source.txt` and `THIRD_PARTY_NOTICES.md` inside
the archive. The exact installer revision and input hashes are pinned in
`script/stage_compatible.py`. DXMT and WineMetal are supplied by the installed FX.

## Super Earth city banner

`SuperEarthCityCinematic.png` is the user-approved Plan A AI-generated concept artwork, supplied without the blue arc. The original supplied PNG is stored in the Xcode asset catalog. The Dashboard displays it with proportional clipping. Provenance and reference inventory are recorded in [Dashboard UI V002](docs/design/Dashboard_UI_V002/README.md). This concept artwork has no official game-art attribution.

## Super Earth command emblem

`super_earth_command_emblem.png` is the user-approved AI-generated gold emblem delivered as a transparent PNG attachment. The checked-in image retains the supplied attachment bytes. The original generation filename was unavailable on the Mac.


## Beta.9 red theme and original V2 sounds

Beta.9 leaves the previously shipped artwork bytes unchanged. The three new red scenes are independently drawn from vector geometry and color gradients in [the source generator](docs/development/generate-beta9-original-red-art.py), without external footage, game art, official logos or fonts. The red FX badge and silver command insignia use independent SwiftUI geometry, not recolored game marks. Their actual App screenshots and previews are based only on these release resources and the unchanged earlier set. Generated illustrations supplied for private review, unverified logo recolors and their derived captures are excluded.

The owner-directed V2 WAV set contains only original procedural synthesis, with no game recordings or external samples. No original game audio is bundled; the separate V3 research report links to public research only.

## Beta.10 approved art and audio

The project owner confirmed the new standalone illustrations and theme previews were created by the project, including GPT-assisted work, and approved their use in public source, documentation and screenshots, releases, installers and signed updates. The flag scene and fleet city scene are exact bytes from the owner's subsequent attachments; the sidebar and two previews and static grid come from the supplied V2 project pack. Exact source hashes and size are pinned in [the Beta stage gate](native-app/script/stage_beta_theme_artwork.py). No official game art or extracted game audio was acquired for this release.

HELLDIVERS is a registered trademark of Sony Interactive Entertainment LLC and related companies. Related insignia and branding retain their respective third-party rights. The crest and FX wordmark use the existing project-supplied catalog source bytes and a runtime tint in Annihilation; neither a tint nor the project owner's artwork authorization grants any third-party brand ownership or implies official endorsement. The original white sidebar brand asset is unchanged. This remains an unofficial community tool.

The user-provided V3 sound ZIP (SHA-256 `1611324f415c4521470b1d1baa9bf5fef54d5f2b4106d3c75e4566bdce6013e0`) describes eight procedural WAVs with no game samples or external recordings. The Beta.10 candidate uses only those WAVs, validated byte-for-byte. No research audio, archive, generator or preview mix is bundled. Beta.9 is unchanged.

## UDP egress geolocation

The bundled IPv4 country ranges are adapted from [DB-IP Country Lite, December 2026](https://db-ip.com/db/download/ip-to-country-lite) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The input SHA-256 is `903c1c7f052b5a42683c5b81190b4017a1f6356de6950fe7ef6218960684792d`. The build filters to IPv4 and encodes ranges in a memory-mapped binary. Country representative points derive from [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/) public-domain 1:10m country data. The input SHA-256 is `239eec57ac17f100a11e2536cffc56752c318b50ae765b0918ff7aab4ce8f255`. Regenerate with `script/geoip_country.py`.

## Beta 1.6.1 visual layer

[Vortex 1.0.6 by Paul Hudson](https://github.com/twostraws/Vortex/tree/6c01f073c48bc718fed1a97e859eee7bd9914cb8) supplies the SwiftUI particle engine. It is pinned to the exact revision in Package.resolved and its MIT notice is [bundled with the application](native-app/Resources/Vortex-LICENSE.txt). Border flow is implemented with native SwiftUI and does not use a recording, video, or upstream artwork.

The Annihilation bridge is the exact image supplied by the project owner for this upgrade (SHA-256 `2c84f2904349651d16b1929c9c16f0800d6177bed5a08aa7c493c81f76aeb9d5`). The Super Earth bridge was independently produced for this project with GPT-assisted image generation, based on a broad tactical bridge composition but different geometry, unmarked decoration and warm gold/blue-planet colors (SHA-256 `0c2cfef8e056f76db8cb6b40eb525a92e17c94b6b49b5296809a68c239d19695`). No official image is embedded in the new gold bridge. Existing game-related marks retain their original ownership; neither these visuals nor the launcher imply affiliation or endorsement.
