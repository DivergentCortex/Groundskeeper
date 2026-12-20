function Invoke-KeeperMaintenance {
    <#
    .SYNOPSIS
        Runs plugin lifecycle maintenance and cache retention as one maintenance cycle.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    [OutputType([pscustomobject])]
    param(
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string[]]$IncludeMarketplace,
        [string[]]$ExcludeMarketplace,
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1'),
        [switch]$Remove,
        [switch]$Preview,
        [switch]$Force,
        [switch]$Update
    )

    if ($PSBoundParameters.Count -eq 0) {
        Get-KeeperHealthReport
        return
    }

    $mode = if (($Update -or $Remove) -and -not $Preview) { 'Update' } else { 'Preview' }
    Write-Log "Starting Invoke-KeeperMaintenance (mode=$mode)" -Severity Info
    $pluginParams=@{ Provider=$Provider; ConfigPath=$ConfigPath; Confirm=$false }
    if ($IncludeMarketplace) { $pluginParams.IncludeMarketplace=$IncludeMarketplace }
    if ($ExcludeMarketplace) { $pluginParams.ExcludeMarketplace=$ExcludeMarketplace }
    $pluginParams.Refresh=$Update
    if ($Update -and -not $Preview) { $pluginParams.Update=$true } else { $pluginParams.Preview=$true }
    if ($Force) { $pluginParams.Force=$true }
    $pluginResult=Invoke-KeeperPluginMaintenance @pluginParams

    $retentionParams=@{ ConfigPath=$ConfigPath; Confirm=$false; ReturnSummary=$true }
    if ($Remove -and -not $Preview) { $retentionParams.Remove=$true } else { $retentionParams.Remove=$false }
    $retentionResult=Invoke-KeeperCacheRetention @retentionParams
    $exit=if ([int]$pluginResult.ExitCode -gt [int]$retentionResult.ExitCode){[int]$pluginResult.ExitCode}else{[int]$retentionResult.ExitCode}
    $success=$pluginResult.Success -and $retentionResult.Success
    if ($success) { Write-Log "Invoke-KeeperMaintenance completed: mode=$mode, plugin_updates=$($pluginResult.UpdatedCount), cache_candidates=$($retentionResult.CandidateCount), exit=$exit" -Severity Success }
    else { Write-Log "Invoke-KeeperMaintenance finished with failures: mode=$mode, plugin_updates=$($pluginResult.UpdatedCount), exit=$exit" -Severity Warning }
    $result=[pscustomobject]@{
        RecordType='MaintenanceSummary'
        Success=$success
        ExitCode=$exit
        Mode=$mode
        PluginUpdatedCount=$pluginResult.UpdatedCount
        PluginRefreshedCount=$pluginResult.RefreshedCount
        PluginFailureCount=$pluginResult.FailureCount
        CacheFolderCount=$retentionResult.FolderCount
        CacheCandidateCount=$retentionResult.CandidateCount
        CacheRemovedCount=$retentionResult.RemovedCount
        CacheFreedBytes=$retentionResult.FreedBytes
    }
    $result.PSObject.TypeNames.Insert(0,'Groundskeeper.MaintenanceSummary')
    $result
}
