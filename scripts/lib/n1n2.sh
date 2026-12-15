#!/usr/bin/env bash
# 第 6・7 章の内側 VM n1・n2（labnet の .11 と .12）。lib/common.sh と lib/inner_vm.sh の後に source する。
# n1・n2 の中身（パッケージ、Keepalived、HAProxy、Corosync の設定）は ch06/user-data-n1.yaml・n2.yaml の cloud-init に書いてある。

N1_IP="${LAB_NET_PREFIX}.11"
N2_IP="${LAB_NET_PREFIX}.12"

n1n2_create() {
  [[ -f "${DEBIAN_IMG}" ]] || fail "Debian のクラウドイメージがありません（第 1 章の共通セットアップで取得します）"
  grep -qx "${SSH_CONFIG_MARKER}" "${HOME}/.ssh/config" 2>/dev/null || fail "~/.ssh/config に labnet の設定がありません（第 1 章の共通セットアップで書きます）"
  lab_net_allow_docker_forward
  log_phase "[phost] n1・n2 を cloud-init で払い出す"
  lab_create_debian n1 "${N1_IP}" 768 "${SCRIPTS_DIR}/ch06/user-data-n1.yaml"
  lab_create_debian n2 "${N2_IP}" 768 "${SCRIPTS_DIR}/ch06/user-data-n2.yaml"
  lab_wait_vm "${N1_IP}"
  lab_wait_vm "${N2_IP}"
}

n1n2_destroy() {
  lab_destroy n1 n2
  lab_net_disallow_docker_forward
}

# cloud-init の最後に pacemaker を起動するので、両ノードがクラスタに参加するまで少しかかる
n1n2_cluster_online() { grep -qE 'Online: \[ (n1 n2|n2 n1) \]' <<<"$(ssh "debian@${N1_IP}" 'sudo crm_mon -1')"; }
n1n2_wait_cluster() { wait_until "Pacemaker のクラスタの形成（n1・n2 が Online）" 180 n1n2_cluster_online; }

# fence_virsh（STONITH）は、n1・n2 の root が phost に ssh して virsh で相手の電源を切る。
# そのための鍵を n1・n2 の root に作り、phost の authorized_keys に登録する（コメント fence-virsh で見分ける）。
n1n2_authorize_fence_keys() {
  log_phase "[phost] fence_virsh 用に、n1・n2 の root の公開鍵を phost に登録"
  local ip pubkey
  touch "${HOME}/.ssh/authorized_keys" && chmod 600 "${HOME}/.ssh/authorized_keys"
  for ip in "${N1_IP}" "${N2_IP}"; do
    pubkey="$(ssh "debian@${ip}" 'sudo bash -s' <<'EOS'
mkdir -p -m 700 /root/.ssh
[[ -f /root/.ssh/id_ed25519 ]] || ssh-keygen -q -t ed25519 -f /root/.ssh/id_ed25519 -N "" -C fence-virsh
# phost のホスト鍵の確認で止まらないようにする
printf 'Host 192.168.100.1\n  StrictHostKeyChecking no\n  UserKnownHostsFile /dev/null\n  LogLevel ERROR\n' > /root/.ssh/config
cat /root/.ssh/id_ed25519.pub
EOS
)"
    grep -qxF "${pubkey}" "${HOME}/.ssh/authorized_keys" || echo "${pubkey}" >> "${HOME}/.ssh/authorized_keys"
  done
}

n1n2_revoke_fence_keys() {
  grep -q ' fence-virsh$' "${HOME}/.ssh/authorized_keys" 2>/dev/null || return 0
  log_phase "[phost] authorized_keys から fence_virsh 用の鍵を削除"
  sed -i '/ fence-virsh$/d' "${HOME}/.ssh/authorized_keys"
}
