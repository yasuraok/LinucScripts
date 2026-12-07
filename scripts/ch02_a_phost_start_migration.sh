#!/usr/bin/env bash
# 第2章 実習 1-5（ライブマイグレーション）の準備 — phost 用
#   phost: NFS で共有ディスクの置き場を公開し、移動対象の VM mig01 を作る
#   phost2: 専用のスクリプト（lib/phost2_prepare_migration.sh）を ssh で実行し、移行先として使えるようにする
# やり直したいとき: ch02_b_phost_down.sh で片付けてから、もう一度実行する。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --services "libvirtd" --cmds "qemu-img virt-install virsh exportfs"

PHOST2="lab@192.168.150.11"
SHARE="${LAB_ROOT}/migrate"
HOSTNET="192.168.150.0/24"

ssh -o BatchMode=yes -o ConnectTimeout=5 "${PHOST2}" true \
  || lab_fail "phost2（${PHOST2}）に、パスワードなしで ssh できません。phost2 を起動し、第 1 章の手順で phost の公開鍵を送ってください"

echo "==> [phost] NFS で ${SHARE} を ${HOSTNET} に公開"
echo "${SHARE} ${HOSTNET}(rw,sync,no_subtree_check,no_root_squash)" | sudo tee /etc/exports.d/lab3ps-migrate.exports >/dev/null
sudo systemctl enable --now nfs-server
sudo exportfs -ra
nic="$(ip -4 -o addr show | awk '/192\.168\.150\.10\//{print $2; exit}')"
zone="$(sudo firewall-cmd --get-zone-of-interface="${nic}")"
sudo firewall-cmd --permanent --zone="${zone}" --add-service=nfs
sudo firewall-cmd --reload

echo "==> [phost2] 移行先の準備（専用スクリプトを ssh で実行）"
cat "${SCRIPT_DIR}/lib/check-env.sh" "${SCRIPT_DIR}/lib/phost2_prepare_migration.sh" | ssh -o BatchMode=yes "${PHOST2}" 'bash -s'

echo "==> [phost] mig01 の作成（共有ストレージ上、backing なし）"
# backing file 付きだと移行先に同一パスのベースイメージが必要になるため、flatten して置く
qemu-img convert -O qcow2 "${CIRROS_IMG}" "${SHARE}/mig01.qcow2"
virt-install --connect "${LIBVIRT_DEFAULT_URI}" --name mig01 \
  --memory 128 --vcpus 1 \
  --virt-type "$(lab_virt_type)" \
  --disk "path=${SHARE}/mig01.qcow2,format=qcow2,bus=virtio,cache=none" \
  --nonetworks \
  --os-variant generic --import --graphics none --noautoconsole

echo "OK: 実習 1-5 の準備ができました。移行のコマンドは本編の手順に従ってください"
echo "    virsh migrate --live --persistent --undefinesource --unsafe \\"
echo "      mig01 qemu+ssh://${PHOST2}/system"
