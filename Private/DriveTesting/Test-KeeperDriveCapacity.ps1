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
    $digests = [System.Collections.Generic.List[string]]::new()
    $blockSize = 4MB
    $fileSize = 1GB
    $random = $hash = $null
    $next = 1
    try {
        $root = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        if ($IsLinux) {
            $root = $root.TrimEnd('/') 
        }
        if (-not $root -or -not (Test-KeeperTestBoundary -Path $root).Allowed) {
            throw 'Unsafe test directory' 
        }
        $target = Get-KeeperCapacityTarget -Path $root
        if (-not $target) {
            throw 'Select an exact USB filesystem root' 
        }
        $record.Path = $root
        $record.Device = $target.Device
        $record.DiskBytes = $record.UnverifiedBytes = $target.DiskBytes
        $record.VolumeBytes = $target.VolumeBytes
        $reserve = [long][math]::Max(16MB, [math]::Min([double]256MB, $target.VolumeBytes * 0.01))
        $record.SizeBytes = [long][math]::Floor(($target.FreeBytes - $reserve) / $blockSize) * $blockSize
        if ($record.SizeBytes -lt ($target.DiskBytes * 0.90)) {
            throw 'Less than 90 percent testable' 
        }
        if ([System.IO.Directory]::GetFileSystemEntries($root).Length) {
            $record.Reason = 'VolumeNotEmpty'
            return $record
        }
        if (-not $EmptyDeviceConfirmed -and -not $WhatIfPreference) {
            $record.Reason = 'EmptyDeviceConfirmationRequired'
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
        $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        $hash = [System.Security.Cryptography.SHA256]::Create()
        $buffer = [byte[]]::new($blockSize)
        $record.Status = 'Failed'
        $record.Reason = 'CapacityWriteFailed'
        Write-Log "Writing $($record.SizeBytes) capacity-test bytes at '$root'" -Severity Info
        while ($record.BytesWritten -lt $record.SizeBytes) {
            $current = Get-KeeperCapacityTarget -Path $root
            $length = [math]::Min([long]$fileSize, [long]($record.SizeBytes - $record.BytesWritten))
            if ($current.Identity -cne $target.Identity -or $current.FreeBytes -lt ($length + $reserve) -or
                [System.IO.Directory]::GetFileSystemEntries($root).Length -ne $owned.Count) {
                $record.Reason = 'VolumeChanged'
                throw 'Target identity, directory contents or available space changed'
            }
            $name = "$($record.TestFilePrefix)-$($owned.Count).bin"
            $file = [System.IO.Path]::Combine($root, $name)
            $stream = [System.IO.File]::Open($file, 'CreateNew', 'Write', 'None')
            try {
                $owned.Add($file)
                for ($offset = 0L; $offset -lt $length; $offset += $blockSize) {
                    $random.GetBytes($buffer)
                    $digests.Add([Convert]::ToBase64String($hash.ComputeHash($buffer)))
                    $stream.Write($buffer, 0, $blockSize)
                    $record.BytesWritten += $blockSize
                    if ($clock.Elapsed.TotalSeconds -ge $next) {
                        $next = $clock.Elapsed.TotalSeconds + 1
                        Write-Progress -Id 6 -Activity "Capacity test of $root" -Status "Writing $($record.BytesWritten) of $($record.SizeBytes) bytes" -PercentComplete ([int](50.0 * $record.BytesWritten / $record.SizeBytes))
                    }
                }
                $stream.Flush($true)
            }
            finally {
                $stream.Dispose() 
            }
        }

        $record.Reason = 'ReconnectNotVerified'
        Write-Progress -Id 6 -Activity 'Capacity test' -Completed
        Wait-KeeperCapacityReconnect -Target $target
        $record.Reason = 'CapacityReadFailed'
        $index = 0
        foreach ($file in $owned) {
            if ((Get-KeeperCapacityTarget -Path $root).Identity -cne $target.Identity) {
                throw 'Target changed' 
            }
            $info = [System.IO.FileInfo]::new($file)
            $length = [math]::Min([long]$fileSize, [long]($record.SizeBytes - $record.BytesRead))
            if (-not $info.Exists -or ($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or $info.Length -ne $length) {
                $record.Reason = 'TestFileChanged'
                throw 'Test file missing, linked or wrong length'
            }
            $stream = [System.IO.File]::OpenRead($file)
            try {
                for ($offset = 0L; $offset -lt $length; $offset += $blockSize) {
                    $received = 0
                    while ($received -lt $blockSize) {
                        $n = $stream.Read($buffer, $received, ($blockSize - $received))
                        if (-not $n) {
                            throw 'Short capacity read' 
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
                        Write-Progress -Id 6 -Activity "Capacity test of $root" -Status "Checking $($record.BytesRead) of $($record.SizeBytes) bytes" -PercentComplete ([int](50 + 50.0 * $record.BytesRead / $record.SizeBytes))
                    }
                }
            }
            finally {
                $stream.Dispose() 
            }
        }
        if ($record.VerifiedBytes -eq $record.SizeBytes) {
            $record.Reason = $null 
        }
        else {
            $record.Reason = 'CapacityMismatchOrMediaFailure' 
        }
    }
    catch {
        Write-Log "Capacity test stopped at '$Path' ($($record.Reason)): $($_.Exception.Message)" -Severity Warning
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
            $record.TemporaryFileRemoved = $false
            try {
                if ((Get-KeeperCapacityTarget -Path $root).Identity -cne $target.Identity) {
                    throw 'Original USB volume unavailable' 
                }
                foreach ($file in $owned) {
                    $info = [System.IO.FileInfo]::new($file)
                    if (-not $info.Exists -or ($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                        throw 'Missing or substituted test file'
                    }
                    [System.IO.File]::Delete($file)
                }
                $record.TemporaryFileRemoved = $true
            }
            catch {
                if (-not $record.Reason) {
                    $record.Reason = 'CapacityCleanupFailed' 
                }
                Write-Log "Could not remove all '$($record.TestFilePrefix)' files: $($_.Exception.Message)" -Severity Warning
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
                    $file = $owned[$i]
                    $expected = [math]::Min([long]$fileSize, [long]($record.SizeBytes - $i * [long]$fileSize))
                    $info = [System.IO.FileInfo]::new($file)
                    if (-not $info.Exists -or $info.Length -ne $expected -or $i -ge $headers.Count -or
                        ($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                        throw 'Missing, incomplete or substituted test file'
                    }
                    # The original random prefix stays in memory across ejection.
                    $check = [System.IO.File]::OpenRead($file)
                    try {
                        if ($check.Read($header, 0, $header.Length) -ne $header.Length -or
                            [Convert]::ToBase64String($header) -cne $headers[$i]) {
                            throw 'Test file ownership could not be verified'
                        }
                    }
                    finally { $check.Dispose() }
                    [System.IO.File]::Delete($file)
                }
                $record.TemporaryFileRemoved = $true
            }
            catch {
                if (-not $record.Reason) { $record.Reason = 'CapacityCleanupFailed' }
                Write-Log "Could not remove all '$($record.TestFilePrefix)' files: $($_.Exception.Message)" -Severity Warning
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
