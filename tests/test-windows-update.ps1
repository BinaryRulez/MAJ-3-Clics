# Blocks Windows Update in the ways found on real PCs, then lets the app repair everything. For throwaway machines only.
param([Parameter(Mandatory)][string]$Exe)
. "$PSScriptRoot/Common.ps1"
$journal = "$env:ProgramData\MAJ-3-Clics\journal.txt"
$services = 'HKLM:\SYSTEM\CurrentControlSet\Services'
$wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$hosts = "$env:SystemRoot\System32\drivers\etc\hosts"
$ifeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\UsoClient.exe'
$medic = "$env:SystemRoot\System32\WaaSMedicSvc.dll"

function Get-Blockers {
    $p = [Diagnostics.Process]::Start($installed, '--windows-update status'); $p.WaitForExit()
    Write-Host (Get-Content $journal -Encoding UTF8 -Tail 1)
    $p.ExitCode
}
function Set-WindowsUpdate([string]$State) {
    $before = @(Get-Content $journal).Count
    try { Invoke-App $installed "--windows-update $State" -Minutes 6 }
    finally { Get-Content $journal -Encoding UTF8 | Select-Object -Skip $before | ForEach-Object { Write-Host "  | $_" } }
}
function Test-Search {
    try { $r = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search("IsInstalled=0 and Type='Software'"); Write-Host "search: code $($r.ResultCode), $($r.Updates.Count) updates"; $r.ResultCode -in 2, 3 }
    catch { Write-Host "search: $($_.Exception.Message)"; $false }
}
function Get-Start([string]$Name) { (Get-ItemProperty "$services\$Name").Start }

Invoke-App $Exe '--install'
Write-Host '--- as delivered'
Get-Blockers | Out-Null
Set-WindowsUpdate on
Assert ((Get-Blockers) -eq 0) 'nothing reported on a healthy Windows'
Assert (Test-Search) 'Windows Update answers'

Write-Host '--- blocked by other tools'
Stop-Service UsoSvc, wuauserv -Force -ErrorAction SilentlyContinue
foreach ($n in 'wuauserv', 'UsoSvc', 'BITS') { sc.exe config $n start= disabled | Out-Null }
if (Test-Path "$services\WaaSMedicSvc") { Set-ItemProperty "$services\WaaSMedicSvc" Start 4 }
New-Item "$wu\AU" -Force | Out-Null
Set-ItemProperty "$wu\AU" NoAutoUpdate 1; Set-ItemProperty "$wu\AU" UseWUServer 1; Set-ItemProperty $wu WUServer 'http://localhost:8080'
New-Item $ifeo -Force | Out-Null; Set-ItemProperty $ifeo Debugger 'nothing.exe'
Add-Content $hosts "`r`n0.0.0.0 fe2.update.microsoft.com`r`n0.0.0.0 download.windowsupdate.com"
New-NetFirewallRule -DisplayName 'Block updates' -Direction Outbound -Action Block -Service wuauserv | Out-Null
Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' PauseUpdatesExpiryTime '2050-01-01T00:00:00Z'
Disable-ScheduledTask -TaskPath '\Microsoft\Windows\WindowsUpdate\' -TaskName 'Scheduled Start' | Out-Null
$renamed = Test-Path $medic
if ($renamed) {
    takeown.exe /f $medic | Out-Null; icacls.exe $medic /grant '*S-1-5-32-544:F' | Out-Null
    Rename-Item $medic WaaSMedicSvc_BAK.dll
}
# As Windows Update Blocker does: SYSTEM may no longer touch the service.
$key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Services\wuauserv', 'ReadWriteSubTree', 'ChangePermissions, ReadPermissions')
$acl = $key.GetAccessControl()
$acl.AddAccessRule((New-Object Security.AccessControl.RegistryAccessRule ((New-Object Security.Principal.SecurityIdentifier 'S-1-5-18'), 'FullControl', 'ContainerInherit', 'None', 'Deny')))
$key.SetAccessControl($acl); $key.Close()
Assert ((Get-Blockers) -ge 9) 'the blocks are found'
Assert (-not (Test-Search)) 'Windows Update no longer answers'

Set-WindowsUpdate on
Assert ((Get-Blockers) -eq 0) 'no block left'
Assert ((Get-Start wuauserv) -eq 3 -and (Get-Start UsoSvc) -eq 2 -and (Get-Start BITS) -eq 3) 'services back to their usual start'
Assert (-not (Get-ItemProperty "$wu\AU").NoAutoUpdate -and -not (Get-ItemProperty $wu).WUServer) 'policies removed'
Assert (-not (Get-Content $hosts | Where-Object { $_ -match '^0\.0\.0\.0 .*(update|windowsupdate)' })) 'hosts file cleaned'
Assert ((Get-NetFirewallRule -DisplayName 'Block updates').Enabled -eq 'False') 'firewall rule off'
if ($renamed) { Assert ((Test-Path $medic) -and (Get-Acl $medic).Owner -match 'TrustedInstaller') 'renamed file back, with its owner' }
Assert (Test-Search) 'Windows Update answers again'

Write-Host '--- switched off by the app'
Set-WindowsUpdate off
Assert ((Get-Blockers) -gt 0) 'reported as blocked'
Assert ((Get-Start wuauserv) -eq 4 -and (Get-Start UsoSvc) -eq 4) 'services disabled'
Assert ((Get-Service wuauserv).Status -eq 'Stopped') 'service stopped'
function Show-Services($When) { foreach ($n in 'wuauserv', 'UsoSvc', 'WaaSMedicSvc') { Write-Host "$When $n start=$(Get-Start $n) $((Get-Service $n).Status)" } }
Show-Services 'before search:'
$answers = Test-Search
Show-Services 'after search:'
Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Service Control Manager'; StartTime = (Get-Date).AddMinutes(-2) } -ErrorAction SilentlyContinue | Select-Object -First 25 | ForEach-Object { Write-Host "  $($_.TimeCreated.ToString('HH:mm:ss')) $($_.Id) $($_.UserId) $($_.Message -replace '\s+', ' ')" }
Get-Blockers | Out-Null
Assert (-not $answers) 'Windows Update no longer answers'
Set-WindowsUpdate on
Assert ((Get-Blockers) -eq 0) 'no block left'
Assert (Test-Search) 'Windows Update answers again'
Assert (-not (Get-ScheduledTask 'MAJ 3 Clics - Windows Update' -ErrorAction SilentlyContinue)) 'temporary task removed'
Invoke-App $installed '--uninstall --quiet'
