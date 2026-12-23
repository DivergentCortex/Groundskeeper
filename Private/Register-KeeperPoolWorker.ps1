
function Register-KeeperPoolWorker {
    <#
    .SYNOPSIS
        Registers the functions that run inside the shared runspace pool: the /proc reader, the cache folder sizer and the folder lister of the storage scan.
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
        The pool runs in separate runspaces that see only registered functions. Three workers are
        registered with the functions they call: Read-KeeperProcessWorker reads one /proc folder
        through Get-KeeperProcessReference and Get-KeeperProcessStartTime,
        Measure-KeeperCacheWorker sizes one cache version folder through
        Measure-KeeperCacheCandidate and Measure-KeeperFileSet, and Read-KeeperDirectoryWorker
        lists a folder and a few levels below it for the storage scan. Get-WindowsErrorCode is shared.
        None of them call Write-Log; they return what they found and the caller reports it.
        Registration is idempotent: an unchanged definition leaves the open pool as it is.
    .EXAMPLE
        Register-KeeperPoolWorker

        Returns Success, the registration status of each function and a Reason on failure.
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
    $sizeOne = {
        param($Item, $SyncHash)
        $size = Measure-KeeperCacheCandidate -Path $Item
        $size | Add-Member -NotePropertyName Path -NotePropertyValue $Item -PassThru
    }
    $functions = [ordered]@{
        'Get-WindowsErrorCode'         = ${function:Get-WindowsErrorCode}
        'Get-KeeperProcessStartTime'   = ${function:Get-KeeperProcessStartTime}
        'Get-KeeperProcessReference'   = ${function:Get-KeeperProcessReference}
        'Read-KeeperProcessWorker'     = $readOne
        'Measure-KeeperFileSet'        = ${function:Measure-KeeperFileSet}
        'Measure-KeeperCacheCandidate' = ${function:Measure-KeeperCacheCandidate}
        'Measure-KeeperCacheWorker'    = $sizeOne
        'Read-KeeperDirectoryWorker'   = ${function:Read-KeeperDirectoryWorker}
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
        if ($null -eq $record -or $record.Status -in 'Refused', 'Failed') {
            $status = if ($null -eq $record) { 'no record' } else { $record.Status }
            Write-Log "RunspaceFunctionRegister for '$name' did not register ($status), so the pool does not carry it" -Severity Error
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
