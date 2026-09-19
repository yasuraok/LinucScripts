#!/usr/bin/env bash
# 内側 VM（labnet 上）の共通ヘルパ。章 setup から source される。
# 正本の値は 1_環境設計/LAB_SPEC.md と一致させること。

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"
export LIBVIRT_DEFAULT_URI="${LIBVIRT_DEFAULT_URI:-qemu:///system}"

LAB_ROOT=/var/lib/lab3ps
LAB_IMAGES="${LAB_ROOT}/images"
LAB_DISKS="${LAB_ROOT}/disks"
LAB_SEEDS="${LAB_ROOT}/seed"
LAB_NET_NAME=labnet
LAB_NET_BRIDGE=virbr-lab3ps
LAB_NET_PREFIX=192.168.100

CIRROS_IMG="${LAB_IMAGES}/cirros-0.6.2-x86_64-disk.img"
CIRROS_URL="https://download.cirros-cloud.net/0.6.2/cirros-0.6.2-x86_64-disk.img"
DEBIAN_IMG="${LAB_IMAGES}/debian-12-generic-amd64.qcow2"
DEBIAN_URL="https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2"
# hv1 用（phost と同系 QEMU machine type が必要なライブマイグレーション先）
ALMA_IMG="${LAB_IMAGES}/AlmaLinux-10-GenericCloud-latest.x86_64.qcow2"
ALMA_URL="https://repo.almalinux.org/almalinux/10/cloud/x86_64/images/AlmaLinux-10-GenericCloud-latest.x86_64.qcow2"

lab_fail() { echo "FAIL: $*" >&2; exit 1; }

# グループ反映前のシェルでも動くよう、失敗時は sudo にフォールバックする
lab_virsh() {
  if virsh "$@" 2>/dev/null; then
    return 0
  fi
  sudo virsh "$@"
}

lab_virt_type() {
  if [[ -c /dev/kvm ]]; then echo kvm; else echo qemu; fi
}

lab_dirs() {
  sudo install -d -m 755 "${LAB_ROOT}" "${LAB_IMAGES}" "${LAB_DISKS}" "${LAB_SEEDS}" \
    "${LAB_ROOT}/migrate" "${LAB_ROOT}/ceph"
  sudo chown -R "$(id -un):$(id -gn)" "${LAB_ROOT}"
  chmod 755 "${LAB_ROOT}"
}

lab_ssh_ensure() {
  if [[ ! -f "${HOME}/.ssh/id_ed25519" ]]; then
    mkdir -p "${HOME}/.ssh" && chmod 700 "${HOME}/.ssh"
    ssh-keygen -t ed25519 -f "${HOME}/.ssh/id_ed25519" -N "" -C "lab3ps-phost" >/dev/null
  fi
  mkdir -p "${HOME}/.ssh" && chmod 700 "${HOME}/.ssh"
  # 内側 VM は作り直すたびにホスト鍵が変わる。accept-new では「既存鍵の変更」を拒否するため無効化する。
  local cfg="${HOME}/.ssh/config"
  local marker="# lab3ps-labnet"
  # 旧ブロック（User debian のみ等）があれば除去して差し替え
  if [[ -f "${cfg}" ]] && grep -qE "${marker}|Host ${LAB_NET_PREFIX}\\." "${cfg}" 2>/dev/null; then
    local tmp
    tmp="$(mktemp)"
    awk -v pfx="${LAB_NET_PREFIX}" -v marker="${marker}" '
      $0==marker {skip=1; next}
      $1=="Host" && ($2==(pfx ".*") || $2==(pfx ".31")) {skip=1; next}
      skip && /^Host / {skip=0}
      skip && NF==0 {skip=0; next}
      skip {next}
      {print}
    ' "${cfg}" > "${tmp}"
    mv "${tmp}" "${cfg}"
  fi
  {
    echo "${marker}"
    # hv1 (Alma) は .31。n1/n2 等は debian
    echo "Host ${LAB_NET_PREFIX}.31"
    echo "  User almalinux"
    echo "  StrictHostKeyChecking no"
    echo "  UserKnownHostsFile /dev/null"
    echo "  LogLevel ERROR"
    echo "  IdentityFile ~/.ssh/id_ed25519"
    echo "Host ${LAB_NET_PREFIX}.*"
    echo "  User debian"
    echo "  StrictHostKeyChecking no"
    echo "  UserKnownHostsFile /dev/null"
    echo "  LogLevel ERROR"
    echo "  IdentityFile ~/.ssh/id_ed25519"
  } >> "${cfg}"
  chmod 600 "${cfg}"
}

# Docker CE は FORWARD を DROP にし、DOCKER-USER 以外を通さない。
# libvirt 側の NAT/filter があっても、filter テーブルの DROP で内側 VM が外に出られない。
lab_net_docker_forward_ensure() {
  if ! sudo iptables -nL DOCKER-USER >/dev/null 2>&1; then
    return 0
  fi
  local br="${LAB_NET_BRIDGE}"
  if ! sudo iptables -C DOCKER-USER -i "${br}" -j ACCEPT 2>/dev/null; then
    sudo iptables -I DOCKER-USER -i "${br}" -j ACCEPT
  fi
  if ! sudo iptables -C DOCKER-USER -o "${br}" \
      -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null; then
    sudo iptables -I DOCKER-USER -o "${br}" \
      -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
  fi
}

lab_net_ensure() {
  if ! lab_virsh net-info "${LAB_NET_NAME}" >/dev/null 2>&1; then
    local tmp
    tmp="$(mktemp)"
    cat > "${tmp}" << EOF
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
    lab_virsh net-define "${tmp}"
    rm -f "${tmp}"
  fi
  lab_virsh net-start "${LAB_NET_NAME}" >/dev/null 2>&1 || true
  lab_virsh net-autostart "${LAB_NET_NAME}" >/dev/null 2>&1 || true
  lab_net_docker_forward_ensure
}

lab_fetch_one() {
  local url="$1" dest="$2"
  if [[ -f "${dest}" ]]; then
    echo "    OK: cached $(basename "${dest}")"
    return 0
  fi
  echo "    fetch $(basename "${dest}")"
  # cloud.debian.org 側ミラーの一時 TLS 障害で無限待ちしない
  curl -fL --retry 3 --connect-timeout 30 --max-time 900 \
    -o "${dest}.partial" "${url}"
  mv "${dest}.partial" "${dest}"
}

lab_fetch_images() {
  lab_fetch_one "${CIRROS_URL}" "${CIRROS_IMG}"
  lab_fetch_one "${DEBIAN_URL}" "${DEBIAN_IMG}"
}

lab_fetch_alma_image() {
  lab_fetch_one "${ALMA_URL}" "${ALMA_IMG}"
}

# 固定 IP 用 MAC（52:54:00:64:00:<host部の16進>）
lab_mac_for_ip() {
  local ip="$1"
  printf '52:54:00:64:00:%02x' "${ip##*.}"
}

lab_net_static_host() {
  local name="$1" ip="$2"
  local mac xml
  mac="$(lab_mac_for_ip "${ip}")"
  # pipefail + grep -q だとマッチ直後 SIGPIPE で偽陰性→二重登録になる
  xml="$(lab_virsh net-dumpxml "${LAB_NET_NAME}")"
  if grep -q "${mac}" <<<"${xml}"; then
    return 0
  fi
  lab_virsh net-update "${LAB_NET_NAME}" add ip-dhcp-host \
    "<host mac='${mac}' name='${name}' ip='${ip}'/>" --live --config
}

# cloud-init: virt-install の --cloud-init を使い NoCloud を確実に効かせる。
# 手製 seed ISO だと DataSourceNone になり SSH 鍵が入らない環境がある。
lab_create_debian() {
  local name="$1" ip="$2" mem="$3" userdata_src="$4"
  local disk userdata metadata
  disk="${LAB_DISKS}/${name}.qcow2"
  userdata="${LAB_SEEDS}/${name}-user-data"
  metadata="${LAB_SEEDS}/${name}-meta-data"

  if lab_virsh dominfo "${name}" >/dev/null 2>&1; then
    lab_virsh start "${name}" >/dev/null 2>&1 || true
    echo "    ${name}: already defined"
    return 0
  fi

  lab_net_static_host "${name}" "${ip}"
  qemu-img create -f qcow2 -F qcow2 -b "${DEBIAN_IMG}" "${disk}" 10G >/dev/null

  local pub
  pub="$(cat "${HOME}/.ssh/id_ed25519.pub")"
  sed "s|@LAB_SSH_PUBKEY@|${pub}|" "${userdata_src}" > "${userdata}"
  printf 'instance-id: %s\nlocal-hostname: %s\n' "${name}" "${name}" > "${metadata}"

  virt-install --connect "${LIBVIRT_DEFAULT_URI}" --name "${name}" \
    --memory "${mem}" --vcpus 1 \
    --virt-type "$(lab_virt_type)" \
    --disk path="${disk}",format=qcow2,bus=virtio \
    --network network="${LAB_NET_NAME}",mac="$(lab_mac_for_ip "${ip}")",model=virtio \
    --cloud-init "user-data=${userdata},meta-data=${metadata}" \
    --os-variant debian11 --import --graphics none --noautoconsole
}

