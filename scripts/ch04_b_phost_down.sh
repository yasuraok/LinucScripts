#!/usr/bin/env bash
# 第4章の片付け — phost 用。この章（Docker・Compose・私設レジストリ）が作ったものだけを片付ける。
#   消す: 私設レジストリのコンテナとネットワーク（Compose の lab プロジェクト）、実習 4-2 の Compose が作ったネットワーク
#   残す: コンテナイメージ（取得とビルドに時間がかかるため）、~/lab3ps/ch04 の作業ファイル
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --services "docker" --cmds "docker"

echo "==> [phost] 私設レジストリを停止して削除"
(cd "${SCRIPT_DIR}/lab" && docker compose --profile registry down)

# 実習 4-2 の docker compose run が、~/lab3ps/ch04 のプロジェクト名（ch04）でネットワークを作る
if docker network inspect ch04_default >/dev/null 2>&1; then
  echo "==> [phost] 実習 4-2 の Compose のネットワークを削除"
  docker network rm ch04_default
fi
echo "OK: 第4章の片付けが済みました"
