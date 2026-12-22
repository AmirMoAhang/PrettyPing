#Requires -Version 7.0

function Get-ConsoleDimensions {
    [CmdletBinding()]
    param()

    try {
        if ([Console]::IsOutputRedirected) {
            return @{ Width = 120; Height = 30 }
        }
        return @{
            Width  = [Math]::Max(40, [Console]::WindowWidth)
            Height = [Math]::Max(12, [Console]::WindowHeight)
        }
    }
    catch {
        return @{ Width = 100; Height = 30 }
    }
}

function Get-VisibleLength {
    [CmdletBinding()]
    param(
        [string]$Text
    )
    if ([string]::IsNullOrEmpty($Text)) { return 0 }
    return ([regex]::Replace($Text, "`e\[[0-9;]*[A-Za-z]", '')).Length
}

function Format-FixedLine {
    [CmdletBinding()]
    param(
        [string]$Text,
        [int]$Width,
        [string]$ResetCode = ''
    )

    $maxLen = [Math]::Max(1, $Width - 1)
    $visible = Get-VisibleLength -Text $Text

    if ($visible -le $maxLen) {
        return $Text + (' ' * ($maxLen - $visible)) + $ResetCode
    }

    # Safely trim visible characters while preserving ANSI escape sequences
    $sb = [System.Text.StringBuilder]::new()
    $visCount = 0
    $i = 0
    while ($i -lt $Text.Length -and $visCount -lt $maxLen) {
        if ($Text[$i] -eq [char]27) {
            $m = [regex]::Match($Text.Substring($i), "^`e\[[0-9;]*[A-Za-z]")
            if ($m.Success) {
                $null = $sb.Append($m.Value)
                $i += $m.Length
                continue
            }
        }
        $null = $sb.Append($Text[$i])
        $visCount++
        $i++
    }
    return $sb.ToString() + $ResetCode
}

function Format-LatencyValue {
    [CmdletBinding()]
    param(
        $Value,
        [int]$Decimals = 0
    )

    if ($null -eq $Value) { return '---' }
    if ($Decimals -le 0) { return ('{0}ms' -f [int][Math]::Round([double]$Value)) }
    return ('{0}ms' -f ([Math]::Round([double]$Value, $Decimals)).ToString("F$Decimals"))
}

function Format-Sparkline {
    [CmdletBinding()]
    param(
        [object]$History,
        [int]$Width,
        [object]$Config
    )

    $p = $Config.Palette
    $t = $Config.Thresholds
    $blocksUnicode = @('▁', '▂', '▃', '▄', '▅', '▆', '▇', '█')
    $blocksAscii   = @('.', '_', '-', '=', '+', '*', '#', '^')
    $blocks = if ($Config.UseUnicode) { $blocksUnicode } else { $blocksAscii }
    $failTimeoutChar     = if ($Config.UseUnicode) { '·' } else { 't' }
    $failUnreachChar     = '!'
    $failOtherChar       = if ($Config.UseUnicode) { '×' } else { 'x' }
    $emptyChar           = if ($Config.UseUnicode) { '─' } else { '-' }

    if ($Width -lt 4) { return '' }

    $count = $History.Count
    $startIdx = [Math]::Max(0, $count - $Width)
    $sliceLen = $count - $startIdx
    $sb = [System.Text.StringBuilder]::new()

    if ($sliceLen -lt $Width) {
        $null = $sb.Append($p.Divider)
        $null = $sb.Append($emptyChar * ($Width - $sliceLen))
    }

    for ($i = $startIdx; $i -lt $count; $i++) {
        $sample = $History[$i]
        if ($sample.IsSuccess) {
            $rtt = [double]$sample.LatencyMs
            $colorName = Get-LatencyColorName -LatencyMs $rtt -Thresholds $t
            $colorCode = $p.$colorName
            # Scale 0..(t[2]*1.5) across 8 block heights
            $maxScale = [Math]::Max(10.0, [double]$t[2] * 1.5)
            $idx = [int][Math]::Floor(($rtt / $maxScale) * 7.0)
            $idx = [Math]::Max(0, [Math]::Min(7, $idx))
            $null = $sb.Append($colorCode + $blocks[$idx])
        }
        else {
            switch ($sample.Category) {
                'Timeout'     { $null = $sb.Append($p.Gray + $failTimeoutChar) }
                'Unreachable' { $null = $sb.Append($p.Magenta + $failUnreachChar) }
                default       { $null = $sb.Append($p.Red + $failOtherChar) }
            }
        }
    }
    $null = $sb.Append($p.Reset)
    return $sb.ToString()
}

