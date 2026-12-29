param([Parameter(Mandatory)][string]$Exe)
. "$PSScriptRoot/Common.ps1"

foreach ($pass in 1..2) { # the second pass replaces a running copy
    Invoke-App $Exe '--install'
    Wait-Until { (Get-Running).Count -eq 1 } "running after the installation (pass $pass)"
    Start-Sleep 3
    Assert ((Get-Running).Count -eq 1) 'still running, exactly once'
}
$tasks = @(Get-ScheduledTask 'MAJ 3 Clics*')
Assert ($tasks.Count -eq 2) 'two scheduled tasks'
Assert (-not ($tasks | Where-Object { $_.Principal.RunLevel -ne 'Highest' })) 'tasks with administrator rights'

Invoke-App $installed '--uninstall --quiet'
Assert ((Get-Running).Count -eq 0) 'stopped'
Assert (-not (Test-Path (Split-Path $installed))) 'folder removed'
Assert (-not (Get-ScheduledTask 'MAJ 3 Clics*')) 'tasks removed'
