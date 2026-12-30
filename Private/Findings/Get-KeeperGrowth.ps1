function Get-KeeperGrowth {
    <#
    .SYNOPSIS
        Lists the places that grew fastest since the last saved scan.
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
        Compares each place of this scan with the same Id in the newest saved snapshot and returns
        one record for each place that gained at least 1 MiB, fastest first by bytes gained a day.
        Each record carries the change in bytes, the change in percent and the days between the two
        scans. An interval shorter than an hour counts as an hour, so two scans a minute apart do
        not report an absurd rate. With no saved snapshot there is nothing to compare and nothing
        is returned.
    .PARAMETER Finding
        The finding records of this scan.
    .PARAMETER Snapshot
        The snapshots read by Get-KeeperScanHistory, which has checked their times and sizes.
    .PARAMETER Top
        The most records returned.
    .EXAMPLE
        Get-KeeperGrowth -Finding $finding -Snapshot $past.Snapshot

        Returns the fastest growing places since the last scan.
    .OUTPUTS
        PSCustomObject typed Groundskeeper.Growth and Groundskeeper.StorageRow with RecordType, Group,
        Id, Name, SizeBytes, ChangeBytes, ChangePercent, Days, PerDayBytes, AgeDays, Status and Why.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Finding,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Snapshot,

        [ValidateRange(1, 100)]
        [int]$Top = 10
    )

    if ($Snapshot.Count -eq 0) {
        return
    }
    $minimumChange = 1MB
    $oneHour = 1.0 / 24.0

    $last = @($Snapshot | Sort-Object { [long]$_.Ticks })[-1]
    $before = @{}
    foreach ($row in @($last.Place)) {
        $before[[string]$row.Id] = [long]$row.SizeBytes
    }
    $days = ([datetime]::UtcNow.Ticks - [long]$last.Ticks) / [double][timespan]::TicksPerDay
    $span = [math]::Max($days, $oneHour)
    $shownDays = [math]::Round($days, 1)
    $since = [datetime]::new([long]$last.Ticks, [System.DateTimeKind]::Utc).ToLocalTime().ToString('yyyy-MM-dd')

    $grown = foreach ($item in $Finding) {
        if (-not $item.Id -or -not $before.ContainsKey([string]$item.Id)) {
            continue
        }
        $old = $before[[string]$item.Id]
        $change = [long]$item.SizeBytes - $old
        if ($change -ge $minimumChange) {
            [pscustomobject]@{ Item = $item; Change = $change; Before = $old; PerDay = [long]($change / $span) }
        }
    }

    foreach ($entry in @($grown | Sort-Object PerDay -Descending | Select-Object -First $Top)) {
        $changeText = Format-KeeperSize -DataValue $entry.Change
        $sentence = "$($entry.Item.Name) grew by $changeText in $shownDays day(s) since the scan on $since, about $(Format-KeeperSize -DataValue $entry.PerDay) a day."
        $record = [pscustomobject]@{
            RecordType    = 'Growth'
            Group         = 'Growing'
            Id            = [string]$entry.Item.Id
            Name          = [string]$entry.Item.Name
            SizeBytes     = [long]$entry.Item.SizeBytes
            ChangeBytes   = $entry.Change
            ChangePercent = if ($entry.Before -gt 0) { [math]::Round(100.0 * $entry.Change / $entry.Before, 1) } else { $null }
            Days          = $shownDays
            PerDayBytes   = $entry.PerDay
            AgeDays       = $entry.Item.AgeDays
            Status        = "+$changeText"
            What          = $sentence
            IfGone        = ''
            Why           = $sentence
        }
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.Growth')
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        $record
    }
    Write-Log "Growth compared $($Finding.Count) place(s) with the scan from $since" -Severity Verbose
}
