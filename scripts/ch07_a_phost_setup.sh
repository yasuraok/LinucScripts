#!/usr/bin/env bash
# 第 7 章 7.6 の事前セットアップ: n1・n2（Ansible の管理対象）、Ansible と OpenTofu の作業ディレクトリ、Zabbix を用意する。   使い方: ./ch07_a_phost_setup.sh
# 第 6 章の片付けが済んでいる前提（n1・n2 を新しく作る）。やり直すときは、ch07_c_phost_down.sh で片付けてから。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/n1n2.sh"
source "$(dirname "$0")/lib/iac.sh"

check_env --host phost --groups --libvirt-net labnet --services "docker" --cmds "virsh docker tofu ansible-playbook" --net "registry-1.docker.io auth.docker.io"

n1n2_create
ansible_workdir_prepare
tofu_workdir_prepare
libvirt_pool_disks_ensure

log_phase "[phost] Zabbix を起動（lab/compose.yml の zabbix。初回は DB の初期化で数分かかる）"
lab_compose --profile zabbix up -d
wait_until "Zabbix の Web 画面（:18080）の応答" 300 http_ok http://127.0.0.1:18080/

echo "OK: 第7章の準備ができました。本編 7.6.1 へ進んでください"