function Format-PingEventLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Result,

        [Parameter(Mandatory)]
        [object]$Config,

        [int]$TargetColWidth = 18
    )

    $p = $Config.Palette
    $cls = $Result.Classification
    $tsStr = $Result.Timestamp.ToString('HH:mm:ss.fff')
    $destDisplay = $Result.Target
    if ($destDisplay.Length -gt $TargetColWidth) {
        $destDisplay = $destDisplay.Substring(0, $TargetColWidth - 1) + '~'
    }
    $destPadded = $destDisplay.PadRight($TargetColWidth)
    $seqPadded = ("seq=$($Result.Sequence)").PadRight(9)

    if ($cls.IsSuccess) {
        $latColorName = Get-LatencyColorName -LatencyMs $Result.LatencyMs -Thresholds $Config.Thresholds
        $latColor = $p.$latColorName
        $latStr = ("{0}ms" -f [int][Math]::Round($Result.LatencyMs)).PadRight(7)
        $ttlStr = if ($null -ne $Result.Ttl) { ("TTL=$($Result.Ttl)").PadRight(8) } else { 'TTL=--- ' }
        return "$($p.Gray)[$tsStr]$($p.Reset) $($p.White)$destPadded$($p.Reset) $($p.Gray)$seqPadded$($p.Reset) $latColor$latStr$($p.Reset) $($p.Cyan)$ttlStr$($p.Reset) $latColor$($cls.ErrorType)$($p.Reset)"
    }
    else {
        $errColorName = Get-CategoryColorName -Category $cls.Category
        $errColor = $p.$errColorName
        $fromNote = if (-not [string]::IsNullOrWhiteSpace($cls.ResponderAddress)) { " $($p.Gray)(from $($cls.ResponderAddress))$($p.Reset)" } else { '' }
        return "$($p.Gray)[$tsStr]$($p.Reset) $($p.White)$destPadded$($p.Reset) $($p.Gray)$seqPadded$($p.Reset) $($p.Gray)---    ---     $($p.Reset) $errColor$($cls.ErrorType)$($p.Reset)$fromNote"
    }
}

function New-UiContext {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Config,

        [Parameter(Mandatory)]
        [object[]]$States
    )

    $dims = Get-ConsoleDimensions
    $maxTargetLen = 15
    foreach ($st in $States) {
        if ($st.Target.Length -gt $maxTargetLen) {
            $maxTargetLen = $st.Target.Length
        }
    }
    $targetColWidth = [Math]::Min(28, [Math]::Max(15, $maxTargetLen + 1))

    return [PSCustomObject]@{
        UseTui           = (-not $Config.IsOutputRedirected) -and (-not $Config.Quiet)
        LastWidth        = $dims.Width
        LastHeight       = $dims.Height
        TargetColWidth   = $targetColWidth
        EventLog         = [System.Collections.Generic.List[string]]::new()
        MaxStoredEvents  = 500
        FrameInitialized = $false
        PreviousCursor   = $true
        PreviousTreatC   = $false
        HasTreatC        = $false
        StatusText       = 'RUNNING'
        InfoBanner       = ''
    }
}

function Initialize-TerminalUi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Ui,

        [Parameter(Mandatory)]
        [object]$Config
    )

    if (-not $Ui.UseTui) { return }

    try {
        $Ui.PreviousCursor = [Console]::CursorVisible
        [Console]::CursorVisible = $false
    }
    catch {}

    try {
        if (-not [Console]::IsInputRedirected) {
            $Ui.PreviousTreatC = [Console]::TreatControlCAsInput
            [Console]::TreatControlCAsInput = $true
            $Ui.HasTreatC = $true
        }
    }
    catch {}

    if (-not $Config.NoColor) {
        [Console]::Write("`e[2J`e[H")
    }
    else {
        try { [Console]::Clear() } catch {}
    }
    $Ui.FrameInitialized = $true
}

