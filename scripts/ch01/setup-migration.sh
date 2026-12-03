#!/usr/bin/env bash
# 実習1-5 セットアップ — 移行先 phost2（hostnet）・NFS 共有・移動対象 mig01
# phost2 は phost と同じ AlmaLinux 10 をゼロから新規作成した移行先。
# machine type を揃えるため virt-type は lab_virt_type。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/inner-vm.sh
source "${SCRIPT_DIR}/../lib/inner-vm.sh"
# shellcheck source=../lib/check-env.sh
source "${SCRIPT_DIR}/../lib/check-env.sh"
check_env --groups --services "libvirtd" --cmds "qemu-img virt-install virsh ssh"

PHOST2_IP="192.168.150.11"
PHOST2_USER="lab"
SHARE="/var/lib/lab3ps/migrate"
HOSTNET_CIDR="192.168.150.0/24"
PHOST_NFS_IP="192.168.150.10"

ssh_phost2() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new \
    "${PHOST2_USER}@${PHOST2_IP}" "$@"
}

lab_dirs
lab_net_ensure
lab_fetch_images
lab_ssh_ensure

echo "==> [setup-migration] NFS export (${SHARE} → ${HOSTNET_CIDR})"
sudo install -d -m 777 "${SHARE}"
exports_tmp="$(mktemp)"
if [[ -f /etc/exports ]]; then
  grep -vF "${SHARE}" /etc/exports > "${exports_tmp}" || true
else
  : > "${exports_tmp}"
fi
echo "${SHARE} ${HOSTNET_CIDR}(rw,sync,no_subtree_check,no_root_squash)" >> "${exports_tmp}"
sudo cp "${exports_tmp}" /etc/exports
sudo chmod 644 /etc/exports
rm -f "${exports_tmp}"
# Alma/RHEL: nfs-server / Debian・Ubuntu: nfs-kernel-server
if systemctl list-unit-files 'nfs-server.service' 2>/dev/null | grep nfs-server >/dev/null; then
  sudo systemctl enable --now nfs-server >/dev/null
elif systemctl list-unit-files 'nfs-kernel-server.service' 2>/dev/null | grep nfs-kernel-server >/dev/null; then
  sudo systemctl enable --now nfs-kernel-server >/dev/null
else
  lab_fail "nfs server unit not found (nfs-server / nfs-kernel-server)"
fi
sudo exportfs -ra
# hostnet（192.168.150.0/24）からの NFS は libvirt ゾーンではなく
# default / active ゾーン、または hostnet 側インタフェースのゾーンに入る。
if systemctl is-active firewalld >/dev/null 2>&1; then
  declare -A fw_seen=()
  fw_zones=()
  add_fw_zone() {
    local z="$1"
    [[ -n "${z}" ]] || return 0
    [[ -n "${fw_seen[${z}]+x}" ]] && return 0
    fw_seen["${z}"]=1
    fw_zones+=("${z}")
  }
  add_fw_zone libvirt
  add_fw_zone "$(sudo firewall-cmd --get-default-zone 2>/dev/null || true)"
  while read -r z; do
    add_fw_zone "${z}"
  done < <(sudo firewall-cmd --get-active-zones 2>/dev/null | awk 'NF==1 {print}')
  hostnet_if="$(ip -4 -o addr show | awk '/192\.168\.150\.10\//{print $2; exit}')"
  if [[ -n "${hostnet_if}" ]]; then
    add_fw_zone "$(sudo firewall-cmd --get-zone-of-interface="${hostnet_if}" 2>/dev/null || true)"
  fi
  for z in "${fw_zones[@]}"; do
    for svc in nfs nfs3 rpc-bind mountd; do
      sudo firewall-cmd --permanent --zone="${z}" --add-service="${svc}" >/dev/null 2>&1 || true
    done
  done
  sudo firewall-cmd --reload >/dev/null
fi

echo "==> [setup-migration] phost2 SSH (${PHOST2_USER}@${PHOST2_IP})"
if ! ssh_phost2 true; then
  echo "FAIL: phost2 (${PHOST2_USER}@${PHOST2_IP}) is not reachable via SSH." >&2
  echo "      phost2 must be running on hostnet (192.168.150.11) and accept ${PHOST2_USER}'s key." >&2
  exit 1
fi

