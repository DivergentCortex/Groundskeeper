function Invoke-Groundskeeper {
    <#
    .SYNOPSIS
        Previews or applies Groundskeeper plugin and cache maintenance.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    [OutputType([pscustomobject])]
    param(
        [switch]$Plugins,
        [switch]$Cache,
        [switch]$Apply,
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1')
    )

    Write-Log "Starting Invoke-Groundskeeper (providers=$($Provider -join ','), apply=$([bool]$Apply), config='$ConfigPath')" -Severity Info
    $pluginResult = $null
    $cacheResult = $null
    $providerScoped = $Provider -notcontains 'All'
    $runPlugins = $Plugins -or -not $Cache
    $runCache = $Cache -or (-not $Plugins -and -not $providerScoped)
    $invalidScope = $Cache -and $providerScoped

    if ($invalidScope) {
        Write-Log "Cache rule selection cannot be combined with provider scope '$($Provider -join ',')'. Use -ConfigPath to select cache rules." -Severity Error
        $Apply = $false
        $cacheResult = [pscustomobject]@{ Success = $false; ExitCode = 87; FolderCount = 0; CandidateCount = 0; RemovedCount = 0; FreedBytes = [long]0 }
    }
    else {
        $target = if ($runPlugins -and $runCache) { 'configured plugins and cache rules' }
                  elseif ($runPlugins) { "plugins for provider selection '$($Provider -join ',')'" }
                  else { 'configured cache rules' }
        if ($Apply -and -not $PSCmdlet.ShouldProcess($target, 'Apply Groundskeeper maintenance')) {
            $Apply = $false
        }
        if ($runPlugins) {
            $pluginParams = @{ Provider = $Provider; ConfigPath = $ConfigPath; Confirm = $false }
            if ($Apply) { $pluginParams.Update = $true } else { $pluginParams.Preview = $true }
            $pluginResult = Invoke-KeeperPluginMaintenance @pluginParams
        }
        if ($runCache) {
            $cacheParams = @{ ConfigPath = $ConfigPath; Confirm = $false; ReturnSummary = $true }
            if ($Apply) { $cacheParams.Remove = $true }
            $cacheResult = Invoke-KeeperCacheRetention @cacheParams
        }
    }

    $exitCode=0
    if ($null -ne $pluginResult -and [int]$pluginResult.ExitCode -gt $exitCode) { $exitCode=[int]$pluginResult.ExitCode }
    if ($null -ne $cacheResult -and [int]$cacheResult.ExitCode -gt $exitCode) { $exitCode=[int]$cacheResult.ExitCode }
    $success=($null -eq $pluginResult -or $pluginResult.Success) -and ($null -eq $cacheResult -or $cacheResult.Success)
    $mode=if($Apply){'Update'}else{'Preview'}
    $pluginUpdated=if($null-ne$pluginResult){$pluginResult.UpdatedCount}else{0}
    $pluginProposed=if($null-ne$pluginResult){$pluginResult.ProposedCount}else{0}
    $pluginRefreshed=if($null-ne$pluginResult){$pluginResult.RefreshedCount}else{0}
    $cacheFolder=if($null-ne$cacheResult){$cacheResult.FolderCount}else{0}
    $cacheCandidate=if($null-ne$cacheResult){$cacheResult.CandidateCount}else{0}
    $cacheRemoved=if($null-ne$cacheResult){$cacheResult.RemovedCount}else{0}
    $cacheFreed=if($null-ne$cacheResult){$cacheResult.FreedBytes}else{[long]0}
    $result=[pscustomobject]@{
        RecordType='MaintenanceSummary'
        Success=$success
        ExitCode=$exitCode
        Mode=$mode
        PluginUpdatedCount=$pluginUpdated
        PluginProposedCount=$pluginProposed
        PluginRefreshedCount=$pluginRefreshed
        CacheFolderCount=$cacheFolder
        CacheCandidateCount=$cacheCandidate
        CacheRemovedCount=$cacheRemoved
        CacheFreedBytes=$cacheFreed
    }
    $result.PSObject.TypeNames.Insert(0,'Groundskeeper.MaintenanceSummary')
    $summary="mode=$mode, plugin_updates=$pluginUpdated, plugin_proposed=$pluginProposed, cache_candidates=$cacheCandidate, cache_removed=$cacheRemoved, cache_freed_bytes=$cacheFreed, exit=$exitCode"
    if ($success) { Write-Log "Invoke-Groundskeeper completed: $summary" -Severity Success }
    else { Write-Log "Invoke-Groundskeeper finished with failures: $summary" -Severity Warning }
    $result
}
