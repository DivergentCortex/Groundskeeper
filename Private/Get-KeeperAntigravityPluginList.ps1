function Get-KeeperAntigravityPluginList {
    <#
    .SYNOPSIS
        Asks the Antigravity CLI which plugins it has installed and enabled.
    .DESCRIPTION
        Runs `agy plugin list --json`, the loader's own answer, which is what the Gemini
        provider reports. The command only reads. Built-in plugins such as swarm are not part
        of this list. A missing CLI, a failed run or output that is not JSON is a failed
        result with its reason, never an empty list.
    .EXAMPLE
        Get-KeeperAntigravityPluginList

        Returns the enabled and disabled plugins Antigravity reports.
    .OUTPUTS
        PSCustomObject with Success, Plugins (name, enabled, source, path, skills, mcpServers,
        hooks), Reason, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $result = [pscustomobject]@{ Success = $false; Plugins = @(); Reason = 'AntigravityCliMissing'; Message = 'agy was not found on PATH'; ExitCode = 2 }
    $cli = Get-Command -Name agy -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1

    if ($cli) {
        try {
            $native = Invoke-KeeperNativeCommand -FilePath $cli.Source -ArgumentList 'plugin', 'list', '--json' -Label 'agy plugin list'
            if (-not $native.Success) {
                $result.Reason = if ($native.TimedOut) { 'AntigravityPluginListTimedOut' } else { 'AntigravityPluginListFailed' }
                $result.Message = if ($native.TimedOut) { 'agy plugin list did not finish in time' } else { "agy plugin list exited $($native.ExitCode)" }
                $result.ExitCode = $native.ExitCode
            }
            else {
                $parsed = ConvertFrom-Json -InputObject $native.StandardOutput -ErrorAction Stop
                $result.Plugins = @($parsed | Where-Object { $_ })
                $result.Success = $true
                $result.Reason = $null
                $result.Message = $null
                $result.ExitCode = 0
                Write-Log "AntigravityPluginList succeeded: $($result.Plugins.Count) plugin(s) reported by the CLI" -Severity Verbose
            }
        }
        catch {
            $result.Reason = 'AntigravityPluginListInvalid'
            $result.Message = $_.Exception.Message
            $result.ExitCode = 13
            Write-Log "AntigravityPluginList failed through '$($cli.Source)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }
    else {
        Write-Log 'AntigravityPluginList found no agy command, so the Gemini plugin list cannot be read' -Severity Warning
    }

    return $result
}