echo "==> [setup-migration] phost2 の NFS マウント"
ssh_phost2 'export PATH="/usr/sbin:/sbin:/usr/bin:/bin:${PATH:-}"; command -v mount.nfs >/dev/null || sudo dnf -y install nfs-utils'
ssh_phost2 "mountpoint -q ${SHARE} || { sudo mkdir -p ${SHARE} && sudo mount -t nfs ${PHOST_NFS_IP}:${SHARE} ${SHARE}; }"

echo "==> [setup-migration] phost2 libvirtd / security_driver"
ssh_phost2 'bash -s' << 'EOS'
set -euo pipefail
if ! systemctl list-unit-files 'libvirtd.service' 2>/dev/null | grep libvirtd >/dev/null; then
  echo "FAIL: libvirtd is not installed on phost2" >&2
  exit 1
fi
sudo systemctl enable --now libvirtd
# 移行の受け側（qemu+ssh://lab@phost2/system）で lab が libvirt を操作するには libvirt グループが要る。
# phost は phost-common.sh で追加済みだが、phost2 では phost-common.sh を実行しないため、ここで追加する
# （ssh の新しいログインから有効になるので、ログインし直しは不要）。
if ! id -nG lab | tr ' ' '\n' | grep -qx libvirt; then
  sudo usermod -aG libvirt lab
fi
# ライブマイグレーションのデータ通信（libvirt の既定 49152-49215/tcp）を受け入れる。
# 本編どおりインストールした AlmaLinux（「サーバー」）は firewalld が有効なので、開けないと移行先へ届かない。
if systemctl is-active --quiet firewalld; then
  sudo firewall-cmd --permanent --add-port=49152-49215/tcp >/dev/null
  sudo firewall-cmd --reload >/dev/null
fi
changed=0
if sudo grep -qE '^[[:space:]]*security_driver[[:space:]]*=' /etc/libvirt/qemu.conf; then
  if ! sudo grep -qE '^[[:space:]]*security_driver[[:space:]]*=[[:space:]]*"none"' /etc/libvirt/qemu.conf; then
    sudo sed -i -E 's/^[[:space:]]*security_driver[[:space:]]*=.*/security_driver = "none"/' \
      /etc/libvirt/qemu.conf
    changed=1
  fi
else
  printf '\n# lab3ps: allow disks under /var/lib/lab3ps\nsecurity_driver = "none"\n' \
    | sudo tee -a /etc/libvirt/qemu.conf >/dev/null
  changed=1
fi
if [[ "${changed}" -eq 1 ]]; then
  sudo systemctl restart libvirtd
fi
sudo systemctl is-active libvirtd >/dev/null
EOS

echo "==> [setup-migration] phost /etc/hosts に phost2 を登録（migrate データチャネル用）"
# 移行先が FQDN を名乗るため phost2.lab.3ps.local も必要（未登録だと migrate が名前解決で失敗する）
if ! grep -qE '[[:space:]]phost2([[:space:]]|$)' /etc/hosts 2>/dev/null; then
  echo "${PHOST2_IP} phost2 phost2.lab.3ps.local" | sudo tee -a /etc/hosts >/dev/null
else
  sudo sed -i -E "s/^[0-9.]+[[:space:]]+phost2([[:space:]].*)?$/${PHOST2_IP} phost2 phost2.lab.3ps.local/" /etc/hosts
fi

echo "==> [setup-migration] mig01 (共有ストレージ上・backing なし)"
if ! virsh dominfo mig01 >/dev/null 2>&1; then
  # backing file 付きだと移行先に同一パスのベースイメージが必要になるため flatten する
  rm -f "${SHARE}/mig01.qcow2"
  qemu-img convert -O qcow2 "${CIRROS_IMG}" "${SHARE}/mig01.qcow2"
  virt-install --connect "${LIBVIRT_DEFAULT_URI}" --name mig01 \
    --memory 128 --vcpus 1 \
    --virt-type "$(lab_virt_type)" \
    --disk "path=${SHARE}/mig01.qcow2,format=qcow2,bus=virtio,cache=none" \
    --nonetworks \
    --os-variant generic --import --graphics none --noautoconsole
else
  virsh start mig01 >/dev/null 2>&1 || true
fi

echo "OK: setup-migration — 移行コマンドは本編の手順を参照"
echo "    virsh migrate --live --persistent --undefinesource --unsafe \\"
echo "      mig01 qemu+ssh://${PHOST2_USER}@${PHOST2_IP}/system"
# qcow2 on NFS は libvirt が共有ストレージと自動判定しないため --unsafe が必要
