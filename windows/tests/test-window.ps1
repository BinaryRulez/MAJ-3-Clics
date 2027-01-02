# Clicks the real buttons of the demo build (fake data, nothing is installed). ASCII only: PowerShell 5.1 reads it as ANSI.
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
New-Item -ItemType Directory -Force screens | Out-Null
$a = [char]0xE0   # a grave
$again = "Rechercher $a nouveau"
try { Set-DisplayResolution -Width 1600 -Height 900 -Force } catch { Write-Host 'Screen size unchanged' }
Add-Type -Namespace T -Name Mouse -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y); [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, System.IntPtr e);'
$app = Start-Process $Exe -PassThru
function Box {
    $byPid = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::ProcessIdProperty), $app.Id
    foreach ($w in [Windows.Automation.AutomationElement]::RootElement.FindAll('Children', $byPid)) { if ($w.Current.Name -eq 'MAJ 3 Clics') { return $w.Current.BoundingRectangle } }
}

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

function Uninstall([int]$Row, [string]$Name) {
    $b = Box
    [T.Mouse]::SetCursorPos([int]$b.X + 150, [int]$b.Y + 254 + 30 + 74 * $Row) | Out-Null; Start-Sleep -Milliseconds 200
    [T.Mouse]::mouse_event(8, 0, 0, 0, [IntPtr]::Zero); [T.Mouse]::mouse_event(16, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 500
    Show-Shot "menu-$Name"
    [Windows.Forms.SendKeys]::SendWait('{DOWN}{ENTER}')
    Wait '^(Yes|Oui)$' | Out-Null; Show-Shot "confirm-$Name"
    Click '^(Yes|Oui)$'
}
function Show-Shot([string]$Name) { Shot $Name; Write-Host "PICTURE $($Name -replace '\W') $([Convert]::ToBase64String([IO.File]::ReadAllBytes("$pwd\screens\$Name.png")))" }

try {
    Wait '^Rechercher$' | Out-Null
    if (Find $again) { throw 'Second button visible before the first search' }
    Click '^Rechercher$'
    Wait '^Tout mettre' | Out-Null; Wait $again | Out-Null; Show-Shot '1-found'
    # A name that is too long is shown in full under the mouse
    $b = Box; [T.Mouse]::SetCursorPos([int]$b.X + 560, [int]$b.Y + 254 + 30) | Out-Null
    for ($i = 0; $i -lt 25 -and -not $tip; $i++) {
        Start-Sleep -Milliseconds 200
        $byPid = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::ProcessIdProperty), $app.Id
        $tip = [Windows.Automation.AutomationElement]::RootElement.FindAll('Descendants', $byPid) | Where-Object { $_.Current.Name -match '^Mise . jour cumulative.*\(exemple\)$' }
    }
    Show-Shot '1c-full-text'
    if (-not $tip) { throw 'The full text is not shown under the mouse' }
    [T.Mouse]::SetCursorPos(5, 5) | Out-Null
    # All off, then only Windows back on
    Click '^Tout d.sactiver, Applis'
    Wait '^Tout activer, Applis' | Out-Null; Wait '^Mettre . jour$' | Out-Null
    Click '^Tout d.sactiver, Windows$'
    $b = Wait '^Mettre . jour$'; if ($b.Current.IsEnabled) { throw 'Nothing is chosen, yet the button is enabled' }
    Show-Shot '1b-nothing'
    Click '^Tout activer, Windows$'
    Wait '^Tout d.sactiver, Windows$' | Out-Null
    $b = Wait '^Mettre . jour$'; if (-not $b.Current.IsEnabled) { throw 'Windows is chosen, yet the button is disabled' }
    Click $again
    Wait '^Recherche en cours' | Out-Null
    if (Find $again) { throw 'Second button visible during a search' }
    Wait '^Tout mettre' | Out-Null; Shot '2-found-again'
    # Right click on an app: VLC stays and can still be updated, Chrome goes away
    Uninstall 1 'VLC'
    $b = Wait '^Mettre . jour \(4\)$|^Tout mettre . jour \(4\)$'; if (-not $b.Current.IsEnabled) { throw 'The window is frozen during an uninstall' }
    Show-Shot '2b-uninstalling'
    Click $again   # a search during the uninstall keeps the grey line, once
    Wait '^Tout mettre . jour \(4\)$' | Out-Null; Show-Shot '2c-searched'
    Start-Sleep 5; Show-Shot '2d-still-there'
    Wait '^Mettre . jour \(4\)$' | Out-Null
    # The failed row gives its detail: VLC is fifth, after four ordinary rows
    $b = Box; [Windows.Forms.Clipboard]::Clear()
    [T.Mouse]::SetCursorPos([int]$b.X + 24 + 120, [int]$b.Y + 254 + 4 * 74 + 66 + 8) | Out-Null; Start-Sleep -Milliseconds 300
    [T.Mouse]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero); [T.Mouse]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 700
    Show-Shot '2d-copied'
    $text = [Windows.Forms.Clipboard]::GetText(); Write-Host $text
    if ($text -notmatch 'VLC media player' -or $text -notmatch '3\.0\.21') { throw 'The detail was not copied' }
    Uninstall 0 'Chrome'
    Click '^Mettre . jour \(3\)$'   # the updates wait for the end of the uninstall
    Start-Sleep 1; Show-Shot '2e-waiting'
    Wait '^Red.marrer le PC$' | Out-Null; Wait $again | Out-Null; Shot '3-installed'
    Click $again
    Wait '^Tout mettre' | Out-Null
    # Stop: the update that has begun ends, the others stay ready
    Click '^Tout mettre'
    Start-Sleep -Milliseconds 700; Show-Shot '3a-locked'
    foreach ($name in $again, '^Tout d.sactiver, Applis') { $b = Wait $name; if ($b.Current.IsEnabled) { throw "$name is enabled during the updates" } }
    Click '^Arr.ter$'
    $b = Wait '^Arr.t en cours'; if ($b.Current.IsEnabled) { throw 'The stop button can be clicked twice' }
    Show-Shot '3a-stopping'
    Wait '^Tout mettre . jour \(4\)$' | Out-Null; Show-Shot '3a-stopped'
    Click $again
    Wait '^Recherche en cours' | Out-Null
    Wait '^Tout mettre' | Out-Null
    # The third column opens and closes
    $narrow = (Box).Width
    Click '^R.glages Windows Update$'
    Wait '^Bloquer, Orchestrateur' | Out-Null; Start-Sleep 1; Show-Shot '3b-three-columns'
    if ((Box).Width -le $narrow) { throw 'The window did not widen' }
    Click '^Fermer les r.glages$'
    Wait '^R.glages Windows Update$' | Out-Null
    if ((Box).Width -ne $narrow) { throw 'The window did not get its width back' }
    # The top edge, pulled down, makes the window shorter
    $before = Box; $x = [int]($before.X + 200); $y = [int]$before.Y + 2
    [T.Mouse]::SetCursorPos($x, $y) | Out-Null; Start-Sleep -Milliseconds 300
    [T.Mouse]::mouse_event(2, 0, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 300
    foreach ($d in 30, 60, 100) { [T.Mouse]::SetCursorPos($x, $y + $d) | Out-Null; Start-Sleep -Milliseconds 200 }
    [T.Mouse]::mouse_event(4, 0, 0, 0, [IntPtr]::Zero); Start-Sleep 1
    $after = Box
    Write-Host "Height $($before.Height) -> $($after.Height)"
    if ([math]::Abs($before.Height - $after.Height - 100) -gt 5 -or $after.Width -ne $before.Width) { throw 'Resizing failed' }
    'Window OK'
}
finally { Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue }

# The Windows Update screen: restore one item, then everything.
function Wait-Gone([string]$Pattern) { for ($i = 0; $i -lt 100; $i++) { if (-not (Find $Pattern)) { return }; Start-Sleep -Milliseconds 200 }; Shot 'failure'; throw "Still there: $Pattern" }
$app = Start-Process $Exe '--windows-update' -PassThru
try {
    Wait '^R.tablir, Windows Update$' | Out-Null; Start-Sleep 1; Show-Shot '4-blocked'
    if ([math]::Abs((Box).Height - $after.Height) -gt 1) { throw 'The height was not remembered' }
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
