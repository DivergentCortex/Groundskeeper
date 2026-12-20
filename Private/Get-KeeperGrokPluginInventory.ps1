
function Get-KeeperGrokPluginInventory {
    <#
    .SYNOPSIS
        Lists the plugins Grok reports as installed.
    .DESCRIPTION
        Runs Grok's own installed-plugin listing (grok plugin list --json) and maps each entry to a
        plugin row. The program is taken from <ProviderHome>/bin/grok when present, otherwise
        from the path. Grok exposes no catalog this reader trusts to compare against, so no row
        reports a latest version or an update. An empty list, or a machine with no grok program,
        is a successful empty inventory. A listing that exits non-zero, is not a JSON list or
        holds entries with no plugin name fails with its reason and the native exit code, so
        a broken reader is never mistaken for an empty install.
    .PARAMETER ProviderHome
        Grok home folder, used to find bin/grok.
    .PARAMETER IncludeMarketplace
        When set, only plugins from these marketplaces are listed.
    .PARAMETER ExcludeMarketplace
        Plugins from these marketplaces are left out.
    .EXAMPLE
        Get-KeeperGrokPluginInventory -ProviderHome ~/.grok -IncludeMarketplace divergentcortex

        Returns the installed Grok plugins from the divergentcortex marketplace.
    .OUTPUTS
        PSCustomObject with Success, Provider, Plugins, Marketplaces, Reason, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [string]$ProviderHome,

        [string[]]$IncludeMarketplace = @(),
        [string[]]$ExcludeMarketplace = @()
    )

    $result = [pscustomobject]@{ Success = $false; Provider = 'Grok'; Plugins = @(); Marketplaces = @(); Reason = 'ProviderExecutableMissing'; ExitCode = 2 }
    if (-not $ProviderHome) { $ProviderHome = Join-Path $HOME '.grok' }

    $program = Join-Path (Join-Path $ProviderHome 'bin') 'grok'
    if (-not (Test-Path -LiteralPath $program -PathType Leaf)) {
        $found = Get-Command grok -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $program = if ($found) { $found.Source } else { $null }
    }
    if (-not $program) {
        Write-Log "Grok plugin inventory found no 'grok' under '$ProviderHome' or on the path, so no Grok plugins are installed" -Severity Verbose
        $result.Success = $true
        $result.Reason = $null
        $result.ExitCode = 0
        return $result
    }

    $result.Reason = 'InstalledInventoryUnavailable'
    $result.ExitCode = 13
    $json = $null
    try {
        Write-Log "Attempting Grok installed inventory with '$program'" -Severity Verbose
        $lines = @(& $program plugin list --json 2>&1)
        $nativeExit = $LASTEXITCODE
        if ($nativeExit -ne 0) {
            Write-Log "Grok installed inventory failed with '$program': exit=$nativeExit" -Severity Warning
            $result.ExitCode = $nativeExit
            return $result
        }
        $json = ($lines | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join [Environment]::NewLine
    }
    catch {
        Write-Log "Grok installed inventory failed with '$program': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }

    $installed = @()
    try {
        Write-Log "Attempting Grok installed inventory parse" -Severity Verbose
        if ([string]::IsNullOrWhiteSpace($json)) {
            Write-Log "Grok installed inventory returned no JSON from '$program'" -Severity Warning
            return $result
        }
        if (-not $json.TrimStart().StartsWith('[')) {
            Write-Log "Grok installed inventory from '$program' is not a JSON list, so it cannot be read as plugin entries" -Severity Warning
            return $result
        }
        $installed = @(ConvertFrom-Json -InputObject $json -ErrorAction Stop | Where-Object { $null -ne $_ })
        $unnamed = @($installed | Where-Object { -not ($_.PSObject.Properties.Name -contains 'name') -or [string]::IsNullOrWhiteSpace([string]$_.name) }).Count
        if ($unnamed -gt 0) {
            Write-Log "Grok installed inventory from '$program' holds $unnamed entr$(if ($unnamed -eq 1) { 'y' } else { 'ies' }) with no plugin name, so its shape is not trusted" -Severity Warning
            return $result
        }
    }
    catch {
        Write-Log "Grok installed inventory parse failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }

    $plugins = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $installed) {
        $name = [string]$entry.name
        $marketName = [string]$entry.marketplace
        if (-not $name) { continue }
        if ($ExcludeMarketplace -contains $marketName) { continue }
        if ($IncludeMarketplace.Count -gt 0 -and $IncludeMarketplace -notcontains $marketName) { continue }
        $version = [string]$entry.version
        $plugins.Add([pscustomobject]@{
            Provider = 'Grok'; Marketplace = $marketName; Plugin = $name
            Id = if ($marketName) { "$name@$marketName" } else { $name }
            Installed = $true; Enabled = $null; Scope = $null
            InstalledVersion = if ($version) { $version } else { $null }; LatestVersion = $null
            LatestVersionVerified = $false; InstallPath = $null
            UpdateAvailable = $false
            Lifecycle = 'Provider-managed'
            Managed = $false
            VersionReason = 'ProviderHasNoCatalog'
        })
    }

    $result.Success = $true
    $result.ExitCode = 0
    $result.Reason = $null
    $result.Plugins = $plugins.ToArray()
    Write-Log "Grok plugin inventory: $($installed.Count) installed, $($plugins.Count) in the marketplace policy" -Severity Verbose
    return $result
}
