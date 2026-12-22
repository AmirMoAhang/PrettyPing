#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path -Path $HOME -ChildPath '.local\share\PrettyPing')
)

$ErrorActionPreference = 'Stop'

$markerStart = '# >>> PrettyPing for Windows >>>'
$markerEnd   = '# <<< PrettyPing for Windows <<<'

foreach ($profilePath in @($PROFILE.CurrentUserAllHosts, $PROFILE.CurrentUserCurrentHost)) {
    if ($profilePath -and (Test-Path -LiteralPath $profilePath)) {
        $content = Get-Content -LiteralPath $profilePath -Raw -ErrorAction SilentlyContinue
        if ($content) {
            $pattern = "(?s)\r?\n?$([regex]::Escape($markerStart)).*?$([regex]::Escape($markerEnd))\r?\n?"
            if ($content -match $pattern) {
                $cleaned = [regex]::Replace($content, $pattern, "`r`n").TrimEnd()
                Set-Content -LiteralPath $profilePath -Value $cleaned -Encoding UTF8
                Write-Host "Removed PrettyPing block from: $profilePath" -ForegroundColor Green
            }
        }
    }
}

if (Test-Path -LiteralPath $InstallDir) {
    Remove-Item -LiteralPath $InstallDir -Recurse -Force
    Write-Host "Removed installation directory: $InstallDir" -ForegroundColor Green
}
else {
    Write-Host "Directory not found (already removed): $InstallDir" -ForegroundColor Gray
}

Write-Host 'Uninstall complete. Restart PowerShell to clear loaded functions.' -ForegroundColor Cyan
