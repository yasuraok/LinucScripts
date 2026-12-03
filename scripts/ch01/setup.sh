#!/usr/bin/env bash
# 第1章事前セットアップ — labnet・イメージ・ツールの確認（VM 作成は実習本体）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/inner-vm.sh
source "${SCRIPT_DIR}/../lib/inner-vm.sh"
# shellcheck source=../lib/check-env.sh
source "${SCRIPT_DIR}/../lib/check-env.sh"
check_env --groups --services "libvirtd" --cmds "qemu-img virt-install virsh chrt"

command -v qemu-img >/dev/null || lab_fail "qemu-img not found (phost-common.sh 未実施?)"
command -v virt-install >/dev/null || lab_fail "virt-install not found"
command -v chrt >/dev/null || lab_fail "chrt not found"

lab_dirs
lab_net_ensure
lab_fetch_images
mkdir -p "${HOME}/lab3ps/ch01"

echo "    virt-type: $(lab_virt_type)"
echo "OK: ch01/setup"
