#Requires -RunAsAdministrator
# 本編第 1 章 -- create lab-manual checkpoint after manual host setup.
# Example:
#   powershell -ExecutionPolicy Bypass -File .\03-checkpoint-lab-manual.ps1
param(
  [string[]]$VMName,
  [string]$SnapshotName = 'lab-manual'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $VMName -or $VMName.Count -eq 0) {
  $VMName = @('phost', 'phost2', 'pve')
}

$present = @()
foreach ($name in $VMName) {
  if (-not (Get-VM -Name $name -ErrorAction SilentlyContinue)) {
    Write-Host "NOTE: VM not found, skipping: $name"
    continue
  }
  $present += $name
}
if ($present.Count -eq 0) {
  throw "No VMs from the list exist: $($VMName -join ', ')"
}
$VMName = $present

Write-Host "==> [checkpoint] stop: $($VMName -join ', ')"
Stop-VM -Name $VMName -Force -TurnOff

foreach ($name in $VMName) {
  $existing = Get-VMSnapshot -VMName $name -Name $SnapshotName -ErrorAction SilentlyContinue
  if ($existing) {
    Write-Host "    remove old snapshot $SnapshotName on $name"
    Remove-VMSnapshot -VMSnapshot $existing -Confirm:$false
  }
  Write-Host "==> [checkpoint] $name -> $SnapshotName"
  Checkpoint-VM -Name $name -SnapshotName $SnapshotName
}

Write-Host "==> [checkpoint] start"
Start-VM -Name $VMName
Write-Host "OK: checkpoint-lab-manual ($SnapshotName)"
