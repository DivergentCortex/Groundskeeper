function Test-KeeperDriveSurface {
    <#
    .SYNOPSIS
        Reads from byte zero to the reported end of a physical disk. Stops at the first failed range.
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
        Streams sequential reads from a validated physical device and records incomplete ranges.
    .PARAMETER Path
        Whole disk path.
    .OUTPUTS
        DriveTest record with byte counts and the first failed range.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $record = [pscustomobject]@{
        RecordType = 'DriveTest'; TestMode = 'SurfaceScan'; Path = $Path
        Status = 'NotRun'; Success = $false; Reason = 'InvalidSurfaceTarget'
        SizeBytes = [long]0; BytesRead = [long]0; BytesWritten = [long]0
        FailedRangeStart = $null; FailedRangeBytes = $null; DurationMilliseconds = [long]0
    }
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $stream = $null
    $next = 1
    try {
        $target = Get-KeeperSurfaceTarget -Path $Path
        if (-not $target.Success) {
            return $record
        }
        $record.SizeBytes = $target.SizeBytes
        $record.Reason = 'SurfaceOpenFailed'
        Write-Log "Reading $Path from byte zero through $($target.SizeBytes) bytes" -Severity Info
        try {
            Write-Log "Attempting OpenReadOnlyDisk on '$Path'" -Severity Verbose
            $stream = [System.IO.FileStream]::new($target.Path, [System.IO.FileMode]::Open,
                        [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite, 4096, [System.IO.FileOptions]::SequentialScan)
            Write-Log "OpenReadOnlyDisk completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "OpenReadOnlyDisk failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $record
        }
        $record.Status = 'Failed'
        $record.Reason = 'SurfaceReadFailed'
        $buffer = [byte[]]::new(1MB)
        try {
            Write-Log "Starting sequential disk read on '$Path'" -Severity Verbose
            while ($record.BytesRead -lt $record.SizeBytes) {
                $count = [int][math]::Min([long]$buffer.Length, [long]($record.SizeBytes - $record.BytesRead))
                $record.FailedRangeStart = $record.BytesRead
                $record.FailedRangeBytes = $count
                $read = $stream.Read($buffer, 0, $count)
                if ($read -eq 0) {
                    $record.Reason = 'UnexpectedEndOfDevice'
                    Write-Log "Disk '$Path' ended at $($record.BytesRead) of $($record.SizeBytes) bytes" -Severity Warning
                    return $record
                }
                $record.BytesRead += $read
                if ($clock.Elapsed.TotalSeconds -ge $next) {
                    $next = $clock.Elapsed.TotalSeconds + 1
                    $eta = [math]::Min([int]::MaxValue, $clock.Elapsed.TotalSeconds * ($record.SizeBytes - $record.BytesRead) / $record.BytesRead)
                    Write-Progress -SecondsRemaining ([int]$eta) -Id 5 -Activity "Surface scan of $Path" -Status "$($record.BytesRead) of $($record.SizeBytes) bytes read" -PercentComplete ([int](100.0 * $record.BytesRead / $record.SizeBytes))
                }
            }
            Write-Log "Read $($record.BytesRead) bytes from '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "Disk read failed for '$Path' at byte $($record.BytesRead): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $record
        }
        $record.FailedRangeStart = $record.FailedRangeBytes = $null
        $record.Reason = 'DeviceChanged'
        $after = Get-KeeperSurfaceTarget -Path $Path
        if (-not $after.Success -or $after.SizeBytes -ne $record.SizeBytes) {
            Write-Log "Cannot confirm original disk size at '$Path' after scan" -Severity Warning
            return $record
        }
        $record.Status = 'Passed'
        $record.Success = $true
        $record.Reason = $null
    }
    finally {
        if ($null -ne $stream) {
            try {
                Write-Log "Attempting CloseDisk on '$Path'" -Severity Verbose
                $stream.Dispose()
                Write-Log "CloseDisk completed on '$Path'" -Severity Verbose
            }
            catch {
                Write-Log "CloseDisk failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                $record.Status = 'Failed'
                $record.Success = $false
                $record.Reason = 'SurfaceCloseFailed'
            }
        }
        $record.DurationMilliseconds = $clock.ElapsedMilliseconds
        Write-Progress -Id 5 -Activity 'Surface scan' -Completed
    }
    return $record
}
