#!/usr/bin/env bash
# 第2章事前セットアップ — OVS + Ceph 単ノード（失敗したら終了）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/inner-vm.sh
source "${SCRIPT_DIR}/../lib/inner-vm.sh"
# shellcheck source=../lib/check-env.sh
source "${SCRIPT_DIR}/../lib/check-env.sh"
check_env --groups --services "libvirtd" --cmds "virsh ovs-vsctl" --net "download.ceph.com quay.io mirrors.almalinux.org"

echo "==> [ch02/setup] OVS (daemon)"
sudo systemctl enable --now openvswitch 2>/dev/null \
  || sudo systemctl enable --now openvswitch-switch

echo "==> [ch02/setup] veth (bonding/VLAN 練習台)"
sudo ip link add name veth-lab0 type veth peer name veth-lab1 2>/dev/null || true
sudo ip link set veth-lab0 up
sudo ip link set veth-lab1 up

CEPH_DIR="${LAB_ROOT}/ceph"
lab_dirs
lab_net_ensure
rm -f "${CEPH_DIR}/.bootstrap-skipped"

ceph_osds_up() {
  sudo ceph osd stat 2>/dev/null | grep -qE '2 osds: 2 up'
}

# Squid の ceph-volume は loop を直接渡すと LVM 誤認で落ちるため、loop 上に LV を切って渡す。
ceph_ensure_loop_osds() {
  local n img dev vg lv_path host
  host="$(hostname -f 2>/dev/null || hostname)"
  echo "==> [ch02/setup] loop OSD の投入（loop → LVM → ceph orch）"
  for n in 0 1; do
    img="${CEPH_DIR}/osd${n}.img"
    vg="ceph-lab-osd${n}"
    lv_path="/dev/${vg}/osd-block"
    if [[ -e "${lv_path}" ]] && sudo cephadm ceph-volume lvm list "${lv_path}" >/dev/null 2>&1; then
      echo "    ${vg}: already present as OSD"
      continue
    fi
    # 同一イメージへの多重 losetup を避ける
    while read -r d; do
      [[ -n "${d}" ]] || continue
      sudo losetup -d "${d}" 2>/dev/null || true
    done < <(sudo losetup -j "${img}" -O NAME -n 2>/dev/null || true)
    sudo vgremove -ff "${vg}" >/dev/null 2>&1 || true
    sudo wipefs -a "${img}" >/dev/null 2>&1 || true
    dev="$(sudo losetup --find --show --direct-io=on "${img}")"
    sudo pvcreate -ff -y "${dev}" >/dev/null
    sudo vgcreate "${vg}" "${dev}" >/dev/null
    sudo lvcreate -y -l 100%FREE -n osd-block "${vg}" >/dev/null
    sudo ceph orch daemon add osd "${host}:${lv_path}"
    # cephadm の同一ホスト OSD 連続投入レースを防ぐため、OSD が認識されるまで待機
    local target_count=$((n + 1))
    local i count
    for i in $(seq 1 60); do
      count="$(sudo ceph osd stat 2>/dev/null | awk '{print $1}')"
      if [[ "${count}" =~ ^[0-9]+$ ]] && [[ "${count}" -ge "${target_count}" ]]; then
        break
      fi
      sleep 5
    done
  done
}

ceph_wait_osds() {
  local i
  for i in $(seq 1 48); do
    if ceph_osds_up; then
      echo "    OK: 2 OSDs up"
      return 0
    fi
    sleep 5
  done
  lab_fail "Ceph OSDs not up (expected 2 up) — see: sudo ceph -s; sudo ceph osd tree"
}

if command -v ceph >/dev/null 2>&1 && sudo ceph -s >/dev/null 2>&1; then
  if ceph_osds_up; then
    echo "    ceph already running (2 OSDs up)"
    echo "OK: ch02/setup"
    exit 0
  fi
  echo "    ceph mon/mgr up — OSD を補充"
  ceph_ensure_loop_osds
  ceph_wait_osds
  echo "OK: ch02/setup"
  exit 0
fi

echo "==> [ch02/setup] loop OSD 用イメージ"
for n in 0 1; do
  img="${CEPH_DIR}/osd${n}.img"
  [[ -f "${img}" ]] || dd if=/dev/zero of="${img}" bs=1M count=0 seek=5120 status=none
done

echo "==> [ch02/setup] cephadm bootstrap（単ノード）"
if ! command -v cephadm >/dev/null 2>&1; then
  # Alma/RHEL は distro パッケージが無いことがある。CentOS Ceph SIG → だめなら公式 binary。
  sudo dnf -y install centos-release-ceph-squid >/dev/null 2>&1 || true
  if ! sudo dnf -y install cephadm ceph-common; then
    echo "    dnf cephadm が無い — download.ceph.com の standalone cephadm を取得"
    # git raw の単一スクリプトは Squid 以降 404。公式は el9 binary（Alma10 でも可）。
    curl -fsSL --connect-timeout 30 --max-time 120 \
      -o /tmp/cephadm https://download.ceph.com/rpm-squid/el9/noarch/cephadm
    sudo install -m 755 /tmp/cephadm /usr/sbin/cephadm
    sudo cephadm add-repo --release squid </dev/null \
      || lab_fail "cephadm add-repo --release squid failed"
    sudo cephadm install </dev/null \
      || lab_fail "cephadm install failed"
    sudo cephadm install ceph-common </dev/null \
      || sudo dnf -y install ceph-common \
      || lab_fail "ceph-common install failed"
  fi
fi
command -v cephadm >/dev/null || lab_fail "cephadm not installed"
# labnet のホスト側アドレス（NAT ブリッジ）を使う。外向き NIC の先頭 IP は環境で揺れる。
myip="${LAB_NET_PREFIX}.1"
ip -4 -o addr show | grep -q " ${myip}/" \
  || lab_fail "labnet address ${myip} not present — lab_net_ensure first"

# SETUP のホスト名は phost.lab.3ps.local。未設定/localhost のままだと bootstrap が拒否する。
if [[ "$(hostname -s 2>/dev/null || true)" =~ ^(localhost|)$ ]]; then
  sudo hostnamectl set-hostname phost.lab.3ps.local
fi
# FQDN ホスト名でも通す（cephadm はデフォルトで FQDN を拒否）
# イメージは版まで固定する。quay.io/ceph/ceph:v19 は 19.2.x の最新を指して動く（2026-10 に 19.2.6 から 19.2.7 へ変わった）。
# 本編の出力例（ceph version 19.2.6）と揃えるため、19.2.6 に固定する。
CEPH_IMAGE="quay.io/ceph/ceph:v19.2.6"
sudo cephadm --image "${CEPH_IMAGE}" bootstrap --mon-ip "${myip}" --single-host-defaults \
  --skip-dashboard --allow-fqdn-hostname

ceph_ensure_loop_osds
ceph_wait_osds
echo "OK: ch02/setup"
