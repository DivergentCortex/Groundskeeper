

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
        The snapshots read from the history file.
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

    $minimumChange = 1048576
    $minimumDays = 1.0 / 24.0
    if (@($Snapshot).Count -eq 0) {
        return 
    }
    try {
        $last = @($Snapshot | Sort-Object { [long]$_.Ticks })[-1]
        $before = @{}
        foreach ($row in @($last.Place)) {
            $before[[string]$row.Id] = [long]$row.SizeBytes 
        }
        $days = ([datetime]::UtcNow.Ticks - [long]$last.Ticks) / [double][TimeSpan]::TicksPerDay
        $span = [math]::Max($days, $minimumDays)
        $since = [datetime]::new([long]$last.Ticks, [System.DateTimeKind]::Utc).ToLocalTime().ToString('yyyy-MM-dd')
        $grown = foreach ($item in $Finding) {
            if (-not $item.Id -or -not $before.ContainsKey([string]$item.Id)) {
                continue 
            }
            $change = [long]$item.SizeBytes - $before[[string]$item.Id]
            if ($change -lt $minimumChange) {
                continue 
            }
            [pscustomobject]@{ Item = $item; Change = $change; Before = $before[[string]$item.Id]; PerDay = [long]($change / $span) }
        }
        foreach ($entry in @($grown | Sort-Object { $_.PerDay } -Descending | Select-Object -First $Top)) {
            $percent = if ($entry.Before -gt 0) {
                [math]::Round(100.0 * $entry.Change / $entry.Before, 1) 
            }
            else {
                $null 
            }
            $shown = [math]::Round($days, 1)
            $sentence = "$($entry.Item.Name) grew by $(Format-KeeperSize -DataValue $entry.Change) in $shown day(s) since the scan on $since, about $(Format-KeeperSize -DataValue $entry.PerDay) a day."
            $record = [pscustomobject]@{
                RecordType    = 'Growth'
                Group         = 'Growing'
                Id            = [string]$entry.Item.Id
                Name          = [string]$entry.Item.Name
                SizeBytes     = [long]$entry.Item.SizeBytes
                ChangeBytes   = $entry.Change
                ChangePercent = $percent
                Days          = $shown
                PerDayBytes   = $entry.PerDay
                AgeDays       = $entry.Item.AgeDays
                Status        = "+$(Format-KeeperSize -DataValue $entry.Change)"
                What          = $sentence
                IfGone        = ''
                Why           = $sentence
            }
            $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.Growth')
            $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
            $record
        }
        Write-Log "Growth compared $(@($Finding).Count) place(s) with the scan from $since" -Severity Verbose
    }
    catch {
        Write-Log "Growth could not compare with the saved scan: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
}
