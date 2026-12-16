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
    $statusParams=@{ Provider=$Provider }
    if ($IncludeMarketplace) { $statusParams.IncludeMarketplace=$IncludeMarketplace }
    if ($ExcludeMarketplace) { $statusParams.ExcludeMarketplace=$ExcludeMarketplace }
    $pluginRows=@(Get-KeeperPluginStatus @statusParams)
    foreach ($plugin in $pluginRows) {
        $status='Current'
        if ($plugin.UpdateAvailable) { $status='Update available' }
        elseif ([string]::IsNullOrWhiteSpace($plugin.LatestVersion) -or $plugin.LatestVersion -eq $plugin.InstalledVersion) { $status='Verified current' }
        $rows.Add([pscustomobject]@{
            Section='Plugin health'; Provider=$plugin.Provider; Marketplace=$plugin.Marketplace
            Plugin=$plugin.Plugin; LocalVersion=$plugin.InstalledVersion
            AvailableVersion=$plugin.LatestVersion; Status=$status
            Metric=$null; Value=$null; Unit=$null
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
            LocalVersion=$null; AvailableVersion=$null; Status='Report'
            Metric=$metric.Metric; Value=$metric.Value; Unit=$metric.Unit
        })
    }
    foreach ($disk in @($cache.DiskChecks)) {
        $status=if ($disk.Breached){'Attention required'}else{'Healthy'}
        $rows.Add([pscustomobject]@{
            Section='Storage health'; Provider=$null; Marketplace=$null; Plugin=$null
            LocalVersion=$null; AvailableVersion=$null; Status=$status
            Metric='Free space'; Value=$disk.FreeBytes; Unit='bytes'
        })
    }

    foreach ($row in $rows) {
        $row.PSObject.TypeNames.Insert(0,'Groundskeeper.HealthReportRow')
        $row
    }
    Write-Log "Get-KeeperHealthReport completed: plugin(s)=$($pluginRows.Count), cached_versions=$($cache.FolderCount), removal_candidates=$($cache.CandidateCount), reclaimable_bytes=$($cache.CandidateBytes)" -Severity Success
}
