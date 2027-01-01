[CmdletBinding()]
param(
    [string]$RepoRoot = "",
    [string]$AutoHotkeyExe = "",
    [string]$NodeExe = "",
    [int]$TimeoutSeconds = 30
)

$ErrorActionPreference = "Stop"
if (-not $RepoRoot) {
    $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}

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
    throw "Unable to locate AutoHotkey64.exe. Run .github/scripts/Install-AutoHotkey.ps1 or pass -AutoHotkeyExe."
}

function Resolve-NodeExe {
    param([string]$Preferred)
    if ($Preferred -and (Test-Path $Preferred)) {
        return (Resolve-Path $Preferred).Path
    }
    $cmd = Get-Command "node" -ErrorAction SilentlyContinue
    if ($cmd) {
        return $cmd.Source
    }
    throw "Unable to locate Node.js executable for local mock HTTP transport tests."
}

function Invoke-AhkProcess {
    param(
        [string]$ExePath,
        [string]$ArgumentLine,
        [string]$WorkingDir,
        [int]$TimeoutSec
    )
    $outFile = [System.IO.Path]::GetTempFileName()
    $errFile = [System.IO.Path]::GetTempFileName()
    try {
        $proc = Start-Process -FilePath $ExePath -ArgumentList $ArgumentLine -WorkingDirectory $WorkingDir `
            -RedirectStandardOutput $outFile -RedirectStandardError $errFile -PassThru -WindowStyle Hidden
        $null = $proc.Handle
        $exited = $proc.WaitForExit($TimeoutSec * 1000)
        if (-not $exited) {
            try { $proc.Kill($true) } catch { try { $proc.Kill() } catch {} }
            return @{
                ExitCode = -1
                TimedOut = $true
                Output   = "Timed out after $TimeoutSec seconds."
            }
        }
        $proc.WaitForExit()
        $stdout = if (Test-Path $outFile) { Get-Content -Path $outFile -Raw -ErrorAction SilentlyContinue } else { "" }
        $stderr = if (Test-Path $errFile) { Get-Content -Path $errFile -Raw -ErrorAction SilentlyContinue } else { "" }
        $combined = @($stdout, $stderr) | Where-Object { $_ -and $_.Trim().Length -gt 0 }
        return @{
            ExitCode = $proc.ExitCode
            TimedOut = $false
            Output   = ($combined -join "`n").Trim()
        }
    } finally {
        Remove-Item -Path $outFile, $errFile -Force -ErrorAction SilentlyContinue
    }
}

$ahk = Resolve-AutoHotkeyExe -Preferred $AutoHotkeyExe
$node = Resolve-NodeExe -Preferred $NodeExe
$testsDir = Join-Path $RepoRoot "tests"
$results = [System.Collections.Generic.List[object]]::new()

Write-Host "Using AutoHotkey: $ahk"
Write-Host "Using Node.js:    $node"
Write-Host "Repo root:        $RepoRoot"
Write-Host ""

# 1. Syntax validation
Write-Host "=== Stage 1: AutoHotkey v2 Syntax Validation ==="
$syntaxTargets = [System.Collections.Generic.List[string]]::new()
$syntaxTargets.Add((Join-Path $RepoRoot "AI-Tools.ahk"))
foreach ($standaloneLib in @("lib\_Cursor.ahk", "lib\_jxon.ahk", "lib\_MD2HTML.ahk")) {
    $syntaxTargets.Add((Join-Path $RepoRoot $standaloneLib))
}
Get-ChildItem -Path $testsDir -Filter "*.ahk" | Sort-Object Name | ForEach-Object {
    $syntaxTargets.Add($_.FullName)
}

foreach ($target in $syntaxTargets) {
    $rel = [System.IO.Path]::GetRelativePath($RepoRoot, $target)
    $res = Invoke-AhkProcess -ExePath $ahk -ArgumentLine ('/validate /ErrorStdOut "' + $target + '"') -WorkingDir $RepoRoot -TimeoutSec $TimeoutSeconds
    $passed = (-not $res.TimedOut) -and ($res.ExitCode -eq 0)
    $results.Add([pscustomobject]@{
        Stage   = "Syntax"
        Name    = $rel
        Passed  = $passed
        Code    = $res.ExitCode
        Details = $res.Output
    })
    if ($passed) {
        Write-Host "  [PASS] $rel"
    } else {
        Write-Host "  [FAIL] $rel (exit=$($res.ExitCode))"
        if ($res.Output) { Write-Host "         $($res.Output)" }
    }
}