lab_create_cirros() {
  local name="$1" mem="$2" virt_type="${3:-$(lab_virt_type)}"
  local disk="${LAB_DISKS}/${name}.qcow2"

  if lab_virsh dominfo "${name}" >/dev/null 2>&1; then
    lab_virsh start "${name}" >/dev/null 2>&1 || true
    echo "    ${name}: already defined"
    return 0
  fi
  qemu-img create -f qcow2 -F qcow2 -b "${CIRROS_IMG}" "${disk}" 1G >/dev/null
  virt-install --connect "${LIBVIRT_DEFAULT_URI}" --name "${name}" \
    --memory "${mem}" --vcpus 1 \
    --virt-type "${virt_type}" \
    --disk path="${disk}",format=qcow2,bus=virtio \
    --network network="${LAB_NET_NAME}",model=virtio \
    --os-variant generic --import --graphics none --noautoconsole
}

# AlmaLinux cloud（hv1 など）。disk_gb 省略時 20G（qemu-kvm 導入で 10G は足りない）
lab_create_alma() {
  local name="$1" ip="$2" mem="$3" userdata_src="$4" disk_gb="${5:-20}"
  local disk userdata metadata
  disk="${LAB_DISKS}/${name}.qcow2"
  userdata="${LAB_SEEDS}/${name}-user-data"
  metadata="${LAB_SEEDS}/${name}-meta-data"

  if lab_virsh dominfo "${name}" >/dev/null 2>&1; then
    lab_virsh start "${name}" >/dev/null 2>&1 || true
    echo "    ${name}: already defined"
    return 0
  fi

  [[ -f "${ALMA_IMG}" ]] || lab_fail "Alma image missing — run lab_fetch_alma_image first"
  lab_net_static_host "${name}" "${ip}"
  qemu-img create -f qcow2 -F qcow2 -b "${ALMA_IMG}" "${disk}" "${disk_gb}G" >/dev/null

  local pub
  pub="$(cat "${HOME}/.ssh/id_ed25519.pub")"
  sed "s|@LAB_SSH_PUBKEY@|${pub}|" "${userdata_src}" > "${userdata}"
  printf 'instance-id: %s\nlocal-hostname: %s\n' "${name}" "${name}" > "${metadata}"

  virt-install --connect "${LIBVIRT_DEFAULT_URI}" --name "${name}" \
    --memory "${mem}" --vcpus 1 \
    --virt-type "$(lab_virt_type)" \
    --disk path="${disk}",format=qcow2,bus=virtio \
    --network network="${LAB_NET_NAME}",mac="$(lab_mac_for_ip "${ip}")",model=virtio \
    --cloud-init "user-data=${userdata},meta-data=${metadata}" \
    --os-variant almalinux9 --import --graphics none --noautoconsole
}

lab_wait_ssh() {
  local ip="$1" tries="${2:-60}" user="${3:-debian}"
  local i
  local ssh_opts=(-o BatchMode=yes -o ConnectTimeout=5
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null)
  for i in $(seq 1 "${tries}"); do
    if ssh "${ssh_opts[@]}" "${user}@${ip}" true 2>/dev/null; then
      echo "    OK: ${ip} SSH ready (${user})"
      return 0
    fi
    sleep 5
  done
  lab_fail "SSH timeout for ${user}@${ip}"
}

lab_destroy() {
  local name
  for name in "$@"; do
    lab_virsh destroy "${name}" >/dev/null 2>&1 || true
    lab_virsh undefine "${name}" --snapshots-metadata --nvram >/dev/null 2>&1 \
      || lab_virsh undefine "${name}" >/dev/null 2>&1 || true
    rm -f "${LAB_DISKS}/${name}.qcow2" "${LAB_SEEDS}/${name}-seed.iso" \
      "${LAB_SEEDS}/${name}-user-data" "${LAB_SEEDS}/${name}-meta-data" 2>/dev/null || true
  done
}
