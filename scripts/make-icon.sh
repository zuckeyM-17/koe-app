#!/bin/zsh
# アプリアイコン（Resources/AppIcon.icns）を作り直す。意匠は scripts/make-icon.swift にある。
# 生成物はリポジトリに入れてあるので、意匠を変えたときだけ実行すればよい。
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d)"
trap 'command rm -rf "$WORK"' EXIT

swiftc -O -o "$WORK/make-icon" scripts/make-icon.swift
"$WORK/make-icon" "$WORK/AppIcon.iconset"
mkdir -p Resources
iconutil -c icns "$WORK/AppIcon.iconset" -o Resources/AppIcon.icns
echo "できました: Resources/AppIcon.icns"
