function Enter-KeeperMaintenanceLock {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory=$true)]
        [ValidateNotNullOrEmpty()]
        [string]$LockPath
    )

    try {
        if (Test-Path -LiteralPath $LockPath) {
            $lockPid=[int]0
            [int]::TryParse(([System.IO.File]::ReadAllText($LockPath)).Trim(), [ref]$lockPid)
            $alive=$false
            if ($lockPid -gt 0) {
                try { $alive=$null -ne (Get-Process -Id $lockPid -ErrorAction Stop) }
                catch { $alive=$false }
            }
            if ($alive) {
                Write-Log "PluginMaintenance skipped because process $lockPid holds '$LockPath'" -Severity Warning
                return [pscustomobject]@{ Success=$false; Stream=$null; ExitCode=17 }
            }
            Remove-Item -LiteralPath $LockPath -Force -ErrorAction Stop
        }
        $stream=[System.IO.File]::Open($LockPath,[System.IO.FileMode]::CreateNew,[System.IO.FileAccess]::Write,[System.IO.FileShare]::None)
        $bytes=[System.Text.Encoding]::UTF8.GetBytes([string]$PID)
        $stream.Write($bytes,0,$bytes.Length)
        $stream.Flush()
        Write-Log "PluginMaintenance acquired lock '$LockPath' for process $PID" -Severity Verbose
        return [pscustomobject]@{ Success=$true; Stream=$stream; ExitCode=0 }
    }
    catch {
        Write-Log "PluginMaintenance lock acquisition failed on '$LockPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return [pscustomobject]@{ Success=$false; Stream=$null; ExitCode=13 }
    }
}
