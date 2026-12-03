#!/usr/bin/env bash
# 第4章事前セットアップ — sysctl 実習の前提確認（常駐サービスなし）
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/check-env.sh
source "${SCRIPT_DIR}/../lib/check-env.sh"
check_env --cmds "sysctl"
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"
sysctl vm.swappiness net.core.rmem_max net.ipv4.ip_forward >/dev/null
echo "OK: ch04/setup"
