#!/usr/bin/env bash
# 第 4 章 4.3.1 の事前セットアップ: 私設レジストリ（registry:2.8.3、:15000）を Docker Compose で起動する。   使い方: ./ch04_a_phost_setup.sh
# やり直すときは、ch04_b_phost_down.sh で片付けてから。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"

check_env --host phost --groups --services "docker" --cmds "docker" --net "registry-1.docker.io auth.docker.io"

log_phase "[phost] 私設レジストリを起動（lab/compose.yml の registry）"
lab_compose --profile registry up -d
wait_until "私設レジストリ（:15000）の応答" 60 http_ok http://127.0.0.1:15000/v2/

echo "OK: 第4章の準備ができました。本編 4.3.2 へ進んでください"
