#!/usr/bin/env bash
# 第 7 章の IaC の作業ディレクトリ（~/lab3ps/ansible、~/lab3ps/tofu）と、OpenTofu が使う libvirt のプール。lib/common.sh・lib/n1n2.sh の後に source する。
# 元になるファイルは ch07/ansible と ch07/tofu にある。作業ディレクトリは、実習で書き換えてよい写し。

ANSIBLE_DIR="${HOME}/lab3ps/ansible"
TOFU_DIR="${HOME}/lab3ps/tofu"

ansible_workdir_prepare() {
  log_phase "[phost] Ansible の作業ディレクトリ（${ANSIBLE_DIR}）"
  mkdir -p "${ANSIBLE_DIR}/group_vars/all"
  cat > "${ANSIBLE_DIR}/inventory.ini" <<EOF
[lab]
n1 ansible_host=${N1_IP}
n2 ansible_host=${N2_IP}

[lab:vars]
ansible_user=debian
ansible_python_interpreter=/usr/bin/python3
ansible_ssh_common_args=-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ControlMaster=no
EOF
  cp -f "${SCRIPTS_DIR}/ch07/ansible/site.yml" "${ANSIBLE_DIR}/site.yml"
  rsync -a --delete "${SCRIPTS_DIR}/ch07/ansible/roles/" "${ANSIBLE_DIR}/roles/"
  # vault の例: パスワードファイル（実習用。本番ではこの形で置かない）と、暗号化した変数ファイル
  echo 'lab3ps-vault' > "${ANSIBLE_DIR}/.vault_pass"
  chmod 600 "${ANSIBLE_DIR}/.vault_pass"
  echo 'vault_lab_note: "lab3ps ansible vault demo"' \
    | LC_ALL=C.UTF-8 ansible-vault encrypt --vault-password-file "${ANSIBLE_DIR}/.vault_pass" \
        --output "${ANSIBLE_DIR}/group_vars/all/vault.yml" -
}

tofu_workdir_prepare() {
  log_phase "[phost] OpenTofu の作業ディレクトリ（${TOFU_DIR}）"
  mkdir -p "${TOFU_DIR}"
  rm -rf "${TOFU_DIR}/.terraform" "${TOFU_DIR}/.terraform.lock.hcl"   # tofu init を、本編の出力例どおりの初回の状態から始める
  cp -f "${SCRIPTS_DIR}/ch07/tofu/main.tf" "${TOFU_DIR}/main.tf"
}

# main.tf が使う libvirt のストレージプール disks（/var/lib/lab3ps/disks）
libvirt_pool_disks_ensure() {
  log_phase "[phost] libvirt のストレージプール disks"
  sudo install -d -m 2775 -o root -g qemu "${LAB_DISKS}"
  virsh pool-info disks >/dev/null 2>&1 || virsh pool-define-as disks dir --target "${LAB_DISKS}" >/dev/null
  virsh pool-list --name | grep -qx disks || virsh pool-start disks >/dev/null
  virsh pool-autostart disks >/dev/null
}
