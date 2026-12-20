function Get-KeeperLifecycleConfig {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1')
    )

    $expand = {
        param([string]$Text)
        if ($Text -eq '~' -or $Text -like '~/*' -or $Text -like '~\*') {
            return (Join-Path $HOME $Text.Substring(1).TrimStart('/', '\'))
        }
        return $Text
    }

    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        Write-Log "LifecycleConfigRead found no config file at '$ConfigPath'" -Severity Error
        return [pscustomobject]@{ Success=$false; Include=@(); Exclude=@(); Providers=@(); RefreshIntervalMinutes=60; Rules=@(); ExitCode=2 }
    }

    try {
        Write-Log "Attempting LifecycleConfigRead on '$ConfigPath'" -Severity Verbose
        $data=Import-PowerShellDataFile -LiteralPath $ConfigPath -ErrorAction Stop
        $marketplace=[ordered]@{
            Include=@($data.Marketplace.Include)
            Exclude=@($data.Marketplace.Exclude)
            RefreshIntervalMinutes=if ($data.Marketplace.RefreshIntervalMinutes){[int]$data.Marketplace.RefreshIntervalMinutes}else{60}
        }
        $providers=[System.Collections.Generic.Dictionary[string,object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $providerNames=[System.Collections.Generic.List[string]]::new()
        foreach ($providerName in $data.Providers.Keys) {
            $provider=$data.Providers[$providerName]
            if ([bool]$provider.Enabled) { $providerNames.Add([string]$providerName) }
            $providerHome = & $expand ([string]$provider.Home)
            $installStore = $null
            if ($providerHome) {
                $storePath = Join-Path $providerHome 'plugins'
                if (Test-Path -LiteralPath $storePath -PathType Container) {
                    Write-Log "Attempting InstallStoreResolve on '$storePath'" -Severity Verbose
                    $store = Get-Item -LiteralPath $storePath -ErrorAction Stop
                    $target = @($store.Target)[0]
                    if ($target) {
                        if (-not [System.IO.Path]::IsPathRooted($target)) {
                            $target = Join-Path $providerHome $target
                        }
                        $installStore = [System.IO.Path]::GetFullPath($target)
                    }
                    else {
                        $installStore = $store.FullName
                    }
                    Write-Log "InstallStoreResolve succeeded on '$storePath'" -Severity Verbose
                }
            }
            $providers.Add([string]$providerName,[pscustomobject]@{
                Name=[string]$providerName
                Enabled=[bool]$provider.Enabled
                Home=$providerHome
                InstallStore=$installStore
                CacheRoot=& $expand ([string]$provider.CacheRoot)
                PluginRoot=if ($provider.PluginRoot) { & $expand ([string]$provider.PluginRoot) } else { $null }
                InventoryOnly=[bool]$provider.InventoryOnly
                SeatProcessNames=@($provider.SeatProcessNames)
            })
        }
        Write-Log "LifecycleConfigRead succeeded on '$ConfigPath': includes=$($marketplace.Include -join ','), providers=$($providerNames -join ',')" -Severity Verbose
        return [pscustomobject]@{
            Success=$true
            Include=@($marketplace.Include)
            Exclude=@($marketplace.Exclude)
            Providers=$providers
            ProviderNames=$providerNames.ToArray()
            RefreshIntervalMinutes=$marketplace.RefreshIntervalMinutes
            Rules=@($data.Rules)
            ExitCode=0
        }
    }
    catch {
        Write-Log "LifecycleConfigRead failed on '$ConfigPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return [pscustomobject]@{ Success=$false; Include=@(); Exclude=@(); Providers=@(); RefreshIntervalMinutes=60; Rules=@(); ExitCode=13 }
    }
}
