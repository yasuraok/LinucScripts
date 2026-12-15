#!/usr/bin/env bash
# phost・phost2 が、本書（第 1 章）が想定する状態になっているかを確認する（読み取り専用。何も変更しない）。
# 各章のセットアップ・片付けのスクリプトと ch01_a_phost_setup.sh が、実行の最初に呼ぶ。学習者が手で実行する必要はない。
#
#   source lib/check_env.sh
#   check_env --host phost|phost2 [--groups] [--libvirt-net NAME] [--services "svc1 svc2 ..."] [--cmds "cmd1 cmd2 ..."] [--net "host1 host2 ..."]
#
#     --groups  ユーザーが libvirt / kvm / docker グループで、現在のシェルにも反映されていること
#               （ch01_a_phost_setup.sh のあとにログインし直していないと FAIL）
#     --host      このスクリプトを実行してよいホスト（必須）。ホスト名（hostname -f）が、そのホストの FQDN
#                 （phost.lab.3ps.local、phost2.lab.3ps.local）でなければ、即座に止める（ホストの取り違えのロック）。
#                 ホストごとの下限（vCPU、メモリ、ディスク）も、これで決まる。スクリプトの中では、ホストの種類による分岐はしない
#     --libvirt-net  libvirt のネットワーク（例: labnet）が起動していること。再起動後は、最初の virsh で virtnetworkd が起動し、
#                    自動起動のネットワークが立ち上がるまで数秒かかるので、最大 30 秒待つ
#     --services  サービスが使えること（docker は systemd で起動していること。libvirtd は virsh で接続できること）
#     --cmds    その章が使うコマンドがあること
#     --net     その章が取得する先（HTTPS）へ届くこと。HTTP の応答があれば届いたと見なす
#
# FAIL が 1 つでもあれば、すべての項目を表示したあとで戻り値 1 を返す（呼び出し側は set -e で止まる）。
# 想定と違う環境は、補って続行せず、何が違うかと直し方を示して止める。