function Restore-TerminalUi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Ui
    )

    if ($Ui.HasTreatC) {
        try { [Console]::TreatControlCAsInput = $Ui.PreviousTreatC } catch {}
    }
    if ($Ui.UseTui) {
        try { [Console]::CursorVisible = $Ui.PreviousCursor } catch {}
    }
}

function Add-UiEventLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Ui,

        [Parameter(Mandatory)]
        [string]$Line
    )

    $Ui.EventLog.Add($Line)
    while ($Ui.EventLog.Count -gt $Ui.MaxStoredEvents) {
        $Ui.EventLog.RemoveAt(0)
    }
}

function Render-TerminalFrame {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Ui,

        [Parameter(Mandatory)]
        [object]$Config,

        [Parameter(Mandatory)]
        [object[]]$States,

        [Parameter(Mandatory)]
        [TimeSpan]$Duration,

        [object]$Logger = $null,

        [switch]$ForceClear
    )

    if (-not $Ui.UseTui) { return }

    $dims = Get-ConsoleDimensions
    $width = $dims.Width
    $height = $dims.Height
    $resized = ($width -ne $Ui.LastWidth) -or ($height -ne $Ui.LastHeight)

    if ($resized -or $ForceClear) {
        $Ui.LastWidth = $width
        $Ui.LastHeight = $height
        if (-not $Config.NoColor) {
            [Console]::Write("`e[2J`e[H")
        }
        else {
            try { [Console]::Clear() } catch {}
        }
    }

    $p = $Config.Palette
    $hRuleChar = if ($Config.UseUnicode) { '─' } else { '-' }
    $hRule = $p.Divider + ($hRuleChar * [Math]::Max(1, $width - 1)) + $p.Reset
    $now = Get-Date
    $durStr = Format-Duration -Duration $Duration

    $lines = [System.Collections.Generic.List[string]]::new()

    # --- Header Bar (1 row) ---
    $statusColor = switch ($Ui.StatusText) {
        'RUNNING' { $p.StatusOk }
        'STOPPED' { $p.StatusWarn }
        default   { $p.StatusErr }
    }
    $targetSummary = if ($States.Count -eq 1) { $States[0].Target } else { "$($States.Count) targets" }
    $headerText = "$($p.HeaderBg)$($p.Bold)$($p.White) PrettyPing v$($Config.Version)$($p.Reset)$($p.HeaderBg)  $($p.Gray)$($now.ToString('yyyy-MM-dd HH:mm:ss'))  $($p.White)Target: $($p.Cyan)$targetSummary$($p.Reset)$($p.HeaderBg)  $($p.White)Up: $($p.Highlight)$durStr$($p.Reset)$($p.HeaderBg)  $statusColor[$($Ui.StatusText)]$($p.Reset)$($p.HeaderBg)"
    $lines.Add((Format-FixedLine -Text $headerText -Width $width -ResetCode $p.Reset))

    # --- Table Header (1 row) ---
    $tw = [Math]::Min(20, [Math]::Max(12, $Ui.TargetColWidth))
    $colHdr = " {0} {1} {2} {3} {4} {5} {6} {7} {8} {9} {10} {11}" -f `
        'TARGET'.PadRight($tw), 'STATE'.PadRight(11), 'LAST'.PadRight(7), 'MIN'.PadRight(7), `
        'AVG'.PadRight(8), 'MAX'.PadRight(7), 'JIT'.PadRight(7), 'SENT'.PadLeft(5), `
        'RECV'.PadLeft(5), 'LOSS%'.PadLeft(6), 'FAIL'.PadLeft(4), 'LAST OK'
    $lines.Add((Format-FixedLine -Text "$($p.Bold)$($p.White)$colHdr$($p.Reset)" -Width $width -ResetCode $p.Reset))

    # Decide whether to show sparkline row beneath each target based on terminal height
    $neededWithSpark = 5 + ($States.Count * 2) + 4
    $showSparkRow = ($height -ge $neededWithSpark) -and ($width -ge 55)

    # --- Target Rows ---
    $errorSummaries = [System.Collections.Generic.List[string]]::new()

    foreach ($st in $States) {
        $s = $st.Stats
        $name = $s.Target
        if ($name.Length -gt $tw) { $name = $name.Substring(0, $tw - 1) + '~' }
        $namePad = $name.PadRight($tw)

        $stateText = 'WAIT'
        $stateColor = $p.Gray
        $lastColor = $p.Gray

        if ($null -ne $s.LastStatus) {
            if ($s.LastStatus.IsSuccess) {
                $stateText = 'OK'
                $stateColor = $p.Green
                $latColorName = Get-LatencyColorName -LatencyMs $s.LastLatencyMs -Thresholds $Config.Thresholds
                $lastColor = $p.$latColorName
            }
            else {
                $stateText = $s.LastStatus.ShortLabel
                if ($stateText.Length -gt 11) { $stateText = $stateText.Substring(0, 11) }
                $errColorName = Get-CategoryColorName -Category $s.LastStatus.Category
                $stateColor = $p.$errColorName
                $lastColor = $stateColor
            }
        }

        $lastVal = if ($null -ne $s.LastStatus -and -not $s.LastStatus.IsSuccess) {
            'FAIL'
        }
        else {
            Format-LatencyValue -Value $s.LastLatencyMs -Decimals 0
        }

        $minVal = Format-LatencyValue -Value $s.MinLatencyMs -Decimals 0
        $avgVal = Format-LatencyValue -Value $s.AvgLatencyMs -Decimals 1
        $maxVal = Format-LatencyValue -Value $s.MaxLatencyMs -Decimals 0
        $jitVal = Format-LatencyValue -Value $s.JitterMs -Decimals 1
        $lossColor = if ($s.PacketLossPercent -le 0) { $p.Green } elseif ($s.PacketLossPercent -lt 10) { $p.Yellow } else { $p.Red }
        $failColor = if ($s.ConsecutiveFailures -eq 0) { $p.Gray } elseif ($s.ConsecutiveFailures -lt 3) { $p.Yellow } else { $p.Red }
        $lastOkStr = if ($null -ne $s.LastSuccessTime) { $s.LastSuccessTime.ToString('HH:mm:ss') } else { 'never' }

        $row = " $($p.White)$namePad$($p.Reset) $stateColor$($stateText.PadRight(11))$($p.Reset) $lastColor$($lastVal.PadRight(7))$($p.Reset) $($p.Cyan)$($minVal.PadRight(7))$($p.Reset) $($p.White)$($avgVal.PadRight(8))$($p.Reset) $($p.Yellow)$($maxVal.PadRight(7))$($p.Reset) $($p.Cyan)$($jitVal.PadRight(7))$($p.Reset) $($p.White)$($s.Sent.ToString().PadLeft(5))$($p.Reset) $($p.Green)$($s.Received.ToString().PadLeft(5))$($p.Reset) $lossColor$(('{0:F1}%' -f $s.PacketLossPercent).PadLeft(6))$($p.Reset) $failColor$($s.ConsecutiveFailures.ToString().PadLeft(4))$($p.Reset) $($p.Gray)$lastOkStr$($p.Reset)"
        $lines.Add((Format-FixedLine -Text $row -Width $width -ResetCode $p.Reset))

        if ($showSparkRow) {
            $sparkPrefix = if (-not [string]::IsNullOrWhiteSpace($s.ResolvedIp) -and $s.ResolvedIp -ne $s.Target) {
                $s.ResolvedIp
            }
            else {
                $name
            }
            if ($sparkPrefix.Length -gt 15) { $sparkPrefix = $sparkPrefix.Substring(0, 14) + '~' }
            $prefixPad = "  $($sparkPrefix.PadRight(15)) ["
            $sparkWidth = [Math]::Max(8, $width - $prefixPad.Length - 4)
            $spark = Format-Sparkline -History $s.History -Width $sparkWidth -Config $Config
            $lines.Add((Format-FixedLine -Text "$($p.Gray)$prefixPad$($p.Reset)$spark$($p.Gray)]$($p.Reset)" -Width $width -ResetCode $p.Reset))
        }

        if ($s.ErrorBreakdown.Count -gt 0) {
            $topErr = $s.ErrorBreakdown.Values | Sort-Object -Property LastOccurrence -Descending | Select-Object -First 1
            $ec = $p.(Get-CategoryColorName -Category $topErr.Category)
            $outageNote = if ($s.ConsecutiveFailures -gt 0) { ", outage $([Math]::Round($s.CurrentOutageDuration.TotalSeconds, 1))s" } else { '' }
            $errorSummaries.Add("$($s.Target): $ec$($topErr.ErrorType)$($p.Reset)$($p.Gray) x$($topErr.Count) (last $($topErr.LastOccurrence.ToString('HH:mm:ss.fff'))$outageNote)$($p.Reset)")
        }
    }

    # --- Error Summary Bar (1 row) ---
    $lines.Add((Format-FixedLine -Text $hRule -Width $width -ResetCode $p.Reset))
    if ($errorSummaries.Count -gt 0) {
        $errLine = " $($p.Bold)$($p.White)Errors:$($p.Reset) " + ($errorSummaries -join " $($p.Divider)|$($p.Reset) ")
    }
    else {
        $errLine = " $($p.Green)No network errors recorded.$($p.Reset)"
    }
    if ($null -ne $Logger) {
        $logBadge = "  $($p.Gray)[Log: $($Logger.ErrorCount) err]$($p.Reset)"
        $errLine += $logBadge
    }
    $lines.Add((Format-FixedLine -Text $errLine -Width $width -ResetCode $p.Reset))

    # --- Live Output Header (1 row) ---
    $lines.Add((Format-FixedLine -Text $hRule -Width $width -ResetCode $p.Reset))

    # Calculate available rows for live ping log (leave 2 rows for footer rule + footer bar)
    $footerRows = 2
    $logRows = [Math]::Max(1, $height - $lines.Count - $footerRows)

    $evCount = $Ui.EventLog.Count
    $evStart = [Math]::Max(0, $evCount - $logRows)
    $drawnEvents = 0
    for ($i = $evStart; $i -lt $evCount; $i++) {
        $lines.Add((Format-FixedLine -Text (" " + $Ui.EventLog[$i]) -Width $width -ResetCode $p.Reset))
        $drawnEvents++
    }
    while ($drawnEvents -lt $logRows) {
        $lines.Add((Format-FixedLine -Text '' -Width $width -ResetCode $p.Reset))
        $drawnEvents++
    }

    # --- Footer Bar (2 rows) ---
    $lines.Add((Format-FixedLine -Text $hRule -Width $width -ResetCode $p.Reset))
    $t = $Config.Thresholds
    $info = if ($Ui.InfoBanner) { "  $($p.Yellow)$($Ui.InfoBanner)$($p.Reset)" } else { '' }
    $footer = " $($p.Bold)$($p.White)Ctrl+C$($p.Reset) $($p.Gray)Quit  |$($p.Reset) $($p.Bold)$($p.White)R$($p.Reset) $($p.Gray)Reset  |$($p.Reset) $($p.Bold)$($p.White)C$($p.Reset) $($p.Gray)Clear  |$($p.Reset) $($p.Green)<$($t[0])ms$($p.Reset) $($p.Cyan)<$($t[1])ms$($p.Reset) $($p.Yellow)<$($t[2])ms$($p.Reset) $($p.Red)>=$($t[2])ms$($p.Reset)  $($p.Gray)│$($p.Reset) $($p.Magenta)!$($p.Reset)$($p.Gray)=Unreach $($p.Gray)·=Timeout $($p.Red)×=Err$($p.Reset)$info"
    $lines.Add((Format-FixedLine -Text $footer -Width $width -ResetCode $p.Reset))

    # Write frame in one buffer to avoid flicker
    $sb = [System.Text.StringBuilder]::new()
    if (-not $Config.NoColor) {
        $null = $sb.Append("`e[H")
    }
    else {
        try { [Console]::SetCursorPosition(0, 0) } catch {}
    }

    $maxRows = [Math]::Min($height - 1, $lines.Count)
    for ($r = 0; $r -lt $maxRows; $r++) {
        $null = $sb.Append($lines[$r])
        if ($r -lt $maxRows - 1) {
            $null = $sb.Append("`r`n")
        }
    }
    [Console]::Write($sb.ToString())
}

