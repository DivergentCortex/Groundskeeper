
function Get-KeeperHealthReport {
    <#
    .SYNOPSIS
        Produces a read-only Groundskeeper administrative health report.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string[]]$IncludeMarketplace,
        [string[]]$ExcludeMarketplace,
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1')
    )

    Write-Log "Starting Get-KeeperHealthReport (providers=$($Provider -join ','))" -Severity Info
    $rows=[System.Collections.Generic.List[object]]::new()
    $statusParams=@{ Provider=$Provider; ConfigPath=$ConfigPath }
    if ($IncludeMarketplace) { $statusParams.IncludeMarketplace=$IncludeMarketplace }
    if ($ExcludeMarketplace) { $statusParams.ExcludeMarketplace=$ExcludeMarketplace }
    $stageCount = 3
    $stageActivity = 'Get-Groundskeeper assessment'
    $stageWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $stage = {
        param($done, $label)
        $eta = -1
        if ($done -gt 0) { $eta = [int](($stageWatch.Elapsed.TotalSeconds / $done) * ($stageCount - $done)) }
        Write-Progress -Id 1 -Activity $stageActivity -Status "Stage $($done + 1) of ${stageCount}: $label" -PercentComplete ([int](100 * $done / $stageCount)) -SecondsRemaining $eta
    }
    & $stage 0 'plugin status'
    $pluginRows=@(Get-KeeperPluginStatus @statusParams)
    foreach ($plugin in $pluginRows) {
        if ($plugin.Lifecycle -eq 'Unloaded copy') {
            $rows.Add((New-KeeperHealthRow -Section 'Clutter health' -Provider $plugin.Provider -Plugin $plugin.Plugin `
                -Status 'Report only' -Metric 'Unloaded copy' -Path $plugin.InstallPath -Reason (Get-KeeperReasonText -Code $plugin.VersionReason)))
            continue
        }
        $status='Version differs'
        $reason=if ($plugin.InventorySuccess -eq $false) { $plugin.InventoryReason } else { $plugin.VersionReason }
        if ($plugin.InventorySuccess -eq $false) { $status='Assessment failed' }
        elseif ($plugin.Lifecycle -eq 'Legacy custom marketplace plugin') { $status='Not in catalog' }
        elseif ($plugin.Lifecycle -eq 'Built in') { $status='Built in' }
        elseif ($plugin.VersionReason -in 'UnversionedCopy','ContentDiffersFromSource','NoComparableContent') { $status='Stale copy' }
        elseif ($plugin.Lifecycle -in 'Provider-local copy','Duplicate copy','Provider-managed') { $status='Inventory only' }
        elseif ($plugin.StagedCopyStale) {
            $status='Stale staged copy'
            $reason="a fresh install delivers $($plugin.LatestVersion) from the staged copy; its source is at $($plugin.SourceVersion), run the stage step to publish it"
        }
        elseif (-not $plugin.LatestVersionVerified -or [string]::IsNullOrWhiteSpace($plugin.LatestVersion)) { $status='Version unavailable' }
        elseif ($plugin.UpdateAvailable) { $status='Update available' }
        elseif ($plugin.InstalledVersion -eq $plugin.LatestVersion) { $status='Verified current' }
        $rows.Add((New-KeeperHealthRow -Section 'Plugin health' -Provider $plugin.Provider -Marketplace $plugin.Marketplace `
            -Plugin $plugin.Plugin -LocalVersion $plugin.InstalledVersion -AvailableVersion $plugin.LatestVersion -Status $status `
            -Path $plugin.InstallPath -Reason (Get-KeeperReasonText -Code $reason)))
    }

    & $stage 1 'cache, storage and clutter scans'
    $cache=Invoke-KeeperCacheRetention -ConfigPath $ConfigPath -ReturnSummary
    & $stage 2 'building report rows'
    $providerOf = { param($ruleName) $cache.RuleProvider[$ruleName] }
    $cacheStatus = if ($cache.Success) { 'Report' } else { 'Assessment incomplete' }
    foreach ($ruleName in @($cache.CacheRuleNames)) {
        $ruleFolders = @($cache.Folders | Where-Object { $_.Rule -eq $ruleName })
        $candidates = @($ruleFolders | Where-Object { $_.Decision -eq 'Remove' -or $_.Removed })
        $candidateBytes = [long]0
        foreach ($candidate in $candidates) { $candidateBytes += [long]$candidate.SizeBytes }
        foreach ($version in @($ruleFolders | Sort-Object Marketplace, Plugin, @{ Expression = { $_.VersionKey }; Descending = $true })) {
            $versionStatus = Get-KeeperCacheVersionStatus -Row $version
            $rows.Add((New-KeeperHealthRow -Section 'Cache health' -Provider (& $providerOf $ruleName) -Marketplace $version.Marketplace `
                -Plugin $version.Plugin -LocalVersion $version.Version -Status $versionStatus.Status -Rule $ruleName `
                -Path $version.Path -SizeBytes $version.SizeBytes -Reason $versionStatus.Reason))
        }
        $protectedCount = $ruleFolders.Count - $candidates.Count
        $rows.Add((New-KeeperHealthRow -Section 'Cache health' -Provider (& $providerOf $ruleName) -Status $cacheStatus `
            -Metric 'Cache summary' -Value $ruleFolders.Count -Unit 'versions' -Rule $ruleName -SizeBytes $candidateBytes `
            -Reason "$($ruleFolders.Count) cached versions, $protectedCount kept, $($candidates.Count) removal candidates; the size is what removing the candidates frees"))
    }
    foreach ($failure in $cache.Errors) {
        if ($failure.Operation -eq 'DiskThreshold') { continue }
        $sections = if ($failure.Operation -eq 'RuleLoad') { @('Cache health', 'Clutter health', 'Storage health') } elseif ($failure.Operation -eq 'ClutterReport') { @('Clutter health') } else { @('Cache health') }
        foreach ($section in $sections) {
            $rows.Add((New-KeeperHealthRow -Section $section -Status 'Assessment failed' -Path $failure.Target -Reason $failure.Message))
        }
    }
    foreach ($disk in @($cache.DiskChecks)) {
        $status=if (-not $disk.Success){'Assessment failed'}elseif($disk.Breached){'Attention required'}else{'Healthy'}
        $diskReason = if ($disk.Reason) { $disk.Reason } elseif ($disk.Breached) { 'free space is below the minimum; the removal candidates and clutter rows show what can be reclaimed' } else { 'free space is above the minimum' }
        $rows.Add((New-KeeperHealthRow -Section 'Storage health' -Status $status -Metric 'Free space' `
            -Value $(if ($disk.Success) { [long]$disk.FreeBytes } else { $null }) -Unit 'bytes' `
            -Rule $disk.Rule -Path $disk.Path -Mount $disk.Mount -MinimumFreeBytes ([long]$disk.MinFreeBytes) -Reason (Get-KeeperReasonText -Code $diskReason)))
    }
    foreach ($clutter in @($cache.ClutterChecks)) {
        $clutterStatus = if ($clutter.Success) { 'Report only' } else { 'Assessment failed' }
        $clutterReason = if ($clutter.Reason) { Get-KeeperReasonText -Code $clutter.Reason } else { "$($clutter.StaleEntries) stale entries under this folder; reported only, nothing is removed automatically" }
        $rows.Add((New-KeeperHealthRow -Section 'Clutter health' -Provider (& $providerOf $clutter.Rule) -Status $clutterStatus `
            -Metric 'Stale entries' -Value $clutter.StaleEntries -Unit 'entries' -Rule $clutter.Rule -Path $clutter.Path `
            -SizeBytes $clutter.StaleBytes -Reason $clutterReason))
    }

    Write-Progress -Id 1 -Activity $stageActivity -Status "All $stageCount stages finished" -PercentComplete 100 -SecondsRemaining 0
    Write-Progress -Id 1 -Activity $stageActivity -Completed
    # one group header per section needs the rows of a section to be adjacent
    $sectionOrder = @('Plugin health', 'Cache health', 'Storage health', 'Clutter health')
    foreach ($section in $sectionOrder) {
        foreach ($row in $rows) { if ($row.Section -eq $section) { $row } }
    }
    foreach ($row in $rows) { if ($sectionOrder -notcontains $row.Section) { $row } }
    $failedPluginAssessments=@($pluginRows | Where-Object { $_.Success -eq $false -or $_.InventorySuccess -eq $false }).Count
    $failedDiskAssessments=@($cache.DiskChecks | Where-Object { $_.Success -eq $false }).Count
    $assessmentSucceeded=$cache.Success -and $failedPluginAssessments -eq 0 -and $failedDiskAssessments -eq 0
    $summary="plugin(s)=$($pluginRows.Count), failed_plugin_assessments=$failedPluginAssessments, cached_versions=$($cache.FolderCount), removal_candidates=$($cache.CandidateCount), reclaimable_bytes=$($cache.CandidateBytes), failed_disk_assessments=$failedDiskAssessments"
    if ($assessmentSucceeded) {
        Write-Log "Get-KeeperHealthReport completed: $summary" -Severity Success
    }
    else {
        Write-Log "Get-KeeperHealthReport completed with failed assessments: $summary" -Severity Warning
    }
}
