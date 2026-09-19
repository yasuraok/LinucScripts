#!/usr/bin/env bash
# 第5章事前セットアップ — n1/n2 を cloud-init で払い出し、HA スタックを構成
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/inner-vm.sh
source "${SCRIPT_DIR}/../lib/inner-vm.sh"

N1_IP="${LAB_NET_PREFIX}.11"
N2_IP="${LAB_NET_PREFIX}.12"

lab_dirs
lab_net_ensure
lab_fetch_images
lab_ssh_ensure

echo "==> [ch05/setup] n1 / n2 の払い出し（cloud-init）"
lab_create_debian n1 "${N1_IP}" 768 "${SCRIPT_DIR}/user-data-n1.yaml"
lab_create_debian n2 "${N2_IP}" 768 "${SCRIPT_DIR}/user-data-n2.yaml"
lab_wait_ssh "${N1_IP}" 120
lab_wait_ssh "${N2_IP}" 120

echo "==> [ch05/setup] cloud-init 完了待ち（パッケージ導入を含むため数分かかる）"
for ip in "${N1_IP}" "${N2_IP}"; do
  ssh "debian@${ip}" 'sudo cloud-init status --wait'
done

echo "==> [ch05/setup] クラスタ形成待ち"
cluster_ok=0
for i in $(seq 1 36); do
  if ssh "debian@${N1_IP}" 'sudo crm_mon -1 2>/dev/null' | grep -qE 'Online:.*n1.*n2|Online:.*n2.*n1'; then
    echo "    OK: n1/n2 Online"
    cluster_ok=1
    break
  fi
  sleep 5
done
[[ "${cluster_ok}" -eq 1 ]] || lab_fail "Pacemaker cluster not Online with both n1 and n2"

echo "==> [ch05/setup] ラボ用プロパティ（STONITH 無効は本編で解説）"
ssh "debian@${N1_IP}" 'sudo pcs property set stonith-enabled=false'
ssh "debian@${N1_IP}" 'sudo pcs property set no-quorum-policy=ignore'

echo "OK: ch05/setup (VIP: ${LAB_NET_PREFIX}.20 / HAProxy :8080)"
