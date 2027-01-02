#  /====================================================================\
#  |                                                                    |
#  |   .---.     G R O U N D S K E E P E R                              |
#  |   |___|                                                            |
#  |     |       D I V E R G E N T   C O R T E X                        |
#  |     |                                                              |
#  |   .-^-.     Author     : Curtis Leggett                            |
#  |   |   |     Copyright  : 2026 Divergent Cortex                     |
#  |    \ /      License    : MIT                                       |
#  |     V       Version    : See docs/CHANGELOG.md                     |
#  |                                                                    |
#  |====================================================================|
#  |                                                                    |
#  |         One man's preservation...                                  |
#  |                       is another man's infestation.                |
#  |                                                                    |
#  \====================================================================/
#Requires -Version 5.1
param()

$script:KeeperRoot = $PSScriptRoot
# global so the pool module's functions resolve the same Write-Log
$witness = Join-Path $script:KeeperRoot '_modules/ps/DivergentCortex.Witness/DivergentCortex.Witness.psd1'
# standalone clones ship the same dependency
if (!(Test-Path -LiteralPath $witness -PathType Leaf)) {
    $witness = Join-Path $script:KeeperRoot 'Modules/DivergentCortex.Witness/DivergentCortex.Witness.psd1'
}
Import-Module $witness -DisableNameChecking -Global -ErrorAction Stop
. (Join-Path $script:KeeperRoot 'Private/Errors/Get-WindowsErrorCode.ps1')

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
$manifestPath = Join-Path $script:KeeperRoot 'DivergentCortex.Groundskeeper.psd1'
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

# pool loading writes to the initialized project log
$poolManifest = Join-Path $script:KeeperRoot 'Modules/DivergentCortex.Invoke-Runspaces/DivergentCortex.Invoke-Runspaces.psd1'
. {
    trap {
        Write-Log "Cannot load '$poolManifest': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        break
    }
    Write-Log "Loading pool module '$poolManifest'" -Severity Verbose
    Import-Module $poolManifest -DisableNameChecking -ErrorAction Stop
    Write-Log "Loaded pool module '$poolManifest'" -Severity Verbose
}

# import exposes the pool variable before the project installs its own state
$SyncHash = [hashtable]::Synchronized(@{
        LogQueue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    })

$Private = @(Get-ChildItem -LiteralPath (Join-Path $script:KeeperRoot 'Private') -Filter '*.ps1' -File -Recurse |
    Sort-Object -Property FullName |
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

$consoleLog = Get-KeeperSetting
# log lines go to the file only unless Settings.psd1 turns the console echo on
if ($consoleLog.Setting.ConsoleLog -ne 'On') {
    $PSDefaultParameterValues['Write-Log:WriteBackToHost'] = $false
    # the pool module logs from its own scope, so its default is set there too
    & (Get-Module -Name 'DivergentCortex.Invoke-Runspaces') { $PSDefaultParameterValues['Write-Log:WriteBackToHost'] = $false }
}

$readProcess = {
    param($Item, $SyncHash, [string[]]$RootPrefix)
    Get-KeeperProcessReference -ProcDirectory $Item -RootPrefix $RootPrefix | Add-Member -NotePropertyName ProcessId -NotePropertyValue ([System.IO.Path]::GetFileName($Item)) -PassThru
}
# the pool runspaces see only registered functions; none of these call Write-Log
$poolFunction = [ordered]@{
    'Read-KeeperTransferWorker'  = ${function:Read-KeeperTransferWorker}
    'Get-WindowsErrorCode'       = ${function:Get-WindowsErrorCode}
    'Get-KeeperProcessReference' = ${function:Get-KeeperProcessReference}
    'Read-KeeperProcessWorker'   = $readProcess
    'Read-KeeperDirectoryWorker' = ${function:Read-KeeperDirectoryWorker}
}
foreach ($name in $poolFunction.Keys) {
    $record = $null
    try {
        $record = Register-RunspaceFunction -Name $name -ScriptBlock $poolFunction[$name] -ErrorAction Stop
    }
    catch {
        Write-Log "RunspaceFunctionRegister failed for '$name': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        continue
    }
    if ($null -eq $record -or $record.Status -in 'Refused', 'Failed') {
        $status = if ($null -eq $record) { 'no record' } else { $record.Status }
        Write-Log "RunspaceFunctionRegister for '$name' did not register ($status), so the pool does not carry it" -Severity Error
    }
}

Export-ModuleMember -Function Get-Groundskeeper, Get-GroundskeeperDriveHealth, Invoke-Groundskeeper, Show-Groundskeeper, Test-GroundskeeperDrive -Variable SyncHash
