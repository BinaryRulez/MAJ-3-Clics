# Shared by the tests that install the real exe. They need administrator rights. ASCII only.
$ErrorActionPreference = 'Stop'
$installed = Join-Path $env:ProgramFiles 'MAJ 3 Clics\MAJ-3-Clics.exe'

function Assert($Condition, [string]$Text) { if (-not $Condition) { throw "FAILED: $Text" }; Write-Host "ok: $Text" }
function Invoke-App([string]$Path, [string]$Arguments, [int]$Minutes = 1) {
    $info = New-Object Diagnostics.ProcessStartInfo $Path, $Arguments
    $info.UseShellExecute = $false
    $p = [Diagnostics.Process]::Start($info)
    if (-not $p.WaitForExit($Minutes * 60000)) { throw "'$Arguments' did not finish" }
    if ($p.ExitCode -ne 0) { Get-Content "$env:ProgramData\MAJ-3-Clics\journal.txt" -Tail 30; throw "'$Arguments' failed with exit code $($p.ExitCode)" }
}
function Get-Running { @(Get-Process MAJ-3-Clics -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $installed }) }
function Get-Version { ([version][Diagnostics.FileVersionInfo]::GetVersionInfo($installed).FileVersion).ToString(3) }
function Wait-Until([scriptblock]$Condition, [string]$Text) {
    for ($i = 0; $i -lt 60; $i++) { if (& $Condition) { Write-Host "ok: $Text"; return }; Start-Sleep 1 }
    Get-Content "$env:ProgramData\MAJ-3-Clics\journal.txt" -Tail 30
    throw "FAILED: $Text"
}
