function Test-GroundskeeperDrive {
    <#
    .SYNOPSIS
        Checks repeat-read stability or explicitly writes and verifies a temporary test file.
    .DESCRIPTION
        The default mode reads one chosen file repeatedly and compares SHA-256 digests. The
        -WriteVerify mode creates a unique temporary file in an existing directory, writes no
        more than 1024 MiB, verifies the contents, and removes the file. It never writes to a
        raw device or replaces an existing file. A pass covers only the bytes tested.
        Neither mode certifies physical media, uncached performance or full flash capacity.
    .PARAMETER Path
        Existing file for read testing, or existing directory with -WriteVerify.
    .PARAMETER Passes
        Two to ten full reads of a nonempty regular file. Cached reads may contribute.
    .PARAMETER WriteVerify
        Enables the temporary-file write test. This is the only mode that writes to the target drive.
    .PARAMETER SizeMB
        Temporary-file size in MiB for -WriteVerify. The default is 64 MiB.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /mnt/archive/sample.bin -Passes 3

        Reads the selected file three times and compares the SHA-256 digest.
    .EXAMPLE
        Test-GroundskeeperDrive -Path /mnt/archive -WriteVerify -SizeMB 64 -Confirm

        Writes a new temporary file, verifies it, removes it, and asks for confirmation.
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
        [int]$SizeMB = 64
    )

    $bytesPerMegabyte = [long]1048576
    if ($WriteVerify) {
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
