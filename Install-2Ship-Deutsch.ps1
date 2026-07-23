
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogFile = Join-Path $ScriptDir "installer.log"
$TempRoot = Join-Path $env:TEMP ("2ShipDeutsch-" + [Guid]::NewGuid().ToString("N"))
$InstallSucceeded = $false
$InstallerStartedAt = Get-Date

function Log {
    param([string]$Text)
    $line = "[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $Text
    Write-Host $line
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
}

function Show-InstallerProgress {
    param(
        [int]$Percent,
        [string]$Status,
        [string]$Detail = ""
    )

    $Percent = [Math]::Max(0, [Math]::Min(100, $Percent))
    $width = 36
    $filled = [int][Math]::Floor(($Percent / 100.0) * $width)
    $empty = $width - $filled
    $bar = ("#" * $filled) + ("-" * $empty)

    Write-Host ""
    Write-Host ("[{0}] {1,3}%  {2}" -f $bar, $Percent, $Status) -ForegroundColor Cyan
    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        Write-Host ("      " + $Detail) -ForegroundColor DarkGray
    }

    Write-Progress `
        -Activity "2 Ship 2 Harkinian – Deutscher Installer" `
        -Status $Status `
        -CurrentOperation $Detail `
        -PercentComplete $Percent
}

function Pick-Folder {
    param([string]$Description)

    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = $Description

    if ($dialog.ShowDialog() -eq "OK") {
        return $dialog.SelectedPath
    }

    return $null
}

function Pick-File {
    param(
        [string]$Title,
        [string]$Filter
    )

    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = $Title
    $dialog.Filter = $Filter

    if ($dialog.ShowDialog() -eq "OK") {
        return $dialog.FileName
    }

    return $null
}

function Find-Tool {
    param(
        [string]$CommandName,
        [string[]]$Candidates
    )

    foreach ($candidate in $Candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and
            (Test-Path -LiteralPath $candidate)) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    try {
        $command = Get-Command $CommandName -CommandType Application -ErrorAction Stop
        if ($command.Path) {
            return $command.Path
        }
    }
    catch {}

    return $null
}

function Quote-ProcessArgument {
    param([string]$Value)

    if ($null -eq $Value) {
        return '""'
    }

    if ($Value -notmatch '[\s"]') {
        return $Value
    }

    return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Run-External {
    param(
        [string]$Executable,
        [string[]]$Arguments,
        [string]$WorkingDirectory = "",
        [string]$LogName = "process",
        [int]$ProgressPercent = 0,
        [string]$ProgressStatus = "Arbeite...",
        [string]$ProgressDetail = ""
    )

    if (-not (Test-Path -LiteralPath $Executable)) {
        throw "Programm nicht gefunden: $Executable"
    }

    $stdoutLog = Join-Path $ScriptDir ($LogName + "-stdout.log")
    $stderrLog = Join-Path $ScriptDir ($LogName + "-stderr.log")

    Remove-Item -LiteralPath $stdoutLog -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $stderrLog -Force -ErrorAction SilentlyContinue

    $argumentLine = ($Arguments | ForEach-Object { Quote-ProcessArgument $_ }) -join " "
    Log ("Starte: " + $Executable + " " + $argumentLine)

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $Executable
    $startInfo.Arguments = $argumentLine
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory)) {
        $startInfo.WorkingDirectory = $WorkingDirectory
    }

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo

    try {
        if (-not $process.Start()) {
            throw "Der Prozess konnte nicht gestartet werden: $Executable"
        }

        # Begin reading immediately to prevent a full stdout/stderr pipe from
        # blocking Git, Python or CMake.
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()

        $spinner = @("|", "/", "-", "\")
        $spinnerIndex = 0
        $started = Get-Date

        while (-not $process.HasExited) {
            $elapsed = [int]((Get-Date) - $started).TotalSeconds
            $spin = $spinner[$spinnerIndex % $spinner.Count]
            $spinnerIndex++

            $detail = $ProgressDetail
            if ([string]::IsNullOrWhiteSpace($detail)) {
                $detail = "Bitte warten"
            }

            Write-Progress `
                -Activity "2 Ship 2 Harkinian – Deutscher Installer" `
                -Status ($ProgressStatus + " " + $spin) `
                -CurrentOperation ("{0} – {1} Sekunden" -f $detail, $elapsed) `
                -PercentComplete $ProgressPercent

            Start-Sleep -Milliseconds 250
            $process.Refresh()
        }

        $process.WaitForExit()

        # ReadToEndAsync tasks must also be complete before their Result is used.
        $stdoutTask.Wait()
        $stderrTask.Wait()

        $stdoutText = [string]$stdoutTask.Result
        $stderrText = [string]$stderrTask.Result
        $exitCode = [int]$process.ExitCode

        if (-not [string]::IsNullOrEmpty($stdoutText)) {
            Set-Content -LiteralPath $stdoutLog -Value $stdoutText -Encoding UTF8
            ($stdoutText -split "\r?\n") | Where-Object { $_ -ne "" } | ForEach-Object {
                Log ([string]$_)
            }
        }
        else {
            New-Item -ItemType File -Path $stdoutLog -Force | Out-Null
        }

        if (-not [string]::IsNullOrEmpty($stderrText)) {
            Set-Content -LiteralPath $stderrLog -Value $stderrText -Encoding UTF8
            ($stderrText -split "\r?\n") | Where-Object { $_ -ne "" } | ForEach-Object {
                Log ([string]$_)
            }
        }
        else {
            New-Item -ItemType File -Path $stderrLog -Force | Out-Null
        }

        Log ("ExitCode: " + $exitCode)

        if ($exitCode -ne 0) {
            $details = $stderrText
            if ([string]::IsNullOrWhiteSpace($details)) {
                $details = $stdoutText
            }

            throw "Befehl fehlgeschlagen (ExitCode $exitCode): $Executable`r`n`r`n$details"
        }

        Log ("Befehl erfolgreich beendet: " + $Executable)
        return @{
            ExitCode = $exitCode
            StdOut = $stdoutText
            StdErr = $stderrText
        }
    }
    finally {
        if ($null -ne $process) {
            $process.Dispose()
        }
    }
}

