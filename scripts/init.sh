#!/usr/bin/env bash
# 首次初始化：创建数据目录并生成 .env（如不存在）
# 用法：bash scripts/init.sh
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p navidrome-data lxserver/data lxserver/cache music

# Navidrome 容器以 UID/GID 1000 运行；若你的服务器默认用户不是 1000，可改 PUID/PGID
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
  chown -R "${PUID:-1000}:${PGID:-1000}" navidrome-data lxserver/data lxserver/cache music
fi

if [ ! -f .env ]; then
  cp .env.example .env
  echo "已生成 .env —— 请先修改里面的 change-me 项，再执行："
  echo "  docker compose up -d"
else
  echo ".env 已存在，跳过生成。"
fi
echo "目录已就绪：$(pwd)"
