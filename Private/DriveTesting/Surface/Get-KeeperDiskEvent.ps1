function Get-KeeperDiskEvent {
    <#
    .SYNOPSIS
        Finds resets and I/O errors the system logged for one disk since a given time.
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
        The system retries a dropped USB or SATA connection by itself, so a scan can read every
        byte while the link keeps failing. The kernel log on Linux and the System event log on
        Windows record those retries. Reads the log with the current account only.
    .PARAMETER Path
        Whole disk path.
    .PARAMETER Link
        Linux hardware path from Get-KeeperDiskLink, read before the scan.
    .PARAMETER Since
        Start of the scan.
    .OUTPUTS
        Success, Count and Event. Success is false when the log could not be read, which is
        not the same as a log with no events.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [AllowNull()][string]$Link,
        [Parameter(Mandatory)][datetimeoffset]$Since
    )

    $result = [pscustomobject]@{ Success = $false; Count = 0; Event = @() }
    $keepLines = 20
    if ($IsLinux -and $Path -cmatch '\A/dev/([a-z0-9]+)\z') {
        $name = $Matches[1]
        $marks = [System.Collections.Generic.List[string]]::new()
        $marks.Add("\b$name(p?[0-9]+)?\b")
        if ($name -match '\A(nvme[0-9]+)n') {
            $marks.Add("\b$($Matches[1])\b")
        }
        # the deepest USB port belongs to the disk, the ones above it are hubs
        $port = [regex]::Matches($Link, '(?<=/)[0-9]+-[0-9]+(\.[0-9]+)*(?=/)') | Select-Object -Last 1
        if ($port) {
            $marks.Add("\busb $([regex]::Escape($port.Value)):")
        }
        foreach ($match in [regex]::Matches($Link, '(?<=/)(host[0-9]+|ata[0-9]+|mmc[0-9]+|[0-9]+(:[0-9]+){3})(?=/)')) {
            $marks.Add("\b$($match.Value)\b")
        }

        # without rights to the kernel log journalctl exits cleanly and prints nothing
        $probe = Invoke-KeeperNativeCommand -FilePath '/usr/bin/journalctl' -ArgumentList '-k', '-b', '-q', '--no-pager', '-n', '1', '-o', 'cat' -TimeoutSeconds 30 -Label 'kernel log access check'
        if (-not $probe.Success -or [string]::IsNullOrWhiteSpace($probe.StandardOutput)) {
            Write-Log "The kernel log is not readable, so resets of '$Path' cannot be ruled out" -Severity Warning
            return $result
        }
        $log = Invoke-KeeperNativeCommand -FilePath '/usr/bin/journalctl' -ArgumentList '-k', '-b', '-q', '--no-pager', '--no-hostname', '-o', 'short-iso', '--since', "@$($Since.ToUnixTimeSeconds())" -TimeoutSeconds 60 -Label "kernel log read for '$Path'"
        if (-not $log.Success) {
            Write-Log "Reading the kernel log for '$Path' failed ($($log.Reason)), so resets cannot be ruled out" -Severity Warning
            return $result
        }
        $disk = $marks -join '|'
        $trouble = 'reset|disconnect|\berror\b|time-?out|timed out|timing out|abort|offline|failed command|failed result|link down|not responding'
        $found = @($log.StandardOutput -split '\r?\n' | Where-Object { $_ -match $disk -and $_ -match $trouble })
    }
    elseif ($IsWindows -and $Path -match '\A\\\\\.\\PhysicalDrive([0-9]+)\z') {
        $device = "\Device\Harddisk$($Matches[1])\"
        $entries = @()
        try {
            Write-Log "Reading System log disk events for '$Path'" -Severity Verbose
            $entries = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk'; Level = 1, 2, 3; StartTime = $Since.LocalDateTime } -ErrorAction Stop)
            Write-Log "Read $($entries.Count) System log disk events" -Severity Verbose
        }
        catch {
            # Get-WinEvent raises an error for an empty result
            if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') {
                Write-Log "Reading System log disk events for '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return $result
            }
            Write-Log 'The System log has no disk events for this period' -Severity Verbose
        }
        $found = @($entries | Where-Object { $_.Properties.Count -and ([string]$_.Properties[0].Value).StartsWith($device, [StringComparison]::OrdinalIgnoreCase) } |
                Sort-Object TimeCreated |
                ForEach-Object { '{0:s} event {1}: {2}' -f $_.TimeCreated, $_.Id, $_.Message })
    }
    else {
        Write-Log "No system log lookup is available for '$Path'" -Severity Verbose
        return $result
    }

    $result.Success = $true
    $result.Count = $found.Count
    $result.Event = @($found | Select-Object -First $keepLines)
    if ($found.Count) {
        Write-Log "The system log has $($found.Count) reset or I/O error line(s) for '$Path' since $($Since.ToString('s')). First: $($found[0])" -Severity Warning
    }
    else {
        Write-Log "The system log has no resets or I/O errors for '$Path' since $($Since.ToString('s'))" -Severity Verbose
    }
    return $result
}