function Run-BuildViaCmd {
    param(
        [string]$CMakeExe,
        [string]$Repository,
        [string]$BuildFolder
    )

    $buildScript = Join-Path $Repository "BUILD-INSTALLER.cmd"

    $scriptContent = @"
@echo off
setlocal EnableExtensions
title 2Ship Deutsch - Build

cd /d "$Repository"

echo ============================================================
echo  2 Ship 2 Harkinian - Windows Build
echo ============================================================
echo.
echo [1/3] CMake konfigurieren...
"$CMakeExe" -S "$Repository" -B "$BuildFolder" -G "Visual Studio 17 2022" -T v143 -A x64
if errorlevel 1 goto :error

echo.
echo [2/3] 2ship.o2r erzeugen...
"$CMakeExe" --build "$BuildFolder" --target Generate2ShipOtr --config Release --parallel
if errorlevel 1 goto :error

echo.
echo [3/3] Spiel kompilieren...
"$CMakeExe" --build "$BuildFolder" --config Release --parallel
if errorlevel 1 goto :error

echo.
echo ============================================================
echo  BUILD ERFOLGREICH
echo ============================================================
exit /b 0

:error
set "BUILD_ERROR=%ERRORLEVEL%"
echo.
echo ============================================================
echo  BUILD FEHLGESCHLAGEN - ExitCode %BUILD_ERROR%
echo ============================================================
exit /b %BUILD_ERROR%
"@

    Set-Content -LiteralPath $buildScript -Value $scriptContent -Encoding ASCII

    Log "Starte Build im aktuellen Konsolenfenster."
    Log "Build-Skript: $buildScript"

    & "$env:SystemRoot\System32\cmd.exe" /d /c "`"$buildScript`""
    $exitCode = $LASTEXITCODE

    Log "CMD-Build beendet. ExitCode: $exitCode"

    if ($exitCode -ne 0) {
        throw "Der Windows-Build ist fehlgeschlagen (ExitCode $exitCode).`r`n`r`n" +
              "Der temporäre Arbeitsordner bleibt zur Fehleranalyse erhalten:`r`n$Repository"
    }
}

function Get-LatestRelease2ShipArchive {
    param([string]$DestinationRoot)

    $releaseRoot = Join-Path $DestinationRoot "official-release"
    $releaseZip = Join-Path $DestinationRoot "official-release.zip"

    New-Item -ItemType Directory -Path $releaseRoot -Force | Out-Null

    $headers = @{
        "User-Agent" = "2Ship-Deutsch-Installer-by-Lrd-Tiberius"
        "Accept" = "application/vnd.github+json"
    }

    try {
        Log "Frage das aktuelle offizielle 2Ship-Release bei GitHub ab."

        $release = Invoke-RestMethod `
            -Uri "https://api.github.com/repos/HarbourMasters/2ship2harkinian/releases/latest" `
            -Headers $headers `
            -TimeoutSec 60

        $asset = $release.assets |
            Where-Object {
                $_.name -match "(?i)(windows|win64|win).*[.]zip$"
            } |
            Select-Object -First 1

        if ($null -eq $asset) {
            $asset = $release.assets |
                Where-Object { $_.name -match "(?i)[.]zip$" } |
                Select-Object -First 1
        }

        if ($null -eq $asset) {
            throw "Im aktuellen GitHub-Release wurde kein geeignetes ZIP gefunden."
        }

        Log ("Lade offizielles Release-Archiv: " + $asset.name)

        Invoke-WebRequest `
            -Uri $asset.browser_download_url `
            -Headers $headers `
            -OutFile $releaseZip `
            -UseBasicParsing `
            -TimeoutSec 600

        Expand-Archive -LiteralPath $releaseZip -DestinationPath $releaseRoot -Force

        $archive = Get-ChildItem -LiteralPath $releaseRoot -Recurse -File -Filter "2ship.o2r" |
            Select-Object -First 1

        if (-not $archive) {
            throw "Das offizielle Release enthält keine 2ship.o2r."
        }

        Log ("Offizielle 2ship.o2r gefunden: " + $archive.FullName)
        return $archive.FullName
    }
    finally {
        Remove-Item -LiteralPath $releaseZip -Force -ErrorAction SilentlyContinue
    }
}

function Get-PortablePython {
    param([string]$DestinationRoot)

    $pythonFolder = Join-Path $DestinationRoot "python"
    $pythonExe = Join-Path $pythonFolder "python.exe"
    $archive = Join-Path $DestinationRoot "python-embed.zip"

    $downloads = @(
        @{
            Url = "https://www.python.org/ftp/python/3.14.6/python-3.14.6-embed-amd64.zip"
            MinimumSize = 12000000
        },
        @{
            Url = "https://www.python.org/ftp/python/3.13.13/python-3.13.13-embed-amd64.zip"
            MinimumSize = 10000000
        }
    )

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    foreach ($download in $downloads) {
        try {
            Log ("Lade portables Python: " + $download.Url)

            Invoke-WebRequest `
                -Uri $download.Url `
                -OutFile $archive `
                -UseBasicParsing `
                -TimeoutSec 300

            $size = (Get-Item -LiteralPath $archive).Length
            if ($size -lt $download.MinimumSize) {
                throw "Python-Download ist unvollständig ($size Bytes)."
            }

            New-Item -ItemType Directory -Path $pythonFolder -Force | Out-Null
            Expand-Archive -LiteralPath $archive -DestinationPath $pythonFolder -Force
            Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue

            if (-not (Test-Path -LiteralPath $pythonExe)) {
                throw "python.exe fehlt nach dem Entpacken."
            }

            $pythonResult = Run-External `
                -Executable $pythonExe `
                -Arguments @("--version") `
                -LogName "python-version" `
                -ProgressPercent 22 `
                -ProgressStatus "Portables Python wird geprüft" `
                -ProgressDetail "Versionsprüfung"

            $versionText = (($pythonResult.StdOut + " " + $pythonResult.StdErr) -replace "\s+", " ").Trim()
            Log ("Erkanntes portables Python: " + $versionText)

            if ($pythonResult.ExitCode -ne 0 -or
                [string]::IsNullOrWhiteSpace($versionText) -or
                $versionText -notmatch "Python 3\.") {
                throw "Das portable Python konnte nicht korrekt gestartet werden."
            }

            return $pythonExe
        }
        catch {
            Log ("Portables Python konnte nicht vorbereitet werden: " + $_.Exception.Message)
            Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $pythonFolder -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    throw "Portables Python konnte nicht vorbereitet werden. Details stehen in installer.log."
}

function Find-VisualStudio {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"

    if (-not (Test-Path -LiteralPath $vswhere)) {
        return $null
    }

    $result = & $vswhere `
        -latest `
        -products * `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
        -property installationPath

    if ([string]::IsNullOrWhiteSpace($result)) {
        return $null
    }

    return $result.Trim()
}

