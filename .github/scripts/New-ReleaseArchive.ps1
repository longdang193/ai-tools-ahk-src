[CmdletBinding()]
param(
    [string]$RepoRoot = "",
    [string]$ManifestPath = "",
    [string]$OutputZip = "",
    [string]$AutoHotkeyExe = "",
    [string]$Ahk2ExeExe = "",
    [switch]$VerifyPrivateFileExclusion
)

$ErrorActionPreference = "Stop"
if (-not $RepoRoot) {
    $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}
if (-not $ManifestPath) {
    $ManifestPath = Join-Path $PSScriptRoot "..\release-manifest.json"
}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Resolve-AutoHotkeyExe {
    param([string]$Preferred)
    $candidates = @()
    if ($Preferred) { $candidates += $Preferred }
    if ($env:AHK_EXE) { $candidates += $env:AHK_EXE }
    if ($env:RUNNER_TEMP) { $candidates += (Join-Path $env:RUNNER_TEMP "_autohotkey\AutoHotkey64.exe") }
    $cmd = Get-Command "AutoHotkey64.exe" -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    $candidates += @(
        "C:\Program Files\AutoHotkey\v2.0.19\AutoHotkey64.exe",
        "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path $candidate)) {
            return (Resolve-Path $candidate).Path
        }
    }
    throw "Unable to locate AutoHotkey64.exe."
}

function Resolve-Ahk2Exe {
    param([string]$Preferred)
    $candidates = @()
    if ($Preferred) { $candidates += $Preferred }
    if ($env:AHK2EXE_EXE) { $candidates += $env:AHK2EXE_EXE }
    if ($env:RUNNER_TEMP) { $candidates += (Join-Path $env:RUNNER_TEMP "_autohotkey\Compiler\Ahk2Exe.exe") }
    $cmd = Get-Command "Ahk2Exe.exe" -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    $candidates += "C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe"
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path $candidate)) {
            return (Resolve-Path $candidate).Path
        }
    }
    throw "Unable to locate Ahk2Exe.exe."
}

if (-not (Test-Path $ManifestPath)) {
    throw "Release manifest not found: $ManifestPath"
}

$manifest = Get-Content -Path $ManifestPath -Raw | ConvertFrom-Json
if (-not $OutputZip) {
    $OutputZip = Join-Path $RepoRoot $manifest.archiveName
}

$ahkExe = Resolve-AutoHotkeyExe -Preferred $AutoHotkeyExe
$ahk2Exe = Resolve-Ahk2Exe -Preferred $Ahk2ExeExe

$stagingDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ai-tools-release-stage-" + [Guid]::NewGuid().ToString("N"))
$verifyDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ai-tools-release-verify-" + [Guid]::NewGuid().ToString("N"))
$dummySecretsCreated = [System.Collections.Generic.List[string]]::new()