# 2. Deterministic regression tests (fixtures + local mock HTTP transport)
Write-Host ""
Write-Host "=== Stage 2: Deterministic Regression Checks ==="

$testsFilterPath = Join-Path $testsDir "*"
$existingTestArtifacts = @(Get-ChildItem -Path $testsFilterPath -Include "*.result", "*.log", "*.ini" -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })

function Run-DeterministicTest {
    param(
        [string]$Label,
        [string]$ScriptPath,
        [string]$ExtraArgs = "",
        [switch]$ShowOutput
    )
    $argLine = '/ErrorStdOut "' + $ScriptPath + '"'
    if ($ExtraArgs) { $argLine += " $ExtraArgs" }

    $beforeArtifacts = @(Get-ChildItem -Path $testsFilterPath -Include "*.result", "*.log", "*.ini" -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    $res = Invoke-AhkProcess -ExePath $ahk -ArgumentLine $argLine -WorkingDir $RepoRoot -TimeoutSec $TimeoutSeconds

    $failureNotes = [System.Collections.Generic.List[string]]::new()
    if ($res.Output) { $failureNotes.Add($res.Output) }

    $afterArtifacts = @(Get-ChildItem -Path $testsFilterPath -Include "*.result", "*.log", "*.ini" -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    foreach ($artifact in $afterArtifacts) {
        if ($artifact -notin $beforeArtifacts -or $artifact -notin $existingTestArtifacts) {
            if ($artifact.EndsWith(".result")) {
                $content = (Get-Content -Path $artifact -Raw -ErrorAction SilentlyContinue)
                if ($content -and $content.Trim()) {
                    $failureNotes.Add($content.Trim())
                }
            }
            Remove-Item -Path $artifact -Force -ErrorAction SilentlyContinue
        }
    }

    $passed = (-not $res.TimedOut) -and ($res.ExitCode -eq 0)
    $details = ($failureNotes -join " | ").Trim()
    $results.Add([pscustomobject]@{
        Stage   = "Regression"
        Name    = $Label
        Passed  = $passed
        Code    = $res.ExitCode
        Details = $details
    })
    if ($passed) {
        Write-Host "  [PASS] $Label"
        if ($ShowOutput -and $details) { Write-Host "         $details" }
    } else {
        Write-Host "  [FAIL] $Label (exit=$($res.ExitCode))"
        if ($details) { Write-Host "         $details" }
    }
}

Run-DeterministicTest -Label "tests/appearance-check.ahk" -ScriptPath (Join-Path $testsDir "appearance-check.ahk") -ShowOutput
Run-DeterministicTest -Label "tests/vocabulary-capture-check.ahk" -ScriptPath (Join-Path $testsDir "vocabulary-capture-check.ahk")
Run-DeterministicTest -Label "tests/vocabulary-chrome-bridge-check.ahk" -ScriptPath (Join-Path $testsDir "vocabulary-chrome-bridge-check.ahk")
Run-DeterministicTest -Label "tests/subtitle-translation-check.ahk" -ScriptPath (Join-Path $testsDir "subtitle-translation-check.ahk")
Run-DeterministicTest -Label "tests/subtitle-smart-merge-check.ahk" -ScriptPath (Join-Path $testsDir "subtitle-smart-merge-check.ahk") -ShowOutput
Run-DeterministicTest -Label "tests/vocabulary-capture-roundtrip-check.ahk (local mock HTTP)" -ScriptPath (Join-Path $testsDir "vocabulary-capture-roundtrip-check.ahk")
Run-DeterministicTest -Label "tests/vocabulary-auto-generate-check.ahk (local mock HTTP)" -ScriptPath (Join-Path $testsDir "vocabulary-auto-generate-check.ahk")
Run-DeterministicTest -Label "tests/vocabulary-correction-check.ahk (local mock HTTP)" -ScriptPath (Join-Path $testsDir "vocabulary-correction-check.ahk")
Run-DeterministicTest -Label "tests/vocabulary-image-check.ahk (local mock HTTP)" -ScriptPath (Join-Path $testsDir "vocabulary-image-check.ahk") -ShowOutput
Run-DeterministicTest -Label "tests/runtime-checks.ahk" -ScriptPath (Join-Path $testsDir "runtime-checks.ahk")
Run-DeterministicTest -Label "tests/markdown-output-safety-check.ahk" -ScriptPath (Join-Path $testsDir "markdown-output-safety-check.ahk")
Write-Host "Running tests/first-run-setup-check.ps1"
& (Join-Path $testsDir "first-run-setup-check.ps1")
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "First-run setup regression check failed." }
Run-DeterministicTest -Label "tests/request-context-check.ahk" -ScriptPath (Join-Path $testsDir "request-context-check.ahk")
Run-DeterministicTest -Label "tests/selection-workflow-check.ahk" -ScriptPath (Join-Path $testsDir "selection-workflow-check.ahk")
Run-DeterministicTest -Label "tests/menu-request-timing-check.ahk (local mock HTTP)" -ScriptPath (Join-Path $testsDir "menu-request-timing-check.ahk")
Run-DeterministicTest -Label "tests/prompt-menu-groups-check.ahk (non-interactive)" -ScriptPath (Join-Path $testsDir "prompt-menu-groups-check.ahk")
Run-DeterministicTest -Label "tests/prompt-output-routing-check.ahk (local mock HTTP)" -ScriptPath (Join-Path $testsDir "prompt-output-routing-check.ahk")

# Lifecycle check with dedicated local loopback HTTP responder
$lifecycleScript = Join-Path $testsDir "request-lifecycle-check.ahk"
$mockServerJs = @'
const http = require("http");
const fs = require("fs");
const mode = process.argv[2];
const portFile = process.argv[3];
let requestCount = 0;

const server = http.createServer((req, res) => {
  requestCount++;
  let body = "";
  req.on("data", chunk => { body += chunk; });
  req.on("end", () => {
    if (mode === "retry") {
      if (requestCount === 1) {
        res.writeHead(429, { "Content-Type": "application/json", "Retry-After": "0" });
        res.end(JSON.stringify({ error: { message: "rate limited" } }));
      } else {
        res.writeHead(200, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ choices: [{ message: { content: "ok" } }] }));
      }
      return;
    }
    if (mode === "cancel") {
      setTimeout(() => {
        if (!res.writableEnded) {
          res.writeHead(200, { "Content-Type": "application/json" });
          res.end(JSON.stringify({ choices: [{ message: { content: "late" } }] }));
        }
      }, 3000);
      return;
    }
    res.writeHead(400, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: { message: "unknown scenario" } }));
  });
});

