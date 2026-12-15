#!/usr/bin/env bash
# 第 6 章の終わり（6.4.6 の後）: n1・n2 と、そのために phost に足した設定（転送の許可、fence_virsh 用の鍵）を片付ける。   使い方: ./ch06_b_phost_down.sh
# 残すもの: クラウドイメージと、第 1 章で作った SSH 鍵と設定。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/n1n2.sh"

check_env --host phost --groups --cmds "virsh"

n1n2_destroy
n1n2_revoke_fence_keys

echo "OK: 第6章の片付けが済みました"
