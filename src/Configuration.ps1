#Requires -Version 7.0

function Get-PrettyPingVersion {
    return '1.0.0'
}

function New-PrettyPingConfig {
    [CmdletBinding()]
    param(
        [string[]]$Targets,
        [int]$Interval = 1000,
        [int]$Timeout = 2000,
        [int]$Count = 0,
        [bool]$Continuous = $false,
        [bool]$EnableLog = $false,
        [string]$LogPath = '',
        [bool]$NoColor = $false,
        [bool]$Quiet = $false,
        [int[]]$Thresholds = @(30, 80, 150),
        [int]$PacketSize = 32,
        [int]$Ttl = 128,
        [bool]$DontFragment = $false,
        [bool]$AsciiOnly = $false,
        [bool]$ForceIPv4 = $false,
        [bool]$ForceIPv6 = $false
    )

    if ($Interval -lt 100 -or $Interval -gt 60000) {
        throw "Interval must be between 100 and 60000 ms (got $Interval)."
    }
    if ($Timeout -lt 100 -or $Timeout -gt 30000) {
        throw "Timeout must be between 100 and 30000 ms (got $Timeout)."
    }
    if ($Count -lt 0) {
        throw "Count cannot be negative (got $Count)."
    }
    if ($PacketSize -lt 0 -or $PacketSize -gt 65500) {
        throw "PacketSize must be between 0 and 65500 bytes (got $PacketSize)."
    }
    if ($Ttl -lt 1 -or $Ttl -gt 255) {
        throw "Ttl must be between 1 and 255 (got $Ttl)."
    }
    if ($ForceIPv4 -and $ForceIPv6) {
        throw 'Cannot specify both -IPv4 and -IPv6.'
    }
    if ($null -eq $Thresholds -or $Thresholds.Count -ne 3) {
        throw 'Thresholds must contain exactly 3 ascending integer values in milliseconds, e.g. -Thresholds 30,80,150.'
    }
    if ($Thresholds[0] -le 0 -or $Thresholds[0] -ge $Thresholds[1] -or $Thresholds[1] -ge $Thresholds[2]) {
        throw "Thresholds must be strictly ascending positive integers (got $($Thresholds -join ','))."
    }

    $effectiveCount = if ($Continuous) { 0 } else { $Count }
    $effectiveLog = $EnableLog -or (-not [string]::IsNullOrWhiteSpace($LogPath))

    $isOutputRedirected = $false
    try {
        $isOutputRedirected = [Console]::IsOutputRedirected
    }
    catch {
        $isOutputRedirected = $true
    }

    $colorMode = Get-TerminalColorMode -NoColor $NoColor -IsOutputRedirected $isOutputRedirected
    $useUnicode = (-not $AsciiOnly) -and (-not $isOutputRedirected)

    # DNS re-resolution settings (handles dynamic IPs & retries failed DNS without flooding)
    $dnsRetryMs = [Math]::Max($Interval, 2000)
    $dnsReResolveAfterFailures = 3

    return [PSCustomObject]@{
        Version                   = Get-PrettyPingVersion
        Targets                   = $Targets
        IntervalMs                = $Interval
        TimeoutMs                 = $Timeout
        Count                     = $effectiveCount
        Continuous                = ($effectiveCount -eq 0)
        EnableLog                 = $effectiveLog
        LogPath                   = $LogPath
        NoColor                   = ($colorMode -eq 'None')
        ColorMode                 = $colorMode
        Quiet                     = $Quiet
        Thresholds                = $Thresholds
        PacketSize                = $PacketSize
        Ttl                       = $Ttl
        DontFragment              = $DontFragment
        UseUnicode                = $useUnicode
        ForceIPv4                 = $ForceIPv4
        ForceIPv6                 = $ForceIPv6
        IsOutputRedirected        = $isOutputRedirected
        DnsRetryMs                = $dnsRetryMs
        DnsReResolveAfterFailures = $dnsReResolveAfterFailures
        Palette                   = New-ColorPalette -ColorMode $colorMode
    }
}

function Get-NormalizedTargets {
    [CmdletBinding()]
    param(
        [string[]]$RawTargets
    )

    $result = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($entry in $RawTargets) {
        if ([string]::IsNullOrWhiteSpace($entry)) { continue }
        foreach ($part in ($entry -split ',')) {
            $trimmed = $part.Trim()
            if (-not [string]::IsNullOrWhiteSpace($trimmed) -and $seen.Add($trimmed)) {
                $result.Add($trimmed)
            }
        }
    }

    return ,$result.ToArray()
}

