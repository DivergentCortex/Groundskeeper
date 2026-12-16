function Exit-KeeperMaintenanceLock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [System.IO.Stream]$Stream,

        [Parameter(Mandatory=$true)]
        [ValidateNotNullOrEmpty()]
        [string]$LockPath
    )

    try {
        $Stream.Dispose()
        Remove-Item -LiteralPath $LockPath -Force -ErrorAction Stop
        Write-Log "PluginMaintenance released lock '$LockPath'" -Severity Verbose
    }
    catch {
        Write-Log "PluginMaintenance lock release failed on '$LockPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
}
