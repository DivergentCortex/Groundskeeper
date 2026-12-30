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
        replaces an existing file. The data is read back past the system's file cache where the
        filesystem allows it. CacheBypassed says whether that worked, because a match read from
        memory does not prove the drive returned the data. Pester runs are restricted to their
        TestDrive directory.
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

    $freeSpaceReserve = 256MB
    $sizeBytes = [long]$SizeMB * 1MB
    $record = New-KeeperDriveTestRecord -TestMode WriteVerify -Path $Path -Reason WriteFailed
    $record.Status = 'Failed'
    $record.PassCount = 1
    $record.SizeBytes = $sizeBytes

    $fullPath = $null
    try {
        Write-Log "Resolving write directory '$Path'" -Severity Verbose
        $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not [System.IO.Directory]::Exists($fullPath)) {
            $record.Reason = 'DirectoryNotFound'
            Write-Log "DriveWriteVerify refused '$fullPath': the target is not an existing directory" -Severity Warning
            return $record
        }
        Write-Log "Resolved write directory '$fullPath'" -Severity Verbose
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

    $space = Get-KeeperDriveTestSpace -Path $fullPath
    $freeBytes = $space.FreeBytes
    if (-not $space.Success -or $null -eq $freeBytes) {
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

    $file = [pscustomobject]@{
        Path      = Join-Path $fullPath ('.groundskeeper-drive-test-{0}.bin' -f [guid]::NewGuid().ToString('N'))
        SizeBytes = $sizeBytes; BytesWritten = [long]0; Prefix = $null; Hash = $null
        Created   = $false; Complete = $false
    }
    $record.TemporaryFilePath = $file.Path
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Log "Attempting DriveWriteVerify on '$fullPath': $sizeBytes byte(s) in a new temporary file" -Severity Info
    try {
        Write-KeeperDriveTestFile -File $file
        if ($file.Complete) {
            $record.CacheBypassed = $true
            $read = Read-KeeperDriveTestFile -Path $file.Path -SizeBytes $sizeBytes -Direct
            # a refusal is safe to retry, a read error is a result
            if ($read.Reason -eq 'DirectReadUnsupported') {
                $record.CacheBypassed = $false
                $read = Read-KeeperDriveTestFile -Path $file.Path -SizeBytes $sizeBytes
            }
            $record.BytesRead = $read.BytesRead
            $record.ObservedHash = $read.Hash
            $record.Reason = $read.Reason
        }
    }
    finally {
        $record.BytesWritten = $file.BytesWritten
        $record.ExpectedHash = $file.Hash
        if ($file.Created) {
            $cleanup = Remove-KeeperDriveTestFile -Path $file.Path -Length $sizeBytes -Prefix $file.Prefix -Incomplete:(-not $file.Complete)
            $record.TemporaryFileRemoved = $cleanup.Success
        }
        $record.DurationMilliseconds = $timer.ElapsedMilliseconds
    }

    if ($record.Reason) {
        Write-Log "DriveWriteVerify did not complete on '$fullPath' ($($record.Reason)): wrote $($record.BytesWritten), read $($record.BytesRead) of $sizeBytes byte(s)" -Severity Warning
        return $record
    }
    if ($record.BytesRead -ne $sizeBytes -or $record.ExpectedHash -cne $record.ObservedHash) {
        $record.Reason = 'ContentMismatch'
        Write-Log "DriveWriteVerify read different data back from '$($file.Path)': wrote $($record.BytesWritten), read $($record.BytesRead) byte(s)" -Severity Warning
        return $record
    }
    $record.Stable = $true
    if (-not $record.TemporaryFileRemoved) {
        $record.Reason = 'TemporaryFileCleanupFailed'
        Write-Log "DriveWriteVerify matched on '$fullPath' but '$($file.Path)' could not be removed" -Severity Warning
        return $record
    }
    $record.Status = 'Passed'
    $record.Success = $true
    $record.Message = if ($record.CacheBypassed) {
        "Wrote $SizeMB MiB, read it back from the drive and it matched."
    }
    else {
        "Wrote $SizeMB MiB and it matched, but only a normal read was possible here. The data may have come from memory, so this does not prove the drive returned it."
    }
    Write-Log "DriveWriteVerify succeeded on '$fullPath': $sizeBytes byte(s) written and verified, cache bypassed=$($record.CacheBypassed), temporary file removed, duration_ms=$($record.DurationMilliseconds)" -Severity Success
    return $record
}
