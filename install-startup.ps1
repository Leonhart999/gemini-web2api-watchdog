# Register start-hidden.vbs in the current user's Windows Startup folder.

$ErrorActionPreference = 'Stop'

$targetVbs = Join-Path $PSScriptRoot 'start-hidden.vbs'
if (-not (Test-Path -LiteralPath $targetVbs)) {
    throw "Cannot find start-hidden.vbs at: $targetVbs"
}

$startupDir = [Environment]::GetFolderPath('Startup')
$entryPath = Join-Path $startupDir 'gemini-web2api-renew.vbs'

$content = @"
' Starts the Gemini-Web2API remote renewal watchdog at login.
CreateObject("WScript.Shell").Run "wscript ""$targetVbs""", 0, False
"@

Set-Content -LiteralPath $entryPath -Value $content -Encoding ASCII
Write-Host "Installed startup entry: $entryPath"
Write-Host "Target: $targetVbs"
