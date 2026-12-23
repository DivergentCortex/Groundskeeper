#Requires -Version 5.1
param()

$script:KeeperRoot = $PSScriptRoot
# global so the pool module's functions resolve the same Write-Log
Import-Module (Join-Path $script:KeeperRoot 'Modules/DivergentCortex.Witness/DivergentCortex.Witness.psd1') -DisableNameChecking -Global -ErrorAction Stop
Import-Module (Join-Path $script:KeeperRoot 'Modules/psrunspaces/DivergentCortex.Invoke-Runspaces.psd1') -DisableNameChecking -ErrorAction Stop
. (Join-Path $script:KeeperRoot 'Private/Get-WindowsErrorCode.ps1')

# the module's one live diagnostic state; the pool and the scan publish into it
$SyncHash = [hashtable]::Synchronized(@{
        LogQueue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    })

if ($PSVersionTable.PSVersion.Major -lt 6) {
    Set-Variable -Name 'IsWindows' -Value $true -Scope Script
    Set-Variable -Name 'IsLinux' -Value $false -Scope Script
    Set-Variable -Name 'IsMacOS' -Value $false -Scope Script
}

$script:KeeperLogPath = if ($env:KEEPER_LOG_PATH) {
    $env:KEEPER_LOG_PATH
} else {
    Join-Path $script:KeeperRoot "logs/keeper.module_$(Get-Date -Format yyyyMMdd).log"
}
$manifestPath = Join-Path $script:KeeperRoot 'Groundskeeper.psd1'
try {
    Write-Log "Attempting ModuleManifestRead on '$manifestPath'" -Severity Verbose -Logfile $script:KeeperLogPath
    $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
    Write-Log "ModuleManifestRead succeeded on '$manifestPath'" -Severity Verbose -Logfile $script:KeeperLogPath
}
catch {
    Write-Log "ModuleManifestRead failed on '$manifestPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error -Logfile $script:KeeperLogPath
    Export-ModuleMember -Function @()
    return
}
Initialize-Log -LogFilePath $script:KeeperLogPath -ScriptName 'Groundskeeper' -Version $manifest.ModuleVersion 6>$null

$Private = @(Get-ChildItem -LiteralPath (Join-Path $script:KeeperRoot 'Private') -Filter '*.ps1' -File |
    Where-Object Name -NE 'Get-WindowsErrorCode.ps1')
$Public = @(Get-ChildItem -LiteralPath (Join-Path $script:KeeperRoot 'Public') -Filter '*.ps1' -File)
foreach ($file in @($Private + $Public)) {
    try {
        Write-Log "Attempting FunctionLoad on '$($file.FullName)'" -Severity Verbose
        . $file.FullName
        Write-Log "FunctionLoad succeeded on '$($file.FullName)'" -Severity Verbose
    }
    catch {
        Write-Log "FunctionLoad failed on '$($file.FullName)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        Export-ModuleMember -Function @()
        return
    }
}

$workerRegistration = Register-KeeperPoolWorker
if (-not $workerRegistration.Success) {
    Write-Log "Pool worker registration failed ($($workerRegistration.Reason)); the process scan and the cache sizing report their failure instead of running" -Severity Error
}

Export-ModuleMember -Function Get-Groundskeeper, Invoke-Groundskeeper, Show-Groundskeeper -Variable SyncHash
