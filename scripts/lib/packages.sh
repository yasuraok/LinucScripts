#!/usr/bin/env bash
# 第 1 章の共通セットアップで、phost に入れる道具。lib/common.sh の後に source する。何度実行しても同じ状態になる。

install_base_packages() {
  log_phase "[phost] パッケージの導入（dnf）"
  sudo dnf -y install dnf-plugins-core epel-release
  sudo dnf -y install \
    curl ca-certificates jq rsync git gnupg2 \
    qemu-kvm libvirt virt-install libvirt-client bridge-utils \
    nginx ansible-core cloud-init cloud-utils-growpart genisoimage nfs-utils \
    policycoreutils-python-utils util-linux procps-ng iproute iptables
  # phost は cloud-init で初期設定するホストではない。cloud-init は第 7 章で user-data の構文チェックに使うだけなので、起動時には動かさない
  sudo mkdir -p /etc/cloud
  sudo touch /etc/cloud/cloud-init.disabled
}

# Open vSwitch は、AlmaLinux 10 では CentOS NFV SIG のリポジトリにある（パッケージ名に版が付く）
install_openvswitch() {
  [[ -n "$(rpm -qa 'openvswitch3.*')" ]] && return 0
  log_phase "[phost] Open vSwitch の導入"
  sudo dnf -y install centos-release-nfv-openvswitch
  sudo dnf -y install openvswitch3.5
}

install_docker_ce() {
  command -v docker >/dev/null && return 0
  log_phase "[phost] Docker CE の導入"
  sudo dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo   # AlmaLinux は CentOS 用を使う
  sudo dnf -y install docker-ce docker-ce-cli containerd.io docker-compose-plugin
}

install_opentofu() {
  command -v tofu >/dev/null && return 0
  log_phase "[phost] OpenTofu の導入（公式のインストールスクリプト、rpm 形式）"
  local installer
  installer="$(mktemp)"
  curl -fsSL --connect-timeout 30 --max-time 180 https://get.opentofu.org/install-opentofu.sh -o "${installer}"
  sudo bash "${installer}" --install-method rpm </dev/null
  rm -f "${installer}"
}

enable_services() {
  log_phase "[phost] lab を libvirt・kvm・docker のグループに入れ、サービスを起動"
  sudo usermod -aG libvirt,kvm,docker "$(id -un)"
  sudo systemctl enable --now libvirtd docker openvswitch
}
