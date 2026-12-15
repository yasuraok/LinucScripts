#!/usr/bin/env bash
# phost2 用: ライブマイグレーションの移行先として使えるようにする。
# phost の ch02_a_phost_start_migration.sh が、lib/common.sh・lib/check_env.sh と続けて ssh で流し込んで実行する。
set -euo pipefail
check_env --host phost2 --cmds "virsh"

SHARE=/var/lib/lab3ps/migrate

log_phase "[phost2] phost の NFS 共有を ${SHARE} にマウント"
sudo dnf -y install nfs-utils
sudo mkdir -p "${SHARE}"
sudo mount -t nfs "192.168.150.10:${SHARE}" "${SHARE}"
findmnt -n -t nfs4 "${SHARE}" >/dev/null || fail "${SHARE} が NFS としてマウントされていません"

log_phase "[phost2] lab を libvirt グループに入れる（phost から qemu+ssh://lab@phost2/system で操作するため）"
sudo usermod -aG libvirt lab

log_phase "[phost2] firewalld: ライブマイグレーションのデータ通信（49152-49215/tcp）を許可"
sudo firewall-cmd --permanent --add-port=49152-49215/tcp
sudo firewall-cmd --reload
