function Get-KeeperProviderPluginStatus {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude', 'Raven', 'Codex')]
        [string]$Provider,

        [string[]]$IncludeMarketplace = @(),
        [string[]]$ExcludeMarketplace = @(),
        [switch]$Available
    )

    $providerCommand = if ($Provider -eq 'Codex') { 'codex' } else { 'claude' }
    $resolve = Get-Command $providerCommand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $resolve) {
        Write-Log "PluginInventory found no '$providerCommand' executable for provider '$Provider'" -Severity Warning
        return [pscustomobject]@{ Success = $false; Provider = $Provider; Plugins = @(); Marketplaces = @(); Reason = 'ProviderExecutableMissing'; ExitCode = 2 }
    }

    $oldConfig = $env:CLAUDE_CONFIG_DIR
    if ($Provider -eq 'Raven') { $env:CLAUDE_CONFIG_DIR = Join-Path $HOME '.claude/ravens' }
    elseif ($Provider -eq 'Claude') { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }

    try {
        $marketplaces = [System.Collections.Generic.List[object]]::new()
        $plugins = [System.Collections.Generic.List[object]]::new()

        if ($Provider -eq 'Codex') {
            try {
                Write-Log "Attempting MarketplaceInventory on Codex" -Severity Verbose
                $marketOutput = @(& $resolve.Source plugin marketplace list --json 2>&1)
                $marketExit = $LASTEXITCODE
                $marketText = ($marketOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | Out-String).Trim()
                if ($marketExit -eq 0 -and $marketText) {
                    $marketJson = $marketText | ConvertFrom-Json -ErrorAction Stop
                    foreach ($market in @($marketJson.marketplaces)) {
                        $excluded = $ExcludeMarketplace -contains $market.name -or $market.name -match '(?i)(official|openai|anthropic)'
                        $included = (@($IncludeMarketplace).Count -eq 0 -or $IncludeMarketplace -contains $market.name)
                        if ($included -and -not $excluded) { $marketplaces.Add([pscustomobject]@{ Provider='Codex'; Name=$market.name; Root=$market.root; Source=$market.marketplaceSource }) }
                    }
                }
                else {
                    Write-Log "MarketplaceInventory failed on Codex: exit=$marketExit" -Severity Warning
                }
            }
            catch {
                Write-Log "MarketplaceInventory failed on Codex: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }

            try {
                Write-Log "Attempting PluginInventory on Codex" -Severity Verbose
                $args = @('plugin', 'list', '--json')
                if ($Available) { $args += '--available' }
                $pluginOutput = @(& $resolve.Source @args 2>&1)
                $pluginExit = $LASTEXITCODE
                $pluginText = ($pluginOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | Out-String).Trim()
                if ($pluginExit -eq 0 -and $pluginText) {
                    $pluginJson = $pluginText | ConvertFrom-Json -ErrorAction Stop
                    foreach ($plugin in @($pluginJson.installed)) {
                        $excluded = $ExcludeMarketplace -contains $plugin.marketplaceName -or $plugin.marketplaceName -match '(?i)(official|openai|anthropic)'
                        $included = (@($IncludeMarketplace).Count -eq 0 -or $IncludeMarketplace -contains $plugin.marketplaceName)
                            $providerManaged=$plugin.marketplaceName -match '(?i)(openai|bundled|curated|primary)'
                            $custom=$included -and -not $excluded
                            if ($custom -or $providerManaged) {
                                $lifecycle=if ($providerManaged){'Provider-managed'}else{'Custom marketplace'}
                                $latest=$null
                                $latestVerified=$false
                            $plugins.Add([pscustomobject]@{
                                Provider=$Provider; Marketplace=$plugin.marketplaceName; Plugin=$plugin.name; Id=$plugin.pluginId
                                Installed=[bool]$plugin.installed; Enabled=[bool]$plugin.enabled; Scope=$null
                                    InstalledVersion=[string]$plugin.version; LatestVersion=$latest
                                    LatestVersionVerified=$latestVerified
                                InstallPath=if ($plugin.source.path) {[string]$plugin.source.path} else {$null}
                                    UpdateAvailable=$false
                                    Lifecycle=$lifecycle
                                    Managed=$custom
                                    VersionReason='Independent latest marketplace version unavailable'
                            })
                        }
                    }
                }
                else {
                    Write-Log "PluginInventory failed on Codex: exit=$pluginExit" -Severity Warning
                    return [pscustomobject]@{ Success=$false; Provider=$Provider; Plugins=@(); Marketplaces=$marketplaces.ToArray(); Reason='PluginInventoryFailed'; ExitCode=if ($pluginExit -ne 0){[int]$pluginExit}else{13} }
                }
            }
            catch {
                Write-Log "PluginInventory failed on Codex: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return [pscustomobject]@{ Success=$false; Provider=$Provider; Plugins=@(); Marketplaces=$marketplaces.ToArray(); Reason='PluginInventoryUnreadable'; ExitCode=13 }
            }
        }
        else {
            try {
                Write-Log "Attempting MarketplaceInventory on provider '$Provider'" -Severity Verbose
                $marketOutput = @(& $resolve.Source plugin marketplace list --json 2>&1)
                $marketExit = $LASTEXITCODE
                $marketText = ($marketOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | Out-String).Trim()
                if ($marketExit -eq 0 -and $marketText) {
                    $marketJson = $marketText | ConvertFrom-Json -ErrorAction Stop
                    foreach ($market in @($marketJson)) {
                        $excluded = $ExcludeMarketplace -contains $market.name -or $market.name -match '(?i)(official|openai|anthropic)'
                        $included = (@($IncludeMarketplace).Count -eq 0 -or $IncludeMarketplace -contains $market.name)
                        if ($included -and -not $excluded) { $marketplaces.Add([pscustomobject]@{ Provider=$Provider; Name=$market.name; Root=$market.installLocation; Source=$market.source }) }
                    }
                }
            }
            catch {
                Write-Log "MarketplaceInventory failed on provider '$Provider': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }

            try {
                Write-Log "Attempting PluginInventory on provider '$Provider'" -Severity Verbose
                $args = @('plugin', 'list', '--json')
                if ($Available) { $args += @('--available') }
                $pluginOutput = @(& $resolve.Source @args 2>&1)
                $pluginExit = $LASTEXITCODE
                $pluginText = ($pluginOutput | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | Out-String).Trim()
                if ($pluginExit -eq 0 -and $pluginText) {
                    $pluginJson = $pluginText | ConvertFrom-Json -ErrorAction Stop
                    foreach ($plugin in @($pluginJson)) {
                        if ($plugin.id -match '^(.+)@([^@]+)$') {
                            $name = $Matches[1]; $marketplace = $Matches[2]
                            $excluded = $ExcludeMarketplace -contains $marketplace -or $marketplace -match '(?i)(official|openai|anthropic)'
                            $included = (@($IncludeMarketplace).Count -eq 0 -or $IncludeMarketplace -contains $marketplace)
                            $providerManaged=$plugin.scope -eq 'synced' -or $marketplace -eq 'builtin'
                            $custom=$included -and -not $excluded -and -not $providerManaged
                            if ($custom -or $providerManaged) {
                                $latest=$null
                                $latestVerified=$false
                                if ($custom -and $plugin.folderVersion) {
                                    $latest=[string]$plugin.folderVersion
                                    $latestVerified=$true
                                }
                                $legacy=$custom -and $name -ieq 'fleet-tools' -and -not $latestVerified
                                $lifecycle=if ($plugin.scope -eq 'synced'){'Synced provider component'}elseif($marketplace -eq 'builtin'){'Provider-managed Claude component'}elseif($legacy){'Legacy custom marketplace plugin'}elseif($custom){'Custom marketplace'}else{'Provider-managed'}
                                $versionReason=if ($providerManaged){'Provider-managed; follows provider application lifecycle'}elseif($legacy){'No longer present in the registered DivergentCortex marketplace manifest'}elseif(-not $latestVerified){'Latest marketplace version unavailable'}else{if($latest -eq [string]$plugin.version){'Marketplace and installation versions match'}else{'Marketplace version differs from installation'}}
                                $plugins.Add([pscustomobject]@{
                                    Provider=$Provider; Marketplace=$marketplace; Plugin=$name; Id=$plugin.id
                                    Installed=$true; Enabled=[bool]$plugin.enabled; Scope=$plugin.scope
                                    InstalledVersion=[string]$plugin.version; LatestVersion=$latest
                                    LatestVersionVerified=$latestVerified
                                    InstallPath=[string]$plugin.installPath
                                    UpdateAvailable=($latestVerified -and [string]$plugin.version -ne $latest)
                                    Lifecycle=$lifecycle
                                    Managed=$custom
                                    VersionReason=$versionReason
                                })
                            }
                        }
                    }
                }
                else {
                    Write-Log "PluginInventory failed on provider '$Provider': exit=$pluginExit" -Severity Warning
                    return [pscustomobject]@{ Success=$false; Provider=$Provider; Plugins=@(); Marketplaces=$marketplaces.ToArray(); Reason='PluginInventoryFailed'; ExitCode=if ($pluginExit -ne 0){[int]$pluginExit}else{13} }
                }
            }
            catch {
                Write-Log "PluginInventory failed on provider '$Provider': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return [pscustomobject]@{ Success=$false; Provider=$Provider; Plugins=@(); Marketplaces=$marketplaces.ToArray(); Reason='PluginInventoryUnreadable'; ExitCode=13 }
            }
        }

        Write-Log "PluginInventory succeeded for provider '$Provider': $($marketplaces.Count) marketplace(s), $($plugins.Count) installed plugin(s)" -Severity Success
        return [pscustomobject]@{ Success=$true; Provider=$Provider; Plugins=$plugins.ToArray(); Marketplaces=$marketplaces.ToArray(); Reason=$null; ExitCode=0 }
    }
    finally {
        if ($null -eq $oldConfig) { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }
        else { $env:CLAUDE_CONFIG_DIR = $oldConfig }
    }
}
