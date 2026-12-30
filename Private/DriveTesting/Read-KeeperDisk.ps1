function Read-KeeperDisk {
    <#
    .SYNOPSIS
        Reads a whole disk with the current account and stops at the first error.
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
        Opens the disk for reading only. A refusal is reported as SurfaceAccessDenied so the
        caller can ask for administrator access.
    .PARAMETER Path
        Validated disk path.
    .PARAMETER SizeBytes
        Bytes to read.
    .OUTPUTS
        Success, Reason, Message and BytesRead.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][long]$SizeBytes
    )

    $result = [pscustomobject]@{ Success = $false; Reason = 'SurfaceOpenFailed'; Message = $null; BytesRead = 0L }
    try {
        Write-Log "Opening '$Path' for reading" -Severity Verbose
        $stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite, 4096, [System.IO.FileOptions]::SequentialScan)
        Write-Log "Opened '$Path' for reading" -Severity Verbose
    }
    catch {
        if (Test-KeeperAccessDenied -ErrorRecord $_) {
            $result.Reason = 'SurfaceAccessDenied'
        }
        Write-Log "Opening '$Path' failed ($($result.Reason)): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }

    $result.Reason = 'SurfaceReadFailed'
    $activity = "Surface scan of $Path"
    $buffer = [byte[]]::new(1MB)
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $nextUpdate = 1
    try {
        Write-Log "Reading $SizeBytes bytes from '$Path'" -Severity Verbose
        while ($result.BytesRead -lt $SizeBytes) {
            $read = $stream.Read($buffer, 0, [int][math]::Min([long]$buffer.Length, $SizeBytes - $result.BytesRead))
            if ($read -eq 0) {
                $result.Reason = 'UnexpectedEndOfDevice'
                $result.Message = "$Path ended after $($result.BytesRead) of $SizeBytes bytes."
                Write-Log "'$Path' ended at $($result.BytesRead) of $SizeBytes bytes" -Severity Warning
                return $result
            }
            $result.BytesRead += $read
            if ($clock.Elapsed.TotalSeconds -ge $nextUpdate) {
                $nextUpdate = $clock.Elapsed.TotalSeconds + 1
                $eta = [math]::Min([int]::MaxValue, $clock.Elapsed.TotalSeconds * ($SizeBytes - $result.BytesRead) / $result.BytesRead)
                $status = '{0:N1} of {1:N1} GiB read' -f ($result.BytesRead / 1GB), ($SizeBytes / 1GB)
                Write-Progress -Id 5 -Activity $activity -Status $status -PercentComplete (100.0 * $result.BytesRead / $SizeBytes) -SecondsRemaining ([int]$eta)
            }
        }
        $result.Success = $true
        $result.Reason = $null
        Write-Log "Read $($result.BytesRead) bytes from '$Path'" -Severity Verbose
    }
    catch {
        $result.Message = "Reading $Path failed after $($result.BytesRead) of $SizeBytes bytes. $($_.Exception.GetBaseException().Message)"
        Write-Log "Reading '$Path' failed at byte $($result.BytesRead): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        $stream.Dispose()
        Write-Progress -Id 5 -Activity $activity -Completed
    }
    return $result
}
