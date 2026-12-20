function Get-KeeperHealthReport {
    <#
    .SYNOPSIS
        Produces a read-only Groundskeeper administrative health report.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','All')]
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
    $pluginRows=@(Get-KeeperPluginStatus @statusParams)
    foreach ($plugin in $pluginRows) {
        $status='Version differs'
        if ($plugin.InventorySuccess -eq $false) { $status='Assessment failed' }
        elseif ($plugin.Lifecycle -eq 'Legacy custom marketplace plugin') { $status='Not in catalog' }
        elseif (-not $plugin.LatestVersionVerified -or [string]::IsNullOrWhiteSpace($plugin.LatestVersion)) { $status='Version unavailable' }
        elseif ($plugin.UpdateAvailable) { $status='Update available' }
        elseif ($plugin.InstalledVersion -eq $plugin.LatestVersion) { $status='Verified current' }
        $rows.Add([pscustomobject]@{
            Section='Plugin health'; Provider=$plugin.Provider; Marketplace=$plugin.Marketplace
            Plugin=$plugin.Plugin; LocalVersion=$plugin.InstalledVersion
            AvailableVersion=$plugin.LatestVersion; Status=$status
            Metric=$null; Value=$null; Unit=$null
            Rule=$null; Path=$plugin.InstallPath; Mount=$null; MinimumFreeBytes=$null
            Reason=if ($plugin.InventorySuccess -eq $false) { $plugin.InventoryReason } else { $plugin.VersionReason }
        })
    }

    $cache=Invoke-KeeperCacheRetention -ConfigPath $ConfigPath -ReturnSummary
    foreach ($metric in @(
        [pscustomobject]@{Metric='Cached versions';Value=$cache.FolderCount;Unit='versions'},
        [pscustomobject]@{Metric='Protected versions';Value=$cache.FolderCount-$cache.CandidateCount;Unit='versions'},
        [pscustomobject]@{Metric='Removal candidates';Value=$cache.CandidateCount;Unit='versions'},
        [pscustomobject]@{Metric='Reclaimable space';Value=$cache.CandidateBytes;Unit='bytes'}
    )) {
        $rows.Add([pscustomobject]@{
            Section='Cache health'; Provider=$null; Marketplace=$null; Plugin=$null
            LocalVersion=$null; AvailableVersion=$null
            Status=if ($cache.Success) { 'Report' } else { 'Assessment incomplete' }
            Metric=$metric.Metric; Value=$metric.Value; Unit=$metric.Unit
            Rule=$null; Path=$null; Mount=$null; MinimumFreeBytes=$null; Reason=$null
        })
    }
    foreach ($failure in $cache.Errors) {
        $section = if ($failure.Operation -eq 'RuleLoad') { 'Storage health' } elseif ($failure.Operation -eq 'DiskThreshold') { continue } else { 'Cache health' }
        $rows.Add([pscustomobject]@{
            Section=$section; Provider=$null; Marketplace=$null; Plugin=$null
            LocalVersion=$null; AvailableVersion=$null; Status='Assessment failed'
            Metric=$null; Value=$null; Unit=$null
            Rule=$null; Path=$failure.Target; Mount=$null; MinimumFreeBytes=$null; Reason=$failure.Message
        })
    }
    foreach ($disk in @($cache.DiskChecks)) {
        $status=if (-not $disk.Success){'Assessment failed'}elseif($disk.Breached){'Attention required'}else{'Healthy'}
        $rows.Add([pscustomobject]@{
            Section='Storage health'; Provider=$null; Marketplace=$null; Plugin=$null
            LocalVersion=$null; AvailableVersion=$null; Status=$status
            Metric='Free space'; Value=if ($disk.Success) { [long]$disk.FreeBytes } else { $null }; Unit='bytes'
            Rule=$disk.Rule; Path=$disk.Path; Mount=$disk.Mount
            MinimumFreeBytes=[long]$disk.MinFreeBytes; Reason=$disk.Reason
        })
    }

    foreach ($row in $rows) {
        $row.PSObject.TypeNames.Insert(0,'Groundskeeper.HealthReportRow')
        $row
    }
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
