function Test-KeeperDriveSurface {
    <#
    .SYNOPSIS
        Reads from byte zero to the reported end of a physical disk. Stops at the first failed range.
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
        Streams sequential reads from a validated physical device and records incomplete ranges.
        The system retries a dropped connection by itself, so the scan also looks in the system
        log for resets and I/O errors of this disk. A scan with any of those does not pass.
    .PARAMETER Path
        Whole disk path.
    .OUTPUTS
        DriveTest record with byte counts and the first failed range.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $record = New-KeeperDriveTestRecord -TestMode SurfaceScan -Path $Path -Reason InvalidSurfaceTarget
    $target = Get-KeeperSurfaceTarget -Path $Path
    if (-not $target.Success) {
        return $record
    }
    $record.Device = $Path
    $record.SizeBytes = $target.SizeBytes
    $link = Get-KeeperDiskLink -Path $Path
    $started = [datetimeoffset]::Now
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Log "Reading $Path from byte zero through $($target.SizeBytes) bytes" -Severity Info
    $read = Read-KeeperDisk -Path $target.Path -SizeBytes $record.SizeBytes
    if ($read.Reason -eq 'SurfaceAccessDenied') {
        $record.AccessDenied = $true
        if ($IsLinux) {
            $read = Invoke-KeeperLinuxDiskRead -Device $Path -Operation Surface -SizeBytes $record.SizeBytes
        }
        elseif ($IsWindows -and $Path -match '\A\\\\\.\\PhysicalDrive([0-9]{1,9})\z') {
            $read = Invoke-KeeperWindowsDiskRead -Operation Surface -Number ([uint32]$Matches[1]) -SizeBytes $record.SizeBytes
        }
    }
    $record.BytesRead = [long]$read.BytesRead
    $record.Reason = $read.Reason
    $record.Message = $read.Message
    $record.DurationMilliseconds = $clock.ElapsedMilliseconds

    $complete = $read.Success -and $record.BytesRead -eq $record.SizeBytes
    # the elevated Windows reader already checked the disk again
    if ($complete -and -not ($IsWindows -and $record.AccessDenied)) {
        $after = Get-KeeperSurfaceTarget -Path $Path
        if (-not $after.Success -or $after.SizeBytes -ne $record.SizeBytes) {
            $complete = $false
            $record.Reason = 'DeviceChanged'
        }
    }
    # only an error from the disk itself counts as a failed scan
    if ($record.Reason -in 'SurfaceReadFailed', 'UnexpectedEndOfDevice', 'DeviceChanged') {
        $record.Status = 'Failed'
        if ($record.BytesRead -lt $record.SizeBytes) {
            $record.FailedRangeStart = $record.BytesRead
            $record.FailedRangeBytes = [math]::Min([long]1MB, ($record.SizeBytes - $record.BytesRead))
        }
    }
    if ($complete -or $record.Status -eq 'Failed') {
        $record.AccessDenied = $false
    }
    if ($record.BytesRead -gt 0 -or $record.Status -eq 'Failed') {
        $log = Get-KeeperDiskEvent -Path $Path -Link $link -Since $started
        $record.SystemLogRead = $log.Success
        if ($log.Success) {
            $record.SystemLogEventCount = $log.Count
            $record.SystemLogEvent = $log.Event
        }
    }
    if ($complete -and $record.SystemLogEventCount -gt 0) {
        $complete = $false
        $record.Status = 'Failed'
        $record.Reason = 'ConnectionUnstable'
        $record.Message = "Every byte of $Path was read, but the system logged $($record.SystemLogEventCount) reset or I/O error line(s) for it during the scan. Try another cable or port and scan again. If it happens again, do not trust this drive."
    }
    if (-not $complete) {
        if (-not $record.Message) {
            $record.Message = Get-KeeperReasonText -Reason $record.Reason -Target $Path
        }
        if ($record.SystemLogEventCount -gt 0 -and $record.Reason -ne 'ConnectionUnstable') {
            $record.Message += " The system also logged $($record.SystemLogEventCount) reset or I/O error line(s) for it during the scan."
        }
        Write-Log $record.Message -Severity Warning -WriteBackToHost $true
        return $record
    }
    $record.Status = 'Passed'
    $record.Success = $true
    $record.Message = if ($record.SystemLogRead) {
        "Every byte of $Path was read, and the system logged no resets or I/O errors for it."
    }
    else {
        "Every byte of $Path was read. The system log could not be read, so dropped connections during the scan cannot be ruled out."
    }
    return $record
}
