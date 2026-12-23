
function Get-Groundskeeper {
    <#
    .SYNOPSIS
        Scans this machine for storage that can be cleaned and reports it, largest first.
    .DESCRIPTION
        With nothing after it, Get-Groundskeeper measures the places it knows about and returns
        one record per place in two groups: Safe to clean, which the owning program rebuilds or
        downloads again by itself, and Your call, which only a person can judge. Each record has a
        plain name, one line on what it is and one on what happens if it goes, its size in raw
        bytes, how old its newest file is and its status. Records come largest first inside each
        group, followed by one total per group and the free space of every drive. Nothing is
        changed; Invoke-Groundskeeper does the cleaning.

        -Plugins, -Cache, -Storage and -Clutter return the older plugin, cache, free-space and
        clutter health rows instead.
    .PARAMETER Plugins
        Returns the plugin health rows.
    .PARAMETER Cache
        Returns the plugin cache health rows.
    .PARAMETER Storage
        Returns the free-space health rows of the cache rules.
    .PARAMETER Clutter
        Returns the clutter health rows.
    .PARAMETER Tree
        Prints a folder tree instead: largest first at every level in the Get-DowserMap layout, each
        place on the cleanup list marked [safe to clean] or [your call], with the totals under it.
    .PARAMETER Html
        Writes a self-contained HTML report instead: header totals, the cleanup list, a box that builds
        the Invoke-Groundskeeper command from the ticked places, a treemap, the collapsible folder tree
        with the cleanup places marked, the drives and what the scan skipped. Nothing is changed and
        the page loads nothing from outside.
    .PARAMETER OutFile
        The file -Html writes; the name must end in .html or .htm. The default is a time-stamped file in
        the temporary folder.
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
    .PARAMETER Provider
        Limits the health rows to these providers.
    .PARAMETER ConfigPath
        The cache rule file used by the health rows.
    .PARAMETER CatalogPath
        The storage catalog used by the machine scan.
    .EXAMPLE
        Get-Groundskeeper

        Lists what can be cleaned on this machine, largest first, with totals and drive space.
    .EXAMPLE
        Get-Groundskeeper -Tree -MaxDepth 2

        Prints the home folder two levels down, largest first, with the cleanup places marked.
    .EXAMPLE
        Get-Groundskeeper -Html -OutFile ~/keeper.html

        Writes the HTML report for the home folder and returns one record naming the file.
    .OUTPUTS
        PSCustomObject (Groundskeeper.StorageFinding, Groundskeeper.StorageTotal, Groundskeeper.DriveSpace, Groundskeeper.HtmlReport or Groundskeeper.HealthReportRow).
        With -Tree: System.String lines.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$Plugins,
        [switch]$Cache,
        [switch]$Storage,
        [switch]$Clutter,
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
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1'),
        [string]$CatalogPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1')
    )

    Write-Log "Starting Get-Groundskeeper (providers=$($Provider -join ','), config='$ConfigPath')" -Severity Info
    if ($Tree) {
        $mapArgument = @{ MaxDepth = $MaxDepth; Top = $Top; Show = $Show; CatalogPath = $CatalogPath; EmitSummary = $true; Ascii = $Ascii; NoColor = $NoColor }
        if ($PSBoundParameters.ContainsKey('Path')) { $mapArgument['Path'] = $Path }
        Get-KeeperMap @mapArgument
        return
    }
    if ($Html) {
        $reportArgument = @{ MaxDepth = $MaxDepth; Top = $Top; CatalogPath = $CatalogPath }
        if ($PSBoundParameters.ContainsKey('Path')) { $reportArgument['Path'] = $Path }
        if ($PSBoundParameters.ContainsKey('OutFile')) { $reportArgument['OutFile'] = $OutFile }
        $written = Get-KeeperHtmlReport @reportArgument
        if ($written.Success) {
            $written.Report
            Write-Log "Get-Groundskeeper completed: HTML report '$($written.Report.Path)'" -Severity Success
        }
        else { Write-Log "Get-Groundskeeper wrote no HTML report: $($written.Reason)" -Severity Warning }
        return
    }
    if (-not ($Plugins -or $Cache -or $Storage -or $Clutter)) {
        $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath
        if ($found.Reason -like 'ScanIncomplete*' -or $found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems') {
            Write-Log "Get-Groundskeeper could not measure this machine: $($found.Reason)" -Severity Warning
            return
        }
        $finding = @($found.Finding)
        $finding
        Get-KeeperStorageTotal -Finding $finding
        $space = Get-KeeperDriveSpace
        $space.Drive
        Write-Log "Get-Groundskeeper completed: $($finding.Count) place(s), $($space.Drive.Count) drive(s)" -Severity Success
        return
    }

    $wanted=[System.Collections.Generic.List[string]]::new()
    if ($Plugins) { $wanted.Add('Plugin health') }
    if ($Cache) { $wanted.Add('Cache health') }
    if ($Storage) { $wanted.Add('Storage health') }
    if ($Clutter) { $wanted.Add('Clutter health') }
    $selected=@(Get-KeeperHealthReport -Provider $Provider -ConfigPath $ConfigPath -IncludeSection $wanted.ToArray())
    $failed=@($selected | Where-Object { $_.Status -in 'Assessment failed','Assessment incomplete' }).Count
    $sections=@($selected | Group-Object Section | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', '
    $selected
    if ($failed -eq 0) { Write-Log "Get-Groundskeeper completed: rows=$($selected.Count) ($sections)" -Severity Success }
    else { Write-Log "Get-Groundskeeper completed with failed assessments: rows=$($selected.Count), failed=$failed ($sections)" -Severity Warning }
}
