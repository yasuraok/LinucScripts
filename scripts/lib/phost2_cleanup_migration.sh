#!/usr/bin/env bash
# phost2 専用: ライブマイグレーションの実習 1-5 で作ったものを片付ける。
# phost の ch02_b_phost_down.sh が、lib/check-env.sh とこのファイルを続けて ssh で流し込んで実行する。
set -euo pipefail

SHARE="/var/lib/lab3ps/migrate"

check_env --host phost2 --cmds "virsh"

# 移行後の mig01 は、phost2 で動いている
if virsh -c qemu:///system dominfo mig01 >/dev/null 2>&1; then
  echo "==> [phost2] mig01 を破棄"
  virsh -c qemu:///system destroy mig01 >/dev/null 2>&1 || true
  virsh -c qemu:///system undefine mig01 --nvram
fi
if findmnt -n -t nfs4 "${SHARE}" >/dev/null 2>&1; then
  echo "==> [phost2] NFS のマウントを解除"
  sudo umount "${SHARE}"
fi
if sudo firewall-cmd --permanent --query-port=49152-49215/tcp >/dev/null 2>&1; then
  echo "==> [phost2] firewalld: ライブマイグレーションのポートを閉じる"
  sudo firewall-cmd --permanent --remove-port=49152-49215/tcp
  sudo firewall-cmd --reload
fi
echo "OK: phost2 の片付けが済みました"
