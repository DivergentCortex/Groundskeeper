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
        [string[]]$ExcludeMarketplace
    )

    Write-Log "Starting Get-KeeperPluginStatus (providers=$($Provider -join ','))" -Severity Info
    $includes = [System.Collections.Generic.List[string]]::new()
    foreach ($marketplace in @($IncludeMarketplace)) { if ($marketplace) { $includes.Add([string]$marketplace) } }
    $excludes = @($ExcludeMarketplace)
    if ($excludes.Count -eq 0) { $excludes = @('claude-plugins-official','openai-primary-runtime','openai-bundled','openai-curated','openai-curated-remote') }
    $providersToScan = if ($Provider -contains 'All') { @('Claude','Raven','Codex') } else { $Provider }
    $rows = [System.Collections.Generic.List[object]]::new()
    $success = $true
    foreach ($name in $providersToScan) {
        $inventory = Get-KeeperProviderPluginStatus -Provider $name -IncludeMarketplace $includes.ToArray() -ExcludeMarketplace $excludes
        if (-not $inventory.Success) { $success = $false }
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
        $row.PSObject.TypeNames.Insert(0,'Groundskeeper.PluginStatusRow')
        $row
    }
}
