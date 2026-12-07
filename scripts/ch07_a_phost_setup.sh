#!/usr/bin/env bash
# 第7章の事前セットアップ — n1・n2（Ansible の管理対象）、Ansible と OpenTofu の作業ディレクトリ、libvirt の disks プール、Zabbix（Compose）
# 前提: 第 1 章の共通セットアップが済んでいること。第 6 章の n1・n2 が残っていれば、そのまま使う。
# やり直したいとき: ch07_c_phost_down.sh で片付けてから、もう一度実行する。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/inner-vm.sh
source "${SCRIPT_DIR}/lib/inner-vm.sh"
# shellcheck source=lib/check-env.sh
source "${SCRIPT_DIR}/lib/check-env.sh"
check_env --host phost --groups --libvirt-net labnet --services "docker" --cmds "virsh docker tofu ansible-playbook" --net "registry-1.docker.io auth.docker.io"
# shellcheck source=lib/n1n2.sh
source "${SCRIPT_DIR}/lib/n1n2.sh"
LAB_COMPOSE="${SCRIPT_DIR}/lab"

n1n2_create

echo "==> [ch07/setup] Ansible 作業ディレクトリ (~/lab3ps/ansible)"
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
cp -f "${SCRIPT_DIR}/ch07/ansible/site.yml" "${HOME}/lab3ps/ansible/site.yml"
rsync -a --delete "${SCRIPT_DIR}/ch07/ansible/roles/" "${HOME}/lab3ps/ansible/roles/"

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

echo "==> [ch07/setup] OpenTofu 作業ディレクトリ (~/lab3ps/tofu)"
mkdir -p "${HOME}/lab3ps/tofu"
rm -rf "${HOME}/lab3ps/tofu/.terraform" "${HOME}/lab3ps/tofu/.terraform.lock.hcl"
cp -f "${SCRIPT_DIR}/ch07/tofu/main.tf" "${HOME}/lab3ps/tofu/main.tf"

echo "==> [ch07/setup] libvirt storage pool disks"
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

echo "==> [ch07/setup] Zabbix (Compose)"
rm -f "${LAB_ROOT}/.zabbix-skipped"
cd "${LAB_COMPOSE}"
docker compose --profile zabbix up -d \
  || lab_fail "Zabbix compose failed — need more RAM on phost or fix compose"

# 起動した直後に、Web 画面が応答することまで確かめる（DB の初期化を含むため数分かかることがある）
for i in $(seq 1 30); do
  curl -fsS -o /dev/null http://127.0.0.1:18080/ && break
  echo "    Zabbix の Web 画面の応答を待っています (${i}/30)"
  sleep 10
done
curl -fsS -o /dev/null http://127.0.0.1:18080/ \
  || lab_fail "Zabbix の Web 画面(:18080)が応答しません。docker compose --profile zabbix logs で確認してください（メモリ不足の可能性もあります）"
echo "    OK: Zabbix の Web 画面(:18080)が応答しています"

echo "OK: ch07/setup"
