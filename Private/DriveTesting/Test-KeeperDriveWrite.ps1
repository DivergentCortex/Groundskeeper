function Test-KeeperDriveWrite {
    <#
    .SYNOPSIS
        Writes a new bounded temporary file, verifies its contents, and removes it.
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
        Uses a newly created file in the selected directory. It never writes to a raw device or
        replaces an existing file. Pester runs are restricted to their TestDrive directory.
    .PARAMETER Path
        Existing directory on the drive to test.
    .PARAMETER SizeMB
        Size of the temporary file in mebibytes.
    .OUTPUTS
        One Groundskeeper.DriveTest record.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [ValidateRange(1, 1024)]
        [int]$SizeMB = 64
    )

    $bytesPerMegabyte = [long]1048576
    $bufferSize = 1048576
    $progressId = 4
    $progressIntervalSeconds = 1
    $freeSpaceReserve = [long]268435456
    $sizeBytes = [long]$SizeMB * $bytesPerMegabyte
    $record = [pscustomobject]@{
        RecordType           = 'DriveTest'
        TestMode             = 'WriteVerify'
        Path                 = $Path
        Status               = 'Failed'
        Success              = $false
        PassCount            = 1
        SizeBytes            = $sizeBytes
        BytesWritten         = [long]0
        BytesRead            = [long]0
        ExpectedHash         = $null
        ObservedHash         = $null
        Stable               = $false
        TemporaryFilePath    = $null
        TemporaryFileRemoved = $null
        DurationMilliseconds = [long]0
        Reason               = 'WriteTestFailed'
    }

    $fullPath = $null
    try {
        $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not [System.IO.Directory]::Exists($fullPath)) {
            $record.Reason = 'DirectoryNotFound'
            Write-Log "DriveWriteVerify refused '$fullPath': the target is not an existing directory" -Severity Warning
            return $record
        }
    }
    catch {
        $record.Reason = 'PathUnreadable'
        Write-Log "DriveWriteVerify could not resolve '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $record
    }

    $boundary = Test-KeeperTestBoundary -Path $fullPath
    if (-not $boundary.Allowed) {
        $record.Reason = 'TestBoundary'
        Write-Log "DriveWriteVerify refused '$fullPath': a test run may only write under '$($boundary.Root)'" -Severity Error
        return $record
    }

    $freeBytes = Get-KeeperDriveTestSpace -Path $fullPath
    if ($null -eq $freeBytes) {
        $record.Reason = 'DriveSpaceUnknown'
        Write-Log "DriveWriteVerify refused '$fullPath': Groundskeeper could not confirm free space on the target volume" -Severity Warning
        return $record
    }
    $requiredFreeBytes = $sizeBytes + $freeSpaceReserve
    if ([long]$freeBytes -lt $requiredFreeBytes) {
        $record.Reason = 'InsufficientFreeSpace'
        Write-Log "DriveWriteVerify refused '$fullPath': $($freeBytes) byte(s) free, $requiredFreeBytes required" -Severity Warning
        return $record
    }

    $tempPath = [System.IO.Path]::Combine($fullPath, ('.groundskeeper-drive-test-{0}.bin' -f [guid]::NewGuid().ToString('N')))
    $record.TemporaryFilePath = $tempPath
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $lastProgress = [double]0
    $progressShown = $false
    $totalWork = $sizeBytes * 2
    $completedWork = [long]0
    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $writeHash = [System.Security.Cryptography.SHA256]::Create()
    $readHash = [System.Security.Cryptography.SHA256]::Create()
    $buffer = [byte[]]::new($bufferSize)
    $stream = $null
    $fileCreated = $false
    $verified = $false

    try {
        Write-Log "Attempting DriveWriteVerify on '$fullPath': $sizeBytes byte(s) in a new temporary file" -Severity Info
        try {
            $stream = [System.IO.FileStream]::new($tempPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None, $bufferSize, [System.IO.FileOptions]::SequentialScan)
            $fileCreated = $true
            while ($record.BytesWritten -lt $sizeBytes) {
                $random.GetBytes($buffer)
                $null = $writeHash.TransformBlock($buffer, 0, $buffer.Length, $buffer, 0)
                $stream.Write($buffer, 0, $buffer.Length)
                $record.BytesWritten += $buffer.Length
                $completedWork += $buffer.Length
                if ($timer.Elapsed.TotalSeconds -ge ($lastProgress + $progressIntervalSeconds)) {
                    $lastProgress = $timer.Elapsed.TotalSeconds
                    $percent = [int][math]::Min(99, 100 * $completedWork / $totalWork)
                    $remaining = if ($completedWork -gt 0) {
                        [int][math]::Max(0, $timer.Elapsed.TotalSeconds * ($totalWork - $completedWork) / $completedWork) 
                    }
                    else {
                        -1 
                    }
                    try {
                        Write-Progress -Id $progressId -Activity 'Writing and verifying drive test file' -Status "Writing $($record.BytesWritten) of $sizeBytes byte(s)" -PercentComplete $percent -SecondsRemaining $remaining -ErrorAction Stop
                        $progressShown = $true
                    }
                    catch {
                        Write-Log "DriveWriteVerify progress failed for '$fullPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                        $progressIntervalSeconds = [double]::MaxValue
                    }
                }
            }
            $stream.Flush($true)
            $stream.Dispose()
            $stream = $null
            $null = $writeHash.TransformFinalBlock([byte[]]::new(0), 0, 0)
            $record.ExpectedHash = [System.BitConverter]::ToString($writeHash.Hash).Replace('-', '')
        }
        catch {
            $record.Reason = 'WriteFailed'
            Write-Log "DriveWriteVerify failed writing '$tempPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
        finally {
            if ($null -ne $stream) {
                $stream.Dispose() 
            }
        }

        if ($fileCreated -and $record.Reason -ne 'WriteFailed') {
            $readStream = $null
            try {
                $readStream = [System.IO.File]::OpenRead($tempPath)
                while (($read = $readStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $null = $readHash.TransformBlock($buffer, 0, $read, $buffer, 0)
                    $record.BytesRead += $read
                    $completedWork += $read
                    if ($timer.Elapsed.TotalSeconds -ge ($lastProgress + $progressIntervalSeconds)) {
                        $lastProgress = $timer.Elapsed.TotalSeconds
                        $percent = [int][math]::Min(99, 100 * $completedWork / $totalWork)
                        $remaining = if ($completedWork -gt 0) {
                            [int][math]::Max(0, $timer.Elapsed.TotalSeconds * ($totalWork - $completedWork) / $completedWork) 
                        }
                        else {
                            -1 
                        }
                        try {
                            Write-Progress -Id $progressId -Activity 'Writing and verifying drive test file' -Status "Verifying $($record.BytesRead) of $sizeBytes byte(s)" -PercentComplete $percent -SecondsRemaining $remaining -ErrorAction Stop
                            $progressShown = $true
                        }
                        catch {
                            Write-Log "DriveWriteVerify progress failed for '$fullPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                            $progressIntervalSeconds = [double]::MaxValue
                        }
                    }
                }
                $null = $readHash.TransformFinalBlock([byte[]]::new(0), 0, 0)
                $record.ObservedHash = [System.BitConverter]::ToString($readHash.Hash).Replace('-', '')
                $verified = $record.BytesRead -eq $sizeBytes -and $record.ExpectedHash -ceq $record.ObservedHash
                if (-not $verified) {
                    $record.Reason = 'ContentMismatch'
                    Write-Log "DriveWriteVerify detected different data at '$tempPath': wrote $($record.BytesWritten), read $($record.BytesRead) byte(s)" -Severity Warning
                }
            }
            catch {
                $record.Reason = 'ReadbackFailed'
                Write-Log "DriveWriteVerify failed reading '$tempPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
            finally {
                if ($null -ne $readStream) {
                    $readStream.Dispose() 
                }
            }
        }
    }
    finally {
        if ($fileCreated) {
            try {
                [System.IO.File]::Delete($tempPath)
                $record.TemporaryFileRemoved = -not [System.IO.File]::Exists($tempPath)
                if (-not $record.TemporaryFileRemoved) {
                    $record.Reason = 'TemporaryFileRemains'
                    Write-Log "DriveWriteVerify could not confirm removal of '$tempPath'" -Severity Warning
                }
            }
            catch {
                $record.TemporaryFileRemoved = $false
                $record.Reason = 'TemporaryFileCleanupFailed'
                Write-Log "DriveWriteVerify could not remove '$tempPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
        }

        $random.Dispose()
        $writeHash.Dispose()
        $readHash.Dispose()
        $timer.Stop()
        $record.DurationMilliseconds = [long]$timer.ElapsedMilliseconds
        if ($progressShown) {
            try {
                Write-Progress -Id $progressId -Activity 'Writing and verifying drive test file' -Completed -ErrorAction Stop 
            }
            catch {
                Write-Log "DriveWriteVerify could not close progress for '$fullPath': $($_.Exception.Message)" -Severity Warning 
            }
        }
    }
    if ($verified -and $record.TemporaryFileRemoved) {
        $record.Status = 'Passed'
        $record.Success = $true
        $record.Stable = $true
        $record.Reason = $null
        Write-Log "DriveWriteVerify succeeded on '$fullPath': $sizeBytes byte(s) written and verified, temporary file removed, duration_ms=$($record.DurationMilliseconds)" -Severity Success
    }
    elseif ($record.Reason -eq 'WriteTestFailed') {
        Write-Log "DriveWriteVerify did not complete on '$fullPath': $($record.Reason)" -Severity Warning
    }
    return $record
}
