#Requires -Version 7.0
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    $projectRoot = Split-Path -Path $PSScriptRoot -Parent
    $srcDir = Join-Path -Path $projectRoot -ChildPath 'src'
    . (Join-Path -Path $srcDir -ChildPath 'Configuration.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'ErrorClassifier.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'Statistics.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'Logger.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'PingEngine.ps1')
    . (Join-Path -Path $srcDir -ChildPath 'Renderer.ps1')
}

Describe 'Configuration & Target Normalization' {
    It 'Splits, trims, and deduplicates comma-separated targets' {
        $result = Get-NormalizedTargets -RawTargets @('8.8.8.8, 1.1.1.1', '8.8.8.8', 'google.com')
        $result | Should -Be @('8.8.8.8', '1.1.1.1', 'google.com')
    }

    It 'Maps latency values strictly to Green, Cyan, Yellow, Red thresholds' {
        Get-LatencyColorName -LatencyMs 0   -Thresholds @(30, 80, 150) | Should -Be 'Green'
        Get-LatencyColorName -LatencyMs 29  -Thresholds @(30, 80, 150) | Should -Be 'Green'
        Get-LatencyColorName -LatencyMs 30  -Thresholds @(30, 80, 150) | Should -Be 'Cyan'
        Get-LatencyColorName -LatencyMs 79  -Thresholds @(30, 80, 150) | Should -Be 'Cyan'
        Get-LatencyColorName -LatencyMs 80  -Thresholds @(30, 80, 150) | Should -Be 'Yellow'
        Get-LatencyColorName -LatencyMs 150 -Thresholds @(30, 80, 150) | Should -Be 'Red'
    }

    It 'Rejects non-ascending thresholds and conflicting IPv4/IPv6 flags' {
        { New-PrettyPingConfig -Targets @('8.8.8.8') -Thresholds @(100, 50, 150) } | Should -Throw
        { New-PrettyPingConfig -Targets @('8.8.8.8') -ForceIPv4 $true -ForceIPv6 $true } | Should -Throw
    }

    It 'Respects -NoColor and disables ANSI escape codes' {
        $cfg = New-PrettyPingConfig -Targets @('8.8.8.8') -NoColor $true
        $cfg.ColorMode | Should -Be 'None'
        $cfg.Palette.Green | Should -Be ''
        $cfg.Palette.Reset | Should -Be ''
    }
}

