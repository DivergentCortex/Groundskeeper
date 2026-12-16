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
        [int]$RefreshIntervalMinutes=60
    )

    $providersToScan = if ($Provider -contains 'All') { @('Claude','Raven','Codex') } else { $Provider }
    $includes = @($IncludeMarketplace)
    $excludes = @($ExcludeMarketplace)
    if ($excludes.Count -eq 0) { $excludes=@('claude-plugins-official','openai-primary-runtime','openai-bundled','openai-curated','openai-curated-remote') }
    $mode = if ($Preview -or -not $PSCmdlet.ShouldProcess('managed plugins','Apply marketplace plugin updates')) { 'Preview' } else { 'Update' }

    Write-Log "Starting Invoke-KeeperPluginMaintenance (mode=$mode, providers=$($providersToScan -join ','))" -Severity Info
    $lockRoot = Join-Path ([System.IO.Path]::GetTempPath()) 'Groundskeeper'
    if (-not (Test-Path -LiteralPath $lockRoot)) { $null = New-Item -ItemType Directory -Path $lockRoot -Force }
    $lockPath = Join-Path $lockRoot 'plugin-maintenance.lock'
    if ((Test-Path -LiteralPath $lockPath) -and -not $Force) {
        Write-Log "PluginMaintenance skipped because another maintenance run holds '$lockPath'" -Severity Warning
        return [pscustomobject]@{ Success=$false; ExitCode=17; Mode=$mode; UpdatedCount=0; Rows=@(); Errors=@([pscustomobject]@{Reason='MaintenanceOverlap'}) }
    }
    [System.IO.File]::WriteAllText($lockPath, [string]$PID)
    $refreshStatePath=Join-Path $lockRoot 'marketplace-last-refresh.txt'
    $refreshDue=$true
    if ($Refresh -and -not $Force -and (Test-Path -LiteralPath $refreshStatePath)) {
        try {
            $lastRefresh=[datetime]::Parse(([System.IO.File]::ReadAllText($refreshStatePath)), [System.Globalization.CultureInfo]::InvariantCulture)
            $refreshDue=((Get-Date).ToUniversalTime()-$lastRefresh.ToUniversalTime()).TotalMinutes -ge $RefreshIntervalMinutes
        }
        catch {
            $refreshDue=$true
        }
    }

    $rows=[System.Collections.Generic.List[object]]::new()
    $errors=[System.Collections.Generic.List[object]]::new()
    $stateExit=0
    try {
        foreach ($name in $providersToScan) {
            if ($Refresh -and $mode -eq 'Update' -and $refreshDue) {
                $providerCommand = if ($name -eq 'Codex') { 'codex' } else { 'claude' }
                $providerExecutable = Get-Command $providerCommand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($providerExecutable) {
                    $oldConfig = $env:CLAUDE_CONFIG_DIR
                    if ($name -eq 'Raven') { $env:CLAUDE_CONFIG_DIR = Join-Path $HOME '.claude/ravens' }
                    elseif ($name -eq 'Claude') { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }
                    try {
                        Write-Log "Attempting MarketplaceRefresh for provider '$name'" -Severity Info
                        if ($name -eq 'Codex') {
                            $refreshOutput = @(& $providerExecutable.Source plugin marketplace upgrade --json 2>&1)
                        }
                        else {
                            $refreshOutput = @(& $providerExecutable.Source plugin marketplace update --json 2>&1)
                        }
                        $refreshExit = $LASTEXITCODE
                        if ($refreshExit -eq 0) {
                            Write-Log "MarketplaceRefresh succeeded for provider '$name'" -Severity Success
                            [System.IO.File]::WriteAllText($refreshStatePath, (Get-Date).ToUniversalTime().ToString('o', [System.Globalization.CultureInfo]::InvariantCulture))
                        }
                        else { Write-Log "MarketplaceRefresh failed for provider '$name': exit=$refreshExit" -Severity Warning }
                    }
                    finally {
                        if ($null -eq $oldConfig) { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }
                        else { $env:CLAUDE_CONFIG_DIR = $oldConfig }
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
                $result = Invoke-KeeperProviderPluginUpdate -Plugin $plugin -Refresh:$Refresh -Preview:(($mode -eq 'Preview') -or $WhatIfPreference)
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
            FailureCount=$errors.Count
        }
        $result.PSObject.TypeNames.Insert(0,'Groundskeeper.PluginMaintenanceResult')
        $result
    }
    finally {
        Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
    }
}
