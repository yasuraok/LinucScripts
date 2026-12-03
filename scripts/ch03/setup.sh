#!/usr/bin/env bash
# 第3章事前セットアップ — Docker と私設レジストリ
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LAB_COMPOSE="$(cd "${SCRIPT_DIR}/../lab" && pwd)"
# shellcheck source=../lib/check-env.sh
source "${SCRIPT_DIR}/../lib/check-env.sh"
check_env --groups --services "docker" --cmds "docker" --net "registry-1.docker.io auth.docker.io"

docker info >/dev/null || { echo "FAIL: docker デーモンに接続できません" >&2; exit 1; }

echo "==> [ch03/setup] registry (:15000)"
cd "${LAB_COMPOSE}"
docker compose --profile registry up -d

# 起動した直後に、応答することまで確かめる
for i in $(seq 1 12); do
  curl -fsS -o /dev/null http://127.0.0.1:15000/v2/ && break
  echo "    registry の応答を待っています (${i}/12)"
  sleep 5
done
curl -fsS -o /dev/null http://127.0.0.1:15000/v2/ \
  || { echo "FAIL: registry (:15000) が応答しません。docker compose --profile registry logs で確認してください" >&2; exit 1; }
echo "    OK: registry (:15000) が応答しています"

echo "OK: ch03/setup"
