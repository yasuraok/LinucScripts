#Requires -RunAsAdministrator
# 本編第 1 章 -- lab3ps internal switch + NAT (192.168.150.0/24). Idempotent.
# Example:
#   powershell -ExecutionPolicy Bypass -File .\01-hostnet.ps1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$SwitchName = 'lab3ps'
$NatName = 'lab3ps-nat'
$HostNetPrefix = '192.168.150.0/24'
$HostGateway = '192.168.150.1'

Write-Host "==> [hostnet] remove stale lab3ps (if any)"
Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue | Remove-VMSwitch -Force
Get-NetNat -Name $NatName -ErrorAction SilentlyContinue | Remove-NetNat -Confirm:$false
Get-NetIPAddress -IPAddress $HostGateway -ErrorAction SilentlyContinue |
  Remove-NetIPAddress -Confirm:$false

Write-Host "==> [hostnet] create switch $SwitchName"
New-VMSwitch -SwitchName $SwitchName -SwitchType Internal

$if = Get-NetAdapter | Where-Object {
  $_.Name -eq "vEthernet ($SwitchName)" -or $_.InterfaceDescription -match [regex]::Escape($SwitchName)
} | Select-Object -First 1
if (-not $if) {
  throw "vEthernet for $SwitchName not found -- run Get-NetAdapter"
}

Write-Host "==> [hostnet] address $HostGateway on ifIndex $($if.ifIndex) ($($if.Name))"
New-NetIPAddress -IPAddress $HostGateway -PrefixLength 24 -InterfaceIndex $if.ifIndex
New-NetNat -Name $NatName -InternalIPInterfaceAddressPrefix $HostNetPrefix

Write-Host "==> [hostnet] verify"
Get-VMSwitch $SwitchName | Format-List Name, SwitchType, NetAdapterInterfaceDescription
Get-NetIPAddress -InterfaceIndex $if.ifIndex -AddressFamily IPv4 | Format-Table
Get-NetNat $NatName | Format-List
Write-Host "OK: hostnet"
