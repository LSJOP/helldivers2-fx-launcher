#!/usr/bin/env bash
set -euo pipefail
APP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRODUCTS="${1:-"$APP_ROOT/build/DerivedData/Build/Products/Debug"}"
# Xcode may place the module in a versioned module directory, but always
# exposes its compilation products from the corresponding build directory.
[[ -d "$PRODUCTS/Vortex.swiftmodule" ]] || {
    echo "Pass the pinned Vortex build products directory after compiling Vortex/App." >&2
    exit 1
}
if [[ -f "$PRODUCTS/libVortex.a" ]]; then
    LINK="$PRODUCTS/libVortex.a"
elif [[ -f "$PRODUCTS/Vortex.o" ]]; then
    LINK="$PRODUCTS/Vortex.o"
else
    echo "No compiled Vortex library in the specified products directory." >&2
    exit 1
fi
WORK="$(mktemp -d "${TMPDIR:-/tmp}/hd2-visual-effects.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 -I "$PRODUCTS" \
    "$APP_ROOT/App/DesignSystem/TacticalVisualEffects.swift" "$APP_ROOT/checks/VisualEffectsChecks.swift" \
    "$LINK" -o "$WORK/VisualEffectsChecks"
"$WORK/VisualEffectsChecks"