try {
    if ($VerifyPrivateFileExclusion) {
        foreach ($dummyRel in @("settings.ini", "vocabulary-capture.local.json", "ci-test-secret.log")) {
            $dummyFull = Join-Path $RepoRoot $dummyRel
            if (-not (Test-Path $dummyFull)) {
                Set-Content -Path $dummyFull -Value "DUMMY_SECRET_DO_NOT_PACKAGE=1" -Encoding UTF8
                $dummySecretsCreated.Add($dummyFull)
            }
        }
    }

    New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null

    $compiledEntry = $manifest.compiledEntry
    $scriptEntry = $manifest.scriptEntry
    $compiledOut = Join-Path $stagingDir $compiledEntry
    $scriptSource = Join-Path $RepoRoot $scriptEntry
    $iconPath = Join-Path $RepoRoot "res\icon.ico"

    if (-not (Test-Path $scriptSource)) {
        throw "Script entrypoint not found: $scriptSource"
    }
    if (-not (Test-Path $iconPath)) {
        throw "Icon resource not found: $iconPath"
    }

    Write-Host "Compiling $scriptEntry -> $compiledEntry..."
    $compileArgs = '/silent verbose /in "' + $scriptSource + '" /out "' + $compiledOut + '" /icon "' + $iconPath + '" /base "' + $ahkExe + '"'
    $compileOutLog = [System.IO.Path]::GetTempFileName()
    $compileErrLog = [System.IO.Path]::GetTempFileName()
    try {
        $compileProc = Start-Process -FilePath $ahk2Exe -ArgumentList $compileArgs -WorkingDirectory $RepoRoot `
            -RedirectStandardOutput $compileOutLog -RedirectStandardError $compileErrLog -PassThru -WindowStyle Hidden
        $null = $compileProc.Handle
        if (-not $compileProc.WaitForExit(60000)) {
            try { $compileProc.Kill($true) } catch { try { $compileProc.Kill() } catch {} }
            throw "Ahk2Exe timed out after 60 seconds."
        }
        $compileProc.WaitForExit()
        $compileStdout = Get-Content -Path $compileOutLog -Raw -ErrorAction SilentlyContinue
        $compileStderr = Get-Content -Path $compileErrLog -Raw -ErrorAction SilentlyContinue
        if ($compileStdout) { Write-Host $compileStdout.Trim() }
        if ($compileStderr) { Write-Host $compileStderr.Trim() }
        if ($compileProc.ExitCode -ne 0 -or -not (Test-Path $compiledOut)) {
            throw "Ahk2Exe failed with exit code $($compileProc.ExitCode)."
        }
    } finally {
        Remove-Item -Path $compileOutLog, $compileErrLog -Force -ErrorAction SilentlyContinue
    }

    Write-Host "Staging explicit manifest allowlist..."
    foreach ($relPath in $manifest.files) {
        if ($relPath -eq $compiledEntry) {
            continue
        }
        $src = Join-Path $RepoRoot ($relPath -replace '/', '\')
        if (-not (Test-Path $src -PathType Leaf)) {
            throw "Manifest entry missing from repository: $relPath"
        }
        $dst = Join-Path $stagingDir ($relPath -replace '/', '\')
        $dstParent = Split-Path -Path $dst -Parent
        if (-not (Test-Path $dstParent)) {
            New-Item -ItemType Directory -Path $dstParent -Force | Out-Null
        }
        Copy-Item -Path $src -Destination $dst -Force
    }

    $outputParent = Split-Path -Path $OutputZip -Parent
    if ($outputParent -and -not (Test-Path $outputParent)) {
        New-Item -ItemType Directory -Path $outputParent -Force | Out-Null
    }
    if (Test-Path $OutputZip) {
        Remove-Item -Path $OutputZip -Force
    }

    Write-Host "Creating archive $OutputZip..."
    $zip = [System.IO.Compression.ZipFile]::Open($OutputZip, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($relPath in $manifest.files) {
            $stagedFile = Join-Path $stagingDir ($relPath -replace '/', '\')
            $entryName = $relPath -replace '\\', '/'
            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip,
                $stagedFile,
                $entryName,
                [System.IO.Compression.CompressionLevel]::Optimal
            ) | Out-Null
        }
    } finally {
        $zip.Dispose()
    }

    Write-Host "Verifying archive contents against manifest..."
    $expectedSet = @($manifest.files | ForEach-Object { $_ -replace '\\', '/' } | Sort-Object)
    $actualEntries = [System.Collections.Generic.List[object]]::new()
    $readZip = [System.IO.Compression.ZipFile]::OpenRead($OutputZip)
    try {
        foreach ($entry in $readZip.Entries) {
            $normalized = $entry.FullName -replace '\\', '/'
            if ($normalized.EndsWith('/')) { continue }
            $actualEntries.Add([pscustomobject]@{
                Path   = $normalized
                Length = $entry.Length
            })
        }
    } finally {
        $readZip.Dispose()
    }

    $actualSet = @($actualEntries | ForEach-Object { $_.Path } | Sort-Object)
    $missing = @($expectedSet | Where-Object { $_ -notin $actualSet })
    $extra = @($actualSet | Where-Object { $_ -notin $expectedSet })
    if ($missing.Count -gt 0 -or $extra.Count -gt 0) {
        throw "Archive manifest mismatch. Missing: [$($missing -join ', ')]. Unexpected: [$($extra -join ', ')]."
    }

    foreach ($entryPath in $actualSet) {
        foreach ($pattern in $manifest.forbiddenPatterns) {
            if ($entryPath -match $pattern) {
                throw "Archive contains forbidden path '$entryPath' matching pattern '$pattern'."
            }
        }
    }

    Write-Host "Verifying extracted compiled and script distributions..."
    New-Item -ItemType Directory -Path $verifyDir -Force | Out-Null
    [System.IO.Compression.ZipFile]::ExtractToDirectory($OutputZip, $verifyDir)

    $extractedExe = Join-Path $verifyDir $compiledEntry
    $extractedAhk = Join-Path $verifyDir $scriptEntry
    $extractedIniDefault = Join-Path $verifyDir "settings.ini.default"
    if (-not (Test-Path $extractedExe) -or (Get-Item $extractedExe).Length -le 0) {
        throw "Extracted compiled executable missing or empty: $compiledEntry"
    }
    $headerBytes = [System.IO.File]::ReadAllBytes($extractedExe)[0..1]
    if ($headerBytes[0] -ne 0x4D -or $headerBytes[1] -ne 0x5A) {
        throw "Extracted compiled executable does not have a valid PE MZ header."
    }
    if (-not (Test-Path $extractedAhk) -or -not (Test-Path $extractedIniDefault)) {
        throw "Extracted script distribution is missing $scriptEntry or settings.ini.default."
    }

    $valOut = [System.IO.Path]::GetTempFileName()
    $valErr = [System.IO.Path]::GetTempFileName()
    try {
        $valProc = Start-Process -FilePath $ahkExe -ArgumentList ('/validate /ErrorStdOut "' + $extractedAhk + '"') `
            -WorkingDirectory $verifyDir -RedirectStandardOutput $valOut -RedirectStandardError $valErr -PassThru -WindowStyle Hidden
        $null = $valProc.Handle
        if (-not $valProc.WaitForExit(30000)) {
            try { $valProc.Kill($true) } catch {}
            throw "Extracted script validation timed out."
        }
        $valProc.WaitForExit()
        if ($valProc.ExitCode -ne 0) {
            $errText = (Get-Content -Path $valOut, $valErr -Raw -ErrorAction SilentlyContinue)
            throw "Extracted script distribution failed /validate (exit=$($valProc.ExitCode)): $errText"
        }
    } finally {
        Remove-Item -Path $valOut, $valErr -Force -ErrorAction SilentlyContinue
    }

    Write-Host ""
    Write-Host "Verified archive entries ($($actualEntries.Count) files):"
    foreach ($item in ($actualEntries | Sort-Object Path)) {
        Write-Host ("  {0,-32} {1,10} bytes" -f $item.Path, $item.Length)
    }
    Write-Host ""
    Write-Host "Archive validation PASSED: $OutputZip"
} finally {
    foreach ($dummy in $dummySecretsCreated) {
        Remove-Item -Path $dummy -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -Path $stagingDir, $verifyDir -Recurse -Force -ErrorAction SilentlyContinue
}
exit 0
