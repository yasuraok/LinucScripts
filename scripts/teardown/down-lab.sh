#!/usr/bin/env bash
# 章プロファイルの片付け（冪等）。
#   通常: 一時 VM (tiny01, mig01, hv1, t1) と Compose を止める。n1/n2 は残す
#   --all: n1/n2 も破棄する
#   常設ホスト役 pve は対象外（実習1-7 の VMID 100 は本編の手順で qm destroy する）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/inner-vm.sh
source "${SCRIPT_DIR}/../lib/inner-vm.sh"
LAB_COMPOSE="$(cd "${SCRIPT_DIR}/../lab" && pwd)"

ALL=0
for arg in "$@"; do
  case "${arg}" in
    --all) ALL=1 ;;
  esac
done

echo "==> [down-lab] 一時 VM の破棄"
lab_destroy tiny01 mig01 hv1 t1

# Ceph は章プロファイルの常駐だが重い。章切替・片付けで止めてメモリを返す（イメージは残す）
if command -v cephadm >/dev/null 2>&1; then
  if sudo ceph -s >/dev/null 2>&1; then
    echo "==> [down-lab] Ceph クラスタ停止"
    fsid="$(sudo ceph fsid)"
    sudo cephadm rm-cluster --fsid "${fsid}" --force
  fi
fi
for img in /var/lib/lab3ps/ceph/osd*.img; do
  [[ -e "${img}" ]] || continue
  sudo losetup -j "${img}" 2>/dev/null | awk -F: '{print $1}' | while read -r loop; do
    [[ -n "${loop}" ]] && sudo losetup -d "${loop}" 2>/dev/null || true
  done
done

if [[ "${ALL}" -eq 1 ]]; then
  echo "==> [down-lab] n1/n2 の破棄 (--all)"
  lab_destroy n1 n2
fi

if [[ -f "${LAB_COMPOSE}/compose.yml" ]] && command -v docker >/dev/null 2>&1; then
  echo "==> [down-lab] compose down"
  (cd "${LAB_COMPOSE}" && docker compose --profile registry --profile zabbix down 2>/dev/null) \
    || (cd "${LAB_COMPOSE}" && sudo docker compose --profile registry --profile zabbix down 2>/dev/null) \
    || true
fi

echo "OK: down-lab"
