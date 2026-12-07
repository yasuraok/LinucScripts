#!/usr/bin/env bash
# 内側 VM（n1・n2）の払い出しと破棄 — 第 6 章と第 7 章のセットアップ・片付けが共通で使う。
# 使う側が先に lib/inner-vm.sh と lib/check-env.sh を読み込み、check_env --host phost を済ませていること。
# shellcheck shell=bash

N1_IP="${LAB_NET_PREFIX}.11"
N2_IP="${LAB_NET_PREFIX}.12"

# n1・n2 を cloud-init で払い出し、パッケージ導入まで終わるのを待つ
n1n2_create() {
  [[ -f "${LAB_IMAGES}/debian-12-generic-amd64.qcow2" ]] || lab_fail "Debian のクラウドイメージがありません（第 1 章の共通セットアップで取得します）"
  [[ -f "${HOME}/.ssh/id_ed25519.pub" ]] || lab_fail "SSH 鍵がありません（第 1 章で ssh-keygen を実行します）"
  grep -q "# lab3ps-labnet" "${HOME}/.ssh/config" 2>/dev/null || lab_fail "~/.ssh/config に labnet の設定がありません（第 1 章の共通セットアップで書きます）"

  # Docker（第 4 章）は iptables の FORWARD を DROP にするため、labnet の VM が外（apt のミラー）へ出られなくなる。
  # Docker が用意した DOCKER-USER チェーンに、labnet の転送を許可するルールを足す（再起動で消える）。
  if sudo iptables -n -L DOCKER-USER >/dev/null 2>&1; then
    echo "==> [phost] Docker の FORWARD 制限から labnet を除外"
    sudo iptables -C DOCKER-USER -i virbr-lab3ps -j ACCEPT 2>/dev/null \
      || sudo iptables -I DOCKER-USER -i virbr-lab3ps -j ACCEPT
    sudo iptables -C DOCKER-USER -o virbr-lab3ps -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
      || sudo iptables -I DOCKER-USER -o virbr-lab3ps -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  fi

  local ud_dir="${SCRIPT_DIR}/ch06"
  echo "==> [phost] n1 / n2 の払い出し（cloud-init）"
  lab_create_debian n1 "${N1_IP}" 768 "${ud_dir}/user-data-n1.yaml"
  lab_create_debian n2 "${N2_IP}" 768 "${ud_dir}/user-data-n2.yaml"
  lab_wait_ssh "${N1_IP}" 120
  lab_wait_ssh "${N2_IP}" 120
  echo "==> [phost] cloud-init 完了待ち（パッケージ導入を含むため数分かかる）"
  local ip
  for ip in "${N1_IP}" "${N2_IP}"; do
    ssh "debian@${ip}" 'sudo cloud-init status --wait'
  done
}

# n1・n2 と、n1n2_create が足した設定を片付ける
n1n2_destroy() {
  echo "==> [phost] n1・n2 を破棄"
  lab_destroy n1 n2
  if sudo iptables -n -L DOCKER-USER >/dev/null 2>&1; then
    echo "==> [phost] DOCKER-USER に足した labnet の許可ルールを削除"
    sudo iptables -D DOCKER-USER -i virbr-lab3ps -j ACCEPT 2>/dev/null || true
    sudo iptables -D DOCKER-USER -o virbr-lab3ps -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
  fi
}
