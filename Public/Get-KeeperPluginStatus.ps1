function Get-KeeperPluginStatus {
    <#
    .SYNOPSIS
        Lists managed custom-marketplace plugin versions across supported providers.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','All')]
        [string[]]$Provider = @('All'),
        [string[]]$IncludeMarketplace,
        [string[]]$ExcludeMarketplace,
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1')
    )

    Write-Log "Starting Get-KeeperPluginStatus (providers=$($Provider -join ','))" -Severity Info
    $config=Get-KeeperLifecycleConfig -ConfigPath $ConfigPath
    if (-not $config.Success) {
        Write-Log "Get-KeeperPluginStatus could not load lifecycle config '$ConfigPath'" -Severity Error
        return
    }
    $includes = [System.Collections.Generic.List[string]]::new()
    foreach ($marketplace in @($IncludeMarketplace)) { if ($marketplace) { $includes.Add([string]$marketplace) } }
    if ($includes.Count -eq 0) { foreach ($marketplace in @($config.Include)) { $includes.Add([string]$marketplace) } }
    $excludes = @($ExcludeMarketplace)
    if ($excludes.Count -eq 0) { $excludes = @($config.Exclude) }
    $providersToScan = if ($Provider -contains 'All') {
        @($config.Providers.GetEnumerator() | Where-Object { $_.Value.Enabled } | ForEach-Object { $_.Key })
    } else { $Provider }
    $rows = [System.Collections.Generic.List[object]]::new()
    $success = $true
    foreach ($name in $providersToScan) {
        $inventory = Get-KeeperProviderPluginStatus -Provider $name -IncludeMarketplace $includes.ToArray() -ExcludeMarketplace $excludes
        if (-not $inventory.Success) {
            $success = $false
            $rows.Add([pscustomobject]@{
                Provider=$name
                Marketplace=$null
                Plugin='*'
                Id='*'
                Installed=$false
                Enabled=$false
                Scope=$null
                InstalledVersion=$null
                LatestVersion=$null
                LatestVersionVerified=$false
                InstallPath=$null
                UpdateAvailable=$false
                InventorySuccess=$false
                InventoryReason=$inventory.Reason
                Lifecycle='Provider inventory'
                Managed=$false
                LatestVersionVerified=$false
                VersionReason=$inventory.Reason
            })
        }
        foreach ($row in $inventory.Plugins) { $rows.Add($row) }
    }
    $summary = "provider_scan(s)=$($providersToScan.Count), managed plugin(s)=$($rows.Count)"
    if ($success) { Write-Log "Get-KeeperPluginStatus completed: $summary" -Severity Success }
    else { Write-Log "Get-KeeperPluginStatus finished with provider inventory failures: $summary" -Severity Warning }
    foreach ($row in $rows) {
        $row.PSObject.Properties.Add([psnoteproperty]::new('Success',$success))
        $row.PSObject.Properties.Add([psnoteproperty]::new('ExitCode',$(if ($success){0}else{13})))
        $row.PSObject.Properties.Add([psnoteproperty]::new('PluginKey',([string]$row.Plugin).ToLowerInvariant()))
        $row.PSObject.Properties.Add([psnoteproperty]::new('MarketplaceKey',([string]$row.Marketplace).ToLowerInvariant()))
        if ($null -eq $row.PSObject.Properties['InventorySuccess']) {
            $row.PSObject.Properties.Add([psnoteproperty]::new('InventorySuccess',$true))
        }
        $row.PSObject.TypeNames.Insert(0,'Groundskeeper.PluginStatusRow')
        $row
    }
}
