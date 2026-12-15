#!/usr/bin/env bash
# 第 6 章 6.4.1 の事前セットアップ: n1・n2 を払い出し、Keepalived・HAProxy・Pacemaker の実習ができる状態にする。   使い方: ./ch06_a_phost_setup.sh
# やり直すときは、ch06_b_phost_down.sh で片付けてから。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/n1n2.sh"

check_env --host phost --groups --libvirt-net labnet --cmds "qemu-img virt-install virsh"

n1n2_create
n1n2_wait_cluster
n1n2_authorize_fence_keys

echo "OK: 第6章の準備ができました（Keepalived の VIP ${LAB_NET_PREFIX}.20、HAProxy :8080）。本編 6.4.2 へ進んでください"
