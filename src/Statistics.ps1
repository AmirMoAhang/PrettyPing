#Requires -Version 7.0

function New-TargetStatistics {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Target,

        [int]$HistoryCapacity = 120
    )

    return [PSCustomObject]@{
        Target                = $Target
        ResolvedIp            = ''
        Sequence              = 0
        Sent                  = 0
        Received              = 0
        Failed                = 0
        PacketLossPercent     = 0.0
        LastLatencyMs         = $null
        LastTtl               = $null
        MinLatencyMs          = $null
        MaxLatencyMs          = $null
        AvgLatencyMs          = $null
        JitterMs              = $null
        _SumLatencyMs         = 0.0
        _PrevSuccessLatencyMs = $null
        _SumJitterDiffMs      = 0.0
        _JitterSamples        = 0
        ConsecutiveFailures   = 0
        CurrentOutageStart    = $null
        CurrentOutageDuration = [TimeSpan]::Zero
        LongestOutageDuration = [TimeSpan]::Zero
        LastSuccessTime       = $null
        LastFailureTime       = $null
        LastStatus            = $null
        LastDiagnostic        = ''
        ErrorBreakdown        = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        History               = [System.Collections.Generic.List[object]]::new()
        HistoryCapacity       = $HistoryCapacity
    }
}

function Reset-TargetStatistics {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Stats
    )

    $Stats.Sent = 0
    $Stats.Received = 0
    $Stats.Failed = 0
    $Stats.PacketLossPercent = 0.0
    $Stats.LastLatencyMs = $null
    $Stats.LastTtl = $null
    $Stats.MinLatencyMs = $null
    $Stats.MaxLatencyMs = $null
    $Stats.AvgLatencyMs = $null
    $Stats.JitterMs = $null
    $Stats._SumLatencyMs = 0.0
    $Stats._PrevSuccessLatencyMs = $null
    $Stats._SumJitterDiffMs = 0.0
    $Stats._JitterSamples = 0
    $Stats.ConsecutiveFailures = 0
    $Stats.CurrentOutageStart = $null
    $Stats.CurrentOutageDuration = [TimeSpan]::Zero
    $Stats.LongestOutageDuration = [TimeSpan]::Zero
    $Stats.LastSuccessTime = $null
    $Stats.LastFailureTime = $null
    $Stats.LastStatus = $null
    $Stats.LastDiagnostic = ''
    $Stats.ErrorBreakdown.Clear()
    $Stats.History.Clear()
}

function Update-TargetStatistics {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Stats,

        [Parameter(Mandatory)]
        [object]$Result
    )

    $Stats.Sent++
    $timestamp = $Result.Timestamp
    $classification = $Result.Classification
    $Stats.LastStatus = $classification
    $Stats.LastDiagnostic = $classification.Diagnostic

    if (-not [string]::IsNullOrWhiteSpace($Result.ResolvedIp)) {
        $Stats.ResolvedIp = $Result.ResolvedIp
    }

    if ($classification.IsSuccess) {
        $rtt = [double]$Result.LatencyMs
        $Stats.Received++
        $Stats.LastLatencyMs = $rtt
        $Stats.LastTtl = $Result.Ttl
        $Stats.LastSuccessTime = $timestamp

        if ($null -eq $Stats.MinLatencyMs -or $rtt -lt $Stats.MinLatencyMs) {
            $Stats.MinLatencyMs = $rtt
        }
        if ($null -eq $Stats.MaxLatencyMs -or $rtt -gt $Stats.MaxLatencyMs) {
            $Stats.MaxLatencyMs = $rtt
        }

        $Stats._SumLatencyMs += $rtt
        $Stats.AvgLatencyMs = [Math]::Round($Stats._SumLatencyMs / $Stats.Received, 2)

        # Jitter: mean absolute difference between consecutive successful RTT samples
        if ($null -ne $Stats._PrevSuccessLatencyMs) {
            $diff = [Math]::Abs($rtt - $Stats._PrevSuccessLatencyMs)
            $Stats._SumJitterDiffMs += $diff
            $Stats._JitterSamples++
            $Stats.JitterMs = [Math]::Round($Stats._SumJitterDiffMs / $Stats._JitterSamples, 2)
        }
        $Stats._PrevSuccessLatencyMs = $rtt

        # Finalize any active outage streak
        if ($null -ne $Stats.CurrentOutageStart) {
            $outage = $timestamp - $Stats.CurrentOutageStart
            if ($outage -gt $Stats.LongestOutageDuration) {
                $Stats.LongestOutageDuration = $outage
            }
            $Stats.CurrentOutageStart = $null
            $Stats.CurrentOutageDuration = [TimeSpan]::Zero
        }
        $Stats.ConsecutiveFailures = 0

        $Stats.History.Add([PSCustomObject]@{
            IsSuccess = $true
            LatencyMs = $rtt
            Category  = $classification.Category
            Status    = $classification.ErrorType
        })
    }
    else {
        $Stats.Failed++
        $Stats.LastFailureTime = $timestamp
        $Stats.ConsecutiveFailures++

        if ($null -eq $Stats.CurrentOutageStart) {
            $Stats.CurrentOutageStart = $timestamp
        }
        $Stats.CurrentOutageDuration = $timestamp - $Stats.CurrentOutageStart
        if ($Stats.CurrentOutageDuration -gt $Stats.LongestOutageDuration) {
            $Stats.LongestOutageDuration = $Stats.CurrentOutageDuration
        }

        $errKey = $classification.ErrorType
        if ($Stats.ErrorBreakdown.ContainsKey($errKey)) {
            $entry = $Stats.ErrorBreakdown[$errKey]
            $entry.Count++
            $entry.LastOccurrence = $timestamp
            $entry.LastDiagnostic = $classification.Diagnostic
            $entry.LastResponder = $classification.ResponderAddress
        }
        else {
            $Stats.ErrorBreakdown[$errKey] = [PSCustomObject]@{
                ErrorType       = $errKey
                Category        = $classification.Category
                Count           = 1
                FirstOccurrence = $timestamp
                LastOccurrence  = $timestamp
                LastDiagnostic  = $classification.Diagnostic
                LastResponder   = $classification.ResponderAddress
            }
        }

        $Stats.History.Add([PSCustomObject]@{
            IsSuccess = $false
            LatencyMs = $null
            Category  = $classification.Category
            Status    = $classification.ErrorType
        })
    }

    if ($Stats.Sent -gt 0) {
        $Stats.PacketLossPercent = [Math]::Round(($Stats.Failed / $Stats.Sent) * 100.0, 2)
    }

    while ($Stats.History.Count -gt $Stats.HistoryCapacity) {
        $Stats.History.RemoveAt(0)
    }
}

function Format-Duration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [TimeSpan]$Duration
    )

    if ($Duration.TotalDays -ge 1) {
        return ('{0}d {1:D2}:{2:D2}:{3:D2}' -f [int][Math]::Floor($Duration.TotalDays), $Duration.Hours, $Duration.Minutes, $Duration.Seconds)
    }
    return ('{0:D2}:{1:D2}:{2:D2}' -f $Duration.Hours, $Duration.Minutes, $Duration.Seconds)
}