server.listen(0, "127.0.0.1", () => {
  fs.writeFileSync(portFile, String(server.address().port));
});
'@

foreach ($scenario in @("retry", "cancel")) {
    $jsFile = [System.IO.Path]::GetTempFileName() + ".js"
    $portFile = [System.IO.Path]::GetTempFileName() + ".port"
    if (Test-Path $portFile) { Remove-Item -Path $portFile -Force }
    Set-Content -Path $jsFile -Value $mockServerJs -Encoding UTF8
    $srvProc = $null
    try {
        $srvProc = Start-Process -FilePath $node -ArgumentList ('"' + $jsFile + '" ' + $scenario + ' "' + $portFile + '"') -PassThru -WindowStyle Hidden
        $deadline = (Get-Date).AddSeconds(5)
        while (-not (Test-Path $portFile) -and (Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 25
        }
        if (-not (Test-Path $portFile)) {
            throw "Local mock HTTP server for scenario '$scenario' did not report a listening port."
        }
        $port = (Get-Content -Path $portFile -Raw).Trim()
        Run-DeterministicTest -Label "tests/request-lifecycle-check.ahk ($scenario, local mock HTTP)" -ScriptPath $lifecycleScript -ExtraArgs "$port $scenario"
    } finally {
        if ($srvProc -and -not $srvProc.HasExited) {
            try { Stop-Process -Id $srvProc.Id -Force } catch {}
        }
        Remove-Item -Path $jsFile, $portFile -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
Write-Host "=== Desktop-Dependent Checks Excluded From Hosted CI (Manual Windows Validation) ==="
Write-Host "  [SKIP-CI] tests/response-viewer-check.ahk (requires interactive ActiveX Shell.Explorer focus/selection)"
Write-Host "  [SKIP-CI] tests/prompt-menu-groups-check.ahk --interactive (requires real desktop focus and Send keystrokes)"

$failed = @($results | Where-Object { -not $_.Passed })
Write-Host ""
Write-Host ("CI summary: {0} passed, {1} failed" -f ($results.Count - $failed.Count), $failed.Count)
if ($failed.Count -gt 0) {
    exit 1
}
exit 0
