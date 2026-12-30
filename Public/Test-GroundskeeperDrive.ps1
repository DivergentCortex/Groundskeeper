function Test-GroundskeeperDrive {
    <#
    .SYNOPSIS
        Tests file read stability, physical-disk readability or USB capacity.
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
        The default mode reads one chosen file repeatedly and compares SHA-256 digests. The
        -WriteVerify mode creates a unique temporary file in an existing directory, writes no
        more than 1024 MiB, verifies the contents, and removes the file. It never writes to a
        raw device or replaces an existing file. -SurfaceScan reads a whole physical disk without
        writing. -CapacityTest writes random test files across an empty USB filesystem, requires
        safe ejection and reconnection, verifies the blocks, and removes its files. A pass covers
        only the bytes tested.
        Repeated file reads may come from operating-system or device caches. These tests do not certify
        media health, uncached performance or future reliability. A counterfeit USB device can
        corrupt its filesystem. Use only disposable, empty media for -CapacityTest.
    .PARAMETER Path
        Existing nonempty regular file for read testing, existing directory for -WriteVerify,
        whole physical disk path for -SurfaceScan, or exact mounted USB filesystem root for
        -CapacityTest.
    .PARAMETER Passes
        Two to ten full reads of a nonempty regular file. Cached reads may contribute.
    .PARAMETER WriteVerify
        Enables the bounded temporary-file write and readback test. This mode writes to the
        selected directory and removes its temporary file after verification.
    .PARAMETER SurfaceScan
        Reads the full reported size of a whole physical disk, stopping at the first incomplete
        range. It opens the device for reading only and may require privileges.
    .PARAMETER CapacityTest
        Tests most of the available capacity of a directly mounted, single-volume USB disk.
        Requires an empty disposable volume, safe ejection and reconnection, and confirmation
        with -EmptyDeviceConfirmed. Preview with -WhatIf.
    .PARAMETER EmptyDeviceConfirmed
        Confirms that the entire selected USB device is empty and disposable. Required to run
        -CapacityTest outside -WhatIf mode.
    .PARAMETER SizeMB
        Temporary-file size in MiB for -WriteVerify. Valid values are 1 through 1024; the default
        is 64 MiB. The target needs this amount plus 256 MiB free.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /mnt/archive/sample.bin -Passes 3

        Reads the selected file three times and compares the SHA-256 digest.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /mnt/archive -WriteVerify -SizeMB 64 -Confirm

        Writes a new temporary file, verifies it, removes it, and asks for confirmation.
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
        One Groundskeeper.DriveTest record. Common fields include TestMode, Path, Status, Success,
        Reason, SizeBytes, BytesWritten, BytesRead, and DurationMilliseconds. Read tests include
        digests and stability; surface scans include the failed byte range; write and capacity
        tests include temporary-file cleanup state. Capacity tests also report verified and
        unverified bytes, suspected false capacity, and mismatched blocks.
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
        [Parameter(Mandatory = $true)]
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

        [Parameter(Mandatory, ParameterSetName = 'SurfaceScan')]
        [switch]$SurfaceScan,

        [Parameter(Mandatory, ParameterSetName = 'CapacityTest')]
        [switch]$CapacityTest,

        [Parameter(ParameterSetName = 'CapacityTest')]
        [switch]$EmptyDeviceConfirmed
    )

    $bytesPerMegabyte = [long]1048576
    if ($PSCmdlet.ParameterSetName -ne 'Read' -and -not $PSBoundParameters[$PSCmdlet.ParameterSetName]) {
        throw 'Explicitly enable the selected drive test mode.'
    }
    if ($SurfaceScan) {
        if (-not $PSCmdlet.ShouldProcess($Path, 'read every addressable byte of the disk')) {
            return [pscustomobject]@{
                RecordType = 'DriveTest'; TestMode = 'SurfaceScan'; Path = $Path; Status = 'NotRun'
                Success = $false; BytesRead = 0L; BytesWritten = 0L
                Reason = if ($WhatIfPreference) { 'WhatIf' } else { 'Declined' }
            }
        }
        $result = Test-KeeperDriveSurface -Path $Path
    }
    elseif ($CapacityTest) {
        $options = @{}
        foreach ($key in 'Confirm','WhatIf') {
            if ($PSBoundParameters.ContainsKey($key)) { $options[$key] = $PSBoundParameters[$key] }
        }
        $result = Test-KeeperDriveCapacity -Path $Path -EmptyDeviceConfirmed:$EmptyDeviceConfirmed @options
    }
    elseif ($WriteVerify) {
        Write-Log "Starting Test-GroundskeeperDrive write verification for '$Path' ($SizeMB MiB)" -Severity Info
        if (-not $PSCmdlet.ShouldProcess($Path, "write and verify a new $SizeMB MiB temporary file")) {
            $status = if ($WhatIfPreference) { 'WhatIf' } else { 'Declined' }
            Write-Log "Test-GroundskeeperDrive write verification was not run for '$Path': $status" -Severity Info
            return [pscustomobject]@{
                RecordType = 'DriveTest'; TestMode = 'WriteVerify'; Path = $Path; Status = 'NotRun'; Success = $false
                PassCount = 1; SizeBytes = [long]$SizeMB * $bytesPerMegabyte; BytesWritten = [long]0; BytesRead = [long]0
                ExpectedHash = $null; ObservedHash = $null; Stable = $false; TemporaryFilePath = $null
                TemporaryFileRemoved = $null; DurationMilliseconds = [long]0; Reason = $status
            }
        }
        $result = Test-KeeperDriveWrite -Path $Path -SizeMB $SizeMB
    }
    else {
        Write-Log "Starting Test-GroundskeeperDrive read verification for '$Path' ($Passes pass(es))" -Severity Info
        $result = Test-KeeperDriveRead -Path $Path -Passes $Passes
    }
    if ($result.Success) {
        Write-Log "Test-GroundskeeperDrive completed: mode=$($result.TestMode), path='$Path', bytes_read=$($result.BytesRead), bytes_written=$($result.BytesWritten), duration_ms=$($result.DurationMilliseconds)" -Severity Success
    }
    else {
        Write-Log "Test-GroundskeeperDrive failed: mode=$($result.TestMode), path='$Path', status=$($result.Status), reason=$($result.Reason), bytes_read=$($result.BytesRead), bytes_written=$($result.BytesWritten), duration_ms=$($result.DurationMilliseconds)" -Severity Warning
    }
    return $result
}
