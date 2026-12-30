

function Save-KeeperScanHistory {
    <#
    .SYNOPSIS
        Adds this scan to the saved history and keeps only the most recent snapshots.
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
        Builds one snapshot from the findings of a scan: the UTC time, the used and scanned bytes
        and the largest places by Id, name and size. The snapshot is appended to the snapshots
        already read, the list is cut to the newest Keep entries, and the file is replaced through
        a temporary file so a failed write leaves the old history in place.
    .PARAMETER Path
        The history file from Resolve-KeeperHistoryPath.
    .PARAMETER Snapshot
        The snapshots read before this scan.
    .PARAMETER Finding
        The finding records of this scan.
    .PARAMETER UsedBytes
        The used space the drives report.
    .PARAMETER ScannedBytes
        The bytes the scan found.
    .PARAMETER Keep
        How many snapshots stay in the file.
    .PARAMETER PlaceLimit
        How many of the largest places one snapshot keeps.
    .EXAMPLE
        Save-KeeperScanHistory -Path $file -Snapshot $past -Finding $finding -UsedBytes $used -ScannedBytes $scanned

        Writes the history with this scan added.
    .OUTPUTS
        PSCustomObject with Success, Reason, Message, Path and Count (snapshots in the file).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [AllowEmptyCollection()]
        [object[]]$Snapshot = @(),

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Finding,

        [ValidateRange(0, 9223372036854775807)]
        [long]$UsedBytes = 0,

        [ValidateRange(0, 9223372036854775807)]
        [long]$ScannedBytes = 0,

        [ValidateRange(1, 50)]
        [int]$Keep = 5,

        [ValidateRange(1, 5000)]
        [int]$PlaceLimit = 300
    )

    $outcome = [pscustomobject]@{ Success = $false; Reason = ''; Message = ''; Path = $Path; Count = 0 }
    $outcome.Reason = 'HistoryWriteFailed'
    $temporary = "$Path.tmp"
    $folder = [System.IO.Path]::GetDirectoryName($Path)
    $place = @($Finding | Where-Object { $_.Id -and $_.SizeBytes -gt 0 } | Sort-Object { [long]$_.SizeBytes } -Descending | Select-Object -First $PlaceLimit |
            ForEach-Object { [ordered]@{ Id = [string]$_.Id; Name = [string]$_.Name; SizeBytes = [long]$_.SizeBytes } })
    $current = [ordered]@{ Ticks = [datetime]::UtcNow.Ticks; UsedBytes = $UsedBytes; ScannedBytes = $ScannedBytes; Place = $place }
    $kept = @(@($Snapshot) + @($current) | Select-Object -Last $Keep)
    $json = ConvertTo-Json -InputObject ([ordered]@{ Version = 1; Snapshot = $kept }) -Depth 6
    try {
        Write-Log "Creating the scan history folder '$folder' if it is missing" -Severity Verbose
        if ($folder) {
            [void][System.IO.Directory]::CreateDirectory($folder)
        }
        Write-Log "Scan history folder '$folder' is present" -Severity Verbose
    }
    catch {
        $outcome.Message = $_.Exception.Message
        Write-Log "Creating the scan history folder '$folder' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $outcome
    }
    try {
        Write-Log "Writing $($kept.Count) snapshot(s) to '$temporary', then replacing '$Path'" -Severity Verbose
        [System.IO.File]::WriteAllText($temporary, $json, [System.Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $Path -Force -ErrorAction Stop
        $outcome.Success = $true
        $outcome.Reason = ''
        $outcome.Count = $kept.Count
        Write-Log "Saved $($kept.Count) snapshot(s) with $($place.Count) place(s) to '$Path'" -Severity Info
    }
    catch {
        $outcome.Message = $_.Exception.Message
        Write-Log "Saving scan history to '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    if (-not $outcome.Success -and [System.IO.File]::Exists($temporary)) {
        try {
            Write-Log "Removing the unfinished history file '$temporary'" -Severity Verbose
            Remove-Item -LiteralPath $temporary -Force -ErrorAction Stop
            Write-Log "Removed the unfinished history file '$temporary'" -Severity Verbose
        }
        catch {
            Write-Log "Removing the unfinished history file '$temporary' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }
    return $outcome
}
