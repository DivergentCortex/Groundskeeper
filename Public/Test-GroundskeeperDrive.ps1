function Test-GroundskeeperDrive {
    <#
    .SYNOPSIS
        Tests file stability, whole-disk readability or USB storage integrity.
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
        raw device or replaces an existing file. A pass covers only the bytes tested.
        -SurfaceScan opens a whole physical disk read-only. -CapacityTest writes across an
        empty USB filesystem and requires safe ejection and reconnection before readback.
        A counterfeit device can corrupt its filesystem. Use only disposable empty media.
    .PARAMETER Path
        Existing file, directory for -WriteVerify, physical disk for -SurfaceScan,
        or exact USB mount root for -CapacityTest.
    .PARAMETER Passes
        Two to ten full reads of a nonempty regular file. Cached reads may contribute.
    .PARAMETER WriteVerify
        Enables the temporary-file write test.
    .PARAMETER SurfaceScan
        Reads every addressable byte, stopping at the first incomplete range. May require privileges.
    .PARAMETER CapacityTest
        Checks the usable capacity of a dedicated empty USB disk. Preview with -WhatIf.
    .PARAMETER EmptyDeviceConfirmed
        Confirms this entire device is disposable and contains no needed data.
    .PARAMETER SizeMB
        Temporary-file size in MiB for -WriteVerify. The default is 64 MiB.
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
    .OUTPUTS
        One Groundskeeper.DriveTest record with status, byte counts, digests, duration, and cleanup result.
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
