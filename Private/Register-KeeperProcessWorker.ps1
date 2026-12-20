
function Register-KeeperProcessWorker {
    <#
    .SYNOPSIS
        Registers the /proc reading functions with the shared runspace pool.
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
        The pool runs in separate runspaces that see only registered functions, so the process
        reader, the start time reader and the error code mapper are registered by their own
        definitions, plus one worker that reads a single /proc folder. None of them call
        Write-Log; they return what they found and Get-KeeperActiveProcessPath reports it.
        Registration is idempotent: an unchanged definition leaves the open pool as it is.
    .EXAMPLE
        Register-KeeperProcessWorker

        Returns the registration record of each function.
    .OUTPUTS
        PSCustomObject with Success, Registered and Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $readOne = {
        param($Item, $SyncHash, [string[]]$RootPrefix, [string[]]$SeatName = @(), $BootTimeUtc)
        $parameters = @{ ProcDirectory = $Item; RootPrefix = $RootPrefix; SeatName = $SeatName }
        if ($null -ne $BootTimeUtc) { $parameters['BootTimeUtc'] = $BootTimeUtc }
        $reference = Get-KeeperProcessReference @parameters
        $reference | Add-Member -NotePropertyName ProcessId -NotePropertyValue ([System.IO.Path]::GetFileName($Item)) -PassThru
    }
    $functions = [ordered]@{
        'Get-WindowsErrorCode'       = ${function:Get-WindowsErrorCode}
        'Get-KeeperProcessStartTime' = ${function:Get-KeeperProcessStartTime}
        'Get-KeeperProcessReference' = ${function:Get-KeeperProcessReference}
        'Read-KeeperProcessWorker'   = $readOne
    }

    $registered = [System.Collections.Generic.List[string]]::new()
    $failed = $null
    foreach ($name in $functions.Keys) {
        $record = $null
        try {
            $record = Register-RunspaceFunction -Name $name -ScriptBlock $functions[$name] -ErrorAction Stop
        }
        catch {
            Write-Log "RunspaceFunctionRegister failed for '$name': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
            $failed = $name
            break
        }
        if ($null -eq $record) {
            Write-Log "RunspaceFunctionRegister for '$name' returned no record, so the pool does not carry it" -Severity Error
            $failed = $name
            break
        }
        $registered.Add("$name=$($record.Status)")
    }

    if ($null -ne $failed) {
        return [pscustomobject]@{ Success = $false; Registered = @($registered); Reason = "RegisterFailed:$failed" }
    }
    return [pscustomobject]@{ Success = $true; Registered = @($registered); Reason = $null }
}
