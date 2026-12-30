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
        Inventories physical drives and reports the health data exposed by the operating system.
        Windows uses Storage health and reliability counters when available, then falls back to
        disk inventory with unknown health. Linux identifies physical block devices through sysfs
        and reads SMART data through smartctl when installed. The command does not start a long
        SMART self-test and does not change drive contents.
    .EXAMPLE
        Get-GroundskeeperDriveHealth

        Returns one health record per discovered physical drive.
    .EXAMPLE
        Get-GroundskeeperDriveHealth | Select-Object Device, Model, HealthStatus, TemperatureC, PowerOnHours

        Displays common health indicators while retaining the complete records for other consumers.
    .OUTPUTS
        One PSCustomObject per drive with Device, Name, Model, BusType, SizeBytes, HealthStatus,
        OperationalStatus, TemperatureC, PowerOnHours, PowerCycleCount, WearPercent, Source,
        CheckedAt, and any available platform-specific SMART counters or Reason.
    .NOTES
        Unknown means health information was unavailable, not that the drive is healthy. Windows
        disk inventory alone cannot establish health. On Linux, smartctl must be installed and
        the device must expose SMART data. USB adapters may report identity and capacity without
        exposing those data.
    .INPUTS
        None. This command does not accept pipeline input.
    .LINK
        Get-Groundskeeper
    .LINK
        Test-GroundskeeperDrive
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
