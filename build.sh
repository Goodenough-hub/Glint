#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

swift test
swift build -c release

APP="dist/Glint.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/Glint" "$APP/Contents/MacOS/Glint"
cp "Info.plist" "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null
echo "已生成 $APP"
