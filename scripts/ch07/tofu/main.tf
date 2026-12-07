# OpenTofu + libvirt provider — CirrOS の極小 VM t1 を宣言的に払い出す例
# dmacvicar/libvirt 0.9 は XML 直写しの破壊的変更が入るため、教材では 0.8 系を固定する。
terraform {
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "~> 0.8.1"
    }
  }
}

provider "libvirt" {
  uri = "qemu:///system"
}

# phost の lab 用ディレクトリに対応する既存プール "disks" を使う。
# default プール (/var/lib/libvirt/images) は権限が厳しく qemu が開けないことがある。
resource "libvirt_volume" "t1_disk" {
  name   = "t1.qcow2"
  pool   = "disks"
  source = "/var/lib/lab3ps/images/cirros-0.6.2-x86_64-disk.img"
  format = "qcow2"
}

resource "libvirt_domain" "t1" {
  name   = "t1"
  memory = 128
  vcpu   = 1

  disk {
    volume_id = libvirt_volume.t1_disk.id
  }

  network_interface {
    network_name   = "labnet"
    wait_for_lease = false
  }

  console {
    type        = "pty"
    target_type = "serial"
    target_port = "0"
  }
}

output "t1_name" {
  value = libvirt_domain.t1.name
}
