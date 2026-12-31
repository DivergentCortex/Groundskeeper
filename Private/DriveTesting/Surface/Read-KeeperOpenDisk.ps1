function Read-KeeperOpenDisk {
    <#
    .SYNOPSIS
        Reads an opened disk from start to end and stops at the first error.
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
    .PARAMETER Stream
        Open stream from Open-KeeperDisk. It is disposed at the end.
    .PARAMETER Path
        Disk path for messages.
    .PARAMETER SizeBytes
        Bytes to read.
    .OUTPUTS
        Success, Reason, Message, BytesRead and DurationMilliseconds.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.IO.Stream]$Stream,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][long]$SizeBytes
    )

    $result = [pscustomobject]@{ Success = $false; Reason = 'SurfaceReadFailed'; Message = $null; BytesRead = 0L; DurationMilliseconds = 0L }
    $activity = "Surface scan of $Path"
    $buffer = [byte[]]::new(16MB)
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $nextUpdate = 1
    try {
        Write-Log "Reading $SizeBytes bytes from '$Path'" -Severity Verbose
        while ($result.BytesRead -lt $SizeBytes) {
            $read = $Stream.Read($buffer, 0, [int][math]::Min([long]$buffer.Length, $SizeBytes - $result.BytesRead))
            if ($read -eq 0) {
                break
            }
            $result.BytesRead += $read
            if ($clock.Elapsed.TotalSeconds -ge $nextUpdate) {
                $nextUpdate = $clock.Elapsed.TotalSeconds + 1
                $eta = [math]::Min([int]::MaxValue, $clock.Elapsed.TotalSeconds * ($SizeBytes - $result.BytesRead) / $result.BytesRead)
                $status = '{0:N1} of {1:N1} GiB read' -f ($result.BytesRead / 1GB), ($SizeBytes / 1GB)
                Write-Progress -Id 5 -Activity $activity -Status $status -PercentComplete (100.0 * $result.BytesRead / $SizeBytes) -SecondsRemaining ([int]$eta)
            }
        }
        Write-Log "Read $($result.BytesRead) of $SizeBytes bytes from '$Path'" -Severity Verbose
    }
    catch {
        $result.Message = "Reading $Path failed after $($result.BytesRead) of $SizeBytes bytes. $($_.Exception.GetBaseException().Message)"
        Write-Log "Reading '$Path' failed at byte $($result.BytesRead): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    finally {
        $Stream.Dispose()
        $result.DurationMilliseconds = $clock.ElapsedMilliseconds
        Write-Progress -Id 5 -Activity $activity -Completed
    }

    if ($result.BytesRead -lt $SizeBytes) {
        $result.Reason = 'UnexpectedEndOfDevice'
        $result.Message = "$Path ended after $($result.BytesRead) of $SizeBytes bytes."
        Write-Log "'$Path' ended at $($result.BytesRead) of $SizeBytes bytes" -Severity Warning
        return $result
    }
    $result.Success = $true
    $result.Reason = $null
    return $result
}
