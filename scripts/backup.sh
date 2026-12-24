#!/usr/bin/env bash
# 备份 Navidrome 与 lxserver 的数据目录到 backups/
# 音乐文件（music/）请另行用 rsync/网盘备份，体积较大不在这里打包
# 用法：bash scripts/backup.sh
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p backups
ts="$(date +%Y%m%d-%H%M%S)"
out="backups/data-${ts}.tar.gz"

tar -czf "$out" navidrome-data lxserver/data
echo "已备份到 $out"
echo "提示：music/ 与 .env 需自行妥善备份（.env 含密码，未打入此包）。"
