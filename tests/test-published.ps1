# Uses the release published on GitHub: the command of the README, then the update of an old version.
param([Parameter(Mandatory)][string]$Old)
. "$PSScriptRoot/Common.ps1"
$latest = (Invoke-RestMethod https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest/download/SHA256SUMS.txt) # fails early if nothing is published
Assert ($latest -match 'install\.ps1') 'install.ps1 is published'

Invoke-RestMethod https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest/download/install.ps1 | Invoke-Expression
Wait-Until { (Get-Running).Count -eq 1 } 'running after the PowerShell command'
$version = Get-Version
Invoke-App $installed '--uninstall --quiet'

Invoke-App $Old '--install'
Wait-Until { (Get-Running).Count -eq 1 } 'old version running'
Assert ((Get-Version) -eq '0.0.1') 'old version installed'
Invoke-App $installed '--update'
Wait-Until { (Get-Version) -eq $version -and (Get-Running).Count -eq 1 } "updated to $version and running"
Start-Sleep 3
Assert ((Get-Running).Count -eq 1) 'still running, exactly once'
Invoke-App $installed '--uninstall --quiet'
Assert (-not (Test-Path (Split-Path $installed))) 'folder removed'
