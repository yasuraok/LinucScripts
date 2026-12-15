#!/usr/bin/env bash
# 読者が実行するスクリプト（chNN_*.sh）の共通部品: 置き場所、ログ、失敗、待ち合わせ。各入口が最初に source する。

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # 置いた場所に依らない
LAB_ROOT=/var/lib/lab3ps                                          # 実習のディスクやイメージの置き場

# 出力を grep で調べるときは「grep -q パターン <<<"$(コマンド)"」と書く。「コマンド | grep -q」は、set -o pipefail の下で、
# grep が先に終わるとコマンド側が異常終了扱いになり、一致したのに偽になることがある。

log_phase() { echo "==> $*"; }
log_info() { echo "    $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

# wait_until LABEL TIMEOUT_SEC CMD [ARGS...]
# CMD が成功するまで 2 秒おきに試す。10 秒ごとに経過を 1 行出し、無音で待たせない。期限を過ぎたら止める。
# 待つのは「理由が分かっていて、何が OK になれば進めるかが決まっている」ところだけにする。
wait_until() {
  local label="$1" timeout="$2"
  shift 2
  local start=$SECONDS elapsed last=0
  while ! "$@" >/dev/null 2>&1; do
    elapsed=$((SECONDS - start))
    ((elapsed < timeout)) || fail "${label}: ${timeout} 秒待っても整いません"
    if ((elapsed - last >= 10)); then
      log_info "${label}を待っています（${elapsed} 秒）"
      last=$elapsed
    fi
    sleep 2
  done
  log_info "OK: ${label}（$((SECONDS - start)) 秒）"
}

http_ok() { curl -fsS -o /dev/null --max-time 5 "$1"; }

# lab/compose.yml の補助サービスを、profile 単位で起動・停止する（registry: 第 4 章、zabbix: 第 7 章）
lab_compose() { (cd "${SCRIPTS_DIR}/lab" && docker compose "$@"); }
