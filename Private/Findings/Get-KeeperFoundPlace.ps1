function Get-KeeperFoundPlace {
    <#
    .SYNOPSIS
        Names the large, old, backup-like, log and copy folders and the huge files a scan measured, so nothing big goes unnamed.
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
        Reads the folder sizes of one scan and lists, always as Investigate, the huge files, the
        folders that are large, old, or named like a backup, log or copy, and the large files
        nobody has written to for a long time. Limits come from the catalog Review settings.
        Drive roots, the home folder, folders that hold the home folder and anything inside an
        already claimed place are never listed, and no byte is counted in two places. When one
        of the three searches fails, it is logged and the others still run.
    .PARAMETER Catalog
        The result of Read-KeeperCatalog.
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan.
    .PARAMETER ClaimedFolder
        Folders of places that already exist; they and everything inside them are left to those places.
    .PARAMETER UsedBytes
        The used space of the scanned drives. The scan total is used when this is zero.
    .EXAMPLE
        Get-KeeperFoundPlace -Catalog $catalog -Scan $scan -ClaimedFolder $claimed -UsedBytes $used

        Returns the places the size and name checks found in the scan.
    .OUTPUTS
        PSCustomObject with Id, Name, Group, Mode, Kind, What, IfGone, Volatility, Cleaner, Source,
        Folder and Measured (Bytes, Length, Files, NewestTicks, or null to use the scan sizes).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Catalog,

        [Parameter(Mandatory = $true)]
        [pscustomobject]$Scan,

        [string[]]$ClaimedFolder = @(),

        [long]$UsedBytes = 0
    )

    if (@($Scan.FolderPath).Count -eq 0) {
        return
    }
    $review = $Catalog.Review
    $used = if ($UsedBytes -gt 0) { $UsedBytes } else { [long]$Scan.TotalBytes }
    $limit = [pscustomobject]@{
        NowTicks          = [datetime]::UtcNow.Ticks
        UsedBytes         = $used
        LargeBytes        = [long][math]::Max([double]$review['ShareMinimumBytes'], [math]::Floor($used * [double]$review['ShareOfDriveUsedPercent'] / 100))
        StaleBytes        = [long]$review['StaleMinimumBytes']
        StaleDays         = [int]$review['StaleDays']
        BackupBytes       = [long]$review['BackupMinimumBytes']
        BackupDays        = [int]$review['BackupMinimumAgeDays']
        LogBytes          = [long]$review['LogFolderBytes']
        CopyBytes         = [long]$review['CopyMinimumBytes']
        HugeFileBytes     = [long]$review['HugeFileBytes']
        HugeFileCount     = [int]$review['LargestFileCount']
        OldFileBytes      = [long]$review['LargeFileListBytes']
        ManyFiles         = [long]$review['ManySmallFilesCount']
        SmallAverageBytes = [long]$review['SmallFileAverageBytes']
        ContainerShare    = [double]$review['ContainerShare']
    }
    $smallest = [long]($limit.LargeBytes, $limit.StaleBytes, $limit.BackupBytes, $limit.LogBytes, $limit.CopyBytes | Measure-Object -Minimum).Minimum
    $map = Get-KeeperFoundFolderMap -Scan $Scan -ClaimedFolder $ClaimedFolder -MinimumBytes $smallest -MinimumFiles $limit.ManyFiles

    $hugeFile = @()
    try {
        Write-Log 'Looking for huge files' -Severity Verbose
        $hugeFile = @(Get-KeeperHugeFilePlace -Scan $Scan -Map $map -Limit $limit)
        Write-Log "Found $($hugeFile.Count) huge file(s)" -Severity Verbose
    }
    catch {
        Write-Log "Huge files are missing from the list, the search failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }

    $largeFolder = @()
    try {
        Write-Log "Checking $($map.Candidate.Count) candidate folder(s), large folder limit $($limit.LargeBytes) byte(s)" -Severity Verbose
        $largeFolder = @(Get-KeeperLargeFolderPlace -Scan $Scan -Map $map -Limit $limit)
        Write-Log "Found $($largeFolder.Count) folder(s) to look at" -Severity Verbose
    }
    catch {
        Write-Log "Large folders are missing from the list, the search failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }

    $oldFile = @()
    try {
        Write-Log 'Looking for old large files' -Severity Verbose
        $oldFile = @(Get-KeeperOldFilePlace -Scan $Scan -Map $map -Limit $limit -ListedPath @(@($hugeFile) + @($largeFolder) | ForEach-Object { $_.Folder }))
        Write-Log "Found $($oldFile.Count) kind(s) of old large file" -Severity Verbose
    }
    catch {
        Write-Log "Old large files are missing from the list, the search failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }

    $hugeFile
    $largeFolder
    $oldFile
}