Describe 'Error Classification (ICMP Reply & Socket/Win32 Exceptions)' {
    It 'Classifies IPStatus.Success (0) as OK' {
        $c = Resolve-PingReplyClassification -StatusCode 0
        $c.IsSuccess | Should -BeTrue
        $c.ErrorType | Should -Be 'OK'
        $c.Category | Should -Be 'Success'
    }

    It 'Classifies IPStatus.TimedOut (11010) as REQUEST TIMED OUT' {
        $c = Resolve-PingReplyClassification -StatusCode 11010
        $c.IsSuccess | Should -BeFalse
        $c.ErrorType | Should -Be 'REQUEST TIMED OUT'
        $c.Category | Should -Be 'Timeout'
    }

    It 'Classifies Destination Host Unreachable (11003) and captures router responder IP' {
        $c = Resolve-PingReplyClassification -StatusCode 11003 -ResponderAddress '192.168.1.1' -TargetAddress '192.168.1.250'
        $c.IsSuccess | Should -BeFalse
        $c.ErrorType | Should -Be 'DESTINATION HOST UNREACHABLE'
        $c.Category | Should -Be 'Unreachable'
        $c.ResponderAddress | Should -Be '192.168.1.1'
        $c.Diagnostic | Should -Match 'Responder=192\.168\.1\.1'
    }

    It 'Classifies Destination Network Unreachable (11002) separately from Host Unreachable' {
        $c = Resolve-PingReplyClassification -StatusCode 11002 -ResponderAddress '10.0.0.1' -TargetAddress '203.0.113.10'
        $c.IsSuccess | Should -BeFalse
        $c.ErrorType | Should -Be 'DESTINATION NETWORK UNREACHABLE'
        $c.Category | Should -Be 'Unreachable'
    }

    It 'Ignores empty/zero responder address 0.0.0.0 and ::' {
        (Resolve-PingReplyClassification -StatusCode 11003 -ResponderAddress '0.0.0.0').ResponderAddress | Should -Be ''
        (Resolve-PingReplyClassification -StatusCode 11003 -ResponderAddress '::').ResponderAddress | Should -Be ''
    }

    It 'Distinguishes IPv4 Protocol Unreachable vs IPv6 Prohibited on shared code 11004' {
        $v4 = Resolve-PingReplyClassification -StatusCode 11004 -AddressFamily ([System.Net.Sockets.AddressFamily]::InterNetwork)
        $v6 = Resolve-PingReplyClassification -StatusCode 11004 -AddressFamily ([System.Net.Sockets.AddressFamily]::InterNetworkV6)
        $v4.ErrorType | Should -Be 'DESTINATION PROTOCOL UNREACHABLE'
        $v6.ErrorType | Should -Be 'DESTINATION ADMINISTRATIVELY PROHIBITED'
    }

    It 'Classifies TTL Expired (11013) and IP_GENERAL_FAILURE (11050)' {
        (Resolve-PingReplyClassification -StatusCode 11013).ErrorType | Should -Be 'TTL EXPIRED IN TRANSIT'
        (Resolve-PingReplyClassification -StatusCode 11013).Category  | Should -Be 'TtlExpired'
        (Resolve-PingReplyClassification -StatusCode 11050).ErrorType | Should -Be 'GENERAL FAILURE'
        (Resolve-PingReplyClassification -StatusCode 11050).Category  | Should -Be 'NetworkError'
    }

    It 'Classifies DNS SocketException codes (11001-11004) WITHOUT colliding with ICMP unreachable' {
        $sockEx = [System.Net.Sockets.SocketException]::new(11002) # TryAgain (NOT Dest Network Unreachable!)
        $wrap = [System.Net.NetworkInformation.PingException]::new('Ping failed', $sockEx)
        $c = Resolve-PingExceptionClassification -Exception $wrap -Phase 'DNS'
        $c.Category | Should -Be 'DnsFailure'
        $c.ErrorType | Should -Match 'DNS RESOLUTION FAILURE'
    }

    It 'Classifies SocketError HostUnreachable (10065) and NetworkUnreachable (10051)' {
        $hEx = [System.Net.NetworkInformation.PingException]::new('fail', [System.Net.Sockets.SocketException]::new(10065))
        $nEx = [System.Net.NetworkInformation.PingException]::new('fail', [System.Net.Sockets.SocketException]::new(10051))
        (Resolve-PingExceptionClassification -Exception $hEx -Phase 'Ping').ErrorType | Should -Be 'DESTINATION HOST UNREACHABLE'
        (Resolve-PingExceptionClassification -Exception $nEx -Phase 'Ping').ErrorType | Should -Be 'DESTINATION NETWORK UNREACHABLE'
    }

    It 'Classifies Win32 ERROR_NETWORK_UNREACHABLE (1231) and ERROR_HOST_UNREACHABLE (1232)' {
        $wNet = [System.ComponentModel.Win32Exception]::new(1231)
        $wHost = [System.ComponentModel.Win32Exception]::new(1232)
        (Resolve-PingExceptionClassification -Exception $wNet -Phase 'Ping').ErrorType | Should -Be 'DESTINATION NETWORK UNREACHABLE'
        (Resolve-PingExceptionClassification -Exception $wHost -Phase 'Ping').ErrorType | Should -Be 'DESTINATION HOST UNREACHABLE'
    }
}

