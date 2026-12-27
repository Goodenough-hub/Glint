#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# 先运行 swift test，再复用其 GlintCore 模块，替换应用的 main 入口。
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/GlintFocus.XXXXXXXX")
trap 'rm -f "$tmp/focus"; rmdir "$tmp"' EXIT
sources=()
for file in Sources/Glint/*.swift; do
    [[ $file == Sources/Glint/main.swift ]] || sources+=("$file")
done
core=(-I "$bin" -L "$bin" -lGlintCore)
if [[ -d "$bin/Modules" ]]; then
    core=(-I "$bin/Modules" "$bin"/GlintCore.build/*.swift.o)
fi
swiftc -target "$(uname -m)-apple-macos14.0" -package-name glint \
    "${core[@]}" "${sources[@]}" Tests/CaptureFocusTests.swift -o "$tmp/focus"
"$tmp/focus"
