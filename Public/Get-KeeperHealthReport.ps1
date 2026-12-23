

function Get-KeeperHealthReport {
    <#
    .SYNOPSIS
        Produces a read-only Groundskeeper administrative health report.
    .DESCRIPTION
        Runs only the checks the requested sections need. Plugin health reads plugin status,
        Cache health the versioned cache rules, Storage health the free-space rules and Clutter
        health the clutter rules plus the unloaded plugin copies that plugin status finds,
        which are measured on the shared runspace pool. Codex is asked for its plugin list once
        per run and the answer is shared by plugin status and the cache rules.
    .PARAMETER IncludeSection
        Sections to produce: Plugin health, Cache health, Storage health, Clutter health.
        Without it every section is produced.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string[]]$IncludeMarketplace,
        [string[]]$ExcludeMarketplace,
        [ValidateSet('Plugin health','Cache health','Storage health','Clutter health')]
        [string[]]$IncludeSection=@(),
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1')
    )

    $sectionLabel = if ($IncludeSection.Count -gt 0) { $IncludeSection -join ',' } else { 'all' }
    Write-Log "Starting Get-KeeperHealthReport (providers=$($Provider -join ','), sections=$sectionLabel)" -Severity Info
    $rows=[System.Collections.Generic.List[object]]::new()
    $want=@{}
    foreach ($sectionName in 'Plugin health','Cache health','Storage health','Clutter health') {
        $want[$sectionName] = $IncludeSection.Count -eq 0 -or $IncludeSection -contains $sectionName
    }
    $ruleTypes=[System.Collections.Generic.List[string]]::new()
    $scanNames=[System.Collections.Generic.List[string]]::new()
    if ($want['Cache health']) { $ruleTypes.Add('VersionedCache'); $scanNames.Add('cache') }
    if ($want['Storage health']) { $ruleTypes.Add('DiskThreshold'); $scanNames.Add('storage') }
    if ($want['Clutter health']) { $ruleTypes.Add('Clutter'); $scanNames.Add('clutter') }

    # only Gemini reports unloaded copies, the plugin status rows the clutter section needs
    $statusProviders = $Provider
    if (-not $want['Plugin health']) {
        $statusProviders = if ($want['Clutter health'] -and ($Provider -contains 'All' -or $Provider -contains 'Gemini')) { @('Gemini') } else { @() }
    }
    $runPluginStatus = $statusProviders.Count -gt 0
    $codexListCache = @{}
    $statusParams=@{ Provider=$statusProviders; ConfigPath=$ConfigPath; CodexListCache=$codexListCache }
    if ($IncludeMarketplace) { $statusParams.IncludeMarketplace=$IncludeMarketplace }
    if ($ExcludeMarketplace) { $statusParams.ExcludeMarketplace=$ExcludeMarketplace }

    $stageLabels = [System.Collections.Generic.List[string]]::new()
    if ($runPluginStatus) { $stageLabels.Add('plugin status') }
    if ($ruleTypes.Count -gt 0) {
        $scanLabel = switch ($scanNames.Count) {
            1 { "$($scanNames[0]) scan" }
            2 { "$($scanNames[0]) and $($scanNames[1]) scans" }
            default { "$($scanNames[0..($scanNames.Count - 2)] -join ', ') and $($scanNames[$scanNames.Count - 1]) scans" }
        }
        $stageLabels.Add($scanLabel)
    }
    $stageLabels.Add('building report rows')
    $stageCount = $stageLabels.Count
    $stageIndex = 0
    $stageActivity = 'Get-Groundskeeper assessment'
    $stageWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $stage = {
        param($done, $label)
        $eta = -1
        if ($done -gt 0) { $eta = [int](($stageWatch.Elapsed.TotalSeconds / $done) * ($stageCount - $done)) }
        Write-Progress -Id 1 -Activity $stageActivity -Status "Stage $($done + 1) of ${stageCount}: $label" -PercentComplete ([int](100 * $done / $stageCount)) -SecondsRemaining $eta
    }

    $pluginRows=@()
    if ($runPluginStatus) {
        & $stage $stageIndex $stageLabels[$stageIndex]
        $stageIndex++
        $pluginRows=@(Get-KeeperPluginStatus @statusParams)
    }

    $unloadedSizes=@{}
    $unloaded=@($pluginRows | Where-Object { $_.Lifecycle -eq 'Unloaded copy' -and $_.InstallPath })
    if ($want['Clutter health'] -and $unloaded.Count -gt 0) {
        $unloadedWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-Log "Attempting UnloadedCopyMeasure on $($unloaded.Count) unloaded plugin folder(s)" -Severity Info
        $sized=@(Invoke-RunspacePool -InputObject @($unloaded | ForEach-Object { $_.InstallPath }) -WorkerName 'Measure-KeeperCacheWorker' `
                -ProgressActivity 'Measuring unloaded plugin copies' -SyncHash $script:SyncHash)
        foreach ($result in $sized) { $unloadedSizes[$result.Path] = $result }
        $workerFailures = @($script:SyncHash['InvokeRunspacePool_Errors']).Count
        $notComplete = @($script:SyncHash['InvokeRunspacePool_WorkerStatus'].Values | Where-Object { $_ -ne 'Complete' }).Count
        $sizedCount = @($sized | Where-Object { $_.Success }).Count
        if ($workerFailures -gt 0 -or $notComplete -gt 0 -or $sizedCount -ne $unloaded.Count) {
            Write-Log "UnloadedCopyMeasure incomplete: $workerFailures worker failure(s), $notComplete chunk(s) not complete, $sizedCount of $($unloaded.Count) folder(s) sized" -Severity Warning
        }
        else {
            Write-Log "UnloadedCopyMeasure sized $sizedCount of $($unloaded.Count) unloaded plugin folder(s) in $([int]$unloadedWatch.Elapsed.TotalSeconds) second(s)" -Severity Info
        }
    }

    foreach ($plugin in $pluginRows) {
        if ($plugin.Lifecycle -eq 'Unloaded copy') {
            if ($want['Clutter health']) {
                $copySize = $unloadedSizes[$plugin.InstallPath]
                $copyBytes = $null
                $copyReason = Get-KeeperReasonText -Code $plugin.VersionReason
                if ($copySize -and $copySize.Success) {
                    $copyBytes = [long]$copySize.SizeBytes
                    if ($copySize.NewestFileDate) { $copyReason += "; its newest file is $([int][Math]::Floor(((Get-Date) - [datetime]$copySize.NewestFileDate).TotalDays)) day(s) old" }
                }
                $rows.Add((New-KeeperHealthRow -Section 'Clutter health' -Provider $plugin.Provider -Plugin $plugin.Plugin `
                    -Status 'Report only' -Metric 'Unloaded copy' -Path $plugin.InstallPath -SizeBytes $copyBytes -Reason $copyReason))
            }
            continue
        }
        if (-not $want['Plugin health']) { continue }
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

    $cache=$null
    if ($ruleTypes.Count -gt 0) {
        & $stage $stageIndex $stageLabels[$stageIndex]
        $stageIndex++
        $retentionParams=@{ ConfigPath=$ConfigPath; CodexListCache=$codexListCache; ReturnSummary=$true }
        if ($ruleTypes.Count -lt 3) { $retentionParams.RuleType=$ruleTypes.ToArray() }
        $cache=Invoke-KeeperCacheRetention @retentionParams
    }
    & $stage $stageIndex $stageLabels[$stageIndex]
    if ($cache) {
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
            $failureSections = if ($failure.Operation -eq 'RuleLoad') { @('Cache health', 'Clutter health', 'Storage health') } elseif ($failure.Operation -eq 'ClutterReport') { @('Clutter health') } else { @('Cache health') }
            foreach ($failureSection in $failureSections) {
                if (-not $want[$failureSection]) { continue }
                $rows.Add((New-KeeperHealthRow -Section $failureSection -Status 'Assessment failed' -Path $failure.Target -Reason $failure.Message))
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
            if ($clutter.Success -and $clutter.StaleEntries -eq 0) { continue }
            $clutterStatus = if ($clutter.Success) { 'Report only' } else { 'Assessment failed' }
            $entryWord = if ($clutter.StaleEntries -eq 1) { 'entry' } else { 'entries' }
            $clutterReason = if ($clutter.Reason) { Get-KeeperReasonText -Code $clutter.Reason } else { "$($clutter.StaleEntries) $entryWord older than $($clutter.MinAgeDays) days, the oldest $($clutter.OldestStaleDays) days old" }
            $rows.Add((New-KeeperHealthRow -Section 'Clutter health' -Provider (& $providerOf $clutter.Rule) -Status $clutterStatus `
                -Metric 'Stale entries' -Value $clutter.StaleEntries -Unit 'entries' -Rule $clutter.Rule -Path $clutter.Path `
                -SizeBytes $clutter.StaleBytes -Reason $clutterReason))
        }
    }

    Write-Progress -Id 1 -Activity $stageActivity -Status "All $stageCount stages finished" -PercentComplete 100 -SecondsRemaining 0
    Write-Progress -Id 1 -Activity $stageActivity -Completed
    # one group header per section needs the rows of a section to be adjacent
    $sectionOrder = @('Plugin health', 'Cache health', 'Storage health', 'Clutter health')
    foreach ($section in $sectionOrder) {
        if ($section -eq 'Clutter health') {
            if ($want[$section]) { Format-KeeperClutterSection -Row @($rows | Where-Object { $_.Section -eq $section }) }
            continue
        }
        foreach ($row in $rows) { if ($row.Section -eq $section) { $row } }
    }
    foreach ($row in $rows) { if ($sectionOrder -notcontains $row.Section) { $row } }
    $failedPluginAssessments=@($pluginRows | Where-Object { $_.Success -eq $false -or $_.InventorySuccess -eq $false }).Count
    $failedDiskAssessments=if ($cache) { @($cache.DiskChecks | Where-Object { $_.Success -eq $false }).Count } else { 0 }
    $cacheSucceeded=-not $cache -or $cache.Success
    $assessmentSucceeded=$cacheSucceeded -and $failedPluginAssessments -eq 0 -and $failedDiskAssessments -eq 0
    $cachedVersions=if ($cache) { $cache.FolderCount } else { 0 }
    $removalCandidates=if ($cache) { $cache.CandidateCount } else { 0 }
    $reclaimableBytes=if ($cache) { $cache.CandidateBytes } else { 0 }
    $summary="plugin(s)=$($pluginRows.Count), failed_plugin_assessments=$failedPluginAssessments, cached_versions=$cachedVersions, removal_candidates=$removalCandidates, reclaimable_bytes=$reclaimableBytes, failed_disk_assessments=$failedDiskAssessments"
    if ($assessmentSucceeded) {
        Write-Log "Get-KeeperHealthReport completed: $summary" -Severity Success
    }
    else {
        Write-Log "Get-KeeperHealthReport completed with failed assessments: $summary" -Severity Warning
    }
}