Describe 'Statistics, Jitter & Outage Tracking' {
    It 'Computes min, max, avg, jitter, loss%, zero-latency, and outage durations accurately' {
        $s = New-TargetStatistics -Target '8.8.8.8'
        $t0 = [datetime]'2026-12-22T20:45:00.000'
        $okCls = Resolve-PingReplyClassification -StatusCode 0
        $unreachCls = Resolve-PingReplyClassification -StatusCode 11003

        # 0ms (verifies 0 is never treated as falsy), 10ms, 20ms -> diffs = 10, 10 -> jitter = 10
        Update-TargetStatistics -Stats $s -Result ([PSCustomObject]@{ Timestamp = $t0;                 ResolvedIp = '8.8.8.8'; LatencyMs = 0;  Ttl = 64; Classification = $okCls })
        Update-TargetStatistics -Stats $s -Result ([PSCustomObject]@{ Timestamp = $t0.AddSeconds(1);   ResolvedIp = '8.8.8.8'; LatencyMs = 10; Ttl = 64; Classification = $okCls })
        Update-TargetStatistics -Stats $s -Result ([PSCustomObject]@{ Timestamp = $t0.AddSeconds(2);   ResolvedIp = '8.8.8.8'; LatencyMs = 20; Ttl = 64; Classification = $okCls })

        $s.MinLatencyMs | Should -Be 0
        $s.MaxLatencyMs | Should -Be 20
        $s.AvgLatencyMs | Should -Be 10
        $s.JitterMs | Should -Be 10

        # Simulate 2 consecutive host unreachable errors spanning 1s, then recovery
        Update-TargetStatistics -Stats $s -Result ([PSCustomObject]@{ Timestamp = $t0.AddSeconds(3);   ResolvedIp = '8.8.8.8'; LatencyMs = $null; Ttl = $null; Classification = $unreachCls })
        Update-TargetStatistics -Stats $s -Result ([PSCustomObject]@{ Timestamp = $t0.AddSeconds(4);   ResolvedIp = '8.8.8.8'; LatencyMs = $null; Ttl = $null; Classification = $unreachCls })
        $s.ConsecutiveFailures | Should -Be 2
        $s.CurrentOutageDuration.TotalSeconds | Should -Be 1
        $s.ErrorBreakdown['DESTINATION HOST UNREACHABLE'].Count | Should -Be 2
        $s.ErrorBreakdown['DESTINATION HOST UNREACHABLE'].FirstOccurrence | Should -Be $t0.AddSeconds(3)
        $s.ErrorBreakdown['DESTINATION HOST UNREACHABLE'].LastOccurrence  | Should -Be $t0.AddSeconds(4)

        # Recover at t+5s -> total outage 2s, streak reset
        Update-TargetStatistics -Stats $s -Result ([PSCustomObject]@{ Timestamp = $t0.AddSeconds(5);   ResolvedIp = '8.8.8.8'; LatencyMs = 12; Ttl = 64; Classification = $okCls })
        $s.ConsecutiveFailures | Should -Be 0
        $s.LongestOutageDuration.TotalSeconds | Should -Be 2
        $s.Sent | Should -Be 6
        $s.Received | Should -Be 4
        $s.Failed | Should -Be 2
        $s.PacketLossPercent | Should -Be 33.33
    }
}

Describe 'Concurrent Async Engine (Mocked DNS & Ping Providers)' {
    It 'Runs multiple targets without a failing target blocking a healthy target' {
        $cfg = New-PrettyPingConfig -Targets @('192.0.2.1', '198.51.100.1') -Interval 100 -Timeout 500 -Count 1 -NoColor $true
        $stSlow = New-TargetState -Target '192.0.2.1' -Config $cfg
        $stFast = New-TargetState -Target '198.51.100.1' -Config $cfg

        $tcsSlow = [System.Threading.Tasks.TaskCompletionSource[System.Net.NetworkInformation.PingReply]]::new()
        $fastFail = [System.Threading.Tasks.Task]::FromException[System.Net.NetworkInformation.PingReply](
            [System.Net.NetworkInformation.PingException]::new('fail', [System.Net.Sockets.SocketException]::new(10065))
        )

        Start-TargetProbeAsync -State $stSlow -Config $cfg -NowTicksMs 0 -PingSender { $tcsSlow.Task }
        Start-TargetProbeAsync -State $stFast -Config $cfg -NowTicksMs 0 -PingSender { $fastFail }

        # Fast target completes immediately even while slow target is still pending
        $stSlow.ActiveTask.IsCompleted | Should -BeFalse
        $stFast.ActiveTask.IsCompleted | Should -BeTrue

        $resFast = Complete-TargetProbe -State $stFast -Config $cfg -NowTicksMs 10
        $resFast | Should -Not -BeNullOrEmpty
        $resFast.Classification.ErrorType | Should -Be 'DESTINATION HOST UNREACHABLE'
        $stSlow.ActiveTask.IsCompleted | Should -BeFalse

        # Now cancel slow task to verify clean handling
        $tcsSlow.SetCanceled()
        $resSlow = Complete-TargetProbe -State $stSlow -Config $cfg -NowTicksMs 20
        $resSlow.Classification.ErrorType | Should -Be 'REQUEST TIMED OUT'

        Dispose-TargetStates -States @($stSlow, $stFast)
    }

    It 'Handles async DNS failure without crashing the engine' {
        $cfg = New-PrettyPingConfig -Targets @('nonexistent.invalid') -Interval 100 -Count 1 -NoColor $true
        $st = New-TargetState -Target 'nonexistent.invalid' -Config $cfg
        $dnsFailTask = [System.Threading.Tasks.Task]::FromException[System.Net.IPAddress[]](
            [System.Net.Sockets.SocketException]::new(11001)
        )

        Start-TargetProbeAsync -State $st -Config $cfg -NowTicksMs 0 -DnsResolver { $dnsFailTask }
        $res = Complete-TargetProbe -State $st -Config $cfg -NowTicksMs 5
        $res.Classification.Category | Should -Be 'DnsFailure'
        $res.Classification.ErrorType | Should -Be 'DNS RESOLUTION FAILURE'
        Dispose-TargetStates -States @($st)
    }
}

