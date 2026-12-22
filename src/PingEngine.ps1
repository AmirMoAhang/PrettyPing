#Requires -Version 7.0

function New-TargetState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Target,

        [Parameter(Mandatory)]
        [object]$Config
    )

    $parsedIp = $null
    $isLiteral = [System.Net.IPAddress]::TryParse($Target, [ref]$parsedIp)
    $payload = [byte[]]::new($Config.PacketSize)
    if ($Config.PacketSize -gt 0) {
        # Deterministic ASCII fill matching standard ping payloads
        for ($i = 0; $i -lt $payload.Length; $i++) {
            $payload[$i] = [byte](97 + ($i % 23))
        }
    }

    $stats = New-TargetStatistics -Target $Target -HistoryCapacity 160
    if ($isLiteral) {
        $stats.ResolvedIp = $parsedIp.ToString()
    }

    return [PSCustomObject]@{
        Target            = $Target
        IsIpLiteral       = $isLiteral
        ResolvedIp        = $(if ($isLiteral) { $parsedIp } else { $null })
        AddressMismatch   = $false
        PingClient        = [System.Net.NetworkInformation.Ping]::new()
        PingOptions       = [System.Net.NetworkInformation.PingOptions]::new($Config.Ttl, $Config.DontFragment)
        Payload           = $payload
        Stats             = $stats
        NextDueTicksMs    = [long]0
        ActiveTask        = $null
        ActivePhase       = ''        # 'DNS' or 'Ping'
        ActiveSequence    = 0
        ActiveStartTime   = $null
        DnsFailStreak     = 0
        Completed         = $false
    }
}

function Select-PreferredAddress {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Net.IPAddress[]]$Addresses,

        [bool]$ForceIPv4 = $false,
        [bool]$ForceIPv6 = $false
    )

    if ($ForceIPv4) {
        return ($Addresses | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | Select-Object -First 1)
    }
    if ($ForceIPv6) {
        return ($Addresses | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6 } | Select-Object -First 1)
    }
    # Preserve OS address preference order; fallback to first available
    return ($Addresses | Select-Object -First 1)
}

function Start-TargetProbeAsync {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$State,

        [Parameter(Mandatory)]
        [object]$Config,

        [long]$NowTicksMs,

        [scriptblock]$DnsResolver = $null,

        [scriptblock]$PingSender = $null
    )

    if ($State.Completed -or $null -ne $State.ActiveTask) {
        return
    }
    if ($NowTicksMs -lt $State.NextDueTicksMs) {
        return
    }

    # Check if IP literal conflicts with -IPv4 / -IPv6 flag
    if ($State.IsIpLiteral) {
        $af = $State.ResolvedIp.AddressFamily
        if (($Config.ForceIPv4 -and $af -ne [System.Net.Sockets.AddressFamily]::InterNetwork) -or
            ($Config.ForceIPv6 -and $af -ne [System.Net.Sockets.AddressFamily]::InterNetworkV6)) {
            $State.AddressMismatch = $true
            return
        }
    }

    $needsDns = (-not $State.IsIpLiteral) -and (
        $null -eq $State.ResolvedIp -or
        ($State.Stats.ConsecutiveFailures -ge $Config.DnsReResolveAfterFailures -and $State.DnsFailStreak -eq 0)
    )

    $State.Stats.Sequence++
    $State.ActiveSequence = $State.Stats.Sequence
    $State.ActiveStartTime = Get-Date

    if ($needsDns) {
        $State.ActivePhase = 'DNS'
        try {
            if ($null -ne $DnsResolver) {
                $State.ActiveTask = & $DnsResolver $State.Target
            }
            else {
                $State.ActiveTask = [System.Net.Dns]::GetHostAddressesAsync($State.Target)
            }
        }
        catch {
            # Synchronous launch failure (e.g., invalid hostname syntax)
            $State.ActiveTask = [System.Threading.Tasks.Task]::FromException([System.Net.IPAddress[]], $_.Exception)
        }
        return
    }

    $State.ActivePhase = 'Ping'
    try {
        if ($null -ne $PingSender) {
            $State.ActiveTask = & $PingSender $State $Config
        }
        else {
            $State.ActiveTask = $State.PingClient.SendPingAsync(
                $State.ResolvedIp,
                $Config.TimeoutMs,
                $State.Payload,
                $State.PingOptions
            )
        }
    }
    catch {
        $State.ActiveTask = [System.Threading.Tasks.Task]::FromException([System.Net.NetworkInformation.PingReply], $_.Exception)
    }
}

