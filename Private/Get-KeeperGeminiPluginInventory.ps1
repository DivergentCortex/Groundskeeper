function Get-KeeperGeminiPluginInventory {
    <#
    .SYNOPSIS
        Lists the plugins Antigravity (Gemini) has installed, enabled or built in.
    .DESCRIPTION
        The Gemini provider is the Antigravity CLI. Its own `agy plugin list --json` names the
        installed plugins, whether each is enabled and where it lives (the plugin root,
        ~/.gemini/config/plugins). Built-in plugins such as swarm ship inside Antigravity under
        <home>/antigravity-cli/builtin/plugins and are listed as built in, with no version.

        The installed version is the version field of the plugin's own manifest. It is compared
        with the registered marketplace source manifest the same way Claude and Codex are, so a
        copy older than its source reports an update. Antigravity writes a manifest with only the
        name when it imports or installs a plugin, so a copy with no version while its source has
        one is compared by content with Test-KeeperPluginContentCurrent: identical content
        reports the source version as installed, and anything else is reported stale.

        A folder under the plugin root that the CLI does not list is not loaded. It is returned
        in UnloadedCopies with the reason, never as a plugin. The plugin_data folders hold
        per-plugin data and are not read. When the CLI cannot be run the result fails with its
        reason, because the loaded set cannot be known.
    .PARAMETER PluginRoot
        The folder holding one subfolder per installed plugin.
    .PARAMETER ProviderHome
        The Gemini home, used to find Antigravity's built-in plugins.
    .PARAMETER RegisteredMarketplace
        Registered marketplaces (Name, Root) whose catalogs name the available versions.
    .PARAMETER Catalogs
        Catalog cache shared across providers.
    .EXAMPLE
        Get-KeeperGeminiPluginInventory -PluginRoot ~/.gemini/config/plugins -ProviderHome ~/.gemini

        Returns one row per installed or built-in plugin and the unloaded folders.
    .OUTPUTS
        PSCustomObject with Success, Provider, Plugins, Marketplaces, UnloadedCopies, Reason, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$PluginRoot,

        [AllowEmptyString()]
        [string]$ProviderHome = '',

        [object[]]$RegisteredMarketplace = @(),

        [hashtable]$Catalogs = @{}
    )

    $result = [pscustomobject]@{ Success = $false; Provider = 'Gemini'; Plugins = @(); Marketplaces = @(); UnloadedCopies = @(); Reason = 'GeminiInventoryUnavailable'; ExitCode = 13 }
    $builtinRoot = if ($ProviderHome) { Join-Path (Join-Path (Join-Path $ProviderHome 'antigravity-cli') 'builtin') 'plugins' } else { $null }
    $hasRoot = Test-Path -LiteralPath $PluginRoot -PathType Container
    $hasBuiltin = $builtinRoot -and (Test-Path -LiteralPath $builtinRoot -PathType Container)
    if (-not $hasRoot -and -not $hasBuiltin) {
        Write-Log "Gemini plugin inventory found no plugin root at '$PluginRoot' and no built-in plugins, no plugins to list" -Severity Verbose
        $result.Success = $true
        $result.Reason = $null
        $result.ExitCode = 0
        return $result
    }

    $listing = Get-KeeperAntigravityPluginList
    if (-not $listing.Success) {
        $result.Reason = $listing.Reason
        $result.ExitCode = $listing.ExitCode
        return $result
    }

    $plugins = [System.Collections.Generic.List[object]]::new()
    foreach ($installed in $listing.Plugins) {
        $name = [string]$installed.name
        $path = [string]$installed.path
        $installedManifest = Get-KeeperManifestVersion -Directory $path -ManifestPath 'plugin.json', '.claude-plugin/plugin.json'
        $version = $installedManifest.Version
        $reason = if ($installedManifest.Reason) { 'ManifestInvalid' } else { $null }

        $available = $null
        $marketName = $null
        foreach ($market in $RegisteredMarketplace) {
            $candidate = Get-KeeperRegisteredPluginVersion -Marketplace $market -Plugin $name -Provider Claude -Catalogs $Catalogs
            if ($candidate.Listed) { $available = $candidate; $marketName = [string]$market.Name; break }
            if ($null -eq $available) { $available = $candidate }
        }
        $latest = if ($available) { $available.Version } else { $null }
        $contentCheck = $null
        if ($latest -and -not $version -and $null -eq $reason -and $available.SourceRoot) {
            $contentCheck = Test-KeeperPluginContentCurrent -InstalledRoot $path -SourceRoot $available.SourceRoot
            if ($contentCheck.Current) { $version = $latest }
        }
        $installedNumber = $null
        $latestNumber = $null
        $comparable = $version -and $latest -and [version]::TryParse($version, [ref]$installedNumber) -and [version]::TryParse([string]$latest, [ref]$latestNumber)
        $stale = [bool]($comparable -and $latestNumber -gt $installedNumber) -or [bool]($latest -and -not $version)
        if ($null -ne $reason) { }
        elseif ($contentCheck -and $contentCheck.Current) { $reason = 'ContentMatchesSource' }
        elseif ($latest -and -not $version) { $reason = if ($contentCheck -and $contentCheck.Success) { $contentCheck.Reason } else { 'UnversionedCopy' } }
        elseif ($stale) { $reason = 'InstalledOlderThanSource' }
        elseif ($available) { $reason = $available.Reason }
        else { $reason = 'NoRegisteredMarketplace' }

        $plugins.Add([pscustomobject]@{
            Provider = 'Gemini'; Marketplace = $marketName; Plugin = $name; Id = $name
            Installed = $true; Enabled = [bool]$installed.enabled; Scope = [string]$installed.source
            InstalledVersion = $version; LatestVersion = $latest
            LatestVersionVerified = [bool]$latest; InstallPath = $path
            SourceVersion = if ($available) { $available.SourceVersion } else { $null }
            StagedCopyStale = [bool]($available -and $available.StagedCopyStale)
            UpdateAvailable = $stale
            Lifecycle = if ($available -and $available.Listed) { 'Custom marketplace' } else { 'Provider-local copy' }
            Managed = $false
            VersionReason = $reason
        })
    }

    if ($hasBuiltin) {
        foreach ($folder in @(Get-ChildItem -LiteralPath $builtinRoot -Directory -Force -ErrorAction SilentlyContinue | Sort-Object Name)) {
            $plugins.Add([pscustomobject]@{
                Provider = 'Gemini'; Marketplace = $null; Plugin = $folder.Name; Id = $folder.Name
                Installed = $true; Enabled = $true; Scope = 'built-in'
                InstalledVersion = $null; LatestVersion = $null
                LatestVersionVerified = $false; InstallPath = $folder.FullName
                SourceVersion = $null; StagedCopyStale = $false
                UpdateAvailable = $false
                Lifecycle = 'Built in'
                Managed = $false
                VersionReason = 'ShipsWithAntigravity'
            })
        }
    }

    $unloaded = [System.Collections.Generic.List[object]]::new()
    if ($hasRoot) {
        $loadedNames = @($listing.Plugins | ForEach-Object { [string]$_.name })
        foreach ($folder in @(Get-ChildItem -LiteralPath $PluginRoot -Directory -Force -ErrorAction SilentlyContinue | Sort-Object Name)) {
            if ($loadedNames -contains $folder.Name -or $folder.Name -like '*.stale-snapshot') { continue }
            $hasManifest = Test-Path -LiteralPath (Join-Path $folder.FullName 'plugin.json') -PathType Leaf
            $unloaded.Add([pscustomobject]@{
                Name = $folder.Name
                Path = $folder.FullName
                Reason = if ($hasManifest) { 'NotListedByAntigravity' } else { 'NoRootPluginJson' }
            })
        }
    }

    $result.Success = $true
    $result.ExitCode = 0
    $result.Reason = $null
    $result.Plugins = $plugins.ToArray()
    $result.UnloadedCopies = $unloaded.ToArray()
    Write-Log "Gemini plugin inventory on '$PluginRoot': $($plugins.Count) plugin(s), $($unloaded.Count) unloaded folder(s)" -Severity Verbose
    return $result
}
