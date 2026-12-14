#!/bin/zsh
# Koe の署名に使う自己署名の証明書を作り、ログインキーチェーンに登録する（最初に 1 回だけ実行）。
#
# アドホック署名だとビルドのたびに別のアプリと見なされ、アクセシビリティの許可が外れる。
# 固定の証明書で署名すれば、ビルドし直しても同じアプリとして扱われる。
set -euo pipefail

name="Koe Local Signing"
keychain="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning | grep -q "\"$name\""; then
    echo "証明書「$name」はすでに登録されています。"
    exit 0
fi

work="$(mktemp -d)"
trap 'command rm -rf "$work"' EXIT

cat > "$work/cert.conf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

# macOS 付属の openssl（LibreSSL）を使う。Homebrew の OpenSSL 3 が作る .p12 は security で読めないことがある
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -config "$work/cert.conf" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
pass="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
    -name "$name" -out "$work/koe.p12" -passout "pass:$pass"

# -x: 秘密鍵を取り出せないようにする / -T: codesign からの利用を許可する
security import "$work/koe.p12" -k "$keychain" -P "$pass" -x -T /usr/bin/codesign

# 実際に署名できるかを試す
cp /usr/bin/true "$work/probe"
if codesign --force --sign "$name" "$work/probe" 2>"$work/error.log"; then
    echo "登録できました。次回の ./build-app.sh から「$name」で署名します。"
else
    echo "証明書は登録しましたが、署名に失敗しました:" >&2
    cat "$work/error.log" >&2
    exit 1
fi
