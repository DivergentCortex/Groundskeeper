
function Get-KeeperCodexPluginList {
    <#
    .SYNOPSIS
        Asks Codex for its installed plugin list once and hands the same answer to every caller.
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
        Runs `codex plugin list --json` for one Codex home through Invoke-KeeperNativeCommand and
        stores the whole result, a failure or a timeout included, in the run cache the caller
        passes. The next caller with the same Codex home gets that stored result and Codex is
        not started again, so a hung call costs one bounded wait per run, never one per consumer.
        Without a cache the call runs every time. A missing codex program is returned as a failed
        result with the reason ProviderExecutableMissing.
    .PARAMETER ProviderHome
        Codex home folder, set as CODEX_HOME for the call. Defaults to .codex under the user's home.
    .PARAMETER Cache
        Hashtable that lives for one run. Results are stored in it by Codex home.
    .EXAMPLE
        $run = @{}
        $list = Get-KeeperCodexPluginList -ProviderHome '~/.codex' -Cache $run

        Calls Codex the first time; a second call with the same $run and home reuses the answer.
    .OUTPUTS
        PSCustomObject with Success, ExitCode, StandardOutput, StandardError, TimedOut,
        ElapsedMilliseconds, Reason, Reused.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [string]$ProviderHome,

        [hashtable]$Cache
    )

    if (-not $ProviderHome) { $ProviderHome = Join-Path $HOME '.codex' }
    if ($null -ne $Cache -and $Cache.ContainsKey($ProviderHome)) {
        $stored = $Cache[$ProviderHome]
        Write-Log "Codex plugin list for '$ProviderHome' reused from this run (success=$($stored.Success), first call took $($stored.ElapsedMilliseconds) ms)" -Severity Verbose
        $reused = $stored.PSObject.Copy()
        $reused.Reused = $true
        return $reused
    }

    $cli = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cli) {
        Write-Log "Codex plugin list cannot find the 'codex' executable for '$ProviderHome'" -Severity Warning
        $result = [pscustomobject]@{
            Success = $false; ExitCode = (Get-WindowsErrorCode -HResult 0x80070002); StandardOutput = ''; StandardError = ''
            TimedOut = $false; ElapsedMilliseconds = 0; Reason = 'ProviderExecutableMissing'; Reused = $false
        }
    }
    else {
        $native = Invoke-KeeperNativeCommand -FilePath $cli.Source -ArgumentList 'plugin', 'list', '--json' -Environment @{ CODEX_HOME = $ProviderHome } -Label 'codex plugin list'
        $result = [pscustomobject]@{
            Success = $native.Success; ExitCode = $native.ExitCode; StandardOutput = $native.StandardOutput; StandardError = $native.StandardError
            TimedOut = $native.TimedOut; ElapsedMilliseconds = $native.ElapsedMilliseconds; Reason = $native.Reason; Reused = $false
        }
    }
    if ($null -ne $Cache) { $Cache[$ProviderHome] = $result }
    return $result
}
