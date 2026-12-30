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
        $record.SizeBytes = $target.SizeBytes
        $record.Reason = 'SurfaceOpenFailed'
        Write-Log "Reading $Path from byte zero through $($target.SizeBytes) bytes" -Severity Info
        $stream = [System.IO.FileStream]::new($target.Path, [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite, 4096, [System.IO.FileOptions]::SequentialScan)
        $record.Status = 'Failed'
        $record.Reason = 'SurfaceReadFailed'
        $buffer = [byte[]]::new(1MB)
        while ($record.BytesRead -lt $record.SizeBytes) {
            $count = [int][math]::Min([long]$buffer.Length, [long]($record.SizeBytes - $record.BytesRead))
            $record.FailedRangeStart = $record.BytesRead
            $record.FailedRangeBytes = $count
            $read = $stream.Read($buffer, 0, $count)
            if ($read -eq 0) {
                $record.Reason = 'UnexpectedEndOfDevice'
                throw 'Device ended before its reported size'
            }
            $record.BytesRead += $read
            if ($clock.Elapsed.TotalSeconds -ge $next) {
                $next = $clock.Elapsed.TotalSeconds + 1
                Write-Progress -Id 5 -Activity "Surface scan of $Path" -Status "$($record.BytesRead) of $($record.SizeBytes) bytes read" -PercentComplete ([int](100.0 * $record.BytesRead / $record.SizeBytes))
            }
        }
        $record.FailedRangeStart = $record.FailedRangeBytes = $null
        $record.Reason = 'DeviceChanged'
        $after = Get-KeeperSurfaceTarget -Path $Path
        if ($after.SizeBytes -ne $record.SizeBytes) {
            throw 'Device size changed during scan' 
        }
        $record.Status = 'Passed'
        $record.Success = $true
        $record.Reason = $null
    }
    catch {
        Write-Log "Surface scan stopped for '$Path' at byte $($record.BytesRead): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        if ($null -ne $stream) {
            $stream.Dispose() 
        }
        $record.DurationMilliseconds = $clock.ElapsedMilliseconds
        Write-Progress -Id 5 -Activity 'Surface scan' -Completed
    }
    return $record
}
    }
    catch {
        Write-Log "Surface scan stopped for '$Path' at byte $($record.BytesRead): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        if ($null -ne $stream) { $stream.Dispose() }
        $record.DurationMilliseconds = $clock.ElapsedMilliseconds
        Write-Progress -Id 5 -Activity 'Surface scan' -Completed
    }
    return $record
}