check_env() (
  set -u
  CHECK_GROUPS=0
  CHECK_CMDS=""
  CHECK_SERVICES=""
  CHECK_HOST=""
  CHECK_LIBVIRT_NET=""
  CHECK_NET=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --groups) CHECK_GROUPS=1; shift ;;
      --host) CHECK_HOST="${2:-}"; shift 2 ;;
      --libvirt-net) CHECK_LIBVIRT_NET="${2:-}"; shift 2 ;;
      --services) CHECK_SERVICES="${2:-}"; shift 2 ;;
      --cmds)   CHECK_CMDS="${2:-}"; shift 2 ;;
      --net)    CHECK_NET="${2:-}"; shift 2 ;;
      *) echo "usage: check_env --host phost|phost2 [--groups] [--libvirt-net NAME] [--services \"...\"] [--cmds \"...\"] [--net \"...\"]" >&2; exit 2 ;;
    esac
  done

  # ホストごとの FQDN と下限。下限は、本編第 1 章の VM の作り方（phost は RAM 6GB 固定・ディスク 40GB、
  # phost2 は RAM 2GB 固定・ディスク 40GB）に合わせた暫定値。全章を通した実測で見直す。
  case "${CHECK_HOST}" in
    phost)  HOST_FQDN="phost.lab.3ps.local";  need_mem_mb=5000; need_cpus=2; need_free_gb=10 ;;
    phost2) HOST_FQDN="phost2.lab.3ps.local"; need_mem_mb=1500; need_cpus=1; need_free_gb=5 ;;
    *) echo "usage: check_env --host phost|phost2 ..." >&2; exit 2 ;;
  esac

  n_fail=0
  n_warn=0
  ok()   { echo "OK:   $*"; }
  warn() { echo "WARN: $*"; n_warn=$((n_warn + 1)); }
  fail() { echo "FAIL: $*"; n_fail=$((n_fail + 1)); }
  note() { echo "      $*"; }

  echo "== 実習環境チェック（${CHECK_HOST}） =="

  echo "-- 実行ユーザーと sudo"
  if [ "$(id -u)" -eq 0 ]; then
    fail "root で実行されています。第 1 章で作った一般ユーザー lab で実行してください（スクリプトの中で sudo を使います）"
  else
    ok "実行ユーザー: $(id -un)"
    if sudo -n true 2>/dev/null; then
      ok "sudo: パスワードなしで実行できます"
    else
      fail "sudo がパスワードなしで実行できません"
      note "第 1 章の「対話なし sudo ログインの許可」（/etc/sudoers.d/90-lab-nopasswd）を実施してください"
    fi
  fi

  echo "-- OS・リソース"
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    case "${ID:-}:${VERSION_ID:-}" in
      almalinux:10*) ok "OS: ${PRETTY_NAME:-AlmaLinux 10}" ;;
      *) fail "OS が ${PRETTY_NAME:-不明} です。phost は AlmaLinux 10 が前提です（第 1 章の OS のインストール）" ;;
    esac
  else
    fail "/etc/os-release がありません"
  fi

  cpus="$(nproc)"
  if [ "${cpus}" -ge "${need_cpus}" ]; then
    ok "vCPU: ${cpus}"
  else
    fail "vCPU が ${cpus} です。${need_cpus} 以上を割り当ててください"
  fi

  mem_mb="$(awk '/^MemTotal:/ {print int($2/1024)}' /proc/meminfo)"
  if [ "${mem_mb}" -ge "${need_mem_mb}" ]; then
    ok "メモリ: ${mem_mb}MB"
  else
    fail "メモリが ${mem_mb}MB です。第 1 章の表のとおり固定で割り当ててください（phost は 6GB、phost2 は 2GB）"
  fi

  free_gb="$(df -BG --output=avail / | tail -1 | tr -dc '0-9')"
  if [ "${free_gb:-0}" -ge "${need_free_gb}" ]; then
    ok "/ の空き: ${free_gb}GB"
  else
    fail "/ の空きが ${free_gb:-0}GB です（${need_free_gb}GB 以上が必要）。ディスクは 40GB 以上にしてください"
  fi

  if [ -c /dev/kvm ]; then
    ok "/dev/kvm: あり（KVM 加速が使えます）"
  else
    # 設計上の縮退: 入れ子の仮想化が使えない環境では、内側 VM を TCG（低速）で動かす
    warn "/dev/kvm がありません。内側 VM は TCG（低速）で動きます（入れ子の仮想化を有効にすると速くなります）"
  fi

  if [ "${CHECK_GROUPS}" -eq 1 ]; then
    echo "-- グループ"
    for g in libvirt kvm docker; do
      if grep -qx "$g" <<<"$(id -nG | tr ' ' '\n')"; then
        ok "グループ ${g}: 現在のシェルに反映済み"
      else
        fail "グループ ${g} が現在のシェルに反映されていません。一度ログアウトして、ログインし直してください"
      fi
    done
  fi

  echo "-- ホスト名（実行するホストのロック）"
  cur_fqdn="$(hostname -f 2>/dev/null || hostname)"
  if [ "${cur_fqdn}" = "${HOST_FQDN}" ]; then
    ok "ホスト名: ${cur_fqdn}"
  else
    fail "このスクリプトは ${CHECK_HOST} 用です。ここは ${cur_fqdn} です（${HOST_FQDN} で実行してください。ホスト名を設定していなければ、第 1 章の手順の sudo hostnamectl set-hostname ${HOST_FQDN}）"
  fi

  if [ -n "${CHECK_LIBVIRT_NET}" ]; then
    echo "-- libvirt のネットワーク"
    # AlmaLinux 10 の libvirt は、モジュラーデーモンがソケット起動で動く。virtnetworkd は最初の virsh の接続で起動し、
    # そのときに自動起動のネットワークが立ち上がる（再起動直後は数秒かかる）。そのため、起動するまで待つ
    net_up=0
    for _ in $(seq 1 30); do
      if grep -qx "${CHECK_LIBVIRT_NET}" <<<"$(virsh -c qemu:///system net-list --name 2>/dev/null)"; then
        net_up=1
        break
      fi
      sleep 1
    done
    if [ "${net_up}" -eq 1 ]; then
      ok "libvirt ネットワーク ${CHECK_LIBVIRT_NET}: 起動しています"
    else
      fail "libvirt ネットワーク ${CHECK_LIBVIRT_NET} が 30 秒以内に起動しません。第 1 章の共通セットアップ（ch01_a_phost_setup.sh）を実施するか、virsh -c qemu:///system net-start ${CHECK_LIBVIRT_NET} を実行してください"
    fi
  fi

  if [ -n "${CHECK_SERVICES}" ]; then
    echo "-- サービス"
    for svc in ${CHECK_SERVICES}; do
      if [ "${svc}" = libvirtd ]; then
        # AlmaLinux 10 の libvirt は、モジュラーデーモン（virtqemud など）がソケット起動で動く。
        # libvirtd.service は起動していなくても、virsh が接続できれば libvirt は使える（再起動後も同じ）
        if virsh -c qemu:///system version >/dev/null 2>&1; then
          ok "libvirt: qemu:///system に接続できます"
        else
          fail "libvirt に接続できません（virsh -c qemu:///system）。第 1 章の共通セットアップ（ch01_a_phost_setup.sh）を実施してください"
        fi
      elif systemctl is-active --quiet "${svc}"; then
        ok "サービス: ${svc} が起動しています"
      else
        fail "サービス ${svc} が起動していません。第 1 章の共通セットアップ（ch01_a_phost_setup.sh）を実施してください"
      fi
    done
  fi

  if [ -n "${CHECK_CMDS}" ]; then
    echo "-- コマンド"
    for c in ${CHECK_CMDS}; do
      if command -v "$c" >/dev/null 2>&1 || [ -x "/usr/sbin/$c" ] || [ -x "/sbin/$c" ]; then
        ok "コマンド: ${c}"
      else
        fail "コマンドがありません: ${c}（第 1 章の共通セットアップ、または章の導入を確認してください）"
      fi
    done
  fi

  if [ -n "${CHECK_NET}" ]; then
    echo "-- 外向き通信（HTTPS）"
    for h in ${CHECK_NET}; do
      code="$(curl -sS -o /dev/null -w '%{http_code}' --connect-timeout 10 --max-time 20 "https://${h}/" 2>/dev/null || true)"
      if [ -n "${code}" ] && [ "${code}" != "000" ]; then
        ok "${h}: 届きます（HTTP ${code}）"
      else
        fail "${h} に届きません（443/TCP）。プロキシやファイアウォール、DNS を確認してください"
      fi
    done
  fi

  echo "-- 結果: FAIL ${n_fail} 件、WARN ${n_warn} 件"
  [ "${n_fail}" -eq 0 ]
)
