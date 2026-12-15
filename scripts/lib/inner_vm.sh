#!/usr/bin/env bash
# 内側 VM（phost の上で動かす VM）と、それをつなぐ libvirt のネットワーク labnet の共通部品。lib/common.sh の後に source する。

export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"

LAB_IMAGES="${LAB_ROOT}/images"
LAB_DISKS="${LAB_ROOT}/disks"
LAB_SEEDS="${LAB_ROOT}/seed"
LAB_NET_NAME=labnet
LAB_NET_BRIDGE=virbr-lab3ps
LAB_NET_PREFIX=192.168.100

# クラウドイメージは版を固定し、取得した直後にチェックサムで確かめる。
# Debian 12 の latest は毎日更新されるので、日付つきの版を使う（版を変えるときは、同じ版の SHA512SUMS の値に直す）。
CIRROS_IMG="${LAB_IMAGES}/cirros-0.6.2-x86_64-disk.img"
CIRROS_URL="https://download.cirros-cloud.net/0.6.2/cirros-0.6.2-x86_64-disk.img"
CIRROS_MD5="c8fc807773e5354afe61636071771906"
DEBIAN_BUILD="20261130-2678"
DEBIAN_IMG="${LAB_IMAGES}/debian-12-generic-amd64.qcow2"
DEBIAN_URL="https://cloud.debian.org/images/cloud/bookworm/${DEBIAN_BUILD}/debian-12-generic-amd64-${DEBIAN_BUILD}.qcow2"
DEBIAN_SHA512="2be00f35e3004397f884aa62727c6e5821a4e1977ea11fd6d981b9478c9b33244251fa9fed664b2801407757459ec6f34f48b677c602adb84facbb0b243e6159"

SSH_CONFIG_MARKER="# lab3ps-labnet"

# ---- 第 1 章の共通セットアップで使う ------------------------------------------------------------

lab_dirs() {
  sudo install -d -m 755 "${LAB_ROOT}" "${LAB_IMAGES}" "${LAB_DISKS}" "${LAB_SEEDS}" "${LAB_ROOT}/migrate" "${LAB_ROOT}/ceph"
  sudo chown -R "$(id -un):$(id -gn)" "${LAB_ROOT}"
}

# phost の SSH 鍵と、labnet の VM へつなぐときの設定。内側 VM は作り直すたびにホスト鍵が変わるので、ホスト鍵は確かめない。
lab_ssh_ensure() {
  mkdir -p "${HOME}/.ssh" && chmod 700 "${HOME}/.ssh"
  [[ -f "${HOME}/.ssh/id_ed25519" ]] || ssh-keygen -t ed25519 -f "${HOME}/.ssh/id_ed25519" -N "" -C "lab3ps-phost" >/dev/null
  if ! grep -qx "${SSH_CONFIG_MARKER}" "${HOME}/.ssh/config" 2>/dev/null; then
    cat >> "${HOME}/.ssh/config" <<EOF
${SSH_CONFIG_MARKER}
Host ${LAB_NET_PREFIX}.*
  User debian
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
  IdentityFile ~/.ssh/id_ed25519
EOF
  fi
  chmod 600 "${HOME}/.ssh/config"
}

# labnet: NAT でインターネットへ出られる、内側 VM 用のネットワーク（192.168.100.0/24、phost 側は .1）
lab_net_ensure() {
  if ! sudo virsh net-info "${LAB_NET_NAME}" >/dev/null 2>&1; then
    local xml
    xml="$(mktemp)"
    cat > "${xml}" <<EOF
<network>
  <name>${LAB_NET_NAME}</name>
  <forward mode='nat'/>
  <bridge name='${LAB_NET_BRIDGE}' stp='on' delay='0'/>
  <domain name='lab.3ps.local'/>
  <ip address='${LAB_NET_PREFIX}.1' netmask='255.255.255.0'>
    <dhcp>
      <range start='${LAB_NET_PREFIX}.100' end='${LAB_NET_PREFIX}.199'/>
    </dhcp>
  </ip>
</network>
EOF
    sudo virsh net-define "${xml}"
    rm -f "${xml}"
  fi
  grep -qx "${LAB_NET_NAME}" <<<"$(sudo virsh net-list --name)" || sudo virsh net-start "${LAB_NET_NAME}"   # 起動中の一覧（言語に依らない）
  sudo virsh net-autostart "${LAB_NET_NAME}" >/dev/null
}

# lab_fetch_one URL DEST md5|sha512 HASH — 取得済みなら何もしない
lab_fetch_one() {
  local url="$1" dest="$2" algo="$3" want="$4" got
  if [[ -f "${dest}" ]]; then
    log_info "OK: 取得済み $(basename "${dest}")"
    return 0
  fi
  log_info "取得: $(basename "${dest}")"
  curl -fL --retry 3 --connect-timeout 30 --max-time 900 -o "${dest}.partial" "${url}"
  got="$("${algo}sum" "${dest}.partial" | awk '{print $1}')"
  if [[ "${got}" != "${want}" ]]; then
    rm -f "${dest}.partial"
    fail "$(basename "${dest}") のチェックサム（${algo}）が一致しません（取得の途中で壊れた可能性）。もう一度実行してください"
  fi
  mv "${dest}.partial" "${dest}"
}

