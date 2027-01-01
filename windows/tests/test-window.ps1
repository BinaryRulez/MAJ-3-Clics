# Clicks the real buttons of the demo build (fake data, nothing is installed). ASCII only: PowerShell 5.1 reads it as ANSI.
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
New-Item -ItemType Directory -Force screens | Out-Null
$a = [char]0xE0   # a grave
$again = "Rechercher $a nouveau"
$app = Start-Process $Exe -PassThru

function Find([string]$Pattern) {
    $byPid = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::ProcessIdProperty), $app.Id
    $isButton = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::ControlTypeProperty), ([Windows.Automation.ControlType]::Button)
    foreach ($w in [Windows.Automation.AutomationElement]::RootElement.FindAll('Children', $byPid)) {
        foreach ($b in $w.FindAll('Descendants', $isButton)) {
            if ($b.Current.Name -match $Pattern -and -not $b.Current.IsOffscreen) { return $b }
        }
    }
}
function Wait([string]$Pattern) {
    for ($i = 0; $i -lt 150; $i++) { $b = Find $Pattern; if ($b) { return $b }; Start-Sleep -Milliseconds 200 }
    Shot 'failure'; throw "Button not found: $Pattern"
}
function Click([string]$Pattern) {
    (Wait $Pattern).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Shot([string]$Name) {
    $s = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $s.Width, $s.Height
    $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size); $g.Dispose()
    $bmp.Save("$pwd\screens\$Name.png"); $bmp.Dispose()
}

try {
    Wait '^Rechercher$' | Out-Null
    if (Find $again) { throw 'Second button visible before the first search' }
    Click '^Rechercher$'
    Wait '^Tout mettre' | Out-Null; Wait $again | Out-Null; Shot '1-found'
    Click $again
    Wait '^Recherche en cours' | Out-Null
    if (Find $again) { throw 'Second button visible during a search' }
    Wait '^Tout mettre' | Out-Null; Shot '2-found-again'
    Click '^Tout mettre'
    Wait '^Red.marrer le PC$' | Out-Null; Wait $again | Out-Null; Shot '3-installed'
    Click $again
    Wait '^Tout mettre' | Out-Null
    'Window OK'
}
finally { Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue }

# The Windows Update screen: restore one item, then everything.
function Show-Shot([string]$Name) { Shot $Name; Write-Host "PICTURE $($Name -replace '\W') $([Convert]::ToBase64String([IO.File]::ReadAllBytes("$pwd\screens\$Name.png")))" }
function Wait-Gone([string]$Pattern) { for ($i = 0; $i -lt 100; $i++) { if (-not (Find $Pattern)) { return }; Start-Sleep -Milliseconds 200 }; Shot 'failure'; throw "Still there: $Pattern" }
$app = Start-Process $Exe '--windows-update' -PassThru
try {
    Wait '^R.tablir, Windows Update$' | Out-Null; Start-Sleep 1; Show-Shot '4-blocked'
    Click '^R.tablir, Windows Update$'
    Wait '^Bloquer, Windows Update$' | Out-Null
    if (-not (Find '^R.tablir, Strat')) { throw 'Restoring one item restored another' }
    Click '^Tout r.tablir$'
    Wait '^Bloquer, Strat' | Out-Null
    Wait-Gone '^Tout r.tablir$'
    if (-not (Find '^Tout bloquer$')) { throw 'No button to block' }
    Start-Sleep 1; Show-Shot '5-good'
    'Windows Update screen OK'
}
finally { Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue }
