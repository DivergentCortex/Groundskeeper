function Invoke-KeeperPluginMaintenance {
    <#
    .SYNOPSIS
        Refreshes managed marketplaces and updates installed custom-marketplace plugins.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='Medium')]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string[]]$IncludeMarketplace,
        [string[]]$ExcludeMarketplace,
        [switch]$Refresh,
        [switch]$Preview,
        [switch]$Force,
        [ValidateRange(1,10080)]
        [int]$RefreshIntervalMinutes=0,
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1'),
        [switch]$Update
    )

    $config=Get-KeeperLifecycleConfig -ConfigPath $ConfigPath
    if (-not $config.Success) {
        return [pscustomobject]@{ Success=$false; ExitCode=$config.ExitCode; Mode='Preview'; UpdatedCount=0; ProposedCount=0; RefreshedCount=0; FailureCount=1 }
    }
    if ($RefreshIntervalMinutes -eq 0) { $RefreshIntervalMinutes=$config.RefreshIntervalMinutes }
    if (-not $PSBoundParameters.ContainsKey('IncludeMarketplace') -or $null -eq $IncludeMarketplace) { $IncludeMarketplace=@($config.Include) }
    if (-not $PSBoundParameters.ContainsKey('ExcludeMarketplace') -or $null -eq $ExcludeMarketplace) { $ExcludeMarketplace=@($config.Exclude) }
    $providersToScan = if ($Provider -contains 'All') {
        @($config.ProviderNames)
    } else { $Provider }
    $includes = @($IncludeMarketplace)
    $excludes = @($ExcludeMarketplace)
    $mode = if ($Update -and -not $Preview) { 'Update' } else { 'Preview' }
    if ($PSBoundParameters.Count -eq 0) { $mode='Preview' }

    Write-Log "Starting Invoke-KeeperPluginMaintenance (mode=$mode, providers=$($providersToScan -join ','))" -Severity Info
    $unconfigured = @($providersToScan | Where-Object { $config.ProviderNames -notcontains $_ })
    if ($unconfigured.Count -gt 0) {
        Write-Log "Plugin maintenance rejected providers not enabled in '$ConfigPath': $($unconfigured -join ', ')" -Severity Error
        return [pscustomobject]@{ Success=$false; ExitCode=87; Mode=$mode; UpdatedCount=0; ProposedCount=0; RefreshedCount=0; FailureCount=$unconfigured.Count }
    }
    $lockRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'Groundskeeper'
    $lockPath = Join-Path $lockRoot 'plugin-maintenance.lock'
    $lock = $null
    if ($mode -eq 'Update' -and -not $WhatIfPreference) {
        try {
            Write-Log "Attempting LockDirectoryPrepare on '$lockRoot'" -Severity Verbose
            $null = [System.IO.Directory]::CreateDirectory($lockRoot)
            Write-Log "LockDirectoryPrepare succeeded on '$lockRoot'" -Severity Verbose
        }
        catch {
            Write-Log "LockDirectoryPrepare failed on '$lockRoot': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
            return [pscustomobject]@{ Success=$false; ExitCode=5; Mode=$mode; UpdatedCount=0; ProposedCount=0; RefreshedCount=0; FailureCount=1 }
        }

        $lock = Enter-KeeperMaintenanceLock -LockPath $lockPath
        if (-not $lock.Success) {
            return [pscustomobject]@{ Success=$false; ExitCode=$lock.ExitCode; Mode=$mode; UpdatedCount=0; ProposedCount=0; RefreshedCount=0; FailureCount=1 }
        }
    }

    $rows=[System.Collections.Generic.List[object]]::new()
    $errors=[System.Collections.Generic.List[object]]::new()
    $stateExit=0
    $refreshedCount=0
    $stores = @{}
    $catalogs = @{}
    try {
        foreach ($name in ($providersToScan | Sort-Object -Unique)) {
            $providerConfig = $config.Providers[$name]
            if ($providerConfig.InventoryOnly) {
                Write-Log "Plugin maintenance leaves provider '$name' alone: it is inventory only" -Severity Verbose
                continue
            }
            $store = $providerConfig.InstallStore
            if ($store -and $stores.ContainsKey($store)) { continue }
            if ($store) { $stores[$store] = $name }
            $applyProvider = $mode -eq 'Update' -and -not $WhatIfPreference
            if ($applyProvider) {
                $boundaryPath = if ($providerConfig.Home) { [string]$providerConfig.Home } else { $lockRoot }
                $boundary = Test-KeeperTestBoundary -Path $boundaryPath
                if (-not $boundary.Allowed) {
                    Write-Log "Plugin maintenance refused provider '$name': a test run may only change files under '$($boundary.Root)' and '$boundaryPath' is outside it" -Severity Error
                    $errors.Add([pscustomobject]@{ Provider = $name; Reason = 'TestBoundary'; ExitCode = 5 })
                    $stateExit = [Math]::Max($stateExit, 5)
                    continue
                }
                $seatNames = @($providerConfig.SeatProcessNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                if ([string]::IsNullOrWhiteSpace($providerConfig.CacheRoot) -or $seatNames.Count -eq 0) {
                    Write-Log "Plugin maintenance cannot protect provider '$name': configure CacheRoot and SeatProcessNames in '$ConfigPath'" -Severity Error
                    $errors.Add([pscustomobject]@{ Provider = $name; Reason = 'ProtectionConfigMissing'; ExitCode = 87 })
                    $stateExit = [Math]::Max($stateExit, 87)
                    continue
                }
                $active = Get-KeeperActiveProcessPath -RootPrefix $providerConfig.CacheRoot -SeatName $seatNames
                if (-not $active.Success -or $active.Seats.Count -gt 0 -or $active.Paths.Count -gt 0) {
                    $reason = if ($active.Success) { 'ActiveProviderEnvironment' } else { $active.Reason }
                    $code = if ($active.Success) { 170 } else { [Math]::Max(1, [int]$active.ExitCode) }
                    Write-Log "Plugin maintenance skipped provider '$name': $reason" -Severity Warning
                    $errors.Add([pscustomobject]@{ Provider = $name; Reason = $reason; ExitCode = $code })
                    $stateExit = [Math]::Max($stateExit, $code)
                    continue
                }
            }
            foreach ($marketplace in $includes) {
                if ($marketplace -and $excludes -notcontains $marketplace -and $Refresh -and $applyProvider) {
                $refreshStatePath=Join-Path $lockRoot ("refresh-" + $name.ToLowerInvariant() + "-" + $marketplace.ToLowerInvariant() + ".utc")
                $refreshDue=$true
                if (-not $Force -and (Test-Path -LiteralPath $refreshStatePath)) {
                    try {
                        Write-Log "Attempting RefreshStateRead on '$refreshStatePath'" -Severity Verbose
                        $lastRefresh=[datetime]::Parse(([System.IO.File]::ReadAllText($refreshStatePath)).Trim(), [System.Globalization.CultureInfo]::InvariantCulture)
                        $refreshDue=((Get-Date).ToUniversalTime()-$lastRefresh.ToUniversalTime()).TotalMinutes -ge $RefreshIntervalMinutes
                    }
                    catch {
                        Write-Log "RefreshStateRead failed on '$refreshStatePath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message). The marketplace refresh runs as if it were due" -Severity Warning
                        $refreshDue=$true
                    }
                }
                if ($refreshDue) {
                $providerCommand = if ($name -eq 'Codex') { 'codex' } else { 'claude' }
                $providerExecutable = Get-Command $providerCommand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if (-not $providerExecutable) {
                    Write-Log "MarketplaceRefresh cannot run for marketplace '$marketplace' on provider '$name': '$providerCommand' is not on the path" -Severity Warning
                    $missingCode = Get-WindowsErrorCode -HResult 0x80070002
                    $errors.Add([pscustomobject]@{Provider=$name;Marketplace=$marketplace;Reason='ProviderExecutableMissing';ExitCode=$missingCode})
                    if ($missingCode -gt $stateExit) { $stateExit=$missingCode }
                }
                else {
                    $oldConfig = $env:CLAUDE_CONFIG_DIR
                    if ($name -eq 'Raven') { $env:CLAUDE_CONFIG_DIR = Join-Path $HOME '.claude/ravens' }
                    elseif ($name -eq 'Claude') { $env:CLAUDE_CONFIG_DIR = $null }
                    try {
                        Write-Log "Attempting MarketplaceRefresh for provider '$name'" -Severity Info
                        if ($name -eq 'Codex') {
                            $refreshOutput = @(& $providerExecutable.Source plugin marketplace upgrade $marketplace --json 2>&1)
                        }
                        else {
                            $refreshOutput = @(& $providerExecutable.Source plugin marketplace update $marketplace --json 2>&1)
                        }
                        $refreshExit = $LASTEXITCODE
                        if ($refreshExit -eq 0) {
                            Write-Log "MarketplaceRefresh succeeded for provider '$name'" -Severity Success
                            [System.IO.File]::WriteAllText($refreshStatePath, (Get-Date).ToUniversalTime().ToString('o', [System.Globalization.CultureInfo]::InvariantCulture))
                            $refreshedCount++
                        }
                        else {
                            Write-Log "MarketplaceRefresh failed for marketplace '$marketplace' on provider '$name': exit=$refreshExit" -Severity Warning
                            $errors.Add([pscustomobject]@{Provider=$name;Marketplace=$marketplace;Reason='MarketplaceRefreshFailed';ExitCode=$refreshExit})
                            if ($refreshExit -gt $stateExit) { $stateExit=$refreshExit }
                        }
                    }
                    catch {
                        Write-Log "MarketplaceRefresh failed for marketplace '$marketplace' on provider '$name': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                        $errors.Add([pscustomobject]@{Provider=$name;Marketplace=$marketplace;Reason='MarketplaceRefreshFailed';ExitCode=(Get-WindowsErrorCode -Exception $_)})
                        $stateExit=[Math]::Max($stateExit,(Get-WindowsErrorCode -Exception $_))
                    }
                    finally {
                        $env:CLAUDE_CONFIG_DIR = $oldConfig
                    }
                }
                }
                }
            }
            $before = Get-KeeperProviderPluginStatus -Provider $name -ProviderHome $providerConfig.Home -IncludeMarketplace $includes -ExcludeMarketplace $excludes -Catalogs $catalogs
            if (-not $before.Success) {
                $errors.Add([pscustomobject]@{Provider=$name;Reason=$before.Reason})
                if ($before.ExitCode -gt $stateExit) { $stateExit=$before.ExitCode }
                continue
            }
            foreach ($plugin in @($before.Plugins | Where-Object { $_.UpdateAvailable })) {
                $result = Invoke-KeeperProviderPluginUpdate -Plugin $plugin -ProviderHome $providerConfig.Home -Preview:(-not $applyProvider)
                $rows.Add($result)
                if (-not $result.Success) {
                    $errors.Add([pscustomobject]@{Provider=$name;Plugin=$result.Plugin;Reason=$result.Reason})
                    if ($result.ExitCode -gt $stateExit) { $stateExit=$result.ExitCode }
                }
            }
        }
        $summary="mode=$mode, updates=$($rows.Count), failures=$($errors.Count)"
        if ($errors.Count -eq 0) { Write-Log "Invoke-KeeperPluginMaintenance completed: $summary" -Severity Success }
        else { Write-Log "Invoke-KeeperPluginMaintenance finished with failures: $summary" -Severity Warning }
        $result=[pscustomobject]@{
            Success=($errors.Count -eq 0)
            ExitCode=$stateExit
            Mode=$mode
            UpdatedCount=@($rows|Where-Object {$_.Updated}).Count
            ProposedCount=$rows.Count
            RefreshedCount=$refreshedCount
            FailureCount=$errors.Count
        }
        $result.PSObject.TypeNames.Insert(0,'Groundskeeper.PluginMaintenanceResult')
        $result
    }
    finally {
        if ($null -ne $lock) {
            Exit-KeeperMaintenanceLock -Stream $lock.Stream -LockPath $lockPath
        }
    }
}
