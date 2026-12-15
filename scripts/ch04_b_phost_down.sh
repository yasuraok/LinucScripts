#!/usr/bin/env bash
# 第 4 章の終わり（4.3.5 の後）: 私設レジストリと、実習 4-2 の Compose が作ったネットワークを片付ける。   使い方: ./ch04_b_phost_down.sh
# 残すもの: コンテナイメージ（取得とビルドに時間がかかるため）と ~/lab3ps/ch04 の作業ファイル。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"

check_env --host phost --groups --services "docker" --cmds "docker"

log_phase "[phost] 私設レジストリを停止して削除"
lab_compose --profile registry down
# 実習 4-2 の docker compose run は、~/lab3ps/ch04 のディレクトリ名（ch04）でネットワークを作る
if docker network inspect ch04_default >/dev/null 2>&1; then
  log_phase "[phost] 実習 4-2 の Compose のネットワーク ch04_default を削除"
  docker network rm ch04_default >/dev/null
fi

echo "OK: 第4章の片付けが済みました"
