#!/bin/bash
set -euo pipefail
[[ ( $# -eq 1 || ( $# -eq 2 && "$2" == --standalone ) ) && -n "$1" && ! -d "$1" && ! -L "$1" ]] || { echo 'Usage: build.sh <output-binary-path> [--standalone]' >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd -P)
version=$(cat "$here/VERSION")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-(beta|dev)\.[0-9]+)?$ ]] || exit 2
mkdir -p "$(dirname "$1")"
tmp=$(mktemp -d "$(dirname "$1")/.hud-build.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT
printf 'enum Build { static let version = "%s" }\n' "$version" > "$tmp/Version.swift"
flags=(-O)
if [[ $# == 2 ]]; then flags+=(-D HUD_STANDALONE); fi
swiftc "${flags[@]}" -swift-version 6 -target arm64-apple-macos14 -parse-as-library \
  "$here"/Sources/*.swift "$tmp/Version.swift" -o "$tmp/FXPerformanceHUD"
codesign --force -s - --identifier com.lsjop.helldivers2fx.mod.performance-hud "$tmp/FXPerformanceHUD"
codesign --verify --strict "$tmp/FXPerformanceHUD"
mv -f "$tmp/FXPerformanceHUD" "$1"
