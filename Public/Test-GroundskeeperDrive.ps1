function Test-GroundskeeperDrive {
    <#
    .SYNOPSIS
        Check drive health, investigate read errors or verify an empty USB drive.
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
        Run without arguments to see the drives. Match the model and size, choose a
        number or A for all, then choose a check. Q or an empty answer cancels.
        With redirected input, use -All or provide a path to request a specific test.
        Otherwise the command lists drives without prompting.

        H checks for warnings reported by the drive. Start here if unsure. Unknown
        means the system could not establish health from the available data.
        S reads the whole disk and stops at the first unreadable range. Use it when
        files fail to copy. It may take hours and stress failing hardware. Recover
        important data before starting. Neither menu choice writes to the drive.

        A file path alone tests repeat reads. WriteVerify tests a small sample.
        CapacityTest checks whether data survives across most of an empty USB disk.
        Both write modes can corrupt existing data on counterfeit or faulty media,
        even when writing new files. Never run either on suspect media holding data
        you need. Preview the target with -WhatIf before authorizing a write.

        Start PowerShell normally, not with sudo. When your account cannot open a disk, the
        command asks once and then runs only the disk reader through sudo on Linux or a UAC
        prompt on Windows. The write tests always run as you. Running the whole module under
        sudo leaves log files owned by root in the logs folder, and later normal runs cannot
        write to them.

        The screen shows a short table. Use Format-List * to see every property.
    .PARAMETER List
        Show Device, Name, Model, BusType and SizeBytes without querying SMART.
        On Windows a Storage device ID may differ from a PhysicalDrive number.
    .PARAMETER All
        Report health for every disk. Add -SurfaceScan for read-only scans.
        Write modes require one explicit path and cannot be combined with -All.
    .PARAMETER Path
        Existing nonempty regular file for read testing, existing directory for -WriteVerify,
        whole physical disk path for -SurfaceScan, or exact mounted USB filesystem root for
        -CapacityTest.
    .PARAMETER Passes
        Number of reads of the same nonempty regular file, from 2 to 10. Defaults to 2.
        SHA-256 digests and lengths must match. Cached reads can contribute.
    .PARAMETER WriteVerify
        Enables the bounded temporary-file write and readback test. This mode writes to the
        selected directory, flushes random data and verifies it after reopening the file.
        The read goes past the system's memory cache to the drive where the filesystem allows
        it. CacheBypassed is false when it did not, and a pass then does not prove that the
        drive returned the data. A few filesystems, such as ZFS, may accept the request and
        still answer from memory.
        Linked directories are refused. A matching sample cannot verify full capacity.
    .PARAMETER SurfaceScan
        Reads the full reported size of a whole physical disk, stopping at the first incomplete
        range. Raw access may require elevation. Omit Path to choose a drive interactively.
        The system retries a dropped connection by itself, so the scan also checks the system
        log for resets and I/O errors of that disk. Any of those means the scan does not pass.
        When the log cannot be read, SystemLogRead is false and the message says so. Reading
        the Linux kernel log usually needs membership of the adm or systemd-journal group.
        A successful read cannot establish that the device stores distinct data at each address.
    .PARAMETER CapacityTest
        Tests most of the available capacity of a directly mounted, single-volume USB disk.
        Requires an empty disposable volume, safe ejection and reconnection, and confirmation
        with -EmptyDeviceConfirmed. Hidden files and system folders count as contents.
        The one exception is the empty lost+found folder of a new ext4 drive. When only an
        administrator can look inside it, the test stops and shows how to check it.
        At least 90 percent of the reported disk must be testable. Run PowerShell from
        another disk. Eject safely when prompted, wait for removal detection and reconnect
        at the same path within ten minutes. Keep this session open for verification.
    .PARAMETER EmptyDeviceConfirmed
        Confirms that the entire selected USB device is empty and disposable. Required to run
        -CapacityTest outside -WhatIf mode.
    .PARAMETER SizeMB
        Temporary-file size in MiB for -WriteVerify. Valid values are 1 through 1024; the default
        is 64 MiB. The target needs this amount plus 256 MiB free.
    .EXAMPLE
        Test-GroundskeeperDrive

        Choose a drive and press H for a quick check or S to investigate read errors.
    .EXAMPLE
        Test-GroundskeeperDrive -List

        Match the device, model and size before selecting a target.
    .EXAMPLE
        Test-GroundskeeperDrive -All

        Get a health report for every detected drive without starting a surface scan.
    .EXAMPLE
        Test-GroundskeeperDrive -All -SurfaceScan -WhatIf

        Previews the full read-only scan without opening the disks.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /mnt/archive/sample.bin -Passes 3

        Reads the selected file three times and compares the SHA-256 digest.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /mnt/archive -WriteVerify -SizeMB 64 -WhatIf

        Preview a 64 MiB write. Only remove -WhatIf after checking the target and risk.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /dev/sdb -SurfaceScan

        Reads a Linux disk. On Windows use a device path such as '\\.\PhysicalDrive2'.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /media/usb -CapacityTest -WhatIf

        Previews capacity testing. A live test also requires -EmptyDeviceConfirmed.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /media/usb -CapacityTest -EmptyDeviceConfirmed -Confirm

        Runs the capacity check on an empty, disposable USB volume after explicit confirmation.
        The command asks for safe ejection and reconnection before verifying the data.
    .OUTPUTS
        PSCustomObject. Inventory and health modes return a record per drive. Every media
        test returns the same properties, and those a test does not measure are empty.
        Message says in plain words what the result means. Scripts check Status, Success
        and Reason. NotRun means no result was established.
        Compare BytesRead and BytesWritten with SizeBytes. For surface failures check
        FailedRangeStart, FailedRangeBytes, SystemLogRead, SystemLogEventCount and
        SystemLogEvent. For capacity checks only VerifiedBytes
        passed comparison. SuspectedFalseCapacity can also indicate a media fault.
        If TemporaryFileRemoved is false, inspect TemporaryFilePath or TestFilePrefix.
        A cancelled picker or declined batch can return no records.
    .NOTES
        Read and surface-scan modes do not write to the target. Write verification creates one
        bounded file and requires at least its size plus 256 MiB free. Capacity testing writes
        extensively and can destroy data on counterfeit devices; only use an empty disposable
        USB drive. SupportsShouldProcess provides -WhatIf and confirmation.
    .INPUTS
        None. Path is supplied as a parameter and is not accepted from the pipeline.
    .LINK
        Get-GroundskeeperDriveHealth
    .LINK
        Get-Groundskeeper
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High', DefaultParameterSetName = 'Read')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Inventory')]
        [switch]$List,

        [Parameter(Mandatory, ParameterSetName = 'All')]
        [switch]$All,

        [Parameter(ParameterSetName = 'Read')]
        [Parameter(ParameterSetName = 'SurfaceScan')]
        [Parameter(Mandatory, ParameterSetName = 'WriteVerify')]
        [Parameter(Mandatory, ParameterSetName = 'CapacityTest')]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(ParameterSetName = 'Read')]
        [ValidateRange(2, 10)]
        [int]$Passes = 2,

        [Parameter(Mandatory = $true, ParameterSetName = 'WriteVerify')]
        [switch]$WriteVerify,

        [Parameter(ParameterSetName = 'WriteVerify')]
        [ValidateRange(1, 1024)]
        [int]$SizeMB = 64,

        [Parameter(ParameterSetName = 'All')]
        [Parameter(Mandatory, ParameterSetName = 'SurfaceScan')]
        [switch]$SurfaceScan,

        [Parameter(Mandatory, ParameterSetName = 'CapacityTest')]
        [switch]$CapacityTest,

        [Parameter(ParameterSetName = 'CapacityTest')]
        [switch]$EmptyDeviceConfirmed
    )

    if ($PSCmdlet.ParameterSetName -notin 'Read','Inventory' -and -not $PSBoundParameters[$PSCmdlet.ParameterSetName]) {
        Write-Log "Drive test on '$Path' refused because mode '$($PSCmdlet.ParameterSetName)' was explicitly disabled" -Severity Warning
        return New-KeeperDriveTestRecord -TestMode $PSCmdlet.ParameterSetName -Path $Path -Reason ModeDisabled |
            Complete-KeeperDriveRecord -TypeName Groundskeeper.DriveTest
    }
    if (-not $Path) {
        if ($PSBoundParameters.ContainsKey('Passes')) {
            Write-Log 'Repeated reads require a file path with -Passes' -Severity Warning -WriteBackToHost $true
            return
        }
        $options = @{}
        foreach ($key in 'Confirm','WhatIf') {
            if ($PSBoundParameters.ContainsKey($key)) {
                $options[$key] = $PSBoundParameters[$key]
            }
        }
        Invoke-KeeperDriveSelection -List:$List -All:$All -SurfaceScan:$SurfaceScan @options
        return
    }
    $notRun = if ($WhatIfPreference) { 'WhatIf' } else { 'Declined' }
    if ($SurfaceScan) {
        Write-Log "Read-only surface scan of '$Path' can take hours and stress a failing drive. Recover important data first." -Severity Warning -WriteBackToHost $true
        Write-Log "Starting read-only surface scan of '$Path'" -Severity Info
        $result = if ($PSCmdlet.ShouldProcess($Path, 'read every addressable byte of the disk')) {
            Test-KeeperDriveSurface -Path $Path
        }
        else {
            New-KeeperDriveTestRecord -TestMode SurfaceScan -Path $Path -Reason $notRun
        }
    }
    elseif ($CapacityTest) {
        Write-Log "Capacity testing fills most of '$Path'. Counterfeit media can destroy existing data. Only use an empty disposable USB disk." -Severity Warning -WriteBackToHost $true
        Write-Log "Starting USB capacity checks at '$Path'" -Severity Info
        $options = @{}
        foreach ($key in 'Confirm','WhatIf') {
            if ($PSBoundParameters.ContainsKey($key)) { $options[$key] = $PSBoundParameters[$key] }
        }
        $result = Test-KeeperDriveCapacity -Path $Path -EmptyDeviceConfirmed:$EmptyDeviceConfirmed @options
    }
    elseif ($WriteVerify) {
        Write-Log "This writes $SizeMB MiB to '$Path'. Counterfeit or failing media can corrupt existing files. Use disposable media if authenticity is uncertain." -Severity Warning -WriteBackToHost $true
        Write-Log "Starting Test-GroundskeeperDrive write verification for '$Path' ($SizeMB MiB)" -Severity Info
        $result = if ($PSCmdlet.ShouldProcess($Path, "write and verify a new $SizeMB MiB temporary file")) {
            Test-KeeperDriveWrite -Path $Path -SizeMB $SizeMB
        }
        else {
            New-KeeperDriveTestRecord -TestMode WriteVerify -Path $Path -Reason $notRun
        }
    }
    else {
        Write-Log "Starting Test-GroundskeeperDrive read verification for '$Path' ($Passes pass(es))" -Severity Info
        $result = Test-KeeperDriveRead -Path $Path -Passes $Passes
    }
    if ($result.Reason -in 'WhatIf', 'Declined') {
        Write-Log "Skipped $($result.TestMode) for '$Path' ($($result.Reason))" -Severity Info
    }
    elseif ($result.Success) {
        Write-Log "Test-GroundskeeperDrive completed: mode=$($result.TestMode), path='$Path', bytes_read=$($result.BytesRead), bytes_written=$($result.BytesWritten), duration_ms=$($result.DurationMilliseconds)" -Severity Success
    }
    else {
        Write-Log "Test-GroundskeeperDrive failed: mode=$($result.TestMode), path='$Path', status=$($result.Status), reason=$($result.Reason), bytes_read=$($result.BytesRead), bytes_written=$($result.BytesWritten), duration_ms=$($result.DurationMilliseconds)" -Severity Warning
    }
    return $result | Complete-KeeperDriveRecord -TypeName Groundskeeper.DriveTest
}
