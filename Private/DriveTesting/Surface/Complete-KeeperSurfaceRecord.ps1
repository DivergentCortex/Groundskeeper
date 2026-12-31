function Complete-KeeperSurfaceRecord {
    <#
    .SYNOPSIS
        Decides whether one surface scan passed and writes the result into its record.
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
        The system retries a dropped connection by itself, so a complete read is not enough.
        Resets and I/O errors of this disk in the system log during the scan also fail it.
    .PARAMETER Record
        The DriveTest record of the disk.
    .PARAMETER Read
        What the disk reader returned.
    .PARAMETER Link
        The connection names from Get-KeeperDiskLink.
    .PARAMETER Started
        When the scan started.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Record,
        [Parameter(Mandatory)][pscustomobject]$Read,
        $Link,
        [Parameter(Mandatory)][datetimeoffset]$Started
    )

    $path = $Record.Path
    $largestBlock = [long]16MB
    $Record.BytesRead = [long]$Read.BytesRead
    $Record.Reason = $Read.Reason
    $Record.Message = $Read.Message
    $Record.DurationMilliseconds = [long]$Read.DurationMilliseconds

    $complete = $Read.Success -and $Record.BytesRead -eq $Record.SizeBytes
    # the elevated Windows reader already checked the disk again
    if ($complete -and -not ($IsWindows -and $Record.AccessDenied)) {
        $after = Get-KeeperSurfaceTarget -Path $path
        if (-not $after.Success -or $after.SizeBytes -ne $Record.SizeBytes) {
            $complete = $false
            $Record.Reason = 'DeviceChanged'
        }
    }
    # only an error from the disk itself counts as a failed scan
    if ($Record.Reason -in 'SurfaceReadFailed', 'UnexpectedEndOfDevice', 'DeviceChanged') {
        $Record.Status = 'Failed'
        if ($Record.BytesRead -lt $Record.SizeBytes) {
            $Record.FailedRangeStart = $Record.BytesRead
            $Record.FailedRangeBytes = [math]::Min($largestBlock, $Record.SizeBytes - $Record.BytesRead)
        }
    }
    if ($complete -or $Record.Status -eq 'Failed') {
        $Record.AccessDenied = $false
    }
    if ($Record.BytesRead -gt 0 -or $Record.Status -eq 'Failed') {
        $log = Get-KeeperDiskEvent -Path $path -Link $Link -Since $Started
        $Record.SystemLogRead = $log.Success
        if ($log.Success) {
            $Record.SystemLogEventCount = $log.Count
            $Record.SystemLogEvent = $log.Event
        }
    }

    $eventText = "$($Record.SystemLogEventCount) reset or I/O error line(s) for it during the scan"
    if ($complete -and $Record.SystemLogEventCount -gt 0) {
        $Record.Status = 'Failed'
        $Record.Reason = 'ConnectionUnstable'
        $Record.Message = "Every byte of $path was read, but the system logged $eventText. Try another cable or port and scan again. If it happens again, do not trust this drive."
        Write-Log $Record.Message -Severity Warning -WriteBackToHost $true
        return
    }
    if (-not $complete) {
        if (-not $Record.Message) {
            $Record.Message = Get-KeeperReasonText -Reason $Record.Reason -Target $path
        }
        if ($Record.SystemLogEventCount -gt 0) {
            $Record.Message += " The system also logged $eventText."
        }
        Write-Log $Record.Message -Severity Warning -WriteBackToHost $true
        return
    }
    $Record.Status = 'Passed'
    $Record.Success = $true
    $Record.Message = if ($Record.SystemLogRead) {
        "Every byte of $path was read, and the system logged no resets or I/O errors for it."
    }
    else {
        "Every byte of $path was read. The system log could not be read, so dropped connections during the scan cannot be ruled out."
    }
}