function Complete-TargetProbe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$State,

        [Parameter(Mandatory)]
        [object]$Config,

        [long]$NowTicksMs
    )

    if ($null -eq $State.ActiveTask -or -not $State.ActiveTask.IsCompleted) {
        return $null
    }

    $task = $State.ActiveTask
    $phase = $State.ActivePhase
    $seq = $State.ActiveSequence
    $timestamp = Get-Date

    $State.ActiveTask = $null
    $State.ActivePhase = ''

    $result = $null

    if ($phase -eq 'DNS') {
        if ($task.IsFaulted) {
            # Observe exception to prevent UnobservedTaskException
            $ex = $task.Exception
            $State.ResolvedIp = $null
            $State.DnsFailStreak++
            $cls = Resolve-PingExceptionClassification -Exception $ex -Phase 'DNS'
            $result = [PSCustomObject]@{
                Timestamp      = $timestamp
                Target         = $State.Target
                ResolvedIp     = ''
                Sequence       = $seq
                LatencyMs      = $null
                Ttl            = $null
                Classification = $cls
            }
            $State.NextDueTicksMs = $NowTicksMs + $Config.DnsRetryMs
        }
        elseif ($task.IsCanceled) {
            $State.DnsFailStreak++
            $cls = New-PingClassification -IsSuccess $false -ErrorType 'DNS RESOLUTION FAILURE (TIMEOUT)' -ShortLabel 'DNS TIMEOUT' `
                -Category 'DnsFailure' -Source 'DNS' -StatusCode -1 -Diagnostic 'DNS task canceled or timed out'
            $result = [PSCustomObject]@{
                Timestamp      = $timestamp
                Target         = $State.Target
                ResolvedIp     = ''
                Sequence       = $seq
                LatencyMs      = $null
                Ttl            = $null
                Classification = $cls
            }
            $State.NextDueTicksMs = $NowTicksMs + $Config.DnsRetryMs
        }
        else {
            $addresses = $task.Result
            $chosen = if ($null -ne $addresses -and $addresses.Count -gt 0) {
                Select-PreferredAddress -Addresses $addresses -ForceIPv4 $Config.ForceIPv4 -ForceIPv6 $Config.ForceIPv6
            }
            else {
                $null
            }

            if ($null -eq $chosen) {
                $State.ResolvedIp = $null
                $State.DnsFailStreak++
                $familyNote = if ($Config.ForceIPv4) { 'IPv4' } elseif ($Config.ForceIPv6) { 'IPv6' } else { 'any' }
                $cls = New-PingClassification -IsSuccess $false -ErrorType 'DNS RESOLUTION FAILURE (NO MATCHING RECORD)' -ShortLabel 'DNS NO REC' `
                    -Category 'DnsFailure' -Source 'DNS' -StatusCode 11004 -Diagnostic "No $familyNote DNS record returned for '$($State.Target)'"
                $result = [PSCustomObject]@{
                    Timestamp      = $timestamp
                    Target         = $State.Target
                    ResolvedIp     = ''
                    Sequence       = $seq
                    LatencyMs      = $null
                    Ttl            = $null
                    Classification = $cls
                }
                $State.NextDueTicksMs = $NowTicksMs + $Config.DnsRetryMs
            }
            else {
                # DNS succeeded; schedule immediate ping on the same sequence number (do not count DNS lookup as a failed packet)
                $State.ResolvedIp = $chosen
                $State.Stats.ResolvedIp = $chosen.ToString()
                $State.DnsFailStreak = 0
                $State.Stats.Sequence--
                $State.NextDueTicksMs = $NowTicksMs
                return $null
            }
        }
    }
    elseif ($phase -eq 'Ping') {
        $resolvedIpStr = if ($null -ne $State.ResolvedIp) { $State.ResolvedIp.ToString() } else { '' }
        $af = if ($null -ne $State.ResolvedIp) { $State.ResolvedIp.AddressFamily } else { [System.Net.Sockets.AddressFamily]::InterNetwork }

        if ($task.IsFaulted) {
            $ex = $task.Exception
            $cls = Resolve-PingExceptionClassification -Exception $ex -Phase 'Ping'
            $result = [PSCustomObject]@{
                Timestamp      = $timestamp
                Target         = $State.Target
                ResolvedIp     = $resolvedIpStr
                Sequence       = $seq
                LatencyMs      = $null
                Ttl            = $null
                Classification = $cls
            }
        }
        elseif ($task.IsCanceled) {
            $cls = New-PingClassification -IsSuccess $false -ErrorType 'REQUEST TIMED OUT' -ShortLabel 'TIMEOUT' `
                -Category 'Timeout' -Source 'Ping' -StatusCode 11010 -Diagnostic 'Ping task canceled'
            $result = [PSCustomObject]@{
                Timestamp      = $timestamp
                Target         = $State.Target
                ResolvedIp     = $resolvedIpStr
                Sequence       = $seq
                LatencyMs      = $null
                Ttl            = $null
                Classification = $cls
            }
        }
        else {
            $reply = $task.Result
            $statusCode = [int]$reply.Status
            $responderStr = ''
            if ($null -ne $reply.Address) {
                if (-not $reply.Address.Equals([System.Net.IPAddress]::Any) -and -not $reply.Address.Equals([System.Net.IPAddress]::IPv6Any)) {
                    $responderStr = $reply.Address.ToString()
                }
            }

            $cls = Resolve-PingReplyClassification -StatusCode $statusCode -ResponderAddress $responderStr `
                -TargetAddress $resolvedIpStr -AddressFamily $af

            $latency = $null
            $ttl = $null
            if ($cls.IsSuccess) {
                $latency = [double]$reply.RoundtripTime
                if ($null -ne $reply.Options) {
                    $ttl = [int]$reply.Options.Ttl
                }
            }

            $result = [PSCustomObject]@{
                Timestamp      = $timestamp
                Target         = $State.Target
                ResolvedIp     = $resolvedIpStr
                Sequence       = $seq
                LatencyMs      = $latency
                Ttl            = $ttl
                Classification = $cls
            }
        }

        # Schedule next ping relative to start time for steady cadence (without piling up after long timeouts)
        $elapsedSinceSend = if ($null -ne $State.ActiveStartTime) {
            [long](($timestamp - $State.ActiveStartTime).TotalMilliseconds)
        }
        else {
            0
        }
        $remaining = $Config.IntervalMs - $elapsedSinceSend
        $State.NextDueTicksMs = $NowTicksMs + [Math]::Max(0, $remaining)

        # If a hostname is repeatedly failing, clear cached IP so next probe re-resolves DNS
        if (-not $State.IsIpLiteral -and $null -ne $result -and -not $result.Classification.IsSuccess) {
            if (($State.Stats.ConsecutiveFailures + 1) -ge $Config.DnsReResolveAfterFailures) {
                $State.ResolvedIp = $null
            }
        }
    }

    if ($null -ne $result -and $Config.Count -gt 0 -and ($State.Stats.Sent + 1) -ge $Config.Count) {
        $State.Completed = $true
    }

    return $result
}

function Dispose-TargetStates {
    [CmdletBinding()]
    param(
        [object[]]$States
    )

    foreach ($state in $States) {
        if ($null -eq $state -or $null -eq $state.PingClient) { continue }
        try {
            if ($null -ne $state.ActiveTask -and -not $state.ActiveTask.IsCompleted -and $state.ActivePhase -eq 'Ping') {
                $state.PingClient.SendAsyncCancel()
                $null = $state.ActiveTask.Wait(150)
            }
        }
        catch {
            # Ignore cancellation/disposal race errors during clean shutdown
        }
        finally {
            try { $state.PingClient.Dispose() } catch {}
        }
    }
}
