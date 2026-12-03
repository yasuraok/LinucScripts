#Requires -RunAsAdministrator
# [NOTE] 本編第 1 章（1.4 節）にあるとおり、差分ディスク/クローンによる VHDX チェーン破損や
# スナップショット作成失敗を防止するため、現在は phost と同様の新規インストールを標準推奨としています。
# 本スクリプトは旧方式（クローン作成）の補助用です。
# Clone the stopped phost VM to phost2 (live-migration target on hostnet).
# Execute AFTER completing 本編第 1 章 (phost-common.sh).
# Example:
#   powershell -ExecutionPolicy Bypass -File .\06-clone-phost2.ps1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$SwitchName = 'lab3ps'
$SourceName = 'phost'
$TargetName = 'phost2'

if (-not (Get-VM -Name $SourceName -ErrorAction SilentlyContinue)) {
  throw "VM not found: $SourceName"
}
if (Get-VM -Name $TargetName -ErrorAction SilentlyContinue) {
  throw "VM already exists: $TargetName"
}
if (-not (Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue)) {
  throw "Switch $SwitchName missing -- run 01-hostnet.ps1 first"
}

$state = (Get-VM -Name $SourceName).State
if ($state -ne 'Off') {
  Write-Warning "phost state is $state. Stop phost before copying its virtual hard disk (a running VHDX is not a consistent clone)."
  throw "phost must be Off to clone phost2"
}

$drive = Get-VMHardDiskDrive -VMName $SourceName | Select-Object -First 1
if (-not $drive -or -not $drive.Path) {
  throw "phost has no virtual hard disk"
}
$src = $drive.Path
if (-not (Test-Path -LiteralPath $src)) {
  throw "source disk not found: $src"
}
$dest = Join-Path (Split-Path -Parent $src) 'phost2.vhdx'
if (Test-Path -LiteralPath $dest) {
  throw "destination already exists: $dest"
}

Write-Host "==> [clone] copy $src -> $dest"
Copy-Item -LiteralPath $src -Destination $dest

Write-Host "==> [clone] create VM $TargetName (Generation 2, 2048MB fixed, switch $SwitchName)"
New-VM -Name $TargetName -Generation 2 -MemoryStartupBytes 2048MB -SwitchName $SwitchName -VHDPath $dest | Out-Null
Set-VMMemory -VMName $TargetName -DynamicMemoryEnabled $false -StartupBytes 2048MB
Set-VMFirmware -VMName $TargetName -EnableSecureBoot Off
Set-VMProcessor -VMName $TargetName -ExposeVirtualizationExtensions $true

Write-Host "OK: cloned $SourceName -> $TargetName"
Write-Host "Next (do not start phost and phost2 on the same IP):"
Write-Host "  1. Power on phost2 and log in as lab."
Write-Host "  2. Set the hostname to phost2.lab.3ps.local."
Write-Host "  3. Set the hostnet address to 192.168.150.11/24 (gateway 192.168.150.1)."
Write-Host "  4. Reset machine-id and SSH host keys (this disk is a copy of phost):"
Write-Host "       sudo rm -f /etc/machine-id && sudo systemd-machine-id-setup"
Write-Host "       sudo rm -f /etc/ssh/ssh_host_* && sudo ssh-keygen -A && sudo systemctl restart sshd"
Write-Host "  5. phost must be able to SSH to lab@192.168.150.11."
Write-Host "     A clone includes keys that existed when the disk was copied."
Write-Host "     Keys created on phost later must be appended to phost2:~lab/.ssh/authorized_keys."
