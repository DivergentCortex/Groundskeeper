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
        The drive must be empty. The empty lost+found folder of a new ext4 drive is allowed.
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

    $blockSize = 4MB
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $record = New-KeeperDriveTestRecord -TestMode CapacityTest -Path $Path -Reason UnsafeCapacityTarget
    $record.VerifiedBytes = 0L
    $record.MismatchedBlocks = 0
    try {
        Write-Log "Resolving capacity test path '$Path'" -Severity Verbose
        $root = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        Write-Log "Resolved capacity test path '$root'" -Severity Verbose
    }
    catch {
        $record.Reason = 'PathUnreadable'
        Write-Log "Resolving capacity test path '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $record
    }
    if ($IsLinux) {
        $root = $root.TrimEnd('/')
    }
    if (-not $root) {
        Write-Log "Refused capacity test on '$Path' because it is the system root" -Severity Warning
        return $record
    }
    $record.Path = $root
    if (-not (Test-KeeperTestBoundary -Path $root).Allowed) {
        $record.Reason = 'TestBoundary'
        Write-Log "Refused capacity test on '$root' because a test run may not write there" -Severity Warning
        return $record
    }
    $target = Get-KeeperCapacityTarget -Path $root
    if (-not $target.Success -or -not $target.Identity) {
        $record.Message = switch ($target.Reason) {
            'MountAbsent' { "No drive is mounted at $root. Nothing was written." }
            'InventoryFailed' { "The system could not describe the drive at $root, so it was not tested. Nothing was written." }
            'DriveSpaceUnknown' { "The free space at $root could not be confirmed. Nothing was written." }
            default { "$root cannot be used for a capacity test. It must be the top folder of a USB drive that has one volume. ($_)" }
        }
        Write-Log "Refused capacity test on '$root' ($($target.Reason))" -Severity Warning
        return $record
    }
    $record.Device = $target.Device
    $record.DiskBytes = $record.UnverifiedBytes = $target.DiskBytes
    $record.VolumeBytes = $target.VolumeBytes
    $content = Get-KeeperVolumeContent -Path $root
    if (-not $content.Success) {
        $record.Reason = $content.Reason
        $record.Message = $content.Message
        Write-Log "Refused capacity test on '$root' ($($record.Reason))" -Severity Warning
        return $record
    }
    if ($content.Entry.Count) {
        $record.Reason = 'VolumeNotEmpty'
        $record.Message = "$root is not empty. It holds $($content.Entry.Count) item(s), including '$([System.IO.Path]::GetFileName($content.Entry[0]))'. Nothing was written."
        Write-Log "Refused capacity test on '$root' because it holds $($content.Entry.Count) item(s), first '$($content.Entry[0])'" -Severity Warning
        return $record
    }
    $reserve = [long][math]::Max(16MB, [math]::Min([double]256MB, $target.VolumeBytes * 0.01))
    $record.SizeBytes = [long][math]::Floor(($target.FreeBytes - $reserve) / $blockSize) * $blockSize
    if ($record.SizeBytes -lt ($target.DiskBytes * 0.90)) {
        $record.Message = "Less than 90 percent of the drive at $root can be tested, so the result would prove little. Nothing was written."
        Write-Log "Refused capacity test on '$root' because only $($record.SizeBytes) of $($target.DiskBytes) bytes can be tested" -Severity Warning
        return $record
    }
    if (-not $EmptyDeviceConfirmed -and -not $WhatIfPreference) {
        $record.Reason = 'EmptyDeviceConfirmationRequired'
        Write-Log "Refused capacity test on '$root' ($($record.Reason))" -Severity Warning
        return $record
    }
    $action = "Write $($record.SizeBytes) random bytes, safely eject and reconnect, verify and remove test files. A counterfeit controller can destroy data. Only use disposable empty media"
    if (-not $PSCmdlet.ShouldProcess("$root ($($target.Device), $($target.DiskBytes) bytes)", $action)) {
        $record.Reason = if ($WhatIfPreference) { 'WhatIf' } else { 'Declined' }
        return $record
    }

    $record.TestFilePrefix = '.groundskeeper-capacity-' + [guid]::NewGuid().ToString('N')
    $run = [pscustomobject]@{
        Record = $record; Target = $target; Reserve = $reserve; BlockSize = $blockSize; FileSize = 1GB
        File = [System.Collections.Generic.List[object]]::new()
        Digest = [System.Collections.Generic.List[string]]::new()
        Written = $false
    }
    try {
        Write-KeeperCapacityData -Run $run
        if ($run.Written) {
            $record.Reason = 'ReconnectNotVerified'
            $reconnect = Wait-KeeperCapacityReconnect -Target $target
            if ($reconnect.Success) {
                Read-KeeperCapacityData -Run $run
            }
            else {
                Write-Log "Capacity data at '$root' was not checked because the reconnect failed ($($reconnect.Reason))" -Severity Warning
            }
        }
    }
    finally {
        # runs after Ctrl+C too, so an interrupted test does not leave the drive full
        Remove-KeeperCapacityData -Run $run
        $record.UnverifiedBytes = $record.DiskBytes - $record.VerifiedBytes
        $record.DurationMilliseconds = $clock.ElapsedMilliseconds
    }
    if (-not $record.Reason -and $record.TemporaryFileRemoved) {
        $record.Status = 'Passed'
        $record.Success = $true
        $record.Message = 'Every block written across {0:N1} GiB matched after the drive was reconnected.' -f ($record.VerifiedBytes / 1GB)
    }
    elseif ($record.TemporaryFileRemoved -eq $false -and $record.Reason -ne 'CapacityCleanupFailed') {
        $cause = if ($record.Message) { $record.Message } else { Get-KeeperReasonText -Reason $record.Reason -Target $root }
        $record.Message = "$cause Test files may still be on the drive. Their names start with $($record.TestFilePrefix)."
    }
    return $record
}
