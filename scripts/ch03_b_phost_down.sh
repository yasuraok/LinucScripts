#!/usr/bin/env bash
# 第3章の片付け — phost 用。この章（Ceph・OVS・bonding）が作ったものだけを片付ける。
#   消す: Ceph クラスタ（重いので、章が終わったらメモリを返す）、OSD 用の LVM とループデバイスとイメージファイル、
#         OVS のブリッジ br-ovs、veth ペア
#   残す: インストールしたパッケージ（cephadm など）、Ceph のコンテナイメージ
# 途中で失敗した setup のあとでも使える（まだ無いものは、何もしない）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups

if command -v ceph >/dev/null 2>&1 && sudo ceph -s >/dev/null 2>&1; then
  echo "==> [phost] Ceph クラスタを削除"
  fsid="$(sudo ceph fsid)"
  sudo cephadm rm-cluster --fsid "${fsid}" --force
fi
for n in 0 1; do
  img="/var/lib/lab3ps/ceph/osd${n}.img"
  [[ -e "${img}" ]] || continue
  echo "==> [phost] OSD 用のストレージ（osd${n}）を削除"
  if sudo vgs "ceph-lab-osd${n}" >/dev/null 2>&1; then
    sudo vgremove -ff "ceph-lab-osd${n}" >/dev/null
  fi
  sudo losetup -j "${img}" -O NAME -n | while read -r loop; do sudo losetup -d "${loop}"; done
  sudo rm -f "${img}"
done
if sudo ovs-vsctl br-exists br-ovs 2>/dev/null; then
  echo "==> [phost] OVS のブリッジ br-ovs を削除"
  sudo ovs-vsctl del-br br-ovs
fi
if ip link show veth-lab0 >/dev/null 2>&1; then
  echo "==> [phost] veth ペアを削除"
  sudo ip link del veth-lab0
fi
echo "OK: 第3章の片付けが済みました"
