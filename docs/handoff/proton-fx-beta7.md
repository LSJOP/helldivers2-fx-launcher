# Proton-FX Compatible handoff: launcher Beta.7 / FX 1.10.1

Status: **blocked on a trusted, matching Proton-FX candidate**. Prepared from previously captured M4 Pro evidence; no game rerun, new install, private artifact download, or code change to Proton-FX was made for this report. Actual handoff: [Proton-FX issue #2](https://github.com/LSJOP/Proton-FX/issues/2); no maintainer response or compatible candidate is inferred.

## Reproduction and evidence

Use an isolated test image on the M4 Pro (macOS 27.2.1 arm64, signed FX 1.10.1, SteamOS 0.4.5). Do not reuse the user’s original image or overwrite the known-working Proton-JE profiles. See the [pinned launcher real-device audit](https://github.com/LSJOP/helldivers2-fx-launcher/blob/57f30e398792afc304e92b8ef5228dc8ac342468/docs/reports/v1.6.0-beta.5-AUDIT.md#m4-pro-follow-up-isolate-the-dormant-dx11-prefix-without-altering-it).

| Operation and conditions | Actual outcome |
| --- | --- |
| From idle authenticated Guest, switch JE → installed Proton-FX Compatible `0.3.0` | Switched to `proton-fx-compatible-reclaim` in 12,605 ms; one SSH authentication and 53 Proton-FX files verified. This was a tool change, not gameplay acceptance. |
| Start HELLDIVERS 2 through its ordinary Steam route with the existing `0.3.0` tool | Fast path detected the game process at 25,059 ms, with one SSH attempt/authentication/master reuse and no component maintenance operations reported. Proton-FX and DXMT were observed in use. The title displayed its unexpected-error dialog before the bridge. No crash dump was captured; the cause is unknown. |
| On the same isolated image, request signed Proton-FX Compatible `0.3.2` | Installer refused after 79,732 ms: `proton_fx_deployment_failed`. Read-only analysis found the layer mismatches below. This is a verified cause of install refusal, not an explanation of the separate `0.3.0` crash. |
| Repeat maintenance on launcher Beta.6 with the same signed contract and FX layer | Scoped preflight refused at 12,562 ms with `proton_fx_layer_mismatch`, before downloading the large JE dependency or installing. Existing `0.3.0` and rollback data were preserved. |
| Switch Proton-FX → JE; separate JE controls | Restored JE thin mapping in 22,181 ms with one SSH authentication. Both JE DX11/DXMT and JE DX12/Vulkan reached the bridge, accepted movement/menu input, and exited normally. These results do not qualify Proton-FX. |

### Signed layer mismatch

| Renderer file | Observed signed FX 1.10.1 SHA-256 prefix | Required Proton-FX 0.3.2 SHA-256 prefix |
| --- | --- | --- |
| `x86_64-windows/dxgi.dll` | `870781f7…` | `3f203e56…` |
| `x86_64-windows/winemetal.dll` | `8ee1d518…` | `6d6c5bea…` |
| `x86_64-unix/winemetal.so` | `4e89e257…` | `187eb376…` |

Observed values are prefixes from the prior launcher audit, not new reads. The full expected digests are in the [immutable 0.3.2 manifest](https://github.com/LSJOP/Proton-FX/blob/477a90fef284b99136b3ba17eac39310ca0e26b2/manifests/compatible.json#L216-L227); [the upstream assembler verifies renderer-file digests](https://github.com/LSJOP/Proton-FX/blob/477a90fef284b99136b3ba17eac39310ca0e26b2/scripts/assemble_compatible.py#L72). The [Beta.6 preflight and fixture commit](https://github.com/LSJOP/helldivers2-fx-launcher/commit/3e0d1aa161d0dd7114b2932081bb39bc5ba0548e) is a launcher change, not a Proton-FX compatibility fix.

## Upstream candidate check (2026-12-08, 07:03 UTC)

- [Releases](https://github.com/LSJOP/Proton-FX/releases) still list published `v0.3.2` (Latest) and `v0.3.1` only; direct remote tag/ref lookup shows no `v0.3.3` tag.
- Upstream [`dev/core` at `0132029`](https://github.com/LSJOP/Proton-FX/commit/01320299724dbc5fb29ddec2bb3a8021303429e9) documents a [private staged `v0.3.3` candidate](https://github.com/LSJOP/Proton-FX/blob/01320299724dbc5fb29ddec2bb3a8021303429e9/PROJECT_STATUS.md#v033-integration--2026-12-04) with host/ABI evidence and 53 component checks; the same revision retains the [three old locked renderer digests](https://github.com/LSJOP/Proton-FX/blob/01320299724dbc5fb29ddec2bb3a8021303429e9/manifests/compatible.json#L216-L227). This does not qualify the private stage for FX 1.10.1 gameplay or public deployment.
- The only open Proton-FX PR at the check was [FXFG host work #1](https://github.com/LSJOP/Proton-FX/pull/1), not a signed Compatible release candidate. No publicly available, production-trusted Compatible candidate for this FX 1.10.1 layer was verified.

## Ownership and acceptance gate

1. Proton-FX core: independently reproduce on the signed FX 1.10.1 layer, record full actual hashes and ABI compatibility, and build/check the matching candidate from upstream-owned source. Do not simply substitute hashes or rename unrelated components. Provide a trusted signed manifest and exact candidate/artifact provenance with installation, migration and rollback contract.
2. Launcher: keep validation, explicit version detection, scoped deployment, Steam tool selection/prefix separation, and verified rollback. Keep the current preflight rejection until an independently trusted contract matches; do not touch the known-working JE environment or alter Proton-FX core components here.
3. After a trusted candidate exists: use the isolated M4 Pro image for the smallest useful run, recording exact source, artifact digest, profile and loaded modules. Check approved installation, scoped AppID tool selection, ordinary Steam launch to an interactive bridge, movement, menu, ordinary exit, and return to the prior JE mapping/prefix. Record process detection separately from bridge timing; do not infer gameplay from CI or synthetic renderer checks.

Public handoff contains the recorded technical evidence only; it does not include machine paths, raw private logs, screenshots, Steam identifiers, tokens or crash dumps.