lab_fetch_images() {
  lab_fetch_one "${CIRROS_URL}" "${CIRROS_IMG}" md5 "${CIRROS_MD5}"
  lab_fetch_one "${DEBIAN_URL}" "${DEBIAN_IMG}" sha512 "${DEBIAN_SHA512}"
}

# ---- 各章で内側 VM を扱うときに使う（libvirt のグループが反映済みの前提） ------------------------------

lab_virt_type() { if [[ -c /dev/kvm ]]; then echo kvm; else echo qemu; fi; }

# Docker（第 4 章）は iptables の FORWARD を DROP にするため、そのままでは labnet の VM が外（apt のミラー）へ出られない。
# Docker が用意した DOCKER-USER チェーンに、labnet の転送を許可するルールを足す（phost の再起動で消える）。
lab_net_allow_docker_forward() {
  sudo iptables -n -L DOCKER-USER >/dev/null 2>&1 || return 0
  log_phase "[phost] Docker の転送の制限から labnet を外す"
  sudo iptables -C DOCKER-USER -i "${LAB_NET_BRIDGE}" -j ACCEPT 2>/dev/null \
    || sudo iptables -I DOCKER-USER -i "${LAB_NET_BRIDGE}" -j ACCEPT
  sudo iptables -C DOCKER-USER -o "${LAB_NET_BRIDGE}" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null \
    || sudo iptables -I DOCKER-USER -o "${LAB_NET_BRIDGE}" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
}

lab_net_disallow_docker_forward() {
  sudo iptables -n -L DOCKER-USER >/dev/null 2>&1 || return 0
  sudo iptables -D DOCKER-USER -i "${LAB_NET_BRIDGE}" -j ACCEPT 2>/dev/null || true
  sudo iptables -D DOCKER-USER -o "${LAB_NET_BRIDGE}" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
}

# 固定 IP は、IP から決めた MAC アドレスを labnet の DHCP に登録して割り当てる（52:54:00:64:00:<ホスト部>）
lab_mac_for_ip() { printf '52:54:00:64:00:%02x' "${1##*.}"; }

lab_net_static_host() {
  local name="$1" ip="$2" mac
  mac="$(lab_mac_for_ip "${ip}")"
  grep -q "${mac}" <<<"$(virsh net-dumpxml "${LAB_NET_NAME}")" && return 0
  virsh net-update "${LAB_NET_NAME}" add ip-dhcp-host "<host mac='${mac}' name='${name}' ip='${ip}'/>" --live --config
}

# lab_create_debian NAME IP MEM_MB USER_DATA — Debian のクラウドイメージから VM を作り、cloud-init で初期設定する
# user-data の @LAB_SSH_PUBKEY@ は、phost の公開鍵に置き換える。
lab_create_debian() {
  local name="$1" ip="$2" mem="$3" userdata_src="$4"
  local disk="${LAB_DISKS}/${name}.qcow2" userdata="${LAB_SEEDS}/${name}-user-data" metadata="${LAB_SEEDS}/${name}-meta-data"
  virsh dominfo "${name}" >/dev/null 2>&1 && fail "VM ${name} が既にあります。前の章の片付けを実行してから、やり直してください"

  lab_net_static_host "${name}" "${ip}"
  qemu-img create -f qcow2 -F qcow2 -b "${DEBIAN_IMG}" "${disk}" 10G >/dev/null
  sed "s|@LAB_SSH_PUBKEY@|$(cat "${HOME}/.ssh/id_ed25519.pub")|" "${userdata_src}" > "${userdata}"
  printf 'instance-id: %s\nlocal-hostname: %s\n' "${name}" "${name}" > "${metadata}"
  virt-install --name "${name}" --memory "${mem}" --vcpus 1 --virt-type "$(lab_virt_type)" \
    --disk path="${disk}",format=qcow2,bus=virtio \
    --network network="${LAB_NET_NAME}",mac="$(lab_mac_for_ip "${ip}")",model=virtio \
    --cloud-init "user-data=${userdata},meta-data=${metadata}" \
    --os-variant debian11 --import --graphics none --noautoconsole
}

lab_ssh_ready() { ssh -o BatchMode=yes -o ConnectTimeout=5 "debian@$1" true; }

# lab_wait_vm IP — SSH でログインでき、cloud-init（パッケージの導入を含む）が終わるまで待つ
lab_wait_vm() {
  wait_until "$1 への SSH の接続" 300 lab_ssh_ready "$1"
  log_info "$1 の cloud-init の完了を待っています（パッケージの導入を含むため数分かかる）"
  ssh "debian@$1" 'sudo cloud-init status --wait' >/dev/null || fail "$1 の cloud-init が失敗しました（ssh debian@$1 sudo cloud-init status --long で確認）"
}

lab_destroy() {
  local name
  for name in "$@"; do
    virsh dominfo "${name}" >/dev/null 2>&1 || continue
    log_phase "[phost] ${name} を破棄"
    virsh destroy "${name}" >/dev/null 2>&1 || true   # 止まっていれば失敗するが、それでよい
    virsh undefine "${name}" --nvram --snapshots-metadata >/dev/null
    rm -f "${LAB_DISKS}/${name}.qcow2" "${LAB_SEEDS}/${name}-user-data" "${LAB_SEEDS}/${name}-meta-data"
  done
}
