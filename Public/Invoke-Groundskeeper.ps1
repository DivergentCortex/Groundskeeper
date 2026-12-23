function Invoke-Groundskeeper {
    <#
    .SYNOPSIS
        Shows what can be cleaned and, with -Apply, cleans what is judged safe.
    .DESCRIPTION
        With nothing after it, Invoke-Groundskeeper shows the same list as Get-Groundskeeper
        and removes nothing. Add -Apply and every place in the Safe to clean group that is
        ready is emptied, asking about each one first. Add -Force as well, or pass
        -Confirm:$false, and it does not ask. Places in the Your call group are never touched,
        a place a running program has open is skipped and named, and every place is checked
        again right before its delete. Only the contents of known cleanup folders are removed;
        the folders stay, links are removed without being followed, and models and downloads
        are never in the Safe to clean group. Every removal is logged.

        -Plugins and -Cache run the older plugin update and cache retention work instead of the
        storage cleanup; -Apply and -Force work the same way there.
    .PARAMETER Plugins
        Runs plugin maintenance for the chosen providers instead of the storage cleanup.
    .PARAMETER Cache
        Runs cache retention for the configured rules instead of the storage cleanup.
    .PARAMETER Apply
        Changes things. Without it only a preview is shown.
    .PARAMETER Force
        With -Apply, skips the questions only. Without -Apply it changes nothing. A place in
        use is still skipped and named, and nothing outside the known cleanup folders is touched.
    .PARAMETER Provider
        Providers for -Plugins.
    .PARAMETER ConfigPath
        The cache rule file for -Plugins and -Cache.
    .PARAMETER CatalogPath
        The storage catalog for the storage cleanup.
    .PARAMETER ItemId
        Limits the storage cleanup to these catalog ids.
    .EXAMPLE
        Invoke-Groundskeeper

        Shows what could be cleaned, largest first, and removes nothing.
    .EXAMPLE
        Invoke-Groundskeeper -Apply

        Cleans the Safe to clean places, asking before each one.
    .EXAMPLE
        Invoke-Groundskeeper -Apply -Force

        Cleans the Safe to clean places without asking.
    .OUTPUTS
        Storage cleanup: rows with the Groundskeeper.StorageRow type name (places, totals, drives).
        With -Plugins or -Cache: one Groundskeeper.MaintenanceSummary record.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    [OutputType([pscustomobject])]
    param(
        [switch]$Plugins,
        [switch]$Cache,
        [switch]$Apply,
        [switch]$Force,
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1'),
        [string]$CatalogPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),
        [string[]]$ItemId=@()
    )

    Write-Log "Starting Invoke-Groundskeeper (providers=$($Provider -join ','), apply=$([bool]$Apply), force=$([bool]$Force), config='$ConfigPath')" -Severity Info
    if ($Force -and $Apply -and -not $PSBoundParameters.ContainsKey('Confirm')) { $ConfirmPreference = 'None' }
    if (-not ($Plugins -or $Cache)) {
        Invoke-KeeperStorageCleanup -Apply:$Apply -Force:$Force -CatalogPath $CatalogPath -ItemId $ItemId
        return
    }

    $pluginResult = $null
    $cacheResult = $null
    $providerScoped = $Provider -notcontains 'All'
    $runPlugins = [bool]$Plugins
    $runCache = [bool]$Cache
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
