[CmdletBinding()]
param(
    [string]$InstallRoot = $(if ($env:RUNNER_TEMP) { Join-Path $env:RUNNER_TEMP "_autohotkey" } else { Join-Path $env:TEMP "_autohotkey" }),
    [string]$AhkVersion = "2.0.19",
    [string]$Ahk2ExeTag = "Ahk2Exe1.1.37.02a0a",
    [string]$Ahk2ExeZipName = "Ahk2Exe1.1.37.02a0.zip"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$ahkExe = Join-Path $InstallRoot "AutoHotkey64.exe"
$compilerDir = Join-Path $InstallRoot "Compiler"
$ahk2Exe = Join-Path $compilerDir "Ahk2Exe.exe"

if (-not (Test-Path $ahkExe) -or -not (Test-Path $ahk2Exe)) {
    New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $compilerDir -Force | Out-Null

    $ahkZip = Join-Path $InstallRoot "ahk-v2.zip"
    $compilerZip = Join-Path $InstallRoot "Ahk2Exe.zip"

    $ahkUrl = "https://github.com/AutoHotkey/AutoHotkey/releases/download/v$AhkVersion/AutoHotkey_$AhkVersion.zip"
    $ahk2ExeUrl = "https://github.com/AutoHotkey/Ahk2Exe/releases/download/$Ahk2ExeTag/$Ahk2ExeZipName"

    Write-Host "Downloading AutoHotkey v$AhkVersion..."
    Invoke-WebRequest -Uri $ahkUrl -OutFile $ahkZip
    Expand-Archive -Path $ahkZip -DestinationPath $InstallRoot -Force
    Remove-Item -Path $ahkZip -Force

    Write-Host "Downloading Ahk2Exe ($Ahk2ExeTag)..."
    Invoke-WebRequest -Uri $ahk2ExeUrl -OutFile $compilerZip
    Expand-Archive -Path $compilerZip -DestinationPath $compilerDir -Force
    Remove-Item -Path $compilerZip -Force
}

if (-not (Test-Path $ahkExe)) {
    throw "AutoHotkey64.exe not found at $ahkExe after installation."
}
if (-not (Test-Path $ahk2Exe)) {
    throw "Ahk2Exe.exe not found at $ahk2Exe after installation."
}

if ($env:GITHUB_PATH) {
    Add-Content -Path $env:GITHUB_PATH -Value $InstallRoot -Encoding utf8
    Add-Content -Path $env:GITHUB_PATH -Value $compilerDir -Encoding utf8
}
if ($env:GITHUB_ENV) {
    Add-Content -Path $env:GITHUB_ENV -Value "AHK_EXE=$ahkExe" -Encoding utf8
    Add-Content -Path $env:GITHUB_ENV -Value "AHK2EXE_EXE=$ahk2Exe" -Encoding utf8
}

Write-Host "AutoHotkey64.exe: $ahkExe"
Write-Host "Ahk2Exe.exe: $ahk2Exe"
exit 0
