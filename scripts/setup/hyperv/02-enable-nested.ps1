#Requires -RunAsAdministrator
# 本編第 1 章 -- enable nested while VM is Off.
# Example:
#   powershell -ExecutionPolicy Bypass -File .\02-enable-nested.ps1 -VMName phost
#   powershell -ExecutionPolicy Bypass -File .\02-enable-nested.ps1 -VMName pve
param(
  [Parameter(Mandatory = $true)]
  [string]$VMName
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Get-VM -Name $VMName -ErrorAction SilentlyContinue)) {
  throw "VM not found: $VMName"
}
$state = (Get-VM -Name $VMName).State
if ($state -ne 'Off') {
  Write-Warning "VM $VMName state is $state -- nested is safest to set while Off"
}

Set-VMProcessor -VMName $VMName -ExposeVirtualizationExtensions $true
Write-Host "OK: nested enabled on $VMName"
