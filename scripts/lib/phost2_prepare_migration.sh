#!/usr/bin/env bash
# phost2 専用: ライブマイグレーションの移行先として使えるようにする。
# phost の ch02_a_phost_start_migration.sh が、lib/check-env.sh とこのファイルを続けて ssh で流し込んで実行する
# （phost2 には、このリポジトリを置かない）。ホストの取り違えは、最初の check_env --host phost2 のロックで止める。
set -euo pipefail

SHARE="/var/lib/lab3ps/migrate"
PHOST_IP="192.168.150.10"

check_env --host phost2 --cmds "virsh"

echo "==> [phost2] NFS クライアントの導入"
sudo dnf -y install nfs-utils

echo "==> [phost2] phost の NFS 共有をマウント（${SHARE}）"
sudo mkdir -p "${SHARE}"
sudo mount -t nfs "${PHOST_IP}:${SHARE}" "${SHARE}"
findmnt -n -t nfs4 "${SHARE}" >/dev/null || { echo "FAIL: ${SHARE} が NFS としてマウントされていません" >&2; exit 1; }

echo "==> [phost2] lab を libvirt グループに追加（移行の受け側で qemu+ssh://lab@phost2/system を操作するため）"
sudo usermod -aG libvirt lab

echo "==> [phost2] firewalld: ライブマイグレーションのデータ通信（49152-49215/tcp）を許可"
sudo firewall-cmd --permanent --add-port=49152-49215/tcp
sudo firewall-cmd --reload

echo "OK: phost2 を移行先として準備しました"
