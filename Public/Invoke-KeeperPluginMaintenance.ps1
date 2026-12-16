function Invoke-KeeperPluginMaintenance {
    <#
    .SYNOPSIS
        Refreshes managed marketplaces and updates installed custom-marketplace plugins.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='Medium')]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','All')]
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
        @($config.Providers.GetEnumerator() | Where-Object { $_.Value.Enabled } | ForEach-Object { $_.Key })
    } else { $Provider }
    $includes = @($IncludeMarketplace)
    $excludes = @($ExcludeMarketplace)
    $mode = if ($Update -and -not $Preview) { 'Update' } else { 'Preview' }
    if ($PSBoundParameters.Count -eq 0) { $mode='Preview' }

    Write-Log "Starting Invoke-KeeperPluginMaintenance (mode=$mode, providers=$($providersToScan -join ','))" -Severity Info
    $lockRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'Groundskeeper'
    if (-not (Test-Path -LiteralPath $lockRoot)) { $null = New-Item -ItemType Directory -Path $lockRoot -Force }
    $lockPath = Join-Path $lockRoot 'plugin-maintenance.lock'
    $lock=Enter-KeeperMaintenanceLock -LockPath $lockPath
    if (-not $lock.Success) {
        return [pscustomobject]@{ Success=$false; ExitCode=$lock.ExitCode; Mode=$mode; UpdatedCount=0; ProposedCount=0; RefreshedCount=0; FailureCount=1 }
    }

    $rows=[System.Collections.Generic.List[object]]::new()
    $errors=[System.Collections.Generic.List[object]]::new()
    $stateExit=0
    $refreshedCount=0
    try {
        foreach ($name in $providersToScan) {
            foreach ($marketplace in $includes) {
                if ($marketplace -and $excludes -notcontains $marketplace -and $Refresh -and $mode -eq 'Update') {
                $refreshStatePath=Join-Path $lockRoot ("refresh-" + $name.ToLowerInvariant() + "-" + $marketplace.ToLowerInvariant() + ".utc")
                $refreshDue=$true
                if (-not $Force -and (Test-Path -LiteralPath $refreshStatePath)) {
                    try {
                        $lastRefresh=[datetime]::Parse(([System.IO.File]::ReadAllText($refreshStatePath)).Trim(), [System.Globalization.CultureInfo]::InvariantCulture)
                        $refreshDue=((Get-Date).ToUniversalTime()-$lastRefresh.ToUniversalTime()).TotalMinutes -ge $RefreshIntervalMinutes
                    }
                    catch { $refreshDue=$true }
                }
                if ($refreshDue) {
                $providerCommand = if ($name -eq 'Codex') { 'codex' } else { 'claude' }
                $providerExecutable = Get-Command $providerCommand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($providerExecutable) {
                    $oldConfig = $env:CLAUDE_CONFIG_DIR
                    if ($name -eq 'Raven') { $env:CLAUDE_CONFIG_DIR = Join-Path $HOME '.claude/ravens' }
                    elseif ($name -eq 'Claude') { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }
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
                    finally {
                        if ($null -eq $oldConfig) { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }
                        else { $env:CLAUDE_CONFIG_DIR = $oldConfig }
                    }
                }
                }
                }
            }
            $before = Get-KeeperProviderPluginStatus -Provider $name -IncludeMarketplace $includes -ExcludeMarketplace $excludes
            if (-not $before.Success) {
                $errors.Add([pscustomobject]@{Provider=$name;Reason=$before.Reason})
                if ($before.ExitCode -gt $stateExit) { $stateExit=$before.ExitCode }
                continue
            }
            foreach ($plugin in @($before.Plugins | Where-Object { $_.UpdateAvailable })) {
                $result = Invoke-KeeperProviderPluginUpdate -Plugin $plugin -Refresh:$false -Preview:(($mode -eq 'Preview') -or $WhatIfPreference)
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
        Exit-KeeperMaintenanceLock -Stream $lock.Stream -LockPath $lockPath
    }
}
