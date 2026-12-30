function Write-KeeperCapacityData {
    <#
    .SYNOPSIS
        Fills the planned part of a USB volume with files of random data.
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
        Checks the drive's identity, free space and contents again before every file. Each new
        file is added to Run.File as soon as it exists, so cleanup knows about it even when the
        write is interrupted.
    .PARAMETER Run
        State of this capacity test. File, Digest, Written and the byte counts on Record are
        updated in place.
    .OUTPUTS
        None. Run.Written is true only after every planned byte was written and flushed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run)

    $record = $Run.Record
    $root = $record.Path
    $activity = "Capacity test of $root"
    $buffer = [byte[]]::new($Run.BlockSize)
    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $hash = [System.Security.Cryptography.SHA256]::Create()
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $nextUpdate = 1
    $record.Status = 'Failed'
    $record.Reason = 'CapacityWriteFailed'
    Write-Log "Writing $($record.SizeBytes) capacity test bytes at '$root'" -Severity Info
    while ($record.BytesWritten -lt $record.SizeBytes) {
        $length = [math]::Min([long]$Run.FileSize, $record.SizeBytes - $record.BytesWritten)
        $current = Get-KeeperCapacityTarget -Path $root
        $content = Get-KeeperVolumeContent -Path $root
        if (-not $content.Success) {
            $record.Reason = $content.Reason
            $record.Message = $content.Message
            Write-Log "Capacity test at '$root' stopped after $($record.BytesWritten) bytes because its contents could not be checked ($($content.Reason))" -Severity Warning
            return
        }
        if (-not $current.Success -or $current.Identity -cne $Run.Target.Identity -or
            $current.FreeBytes -lt ($length + $Run.Reserve) -or $content.Entry.Count -ne $Run.File.Count) {
            $record.Reason = 'VolumeChanged'
            Write-Log "Capacity test at '$root' stopped after $($record.BytesWritten) bytes because the drive, its contents or its free space changed" -Severity Warning
            return
        }

        $path = Join-Path $root "$($record.TestFilePrefix)-$($Run.File.Count).bin"
        $file = [pscustomobject]@{ Path = $path; Length = $length; Prefix = $null; Complete = $false }
        try {
            Write-Log "Creating capacity file '$path'" -Severity Verbose
            # a one byte buffer leaves nothing to write when the file closes
            $stream = [System.IO.FileStream]::new($path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1)
            $Run.File.Add($file)
            Write-Log "Created capacity file '$path'" -Severity Verbose
        }
        catch {
            Write-Log "Creating capacity file '$path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return
        }

        try {
            Write-Log "Writing $length random bytes to '$path'" -Severity Verbose
            for ($offset = 0L; $offset -lt $length; $offset += $buffer.Length) {
                $random.GetBytes($buffer)
                if ($offset -eq 0) {
                    $file.Prefix = [Convert]::ToBase64String($buffer, 0, 32)
                }
                $Run.Digest.Add([Convert]::ToBase64String($hash.ComputeHash($buffer)))
                $stream.Write($buffer, 0, $buffer.Length)
                $record.BytesWritten += $buffer.Length
                if ($clock.Elapsed.TotalSeconds -ge $nextUpdate) {
                    $nextUpdate = $clock.Elapsed.TotalSeconds + 1
                    $eta = [math]::Min([int]::MaxValue, $clock.Elapsed.TotalSeconds * ($record.SizeBytes - $record.BytesWritten) / $record.BytesWritten)
                    $status = 'Writing {0:N1} of {1:N1} GiB' -f ($record.BytesWritten / 1GB), ($record.SizeBytes / 1GB)
                    Write-Progress -Id 6 -Activity $activity -Status $status -PercentComplete (50.0 * $record.BytesWritten / $record.SizeBytes) -SecondsRemaining ([int]$eta)
                }
            }
            $stream.Flush($true)
            $file.Complete = $true
            Write-Log "Wrote and flushed $length bytes to '$path'" -Severity Verbose
        }
        catch {
            Write-Log "Writing '$path' failed after $($record.BytesWritten) of $($record.SizeBytes) total bytes: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return
        }
        finally {
            $stream.Dispose()
        }
    }
    $random.Dispose()
    $hash.Dispose()
    Write-Progress -Id 6 -Activity $activity -Completed
    $Run.Written = $true
    Write-Log "Wrote and flushed $($record.BytesWritten) bytes in $($Run.File.Count) capacity file(s) at '$root'" -Severity Success
}
