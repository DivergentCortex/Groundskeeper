function New-KeeperDriveHealthRecord {
    <#
    .SYNOPSIS
        Builds a drive health record with every property the health report can fill.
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
        Windows and Linux report different counters. Both use this record, and a counter the
        system did not supply stays null. Health starts as Unknown.
    .PARAMETER Device
        Identifier the operating system uses for the drive.
    .PARAMETER Source
        Provider the values come from.
    .PARAMETER CheckedAt
        Time of this report.
    .OUTPUTS
        PSCustomObject for one physical drive.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Device,
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][datetime]$CheckedAt
    )

    [pscustomobject]@{
        Device               = $Device
        UniqueId             = $null
        Name                 = $null
        Model                = $null
        BusType              = $null
        SizeBytes            = $null
        HealthStatus         = 'Unknown'
        Reason               = $null
        Message              = $null
        OperationalStatus    = @()
        TemperatureC         = $null
        PowerOnHours         = $null
        PowerCycleCount      = $null
        WearPercent          = $null
        CriticalWarning      = $null
        MediaErrors          = $null
        ReallocatedSectors   = $null
        PendingSectors       = $null
        OfflineUncorrectable = $null
        SmartExitCode        = $null
        Source               = $Source
        CheckedAt            = $CheckedAt
    }
}
