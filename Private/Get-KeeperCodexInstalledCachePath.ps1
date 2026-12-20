
function Get-KeeperCodexInstalledCachePath {
    <#
    .SYNOPSIS
        Lists the cache version folders Codex reports as installed.
    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    .DESCRIPTION
        Codex has no installed_plugins.json. Its installed plugins come from `codex plugin list
        --json`, and each installed entry names a marketplace, a plugin and a version, which is
        the <Root>/<marketplace>/<plugin>/<version> folder in the cache. Those folders are never
        pruned. Plugin and marketplace names are used exactly as Codex reports them, because
        the cache distinguishes names that differ only in case. A missing CLI, a failed call,
        unreadable JSON or no installed plugin in the rule's marketplaces returns Success false
        so the caller keeps every version rather than guess.
    .PARAMETER Rule
        A VersionedCache rule from Get-KeeperRetentionRule: Root, IncludeMarketplaces and
        ExcludeMarketplaces select the installed plugins that count.
    .PARAMETER ProviderHome
        Codex home folder. Defaults to .codex under the user's home.
    .EXAMPLE
        Get-KeeperCodexInstalledCachePath -Rule $rule

        Returns the cache folders of the installed Codex plugins.
    .OUTPUTS
        PSCustomObject with Success, Paths, Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Rule,

        [AllowEmptyString()]
        [string]$ProviderHome
    )

    $outcome = {
        param($success, $paths, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Paths         = @($paths)
            Reason        = $reason
            ExceptionType = if ($exception) { $exception.Exception.GetType().Name } else { $null }
            Message       = if ($exception) { $exception.Exception.Message } else { $reason }
            ExitCode      = $code
        }
    }

    if (-not $ProviderHome) { $ProviderHome = Join-Path $HOME '.codex' }
    $cli = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cli) {
        Write-Log "CodexInstalledRead cannot find the 'codex' executable for rule '$($Rule.Name)'" -Severity Warning
        return (& $outcome $false @() 'ProviderExecutableMissing' $null (Get-WindowsErrorCode -HResult 0x80070002))
    }

    $json = $null
    $nativeExit = 0
    $priorCodexHome = $env:CODEX_HOME
    try {
        Write-Log "Attempting CodexInstalledRead for rule '$($Rule.Name)' with CODEX_HOME '$ProviderHome'" -Severity Verbose
        $env:CODEX_HOME = $ProviderHome
        $lines = @(& $cli.Source plugin list --json 2>&1)
        $nativeExit = $LASTEXITCODE
        $json = ($lines | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join [Environment]::NewLine
    }
    catch {
        Write-Log "CodexInstalledRead failed for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return (& $outcome $false @() 'InstalledInventoryUnavailable' $_ (Get-WindowsErrorCode -Exception $_))
    }
    finally {
        $env:CODEX_HOME = $priorCodexHome
    }
    if ($nativeExit -ne 0) {
        Write-Log "CodexInstalledRead failed for rule '$($Rule.Name)': codex plugin list exited with $nativeExit" -Severity Warning
        return (& $outcome $false @() 'InstalledInventoryUnavailable' $null $nativeExit)
    }

    $paths = [System.Collections.Generic.List[string]]::new()
    try {
        $parsed = ConvertFrom-Json -InputObject $json -ErrorAction Stop
        foreach ($entry in @($parsed.installed)) {
            $marketplace = [string]$entry.marketplaceName
            $included = @($Rule.IncludeMarketplaces).Count -eq 0 -or @($Rule.IncludeMarketplaces) -contains $marketplace
            if (-not $entry.installed -or -not $entry.name -or -not $entry.version -or -not $marketplace -or -not $included -or
                @($Rule.ExcludeMarketplaces) -contains $marketplace) { continue }
            $paths.Add((Join-Path (Join-Path (Join-Path $Rule.Root $marketplace) ([string]$entry.name)) ([string]$entry.version)))
        }
    }
    catch {
        Write-Log "CodexInstalledRead could not parse the installed inventory for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return (& $outcome $false @() 'InstalledInventoryUnreadable' $_ (Get-WindowsErrorCode -Exception $_))
    }

    if ($paths.Count -eq 0) {
        Write-Log "CodexInstalledRead found no installed plugin in the marketplaces of rule '$($Rule.Name)'" -Severity Warning
        return (& $outcome $false @() 'InstalledInventoryEmpty' $null (Get-WindowsErrorCode -HResult 0x8007000D))
    }

    Write-Log "CodexInstalledRead succeeded for rule '$($Rule.Name)': $($paths.Count) installed cache folder(s)" -Severity Verbose
    return (& $outcome $true $paths.ToArray() $null $null 0)
}
