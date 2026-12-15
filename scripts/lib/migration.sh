#!/usr/bin/env bash
# 第 2 章 実習 1-5（ライブマイグレーション）の部品。lib/common.sh と lib/inner_vm.sh の後に source する。
# 移行元は phost、移行先は phost2。両方から同じパスで見える共有ストレージとして、phost の /var/lib/lab3ps/migrate を NFS で公開する。

PHOST2="lab@192.168.150.11"
MIGRATE_SHARE="${LAB_ROOT}/migrate"
MIGRATE_EXPORT=/etc/exports.d/lab3ps-migrate.exports

phost2_reachable() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 "${PHOST2}" true \
    || fail "phost2（${PHOST2}）に、パスワードなしで ssh できません。phost2 を起動し、第 1 章の手順で phost の公開鍵を送ってください"
}

# phost2 用のスクリプト（lib/phost2_*.sh）を、必要な部品と一緒に ssh で流し込んで実行する（phost2 にはスクリプトを置かない）
phost2_run() {
  cat "${SCRIPTS_DIR}/lib/common.sh" "${SCRIPTS_DIR}/lib/check_env.sh" "${SCRIPTS_DIR}/lib/$1" | ssh -o BatchMode=yes "${PHOST2}" 'bash -s'
}

# hostnet（192.168.150.0/24）側の NIC が属する firewalld のゾーン
hostnet_zone() { sudo firewall-cmd --get-zone-of-interface="$(ip -4 -o addr show | awk '/ 192\.168\.150\.10\//{print $2; exit}')"; }

migration_nfs_export() {
  log_phase "[phost] NFS で ${MIGRATE_SHARE} を hostnet に公開"
  echo "${MIGRATE_SHARE} 192.168.150.0/24(rw,sync,no_subtree_check,no_root_squash)" | sudo tee "${MIGRATE_EXPORT}" >/dev/null
  sudo systemctl enable --now nfs-server
  sudo exportfs -ra
  sudo firewall-cmd --permanent --zone="$(hostnet_zone)" --add-service=nfs
  sudo firewall-cmd --reload
}

migration_nfs_unexport() {
  [[ -e "${MIGRATE_EXPORT}" ]] || return 0
  log_phase "[phost] NFS の公開を止める"
  sudo rm -f "${MIGRATE_EXPORT}"
  sudo exportfs -ra
  sudo systemctl disable --now nfs-server
  sudo firewall-cmd --permanent --zone="$(hostnet_zone)" --remove-service=nfs
  sudo firewall-cmd --reload
}

# 移動対象の mig01（CirrOS、ネットワークなし）。ディスクは共有ストレージに、ベースイメージを持たない形で置く
# （ベースイメージ付きだと、移行先にも同じパスのベースイメージが要る）
migration_create_mig01() {
  log_phase "[phost] mig01 を作る（ディスクは共有ストレージ上）"
  qemu-img convert -O qcow2 "${CIRROS_IMG}" "${MIGRATE_SHARE}/mig01.qcow2"
  virt-install --name mig01 --memory 128 --vcpus 1 --virt-type "$(lab_virt_type)" \
    --disk "path=${MIGRATE_SHARE}/mig01.qcow2,format=qcow2,bus=virtio,cache=none" \
    --nonetworks --os-variant generic --import --graphics none --noautoconsole
}
