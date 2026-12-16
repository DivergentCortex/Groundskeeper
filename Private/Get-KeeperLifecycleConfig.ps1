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
        foreach ($property in $data.Providers.PSObject.Properties) {
            $provider=$property.Value
            $providers.Add($property.Name,[pscustomobject]@{
                Name=$property.Name
                Enabled=[bool]$provider.Enabled
                Home=& $expand ([string]$provider.Home)
                CacheRoot=& $expand ([string]$provider.CacheRoot)
                SeatProcessNames=@($provider.SeatProcessNames)
            })
        }
        Write-Log "LifecycleConfigRead succeeded on '$ConfigPath': includes=$($marketplace.Include -join ','), providers=$($providers.Keys -join ',')" -Severity Verbose
        return [pscustomobject]@{
            Success=$true
            Include=@($marketplace.Include)
            Exclude=@($marketplace.Exclude)
            Providers=$providers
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
