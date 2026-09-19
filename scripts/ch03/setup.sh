#!/usr/bin/env bash
# 第3章事前セットアップ — Docker と私設レジストリ
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LAB_COMPOSE="$(cd "${SCRIPT_DIR}/../lab" && pwd)"

sudo systemctl enable --now docker
sudo setfacl -m "u:$(id -un):rw" /var/run/docker.sock 2>/dev/null || true
docker info >/dev/null 2>&1 || sudo docker info >/dev/null

echo "==> [ch03/setup] registry (:15000)"
cd "${LAB_COMPOSE}"
docker compose --profile registry up -d 2>/dev/null || sudo docker compose --profile registry up -d

echo "OK: ch03/setup"
