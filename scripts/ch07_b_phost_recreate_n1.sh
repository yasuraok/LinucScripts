#!/usr/bin/env bash
# 第7章 7.6.3 — 編集した user-data で n1 を作り直す（cloud-init の試験）
# 使い方: ./ch07_b_phost_recreate_n1.sh <user-data のパス>
# n1 を破棄し、渡された user-data で払い出し直して、SSH と cloud-init の完了を待つ。n2 には触れない。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --libvirt-net labnet --cmds "virsh virt-install qemu-img"

USER_DATA="${1:-}"
[[ -f "${USER_DATA}" ]] || lab_fail "使い方: $0 <user-data のパス>（ファイルが見つかりません: ${USER_DATA}）"
N1_IP="${LAB_NET_PREFIX}.11"

echo "==> [phost] n1 を破棄して、${USER_DATA} で作り直す"
lab_destroy n1
lab_create_debian n1 "${N1_IP}" 768 "${USER_DATA}"
lab_wait_ssh "${N1_IP}" 120
ssh "debian@${N1_IP}" 'sudo cloud-init status --wait'
echo "OK: n1 を作り直しました"
