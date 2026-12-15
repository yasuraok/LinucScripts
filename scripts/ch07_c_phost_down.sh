#!/usr/bin/env bash
# 第 7 章の終わり（7.6.6 の後）: n1・n2、OpenTofu の t1（残っていれば）、Zabbix を片付ける。   使い方: ./ch07_c_phost_down.sh
# 残すもの: libvirt のプール disks、~/lab3ps の作業ファイル、コンテナイメージ。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/n1n2.sh"

check_env --host phost --groups --services "docker" --cmds "virsh docker"

lab_destroy t1   # 7.6.2 の tofu destroy で消えていれば何もしない
virsh vol-delete --pool disks t1.qcow2 >/dev/null 2>&1 || true
log_phase "[phost] Zabbix を停止して削除"
lab_compose --profile zabbix down
n1n2_destroy

echo "OK: 第7章の片付けが済みました"
