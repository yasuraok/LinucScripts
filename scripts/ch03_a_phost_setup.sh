#!/usr/bin/env bash
# 第 3 章 3.4.1 の事前セットアップ: bonding・VLAN の練習台の veth と、Ceph の単ノードクラスタ（OSD 2 本）を用意する。   使い方: ./ch03_a_phost_setup.sh
# やり直すときは、ch03_b_phost_down.sh で片付けてから（途中からの再開はしない）。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/ceph.sh"

# Ceph のイメージは版まで固定する（v19 などの短いタグは、新しい版が出ると指す先が変わる）。本編の出力例は 19.2.6
CEPH_IMAGE="quay.io/ceph/ceph:v19.2.6"

check_env --host phost --groups --libvirt-net labnet --services "libvirtd openvswitch" --cmds "ovs-vsctl" --net "download.ceph.com quay.io mirrors.almalinux.org"

log_phase "[phost] veth ペア veth-lab0・veth-lab1（bonding と VLAN の練習台）"
sudo ip link add name veth-lab0 type veth peer name veth-lab1
sudo ip link set veth-lab0 up
sudo ip link set veth-lab1 up

ceph_install
ceph_bootstrap "${CEPH_IMAGE}"
wait_until "Ceph のオーケストレータの準備" 60 ceph_orch_ready
wait_until "スタンバイの mgr の起動" 120 ceph_standby_mgr_up
ceph_prepare_osd_lvs
ceph_add_osds
wait_until "OSD 2 本の起動" 240 ceph_two_osds_up
wait_until "Ceph の安定（HEALTH_OK、PG が active+clean）" 180 ceph_settled

echo "OK: 第3章の準備ができました。本編 3.4.2 へ進んでください"
