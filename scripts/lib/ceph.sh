#!/usr/bin/env bash
# 第 3 章の Ceph 単ノードクラスタ（cephadm、OSD はループデバイス上の LVM に 2 本）。lib/common.sh と lib/inner_vm.sh の後に source する。

CEPH_HOST="phost.lab.3ps.local"
CEPH_MON_IP="${LAB_NET_PREFIX}.1"   # labnet の phost 側のアドレス
CEPH_DIR="${LAB_ROOT}/ceph"

ceph_install() {
  log_phase "[phost] cephadm の導入"
  sudo dnf -y install centos-release-ceph-squid
  sudo dnf -y install cephadm ceph-common
}

# ceph_bootstrap IMAGE
ceph_bootstrap() {
  grep -q " ${CEPH_MON_IP}/" <<<"$(ip -4 -o addr show)" || fail "labnet のアドレス ${CEPH_MON_IP} がありません（第 1 章の共通セットアップで labnet を作ります）"
  log_phase "[phost] cephadm bootstrap（単ノード）"
  sudo cephadm --image "$1" bootstrap --mon-ip "${CEPH_MON_IP}" --single-host-defaults --skip-dashboard --allow-fqdn-hostname
}

# ブートストラップの直後は、オーケストレータが OSD の投入を受け付けずに、何もせず戻ることがある。
# オーケストレータが使えて、ホストが登録されるまで待つ。
ceph_orch_ready() { grep -q 'Available: Yes' <<<"$(sudo ceph orch status)" && grep -q "${CEPH_HOST}" <<<"$(sudo ceph orch host ls)"; }
# OSD を投入すると .mgr プールが作られる。mgr の切り替えの最中に作られると、警告（POOL_APP_NOT_ENABLED）が消えないことがあるので、
# スタンバイの mgr が立ってから投入する。
ceph_standby_mgr_up() { grep -qE 'mgr: .*standbys:' <<<"$(sudo ceph -s)"; }

# OSD 用に、ループデバイスの上に LVM の LV を作る（Squid の ceph-volume は、ループデバイスを直接渡すと扱えない）
ceph_prepare_osd_lvs() {
  log_phase "[phost] OSD 用のループデバイスと LVM（5GB × 2）"
  local n dev
  for n in 0 1; do
    sudo truncate -s 5G "${CEPH_DIR}/osd${n}.img"
    dev="$(sudo losetup --find --show --direct-io=on "${CEPH_DIR}/osd${n}.img")"
    sudo pvcreate -y "${dev}" >/dev/null
    sudo vgcreate "ceph-lab-osd${n}" "${dev}" >/dev/null
    sudo lvcreate -y -l 100%FREE -n osd-block "ceph-lab-osd${n}" >/dev/null
  done
}

ceph_osd_count_at_least() { local c; c="$(sudo ceph osd stat | awk '{print $1}')"; [[ "${c}" =~ ^[0-9]+$ ]] && ((c >= $1)); }

# 1 本ずつ投入し、認識されてから次を投入する（続けて投入すると取りこぼすことがある）
ceph_add_osds() {
  local n out
  for n in 0 1; do
    log_phase "[phost] OSD ${n} の投入"
    out="$(sudo ceph orch daemon add osd "${CEPH_HOST}:/dev/ceph-lab-osd${n}/osd-block" 2>&1)"
    log_info "${out}"
    [[ "${out}" == "Created osd(s)"* ]] || fail "OSD ${n} の投入が受け付けられませんでした。ch03_b_phost_down.sh で片付けて、もう一度実行してください"
    wait_until "OSD ${n} の認識" 300 ceph_osd_count_at_least $((n + 1))
  done
}

ceph_two_osds_up() { grep -q '2 osds: 2 up' <<<"$(sudo ceph osd stat)"; }
# 本編の出力例と同じ、落ち着いた状態（HEALTH_OK、.mgr プールの PG が active+clean）
ceph_settled() { [[ "$(sudo ceph health)" == HEALTH_OK ]] && grep -qE '^ +pgs: +1 active\+clean' <<<"$(sudo ceph -s)"; }

ceph_remove() {
  if command -v ceph >/dev/null && sudo ceph -s >/dev/null 2>&1; then
    log_phase "[phost] Ceph クラスタを削除"
    sudo cephadm rm-cluster --fsid "$(sudo ceph fsid)" --force
  fi
  local n img
  for n in 0 1; do
    img="${CEPH_DIR}/osd${n}.img"
    [[ -e "${img}" ]] || continue
    log_phase "[phost] OSD ${n} 用の LVM とループデバイスを削除"
    if sudo vgs "ceph-lab-osd${n}" >/dev/null 2>&1; then sudo vgremove -ff "ceph-lab-osd${n}" >/dev/null; fi
    sudo losetup -j "${img}" -O NAME -n | while read -r loop; do sudo losetup -d "${loop}"; done
    sudo rm -f "${img}"
  done
}