function Find-GameExecutable {
    param(
        [string]$Repository,
        [string]$BuildFolder
    )

    $candidates = @(
        (Join-Path $Repository "x64\Release\2ship.exe"),
        (Join-Path $BuildFolder "Release\2ship.exe"),
        (Join-Path $BuildFolder "mm\Release\2ship.exe")
    )

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return Get-Item -LiteralPath $candidate
        }
    }

    return Get-ChildItem -LiteralPath $Repository -Recurse -File -Filter "2ship.exe" |
        Where-Object { $_.FullName -match "\\Release\\" } |
        Select-Object -First 1
}

function Find-2ShipArchive {
    param(
        [string]$Repository,
        [string]$BuildFolder
    )

    $candidates = @(
        (Join-Path $Repository "2ship.o2r"),
        (Join-Path $Repository "mm\2ship.o2r"),
        (Join-Path $BuildFolder "2ship.o2r"),
        (Join-Path $BuildFolder "mm\2ship.o2r")
    )

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    return Get-ChildItem -LiteralPath $Repository -Recurse -File -Filter "2ship.o2r" |
        Select-Object -First 1 |
        ForEach-Object { $_.FullName }
}

function Copy-PortableBuild {
    param(
        [System.IO.FileInfo]$GameExe,
        [string]$Destination
    )

    if (Test-Path -LiteralPath $Destination) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "Im Zielordner existiert bereits '2Ship Deutsch'. Soll er ersetzt werden?",
            "Vorhandene Installation",
            "YesNo",
            "Question"
        )

        if ($answer -ne "Yes") {
            throw "Installation vom Benutzer abgebrochen."
        }

        Remove-Item -LiteralPath $Destination -Recurse -Force
    }

    New-Item -ItemType Directory -Path $Destination -Force | Out-Null

    $runtimeFolder = $GameExe.Directory.FullName
    Log "Kopiere fertige Laufzeitdateien aus: $runtimeFolder"

    Get-ChildItem -LiteralPath $runtimeFolder -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $Destination -Recurse -Force
    }
}

