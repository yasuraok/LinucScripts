#!/usr/bin/env bash
# 第7章の片付け — phost 用。この章が作ったものだけを片付ける。
#   消す: n1・n2、OpenTofu が払い出した t1、Zabbix のコンテナ
#   残す: libvirt の disks プール、~/lab3ps の Ansible・OpenTofu の作業ファイル、コンテナイメージ
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --services "docker" --cmds "virsh docker"
# shellcheck source=lib/n1n2.sh
source "${SCRIPT_DIR}/lib/n1n2.sh"

echo "==> [phost] 実習 7.6.2 の t1 を破棄"
lab_destroy t1
virsh vol-delete --pool disks t1.qcow2 >/dev/null 2>&1 || true

echo "==> [phost] Zabbix を停止して削除"
(cd "${SCRIPT_DIR}/lab" && docker compose --profile zabbix down)

n1n2_destroy
echo "OK: 第7章の片付けが済みました"
