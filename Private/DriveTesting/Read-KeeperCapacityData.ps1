function Read-KeeperCapacityData {
    <#
    .SYNOPSIS
        Reads the capacity test files back and compares every block with what was written.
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
        Runs after the drive was ejected and reconnected, so the data cannot come from memory.
        A block that differs is counted and the check continues, because the first bad offset
        and the number of bad blocks show how much of the drive is real.
    .PARAMETER Run
        State of this capacity test after a complete write. Byte counts, mismatches and Reason
        on Record are updated in place.
    .OUTPUTS
        None. Record.Reason is empty only when every written block matched.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run)

    $record = $Run.Record
    $root = $record.Path
    $activity = "Capacity test of $root"
    $buffer = [byte[]]::new($Run.BlockSize)
    $hash = [System.Security.Cryptography.SHA256]::Create()
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $nextUpdate = 1
    $index = 0
    $record.Reason = 'CapacityReadFailed'
    Write-Log "Checking $($record.SizeBytes) capacity test bytes at '$root'" -Severity Info
    foreach ($file in $Run.File) {
        $path = $file.Path
        $current = Get-KeeperCapacityTarget -Path $root
        if (-not $current.Success -or $current.Identity -cne $Run.Target.Identity) {
            $record.Reason = 'VolumeChanged'
            Write-Log "Capacity check at '$root' stopped after $($record.BytesRead) bytes because the drive changed" -Severity Warning
            return
        }
        try {
            Write-Log "Inspecting capacity file '$path'" -Severity Verbose
            $info = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            Write-Log "Inspected capacity file '$path', bytes=$($info.Length)" -Severity Verbose
        }
        catch {
            $record.Reason = 'TestFileChanged'
            Write-Log "Inspecting capacity file '$path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return
        }
        if ($info.Length -ne $file.Length -or ($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or
            ($IsLinux -and $info.UnixStat.ItemType -ne 'File')) {
            $record.Reason = 'TestFileChanged'
            Write-Log "Capacity file '$path' is linked or has the wrong length, expected $($file.Length) bytes" -Severity Warning
            return
        }
        try {
            Write-Log "Opening capacity file '$path'" -Severity Verbose
            $stream = [System.IO.File]::OpenRead($path)
            Write-Log "Opened capacity file '$path'" -Severity Verbose
        }
        catch {
            Write-Log "Opening capacity file '$path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return
        }

        try {
            Write-Log "Comparing $($file.Length) bytes of '$path'" -Severity Verbose
            for ($offset = 0L; $offset -lt $file.Length; $offset += $buffer.Length) {
                $filled = 0
                do {
                    $read = $stream.Read($buffer, $filled, $buffer.Length - $filled)
                    $filled += $read
                } while ($read -gt 0 -and $filled -lt $buffer.Length)
                if ($filled -lt $buffer.Length) {
                    Write-Log "Capacity file '$path' ended early after $($record.BytesRead) total bytes" -Severity Warning
                    return
                }
                if ([Convert]::ToBase64String($hash.ComputeHash($buffer)) -ceq $Run.Digest[$index]) {
                    $record.VerifiedBytes += $buffer.Length
                }
                else {
                    if ($null -eq $record.FirstMismatchOffset) {
                        $record.FirstMismatchOffset = $record.BytesRead
                    }
                    $record.MismatchedBlocks++
                    $record.SuspectedFalseCapacity = $true
                }
                $record.BytesRead += $buffer.Length
                $index++
                if ($clock.Elapsed.TotalSeconds -ge $nextUpdate) {
                    $nextUpdate = $clock.Elapsed.TotalSeconds + 1
                    $eta = [math]::Min([int]::MaxValue, $clock.Elapsed.TotalSeconds * ($record.SizeBytes - $record.BytesRead) / $record.BytesRead)
                    $status = 'Checking {0:N1} of {1:N1} GiB' -f ($record.BytesRead / 1GB), ($record.SizeBytes / 1GB)
                    Write-Progress -Id 6 -Activity $activity -Status $status -PercentComplete (50 + 50.0 * $record.BytesRead / $record.SizeBytes) -SecondsRemaining ([int]$eta)
                }
            }
            Write-Log "Compared $($file.Length) bytes of '$path'" -Severity Verbose
        }
        catch {
            Write-Log "Reading capacity file '$path' failed after $($record.BytesRead) total bytes: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return
        }
        finally {
            $stream.Dispose()
        }
    }
    $hash.Dispose()
    if ($record.VerifiedBytes -ne $record.SizeBytes) {
        $record.Reason = 'CapacityMismatchOrMediaFailure'
        Write-Log "Capacity mismatch at '$root', first offset=$($record.FirstMismatchOffset), bad blocks=$($record.MismatchedBlocks), verified bytes=$($record.VerifiedBytes)" -Severity Warning
        return
    }
    $record.Reason = $null
    Write-Log "All $($record.VerifiedBytes) capacity test bytes matched at '$root'" -Severity Success
}
