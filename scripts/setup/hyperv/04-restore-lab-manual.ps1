#Requires -RunAsAdministrator
# SETUP.md A-4 / auto-check -- restore lab-manual checkpoint.
# Example:
#   powershell -ExecutionPolicy Bypass -File .\04-restore-lab-manual.ps1
param(
  [string[]]$VMName,
  [string]$SnapshotName = 'lab-manual'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $VMName -or $VMName.Count -eq 0) {
  $VMName = @('phost', 'pve')
}

foreach ($name in $VMName) {
  if (-not (Get-VMSnapshot -VMName $name -Name $SnapshotName -ErrorAction SilentlyContinue)) {
    throw "Snapshot '$SnapshotName' not found on VM $name"
  }
}

Write-Host "==> [restore] stop: $($VMName -join ', ')"
Stop-VM -Name $VMName -Force -TurnOff

foreach ($name in $VMName) {
  Write-Host "==> [restore] $name <- $SnapshotName"
  Restore-VMCheckpoint -VMName $name -Name $SnapshotName -Confirm:$false
}

Write-Host "==> [restore] start"
Start-VM -Name $VMName
Write-Host "OK: restore-lab-manual ($SnapshotName)"
