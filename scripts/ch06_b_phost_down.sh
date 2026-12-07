#!/usr/bin/env bash
# 第6章の片付け — phost 用。この章が作った内側 VM（n1・n2）と、fence_virsh 用に登録した SSH 鍵だけを片付ける。
#   消す: n1・n2 の VM とディスク、DOCKER-USER に足した labnet の許可ルール、authorized_keys に足した fence-virsh の公開鍵
#   残す: Debian のクラウドイメージ、第 1 章で作った SSH 鍵と設定
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --cmds "virsh"

# shellcheck source=lib/n1n2.sh
source "${SCRIPT_DIR}/lib/n1n2.sh"
n1n2_destroy

if [[ -f "${HOME}/.ssh/authorized_keys" ]] && grep -q ' fence-virsh$' "${HOME}/.ssh/authorized_keys"; then
  echo "==> [phost] authorized_keys から fence-virsh の鍵を削除"
  sed -i '/ fence-virsh$/d' "${HOME}/.ssh/authorized_keys"
fi
echo "OK: 第6章の片付けが済みました"
