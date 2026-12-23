function Get-KeeperPluginStatus {
    <#
    .SYNOPSIS
        Lists managed custom-marketplace plugin versions across supported providers.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider = @('All'),
        [string[]]$IncludeMarketplace,
        [string[]]$ExcludeMarketplace,
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1'),
        [hashtable]$CodexListCache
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
        @($config.ProviderNames)
    } else { $Provider }
    $rows = [System.Collections.Generic.List[object]]::new()
    $catalogs = @{}
    $registeredMarketplaces = [System.Collections.Generic.List[object]]::new()
    $stores = @{}
    $scanCount = 0
    $success = $true
    $providerSuccess = @{}
    $providerList = @($providersToScan | Sort-Object -Unique)
    $statusActivity = 'Get-KeeperPluginStatus checking providers'
    $statusWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $position = 0
    foreach ($name in $providerList) {
        $position++
        $eta = if ($position -gt 1) { [int](($statusWatch.Elapsed.TotalSeconds / ($position - 1)) * ($providerList.Count - $position + 1)) } else { -1 }
        Write-Progress -Activity $statusActivity -Status "$name ($position of $($providerList.Count))" -PercentComplete ([int](100 * ($position - 1) / $providerList.Count)) -SecondsRemaining $eta
        $providerWatch = [System.Diagnostics.Stopwatch]::StartNew()
        if ($config.ProviderNames -notcontains $name) {
            Write-Log "Plugin assessment cannot scan provider '$name': it is not enabled in '$ConfigPath'" -Severity Warning
            $inventory = [pscustomobject]@{ Success = $false; Reason = 'ProviderNotEnabled'; Plugins = @() }
        }
        else {
            $providerConfig = $config.Providers[$name]
            $store = $providerConfig.InstallStore
            if ($store -and $stores.ContainsKey($store)) {
                Write-Log "Plugin status for provider '$name' finished in $([int]$providerWatch.ElapsedMilliseconds) ms: it shares the installation store assessed as '$($stores[$store])'" -Severity Info
                continue
            }
            $scanCount++
            if ($name -eq 'Gemini' -and $registeredMarketplaces.Count -eq 0 -and $config.ProviderNames -contains 'Claude') {
                $sourceConfig = $config.Providers['Claude']
                $sourceRegistry = Get-KeeperProviderPluginStatus -Provider Claude -ProviderHome $sourceConfig.Home -PluginRoot $sourceConfig.PluginRoot -IncludeMarketplace $includes.ToArray() -ExcludeMarketplace $excludes -Catalogs $catalogs
                foreach ($market in $sourceRegistry.Marketplaces) { $registeredMarketplaces.Add($market) }
            }
            $inventory = Get-KeeperProviderPluginStatus -Provider $name -ProviderHome $providerConfig.Home -PluginRoot $providerConfig.PluginRoot -IncludeMarketplace $includes.ToArray() -ExcludeMarketplace $excludes -Catalogs $catalogs -RegisteredMarketplace $registeredMarketplaces.ToArray() -CodexListCache $CodexListCache
            if ($store -and $inventory.Success) { $stores[$store] = $name }
            foreach ($market in $inventory.Marketplaces) { $registeredMarketplaces.Add($market) }
        }
        $providerSuccess[[string]$name] = [bool]$inventory.Success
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
                SourceVersion=$null
                StagedCopyStale=$false
                UpdateAvailable=$false
                InventorySuccess=$false
                InventoryReason=$inventory.Reason
                Lifecycle='Provider inventory'
                Managed=$false
                VersionReason=$inventory.Reason
            })
        }
        foreach ($row in $inventory.Plugins) { $rows.Add($row) }
        foreach ($copy in $inventory.UnloadedCopies) {
            $rows.Add([pscustomobject]@{
                Provider = $name; Marketplace = $null; Plugin = $copy.Name; Id = $copy.Name
                Installed = $false; Enabled = $false; Scope = $null
                InstalledVersion = $null; LatestVersion = $null
                LatestVersionVerified = $false; InstallPath = $copy.Path
                SourceVersion = $null; StagedCopyStale = $false
                UpdateAvailable = $false
                Lifecycle = 'Unloaded copy'
                Managed = $false
                VersionReason = $copy.Reason
            })
        }
        $providerMilliseconds = [int]$providerWatch.ElapsedMilliseconds
        if ($inventory.Success) {
            Write-Log "Plugin status for provider '$name' finished in $providerMilliseconds ms: $(@($inventory.Plugins | Where-Object { $_ }).Count) installation(s), $(@($inventory.UnloadedCopies | Where-Object { $_ }).Count) unloaded copy(ies)" -Severity Info
        }
        else {
            Write-Log "Plugin status for provider '$name' failed after $providerMilliseconds ms: $($inventory.Reason)" -Severity Warning
        }
    }
    Write-Progress -Activity $statusActivity -Completed
    $managedCount = @($rows | Where-Object Managed).Count
    $summary = "inventories scanned=$scanCount, managed installations=$managedCount, elapsed_ms=$([int]$statusWatch.ElapsedMilliseconds)"
    if ($success) { Write-Log "Get-KeeperPluginStatus completed: $summary" -Severity Success }
    else { Write-Log "Get-KeeperPluginStatus finished with provider inventory failures: $summary" -Severity Warning }
    foreach ($row in $rows) {
        $rowSuccess = if ($providerSuccess.ContainsKey([string]$row.Provider)) { $providerSuccess[[string]$row.Provider] } else { $success }
        $row.PSObject.Properties.Add([psnoteproperty]::new('Success',$rowSuccess))
        $row.PSObject.Properties.Add([psnoteproperty]::new('ExitCode',$(if ($rowSuccess){0}else{13})))
        $row.PSObject.Properties.Add([psnoteproperty]::new('PluginKey',([string]$row.Plugin).ToLowerInvariant()))
        $row.PSObject.Properties.Add([psnoteproperty]::new('MarketplaceKey',([string]$row.Marketplace).ToLowerInvariant()))
        if ($null -eq $row.PSObject.Properties['InventorySuccess']) {
            $row.PSObject.Properties.Add([psnoteproperty]::new('InventorySuccess',$true))
        }
        $row.PSObject.TypeNames.Insert(0,'Groundskeeper.PluginStatusRow')
        $row
    }
}
