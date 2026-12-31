# Remove the Gemini-Web2API watchdog entry from the current user's Windows Startup folder.

$ErrorActionPreference = 'Stop'

$startupDir = [Environment]::GetFolderPath('Startup')
$entryPath = Join-Path $startupDir 'gemini-web2api-renew.vbs'

if (Test-Path -LiteralPath $entryPath) {
    Remove-Item -LiteralPath $entryPath -Force
    Write-Host "Removed startup entry: $entryPath"
} else {
    Write-Host "Startup entry not found: $entryPath"
}
