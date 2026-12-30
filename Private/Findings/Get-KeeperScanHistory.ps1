function Get-KeeperScanHistory {
    <#
    .SYNOPSIS
        Reads the saved scan snapshots from the history file.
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
        A file that does not exist yet is an empty history, not a failure. A snapshot without a
        valid time or without places is skipped and counted. A file that is not valid JSON is
        reported as unreadable and returns no snapshots.
    .PARAMETER Path
        The history file from Resolve-KeeperHistoryPath.
    .EXAMPLE
        Get-KeeperScanHistory -Path $file

        Returns the saved snapshots, oldest first.
    .OUTPUTS
        PSCustomObject with Success, Reason, Message, Skipped and Snapshot; each snapshot has
        Ticks (UTC), UsedBytes, ScannedBytes and Place (Id, Name, SizeBytes).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $outcome = [pscustomobject]@{ Success = $false; Reason = ''; Message = ''; Skipped = 0; Snapshot = @() }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $outcome.Success = $true
        $outcome.Reason = 'NoHistory'
        Write-Log "ScanHistory has no file at '$Path' yet" -Severity Verbose
        return $outcome
    }

    try {
        Write-Log "Reading scan history from '$Path'" -Severity Verbose
        $text = [System.IO.File]::ReadAllText($Path)
        Write-Log "Read $($text.Length) character(s) of scan history from '$Path'" -Severity Verbose
    }
    catch {
        $outcome.Reason = 'HistoryUnreadable'
        $outcome.Message = $_.Exception.Message
        Write-Log "ScanHistory could not read '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $outcome
    }
    try {
        Write-Log "Parsing scan history from '$Path'" -Severity Verbose
        $data = ConvertFrom-Json -InputObject $text -ErrorAction Stop
        Write-Log "Parsed scan history from '$Path'" -Severity Verbose
    }
    catch {
        $outcome.Reason = 'HistoryUnreadable'
        $outcome.Message = $_.Exception.Message
        Write-Log "ScanHistory in '$Path' is not valid JSON: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $outcome
    }

    $list = foreach ($entry in @($data.Snapshot)) {
        # a missing or unreadable time becomes zero or null, and neither is a scan time
        $ticks = $entry.Ticks -as [long]
        if (-not $ticks -or $ticks -lt 0 -or $ticks -gt [datetime]::MaxValue.Ticks -or $null -eq $entry.Place) {
            $outcome.Skipped++
            continue
        }
        $place = foreach ($row in @($entry.Place)) {
            $size = $row.SizeBytes -as [long]
            if ($row.Id -and $null -ne $size) {
                [pscustomobject]@{ Id = [string]$row.Id; Name = [string]$row.Name; SizeBytes = $size }
            }
        }
        [pscustomobject]@{
            Ticks        = $ticks
            UsedBytes    = [long]($entry.UsedBytes -as [long])
            ScannedBytes = [long]($entry.ScannedBytes -as [long])
            Place        = @($place)
        }
    }
    $outcome.Snapshot = @($list | Sort-Object Ticks)
    $outcome.Success = $true
    Write-Log "ScanHistory read $($outcome.Snapshot.Count) snapshot(s) from '$Path', $($outcome.Skipped) skipped" -Severity Verbose
    return $outcome
}
