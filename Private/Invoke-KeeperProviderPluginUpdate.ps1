function Invoke-KeeperProviderPluginUpdate {
    [CmdletBinding(SupportsShouldProcess=$true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory=$true)]
        [pscustomobject]$Plugin,
        [switch]$Refresh,
        [switch]$Preview
    )

    $command = if ($Plugin.Provider -eq 'Codex') { 'codex' } else { 'claude' }
    $resolve = Get-Command $command -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $resolve) {
        Write-Log "PluginUpdate found no '$command' executable for '$($Plugin.Id)'" -Severity Warning
        return [pscustomobject]@{ Success=$false; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$null; Refreshed=$false; Updated=$false; Reason='ProviderExecutableMissing'; ExitCode=2 }
    }

    $oldConfig = $env:CLAUDE_CONFIG_DIR
    if ($Plugin.Provider -eq 'Raven') { $env:CLAUDE_CONFIG_DIR = Join-Path $HOME '.claude/ravens' }
    elseif ($Plugin.Provider -eq 'Claude') { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }

    try {
        $refreshed = $false
        if ($Refresh -and -not $Preview) {
            Write-Log "Attempting MarketplaceRefresh on '$($Plugin.Marketplace)' for provider '$($Plugin.Provider)'" -Severity Info
            if ($Plugin.Provider -eq 'Codex') {
                $refreshOutput = @(& $resolve.Source plugin marketplace upgrade $Plugin.Marketplace --json 2>&1)
                $refreshExit = $LASTEXITCODE
            }
            else {
                $refreshOutput = @(& $resolve.Source plugin marketplace update $Plugin.Marketplace --json 2>&1)
                $refreshExit = $LASTEXITCODE
            }
            if ($refreshExit -eq 0) {
                $refreshed = $true
                Write-Log "MarketplaceRefresh succeeded on '$($Plugin.Marketplace)' for provider '$($Plugin.Provider)'" -Severity Success
            }
            else {
                Write-Log "MarketplaceRefresh failed on '$($Plugin.Marketplace)' for provider '$($Plugin.Provider)': exit=$refreshExit" -Severity Warning
                return [pscustomobject]@{ Success=$false; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$null; Refreshed=$false; Updated=$false; Reason='MarketplaceRefreshFailed'; ExitCode=if ($refreshExit -ne 0){[int]$refreshExit}else{13} }
            }
        }

        if ($Preview) {
            Write-Log "PluginUpdate preview on '$($Plugin.Id)' for provider '$($Plugin.Provider)': $($Plugin.InstalledVersion) -> $($Plugin.LatestVersion)" -Severity Info
            return [pscustomobject]@{ Success=$true; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$Plugin.InstalledVersion; Refreshed=$refreshed; Updated=$false; Reason='Preview'; ExitCode=0 }
        }

        if (-not $PSCmdlet.ShouldProcess($Plugin.Id, "Update from $($Plugin.InstalledVersion) to $($Plugin.LatestVersion)")) {
            return [pscustomobject]@{ Success=$true; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$Plugin.InstalledVersion; Refreshed=$refreshed; Updated=$false; Reason='SkippedByShouldProcess'; ExitCode=0 }
        }

        if ($Plugin.Provider -eq 'Codex') {
            Write-Log "Attempting PluginUpdate on '$($Plugin.Id)' for provider 'Codex'" -Severity Info
            $enableArgs = if ($Plugin.Enabled) { @('--enable') } else { @('--disable') }
            $updateOutput = @(& $resolve.Source plugin add $Plugin.Id --marketplace $Plugin.Marketplace @enableArgs --json 2>&1)
            $updateExit = $LASTEXITCODE
        }
        else {
            Write-Log "Attempting PluginUpdate on '$($Plugin.Id)' for provider '$($Plugin.Provider)'" -Severity Info
            $scopeArgs = @()
            if ($Plugin.Scope) { $scopeArgs = @('--scope', [string]$Plugin.Scope) }
            $updateOutput = @(& $resolve.Source plugin update $Plugin.Id @scopeArgs --yes --json 2>&1)
            $updateExit = $LASTEXITCODE
        }

        if ($updateExit -ne 0) {
            Write-Log "PluginUpdate failed on '$($Plugin.Id)' for provider '$($Plugin.Provider)': exit=$updateExit" -Severity Warning
            return [pscustomobject]@{ Success=$false; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$null; Refreshed=$refreshed; Updated=$false; Reason='PluginUpdateFailed'; ExitCode=$updateExit }
        }

        $verify = Get-KeeperProviderPluginStatus -Provider $Plugin.Provider -IncludeMarketplace @($Plugin.Marketplace) -ExcludeMarketplace @()
        $current = @($verify.Plugins | Where-Object { $_.Id -eq $Plugin.Id } | Select-Object -First 1)
        $installedVersion = if ($current.Count -gt 0) { $current[0].InstalledVersion } else { $null }
        $verified = $current.Count -gt 0 -and $installedVersion -eq $Plugin.LatestVersion
        if ($verified) {
            Write-Log "PluginUpdate succeeded and verified '$($Plugin.Id)' at version '$installedVersion' for provider '$($Plugin.Provider)'" -Severity Success
        }
        else {
            Write-Log "PluginUpdate verification failed on '$($Plugin.Id)' for provider '$($Plugin.Provider)': previous=$($Plugin.InstalledVersion), expected=$($Plugin.LatestVersion), observed=$installedVersion" -Severity Warning
        }
        return [pscustomobject]@{ Success=$verified; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$installedVersion; Refreshed=$refreshed; Updated=$true; Reason=if($verified){'Verified'}else{'VerificationFailed'}; ExitCode=if($verified){0}else{13} }
    }
    finally {
        if ($null -eq $oldConfig) { Remove-Item Env:CLAUDE_CONFIG_DIR -ErrorAction SilentlyContinue }
        else { $env:CLAUDE_CONFIG_DIR = $oldConfig }
    }
}
