[CmdletBinding()]
param([switch]$Uninstall)
$ErrorActionPreference='Stop'
$name='io.vocabularycapture.subtitle_mine'
$root=Join-Path $env:LOCALAPPDATA 'AI-Tools\SubtitleMineBridge'
$key="HKCU:\Software\Google\Chrome\NativeMessagingHosts\$name"
if ($Uninstall) {
    if (Test-Path -LiteralPath $key) { Remove-Item -LiteralPath $key }
    Write-Host 'Native messaging registration removed.'
    return
}
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $csc)) { $csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
if (!(Test-Path -LiteralPath $csc)) { throw 'Windows .NET Framework compiler not available.' }
New-Item -ItemType Directory -Force -Path $root | Out-Null
$exe=Join-Path $root 'SubtitleMineBridge.exe'
& $csc /nologo /target:exe /optimize+ /r:System.Web.Extensions.dll "/out:$exe" (Join-Path $PSScriptRoot 'NativeHost.cs')
if ($LASTEXITCODE -ne 0) { throw 'Native bridge compilation failed; no registration was changed.' }
$manifest=Join-Path $root 'host.json'
$json=@{name=$name;description='Subtitle Mine to AI Tools Vocabulary Capture';path=$exe;type='stdio';allowed_origins=@('chrome-extension://jmndlcenklhmlgfgdidiebglicgnaocj/')} | ConvertTo-Json
[IO.File]::WriteAllText($manifest,$json,[Text.UTF8Encoding]::new($false))
New-Item -Path $key -Force | Out-Null
Set-Item -LiteralPath $key -Value $manifest
Write-Host 'Registered Subtitle Mine bridge. Reload the updated AI-Tools.ahk and load the Chrome extension.'
