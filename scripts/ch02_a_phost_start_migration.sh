#!/usr/bin/env bash
# 第 2 章 2.6.5 の冒頭: ライブマイグレーションの準備（phost で NFS の共有と mig01、phost2 で移行先の設定）。   使い方: ./ch02_a_phost_start_migration.sh
# やり直すときは、ch02_b_phost_down.sh で片付けてから。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/migration.sh"

check_env --host phost --groups --services "libvirtd" --cmds "qemu-img virt-install virsh exportfs"
phost2_reachable

migration_nfs_export
log_phase "[phost2] 移行先の準備（lib/phost2_prepare_migration.sh を ssh で実行）"
phost2_run phost2_prepare_migration.sh
migration_create_mig01

echo "OK: ライブマイグレーションの準備ができました。本編 2.6.5 の手順で mig01 を phost2 へ移行してください"
