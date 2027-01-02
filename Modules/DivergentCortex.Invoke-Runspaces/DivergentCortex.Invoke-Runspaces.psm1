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
# loader steps retain source and state before a log path is available
[CmdletBinding()]
param()

$moduleBase = $PSScriptRoot
$SyncHash = [hashtable]::Synchronized(@{
        LogQueue = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
        RunspaceLoader_Steps = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    })
$script:Pool = $null
$script:PoolFunctions = @{}
$script:RegisteredFunctions = @{}
$script:MaximumChunkCount = 256
$script:InternalWorkerFunctions = @('Invoke-RunspacePoolChunk', 'Add-RunspacePoolStep', 'Add-RunspacePoolError')

# load only the packaged commands, never stray scripts
# standalone imports retain loader steps even without a Witness session
$hasLogger = $null -ne $ExecutionContext.InvokeCommand.GetCommand('Write-Log', [System.Management.Automation.CommandTypes]::Function)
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
    $path = Join-Path $moduleBase $source
    $SyncHash.RunspaceLoader_Steps.Enqueue([pscustomobject]@{ Source = $source; State = 'Loading' })
    # break propagates the original loader error to Import-Module
    trap {
        $SyncHash.RunspaceLoader_Steps.Enqueue([pscustomobject]@{ Source = $source; State = 'Failed'; Error = $_ })
        if ($hasLogger) {
            Write-Log -Message "Loading '$path' failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)" -Severity Error
        }
        break
    }
    if ($hasLogger) {
        Write-Log -Message "Loading pool source '$path'" -Severity Verbose -Verbose -WriteBackToHost:$false
    }
    . $path
    $SyncHash.RunspaceLoader_Steps.Enqueue([pscustomobject]@{ Source = $source; State = 'Loaded' })
    if ($hasLogger) {
        Write-Log -Message "Loaded pool source '$path'" -Severity Verbose -Verbose -WriteBackToHost:$false
    }
}

$ExecutionContext.SessionState.Module.OnRemove = {
    $null = Close-RunspacePoolSession
}

Export-ModuleMember -Function @(
    'Invoke-RunspacePool'
    'Register-RunspaceFunction'
) -Variable 'SyncHash'
