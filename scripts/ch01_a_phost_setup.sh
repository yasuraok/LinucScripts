#!/usr/bin/env bash
# 第 1 章の共通セットアップ — phost 用。本編の全章が使う道具（libvirt、Open vSwitch、Docker、OpenTofu、Ansible など）と、
# ラボ用のディレクトリ・SSH 鍵・labnet・クラウドイメージを用意する。AlmaLinux 10 専用。何度実行しても同じ状態になる。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"

# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --net "repo.almalinux.org mirrors.fedoraproject.org download.docker.com get.opentofu.org packages.opentofu.org download.cirros-cloud.net cloud.debian.org"

# このスクリプトで usermod したグループは、ログインし直すまで現在のシェルに反映されない。
# そのため、このスクリプトの中だけ、virsh は sudo で実行する（章の setup は反映済みを前提にする）。
lab_virsh() {
  sudo virsh "$@"
}

echo "==> [ch01/setup] packages (dnf)"
sudo dnf -y install dnf-plugins-core epel-release
sudo dnf -y install \
  curl ca-certificates jq rsync git gnupg2 \
  qemu-kvm libvirt virt-install libvirt-client \
  bridge-utils \
  nginx \
  ansible-core \
  cloud-init cloud-utils-growpart genisoimage \
  nfs-utils \
  policycoreutils-python-utils \
  util-linux procps-ng iproute iptables

# Open vSwitch（Alma 10 は NFV SIG の openvswitch3.x）
ovs_installed() {
  rpm -q openvswitch >/dev/null 2>&1 \
    || rpm -qa 'openvswitch3.*' 2>/dev/null | grep -qE '^openvswitch3\.[0-9]+-[0-9]'
}
if ! ovs_installed; then
  echo "==> [ch01/setup] openvswitch"
  sudo dnf -y install centos-release-nfv-openvswitch 2>/dev/null || true
  # 版付きパッケージ名（新しい方から試す）
  if ! sudo dnf -y install openvswitch3.5; then
    sudo dnf -y install openvswitch3.4 \
      || sudo dnf -y install openvswitch \
      || lab_fail "openvswitch package not found — enable centos-nfv-openvswitch and retry"
  fi
fi

install_docker_ce() {
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    local ver
    ver="$(docker compose version 2>/dev/null | head -1 || true)"
    echo "    OK: docker + compose (${ver})"
    return 0
  fi
  echo "==> [ch01/setup] Docker CE"
  # Alma は CentOS 用 docker-ce.repo を利用
  if [[ ! -f /etc/yum.repos.d/docker-ce.repo ]]; then
    sudo dnf config-manager --add-repo \
      https://download.docker.com/linux/centos/docker-ce.repo
  fi
  sudo dnf -y install docker-ce docker-ce-cli containerd.io docker-compose-plugin \
    || lab_fail "docker-ce install failed"
  sudo systemctl enable --now docker
  docker compose version >/dev/null \
    || lab_fail "docker compose plugin missing after install"
}

install_opentofu() {
  if command -v tofu >/dev/null 2>&1; then
    local ver
    ver="$(tofu version 2>/dev/null | head -1 || true)"
    echo "    OK: ${ver}"
    return 0
  fi
  echo "==> [ch01/setup] OpenTofu (rpm install script)"
  curl -fsSL --connect-timeout 30 --max-time 180 \
    https://get.opentofu.org/install-opentofu.sh -o /tmp/install-opentofu.sh
  chmod +x /tmp/install-opentofu.sh
  sudo /tmp/install-opentofu.sh --install-method rpm </dev/null
  rm -f /tmp/install-opentofu.sh
  local ver
  ver="$(tofu version 2>/dev/null | head -1 || true)"
  [[ -n "${ver}" ]] || lab_fail "tofu missing after install"
  echo "    OK: ${ver}"
}

# phost 自体は cloud 環境ではないので cloud-init を無効化して残す（schema 検証用）
sudo mkdir -p /etc/cloud
sudo touch /etc/cloud/cloud-init.disabled

install_docker_ce
install_opentofu

echo "==> [ch01/setup] groups / services"
sudo usermod -aG libvirt,kvm,docker "$(id -un)"
sudo systemctl enable --now libvirtd docker >/dev/null 2>&1 || true
# OVS のユニット名は版で異なる
sudo systemctl enable --now openvswitch 2>/dev/null \
  || sudo systemctl enable --now openvswitch-switch 2>/dev/null \
  || true
echo "==> [ch01/setup] lab dirs / ssh key / labnet / images"
lab_dirs
lab_ssh_ensure
lab_net_ensure
lab_fetch_images

echo "==> [ch01/setup] kvm check"
if [[ -c /dev/kvm ]]; then
  echo "    /dev/kvm OK (KVM 加速が使えます)"
else
  echo "WARN: /dev/kvm がありません — 内側 VM は TCG（低速）で動きます" >&2
fi

echo "OK: ch01/setup（グループ反映のため一度ログインし直してください）"
