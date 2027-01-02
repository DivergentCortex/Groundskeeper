# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
# -  Module: DivergentCortex.Invoke-Runspaces                       -
# =                                                                 =
# -  Created on:    04/23/2024                                      -
# =  Author:        Curtis Leggett                                  =
# -  Copyright:     2026 Divergent Cortex                           -
# =  Organization:  Divergent Cortex                                =
# -  Version:       2026.12.20.2237                                 -
# =-=-                       =-=-=-=-=-=-=-=                     -=-=
# -       Order is an illusion.                                     -
# =                It began with the assumption,                    =
# -                        that everything must take its turn.      -
# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
# PowerShell runspace pool family: one shared pool, 
# one exported SyncHash. 
# It needs Write-Log (DivergentCortex.Witness) in the session

$moduleBase = $PSScriptRoot

$SyncHash = [hashtable]::Synchronized(@{
        LogQueue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    })
$script:Pool = $null
$script:PoolFunctions = @{}
$script:RegisteredFunctions = @{}
$script:MaximumChunkCount = 256
$script:InternalWorkerFunctions = @('Invoke-RunspacePoolChunk', 'Add-RunspacePoolStep', 'Add-RunspacePoolError')

# load only the packaged commands, never stray scripts
foreach ($source in @(
    'Private/Add-RunspacePoolError.ps1'
    'Private/Add-RunspacePoolStep.ps1'
    'Private/Close-RunspacePoolSession.ps1'
    'Private/Get-RunspacePoolSession.ps1'
    'Private/Invoke-RunspacePoolChunk.ps1'
    'Private/Receive-RunspacePoolJob.ps1'
    'Private/Reset-RunspacePoolState.ps1'
    'Private/Start-RunspacePoolJob.ps1'
    'Private/Wait-RunspacePoolJob.ps1'
    'Private/Write-RunspacePoolWorkerLog.ps1'
    'Public/Invoke-RunspacePool.ps1'
    'Public/Register-RunspaceFunction.ps1'
)) {
    . (Join-Path $moduleBase $source -Resolve -ErrorAction Stop)
}

$ExecutionContext.SessionState.Module.OnRemove = {
    $null = Close-RunspacePoolSession
}

Export-ModuleMember -Function @(
    'Invoke-RunspacePool'
    'Register-RunspaceFunction'
) -Variable 'SyncHash'
