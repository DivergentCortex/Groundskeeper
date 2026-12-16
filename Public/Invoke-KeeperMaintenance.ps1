function Invoke-KeeperMaintenance {
    <#
    .SYNOPSIS
        Runs plugin lifecycle maintenance and cache retention as one maintenance cycle.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','All')]
        [string[]]$Provider=@('All'),
        [string[]]$IncludeMarketplace,
        [string[]]$ExcludeMarketplace,
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1'),
        [switch]$Remove,
        [switch]$Preview,
        [switch]$Force
    )

    if ($PSBoundParameters.Count -eq 0) {
        Get-KeeperHealthReport
        return
    }

    $mode = if ($Preview -or -not $Remove) { 'Preview' } else { 'Update' }
    Write-Log "Starting Invoke-KeeperMaintenance (mode=$mode)" -Severity Info
    $pluginParams=@{ Provider=$Provider; IncludeMarketplace=$IncludeMarketplace; ExcludeMarketplace=$ExcludeMarketplace; Refresh=$true; Confirm=$false }
    if ($Preview -or -not $Remove) { $pluginParams.Preview=$true }
    if ($Force) { $pluginParams.Force=$true }
    $pluginResult=Invoke-KeeperPluginMaintenance @pluginParams

    $retentionParams=@{ ConfigPath=$ConfigPath; Confirm=$false }
    if ($Remove -and -not $Preview) { $retentionParams.Remove=$true }
    $retentionResult=Invoke-KeeperCacheRetention @retentionParams
    $exit=if ([int]$pluginResult.ExitCode -gt [int]$retentionResult.ExitCode){[int]$pluginResult.ExitCode}else{[int]$retentionResult.ExitCode}
    $success=$pluginResult.Success -and $retentionResult.Success
    if ($success) { Write-Log "Invoke-KeeperMaintenance completed: mode=$mode, plugin_updates=$($pluginResult.UpdatedCount), cache_candidates=$($retentionResult.CandidateCount), exit=$exit" -Severity Success }
    else { Write-Log "Invoke-KeeperMaintenance finished with failures: mode=$mode, plugin_updates=$($pluginResult.UpdatedCount), exit=$exit" -Severity Warning }
    [pscustomobject]@{ Success=$success; ExitCode=$exit; Mode=$mode; PluginMaintenance=$pluginResult; CacheRetention=$retentionResult }
}
