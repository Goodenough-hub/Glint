#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

swift test
swift build -c release

mkdir -p dist
stage=$(mktemp -d dist/.glint.XXXXXX)
trap 'rm -rf "$stage"' EXIT
APP="$stage/Glint.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/Glint" "$APP/Contents/MacOS/Glint"
cp "Info.plist" "$APP/Contents/Info.plist"
cp "Resources/Glint.icns" "$APP/Contents/Resources/"

# 临时签名把身份绑定到本次构建，更新后系统不再认可原有录屏授权。
identity=${GLINT_SIGN_IDENTITY:-Glint Local Code Signing}
if [[ "$identity" == "-" ]]; then
    echo 'Glint 需要固定的代码签名证书，不能使用临时签名。' >&2
    exit 1
fi
codesign --force --sign "$identity" "$APP"
codesign --verify --strict "$APP"
rm -rf dist/Glint.app
mv "$APP" dist/Glint.app
echo "已生成 dist/Glint.app（签名：${identity}）"
