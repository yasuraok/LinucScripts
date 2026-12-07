#!/usr/bin/env bash
# 第6章の事前セットアップ — 内側 VM n1・n2 を cloud-init で払い出し、HA スタック（Keepalived、HAProxy、Pacemaker）を構成する
# 前提: 第 1 章の共通セットアップが済んでいること（labnet、イメージ、SSH 鍵）。足りなければ環境チェックが止める。
# やり直したいとき: ch06_b_phost_down.sh で片付けてから、もう一度実行する。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --libvirt-net labnet --cmds "qemu-img virt-install virsh"

# shellcheck source=lib/n1n2.sh
source "${SCRIPT_DIR}/lib/n1n2.sh"
n1n2_create

echo "==> [ch06/setup] クラスタ形成待ち"
cluster_ok=0
for i in $(seq 1 36); do
  if ssh "debian@${N1_IP}" 'sudo crm_mon -1 2>/dev/null' | grep -qE 'Online:.*n1.*n2|Online:.*n2.*n1'; then
    echo "    OK: n1/n2 Online"
    cluster_ok=1
    break
  fi
  (( i % 6 == 0 )) && echo "    Pacemaker クラスタの形成を待っています (${i}/36)"
  sleep 5
done
[[ "${cluster_ok}" -eq 1 ]] || lab_fail "Pacemaker cluster not Online with both n1 and n2"

echo "==> [ch06/setup] fence_virsh 用 SSH 鍵の配線（n1/n2 root → phost ユーザ）"
PHOST_USER="$(id -un)"
PHOST_IP="${LAB_NET_PREFIX}.1"
# phost 側に fence_virsh 用の受入鍵を準備
mkdir -p "${HOME}/.ssh" && chmod 700 "${HOME}/.ssh"
touch "${HOME}/.ssh/authorized_keys" && chmod 600 "${HOME}/.ssh/authorized_keys"

for ip in "${N1_IP}" "${N2_IP}"; do
  # VM 内の root 用 SSH 鍵（fence_virsh が root 権限で実行されるため）
  ssh "debian@${ip}" 'sudo bash -s' << 'EOS'
if [[ ! -f /root/.ssh/id_ed25519 ]]; then
  mkdir -p /root/.ssh && chmod 700 /root/.ssh
  ssh-keygen -t ed25519 -f /root/.ssh/id_ed25519 -N "" -C "fence-virsh" >/dev/null
fi
# phost の StrictHostKeyChecking 警告を抑止
cat > /root/.ssh/config << 'CFG'
Host 192.168.100.1
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
CFG
chmod 600 /root/.ssh/config
cat /root/.ssh/id_ed25519.pub
EOS
done | while read -r pubkey; do
  if [[ -n "${pubkey}" ]] && ! grep -qF "${pubkey}" "${HOME}/.ssh/authorized_keys"; then
    echo "${pubkey}" >> "${HOME}/.ssh/authorized_keys"
  fi
done

echo "OK: ch06/setup (VIP: ${LAB_NET_PREFIX}.20 / HAProxy :8080)"
