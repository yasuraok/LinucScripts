#!/usr/bin/env bash
# 第6章事前セットアップ — Ansible/OpenTofu 作業ディレクトリ、Zabbix、（無ければ）n1/n2
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../lib/inner-vm.sh
source "${SCRIPT_DIR}/../lib/inner-vm.sh"
# shellcheck source=../lib/check-env.sh
source "${SCRIPT_DIR}/../lib/check-env.sh"
check_env --groups --services "libvirtd docker" --cmds "virsh docker tofu ansible-playbook" --net "registry-1.docker.io auth.docker.io"
LAB_COMPOSE="$(cd "${SCRIPT_DIR}/../lab" && pwd)"

N1_IP="${LAB_NET_PREFIX}.11"
N2_IP="${LAB_NET_PREFIX}.12"

lab_dirs
lab_net_ensure
lab_fetch_images
lab_ssh_ensure

echo "==> [ch06/setup] n1/n2（第5章から継続。無ければ払い出し、停止なら起動）"
lab_create_debian n1 "${N1_IP}" 768 "${SCRIPT_DIR}/../ch05/user-data-n1.yaml"
lab_create_debian n2 "${N2_IP}" 768 "${SCRIPT_DIR}/../ch05/user-data-n2.yaml"
lab_wait_ssh "${N1_IP}" 120
lab_wait_ssh "${N2_IP}" 120
echo "==> [ch06/setup] cloud-init 完了待ち"
for ip in "${N1_IP}" "${N2_IP}"; do
  ssh "debian@${ip}" 'sudo cloud-init status --wait'
done

echo "==> [ch06/setup] Ansible 作業ディレクトリ (~/lab3ps/ansible)"
# 非ログイン SSH 等で LC_ALL=C だと Ansible が UTF-8 必須で落ちる
export LANG="${LANG:-C.UTF-8}"
export LC_ALL=C.UTF-8
mkdir -p "${HOME}/lab3ps/ansible"
cat > "${HOME}/lab3ps/ansible/inventory.ini" << EOF
[lab]
n1 ansible_host=${N1_IP}
n2 ansible_host=${N2_IP}

[lab:vars]
ansible_user=debian
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_common_args=-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ControlMaster=no
EOF
cp -f "${SCRIPT_DIR}/ansible/site.yml" "${HOME}/lab3ps/ansible/site.yml"
rsync -a --delete "${SCRIPT_DIR}/ansible/roles/" "${HOME}/lab3ps/ansible/roles/"

# vault（ラボ用・平文パスワードファイル。本番では使わない）
echo 'lab3ps-vault' > "${HOME}/lab3ps/ansible/.vault_pass"
chmod 600 "${HOME}/lab3ps/ansible/.vault_pass"
mkdir -p "${HOME}/lab3ps/ansible/group_vars/all"
cat > /tmp/lab3ps-vault-plain.yml << 'EOF'
vault_lab_note: "lab3ps ansible vault demo"
EOF
ansible-vault encrypt /tmp/lab3ps-vault-plain.yml \
  --vault-password-file "${HOME}/lab3ps/ansible/.vault_pass" \
  --output "${HOME}/lab3ps/ansible/group_vars/all/vault.yml"
rm -f /tmp/lab3ps-vault-plain.yml

echo "==> [ch06/setup] OpenTofu 作業ディレクトリ (~/lab3ps/tofu)"
mkdir -p "${HOME}/lab3ps/tofu"
rm -rf "${HOME}/lab3ps/tofu/.terraform" "${HOME}/lab3ps/tofu/.terraform.lock.hcl"
cp -f "${SCRIPT_DIR}/tofu/main.tf" "${HOME}/lab3ps/tofu/main.tf"

echo "==> [ch06/setup] libvirt storage pool disks"
# lab_dirs 配下は libvirt が自動で disks/migrate/seed プールを拾うことがある。
# グループ名: Alma/RHEL は qemu、Debian 系は libvirt-qemu
libvirt_disk_group=libvirt
getent group qemu >/dev/null && libvirt_disk_group=qemu
getent group libvirt-qemu >/dev/null && libvirt_disk_group=libvirt-qemu
sudo install -d -m 2775 -o root -g "${libvirt_disk_group}" /var/lib/lab3ps/disks
sudo chmod 2775 /var/lib/lab3ps/disks
if ! virsh pool-info disks >/dev/null 2>&1; then
  virsh pool-define-as disks dir --target /var/lib/lab3ps/disks >/dev/null
  virsh pool-build disks >/dev/null 2>&1 || true
fi
virsh pool-start disks >/dev/null 2>&1 || true
virsh pool-autostart disks >/dev/null 2>&1 || true

# SELinux/AppArmor は /var/lib/lab3ps 配下を拒否することがあるため、ラボでは無効化する
if sudo grep -qE '^[[:space:]]*security_driver[[:space:]]*=' /etc/libvirt/qemu.conf; then
  sudo sed -i -E 's/^[[:space:]]*security_driver[[:space:]]*=.*/security_driver = "none"/' \
    /etc/libvirt/qemu.conf
else
  printf '\n# lab3ps: allow disks under /var/lib/lab3ps\nsecurity_driver = "none"\n' \
    | sudo tee -a /etc/libvirt/qemu.conf >/dev/null
fi
sudo systemctl restart libvirtd >/dev/null
sleep 2

# 前回の失敗で残った t1 を掃除（tofu の state 外）
lab_destroy t1 2>/dev/null || true
virsh vol-delete --pool disks t1.qcow2 >/dev/null 2>&1 || true
rm -f /var/lib/lab3ps/disks/t1.qcow2 2>/dev/null || true

echo "==> [ch06/setup] Zabbix (Compose)"
rm -f "${LAB_ROOT}/.zabbix-skipped"
cd "${LAB_COMPOSE}"
docker compose --profile zabbix up -d \
  || lab_fail "Zabbix compose failed — need more RAM on phost (see LAB_SPEC.md) or fix compose"

# 起動した直後に、Web 画面が応答することまで確かめる（DB の初期化を含むため数分かかることがある）
for i in $(seq 1 30); do
  curl -fsS -o /dev/null http://127.0.0.1:18080/ && break
  echo "    Zabbix の Web 画面の応答を待っています (${i}/30)"
  sleep 10
done
curl -fsS -o /dev/null http://127.0.0.1:18080/ \
  || lab_fail "Zabbix の Web 画面(:18080)が応答しません。docker compose --profile zabbix logs で確認してください（メモリ不足の可能性もあります）"
echo "    OK: Zabbix の Web 画面(:18080)が応答しています"

echo "OK: ch06/setup"
