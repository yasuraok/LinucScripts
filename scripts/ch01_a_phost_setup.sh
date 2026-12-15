#!/usr/bin/env bash
# 第 1 章「phost に本テキストの教材投入」: 全章で使う道具と、ラボのディレクトリ・SSH 鍵・labnet・クラウドイメージを用意する。   使い方: ./ch01_a_phost_setup.sh
# 何度実行しても同じ状態になる。終わったら、グループの変更を反映するため一度ログインし直す。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
source "$(dirname "$0")/lib/check_env.sh"
source "$(dirname "$0")/lib/inner_vm.sh"
source "$(dirname "$0")/lib/packages.sh"

check_env --host phost --net "repo.almalinux.org mirrors.fedoraproject.org download.docker.com get.opentofu.org download.cirros-cloud.net cloud.debian.org"

install_base_packages
install_openvswitch
install_docker_ce
install_opentofu
enable_services

log_phase "[phost] ラボのディレクトリ、SSH 鍵、labnet、クラウドイメージ"
lab_dirs
lab_ssh_ensure
lab_net_ensure
lab_fetch_images

echo "OK: 第1章の共通セットアップが済みました。一度ログアウトして、ログインし直してください（グループの変更を反映するため）"
