function Read-KeeperDiskStream {
    <#
    .SYNOPSIS
        Runs dd as a read-only disk reader and tracks its progress.
    .NOTES
        #  /====================================================================\
        #  |                                                                    |
        #  |   .---.     G R O U N D S K E E P E R                              |
        #  |   |___|                                                            |
        #  |     |       D I V E R G E N T   C O R T E X                        |
        #  |     |                                                              |
        #  |   .-^-.     Author     : Curtis Leggett                            |
        #  |   |   |     Copyright  : 2026 Divergent Cortex                     |
        #  |    \ /      License    : MIT                                       |
        #  |     V       Version    : See docs/CHANGELOG.md                     |
        #  |                                                                    |
        #  |====================================================================|
        #  |                                                                    |
        #  |         One man's preservation...                                  |
        #  |                       is another man's infestation.                |
        #  |                                                                    |
        #  \====================================================================/
    .DESCRIPTION
        Output always goes to the null device. The byte count comes from dd itself, so a
        scan passes only when dd reports every expected byte.
    .PARAMETER Path
        Validated disk path.
    .PARAMETER SizeBytes
        Bytes to read.
    .PARAMETER Launcher
        Program and leading arguments that start dd, such as sudo. Empty runs dd directly.
    .OUTPUTS
        Success, Reason, Message and BytesRead.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][long]$SizeBytes,
        [string[]]$Launcher = @()
    )

    $result = [pscustomobject]@{ Success = $false; Reason = 'ReaderNotStarted'; Message = $null; BytesRead = 0L }
    $command = @($Launcher) + @('/usr/bin/dd', "if=$Path", 'of=/dev/null', 'bs=1M', 'iflag=count_bytes', "count=$SizeBytes", 'status=progress')
    $activity = "Surface scan of $Path"
    $process = $null
    $clock = [Diagnostics.Stopwatch]::StartNew()
    try {
        Write-Log "Starting disk reader for '$Path', $SizeBytes bytes" -Severity Info
        $start = [Diagnostics.ProcessStartInfo]::new($command[0])
        $start.UseShellExecute = $false
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.Environment['LC_ALL'] = 'C'
        foreach ($argument in $command[1..($command.Count - 1)]) {
            $start.ArgumentList.Add($argument)
        }
        $process = [Diagnostics.Process]::Start($start)
        $process.StandardInput.Close()
        Write-Log "Started disk reader for '$Path', PID=$($process.Id)" -Severity Verbose
    }
    catch {
        $result.Message = "The disk reader for $Path could not start. Nothing was read."
        Write-Log "Starting disk reader for '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    $detail = $null
    try {
        Write-Log "Tracking disk reader for '$Path'" -Severity Verbose
        Write-Progress -Id 5 -Activity $activity -Status 'Starting' -PercentComplete 0
        while ($null -ne ($line = $process.StandardError.ReadLine())) {
            if ($line -match '^([0-9]+) bytes? ') {
                $result.BytesRead = [long]$Matches[1]
                if ($result.BytesRead -gt 0 -and $result.BytesRead -le $SizeBytes) {
                    $eta = $clock.Elapsed.TotalSeconds * ($SizeBytes - $result.BytesRead) / $result.BytesRead
                    $status = '{0:N1} of {1:N1} GiB read' -f ($result.BytesRead / 1GB), ($SizeBytes / 1GB)
                    Write-Progress -Id 5 -Activity $activity -Status $status -PercentComplete ([int](100.0 * $result.BytesRead / $SizeBytes)) -SecondsRemaining ([int][math]::Min([int]::MaxValue, $eta))
                }
            }
            elseif ($line -and $line -notmatch '^[0-9]+\+[0-9]+ records ') {
                $detail = $line.Trim()
                Write-Log "Disk reader for '$Path' said: $detail" -Severity Warning
            }
        }
        $process.WaitForExit()
        $code = $process.ExitCode
        if ($code -eq 0 -and $result.BytesRead -eq $SizeBytes) {
            $result.Success = $true
            $result.Reason = $null
            Write-Log "Read $SizeBytes bytes from '$Path'" -Severity Success
            return $result
        }
        if ($result.BytesRead -eq 0 -and $detail -match '^sudo') {
            $result.Reason = 'ElevationFailed'
            $result.Message = "sudo did not approve the read, so $Path was not read. This says nothing about the drive's condition."
        }
        elseif ($result.BytesRead -eq 0 -and $detail -match 'failed to open|denied|not permitted') {
            $result.Reason = 'SurfaceOpenFailed'
            $result.Message = "The system could not open $Path. Nothing was read. $detail"
        }
        elseif ($code -eq 0) {
            $result.Reason = 'UnexpectedEndOfDevice'
            $result.Message = "$Path ended after $($result.BytesRead) of $SizeBytes bytes."
        }
        elseif ($detail -match '^(/usr/bin/)?dd: ') {
            $result.Reason = 'SurfaceReadFailed'
            $result.Message = "Reading $Path failed after $($result.BytesRead) of $SizeBytes bytes. $detail"
        }
        else {
            $result.Reason = 'ReaderStopped'
            $result.Message = "The scan of $Path was stopped after $($result.BytesRead) of $SizeBytes bytes. The drive did not report a read error."
        }
        Write-Log "Disk reader stopped on '$Path' ($($result.Reason)), exit=$code, read=$($result.BytesRead) of $SizeBytes" -Severity Warning
    }
    catch {
        $result.Reason = 'ReaderStopped'
        $result.Message = "The scan of $Path was interrupted after $($result.BytesRead) of $SizeBytes bytes."
        Write-Log "Tracking disk reader for '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        # closing the pipe ends dd at its next progress line if this was interrupted
        $process.Dispose()
        Write-Progress -Id 5 -Activity $activity -Completed
    }
    return $result
}
