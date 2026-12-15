#!/usr/bin/env bash
# phost2 用: 実習 1-5 で作ったものを片付ける。phost の ch02_b_phost_down.sh が ssh で流し込んで実行する。
set -euo pipefail
check_env --host phost2 --cmds "virsh"

SHARE=/var/lib/lab3ps/migrate

if virsh -c qemu:///system dominfo mig01 >/dev/null 2>&1; then   # 移行後の mig01 は phost2 で動いている
  log_phase "[phost2] mig01 を破棄"
  virsh -c qemu:///system destroy mig01 >/dev/null 2>&1 || true
  virsh -c qemu:///system undefine mig01 --nvram >/dev/null
fi
if findmnt -n -t nfs4 "${SHARE}" >/dev/null; then
  log_phase "[phost2] NFS のマウントを解除"
  sudo umount "${SHARE}"
fi
if sudo firewall-cmd --permanent --query-port=49152-49215/tcp >/dev/null; then
  log_phase "[phost2] firewalld: ライブマイグレーションのポートを閉じる"
  sudo firewall-cmd --permanent --remove-port=49152-49215/tcp
  sudo firewall-cmd --reload
fi
