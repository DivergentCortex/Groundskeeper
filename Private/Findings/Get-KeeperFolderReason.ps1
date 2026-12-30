function Get-KeeperFolderReason {
    <#
    .SYNOPSIS
        Says why one folder deserves a look, or returns nothing when it does not.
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
        A folder can have several reasons. The first one that applies names its kind.
    .PARAMETER Name
        Folder name without its path.
    .PARAMETER Bytes
        Size of the folder and everything in it.
    .PARAMETER NewestTicks
        Last write time of its newest file, zero when unknown.
    .PARAMETER OwnBytes
        Bytes no other listed place holds.
    .PARAMETER OwnFiles
        Files no other listed place holds.
    .PARAMETER Limit
        The limits set by Get-KeeperFoundPlace.
    .OUTPUTS
        Kind, Text and ManySmall.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [Parameter(Mandatory)][long]$Bytes,
        [Parameter(Mandatory)][long]$NewestTicks,
        [Parameter(Mandatory)][long]$OwnBytes,
        [Parameter(Mandatory)][long]$OwnFiles,
        [Parameter(Mandatory)][pscustomobject]$Limit
    )

    $age = if ($NewestTicks -gt 0) { [int][math]::Floor(($Limit.NowTicks - $NewestTicks) / [timespan]::TicksPerDay) } else { -1 }
    $kind = [System.Collections.Generic.List[string]]::new()
    $text = [System.Collections.Generic.List[string]]::new()

    if ($Bytes -ge $Limit.BackupBytes -and $age -ge $Limit.BackupDays -and $Name -match '(^|[^a-z])(backups?|bak|preflight|snapshots?|archives?|dumps?|old)([^a-z]|$)') {
        $kind.Add('Backup or snapshot')
        $text.Add("The name looks like a backup or snapshot and nothing in it changed for $age days.")
    }
    if ($Bytes -ge $Limit.LogBytes -and $Name -match '^(logs?|logging)$') {
        $kind.Add('Log folder')
        $text.Add('A log folder this big usually means a program is writing without a limit.')
    }
    if ($Bytes -ge $Limit.CopyBytes -and $Name -match '(\bcopy\b|\(\d+\)$)') {
        $kind.Add('Copy')
        $text.Add('The name says copy, so it may repeat data held elsewhere.')
    }
    # the backup text already gives the age
    if ($Bytes -ge $Limit.StaleBytes -and $age -ge $Limit.StaleDays -and -not $kind.Contains('Backup or snapshot')) {
        $kind.Add('Old data')
        $text.Add("Nothing in it changed for $age days.")
    }
    if ($Bytes -ge $Limit.LargeBytes) {
        $kind.Add('Large folder')
        $text.Add("It holds $([math]::Round(100.0 * $Bytes / [math]::Max([long]1, $Limit.UsedBytes), 1))% of the used space.")
    }
    $manySmall = $Limit.ManyFiles -gt 0 -and $OwnFiles -ge $Limit.ManyFiles -and ($OwnBytes / $OwnFiles) -lt $Limit.SmallAverageBytes
    if ($manySmall) {
        $kind.Add('Many small files')
        $text.Add("It holds $OwnFiles files averaging $(Format-KeeperSize -DataValue ([long][math]::Floor($OwnBytes / $OwnFiles))), which is slow to scan, copy and back up.")
    }

    if ($kind.Count -gt 0) {
        [pscustomobject]@{ Kind = $kind[0]; Text = $text -join ' '; ManySmall = $manySmall }
    }
}
