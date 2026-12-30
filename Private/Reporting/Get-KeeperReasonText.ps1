function Get-KeeperReasonText {
    <#
    .SYNOPSIS
        Turns a drive check reason code into a plain sentence.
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
        Codes stay on the record for scripts. This text is what a person reads. A code with
        no sentence of its own is still named, so nothing is hidden.
    .PARAMETER Reason
        Reason code from a drive test or health record.
    .PARAMETER Target
        File, folder or drive to name in the sentence.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Reason,
        [AllowEmptyString()][string]$Target
    )

    $noVerdict = "This says nothing about the drive's condition."
    $text = @{
        # any drive test
        WhatIf                          = 'This was a preview. Nothing was read or written.'
        Declined                        = 'You chose not to run this test. Nothing was read or written.'
        ModeDisabled                    = 'The test was switched off on the command line, so nothing ran.'
        PathUnreadable                  = "$Target could not be opened. Check the path and your access to it."
        TestBoundary                    = 'An automated test run may only write inside its own temporary folder.'
        DriveSpaceUnknown               = "The free space at $Target could not be confirmed, so nothing was written."

        # repeated file read
        FileNotFound                    = "$Target is not an existing file."
        NotRegularFile                  = "$Target is a link or a special device, not an ordinary file."
        EmptyFile                       = "$Target is empty, so there was nothing to read."
        ReadFailed                      = "$Target could not be read to the end. The drive may be failing or its connection may have dropped."
        FileSizeChangedDuringRead       = "$Target changed size while it was being read, so the reads cannot be compared."
        ContentChangedBetweenReads      = "$Target returned different data when it was read again. Another program changed the file, or the drive or its connection is unreliable."

        # small write test
        DirectoryNotFound               = "$Target is not an existing folder."
        InsufficientFreeSpace           = "There is not enough free space at $Target. The test always leaves 256 MiB free."
        WriteFailed                     = "The test file could not be written to $Target. Check that you can write there and that the drive is still connected."
        ReadbackFailed                  = "The test file was written, but it could not be read back from $Target."
        ContentMismatch                 = "$Target returned different data from what was written. Do not trust this drive with files you need."
        TemporaryFileCleanupFailed      = 'The data matched, but the temporary file could not be removed. TemporaryFilePath shows where it is.'

        # surface scan
        InvalidSurfaceTarget            = "$Target is not a whole physical disk. Use a path such as /dev/sdb or \\.\PhysicalDrive2."
        DiskMappingUnavailable          = "Windows did not give one clear disk number for $Target, so it was not scanned."
        SurfaceOpenFailed               = "$Target could not be opened. Nothing was read."
        SurfaceAccessDenied             = "Your account cannot open $Target, so nothing was read. $noVerdict"
        SurfaceReadFailed               = "$Target could not be read to the end. Copy the files you need off it before testing further."
        UnexpectedEndOfDevice           = "$Target ended before its reported size."
        DeviceChanged                   = "$Target changed during the scan, so the result cannot be trusted."
        ReaderNotStarted                = "The disk reader could not start, so $Target was not read. $noVerdict"
        ReaderStopped                   = "The scan of $Target was stopped before the end. The drive did not report a read error."

        # capacity test
        UnsafeCapacityTarget            = "$Target cannot be used for a capacity test. It must be the top folder of an empty USB drive."
        EmptyDeviceConfirmationRequired = "The capacity test can destroy data. Add -EmptyDeviceConfirmed only if $Target holds nothing you need."
        CapacityWriteFailed             = "Writing the test files to $Target stopped early. Check that you can write there and that the drive is still connected."
        VolumeChanged                   = "The drive or its contents changed at $Target during the test, so the test stopped."
        ReconnectNotVerified            = "The same drive did not come back at $Target, so the written data was not checked."
        CapacityReadFailed              = "The test files at $Target could not all be read back."
        TestFileChanged                 = "A test file at $Target is missing or was changed, so the test stopped."
        CapacityMismatchOrMediaFailure  = "$Target did not return the data that was written. The drive is failing or its stated size is false."
        CapacityCleanupFailed           = 'The data matched, but some test files could not be removed. TestFilePrefix shows how their names start.'

        # administrator access
        ElevationDeclined               = "Administrator access was declined, so some of $Target was not checked. $noVerdict"
        ElevationFailed                 = "Administrator sign-in did not work, so some of $Target was not checked. $noVerdict"
        ElevationUnavailable            = "$Target needs administrator access and this session cannot ask for it. $noVerdict"
        AdministratorDenied             = "The system refused access to $Target even for an administrator. $noVerdict"

        # health report
        SmartFailure                    = 'The drive reports that it is failing. Copy your files off it now.'
        MediaErrorsReported             = 'The drive has found damaged areas. Back up your files and watch these counts.'
        SmartHistoryWarning             = 'The drive is working now, but it has recorded problems in the past. Keep a backup.'
        SmartAccessDenied               = 'Your account cannot read the health data from this drive.'
        SmartOpenFailed                 = 'The health tool could not open this drive. Some USB adapters do not pass health data on.'
        SmartDataUnavailable            = 'The drive or its USB adapter did not provide health data.'
        SmartQueryIncomplete            = 'The drive answered only part of the health check, so its health is unknown.'
        SmartQueryTimeout               = 'The drive did not answer the health check in time.'
        SmartDataUnparseable            = 'The drive answered the health check with data that could not be understood.'
        SmartToolUnavailable            = 'The health tool smartctl was not found. Install the smartmontools package.'
        'smartctl is not installed'     = 'The health tool smartctl is not installed. Install the smartmontools package.'
        ReliabilityDataUnavailable      = 'Windows did not provide temperature, running hours or wear for this drive.'
        InventoryOnly                   = 'The drive was found, but its health was not checked.'
    }[$Reason]
    if ($text) {
        return $text
    }
    return "The check of $Target did not finish ($Reason)."
}
