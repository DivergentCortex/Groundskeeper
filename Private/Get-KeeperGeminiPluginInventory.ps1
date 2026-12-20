
function Get-KeeperGeminiPluginInventory {
    <#
    .SYNOPSIS
        Lists the plugin copies under the Gemini plugin root.
    .DESCRIPTION
        Gemini keeps each plugin as a plain directory copy and records neither a catalog nor an
        installed version, so this reader lists the directories that hold a plugin manifest and
        reads the version from that manifest when it carries one. Nothing here can establish a
        newer version, so no row ever reports an update. A folder whose manifest names a
        different plugin than the folder does is labelled a duplicate copy. A manifest that
        cannot be parsed keeps its row, with the reason.
    .PARAMETER PluginRoot
        Folder holding one subfolder per plugin copy.
    .EXAMPLE
        Get-KeeperGeminiPluginInventory -PluginRoot ~/.gemini/config/plugins

        Returns one row per plugin copy with its manifest version when recorded.
    .OUTPUTS
        PSCustomObject with Success, Provider, Plugins, Marketplaces, Reason, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$PluginRoot
    )

    $result = [pscustomobject]@{ Success = $false; Provider = 'Gemini'; Plugins = @(); Marketplaces = @(); Reason = 'GeminiInventoryUnavailable'; ExitCode = 13 }
    if (-not (Test-Path -LiteralPath $PluginRoot -PathType Container)) {
        Write-Log "Gemini plugin inventory found no plugin root at '$PluginRoot', no plugin copies to list" -Severity Verbose
        $result.Success = $true
        $result.Reason = $null
        $result.ExitCode = 0
        return $result
    }

    $folders = @()
    try {
        Write-Log "Attempting Gemini plugin enumeration on '$PluginRoot'" -Severity Verbose
        $folders = @(Get-ChildItem -LiteralPath $PluginRoot -Directory -Force -ErrorAction Stop | Sort-Object Name)
    }
    catch {
        Write-Log "Gemini plugin enumeration failed on '$PluginRoot': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        $result.ExitCode = Get-WindowsErrorCode -Exception $_
        return $result
    }

    $plugins = [System.Collections.Generic.List[object]]::new()
    foreach ($folder in $folders) {
        $manifestPath = @('.claude-plugin/plugin.json', 'plugin.json') |
            ForEach-Object { Join-Path $folder.FullName $_ } |
            Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
            Select-Object -First 1
        if (-not $manifestPath) { continue }

        $manifest = $null
        $reason = 'ProviderHasNoCatalog'
        try {
            Write-Log "Attempting Gemini manifest read on '$manifestPath'" -Severity Verbose
            $manifest = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            Write-Log "Gemini manifest read failed on '$manifestPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            $reason = 'ManifestInvalid'
        }

        $version = if ($manifest -and $manifest.PSObject.Properties['version']) { [string]$manifest.version } else { $null }
        $manifestName = if ($manifest -and $manifest.PSObject.Properties['name']) { [string]$manifest.name } else { $null }
        if ($reason -ne 'ManifestInvalid' -and [string]::IsNullOrWhiteSpace($version)) {
            $version = $null
            $reason = 'ManifestHasNoVersion'
        }
        $duplicate = $manifestName -and $manifestName -ne $folder.Name
        $plugins.Add([pscustomobject]@{
            Provider = 'Gemini'; Marketplace = $null; Plugin = $folder.Name; Id = $folder.Name
            Installed = $true; Enabled = $null; Scope = $null
            InstalledVersion = $version; LatestVersion = $null
            LatestVersionVerified = $false; InstallPath = $folder.FullName
            UpdateAvailable = $false
            Lifecycle = if ($duplicate) { 'Duplicate copy' } else { 'Provider-local copy' }
            Managed = $false
            VersionReason = $reason
        })
    }

    $result.Success = $true
    $result.ExitCode = 0
    $result.Reason = $null
    $result.Plugins = $plugins.ToArray()
    Write-Log "Gemini plugin inventory on '$PluginRoot': $($plugins.Count) plugin copies" -Severity Verbose
    return $result
}
