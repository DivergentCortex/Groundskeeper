function Invoke-KeeperProviderPluginUpdate {
    [CmdletBinding(SupportsShouldProcess=$true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory=$true)]
        [pscustomobject]$Plugin,

        [AllowEmptyString()]
        [string]$ProviderHome,

        [switch]$Refresh,
        [switch]$Preview
    )

    $command = if ($Plugin.Provider -eq 'Codex') { 'codex' } else { 'claude' }
    $resolve = Get-Command $command -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $resolve) {
        Write-Log "PluginUpdate found no '$command' executable for '$($Plugin.Id)'" -Severity Warning
        return [pscustomobject]@{ Success=$false; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$null; Refreshed=$false; Updated=$false; Reason='ProviderExecutableMissing'; ExitCode=2 }
    }

    $oldClaudeHome = $env:CLAUDE_CONFIG_DIR
    $oldCodexHome = $env:CODEX_HOME
    if (-not $ProviderHome) {
        $folder = switch ($Plugin.Provider) { 'Codex' { '.codex' } 'Raven' { '.claude/ravens' } default { '.claude' } }
        $ProviderHome = Join-Path $HOME $folder
    }
    if (-not $Preview) {
        $boundary = Test-KeeperTestBoundary -Path $ProviderHome
        if (-not $boundary.Allowed) {
            Write-Log "PluginUpdate refused '$($Plugin.Id)' for provider '$($Plugin.Provider)': a test run may only change files under '$($boundary.Root)' and '$ProviderHome' is outside it" -Severity Error
            return [pscustomobject]@{ Success=$false; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$null; Refreshed=$false; Updated=$false; Reason='TestBoundary'; ExitCode=(Get-WindowsErrorCode -HResult 0x80070005) }
        }
    }
    if ($Plugin.Provider -eq 'Codex') { $env:CODEX_HOME = $ProviderHome }
    elseif ($Plugin.Provider -eq 'Claude' -and $ProviderHome -eq (Join-Path $HOME '.claude')) { $env:CLAUDE_CONFIG_DIR = $null }
    else { $env:CLAUDE_CONFIG_DIR = $ProviderHome }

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

        $verify = Get-KeeperProviderPluginStatus -Provider $Plugin.Provider -ProviderHome $ProviderHome -IncludeMarketplace @($Plugin.Marketplace) -ExcludeMarketplace @()
        $current = @($verify.Plugins | Where-Object {
            $_.Id -eq $Plugin.Id -and $_.Marketplace -eq $Plugin.Marketplace -and $_.Scope -eq $Plugin.Scope
        })
        $installedVersion = if ($current.Count -eq 1) { $current[0].InstalledVersion } else { $null }
        $verified = $verify.Success -and $current.Count -eq 1 -and
            -not [string]::IsNullOrWhiteSpace($Plugin.LatestVersion) -and $installedVersion -eq $Plugin.LatestVersion
        if ($verified) {
            Write-Log "PluginUpdate succeeded and verified '$($Plugin.Id)' at version '$installedVersion' for provider '$($Plugin.Provider)'" -Severity Success
        }
        else {
            Write-Log "PluginUpdate verification failed on '$($Plugin.Id)' for provider '$($Plugin.Provider)': previous=$($Plugin.InstalledVersion), expected=$($Plugin.LatestVersion), observed=$installedVersion" -Severity Warning
        }
        return [pscustomobject]@{ Success=$verified; Plugin=$Plugin.Id; Marketplace=$Plugin.Marketplace; PreviousVersion=$Plugin.InstalledVersion; InstalledVersion=$installedVersion; Refreshed=$refreshed; Updated=$verified; Reason=if($verified){'Verified'}else{'VerificationFailed'}; ExitCode=if($verified){0}else{13} }
    }
    finally {
        if ($Plugin.Provider -eq 'Codex') { $env:CODEX_HOME = $oldCodexHome }
        else { $env:CLAUDE_CONFIG_DIR = $oldClaudeHome }
    }
}
