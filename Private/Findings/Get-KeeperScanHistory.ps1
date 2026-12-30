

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
        A file that does not exist yet is an empty history, not a failure. A snapshot that is
        missing its time or its places is skipped and counted. A file that is not valid JSON is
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
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            $outcome.Success = $true
            $outcome.Reason = 'NoHistory'
            Write-Log "ScanHistory has no file at '$Path' yet" -Severity Verbose
        }
        else {
            $data = ConvertFrom-Json -InputObject ([System.IO.File]::ReadAllText($Path)) -ErrorAction Stop
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($entry in @($data.Snapshot)) {
                if ($null -eq $entry -or $null -eq $entry.Ticks -or $null -eq $entry.Place) {
                    $outcome.Skipped++; continue 
                }
                $place = @(foreach ($row in @($entry.Place)) {
                        if ($row.Id) {
                            [pscustomobject]@{ Id = [string]$row.Id; Name = [string]$row.Name; SizeBytes = [long]$row.SizeBytes } 
                        }
                    })
                $list.Add([pscustomobject]@{ Ticks = [long]$entry.Ticks; UsedBytes = [long]$entry.UsedBytes; ScannedBytes = [long]$entry.ScannedBytes; Place = $place })
            }
            $outcome.Snapshot = @($list | Sort-Object { $_.Ticks })
            $outcome.Success = $true
            Write-Log "ScanHistory read $($list.Count) snapshot(s) from '$Path', $($outcome.Skipped) skipped" -Severity Verbose
        }
    }
    catch {
        $outcome.Reason = 'HistoryUnreadable'
        $outcome.Message = $_.Exception.Message
        Write-Log "ScanHistory could not read '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    return $outcome
}
