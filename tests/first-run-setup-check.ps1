param([string]$ReadmePath = '')

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$startup = Get-Content (Join-Path $repoRoot 'AI-Tools.ahk') -Raw
$readme = Get-Content $(if ($ReadmePath) { $ReadmePath } else { Join-Path $repoRoot 'README.md' }) -Raw
$template = Get-Content (Join-Path $repoRoot 'settings.ini.default') -Raw

function Assert-Contains([string]$Text, [string]$Pattern, [string]$Message) {
    if ($Text -notmatch $Pattern) { throw $Message }
}

Assert-Contains $readme 'wizard.{0,80}(OpenAI|Gemini)' 'README must identify first-run wizard provider choices.'
Assert-Contains $readme 'settings\.ini\.default.{0,120}9Router' 'README must state that manual template setup defaults to 9Router.'
$setupParagraph = [regex]::Match($readme, '(?ms)^On first launch,[^\r\n]*(?:\r?\n(?!\s*$)[^\r\n]*)*').Value
Assert-Contains $setupParagraph 'An existing `settings\.ini` is left in place\.' 'First-run setup paragraph must say an existing settings.ini is left in place.'

$setupHelperMatch = [regex]::Match($startup, '(?ms)^CreateFirstRunSettings\([^\r\n]*\)\s*\{.*?^\}')
if (-not $setupHelperMatch.Success) { throw 'First-run setup helper is missing.' }
Assert-Contains $setupHelperMatch.Value 'FileMove\(setupTempFile, settingsFile\)' 'First-run setup must publish a completed temporary settings file.'
Assert-Contains $setupHelperMatch.Value 'IniRead\(setupTempFile, "settings", apiKeyField, ""\) != apiKey' 'First-run setup must verify the selected credential before publishing.'
Assert-Contains $setupHelperMatch.Value 'IniRead\(setupTempFile, "settings", "default_mode", ""\) != defaultMode' 'First-run setup must verify the selected mode before publishing.'
Assert-Contains $setupHelperMatch.Value 'finally\s*\{[^}]*FileDelete\(setupTempFile\)' 'Failed or completed setup must clean up its temporary file.'
$ahk = Get-Command AutoHotkey64.exe -ErrorAction SilentlyContinue
if (-not $ahk) { $ahkPath = 'C:\Program Files\AutoHotkey\v2.0.19\AutoHotkey64.exe' } else { $ahkPath = $ahk.Source }
if (-not (Test-Path -LiteralPath $ahkPath)) { throw 'AutoHotkey v2 is required for the first-run fault-injection check.' }

$fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('first-run-setup-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixtureRoot | Out-Null
try {
    $harnessPath = Join-Path $fixtureRoot 'fault-injection.ahk'
    $harness = @"
#Requires AutoHotkey v2.0
$($setupHelperMatch.Value)

CorruptTemporaryCredential(stage, tempFile, apiKeyField) {
    if (stage = "before_verify")
        IniWrite("corrupted-key", tempFile, "settings", apiKeyField)
}

Assert(condition, message) {
    if !condition
        throw Error(message)
}

templatePath := A_ScriptDir "\template.ini"
FileAppend("[settings]``ndefault_mode=mode_chat_completion_9router``n", templatePath)

; Existing user settings must survive an injected setup failure byte-for-byte.
protectedSettings := A_ScriptDir "\protected.ini"
originalBytes := "[user]``nkeep=exactly``n"
FileAppend(originalBytes, protectedSettings, "UTF-8-RAW")
protectedFailure := false
try {
    CreateFirstRunSettings(protectedSettings, templatePath, "test-key", "mode_chat_completion", "default_api_key", CorruptTemporaryCredential)
} catch as e {
    protectedFailure := (e.Message = "The selected provider settings could not be verified.")
}
Assert(protectedFailure, "Injected failure did not occur at the expected stage")
Assert(FileRead(protectedSettings, "UTF-8-RAW") = originalBytes, "Existing settings changed after injected failure")
Assert(!FileExist(protectedSettings ".setup.tmp"), "Temporary file remained after injected failure")

; A failed first attempt with no target must clean up and allow a successful retry.
retrySettings := A_ScriptDir "\retry.ini"
retryFailure := false
try {
    CreateFirstRunSettings(retrySettings, templatePath, "retry-key", "mode_gemini", "default_api_key_gemini", CorruptTemporaryCredential)
} catch as e {
    retryFailure := (e.Message = "The selected provider settings could not be verified.")
}
Assert(retryFailure, "Injected failure did not occur before retry")
Assert(!FileExist(retrySettings), "Failed attempt published incomplete settings")
Assert(!FileExist(retrySettings ".setup.tmp"), "Temporary file remained before retry")
CreateFirstRunSettings(retrySettings, templatePath, "retry-key", "mode_gemini", "default_api_key_gemini")
Assert(IniRead(retrySettings, "settings", "default_api_key_gemini", "") = "retry-key", "Retry did not write credential")
Assert(IniRead(retrySettings, "settings", "default_mode", "") = "mode_gemini", "Retry did not write provider mode")
Assert(!FileExist(retrySettings ".setup.tmp"), "Temporary file remained after successful retry")

deepseekSettings := A_ScriptDir "\deepseek.ini"
CreateFirstRunSettings(deepseekSettings, templatePath, "mock-deepseek-key", "mode_deepseek_flash", "default_api_key_deepseek")
Assert(IniRead(deepseekSettings, "settings", "default_api_key_deepseek", "") = "mock-deepseek-key", "DeepSeek setup did not save its key")
Assert(IniRead(deepseekSettings, "settings", "default_api_key", "") = "", "DeepSeek setup wrote the OpenAI key")
Assert(IniRead(deepseekSettings, "settings", "default_mode", "") = "mode_deepseek_flash", "DeepSeek setup did not select Flash")
ExitApp(0)
"@
    Set-Content -LiteralPath $harnessPath -Value $harness -NoNewline
    $process = Start-Process -FilePath $ahkPath -ArgumentList @('/ErrorStdOut', ('"' + $harnessPath + '"')) -Wait -PassThru -NoNewWindow
    if ($process.ExitCode -ne 0) { throw "First-run fault-injection check failed with AutoHotkey exit code $($process.ExitCode)." }
} finally {
    Remove-Item -LiteralPath $fixtureRoot -Recurse -Force
}

$templateMode = [regex]::Match($template, '(?m)^default_mode\s*=\s*(\S+)').Groups[1].Value
if ($templateMode -ne 'mode_chat_completion_9router') { throw "Unexpected template default: $templateMode" }

Write-Output 'First-run setup regression checks passed.'
