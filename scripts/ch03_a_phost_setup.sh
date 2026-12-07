#!/usr/bin/env bash
# 第3章の事前セットアップ — Ceph 単ノードクラスタ（cephadm + ループデバイスの OSD 2 本）と、bonding 用の veth
# 前提: 第 1 章の共通セットアップが済んでいること（labnet、OVS、ホスト名）。足りなければ環境チェックが止める。
# やり直したいとき: ch03_b_phost_down.sh で片付けてから、もう一度実行する（途中からの再開や自動修復はしない）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --libvirt-net labnet --services "libvirtd openvswitch" \
  --cmds "ovs-vsctl" --net "download.ceph.com quay.io mirrors.almalinux.org"

CEPH_DIR="${LAB_ROOT}/ceph"
HOST_FQDN="phost.lab.3ps.local"
MON_IP="${LAB_NET_PREFIX}.1"   # labnet のホスト側アドレス（NAT ブリッジ）
# イメージは版まで固定する。quay.io/ceph/ceph:v19 は 19.2.x の最新を指して動く（2026-10 に 19.2.6 から 19.2.7 へ変わった）。
# 本編の出力例（ceph version 19.2.6）と揃えるため、19.2.6 に固定する。
CEPH_IMAGE="quay.io/ceph/ceph:v19.2.6"

ip -4 -o addr show | grep -q " ${MON_IP}/" \
  || lab_fail "labnet のアドレス ${MON_IP} がありません（第 1 章の共通セットアップで labnet を作ります）"

echo "==> [ch03/setup] veth ペア（bonding と VLAN の練習台）"
sudo ip link add name veth-lab0 type veth peer name veth-lab1
sudo ip link set veth-lab0 up
sudo ip link set veth-lab1 up

echo "==> [ch03/setup] cephadm の導入"
sudo dnf -y install centos-release-ceph-squid
sudo dnf -y install cephadm ceph-common
cephadm version >/dev/null || lab_fail "cephadm が実行できません"

echo "==> [ch03/setup] cephadm bootstrap（単ノード）"
sudo cephadm --image "${CEPH_IMAGE}" bootstrap --mon-ip "${MON_IP}" --single-host-defaults \
  --skip-dashboard --allow-fqdn-hostname

# ブートストラップの直後に、最初の ceph orch daemon add osd を実行すると、何も作らず、何も出力せずに
# 0.2 秒で戻ることがある（実機で 3 回中 3 回。orch status と host ls で確かめてから投入した場合は 3 回中 3 回成功）。
# 内部の理由は未確認なので、オーケストレータが使える状態（backend が稼働、ホストが登録済み）を確かめてから投入する。
echo "==> [ch03/setup] オーケストレータが使えるのを待つ"
for i in $(seq 1 60); do
  if sudo ceph orch status 2>/dev/null | grep -q 'Available: Yes' \
     && sudo ceph orch host ls 2>/dev/null | grep -q "${HOST_FQDN}"; then
    echo "    OK: ceph orch が使えます"
    break
  fi
  (( i % 10 == 0 )) && echo "    ceph orch の準備を待っています (${i}/60)"
  sleep 1
done
sudo ceph orch status | grep -q 'Available: Yes' || lab_fail "ceph orch が 60 秒以内に使えません — sudo ceph orch status を確認してください"

# OSD を投入すると、.mgr プールが作られる。mgr が切り替わっている最中（スタンバイ mgr の展開の途中）に作られると、
# .mgr にアプリケーションが設定されず、HEALTH_WARN（POOL_APP_NOT_ENABLED）のまま解消しないことがある（実機で確認）。
# そのため、スタンバイの mgr が立ってから OSD を投入する。
echo "==> [ch03/setup] スタンバイの mgr が立つのを待つ"
for i in $(seq 1 60); do
  sudo ceph -s 2>/dev/null | grep -qE 'mgr: .*standbys:' && break
  (( i % 10 == 0 )) && echo "    スタンバイ mgr を待っています (${i}/60)"
  sleep 2