function Get-TerminalColorMode {
    [CmdletBinding()]
    param(
        [bool]$NoColor,
        [bool]$IsOutputRedirected
    )

    if ($NoColor -or $IsOutputRedirected) {
        return 'None'
    }
    if (-not [string]::IsNullOrEmpty($env:NO_COLOR)) {
        return 'None'
    }
    if ($env:TERM -eq 'dumb') {
        return 'None'
    }

    # Check 24-bit TrueColor capable terminals
    $colorTerm = [string]$env:COLORTERM
    $termProgram = [string]$env:TERM_PROGRAM
    if (
        $colorTerm -match 'truecolor|24bit' -or
        -not [string]::IsNullOrEmpty($env:WT_SESSION) -or
        $termProgram -match '^(vscode|WezTerm|Alacritty|Tabby|iTerm\.app|Hyper|Contour)$'
    ) {
        return 'TrueColor'
    }

    # Windows 10/11 modern console or generic ANSI terminal
    if ($IsWindows) {
        try {
            $osVer = [System.Environment]::OSVersion.Version
            if ($osVer.Major -ge 10) {
                return 'Ansi16'
            }
        }
        catch {
            return 'Ansi16'
        }
    }

    return 'Ansi16'
}

function New-ColorPalette {
    [CmdletBinding()]
    param(
        [ValidateSet('None', 'Ansi16', 'TrueColor')]
        [string]$ColorMode
    )

    $esc = [char]27
    if ($ColorMode -eq 'None') {
        return [PSCustomObject]@{
            Reset       = ''
            Bold        = ''
            Dim         = ''
            Green       = ''
            Cyan        = ''
            Yellow      = ''
            Red         = ''
            Magenta     = ''
            Gray        = ''
            White       = ''
            HeaderBg    = ''
            Divider     = ''
            Highlight   = ''
            StatusOk    = ''
            StatusWarn  = ''
            StatusErr   = ''
        }
    }

    if ($ColorMode -eq 'TrueColor') {
        return [PSCustomObject]@{
            Reset       = "$esc[0m"
            Bold        = "$esc[1m"
            Dim         = "$esc[2m"
            Green       = "$esc[38;2;74;222;128m"    # Excellent latency / OK
            Cyan        = "$esc[38;2;56;189;248m"    # Normal latency
            Yellow      = "$esc[38;2;250;204;21m"    # Elevated latency
            Red         = "$esc[38;2;248;113;113m"   # High latency / network errors
            Magenta     = "$esc[38;2;232;121;249m"   # Destination unreachable
            Gray        = "$esc[38;2;148;163;184m"   # Timeouts / informational
            White       = "$esc[38;2;241;245;249m"   # General UI text
            HeaderBg    = "$esc[48;2;30;41;59m"      # Subtle slate header bar
            Divider     = "$esc[38;2;71;85;105m"     # Borders / rules
            Highlight   = "$esc[38;2;125;211;252m"   # Active accents
            StatusOk    = "$esc[1;38;2;74;222;128m"
            StatusWarn  = "$esc[1;38;2;250;204;21m"
            StatusErr   = "$esc[1;38;2;248;113;113m"
        }
    }

    # Ansi16 fallback
    return [PSCustomObject]@{
        Reset       = "$esc[0m"
        Bold        = "$esc[1m"
        Dim         = "$esc[2m"
        Green       = "$esc[92m"
        Cyan        = "$esc[96m"
        Yellow      = "$esc[93m"
        Red         = "$esc[91m"
        Magenta     = "$esc[95m"
        Gray        = "$esc[90m"
        White       = "$esc[97m"
        HeaderBg    = "$esc[44m"
        Divider     = "$esc[90m"
        Highlight   = "$esc[1;96m"
        StatusOk    = "$esc[1;92m"
        StatusWarn  = "$esc[1;93m"
        StatusErr   = "$esc[1;91m"
    }
}

function Get-LatencyColorName {
    [CmdletBinding()]
    param(
        [double]$LatencyMs,
        [int[]]$Thresholds = @(30, 80, 150)
    )

    if ($LatencyMs -lt $Thresholds[0]) { return 'Green' }
    if ($LatencyMs -lt $Thresholds[1]) { return 'Cyan' }
    if ($LatencyMs -lt $Thresholds[2]) { return 'Yellow' }
    return 'Red'
}

function Get-CategoryColorName {
    [CmdletBinding()]
    param(
        [string]$Category,
        [double]$LatencyMs = -1,
        [int[]]$Thresholds = @(30, 80, 150)
    )

    switch ($Category) {
        'Success'      { return Get-LatencyColorName -LatencyMs $LatencyMs -Thresholds $Thresholds }
        'Timeout'      { return 'Gray' }
        'Unreachable'  { return 'Magenta' }
        'NetworkError' { return 'Red' }
        'DnsFailure'   { return 'Red' }
        'TtlExpired'   { return 'Red' }
        'IcmpError'    { return 'Red' }
        default        { return 'Red' }
    }
}