Describe 'Timestamped Append-Only Error Logging' {
    It 'Creates log file, logs millisecond timestamps, and appends across sessions without overwriting' {
        $logFile = Join-Path -Path $TestDrive -ChildPath 'network-errors-test.log'
        $cfg = New-PrettyPingConfig -Targets @('192.168.1.99') -LogPath $logFile -NoColor $true
        $ts = [datetime]'2026-12-22T20:45:14.128'

        # Session 1
        $logger1 = New-ErrorLogger -Config $cfg -StartTime $ts
        $res1 = [PSCustomObject]@{
            Timestamp      = $ts
            Target         = '192.168.1.99'
            ResolvedIp     = '192.168.1.99'
            Sequence       = 1
            Classification = (Resolve-PingReplyClassification -StatusCode 11003 -ResponderAddress '192.168.1.1')
        }
        Write-ErrorLogEntry -Logger $logger1 -Result $res1 -ConsecutiveFailures 1 -OutageDuration ([TimeSpan]::Zero)
        Close-ErrorLogger -Logger $logger1 -StatsList @() -EndTime $ts.AddSeconds(2) -Duration ([TimeSpan]::FromSeconds(2)) -StopReason 'Interrupted (Ctrl+C)'

        # Session 2 appends to same file
        $logger2 = New-ErrorLogger -Config $cfg -StartTime $ts.AddSeconds(10)
        $res2 = [PSCustomObject]@{
            Timestamp      = $ts.AddSeconds(11)
            Target         = '192.168.1.99'
            ResolvedIp     = '192.168.1.99'
            Sequence       = 1
            Classification = (Resolve-PingReplyClassification -StatusCode 11002)
        }
        Write-ErrorLogEntry -Logger $logger2 -Result $res2 -ConsecutiveFailures 1 -OutageDuration ([TimeSpan]::Zero)
        Close-ErrorLogger -Logger $logger2 -StatsList @() -EndTime $ts.AddSeconds(15) -Duration ([TimeSpan]::FromSeconds(5)) -StopReason 'Completed'

        $logFile | Should -Exist
        $content = Get-Content -LiteralPath $logFile -Raw
        $content | Should -Match '\[2026-12-22 20:45:14\.128\] DESTINATION HOST UNREACHABLE'
        $content | Should -Match '\[2026-12-22 20:45:25\.128\] DESTINATION NETWORK UNREACHABLE'
        $content | Should -Match 'Interrupted \(Ctrl\+C\)'
        ([regex]::Matches($content, 'SESSION START')).Count | Should -Be 2
    }
}

Describe 'Renderer & ANSI Utilities' {
    It 'Computes visible string length ignoring ANSI escapes' {
        $esc = [char]27
        $colored = "$esc[32mHello$esc[0m"
        Get-VisibleLength -Text $colored | Should -Be 5
    }

    It 'Formats live ping event lines with millisecond timestamps and status' {
        $cfg = New-PrettyPingConfig -Targets @('192.168.1.1') -NoColor $true
        $res = [PSCustomObject]@{
            Timestamp      = [datetime]'2026-12-22T20:45:12.125'
            Target         = '192.168.1.1'
            ResolvedIp     = '192.168.1.1'
            Sequence       = 4
            LatencyMs      = 12
            Ttl            = 64
            Classification = (Resolve-PingReplyClassification -StatusCode 0)
        }
        $line = Format-PingEventLine -Result $res -Config $cfg
        $line | Should -Match '\[20:45:12\.125\]'
        $line | Should -Match '192\.168\.1\.1'
        $line | Should -Match '12ms'
        $line | Should -Match 'TTL=64'
        $line | Should -Match 'OK'
    }
}