done
sudo ceph -s | grep -qE 'mgr: .*standbys:' || lab_fail "スタンバイの mgr が 2 分以内に立ちません — sudo ceph -s と sudo ceph orch ps を確認してください"
echo "    OK: スタンバイの mgr が立ちました"

echo "==> [ch03/setup] OSD 用のループデバイスと LVM"
for n in 0 1; do
  img="${CEPH_DIR}/osd${n}.img"
  vg="ceph-lab-osd${n}"
  sudo truncate -s 5G "${img}"
  # Squid の ceph-volume は loop を直接渡すと LVM 誤認で落ちるため、loop 上に LV を切って渡す
  dev="$(sudo losetup --find --show --direct-io=on "${img}")"
  sudo pvcreate -y "${dev}" >/dev/null
  sudo vgcreate "${vg}" "${dev}" >/dev/null
  sudo lvcreate -y -l 100%FREE -n osd-block "${vg}" >/dev/null
done

echo "==> [ch03/setup] OSD の投入"
for n in 0 1; do
  out="$(sudo ceph orch daemon add osd "${HOST_FQDN}:/dev/ceph-lab-osd${n}/osd-block" 2>&1)"
  echo "    ${out}"
  [[ "${out}" == "Created osd(s)"* ]] \
    || lab_fail "OSD ${n} の投入が受け付けられませんでした（出力: 「${out}」）— ch03_b_phost_down.sh で片付けて、もう一度実行してください"
  # 投入した OSD が認識されるのを待つ（連続投入の競合を避けるため、次の投入の前に待つ）
  for i in $(seq 1 60); do
    count="$(sudo ceph osd stat 2>/dev/null | awk '{print $1}')"
    [[ "${count}" =~ ^[0-9]+$ && "${count}" -ge $((n + 1)) ]] && break
    (( i % 6 == 0 )) && echo "    OSD ${n} の認識を待っています (${i}/60)"
    sleep 5
  done
  [[ "${count}" =~ ^[0-9]+$ && "${count}" -ge $((n + 1)) ]] \
    || lab_fail "OSD ${n} が 5 分以内に認識されません — sudo ceph osd stat を確認してください"
done

echo "==> [ch03/setup] OSD が 2 つ up になるのを待つ"
for i in $(seq 1 48); do
  sudo ceph osd stat 2>/dev/null | grep -q '2 osds: 2 up' && break
  (( i % 6 == 0 )) && echo "    OSD の起動を待っています (${i}/48)"
  sleep 5
done
sudo ceph osd stat | grep -q '2 osds: 2 up' || lab_fail "OSD が 2 つ up になりません — sudo ceph -s と sudo ceph osd tree を確認してください"

# OSD が上がった直後は、.mgr プールが無い（ceph -s が「0 pools」）、または .mgr にアプリケーションが未設定で
# HEALTH_WARN になっていることがある（mgr の起動直後の一時的な状態）。
# 本編の出力例（HEALTH_OK、.mgr プールが active+clean）と同じ落ち着いた状態になるまで待つ。
ceph_settled() {
  [[ "$(sudo ceph health 2>/dev/null)" == "HEALTH_OK" ]] \
    && sudo ceph -s 2>/dev/null | grep -qE '^[[:space:]]+pgs:[[:space:]]+1 active\+clean'
}
echo "==> [ch03/setup] Ceph が落ち着くのを待つ"
for i in $(seq 1 36); do
  ceph_settled && break
  (( i % 6 == 0 )) && echo "    Ceph が落ち着くのを待っています (${i}/36)"
  sleep 5
done
ceph_settled || lab_fail "Ceph が 3 分以内に HEALTH_OK・active+clean になりません — sudo ceph health detail を確認してください"
echo "    OK: Ceph が落ち着きました（HEALTH_OK、1 pgs active+clean）"

echo "OK: ch03/setup"
