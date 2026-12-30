function New-KeeperDriveTestRecord {
    <#
    .SYNOPSIS
        Builds an empty drive test record with every property a drive test can report.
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
        Every test mode returns the same properties in the same order, so results from
        different tests can be filtered, sorted and exported together. A property the mode
        does not measure stays null.
    .PARAMETER TestMode
        Read, WriteVerify, SurfaceScan or CapacityTest.
    .PARAMETER Path
        File, folder or disk the test was asked to use.
    .PARAMETER Reason
        Why the test has not passed yet.
    .OUTPUTS
        PSCustomObject with Status set to NotRun.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$TestMode,
        [AllowEmptyString()][string]$Path,
        [string]$Reason
    )

    [pscustomobject]@{
        RecordType             = 'DriveTest'
        TestMode               = $TestMode
        Path                   = $Path
        Device                 = $null
        Status                 = 'NotRun'
        Success                = $false
        Reason                 = $Reason
        Message                = $null
        SizeBytes              = [long]0
        BytesRead              = [long]0
        BytesWritten           = [long]0
        PassCount              = $null
        ExpectedHash           = $null
        ObservedHash           = $null
        Stable                 = $false
        CacheBypassed          = $null
        AccessDenied           = $false
        FailedRangeStart       = $null
        FailedRangeBytes       = $null
        SystemLogRead          = $null
        SystemLogEventCount    = $null
        SystemLogEvent         = @()
        DiskBytes              = $null
        VolumeBytes            = $null
        VerifiedBytes          = $null
        UnverifiedBytes        = $null
        SuspectedFalseCapacity = $false
        FirstMismatchOffset    = $null
        MismatchedBlocks       = $null
        TemporaryFilePath      = $null
        TestFilePrefix         = $null
        TemporaryFileRemoved   = $null
        DurationMilliseconds   = [long]0
    }
}
