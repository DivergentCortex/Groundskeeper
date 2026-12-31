function Read-KeeperDriveTestFile {
    <#
    .SYNOPSIS
        Reads a drive test file back and returns its SHA-256 digest.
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
        A normal read after a write is usually answered from memory. Direct asks the system to
        go to the drive instead: dd with iflag=direct on Linux and an unbuffered file handle on
        Windows. Some filesystems refuse direct reads. That is reported as DirectReadUnsupported
        and is kept apart from a read error, because only the first is safe to retry normally.
    .PARAMETER Path
        File written by this test.
    .PARAMETER SizeBytes
        Expected length, a whole number of MiB.
    .PARAMETER Direct
        Bypass the system's file cache.
    .OUTPUTS
        Success, Reason, BytesRead and Hash.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][long]$SizeBytes,
        [switch]$Direct
    )

    $result = [pscustomobject]@{ Success = $false; Reason = 'ReadbackFailed'; BytesRead = 0L; Hash = $null }
    if ($Direct -and -not ($IsLinux -or $IsWindows)) {
        $result.Reason = 'DirectReadUnsupported'
        Write-Log "This platform has no direct read for '$Path'" -Severity Verbose
        return $result
    }
    $kind = if ($Direct) { 'direct' } else { 'normal' }
    $blockSize = 1MB
    $alignment = 4096
    $process = $null
    try {
        Write-Log "Opening '$Path' for a $kind read" -Severity Verbose
        if ($Direct -and $IsLinux) {
            $start = [System.Diagnostics.ProcessStartInfo]::new('/usr/bin/dd')
            $start.UseShellExecute = $false
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            $start.Environment['LC_ALL'] = 'C'
            foreach ($argument in "if=$Path", 'bs=1M', 'iflag=direct', 'status=none') {
                $start.ArgumentList.Add($argument)
            }
            $process = [System.Diagnostics.Process]::Start($start)
            $stream = $process.StandardOutput.BaseStream
        }
        else {
            # FILE_FLAG_NO_BUFFERING has no name in FileOptions
            $option = if ($Direct) { [System.IO.FileOptions]0x20000000 } else { [System.IO.FileOptions]::SequentialScan }
            $stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read, 1, $option)
        }
        Write-Log "Opened '$Path' for a $kind read" -Severity Verbose
    }
    catch {
        if ($Direct) {
            $result.Reason = 'DirectReadUnsupported'
        }
        Write-Log "Opening '$Path' for a $kind read failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }

    $activity = 'Reading drive test file back'
    $hash = [System.Security.Cryptography.SHA256]::Create()
    # unbuffered Windows reads need memory that starts on a sector boundary
    $buffer = [byte[]]::new($blockSize + $alignment)
    $pin = [System.Runtime.InteropServices.GCHandle]::Alloc($buffer, [System.Runtime.InteropServices.GCHandleType]::Pinned)
    $offset = [int](($alignment - ($pin.AddrOfPinnedObject().ToInt64() % $alignment)) % $alignment)
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $nextUpdate = 1
    try {
        Write-Log "Reading $SizeBytes bytes back from '$Path' with a $kind read" -Severity Verbose
        while (($read = $stream.Read($buffer, $offset, $blockSize)) -gt 0) {
            $null = $hash.TransformBlock($buffer, $offset, $read, $buffer, $offset)
            $result.BytesRead += $read
            if ($clock.Elapsed.TotalSeconds -ge $nextUpdate) {
                $nextUpdate = $clock.Elapsed.TotalSeconds + 1
                $percent = [math]::Min(100, 100 * $result.BytesRead / $SizeBytes)
                $eta = [math]::Max(0, $clock.Elapsed.TotalSeconds * ($SizeBytes - $result.BytesRead) / $result.BytesRead)
                Write-Progress -Id 4 -Activity $activity -Status "$([math]::Floor($result.BytesRead / 1MB)) of $($SizeBytes / 1MB) MiB read" -PercentComplete $percent -SecondsRemaining ([int]$eta)
            }
        }
        if ($process) {
            $detail = $process.StandardError.ReadToEnd().Trim()
            $process.WaitForExit()
            if ($process.ExitCode -ne 0) {
                if ($result.BytesRead -eq 0 -and $detail -match 'Invalid argument|not supported') {
                    $result.Reason = 'DirectReadUnsupported'
                }
                Write-Log "Direct read of '$Path' stopped after $($result.BytesRead) bytes ($($result.Reason)), exit=$($process.ExitCode): $detail" -Severity Warning
                return $result
            }
        }
        $null = $hash.TransformFinalBlock([byte[]]::new(0), 0, 0)
        $result.Hash = [System.BitConverter]::ToString($hash.Hash).Replace('-', '')
        $result.Success = $true
        $result.Reason = $null
        Write-Log "Read $($result.BytesRead) bytes back from '$Path' with a $kind read" -Severity Verbose
    }
    catch {
        # invalid parameter and not supported are refusals, anything else is a read error
        if ($Direct -and $result.BytesRead -eq 0 -and $_.Exception.GetBaseException().HResult -in -2147024809, -2147024846) {
            $result.Reason = 'DirectReadUnsupported'
        }
        Write-Log "Reading '$Path' back failed after $($result.BytesRead) bytes ($($result.Reason)): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        $stream.Dispose()
        if ($process) {
            $process.Dispose()
        }
        $pin.Free()
        $hash.Dispose()
        Write-Progress -Id 4 -Activity $activity -Completed
    }
    return $result
}
