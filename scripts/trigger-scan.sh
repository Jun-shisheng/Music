#!/usr/bin/env bash
# 通过 Subsonic startScan 接口让 Navidrome 立即扫描曲库
# 用法：bash scripts/trigger-scan.sh
# 依赖 .env 中的 SUBSONIC_URL / SUBSONIC_USER / SUBSONIC_PASS
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a
fi

: "${SUBSONIC_URL:=http://127.0.0.1:4533}"
: "${SUBSONIC_USER:?请在 .env 中设置 SUBSONIC_USER}"
: "${SUBSONIC_PASS:?请在 .env 中设置 SUBSONIC_PASS}"

salt="$(date +%s)$$"
if command -v md5sum >/dev/null 2>&1; then
  token="$(printf '%s%s' "$SUBSONIC_PASS" "$salt" | md5sum | cut -d' ' -f1)"
else
  token="$(printf '%s%s' "$SUBSONIC_PASS" "$salt" | md5 -q)"
fi

resp="$(curl -fsS "${SUBSONIC_URL%/}/rest/startScan?u=${SUBSONIC_USER}&t=${token}&s=${salt}&v=1.16.1&c=personal-music&f=json")"
echo "$resp"
case "$resp" in
  *'"status":"ok"'*) echo "已触发扫描。" ;;
  *) echo "请检查返回信息（常见原因：用户名/密码错误、服务未启动）。" >&2; exit 1 ;;
esac
