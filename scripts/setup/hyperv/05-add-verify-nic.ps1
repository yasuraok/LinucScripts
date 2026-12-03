#Requires -RunAsAdministrator
# auto-check README -- attach verify VM to hostnet (lab3ps).
# Inside guest: set 192.168.150.30/24 (no default gateway).
# Example:
#   powershell -ExecutionPolicy Bypass -File .\05-add-verify-nic.ps1 -VMName <verifyVM>
param(
  [Parameter(Mandatory = $true)]
  [string]$VMName
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$SwitchName = 'lab3ps'
if (-not (Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue)) {
  throw "Switch $SwitchName missing -- run 01-hostnet.ps1 first"
}
if (-not (Get-VM -Name $VMName -ErrorAction SilentlyContinue)) {
  throw "VM not found: $VMName"
}

Add-VMNetworkAdapter -VMName $VMName -SwitchName $SwitchName
Write-Host "OK: added lab3ps NIC to $VMName"
Write-Host "    Inside guest: set 192.168.150.30/24 (no default gateway)"
