#!/usr/bin/env bash
# 验证新版能满足上版的身份要求，而不是只验证两个版本各自的签名。
set -euo pipefail
previous=${1:?请传入上版 Glint.app}
update=${2:?请传入新版 Glint.app}

codesign --verify --strict "$previous"
requirement=$(codesign -d -r- "$previous")
requirement=${requirement#designated => }
if [[ "$requirement" == *cdhash* ]]; then
    echo '签名身份绑定了单次构建，更新会导致录屏授权失效。' >&2
    exit 1
fi
codesign --verify --strict -R="${requirement}" "$update"
