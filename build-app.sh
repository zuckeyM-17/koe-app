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

# 固定の証明書があればそれで署名する。ビルドし直しても同じアプリと見なされ、
# アクセシビリティなどの許可が残る（証明書は ./setup-signing.sh で作る）。
identity="Koe Local Signing"
if security find-identity -p codesigning | grep -q "\"$identity\""; then
    codesign --force --sign "$identity" --identifier local.koe "$app"
else
    codesign --force --sign - --identifier local.koe "$app"
    echo "注意: アドホック署名です。ビルドのたびにアクセシビリティの許可をやり直す必要があります。"
    echo "      ./setup-signing.sh を 1 回実行すると、次回から許可が残ります。"
fi
echo "できました: $PWD/$app"
