function Get-GroundskeeperDriveHealth {
    <#
    .SYNOPSIS
        Reports available physical-drive health indicators without changing storage.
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
        Reads Windows Storage health and reliability counters when available. On Linux it reads
        SMART data through smartctl when installed. Unknown means the operating system did not
        provide health data; it is not a healthy result.
    .EXAMPLE
        Get-GroundskeeperDriveHealth

        Returns one health record per physical drive.
    .OUTPUTS
        PSCustomObject with device identity, HealthStatus, reliability counters, data source, and check time.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    Write-Log 'Starting Get-GroundskeeperDriveHealth' -Severity Info
    $result = Get-KeeperDriveHealth
    if (-not $result.Success) {
        Write-Log "Get-GroundskeeperDriveHealth could not inventory drives: $($result.Reason)" -Severity Warning
        return
    }
    $result.Drive
    $unknown = @($result.Drive | Where-Object { $_.HealthStatus -eq 'Unknown' }).Count
    Write-Log "Get-GroundskeeperDriveHealth completed: $($result.Drive.Count) physical drive(s), $unknown with unknown health" -Severity Success
}
