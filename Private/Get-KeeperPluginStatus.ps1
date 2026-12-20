function Get-KeeperProviderPluginStatus {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude', 'Raven', 'Codex', 'Gemini', 'Grok')]
        [string]$Provider,

        [AllowEmptyString()]
        [string]$ProviderHome,

        [AllowEmptyString()]
        [string]$PluginRoot,

        [string[]]$IncludeMarketplace = @(),
        [string[]]$ExcludeMarketplace = @(),

        [hashtable]$Catalogs = @{},

        [object[]]$RegisteredMarketplace = @()
    )

    if ($Provider -eq 'Gemini') {
        $geminiHome = if ($ProviderHome) { $ProviderHome } else { Join-Path $HOME '.gemini' }
        $geminiRoot = if ($PluginRoot) { $PluginRoot } else { Join-Path (Join-Path $geminiHome 'config') 'plugins' }
        return (Get-KeeperGeminiPluginInventory -PluginRoot $geminiRoot -ProviderHome $geminiHome -RegisteredMarketplace $RegisteredMarketplace -Catalogs $Catalogs)
    }
    if ($Provider -eq 'Grok') {
        return (Get-KeeperGrokPluginInventory -ProviderHome $ProviderHome -IncludeMarketplace $IncludeMarketplace -ExcludeMarketplace $ExcludeMarketplace)
    }

    $isCodex = $Provider -eq 'Codex'
    if (-not $ProviderHome) {
        $folder = switch ($Provider) { 'Codex' { '.codex' } 'Raven' { '.claude/ravens' } default { '.claude' } }
        $ProviderHome = Join-Path $HOME $folder
    }
    $result = [pscustomobject]@{ Success = $false; Provider = $Provider; Plugins = @(); Marketplaces = @(); Reason = 'ProviderExecutableMissing'; ExitCode = 2 }
    $priorCodexHome = $null
    if ($isCodex) {
        $cli = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cli) {
            Write-Log "Plugin inventory cannot find 'codex' for '$Provider'" -Severity Warning
            return $result
        }
        $priorCodexHome = $env:CODEX_HOME
        $env:CODEX_HOME = $ProviderHome
    }

    $payload = @{}
    try {
        foreach ($query in 'Marketplaces', 'Installed') {
            $result.Reason = $query + 'InventoryUnavailable'
            $result.ExitCode = 13
            if ($isCodex) {
                $nativeArgs = if ($query -eq 'Marketplaces') { @('marketplace', 'list', '--json') } else { @('list', '--json') }
                try {
                    Write-Log "Attempting $query inventory for '$Provider'" -Severity Verbose
                    $lines = @(& $cli.Source plugin @nativeArgs 2>&1)
                    $nativeExit = $LASTEXITCODE
                    if ($nativeExit -ne 0) {
                        Write-Log "$query inventory failed for '$Provider': exit=$nativeExit" -Severity Warning
                        $result.ExitCode = $nativeExit
                        return $result
                    }
                    $json = ($lines | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join [Environment]::NewLine
                }
                catch {
                    Write-Log "$query inventory failed for '$Provider': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    return $result
                }
            }
            else {
                $relativePath = if ($query -eq 'Marketplaces') { 'plugins/known_marketplaces.json' } else { 'plugins/installed_plugins.json' }
                $inventoryPath = Join-Path $ProviderHome $relativePath
                try {
                    Write-Log "Attempting $query inventory read on '$inventoryPath'" -Severity Verbose
                    $json = Get-Content -LiteralPath $inventoryPath -Raw -ErrorAction Stop
                    Write-Log "$query inventory read succeeded on '$inventoryPath'" -Severity Verbose
                }
                catch {
                    Write-Log "$query inventory read failed on '$inventoryPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    return $result
                }
            }

            try {
                Write-Log "Attempting $query inventory parse for '$Provider'" -Severity Verbose
                if ([string]::IsNullOrWhiteSpace($json)) {
                    Write-Log "$query inventory returned no JSON for '$Provider'" -Severity Warning
                    return $result
                }
                $parsed = ConvertFrom-Json -InputObject $json -ErrorAction Stop
                if ($isCodex) {
                    $key = if ($query -eq 'Marketplaces') { 'marketplaces' } else { 'installed' }
                    if ($null -eq $parsed -or $null -eq $parsed.PSObject.Properties[$key]) {
                        Write-Log "$query inventory JSON for '$Provider' has no '$key' field" -Severity Warning
                        return $result
                    }
                    $payload[$query] = @($parsed.$key)
                }
                elseif ($query -eq 'Marketplaces') {
                    $payload[$query] = @(foreach ($registration in $parsed.PSObject.Properties) {
                        [pscustomobject]@{ Name = $registration.Name; InstallLocation = $registration.Value.installLocation }
                    })
                }
                else {
                    if ($null -eq $parsed -or $null -eq $parsed.PSObject.Properties['plugins']) {
                        Write-Log "Installed inventory JSON for '$Provider' has no 'plugins' field" -Severity Warning
                        return $result
                    }
                    $payload[$query] = @(foreach ($registration in $parsed.plugins.PSObject.Properties) {
                        foreach ($installation in $registration.Value) {
                            [pscustomobject]@{
                                Id = $registration.Name; Scope = $installation.scope; Version = $installation.version
                                InstallPath = $installation.installPath; Enabled = $null
                            }
                        }
                    })
                }
                Write-Log "$query inventory parsed for '$Provider'" -Severity Verbose
            }
            catch {
                Write-Log "$query inventory parse failed for '$Provider': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return $result
            }
        }
    }
    finally {
        if ($isCodex) { $env:CODEX_HOME = $priorCodexHome }
    }

    $marketRows = @($payload.Marketplaces | ForEach-Object { $_ })
    Write-Log "Marketplace inventory for '$Provider': $($marketRows.name -join ', '); includes=$($IncludeMarketplace -join ', ')" -Severity Verbose
    $registered = @{}
    foreach ($market in $marketRows) {
        if (-not $market.name -or $ExcludeMarketplace -contains $market.name -or
            ($IncludeMarketplace.Count -gt 0 -and $IncludeMarketplace -notcontains $market.name)) { continue }
        $root = if ($Provider -eq 'Codex') { $market.root } else { $market.installLocation }
        $registered[$market.name] = [pscustomobject]@{ Provider = $Provider; Name = $market.name; Root = $root }
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $plugins = [System.Collections.Generic.List[object]]::new()
    foreach ($plugin in $payload.Installed) {
        if ($Provider -eq 'Codex') {
            if (-not $plugin.installed) { continue }
            $marketName = [string]$plugin.marketplaceName
            $name = [string]$plugin.name
            $id = [string]$plugin.pluginId
            $scope = $null
            $installPath = [string]$plugin.source.path
        }
        else {
            if ($plugin.scope -in 'synced', 'builtin' -or $plugin.id -notmatch '^(.+)@([^@]+)$') { continue }
            $name = $Matches[1]
            $marketName = $Matches[2]
            $id = [string]$plugin.id
            $scope = $plugin.scope
            $installPath = [string]$plugin.installPath
        }
        if (-not $name -or -not $id -or -not $marketName -or -not $registered.ContainsKey($marketName)) { continue }
        if (-not $seen.Add("$id|$scope|$installPath")) { continue }

        $available = Get-KeeperRegisteredPluginVersion -Marketplace $registered[$marketName] -Plugin $name -Provider $Provider -Catalogs $Catalogs
        $installedVersion = [string]$plugin.version
        $installedNumber = $null
        $availableNumber = $null
        $comparable = [version]::TryParse($installedVersion, [ref]$installedNumber) -and
            [version]::TryParse([string]$available.Version, [ref]$availableNumber)
        $plugins.Add([pscustomobject]@{
            Provider = $Provider; Marketplace = $marketName; Plugin = $name; Id = $id
            Installed = $true; Enabled = [bool]$plugin.enabled; Scope = $scope
            InstalledVersion = $installedVersion; LatestVersion = $available.Version
            LatestVersionVerified = [bool]$available.Version; InstallPath = $installPath
            SourceVersion = $available.SourceVersion; StagedCopyStale = $available.StagedCopyStale
            UpdateAvailable = $comparable -and $availableNumber -gt $installedNumber
            Lifecycle = if ($available.Listed -eq $false) { 'Legacy custom marketplace plugin' } else { 'Custom marketplace' }
            Managed = $available.Listed -ne $false
            VersionReason = $available.Reason
        })
    }

    $result.Success = $true
    $result.ExitCode = 0
    $result.Reason = $null
    $result.Plugins = $plugins.ToArray()
    $result.Marketplaces = @($registered.Values)
    Write-Log "PluginInventory for '$Provider': $($registered.Count) registered custom marketplace(s), $($plugins.Count) custom installation(s)" -Severity Verbose
    return $result
}
