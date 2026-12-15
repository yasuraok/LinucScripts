#!/usr/bin/env bash
# 第 2 章の終わり（2.6.7 の後）: この章が作った VM（tiny01、mig01）と、ライブマイグレーションの設定を片付ける。   使い方: ./ch02_b_phost_down.sh
# 残すもの: 導入したパッケージ、クラウドイメージ、~/lab3ps/ch01 の作業ファイル。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/migration.sh"

check_env --host phost --groups --services "libvirtd" --cmds "virsh"
phost2_reachable

lab_destroy tiny01 mig01
# 順序はセットアップの逆。phost2 の NFS のマウントは、phost の NFS サーバが動いているうちに外す（先に止めると umount が固まる）
log_phase "[phost2] 片付け（lib/phost2_cleanup_migration.sh を ssh で実行）"
phost2_run phost2_cleanup_migration.sh
rm -f "${MIGRATE_SHARE}/mig01.qcow2"
migration_nfs_unexport

echo "OK: 第2章の片付けが済みました"