try {
    if (Test-Path -LiteralPath $LogFile) {
        Remove-Item -LiteralPath $LogFile -Force
    }

    Write-Host ""
    Write-Host "============================================================"
    Write-Host "  2 Ship 2 Harkinian - Deutscher Installer 8.0 RC1"
    Write-Host "  German Translation & Installer by Lrd.Tiberius"
    Write-Host "============================================================"
    Write-Host ""

    Show-InstallerProgress 2 "Installation vorbereiten" "Vorhandene 2Ship-Installation auswählen"

    $installRoot = Pick-Folder "Vorhandenen 2 Ship 2 Harkinian-Ordner auswählen. Darin wird automatisch der neue Unterordner 2Ship Deutsch erstellt."
    if (-not $installRoot) {
        exit 0
    }

    $palRom = Pick-File `
        "Deutsche Europa/PAL-ROM Version 1.0 auswählen" `
        "Majora's Mask PAL-ROM (*.z64)|*.z64|Alle Dateien|*.*"
    if (-not $palRom) {
        exit 0
    }

    $mmO2r = Pick-File `
        "Eigene mm.o2r auswählen" `
        "2Ship-Ressource (mm.o2r)|mm.o2r|Alle Dateien|*.*"
    if (-not $mmO2r) {
        exit 0
    }

    $expectedSha1 = "C04599CDAFEE1C84A7AF9A71DF68F139179ADA84"
    $actualSha1 = (Get-FileHash -LiteralPath $palRom -Algorithm SHA1).Hash.ToUpperInvariant()

    if ($actualSha1 -ne $expectedSha1) {
        throw "Falsche ROM.`r`n`r`nErwarteter SHA-1:`r`n$expectedSha1`r`n`r`nGefunden:`r`n$actualSha1"
    }

    Log "PAL-ROM erfolgreich geprüft."
    Show-InstallerProgress 10 "PAL-ROM geprüft" "Voraussetzungen werden kontrolliert"

    $git = Find-Tool "git.exe" @(
        "C:\Program Files\Git\cmd\git.exe",
        "C:\Program Files\Git\bin\git.exe"
    )

    $cmake = Find-Tool "cmake.exe" @(
        "C:\Program Files\CMake\bin\cmake.exe",
        "$env:LOCALAPPDATA\Programs\CMake\bin\cmake.exe"
    )

    $visualStudio = Find-VisualStudio

    if (-not $git) {
        throw "Git fehlt. Installation:`r`nwinget install --id Git.Git --exact"
    }

    if (-not $cmake) {
        throw "CMake fehlt. Installation:`r`nwinget install --id Kitware.CMake --exact"
    }

    if (-not $visualStudio) {
        throw "Visual Studio 2022 mit der Workload 'Desktopentwicklung mit C++' fehlt."
    }

    Log "Git: $git"
    Log "CMake: $cmake"
    Log "Visual Studio: $visualStudio"

    Show-InstallerProgress 15 "Werkzeuge gefunden" "Temporäre Arbeitsumgebung wird vorbereitet"
    New-Item -ItemType Directory -Path $TempRoot -Force | Out-Null

    Show-InstallerProgress 20 "Python vorbereiten" "Offizielle portable Laufzeit wird geladen"
    $python = Get-PortablePython $TempRoot
    Show-InstallerProgress 25 "Python bereit" "2Ship-Quellcode wird als Nächstes heruntergeladen"
    $repository = Join-Path $TempRoot "2ship2harkinian"
    $buildFolder = Join-Path $repository "build\x64"

    Run-External $git @(
        "clone",
        "--depth", "1",
        "--recurse-submodules",
        "--shallow-submodules",
        "https://github.com/HarbourMasters/2ship2harkinian.git",
        $repository
    ) "" "clone" 30 "Repository wird heruntergeladen" "Getesteter Quellstand und benötigte Submodule"

    $commitResult = Run-External `
        -Executable $git `
        -Arguments @("-C", $repository, "rev-parse", "--short", "HEAD") `
        -LogName "git-commit" `
        -ProgressPercent 41 `
        -ProgressStatus "Quellstand wird protokolliert" `
        -ProgressDetail "Git-Commit bestimmen"

    $sourceCommit = (($commitResult.StdOut + " " + $commitResult.StdErr) -replace "\s+", " ").Trim()
    Log ("Verwendeter 2Ship-Commit: " + $sourceCommit)

    Show-InstallerProgress 42 "Repository vollständig" "Deutsche Dialogressource wird erzeugt"

    $generator = Join-Path $ScriptDir "Generate-German-Resource.py"
    $germanResource = Join-Path $repository "message_data_static_de.bin"

    Run-External $python @(
        $generator,
        $palRom,
        $mmO2r,
        "-o",
        $germanResource
    ) "" "python" 46 "Deutsche Texte werden erzeugt" "PAL-Texte werden in das 2Ship-Format konvertiert"

    Show-InstallerProgress 52 "Deutsche Texte erstellt" "Quellcode wird angepasst"

    $targetSource = Join-Path $repository "mm\2s2h\z_message_OTR.cpp"
    $replacementSource = Join-Path $ScriptDir "z_message_OTR_de.cpp"

    if (-not (Test-Path -LiteralPath $targetSource)) {
        throw "Die erwartete Quelldatei z_message_OTR.cpp wurde nicht gefunden."
    }

    Copy-Item -LiteralPath $replacementSource -Destination $targetSource -Force
    Log "Deutscher Quellcode wurde eingesetzt."
    Show-InstallerProgress 55 "Quellcode gepatcht" "CMake-Konfiguration und Kompilierung folgen"

    Show-InstallerProgress 60 "2Ship wird kompiliert" "Der erste Build kann mehrere Minuten dauern"

    Run-BuildViaCmd `
        -CMakeExe $cmake `
        -Repository $repository `
        -BuildFolder $buildFolder

    Show-InstallerProgress 88 "Build abgeschlossen" "Fertige Dateien werden zusammengestellt"

    $gameExe = Find-GameExecutable -Repository $repository -BuildFolder $buildFolder

    if (-not $gameExe) {
        throw "Der Build war erfolgreich, aber die fertige 2Ship-EXE wurde nicht gefunden."
    }

    Log "Fertige EXE gefunden: $($gameExe.FullName)"

    $portableFolder = Join-Path $installRoot "2Ship Deutsch"
    Copy-PortableBuild $gameExe $portableFolder

    $archive = Find-2ShipArchive $repository $buildFolder

    if (-not $archive) {
        Log "Lokal wurde keine 2ship.o2r gefunden. Lade sie aus dem aktuellen offiziellen 2Ship-Release."
        $archive = Get-LatestRelease2ShipArchive $TempRoot
    }
    else {
        Log ("Lokal erzeugte 2ship.o2r gefunden: " + $archive)
    }

    Copy-Item -LiteralPath $archive `
        -Destination (Join-Path $portableFolder "2ship.o2r") `
        -Force

    Copy-Item -LiteralPath $mmO2r `
        -Destination (Join-Path $portableFolder "mm.o2r") `
        -Force

    Copy-Item -LiteralPath $germanResource `
        -Destination (Join-Path $portableFolder "message_data_static_de.bin") `
        -Force

    $portableExe = Get-ChildItem -LiteralPath $portableFolder -Recurse -File -Filter "2ship.exe" |
        Select-Object -First 1

    if (-not $portableExe) {
        throw "Die EXE wurde zwar gebaut, aber nicht korrekt in den Zielordner kopiert."
    }

    $launcher = @"
@echo off
cd /d "%~dp0"
"$($portableExe.Name)"
"@

    Set-Content `
        -LiteralPath (Join-Path $portableFolder "2Ship-Deutsch-starten.cmd") `
        -Value $launcher `
        -Encoding ASCII

    $readme = @"
2 Ship 2 Harkinian - Deutscher Dialogpatch
Release 8.0

German Translation & Installer by Lrd.Tiberius
Quellstand: $sourceCommit

Start:
2Ship-Deutsch-starten.cmd

Enthalten:
- fertige Windows-EXE und Laufzeitdateien
- 2ship.o2r
- deine eigene mm.o2r
- lokal aus deiner PAL-ROM erzeugte deutsche Textressource

Einige grafische Menütexte bleiben englisch, da sie als Texturen vorliegen.
"@

    Set-Content `
        -LiteralPath (Join-Path $portableFolder "README-DEUTSCH.txt") `
        -Value $readme `
        -Encoding UTF8

    Show-InstallerProgress 97 "Dateien kopiert" "Abschließender Selbsttest läuft"

    $requiredOutputFiles = @(
        (Join-Path $portableFolder "2ship.exe"),
        (Join-Path $portableFolder "2ship.o2r"),
        (Join-Path $portableFolder "mm.o2r"),
        (Join-Path $portableFolder "message_data_static_de.bin"),
        (Join-Path $portableFolder "2Ship-Deutsch-starten.cmd"),
        (Join-Path $portableFolder "README-DEUTSCH.txt")
    )

    foreach ($requiredFile in $requiredOutputFiles) {
        if (-not (Test-Path -LiteralPath $requiredFile)) {
            throw "Selbsttest fehlgeschlagen. Datei fehlt: $requiredFile"
        }

        if ((Get-Item -LiteralPath $requiredFile).Length -le 0) {
            throw "Selbsttest fehlgeschlagen. Datei ist leer: $requiredFile"
        }
    }

    if ((Get-Item -LiteralPath (Join-Path $portableFolder "2ship.exe")).Length -lt 1000000) {
        throw "Selbsttest fehlgeschlagen: 2ship.exe ist unerwartet klein."
    }

    if ((Get-Item -LiteralPath (Join-Path $portableFolder "mm.o2r")).Length -lt 10000000) {
        throw "Selbsttest fehlgeschlagen: mm.o2r ist unerwartet klein."
    }

    $elapsed = New-TimeSpan -Start $InstallerStartedAt -End (Get-Date)
    $elapsedText = "{0:mm\:ss}" -f $elapsed

    Log "Selbsttest erfolgreich."
    Log ("Gesamtdauer: " + $elapsedText)
    Log "Installation erfolgreich: $portableFolder"
    $InstallSucceeded = $true
    Show-InstallerProgress 100 "Installation abgeschlossen" $portableFolder
    Write-Progress -Activity "2 Ship 2 Harkinian – Deutscher Installer" -Completed

    [System.Windows.Forms.MessageBox]::Show(
        "Fertig!`r`n`r`nDie deutsche Version liegt hier:`r`n$portableFolder`r`n`r`nGesamtdauer: $elapsedText`r`n`r`nGerman Translation & Installer by Lrd.Tiberius`r`n`r`nDer temporäre Quellcode und das portable Python werden jetzt gelöscht.",
        "Installation erfolgreich",
        "OK",
        "Information"
    ) | Out-Null

    Start-Process explorer.exe $portableFolder
}
catch {
    Log ("FEHLER: " + $_.Exception.Message)

    [System.Windows.Forms.MessageBox]::Show(
        $_.Exception.Message + "`r`n`r`nDetails stehen in installer.log.",
        "Installation fehlgeschlagen",
        "OK",
        "Error"
    ) | Out-Null

    exit 1
}
finally {
    if ($InstallSucceeded) {
        if (Test-Path -LiteralPath $TempRoot) {
            Log "Entferne temporären Quellcode, Build-Dateien und portables Python."
            Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    else {
        if (Test-Path -LiteralPath $TempRoot) {
            Log "Installation nicht abgeschlossen. Temporärer Ordner bleibt zur Diagnose erhalten:"
            Log $TempRoot
        }
    }
}
