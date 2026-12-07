#!/usr/bin/env bash
# 第2章の片付け — phost 用。この章（実習 1-3〜1-5）が作ったものだけを片付ける。
#   消す: tiny01（実習 1-4 で破棄済みなら何もしない）、mig01（phost・phost2 の両方）、共有ストレージの mig01.qcow2、
#         NFS の公開（セキュリティを弱めたまま残さないため）、phost2 の NFS マウントとマイグレーション用のポート
#   残す: インストールしたパッケージ、イメージ（取得に時間がかかるため）、~/lab3ps/ch01 の作業ファイル
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --services "libvirtd" --cmds "virsh"

PHOST2="lab@192.168.150.11"
SHARE="${LAB_ROOT}/migrate"

for vm in tiny01 mig01; do
  if virsh dominfo "${vm}" >/dev/null 2>&1; then
    echo "==> [phost] ${vm} を破棄"
    virsh destroy "${vm}" >/dev/null 2>&1 || true
    virsh undefine "${vm}" --nvram
  fi
done

# 順序: セットアップの逆。phost2 の NFS マウントを、phost の NFS サーバが動いているうちに解除する
# （先にサーバを止めると、phost2 の umount が、応答しないサーバを待って固まる）
echo "==> [phost2] 片付け（専用スクリプトを ssh で実行）"
cat "${SCRIPT_DIR}/lib/check-env.sh" "${SCRIPT_DIR}/lib/phost2_cleanup_migration.sh" | ssh -o BatchMode=yes "${PHOST2}" 'bash -s'

# phost2 の mig01 を破棄したあとで、共有ストレージのディスクを消す
rm -f "${SHARE}/mig01.qcow2"

if [[ -e /etc/exports.d/lab3ps-migrate.exports ]]; then
  echo "==> [phost] NFS の公開を止める"
  sudo rm -f /etc/exports.d/lab3ps-migrate.exports
  sudo exportfs -ra
  sudo systemctl disable --now nfs-server
  nic="$(ip -4 -o addr show | awk '/192\.168\.150\.10\//{print $2; exit}')"
  zone="$(sudo firewall-cmd --get-zone-of-interface="${nic}")"
  sudo firewall-cmd --permanent --zone="${zone}" --remove-service=nfs
  sudo firewall-cmd --reload
fi

echo "OK: 第2章の片付けが済みました"
