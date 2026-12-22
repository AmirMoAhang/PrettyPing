#Requires -Version 7.0
<#
.SYNOPSIS
    PrettyPing for Windows — Colorful real-time ICMP monitor for PowerShell 7+.
.DESCRIPTION
    Monitors one or more destinations concurrently using native .NET / Windows IcmpSendEcho2
    APIs without requiring administrator privileges. Classifies Destination Host Unreachable,
    Destination Network Unreachable, timeouts, TTL expired, DNS failures, and other ICMP/socket
    errors with millisecond-precision timestamps and optional append-only error logging.
.EXAMPLE
    .\PrettyPing.ps1 8.8.8.8
.EXAMPLE
    .\PrettyPing.ps1 192.168.1.1,8.8.8.8,1.1.1.1 -Log
.EXAMPLE
    .\PrettyPing.ps1 google.com -Interval 500 -Timeout 1500 -Count 100
#>
[CmdletBinding(DefaultParameterSetName = 'Monitor')]
param(
    [Parameter(ParameterSetName = 'Monitor', Position = 0, ValueFromPipeline = $true)]
    [string[]]$Target,

    [Parameter(ParameterSetName = 'Monitor')]
    [Alias('i')]
    [int]$Interval = 1000,

    [Parameter(ParameterSetName = 'Monitor')]
    [Alias('w')]
    [int]$Timeout = 2000,

    [Parameter(ParameterSetName = 'Monitor')]
    [Alias('n')]
    [int]$Count = 0,

    [Parameter(ParameterSetName = 'Monitor')]
    [switch]$Continuous,

    [Parameter(ParameterSetName = 'Monitor')]
    [switch]$Log,

    [Parameter(ParameterSetName = 'Monitor')]
    [Alias('l')]
    [string]$LogPath = '',

    [Parameter(ParameterSetName = 'Monitor')]
    [switch]$NoColor,

    [Parameter(ParameterSetName = 'Monitor')]
    [Alias('q')]
    [switch]$Quiet,

    [Parameter(ParameterSetName = 'Monitor')]
    [int[]]$Thresholds = @(30, 80, 150),

    [Parameter(ParameterSetName = 'Monitor')]
    [int]$PacketSize = 32,

    [Parameter(ParameterSetName = 'Monitor')]
    [int]$Ttl = 128,

    [Parameter(ParameterSetName = 'Monitor')]
    [switch]$DontFragment,

    [Parameter(ParameterSetName = 'Monitor')]
    [switch]$AsciiOnly,

    [Parameter(ParameterSetName = 'Monitor')]
    [switch]$IPv4,

    [Parameter(ParameterSetName = 'Monitor')]
    [switch]$IPv6,

    [Parameter(ParameterSetName = 'Help')]
    [Alias('h')]
    [switch]$Help,

    [Parameter(ParameterSetName = 'Version')]
    [Alias('ver')]
    [switch]$Version
)

