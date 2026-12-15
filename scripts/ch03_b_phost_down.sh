#!/usr/bin/env bash
# 第 3 章の終わり（3.4.5 の後）: Ceph クラスタ、OSD 用の LVM とループデバイス、OVS のブリッジ br-ovs、veth を片付ける。   使い方: ./ch03_b_phost_down.sh
# 残すもの: 導入したパッケージ（cephadm など）と Ceph のコンテナイメージ。setup が途中で失敗した後にも使える。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/ceph.sh"

check_env --host phost --groups

ceph_remove
if sudo ovs-vsctl br-exists br-ovs; then
  log_phase "[phost] OVS のブリッジ br-ovs を削除"
  sudo ovs-vsctl del-br br-ovs
fi
if ip link show veth-lab0 >/dev/null 2>&1; then
  log_phase "[phost] veth ペアを削除"
  sudo ip link del veth-lab0
fi

echo "OK: 第3章の片付けが済みました"
