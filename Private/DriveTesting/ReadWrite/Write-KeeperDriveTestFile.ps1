function Write-KeeperDriveTestFile {
    <#
    .SYNOPSIS
        Creates one new file, fills it with random data and flushes it to the drive.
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
        Never replaces an existing file. Progress is recorded on the File object as it happens,
        so the caller can still identify and remove the file when the write is interrupted.
    .PARAMETER File
        Path and SizeBytes describe the file to write. SizeBytes is a whole number of MiB.
        Created, Prefix, BytesWritten, Hash and Complete are filled in by this function.
    .OUTPUTS
        None. File.Complete is true only after every byte was written and flushed.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$File)

    $path = $File.Path
    try {
        Write-Log "Creating test file '$path'" -Severity Verbose
        # a one byte buffer leaves nothing to write when the file closes
        $stream = [System.IO.FileStream]::new($path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, 1, [System.IO.FileOptions]::SequentialScan)
        $File.Created = $true
        Write-Log "Created test file '$path'" -Severity Verbose
    }
    catch {
        Write-Log "Creating test file '$path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return
    }

    $activity = 'Writing drive test file'
    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $hash = [System.Security.Cryptography.SHA256]::Create()
    $buffer = [byte[]]::new(1MB)
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $nextUpdate = 1
    try {
        Write-Log "Writing $($File.SizeBytes) random bytes to '$path'" -Severity Verbose
        while ($File.BytesWritten -lt $File.SizeBytes) {
            $random.GetBytes($buffer)
            if (-not $File.Prefix) {
                $File.Prefix = [Convert]::ToBase64String($buffer, 0, 32)
            }
            $null = $hash.TransformBlock($buffer, 0, $buffer.Length, $buffer, 0)
            $stream.Write($buffer, 0, $buffer.Length)
            $File.BytesWritten += $buffer.Length
            if ($clock.Elapsed.TotalSeconds -ge $nextUpdate) {
                $nextUpdate = $clock.Elapsed.TotalSeconds + 1
                $eta = $clock.Elapsed.TotalSeconds * ($File.SizeBytes - $File.BytesWritten) / $File.BytesWritten
                Write-Progress -Id 4 -Activity $activity -Status "$($File.BytesWritten / 1MB) of $($File.SizeBytes / 1MB) MiB written" -PercentComplete (100 * $File.BytesWritten / $File.SizeBytes) -SecondsRemaining ([int]$eta)
            }
        }
        $stream.Flush($true)
        $null = $hash.TransformFinalBlock([byte[]]::new(0), 0, 0)
        $File.Hash = [System.BitConverter]::ToString($hash.Hash).Replace('-', '')
        $File.Complete = $true
        Write-Log "Wrote and flushed $($File.BytesWritten) bytes to '$path'" -Severity Verbose
    }
    catch {
        Write-Log "Writing '$path' failed after $($File.BytesWritten) of $($File.SizeBytes) bytes: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        $stream.Dispose()
        $random.Dispose()
        $hash.Dispose()
        Write-Progress -Id 4 -Activity $activity -Completed
    }
}
