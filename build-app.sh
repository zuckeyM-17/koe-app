#!/bin/zsh
# Koe.app を dist/ に組み立てる。使い方: ./build-app.sh
set -euo pipefail
cd "$(dirname "$0")"

# KOE_SWIFT_FLAGS: swift build に追加で渡す引数（通常は不要）
flags=(-c release ${=KOE_SWIFT_FLAGS:-})
swift build "${flags[@]}"
bin_dir="$(swift build "${flags[@]}" --show-bin-path)"

app="dist/Koe.app"
command rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/Koe" "$app/Contents/MacOS/Koe"
cp Info.plist "$app/Contents/Info.plist"

# 署名の識別子を固定する（アドホック署名なので、再ビルドすると権限の再許可が必要になることがある）
codesign --force --sign - --identifier local.koe "$app"
echo "できました: $PWD/$app"
