#!/usr/bin/env bash
# 実習1-5 セットアップ — 移行先 hv1・NFS 共有・移動対象 mig01
# mig01 は環境差（KVM/TCG 混在）を避けるため TCG 固定で起動する。
# hv1 は phost と同系（AlmaLinux）— RHEL系 QEMU と Debian QEMU は machine type が合わずライブマイグレーションできない。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/inner-vm.sh
source "${SCRIPT_DIR}/../lib/inner-vm.sh"

HV1_IP="${LAB_NET_PREFIX}.31"
HV1_USER=almalinux
SHARE=/var/lib/lab3ps/migrate

lab_dirs
lab_net_ensure
lab_fetch_images
lab_fetch_alma_image
lab_ssh_ensure

echo "==> [setup-migration] NFS export (${SHARE})"
sudo install -d -m 777 "${SHARE}"
if ! grep -q "${SHARE}" /etc/exports 2>/dev/null; then
  echo "${SHARE} ${LAB_NET_PREFIX}.0/24(rw,sync,no_subtree_check,no_root_squash)" | sudo tee -a /etc/exports >/dev/null
fi
# Alma/RHEL: nfs-server / Debian・Ubuntu: nfs-kernel-server
if systemctl list-unit-files 'nfs-server.service' 2>/dev/null | grep -q nfs-server; then
  sudo systemctl enable --now nfs-server >/dev/null
elif systemctl list-unit-files 'nfs-kernel-server.service' 2>/dev/null | grep -q nfs-kernel-server; then
  sudo systemctl enable --now nfs-kernel-server >/dev/null
else
  lab_fail "nfs server unit not found (nfs-server / nfs-kernel-server)"
fi
sudo exportfs -ra
# firewalld の libvirt ゾーンは未登録サービスを reject する（NFS を明示許可）
if systemctl is-active firewalld >/dev/null 2>&1; then
  for svc in nfs nfs3 rpc-bind mountd; do
    sudo firewall-cmd --permanent --zone=libvirt --add-service="${svc}" >/dev/null 2>&1 || true
  done
  sudo firewall-cmd --reload >/dev/null
fi

echo "==> [setup-migration] hv1 (移行先ハイパーバイザ・AlmaLinux cloud)"
lab_create_alma hv1 "${HV1_IP}" 1536 "${SCRIPT_DIR}/user-data-hv1.yaml" 20
lab_wait_ssh "${HV1_IP}" 120 "${HV1_USER}"

echo "==> [setup-migration] hv1 cloud-init 完了待ち（qemu-kvm / nfs-utils）"
# package 導入失敗時は status=error で非 0。内側 VM の外向き NAT 切れが典型原因。
if ! ssh "${HV1_USER}@${HV1_IP}" 'sudo cloud-init status --wait' >/dev/null; then
  echo "FAIL: hv1 cloud-init did not succeed (check labnet outbound / Docker FORWARD)" >&2
  ssh "${HV1_USER}@${HV1_IP}" 'cloud-init status --long; sudo tail -n 40 /var/log/cloud-init-output.log' >&2 || true
  exit 1
fi
ssh "${HV1_USER}@${HV1_IP}" 'command -v mount.nfs >/dev/null || sudo dnf -y install nfs-utils'
ssh "${HV1_USER}@${HV1_IP}" 'test -x /usr/libexec/qemu-kvm || sudo dnf -y install qemu-kvm'

echo "==> [setup-migration] hv1 の NFS マウント確認"
ssh "${HV1_USER}@${HV1_IP}" "mountpoint -q ${SHARE} || { sudo mkdir -p ${SHARE} && sudo mount -t nfs ${LAB_NET_PREFIX}.1:${SHARE} ${SHARE}; }"

echo "==> [setup-migration] hv1 に同名 labnet を定義（migrate 先の NIC 参照用）"
# hv1 自身の NIC が 192.168.100.0/24 にいるため、先側 labnet は別サブネットにする
ssh "${HV1_USER}@${HV1_IP}" "sudo tee /tmp/labnet.xml >/dev/null" << EOF
<network>
  <name>${LAB_NET_NAME}</name>
  <forward mode='nat'/>
  <bridge name='virbr-lab3ps' stp='on' delay='0'/>
  <ip address='192.168.200.1' netmask='255.255.255.0'/>
</network>
EOF
ssh "${HV1_USER}@${HV1_IP}" 'bash -s' << 'EOS'
set -euo pipefail
export LIBVIRT_DEFAULT_URI=qemu:///system
# cloud-init 直後は libvirt グループが未反映なため sudo で統一
sudo virsh net-destroy labnet >/dev/null 2>&1 || true
sudo virsh net-undefine labnet >/dev/null 2>&1 || true
sudo virsh net-define /tmp/labnet.xml >/dev/null
sudo virsh net-start labnet >/dev/null
sudo virsh net-autostart labnet >/dev/null
active="$(sudo virsh net-list --name)"
grep -qx labnet <<<"${active}" || {
  echo "FAIL: labnet not active on hv1" >&2
  sudo virsh net-list --all >&2 || true
  exit 1
}
echo "    OK: labnet active on hv1"
EOS

echo "==> [setup-migration] phost /etc/hosts に hv1 を登録（migrate データチャネル用）"
# 移行先が FQDN を名乗るため hv1.lab.3ps.local も必要（未登録だと migrate が名前解決で失敗する）
if ! grep -qE "[[:space:]]hv1([[:space:]]|$)" /etc/hosts 2>/dev/null; then
  echo "${HV1_IP} hv1 hv1.lab.3ps.local" | sudo tee -a /etc/hosts >/dev/null
else
  sudo sed -i -E "s/^[0-9.]+\s+hv1([[:space:]].*)?$/${HV1_IP} hv1 hv1.lab.3ps.local/" /etc/hosts
fi

echo "==> [setup-migration] mig01 (共有ストレージ上・TCG・backing なし)"
if ! virsh dominfo mig01 >/dev/null 2>&1; then
  # backing file 付きだと hv1 側に同一パスのベースイメージが必要になるため flatten する
  rm -f "${SHARE}/mig01.qcow2"
  qemu-img convert -O qcow2 "${CIRROS_IMG}" "${SHARE}/mig01.qcow2"
  virt-install --connect "${LIBVIRT_DEFAULT_URI}" --name mig01 \
    --memory 128 --vcpus 1 \
    --virt-type qemu \
    --disk path="${SHARE}/mig01.qcow2",format=qcow2,bus=virtio,cache=none \
    --network network="${LAB_NET_NAME}",model=virtio \
    --os-variant generic --import --graphics none --noautoconsole
else
  virsh start mig01 >/dev/null 2>&1 || true
fi

echo "OK: setup-migration — 移行コマンドは本編の手順を参照"
echo "    virsh migrate --live --persistent --undefinesource --unsafe \\"
echo "      mig01 qemu+ssh://${HV1_USER}@${HV1_IP}/system"
# qcow2 on NFS は libvirt が共有ストレージと自動判定しないため --unsafe が必要
