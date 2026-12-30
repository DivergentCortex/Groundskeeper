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

        Start here for a quick check. Healthy means the available indicators did not
        flag a problem. Warning can mean recorded errors or past SMART warnings.
        Unhealthy means a current fault was reported. Preserve important files before
        running a lengthy test on a suspect drive.
        Unknown means evidence was missing or incomplete. Check Source and Reason,
        device permissions and USB adapter support. Missing counters are not zero.
        A successful inventory can contain unhealthy drives. This report cannot
        establish that every byte is readable or that the stated capacity is real.

        Start PowerShell normally, not with sudo. When a drive refuses your account, the
        command asks once and then reads the health data through sudo on Linux or a UAC
        prompt on Windows. Running the whole module under sudo leaves log files owned by
        root in the logs folder, and later normal runs cannot write to them.

        The screen shows a short table. Use Format-List * to see every property.
    .EXAMPLE
        Get-GroundskeeperDriveHealth

        Returns one health record per discovered physical drive.
    .EXAMPLE
        Get-GroundskeeperDriveHealth | Select-Object Device, Model, HealthStatus, TemperatureC, PowerOnHours

        Show the model, temperature and running hours where the drive supplies them.
    .EXAMPLE
        Get-GroundskeeperDriveHealth | Where-Object HealthStatus -ne Healthy |
            Select-Object Device, HealthStatus, Source, Reason, PendingSectors, MediaErrors

        Review warnings and drives with missing data. Pending sectors are waiting for
        a read problem to be resolved. MediaErrors counts reported media errors.
    .OUTPUTS
        One PSCustomObject per drive with Device, Name, Model, BusType, SizeBytes, HealthStatus,
        OperationalStatus, TemperatureC, PowerOnHours, PowerCycleCount, WearPercent, Source,
        CheckedAt, the SMART counters, Reason and Message. Message says in plain words what
        the result means. Reason is the matching code for scripts and is empty for a healthy
        drive. A counter the drive did not supply is empty.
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
    $result.Drive | Complete-KeeperDriveRecord -TypeName Groundskeeper.DriveHealth
    $unknown = @($result.Drive | Where-Object { $_.HealthStatus -eq 'Unknown' }).Count
    Write-Log "Get-GroundskeeperDriveHealth completed: $($result.Drive.Count) physical drive(s), $unknown with unknown health" -Severity Success
}
