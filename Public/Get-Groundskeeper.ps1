
function Get-Groundskeeper {
    <#
    .SYNOPSIS
        Scans this machine for storage that can be cleaned and reports it, largest first.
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
        With nothing after it, Get-Groundskeeper measures the places it knows about and returns
        one record per place in two groups: Safe to clean, which the owning program rebuilds or
        downloads again by itself, and Investigate, which only a person can judge. Each record has a
        plain name, one line on what it is and one on what happens if it goes, its size in raw
        bytes, how old its newest file is and its status. Records come largest first inside each
        group, followed by one total per group and the free space of every drive. Nothing is
        changed; Invoke-Groundskeeper does the cleaning.
    .PARAMETER Investigate
        Looks inside one place instead: a folder path, or words from the name, id or path of a place
        in the list. It returns an overview, the largest sub-folders, the largest files and the biggest
        kinds of file, with raw sizes and ages. Nothing is changed.
    .PARAMETER Tree
        Prints a folder tree instead: largest first at every level in the Get-DowserMap layout, each
        place on the cleanup list marked [safe to clean] or [investigate], with the totals under it.
    .PARAMETER Html
        Writes a self-contained HTML report instead: header totals, the cleanup list, a box that builds
        the Invoke-Groundskeeper command from the ticked places, a treemap, the collapsible folder tree
        with the cleanup places marked, the drives and what the scan skipped. Nothing is changed and
        the page loads nothing from outside.
    .PARAMETER OutFile
        The file -Html writes; the name must end in .html or .htm. The default is a time-stamped file in
        the ReportFolder set in Config/Settings.psd1, which is the reports folder inside the Groundskeeper
        folder unless changed. The folder is created when it is missing.
    .PARAMETER Path
        The folder the tree or the HTML report maps. The default is the home folder.
    .PARAMETER MaxDepth
        The deepest level the tree lists; 0 lists only the folder's immediate contents.
    .PARAMETER Top
        The most folders, and the most large files, the tree lists in one folder before it folds the rest into one line.
    .PARAMETER Show
        What each bracket of the tree shows: Size, Count (files) or Modified (age of the newest file).
    .PARAMETER Ascii
        Draws the tree with plain ASCII characters.
    .PARAMETER NoColor
        Draws the tree without colour.
    .PARAMETER CatalogPath
        The storage catalog used by the machine scan.
    .PARAMETER SettingsPath
        The settings file that names the default report folder. The default is Config/Settings.psd1.
    .PARAMETER HistoryPath
        The file that keeps the last five scans so the default report can name the fastest growing
        places. The default is scans.json in the Groundskeeper folder under XDG_STATE_HOME (or
        .local/state in the home folder), and under LOCALAPPDATA on Windows. A Pester run only uses a
        file inside its test drive.
    .EXAMPLE
        Get-Groundskeeper

        Lists what can be cleaned on this machine, largest first, with totals and drive space.
    .EXAMPLE
        Get-Groundskeeper -Investigate ~/Downloads

        Looks inside one folder: an overview, its largest sub-folders and files and its biggest kinds of file.
    .EXAMPLE
        Get-Groundskeeper -Tree -MaxDepth 2

        Prints the home folder two levels down, largest first, with the cleanup places marked.
    .EXAMPLE
        Get-Groundskeeper -Html -OutFile ~/keeper.html

        Writes the HTML report for the home folder and returns one record naming the file.
    .EXAMPLE
        Get-Groundskeeper -Html

        Writes the report into the reports folder and prints the full path of the file on screen.
    .OUTPUTS
        PSCustomObject (Groundskeeper.StorageFinding, Groundskeeper.StorageTotal, Groundskeeper.DriveSpace or Groundskeeper.HtmlReport).
        With -Tree: System.String lines.
    .INPUTS
        None. This command does not accept pipeline input.
    .LINK
        Invoke-Groundskeeper
    .LINK
        Show-Groundskeeper
    .LINK
        Get-GroundskeeperDriveHealth
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Investigate,
        [switch]$Tree,
        [switch]$Html,
        [ValidateNotNullOrEmpty()]
        [string]$OutFile,
        [ValidateNotNullOrEmpty()]
        [string]$Path,
        [Alias('Max')]
        [ValidateRange(0, 64)]
        [int]$MaxDepth = 3,
        [ValidateRange(1, 100000)]
        [int]$Top = 12,
        [ValidateSet('Size', 'Modified', 'Count')]
        [string[]]$Show = @('Size'),
        [switch]$Ascii,
        [switch]$NoColor,
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),
        [ValidateNotNullOrEmpty()]
        [string]$SettingsPath,
        [ValidateNotNullOrEmpty()]
        [string]$HistoryPath
    )

    Write-Log "Starting Get-Groundskeeper (catalog='$CatalogPath')" -Severity Info
    if ($PSBoundParameters.ContainsKey('Investigate')) {
        $looked = Get-KeeperInvestigation -Target $Investigate -Top $Top -CatalogPath $CatalogPath
        if ($looked.Success) {
            $looked.Record
            Write-Log "Get-Groundskeeper completed: looked inside '$Investigate', $(@($looked.Record).Count) record(s)" -Severity Success
        }
        else {
            Write-Log "Get-Groundskeeper could not look inside '$Investigate': $($looked.Message)" -Severity Warning 
        }
        return
    }
    if ($Tree) {
        $mapArgument = @{ MaxDepth = $MaxDepth; Top = $Top; Show = $Show; CatalogPath = $CatalogPath; EmitSummary = $true; Ascii = $Ascii; NoColor = $NoColor }
        if ($PSBoundParameters.ContainsKey('Path')) {
            $mapArgument['Path'] = $Path 
        }
        Get-KeeperMap @mapArgument
        return
    }
    if ($Html) {
        $reportArgument = @{ MaxDepth = $MaxDepth; Top = $Top; CatalogPath = $CatalogPath }
        if ($PSBoundParameters.ContainsKey('Path')) {
            $reportArgument['Path'] = $Path 
        }
        if ($PSBoundParameters.ContainsKey('OutFile')) {
            $reportArgument['OutFile'] = $OutFile 
        }
        if ($PSBoundParameters.ContainsKey('SettingsPath')) {
            $reportArgument['SettingsPath'] = $SettingsPath 
        }
        $written = Get-KeeperHtmlReport @reportArgument
        if ($written.Success) {
            $written.Report
            Write-Host "Report saved to: $($written.Report.Path)"
            try {
                Write-Host "Open it with: $(([System.Uri]$written.Report.Path).AbsoluteUri)" 
            }
            catch {
                Write-Log "Get-Groundskeeper could not build a link for '$($written.Report.Path)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning 
            }
            Write-Log "Get-Groundskeeper completed: HTML report '$($written.Report.Path)'" -Severity Success
        }
        else {
            Write-Log "Get-Groundskeeper wrote no HTML report: $($written.Reason)" -Severity Warning 
        }
        return
    }

    $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath
    if ($found.Reason -like 'ScanIncomplete*' -or $found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems') {
        Write-Log "Get-Groundskeeper could not measure this machine: $($found.Reason)" -Severity Warning
        return
    }
    $finding = @($found.Finding)
    $finding
    Get-KeeperStorageTotal -Finding $finding
    if ($found.UsedBytes -gt 0 -and $found.Scan) {
        Get-KeeperScanCoverage -Scan $found.Scan -UsedBytes $found.UsedBytes 
    }
    $historyArgument = @{}
    if ($PSBoundParameters.ContainsKey('HistoryPath')) {
        $historyArgument['HistoryPath'] = $HistoryPath 
    }
    $historyFile = Resolve-KeeperHistoryPath @historyArgument
    if ($historyFile.Success -and $found.Scan) {
        $past = Get-KeeperScanHistory -Path $historyFile.Path
        if ($past.Success) {
            Get-KeeperGrowth -Finding $finding -Snapshot $past.Snapshot 
        }
        $kept = Save-KeeperScanHistory -Path $historyFile.Path -Snapshot $past.Snapshot -Finding $finding -UsedBytes ([long]$found.UsedBytes) -ScannedBytes ([long]$found.Scan.TotalBytes)
        if (-not $kept.Success) {
            Write-Log "Get-Groundskeeper did not save this scan to the history: $($kept.Reason)" -Severity Warning 
        }
    }
    $space = Get-KeeperDriveSpace
    $space.Drive
    Write-Log "Get-Groundskeeper completed: $($finding.Count) place(s), $($space.Drive.Count) drive(s)" -Severity Success
}
