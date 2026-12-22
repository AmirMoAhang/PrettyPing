#Requires -Version 7.0
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path -Path $HOME -ChildPath '.local\share\PrettyPing'),
    [switch]$SkipProfile
)

$ErrorActionPreference = 'Stop'
$sourceRoot = $PSScriptRoot

Write-Host "Installing PrettyPing for Windows to: $InstallDir" -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $InstallDir)) {
    $null = New-Item -ItemType Directory -Path $InstallDir -Force
}

$targetSrc = Join-Path -Path $InstallDir -ChildPath 'src'
if (-not (Test-Path -LiteralPath $targetSrc)) {
    $null = New-Item -ItemType Directory -Path $targetSrc -Force
}

Copy-Item -LiteralPath (Join-Path $sourceRoot 'PrettyPing.ps1') -Destination $InstallDir -Force
Copy-Item -Path (Join-Path $sourceRoot 'src\*.ps1') -Destination $targetSrc -Force
if (Test-Path -LiteralPath (Join-Path $sourceRoot 'README.md')) {
    Copy-Item -LiteralPath (Join-Path $sourceRoot 'README.md') -Destination $InstallDir -Force
}

if (-not $SkipProfile) {
    $profilePath = $PROFILE.CurrentUserAllHosts
    $profileDir = Split-Path -Path $profilePath -Parent
    if (-not (Test-Path -LiteralPath $profileDir)) {
        $null = New-Item -ItemType Directory -Path $profileDir -Force
    }
    if (-not (Test-Path -LiteralPath $profilePath)) {
        $null = New-Item -ItemType File -Path $profilePath -Force
    }

    $markerStart = '# >>> PrettyPing for Windows >>>'
    $markerEnd   = '# <<< PrettyPing for Windows <<<'
    $scriptPath  = Join-Path -Path $InstallDir -ChildPath 'PrettyPing.ps1'
    $block = @"
$markerStart
function pping {
    & '$scriptPath' @args
}
Set-Alias -Name PrettyPing -Value pping
$markerEnd
"@

    $existing = Get-Content -LiteralPath $profilePath -Raw -ErrorAction SilentlyContinue
    if ($null -eq $existing) { $existing = '' }

    $pattern = "(?s)$([regex]::Escape($markerStart)).*?$([regex]::Escape($markerEnd))"
    if ($existing -match $pattern) {
        $updated = [regex]::Replace($existing, $pattern, $block)
    }
    else {
        $sep = if ($existing.Length -gt 0 -and -not $existing.EndsWith("`n")) { "`r`n`r`n" } else { '' }
        $updated = $existing + $sep + $block + "`r`n"
    }

    Set-Content -LiteralPath $profilePath -Value $updated -Encoding UTF8
    Write-Host "Added 'pping' and 'PrettyPing' commands to profile: $profilePath" -ForegroundColor Green
    Write-Host "Reload your profile with: . `"$profilePath`"" -ForegroundColor Yellow
}

Write-Host 'Installation complete. Run: pping 8.8.8.8' -ForegroundColor Green
