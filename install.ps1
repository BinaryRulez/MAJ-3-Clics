# Installe ou met a jour MAJ 3 Clics :
#
#   irm https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest/download/install.ps1 | iex
#
# Windows demande une fois les droits administrateur, necessaires pour installer les mises a jour.

& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $url = 'https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest/download/MAJ-3-Clics.exe'
    $setup = Join-Path ([IO.Path]::GetTempPath()) ("MAJ-3-Clics-{0}.exe" -f [Guid]::NewGuid().ToString('N'))
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $setup
    try {
        # L'appli demande elle-meme les droits administrateur, puis s'ouvre.
        $process = Start-Process $setup '--install' -PassThru
        $null = $process.Handle # sans cela, PowerShell 5.1 perd le code de sortie
        $process.WaitForExit()
        if ($process.ExitCode -eq 2) { throw "Installation annulee : Windows n'a pas recu l'autorisation." }
        if ($process.ExitCode -ne 0) { throw "Echec de l'installation (code $($process.ExitCode))." }
    }
    finally { Remove-Item $setup -Force -ErrorAction SilentlyContinue }
    Write-Host "MAJ 3 Clics est en place : icone pres de l'horloge." -ForegroundColor Green
}
