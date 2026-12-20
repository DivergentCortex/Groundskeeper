function Get-KeeperRegisteredPluginVersion {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Marketplace,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Plugin,

        [Parameter(Mandatory)]
        [ValidateSet('Claude', 'Raven', 'Codex')]
        [string]$Provider,

        [Parameter(Mandatory)]
        [hashtable]$Catalogs
    )

    $result = [pscustomobject]@{ Version = $null; Listed = $null; Reason = 'MarketplaceRootUnavailable' }
    if ([string]::IsNullOrWhiteSpace($Marketplace.Root)) { return $result }

    $catalogChoices = if ($Provider -eq 'Codex') {
        '.agents/plugins/marketplace.json', '.claude-plugin/marketplace.json'
    } else {
        '.claude-plugin/marketplace.json'
    }
    $catalogPath = $null
    foreach ($relativePath in $catalogChoices) {
        $candidate = Join-Path $Marketplace.Root $relativePath
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $catalogPath = $candidate
            break
        }
    }
    if (-not $catalogPath) {
        $result.Reason = 'RegisteredCatalogUnavailable'
        return $result
    }

    if (-not $Catalogs.ContainsKey($catalogPath)) {
        try {
            Write-Log "Attempting CatalogRead on '$catalogPath'" -Severity Verbose
            $catalogText = Get-Content -LiteralPath $catalogPath -Raw -ErrorAction Stop
            Write-Log "CatalogRead succeeded on '$catalogPath'" -Severity Verbose
        }
        catch {
            Write-Log "CatalogRead failed on '$catalogPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            $Catalogs[$catalogPath] = $null
        }
        if (-not $Catalogs.ContainsKey($catalogPath)) {
            try {
                Write-Log "Attempting CatalogParse on '$catalogPath'" -Severity Verbose
                $Catalogs[$catalogPath] = ConvertFrom-Json -InputObject $catalogText -ErrorAction Stop
                Write-Log "CatalogParse succeeded on '$catalogPath'" -Severity Verbose
            }
            catch {
                Write-Log "CatalogParse failed on '$catalogPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                $Catalogs[$catalogPath] = $null
            }
        }
    }

    $catalog = $Catalogs[$catalogPath]
    if ($null -eq $catalog -or $catalog.name -ine $Marketplace.Name -or $null -eq $catalog.PSObject.Properties['plugins']) {
        $result.Reason = 'RegisteredCatalogInvalid'
        return $result
    }

    $entries = @($catalog.plugins | Where-Object name -IEQ $Plugin)
    $result.Listed = $entries.Count -gt 0
    if ($entries.Count -ne 1) {
        $result.Reason = if ($result.Listed) { 'AmbiguousCatalogEntry' } else { 'NotListedInRegisteredMarketplace' }
        return $result
    }

    $entry = $entries[0]
    $source = if ($entry.source -is [string]) { $entry.source }
              elseif ($entry.source.source -eq 'local') { $entry.source.path }
              else { $null }
    if (-not $source -or $source -notmatch '^\./') {
        $result.Reason = 'SourceNotLocallyResolved'
        return $result
    }

    try {
        Write-Log "Attempting PluginSourceResolve for '$Plugin' in '$catalogPath'" -Severity Verbose
        $root = [System.IO.Path]::GetFullPath($Marketplace.Root).TrimEnd('/', '\')
        $sourceRoot = [System.IO.Path]::GetFullPath((Join-Path $root $source))
        $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
        if (-not $sourceRoot.StartsWith($root + [System.IO.Path]::DirectorySeparatorChar, $comparison)) {
            $result.Reason = 'SourceOutsideRegisteredRoot'
            return $result
        }
        Write-Log "PluginSourceResolve succeeded for '$Plugin' in '$catalogPath'" -Severity Verbose
    }
    catch {
        Write-Log "PluginSourceResolve failed for '$Plugin' in '$catalogPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        $result.Reason = 'SourcePathInvalid'
        return $result
    }

    $manifestChoices = if ($Provider -eq 'Codex') {
        'plugin.json', '.codex-plugin/plugin.json', '.claude-plugin/plugin.json'
    } else {
        '.claude-plugin/plugin.json'
    }
    foreach ($relativePath in $manifestChoices) {
        $manifestPath = Join-Path $sourceRoot $relativePath
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { continue }
        try {
            Write-Log "Attempting PluginManifestRead on '$manifestPath'" -Severity Verbose
            $manifestText = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop
            Write-Log "PluginManifestRead succeeded on '$manifestPath'" -Severity Verbose
        }
        catch {
            Write-Log "PluginManifestRead failed on '$manifestPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            $result.Reason = 'SourceManifestUnreadable'
            return $result
        }
        try {
            Write-Log "Attempting PluginManifestParse on '$manifestPath'" -Severity Verbose
            $manifest = ConvertFrom-Json -InputObject $manifestText -ErrorAction Stop
            Write-Log "PluginManifestParse succeeded on '$manifestPath'" -Severity Verbose
        }
        catch {
            Write-Log "PluginManifestParse failed on '$manifestPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            $result.Reason = 'SourceManifestInvalid'
            return $result
        }
        if (-not [string]::IsNullOrWhiteSpace($manifest.version)) {
            $result.Version = [string]$manifest.version
            $result.Reason = 'RegisteredSourceManifest'
            return $result
        }
    }

    if ($Provider -ne 'Codex' -and (Test-Path -LiteralPath $sourceRoot -PathType Container) -and
        -not [string]::IsNullOrWhiteSpace($entry.version)) {
        $result.Version = [string]$entry.version
        $result.Reason = 'RegisteredCatalogEntry'
        return $result
    }

    $result.Reason = 'RegisteredSourceVersionUnavailable'
    return $result
}
