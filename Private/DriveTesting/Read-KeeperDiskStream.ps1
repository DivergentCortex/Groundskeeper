function Read-KeeperDiskStream {
    <#
    .SYNOPSIS
        Reads one or more disks at the same time with dd and tracks their progress.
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
        Each disk gets its own reader and progress bar, and a failure on one does not stop the
        others. The byte count comes from dd itself, so a scan passes only when dd reports every
        expected byte.
    .PARAMETER Path
        Validated disk paths.
    .PARAMETER SizeBytes
        Bytes to read from each disk, in the order of Path.
    .PARAMETER Launcher
        Program and leading arguments that start dd, such as sudo. Empty runs dd directly.
    .OUTPUTS
        Success, Reason, Message, BytesRead and DurationMilliseconds for each disk, in the order of Path.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Path,
        [Parameter(Mandatory)][long[]]$SizeBytes,
        [string[]]$Launcher = @()
    )

    $firstProgressId = 5
    $readers = @(for ($n = 0; $n -lt $Path.Count; $n++) {
            Start-KeeperDiskReader -Path $Path[$n] -SizeBytes $SizeBytes[$n] -Launcher $Launcher
        })
    $active = [System.Collections.Generic.List[object]]@($readers | Where-Object { $_.Process })
    try {
        Write-Log "Tracking $($active.Count) disk reader(s)" -Severity Verbose
        while ($active.Count -gt 0) {
            # the short wait lets ctrl+c through
            $ready = [System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]@($active | ForEach-Object { $_.Line }), 500)
            if ($ready -lt 0) {
                continue
            }
            $reader = $active[$ready]
            $progress = @{ Id = $firstProgressId + [array]::IndexOf($readers, $reader); Activity = "Surface scan of $($reader.Path)" }
            $line = $reader.Line.GetAwaiter().GetResult()
            if ($null -eq $line) {
                Complete-KeeperDiskReader -Reader $reader
                $null = $active.Remove($reader)
                Write-Progress @progress -Completed
                if ($active.Count -gt 0) {
                    Write-Log "Finished reading $($reader.Path). Still reading $(@($active | ForEach-Object { $_.Path }) -join ', ')." -Severity Info -WriteBackToHost $true
                }
                continue
            }
            $reader.Line = $reader.Process.StandardError.ReadLineAsync()
            if ($line -match '^([0-9]+) bytes? ') {
                $read = $reader.Result.BytesRead = [long]$Matches[1]
                if ($read -gt 0 -and $read -le $reader.SizeBytes) {
                    $eta = $reader.Clock.Elapsed.TotalSeconds * ($reader.SizeBytes - $read) / $read
                    $status = '{0:N1} of {1:N1} GiB read' -f ($read / 1GB), ($reader.SizeBytes / 1GB)
                    Write-Progress @progress -Status $status -PercentComplete ([int](100.0 * $read / $reader.SizeBytes)) -SecondsRemaining ([int][math]::Min([int]::MaxValue, $eta))
                }
            }
            elseif ($line -and $line -notmatch '^[0-9]+\+[0-9]+ records ') {
                $reader.Detail = $line.Trim()
                Write-Log "Disk reader for '$($reader.Path)' said: $($reader.Detail)" -Severity Warning
            }
        }
        Write-Log "Finished $($readers.Count) disk reader(s)" -Severity Verbose
    }
    catch {
        foreach ($reader in $active) {
            $reader.Result.Reason = 'ReaderStopped'
            $reader.Result.Message = "The scan of $($reader.Path) was interrupted after $($reader.Result.BytesRead) of $($reader.SizeBytes) bytes."
        }
        Write-Log "Tracking disk readers failed with $($active.Count) still running: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        # closing the pipe ends dd at its next progress line if this was interrupted
        foreach ($reader in $readers | Where-Object { $_.Process }) {
            $reader.Process.Dispose()
        }
        foreach ($reader in $active) {
            Write-Progress -Id ($firstProgressId + [array]::IndexOf($readers, $reader)) -Activity "Surface scan of $($reader.Path)" -Completed
        }
    }
    return $readers.Result
}
