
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
        Start here when a drive is filling up. The report groups rebuildable caches under
        Safe to clean and items that need your judgment under Investigate. Check Status
        before acting. An unreadable location can leave space unaccounted for.
        The default report saves scan history for growth comparisons. No cleanup runs.
        Use Invoke-Groundskeeper to preview removal or Test-GroundskeeperDrive to check
        hardware when files fail to copy.

        Choose one report mode. If combined, Investigate takes priority, then Tree, then Html.
    .PARAMETER Investigate
        Looks inside one place instead: a folder path, or words from the name, id or path of a place
        in the list. It returns an overview, the largest sub-folders, the largest files and the biggest
        kinds of file, with raw sizes and ages. Nothing is changed.
    .PARAMETER Tree
        Prints a folder tree instead: largest first at every level with file and folder sizes, each
        place on the cleanup list marked [safe to clean] or [investigate], with the totals under it.
    .PARAMETER Html
        Writes a self-contained HTML report instead: header totals, the cleanup list, a box that builds
        the Invoke-Groundskeeper command from the ticked places, a treemap, the collapsible folder tree
        with the cleanup places marked, the drives and what the scan skipped. The saved page loads no external resources.
        It can contain private paths. Review it before sharing.
    .PARAMETER OutFile
        The file -Html writes; the name must end in .html or .htm. The default is a time-stamped file in
        the ReportFolder set in Config/Settings.psd1, which is the reports folder inside the Groundskeeper
        folder unless changed. The folder is created when it is missing.
    .PARAMETER Path
        The folder the tree or the HTML report maps. The default is the home folder.
    .PARAMETER MaxDepth
        Tree depth from 0 to 64. The default is 3. Use 0 for immediate contents.
    .PARAMETER Top
        Limit the folders and large files shown per group. Applies to investigations,
        trees and HTML reports. The default is 12 and the range is 1 to 100000.
    .PARAMETER Show
        Tree labels. Choose Size (default), Count, Modified or a combination.
    .PARAMETER Ascii
        Draws the tree with plain ASCII characters.
    .PARAMETER NoColor
        Draws the tree without colour.
    .PARAMETER CatalogPath
        Storage catalog file. Defaults to Config/StorageCatalog.psd1 in the module.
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
    .EXAMPLE
        Get-Groundskeeper -Tree -Path $HOME -Top 5 -Show Size,Count -NoColor

        Compare folder sizes and file counts. The tree groups smaller entries together.
    .OUTPUTS
        PSCustomObject. The default report includes findings, group totals, available
        coverage and growth records, and drive space. Investigate returns detail records.
        Html returns a report record with Path. Tree emits text lines.
    .INPUTS
        None. This command does not accept pipeline input.
    .LINK
        Invoke-Groundskeeper
    .LINK
        Show-Groundskeeper
    .LINK
        Get-GroundskeeperDriveHealth
    .LINK
        Test-GroundskeeperDrive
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
            Write-Log "Get-Groundskeeper could not look inside '$Investigate': $($looked.Message)" -Severity Warning -WriteBackToHost $true
        }
        return
    }
    if ($Tree) {
        $mapArgument = @{ MaxDepth = $MaxDepth; Top = $Top; Show = $Show; CatalogPath = $CatalogPath; EmitSummary = $true; Ascii = $Ascii; NoColor = $NoColor }
        if ($PSBoundParameters.ContainsKey('Path')) {
            $mapArgument['Path'] = $Path 
        }
        $lines = @(Get-KeeperMap @mapArgument)
        if ($lines.Count) {
            $lines
            Write-Log "Get-Groundskeeper completed tree for '$Path' with $($lines.Count) lines" -Severity Success
        } else {
            Write-Log "Get-Groundskeeper produced no tree for '$Path'" -Severity Warning
        }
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
            Write-Log "Get-Groundskeeper wrote no HTML report: $($written.Reason)" -Severity Warning -WriteBackToHost $true
        }
        return
    }

    $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath
    if ($found.Reason -like 'ScanIncomplete*' -or $found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems') {
        Write-Log "Get-Groundskeeper could not measure this machine: $($found.Reason)" -Severity Warning -WriteBackToHost $true
        return
    }
    $degraded = $false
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
    if (!$historyFile.Success) { $degraded = $true }
    if ($historyFile.Success -and $found.Scan) {
        $past = Get-KeeperScanHistory -Path $historyFile.Path
        if ($past.Success) {
            Get-KeeperGrowth -Finding $finding -Snapshot $past.Snapshot 
        }
        $kept = Save-KeeperScanHistory -Path $historyFile.Path -Snapshot $past.Snapshot -Finding $finding -UsedBytes ([long]$found.UsedBytes) -ScannedBytes ([long]$found.Scan.TotalBytes)
        if (-not $kept.Success) {
            $degraded = $true
            Write-Log "Get-Groundskeeper did not save this scan to the history: $($kept.Reason)" -Severity Warning -WriteBackToHost $true
        }
    }
    $space = Get-KeeperDriveSpace
    $space.Drive
    if ($degraded -or !$space.Drive) {
        Write-Log "Get-Groundskeeper returned partial results for $($finding.Count) places. Check drive and history diagnostics." -Severity Warning
        return
    }
    Write-Log "Get-Groundskeeper completed: $($finding.Count) place(s) listed, $($space.Drive.Count) drive(s). Nothing was changed. Invoke-Groundskeeper previews what can be cleaned" -Severity Success -WriteBackToHost $true
}
