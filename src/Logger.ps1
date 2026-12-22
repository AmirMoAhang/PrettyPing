#Requires -Version 7.0

function Resolve-LogFilePath {
    [CmdletBinding()]
    param(
        [string]$LogPath,
        [datetime]$Timestamp = (Get-Date)
    )

    $dateStamp = $Timestamp.ToString('yyyy-MM-dd')
    $defaultFileName = "network-errors-$dateStamp.log"

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        return @{
            Path        = Join-Path -Path (Get-Location).Path -ChildPath (Join-Path -Path 'logs' -ChildPath $defaultFileName)
            IsDateNamed = $true
            BaseDir     = Join-Path -Path (Get-Location).Path -ChildPath 'logs'
            DateStamp   = $dateStamp
        }
    }

    $trimmed = $LogPath.Trim()
    $endsWithSep = $trimmed.EndsWith('\') -or $trimmed.EndsWith('/')
    $isExistingDir = Test-Path -LiteralPath $trimmed -PathType Container
    $hasExtension = [System.IO.Path]::HasExtension($trimmed)

    if ($endsWithSep -or $isExistingDir -or -not $hasExtension) {
        $fullDir = [System.IO.Path]::GetFullPath($trimmed)
        return @{
            Path        = Join-Path -Path $fullDir -ChildPath $defaultFileName
            IsDateNamed = $true
            BaseDir     = $fullDir
            DateStamp   = $dateStamp
        }
    }

    $fullFile = [System.IO.Path]::GetFullPath($trimmed)
    return @{
        Path        = $fullFile
        IsDateNamed = $false
        BaseDir     = [System.IO.Path]::GetDirectoryName($fullFile)
        DateStamp   = $dateStamp
    }
}

function New-ErrorLogger {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Config,

        [datetime]$StartTime = (Get-Date)
    )

    $resolved = Resolve-LogFilePath -LogPath $Config.LogPath -Timestamp $StartTime
    if (-not (Test-Path -LiteralPath $resolved.BaseDir)) {
        $null = New-Item -ItemType Directory -Path $resolved.BaseDir -Force
    }

    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    $writer = [System.IO.StreamWriter]::new($resolved.Path, $true, $utf8NoBom)
    $writer.AutoFlush = $true

    $sessionId = [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $logger = [PSCustomObject]@{
        SessionId   = $sessionId
        FilePath    = $resolved.Path
        BaseDir     = $resolved.BaseDir
        IsDateNamed = $resolved.IsDateNamed
        DateStamp   = $resolved.DateStamp
        Writer      = $writer
        ErrorCount  = 0
        IsClosed    = $false
        _Encoding   = $utf8NoBom
    }

    $header = @(
        ('================================================================================')
        ("SESSION START  [{0}]  ID={1}  PrettyPing v{2}" -f $StartTime.ToString('yyyy-MM-dd HH:mm:ss.fff'), $sessionId, $Config.Version)
        ("Targets: {0} | Interval: {1}ms | Timeout: {2}ms | Count: {3}" -f ($Config.Targets -join ', '), $Config.IntervalMs, $Config.TimeoutMs, $(if ($Config.Continuous) { 'Continuous' } else { $Config.Count }))
        ('--------------------------------------------------------------------------------')
    ) -join [Environment]::NewLine

    $logger.Writer.WriteLine($header)
    return $logger
}