begin {
    $ErrorActionPreference = 'Stop'

    # Dot-source modular components
    $srcDir = Join-Path -Path $PSScriptRoot -ChildPath 'src'
    . (Join-Path -Path $srcDir -ChildPath 'Configuration.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'ErrorClassifier.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'Statistics.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'Logger.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'PingEngine.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'Renderer.ps1')

    $collectedTargets = [System.Collections.Generic.List[string]]::new()
}

process {
    if ($null -ne $Target) {
        foreach ($item in $Target) {
            $collectedTargets.Add($item)
        }
    }
}

end {
    if ($Version) {
        Write-Host "PrettyPing for Windows v$(Get-PrettyPingVersion) (PowerShell $($PSVersionTable.PSVersion))"
        exit 0
    }

    if ($Help -or $collectedTargets.Count -eq 0) {
        $ver = Get-PrettyPingVersion
        @"
PrettyPing for Windows v$ver — Real-time ICMP monitor for PowerShell 7+

USAGE:
  pping <target[,target2,...]> [options]

OPTIONS:
  -Target <string[]>     One or more hostnames/IPs (supports comma-separated lists & pipeline)
  -Interval, -i <ms>     Probe interval per target in ms (default: 1000, range: 100-60000)
  -Timeout,  -w <ms>     Per-probe ICMP timeout in ms (default: 2000, range: 100-30000)
  -Count,    -n <int>    Number of probes per target (default: 0 = continuous)
  -Continuous            Force continuous monitoring (overrides -Count)
  -Log                   Write timestamped error events to logs/network-errors-YYYY-MM-DD.log
  -LogPath,  -l <path>   Custom log directory or file path (implicitly enables logging)
  -NoColor               Disable ANSI colors
  -Quiet,    -q          Suppress live per-ping output (show final summary only)
  -Thresholds <a,b,c>    Latency color thresholds in ms (default: 30,80,150)
  -PacketSize <bytes>    ICMP payload size in bytes (default: 32, range: 0-65500)
  -Ttl <int>             IP Time-To-Live / hop limit (default: 128, range: 1-255)
  -DontFragment          Set IP Don't Fragment flag (useful for MTU diagnostics)
  -AsciiOnly             Use ASCII characters instead of Unicode block sparklines
  -IPv4 / -IPv6          Force IPv4 or IPv6 address family
  -Help,     -h          Show this help message
  -Version,  -ver        Show version information

EXAMPLES:
  pping 8.8.8.8
  pping 192.168.1.1,8.8.8.8,1.1.1.1 -Log
  pping google.com -Interval 500 -Timeout 1500 -Count 100
  pping 1.1.1.1 -Thresholds 20,60,120 -LogPath C:\NetLogs

INTERACTIVE KEYS:
  Ctrl+C  Stop cleanly and display final statistics
  R       Reset live statistics (does not erase log file)
  C       Clear live event window
"@ | Write-Host
        if ($Help) { exit 0 } else { exit 1 }
    }

    $normalizedTargets = Get-NormalizedTargets -RawTargets $collectedTargets.ToArray()
    if ($normalizedTargets.Count -eq 0) {
        Write-Error 'No valid destination targets specified.'
        exit 1
    }

    try {
        $config = New-PrettyPingConfig `
            -Targets $normalizedTargets `
            -Interval $Interval `
            -Timeout $Timeout `
            -Count $Count `
            -Continuous ([bool]$Continuous) `
            -EnableLog ([bool]$Log) `
            -LogPath $LogPath `
            -NoColor ([bool]$NoColor) `
            -Quiet ([bool]$Quiet) `
            -Thresholds $Thresholds `
            -PacketSize $PacketSize `
            -Ttl $Ttl `
            -DontFragment ([bool]$DontFragment) `
            -AsciiOnly ([bool]$AsciiOnly) `
            -ForceIPv4 ([bool]$IPv4) `
            -ForceIPv6 ([bool]$IPv6)
    }
    catch {
        Write-Error "Invalid configuration: $($_.Exception.Message)"
        exit 1
    }

    $prevConsoleOutEnc = $null
    $prevPowerShellOutEnc = $OutputEncoding
    $logger = $null
    $states = @()
    $ui = $null
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $sessionStart = Get-Date
    $stopReason = 'Completed'
    $exitCode = 0

    try {
        # Ensure UTF-8 handling for Unicode sparklines & log files
        try {
            $prevConsoleOutEnc = [Console]::OutputEncoding
            $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
            [Console]::OutputEncoding = $utf8NoBom
            $OutputEncoding = $utf8NoBom
        }
        catch {}

        if ($config.EnableLog) {
            $logger = New-ErrorLogger -Config $config -StartTime $sessionStart
        }

        $stateList = [System.Collections.Generic.List[object]]::new()
        foreach ($t in $config.Targets) {
            $stateList.Add((New-TargetState -Target $t -Config $config))
        }
        $states = $stateList.ToArray()

        $ui = New-UiContext -Config $config -States $states
        Initialize-TerminalUi -Ui $ui -Config $config

        $lastRenderMs = -1000
        $renderIntervalMs = 200
        $stopRequested = $false

        # Initial frame so UI appears instantly before first ping completes
        Render-TerminalFrame -Ui $ui -Config $config -States $states -Duration $stopwatch.Elapsed -Logger $logger
        $lastRenderMs = $stopwatch.ElapsedMilliseconds

        while (-not $stopRequested) {
            $nowMs = $stopwatch.ElapsedMilliseconds
            $needsRender = $false

            # 1. Poll interactive keyboard shortcuts & Ctrl+C
            if (-not [Console]::IsInputRedirected) {
                try {
                    while ([Console]::KeyAvailable) {
                        $keyInfo = [Console]::ReadKey($true)
                        if ((($keyInfo.Modifiers -band [ConsoleModifiers]::Control) -ne 0) -and ($keyInfo.Key -eq [ConsoleKey]::C)) {
                            $stopRequested = $true
                            $stopReason = 'Interrupted (Ctrl+C)'
                            break
                        }
                        if ($ui.UseTui) {
                            switch ($keyInfo.Key) {
                                ([ConsoleKey]::R) {
                                    foreach ($st in $states) { Reset-TargetStatistics -Stats $st.Stats }
                                    $ui.InfoBanner = 'Stats reset'
                                    $needsRender = $true
                                }
                                ([ConsoleKey]::C) {
                                    $ui.EventLog.Clear()
                                    $ui.InfoBanner = 'Log cleared'
                                    $needsRender = $true
                                }
                                ([ConsoleKey]::Q) {
                                    $stopRequested = $true
                                    $stopReason = 'Quit (Q)'
                                }
                            }
                        }
                    }
                }
                catch [System.InvalidOperationException] {
                    # Host does not support KeyAvailable
                }
            }

            if ($stopRequested) { break }

            # 2. Launch due async DNS/Ping probes & harvest completed ones
            $activeTasks = [System.Collections.Generic.List[System.Threading.Tasks.Task]]::new()
            $allDone = $true

            foreach ($st in $states) {
                if (-not $st.Completed) {
                    $allDone = $false
                }

                # Harvest completed task
                if ($null -ne $st.ActiveTask -and $st.ActiveTask.IsCompleted) {
                    $res = Complete-TargetProbe -State $st -Config $config -NowTicksMs $nowMs
                    if ($null -ne $res) {
                        Update-TargetStatistics -Stats $st.Stats -Result $res

                        if (-not $res.Classification.IsSuccess -and $null -ne $logger) {
                            Write-ErrorLogEntry -Logger $logger -Result $res `
                                -ConsecutiveFailures $st.Stats.ConsecutiveFailures `
                                -OutageDuration $st.Stats.CurrentOutageDuration
                        }

                        if (-not $config.Quiet) {
                            $line = Format-PingEventLine -Result $res -Config $config -TargetColWidth $ui.TargetColWidth
                            if ($ui.UseTui) {
                                Add-UiEventLine -Ui $ui -Line $line
                                $ui.InfoBanner = ''
                                $needsRender = $true
                            }
                            else {
                                [Console]::WriteLine($line)
                            }
                        }
                    }
                }

                # Start next due probe
                if (-not $st.Completed -and $null -eq $st.ActiveTask -and -not $st.AddressMismatch) {
                    Start-TargetProbeAsync -State $st -Config $config -NowTicksMs $nowMs
                }
                elseif ($st.AddressMismatch) {
                    $family = if ($config.ForceIPv4) { 'IPv4' } else { 'IPv6' }
                    $mismatchCls = New-PingClassification -IsSuccess $false -ErrorType "ADDRESS FAMILY MISMATCH ($family)" `
                        -ShortLabel 'AF MISMATCH' -Category 'NetworkError' -Source 'Config' -StatusCode -1 `
                        -Diagnostic "Target '$($st.Target)' does not match requested $family address family"
                    $mismatchRes = [PSCustomObject]@{
                        Timestamp      = Get-Date
                        Target         = $st.Target
                        ResolvedIp     = $st.ResolvedIp.ToString()
                        Sequence       = 1
                        LatencyMs      = $null
                        Ttl            = $null
                        Classification = $mismatchCls
                    }
                    Update-TargetStatistics -Stats $st.Stats -Result $mismatchRes
                    if ($null -ne $logger) {
                        Write-ErrorLogEntry -Logger $logger -Result $mismatchRes -ConsecutiveFailures 1
                    }
                    $st.Completed = $true
                    if (-not $config.Quiet) {
                        $line = Format-PingEventLine -Result $mismatchRes -Config $config -TargetColWidth $ui.TargetColWidth
                        if ($ui.UseTui) { Add-UiEventLine -Ui $ui -Line $line; $needsRender = $true } else { [Console]::WriteLine($line) }
                    }
                }

                if ($null -ne $st.ActiveTask) {
                    $activeTasks.Add($st.ActiveTask)
                }
            }

            # 3. Check resize & redraw UI without flicker
            if ($ui.UseTui) {
                $dims = Get-ConsoleDimensions
                if ($dims.Width -ne $ui.LastWidth -or $dims.Height -ne $ui.LastHeight) {
                    $needsRender = $true
                }
                if ($needsRender -or ($nowMs - $lastRenderMs) -ge $renderIntervalMs) {
                    Render-TerminalFrame -Ui $ui -Config $config -States $states -Duration $stopwatch.Elapsed -Logger $logger
                    $lastRenderMs = $nowMs
                }
            }

            if ($allDone -and $activeTasks.Count -eq 0) {
                $stopReason = 'Completed'
                break
            }

            # 4. Yield efficiently until any IOCP task finishes or 25ms elapses
            if ($activeTasks.Count -gt 0) {
                try {
                    $null = [System.Threading.Tasks.Task]::WaitAny($activeTasks.ToArray(), 25)
                }
                catch {
                    # Individual task exceptions are harvested in step 2
                }
            }
            else {
                Start-Sleep -Milliseconds 25
            }
        }
    }
    catch [System.Management.Automation.PipelineStoppedException] {
        $stopReason = 'Interrupted (Ctrl+C)'
    }
    catch {
        $stopReason = "Error: $($_.Exception.Message)"
        $exitCode = 1
        Write-Warning "PrettyPing stopped unexpectedly: $($_.Exception.Message)"
    }
    finally {
        $stopwatch.Stop()
        $endTime = Get-Date

        if ($null -ne $ui -and $ui.UseTui) {
            $ui.StatusText = 'STOPPED'
            try {
                Render-TerminalFrame -Ui $ui -Config $config -States $states -Duration $stopwatch.Elapsed -Logger $logger
            }
            catch {}
            Restore-TerminalUi -Ui $ui
        }

        if ($states.Count -gt 0) {
            Dispose-TargetStates -States $states
        }

        $statsList = @($states | ForEach-Object { $_.Stats })
        if ($null -ne $logger) {
            Close-ErrorLogger -Logger $logger -StatsList $statsList -EndTime $endTime -Duration $stopwatch.Elapsed -StopReason $stopReason
        }

        if ($states.Count -gt 0) {
            Write-FinalSummary -Config $config -States $states -Duration $stopwatch.Elapsed -StopReason $stopReason -Logger $logger
        }

        if ($null -ne $prevConsoleOutEnc) {
            try { [Console]::OutputEncoding = $prevConsoleOutEnc } catch {}
        }
        $OutputEncoding = $prevPowerShellOutEnc
    }

    exit $exitCode
}