function Write-FinalSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Config,

        [Parameter(Mandatory)]
        [object[]]$States,

        [Parameter(Mandatory)]
        [TimeSpan]$Duration,

        [string]$StopReason = 'Completed',

        [object]$Logger = $null
    )

    $p = $Config.Palette
    $ruleChar = if ($Config.UseUnicode) { '═' } else { '=' }
    $rule = $p.Divider + ($ruleChar * 78) + $p.Reset

    Write-Host ''
    Write-Host $rule
    Write-Host "$($p.Bold)$($p.White)PrettyPing v$($Config.Version) — Final Summary$($p.Reset)  $($p.Gray)Duration: $(Format-Duration -Duration $Duration)  |  Status: $StopReason$($p.Reset)"
    Write-Host $rule

    foreach ($st in $States) {
        $s = $st.Stats
        $targetLabel = if (-not [string]::IsNullOrWhiteSpace($s.ResolvedIp) -and $s.ResolvedIp -ne $s.Target) {
            "$($s.Target) ($($s.ResolvedIp))"
        }
        else {
            $s.Target
        }

        $lossColor = if ($s.PacketLossPercent -le 0) { $p.Green } elseif ($s.PacketLossPercent -lt 10) { $p.Yellow } else { $p.Red }
        $minStr = Format-LatencyValue -Value $s.MinLatencyMs -Decimals 0
        $avgStr = Format-LatencyValue -Value $s.AvgLatencyMs -Decimals 2
        $maxStr = Format-LatencyValue -Value $s.MaxLatencyMs -Decimals 0
        $jitStr = Format-LatencyValue -Value $s.JitterMs -Decimals 2
        $lastOk = if ($null -ne $s.LastSuccessTime) { $s.LastSuccessTime.ToString('yyyy-MM-dd HH:mm:ss.fff') } else { 'Never' }
        $longestOutage = if ($s.LongestOutageDuration.TotalMilliseconds -gt 0) {
            "{0:F3}s" -f $s.LongestOutageDuration.TotalSeconds
        }
        else {
            '0.000s'
        }

        Write-Host ""
        Write-Host "$($p.Bold)$($p.Cyan)Target: $targetLabel$($p.Reset)"
        Write-Host "  Packets : Sent=$($p.White)$($s.Sent)$($p.Reset)  Received=$($p.Green)$($s.Received)$($p.Reset)  Failed=$($p.Red)$($s.Failed)$($p.Reset)  Loss=$lossColor$($s.PacketLossPercent)%$($p.Reset)"
        Write-Host "  Latency : Min=$($p.Green)$minStr$($p.Reset)  Avg=$($p.White)$avgStr$($p.Reset)  Max=$($p.Yellow)$maxStr$($p.Reset)  Jitter=$($p.Cyan)$jitStr$($p.Reset)"
        Write-Host "  Status  : Last OK=$($p.Gray)$lastOk$($p.Reset)  Consecutive Fails=$($p.White)$($s.ConsecutiveFailures)$($p.Reset)  Longest Outage=$($p.Gray)$longestOutage$($p.Reset)"

        if ($s.ErrorBreakdown.Count -gt 0) {
            Write-Host "  $($p.Bold)$($p.White)Error Breakdown:$($p.Reset)"
            foreach ($err in ($s.ErrorBreakdown.Values | Sort-Object -Property Count -Descending)) {
                $ec = $p.(Get-CategoryColorName -Category $err.Category)
                $first = $err.FirstOccurrence.ToString('yyyy-MM-dd HH:mm:ss.fff')
                $last = $err.LastOccurrence.ToString('yyyy-MM-dd HH:mm:ss.fff')
                Write-Host "    $ec$($err.ErrorType)$($p.Reset)  Count=$($p.White)$($err.Count)$($p.Reset)  First=$($p.Gray)$first$($p.Reset)  Last=$($p.Gray)$last$($p.Reset)"
                if ($err.LastDiagnostic) {
                    Write-Host "      $($p.Gray)Detail: $($err.LastDiagnostic)$($p.Reset)"
                }
            }
        }
        else {
            Write-Host "  $($p.Green)Errors  : None recorded$($p.Reset)"
        }
    }

    if ($null -ne $Logger) {
        Write-Host ''
        Write-Host "$($p.Gray)Error log saved (append-only): $($p.White)$($Logger.FilePath)$($p.Reset) ($($Logger.ErrorCount) error events logged)"
    }
    Write-Host $rule
}