function Write-ErrorLogEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Logger,

        [Parameter(Mandatory)]
        [object]$Result,

        [int]$ConsecutiveFailures = 0,

        [TimeSpan]$OutageDuration = [TimeSpan]::Zero
    )

    if ($Logger.IsClosed -or $Result.Classification.IsSuccess) {
        return
    }

    # Rotate seamlessly at midnight when using default date-named log files
    $entryDate = $Result.Timestamp.ToString('yyyy-MM-dd')
    if ($Logger.IsDateNamed -and $entryDate -ne $Logger.DateStamp) {
        $oldPath = $Logger.FilePath
        $newPath = Join-Path -Path $Logger.BaseDir -ChildPath "network-errors-$entryDate.log"
        $Logger.Writer.WriteLine("[{0}] SESSION {1} CONTINUING IN {2}" -f $Result.Timestamp.ToString('yyyy-MM-dd HH:mm:ss.fff'), $Logger.SessionId, $newPath)
        $Logger.Writer.Dispose()
        $newWriter = [System.IO.StreamWriter]::new($newPath, $true, $Logger._Encoding)
        $newWriter.AutoFlush = $true
        $Logger.Writer = $newWriter
        $Logger.FilePath = $newPath
        $Logger.DateStamp = $entryDate
        $Logger.Writer.WriteLine("[{0}] SESSION {1} CONTINUED FROM {2}" -f $Result.Timestamp.ToString('yyyy-MM-dd HH:mm:ss.fff'), $Logger.SessionId, $oldPath)
    }

    $cls = $Result.Classification
    $ts = $Result.Timestamp.ToString('yyyy-MM-dd HH:mm:ss.fff')
    $destDisplay = if (-not [string]::IsNullOrWhiteSpace($Result.ResolvedIp) -and $Result.ResolvedIp -ne $Result.Target) {
        "$($Result.Target) ($($Result.ResolvedIp))"
    }
    else {
        $Result.Target
    }

    $outageStr = if ($OutageDuration.TotalSeconds -ge 0.001) { " | Outage=$([Math]::Round($OutageDuration.TotalSeconds, 3))s" } else { '' }
    $diagStr = if ($cls.Diagnostic) { " | Detail=$($cls.Diagnostic)" } else { '' }

    $line = "[{0}] {1} | Target={2} | Seq={3} | ConsecFail={4}{5} | Source={6} | Code={7} | Session={8}{9}" -f `
        $ts, $cls.ErrorType, $destDisplay, $Result.Sequence, $ConsecutiveFailures, $outageStr, `
        $cls.Source, $cls.StatusCode, $Logger.SessionId, $diagStr

    $Logger.Writer.WriteLine($line)
    $Logger.ErrorCount++
}

function Close-ErrorLogger {
    [CmdletBinding()]
    param(
        [object]$Logger,
        [object[]]$StatsList,
        [datetime]$EndTime = (Get-Date),
        [TimeSpan]$Duration = [TimeSpan]::Zero,
        [string]$StopReason = 'Completed'
    )

    if ($null -eq $Logger -or $Logger.IsClosed) {
        return
    }

    try {
        $lines = [System.Collections.Generic.List[string]]::new()
        $lines.Add('--------------------------------------------------------------------------------')
        $lines.Add("SESSION END    [{0}]  ID={1}  Duration={2}  Reason={3}  ErrorsLogged={4}" -f `
            $EndTime.ToString('yyyy-MM-dd HH:mm:ss.fff'), $Logger.SessionId, (Format-Duration -Duration $Duration), $StopReason, $Logger.ErrorCount)

        if ($null -ne $StatsList) {
            foreach ($s in $StatsList) {
                $avg = if ($null -ne $s.AvgLatencyMs) { "$($s.AvgLatencyMs)ms" } else { 'n/a' }
                $min = if ($null -ne $s.MinLatencyMs) { "$($s.MinLatencyMs)ms" } else { 'n/a' }
                $max = if ($null -ne $s.MaxLatencyMs) { "$($s.MaxLatencyMs)ms" } else { 'n/a' }
                $jit = if ($null -ne $s.JitterMs) { "$($s.JitterMs)ms" } else { 'n/a' }
                $lines.Add("  SUMMARY $($s.Target): Sent=$($s.Sent) Recv=$($s.Received) Failed=$($s.Failed) Loss=$($s.PacketLossPercent)% Min=$min Avg=$avg Max=$max Jitter=$jit LongestOutage=$([Math]::Round($s.LongestOutageDuration.TotalSeconds, 3))s")
                foreach ($err in $s.ErrorBreakdown.Values) {
                    $lines.Add("    ERROR $($err.ErrorType): Count=$($err.Count) First=$($err.FirstOccurrence.ToString('yyyy-MM-dd HH:mm:ss.fff')) Last=$($err.LastOccurrence.ToString('yyyy-MM-dd HH:mm:ss.fff'))")
                }
            }
        }
        $lines.Add('================================================================================')
        $Logger.Writer.WriteLine(($lines -join [Environment]::NewLine))
        $Logger.Writer.Flush()
    }
    finally {
        $Logger.Writer.Dispose()
        $Logger.IsClosed = $true
    }
}
