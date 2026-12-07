#!/usr/bin/env bash
# 第4章の事前セットアップ — 私設レジストリ（registry:2.8.3、:15000）を Docker Compose で起動する
# やり直したいとき: ch04_b_phost_down.sh で片付けてから、もう一度実行する。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LAB_COMPOSE="${SCRIPT_DIR}/lab"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --services "docker" --cmds "docker" --net "registry-1.docker.io auth.docker.io"

docker info >/dev/null || { echo "FAIL: docker デーモンに接続できません" >&2; exit 1; }

echo "==> [ch04/setup] registry (:15000)"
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

echo "OK: ch04/setup"
