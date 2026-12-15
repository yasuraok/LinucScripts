#!/usr/bin/env bash
# 第 7 章 7.6.3 の途中: 編集した user-data で n1 を作り直す（cloud-init の試験）。n2 には触れない。   使い方: ./ch07_b_phost_recreate_n1.sh <user-data のパス>
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/n1n2.sh"

USER_DATA="${1:-}"
[[ -f "${USER_DATA}" ]] || fail "使い方: $0 <user-data のパス>（ファイルが見つかりません: ${USER_DATA}）"

check_env --host phost --groups --libvirt-net labnet --cmds "virsh virt-install qemu-img"

lab_destroy n1
log_phase "[phost] n1 を ${USER_DATA} で作り直す"
lab_create_debian n1 "${N1_IP}" 768 "${USER_DATA}"
lab_wait_vm "${N1_IP}"

echo "OK: n1 を作り直しました。本編 7.6.3 の続き（tree コマンドの確認）へ進んでください"
