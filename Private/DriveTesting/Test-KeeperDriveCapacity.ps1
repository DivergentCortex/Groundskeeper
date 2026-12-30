function Test-KeeperDriveCapacity {
    <#
    .SYNOPSIS
        Fills an empty USB volume with individually hashed random blocks, then checks them after reconnect.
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
        Never formats, partitions or opens a raw device for writing. Test data stays in place
        until all writes finish. Only successfully created files from this invocation are removed.
    .PARAMETER Path
        Exact mount root of the disposable USB filesystem.
    .PARAMETER EmptyDeviceConfirmed
        Confirms the selected disk contains no data to preserve.
    .OUTPUTS
        DriveTest record reporting coverage, mismatches and cleanup.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$EmptyDeviceConfirmed
    )

    $record = [pscustomobject]@{
        RecordType = 'DriveTest'; TestMode = 'CapacityTest'; Path = $Path; Device = $null
        Status = 'NotRun'; Success = $false; Reason = 'UnsafeCapacityTarget'
        DiskBytes = $null; VolumeBytes = $null; SizeBytes = [long]0; BytesWritten = [long]0
        BytesRead = [long]0; VerifiedBytes = [long]0; UnverifiedBytes = $null
        SuspectedFalseCapacity = $false; FirstMismatchOffset = $null; MismatchedBlocks = 0
        TemporaryFileRemoved = $null; TestFilePrefix = $null; DurationMilliseconds = [long]0
    }
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $owned = [System.Collections.Generic.List[string]]::new()
    $headers = [System.Collections.Generic.List[string]]::new()
    $digests = [System.Collections.Generic.List[string]]::new()
    $blockSize = 4MB
    $fileSize = 1GB
    $random = $hash = $null
    $next = 1
    try {
        try {
            Write-Log "Attempting ResolveCapacityPath on '$Path'" -Severity Verbose
            $root = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
            Write-Log "ResolveCapacityPath completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "ResolveCapacityPath failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $record
        }
        if ($IsLinux) {
            $root = $root.TrimEnd('/')
        }
        if (-not $root -or -not (Test-KeeperTestBoundary -Path $root).Allowed) {
            Write-Log "Capacity test on '$Path' stopped at $($record.BytesRead) bytes read and $($record.BytesWritten) written. Unsafe test directory" -Severity Warning
            return $record
        }
        $target = Get-KeeperCapacityTarget -Path $root
        if (-not $target.Success -or -not $target.Identity) {
            Write-Log "Capacity test on '$Path' stopped at $($record.BytesRead) bytes read and $($record.BytesWritten) written. Select an exact USB filesystem root" -Severity Warning
            return $record
        }
        $record.Path = $root
        $record.Device = $target.Device
        $record.DiskBytes = $record.UnverifiedBytes = $target.DiskBytes
        $record.VolumeBytes = $target.VolumeBytes
        $reserve = [long][math]::Max(16MB, [math]::Min([double]256MB, $target.VolumeBytes * 0.01))
        $record.SizeBytes = [long][math]::Floor(($target.FreeBytes - $reserve) / $blockSize) * $blockSize
        if ($record.SizeBytes -lt ($target.DiskBytes * 0.90)) {
            Write-Log "Capacity test on '$Path' stopped at $($record.BytesRead) bytes read and $($record.BytesWritten) written. Less than 90 percent testable" -Severity Warning
            return $record
        }
        try {
            Write-Log "Attempting InspectUsbRoot on '$root'" -Severity Verbose
            $entries = [System.IO.Directory]::GetFileSystemEntries($root)
            Write-Log "InspectUsbRoot completed on '$root'" -Severity Verbose
        }
        catch {
            Write-Log "InspectUsbRoot failed on '$root': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $record
        }
        if ($entries.Length) {
            $record.Reason = 'VolumeNotEmpty'
            Write-Log "Refused capacity test on '$root' ($($record.Reason))" -Severity Warning
            return $record
        }
        if (-not $EmptyDeviceConfirmed -and -not $WhatIfPreference) {
            $record.Reason = 'EmptyDeviceConfirmationRequired'
            Write-Log "Refused capacity test on '$root' ($($record.Reason))" -Severity Warning
            return $record
        }
        $action = "Write $($record.SizeBytes) random bytes, safely eject and reconnect, verify and remove test files. A counterfeit controller can destroy data. Only use disposable empty media"
        if (-not $PSCmdlet.ShouldProcess("$root ($($target.Device), $($target.DiskBytes) bytes)", $action)) {
            $record.Reason = if ($WhatIfPreference) {
                'WhatIf'
            }
            else {
                'Declined'
            }
            return $record
        }

        $record.TestFilePrefix = '.groundskeeper-capacity-' + [guid]::NewGuid().ToString('N')
        try {
            Write-Log "Attempting CreateRandomSource on '$root'" -Severity Verbose
            $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
            Write-Log "CreateRandomSource completed on '$root'" -Severity Verbose
        }
        catch {
            Write-Log "CreateRandomSource failed on '$root': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $record
        }
        try {
            Write-Log "Attempting CreateCapacityHash on '$root'" -Severity Verbose
            $hash = [System.Security.Cryptography.SHA256]::Create()
            Write-Log "CreateCapacityHash completed on '$root'" -Severity Verbose
        }
        catch {
            Write-Log "CreateCapacityHash failed on '$root': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $record
        }
        $buffer = [byte[]]::new($blockSize)
        $record.Status = 'Failed'
        $record.Reason = 'CapacityWriteFailed'
        Write-Log "Writing $($record.SizeBytes) capacity-test bytes at '$root'" -Severity Info
        while ($record.BytesWritten -lt $record.SizeBytes) {
            $current = Get-KeeperCapacityTarget -Path $root
            $length = [math]::Min([long]$fileSize, [long]($record.SizeBytes - $record.BytesWritten))
            try {
                Write-Log "Attempting RecheckUsbRoot on '$root'" -Severity Verbose
                $entries = [System.IO.Directory]::GetFileSystemEntries($root)
                Write-Log "RecheckUsbRoot completed on '$root'" -Severity Verbose
            }
            catch {
                Write-Log "RecheckUsbRoot failed on '$root': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return $record
            }
            if (-not $current.Success -or $current.Identity -cne $target.Identity -or $current.FreeBytes -lt ($length + $reserve) -or
                $entries.Length -ne $owned.Count) {
                $record.Reason = 'VolumeChanged'
                Write-Log "Capacity test on '$Path' stopped at $($record.BytesRead) bytes read and $($record.BytesWritten) written. Target identity, directory contents or available space changed" -Severity Warning
                return $record
            }
            $name = "$($record.TestFilePrefix)-$($owned.Count).bin"
            $file = [System.IO.Path]::Combine($root, $name)
            try {
                Write-Log "Attempting CreateTestFile on '$file'" -Severity Verbose
                $stream = [System.IO.File]::Open($file, 'CreateNew', 'Write', 'None')
                Write-Log "CreateTestFile completed on '$file'" -Severity Verbose
            }
            catch {
                Write-Log "CreateTestFile failed on '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return $record
            }
            try {
                $owned.Add($file)
                try {
                    Write-Log "Attempting WriteRandomBlocks on '$file'" -Severity Verbose
                    for ($offset = 0L; $offset -lt $length; $offset += $blockSize) {
                        $random.GetBytes($buffer)
                        if ($offset -eq 0) {
                            $headers.Add([Convert]::ToBase64String($buffer, 0, 32))
                        }
                        $digests.Add([Convert]::ToBase64String($hash.ComputeHash($buffer)))
                        $stream.Write($buffer, 0, $blockSize)
                        $record.BytesWritten += $blockSize
                        if ($clock.Elapsed.TotalSeconds -ge $next) {
                            $next = $clock.Elapsed.TotalSeconds + 1
                            $eta = [math]::Min([int]::MaxValue, $clock.Elapsed.TotalSeconds * ($record.SizeBytes - $record.BytesWritten) / $record.BytesWritten)
                            Write-Progress -Id 6 -Activity "Capacity test of $root" -Status "Writing $($record.BytesWritten) of $($record.SizeBytes) bytes" -PercentComplete ([int](50.0 * $record.BytesWritten / $record.SizeBytes)) -SecondsRemaining ([int]$eta)
                        }
                    }
                    Write-Log "WriteRandomBlocks completed on '$file'" -Severity Verbose
                }
                catch {
                    Write-Log "WriteRandomBlocks failed on '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    return $record
                }
                try {
                    Write-Log "Attempting FlushTestFile on '$file'" -Severity Verbose
                    $stream.Flush($true)
                    Write-Log "FlushTestFile completed on '$file'" -Severity Verbose
                }
                catch {
                    Write-Log "FlushTestFile failed on '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    return $record
                }
            }
            finally {
                try {
                    Write-Log "Attempting CloseCapacityFile on '$file'" -Severity Verbose
                    $stream.Dispose()
                    Write-Log "CloseCapacityFile completed on '$file'" -Severity Verbose
                }
                catch {
                    Write-Log "CloseCapacityFile failed on '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    $record.Reason = 'CapacityCloseFailed'
                }
            }
            if ($record.Reason -eq 'CapacityCloseFailed') {
                return $record
            }
        }

        $record.Reason = 'ReconnectNotVerified'
        Write-Progress -Id 6 -Activity 'Capacity test' -Completed
        Write-Log "Flushed $($record.BytesWritten) bytes in $($owned.Count) test files at '$root'" -Severity Success
        $reconnect = Wait-KeeperCapacityReconnect -Target $target
        if (-not $reconnect.Success) {
            return $record
        }
        $readClock = [System.Diagnostics.Stopwatch]::StartNew()
        $record.Reason = 'CapacityReadFailed'
        $index = 0
        foreach ($file in $owned) {
            $current = Get-KeeperCapacityTarget -Path $root
            if (-not $current.Success -or $current.Identity -cne $target.Identity) {
                Write-Log "Capacity test on '$Path' stopped at $($record.BytesRead) bytes read and $($record.BytesWritten) written. Target changed" -Severity Warning
                return $record
            }
            $info = [System.IO.FileInfo]::new($file)
            $length = [math]::Min([long]$fileSize, [long]($record.SizeBytes - $record.BytesRead))
            if (-not $info.Exists -or ($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or $info.Length -ne $length) {
                $record.Reason = 'TestFileChanged'
                Write-Log "Capacity test on '$Path' stopped at $($record.BytesRead) bytes read and $($record.BytesWritten) written. Test file missing, linked or wrong length" -Severity Warning
                return $record
            }
            try {
                Write-Log "Attempting OpenTestFile on '$file'" -Severity Verbose
                $stream = [System.IO.File]::OpenRead($file)
                Write-Log "OpenTestFile completed on '$file'" -Severity Verbose
            }
            catch {
                Write-Log "OpenTestFile failed on '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return $record
            }
            try {
                try {
                    Write-Log "Attempting VerifyRandomBlocks on '$file'" -Severity Verbose
                    for ($offset = 0L; $offset -lt $length; $offset += $blockSize) {
                        $received = 0
                        while ($received -lt $blockSize) {
                            $n = $stream.Read($buffer, $received, ($blockSize - $received))
                            if (-not $n) {
                                Write-Log "Capacity test on '$Path' stopped at $($record.BytesRead) bytes read and $($record.BytesWritten) written. Short capacity read" -Severity Warning
                                return $record
                            }
                            $received += $n
                        }
                        if ([Convert]::ToBase64String($hash.ComputeHash($buffer)) -cne $digests[$index]) {
                            if ($null -eq $record.FirstMismatchOffset) {
                                $record.FirstMismatchOffset = $record.BytesRead
                            }
                            $record.MismatchedBlocks++
                            $record.SuspectedFalseCapacity = $true
                        }
                        else {
                            $record.VerifiedBytes += $blockSize
                        }
                        $record.BytesRead += $blockSize
                        $index++
                        if ($clock.Elapsed.TotalSeconds -ge $next) {
                            $next = $clock.Elapsed.TotalSeconds + 1
                            $eta = [math]::Min([int]::MaxValue, $readClock.Elapsed.TotalSeconds * ($record.SizeBytes - $record.BytesRead) / $record.BytesRead)
                            Write-Progress -Id 6 -Activity "Capacity test of $root" -Status "Checking $($record.BytesRead) of $($record.SizeBytes) bytes" -PercentComplete ([int](50 + 50.0 * $record.BytesRead / $record.SizeBytes)) -SecondsRemaining ([int]$eta)
                        }
                    }
                    Write-Log "VerifyRandomBlocks completed on '$file'" -Severity Verbose
                }
                catch {
                    Write-Log "VerifyRandomBlocks failed on '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    return $record
                }
            }
            finally {
                try {
                    Write-Log "Attempting CloseCapacityFile on '$file'" -Severity Verbose
                    $stream.Dispose()
                    Write-Log "CloseCapacityFile completed on '$file'" -Severity Verbose
                }
                catch {
                    Write-Log "CloseCapacityFile failed on '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    $record.Reason = 'CapacityCloseFailed'
                }
            }
            if ($record.Reason -eq 'CapacityCloseFailed') {
                return $record
            }
        }
        if ($record.VerifiedBytes -eq $record.SizeBytes) {
            $record.Reason = $null
        }
        else {
            $record.Reason = 'CapacityMismatchOrMediaFailure'
            Write-Log "Capacity mismatch on '$root', first offset=$($record.FirstMismatchOffset), bad blocks=$($record.MismatchedBlocks), verified bytes=$($record.VerifiedBytes)" -Severity Warning
        }
    }
    finally {
        if ($null -ne $random) {
            $random.Dispose()
        }
        if ($null -ne $hash) {
            $hash.Dispose()
        }
        if ($null -ne $record.DiskBytes) {
            $record.UnverifiedBytes = $record.DiskBytes - $record.VerifiedBytes
        }
        if ($owned.Count) {
            $removed = 0
            for ($i = 0; $i -lt $owned.Count; $i++) {
                $current = Get-KeeperCapacityTarget -Path $root
                if (-not $current.Success -or $current.Identity -cne $target.Identity) {
                    Write-Log "Stopped cleanup at '$root' because the original USB mount could not be verified" -Severity Warning
                    break
                }
                $expected = [math]::Min([long]$fileSize, [long]($record.SizeBytes - $i * [long]$fileSize))
                $cleanup = Remove-KeeperDriveTestFile -Path $owned[$i] -Length $expected -Prefix $headers[$i]
                if ($cleanup.Success) {
                    $removed++
                }
            }
            $record.TemporaryFileRemoved = $removed -eq $owned.Count
            if (-not $record.TemporaryFileRemoved) {
                if (-not $record.Reason) {
                    $record.Reason = 'CapacityCleanupFailed'
                }
                Write-Log "Removed $removed of $($owned.Count) files for '$($record.TestFilePrefix)' at '$root'" -Severity Warning
            }
            else {
                Write-Log "Removed all $removed verified test files at '$root'" -Severity Info
            }
        }
        $record.DurationMilliseconds = $clock.ElapsedMilliseconds
        Write-Progress -Id 6 -Activity 'Capacity test' -Completed
    }
    if (-not $record.Reason -and $record.TemporaryFileRemoved) {
        $record.Status = 'Passed'
        $record.Success = $true
    }
    return $record
}
