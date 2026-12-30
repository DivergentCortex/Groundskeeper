function Remove-KeeperStorageItem {
    <#
    .SYNOPSIS
        Empties one safe-to-clean catalog place after checking it again right before the delete.
    .NOTES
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
    .DESCRIPTION
        Looks the place up in the catalog again with Get-KeeperStorageFinding, which re-checks
        that every folder exists, is not a link, is not a drive root or the home folder, and is
        not held open by a running process. Only a place that is still Safe to clean and Ready
        is touched. The contents of each folder are deleted and the folder itself stays. A link
        inside the folder is removed without being followed. The place is measured again
        afterwards, so FreedBytes is what actually left the disk. The caller owns the question
        whether to proceed. A place in use is skipped and named, never an error.
    .PARAMETER Finding
        A record from Get-KeeperStorageFinding. Only its Id and Name are used; everything else is read again.
    .PARAMETER CatalogPath
        The catalog the finding came from.
    .EXAMPLE
        Remove-KeeperStorageItem -Finding $row

        Empties the place and returns what was removed.
    .OUTPUTS
        PSCustomObject with Success, Id, Name, Skipped, Reason, RemovedCount, FailedCount,
        FreedBytes, RemainingBytes, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [pscustomobject]$Finding,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1')
    )

    $id = [string]$Finding.Id
    $name = [string]$Finding.Name
    $outcome = {
        param($success, $skipped, $reason, $removed, $failed, $freed, $remaining, $exception, $code)
        [pscustomobject]@{
            Success        = $success
            Id             = $id
            Name           = $name
            Skipped        = $skipped
            Reason         = $reason
            RemovedCount   = $removed
            FailedCount    = $failed
            FreedBytes     = [long]$freed
            RemainingBytes = [long]$remaining
            ExceptionType  = if ($exception) {
                $exception.Exception.GetType().Name 
            }
            else {
                $null 
            }
            Message        = if ($exception) {
                $exception.Exception.Message 
            }
            else {
                $reason 
            }
            ExitCode       = $code
        }
    }
    $recheck = {
        $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath -ItemId $id
        $row = @($found.Finding | Where-Object { $_.Id -eq $id }) | Select-Object -First 1
        [pscustomobject]@{ Found = $found; Row = $row }
    }

    Write-Log "Attempting StorageRemove check of '$name' ($id) in '$CatalogPath'" -Severity Info
    $before = & $recheck
    if ($null -eq $before.Row) {
        if ($before.Found.Reason -like 'ScanIncomplete*' -or $before.Found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems') {
            Write-Log "StorageRemove cannot check '$name' ($id): $($before.Found.Reason)" -Severity Warning
            return (& $outcome $false $true "CheckFailed:$($before.Found.Reason)" 0 0 0 0 $null $before.Found.ExitCode)
        }
        Write-Log "StorageRemove found '$name' ($id) already empty or gone" -Severity Info
        return (& $outcome $true $true 'AlreadyEmpty' 0 0 0 0 $null 0)
    }
    $row = $before.Row
    if ($row.Group -ne 'Safe to clean' -or -not $row.CanClean) {
        $why = if ($row.InUse) {
            'InUse' 
        }
        else {
            'NotSafeToClean' 
        }
        Write-Log "StorageRemove skipped '$name' ($id): status '$($row.Status)'" -Severity Info
        return (& $outcome $true $true $why 0 0 0 $row.SizeBytes $null 0)
    }

    foreach ($folder in @($row.PathList)) {
        $boundary = Test-KeeperTestBoundary -Path $folder
        if (-not $boundary.Allowed) {
            Write-Log "StorageRemove refused '$name' ($id): a test run may only change files under '$($boundary.Root)' and '$folder' is outside it" -Severity Error
            return (& $outcome $false $true 'TestBoundary' 0 0 0 $row.SizeBytes $null (Get-WindowsErrorCode -HResult 0x80070005))
        }
    }

    $removed = 0
    $failed = 0
    $lastError = $null
    Write-Log "Attempting StorageRemove on '$name' ($id): $($row.SizeBytes) byte(s) in $($row.FileCount) file(s) under $($row.Path)" -Severity Info
    foreach ($folder in @($row.PathList)) {
        $child = @()
        try {
            $child = @([System.IO.Directory]::GetFileSystemEntries($folder))
        }
        catch {
            $failed++
            $lastError = $_
            Write-Log "StorageRemove failed listing '$folder' of '$name' ($id): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            continue
        }
        foreach ($entry in $child) {
            try {
                $attribute = [System.IO.File]::GetAttributes($entry)
                $isDirectory = ($attribute -band [System.IO.FileAttributes]::Directory) -ne 0
                $isLink = ($attribute -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
                if ($isDirectory -and -not $isLink) {
                    [System.IO.Directory]::Delete($entry, $true) 
                }
                elseif ($isDirectory) {
                    [System.IO.Directory]::Delete($entry, $false) 
                }
                else {
                    [System.IO.File]::Delete($entry) 
                }
                $removed++
                Write-Log "StorageRemove deleted '$entry'" -Severity Verbose
            }
            catch {
                $failed++
                $lastError = $_
                Write-Log "StorageRemove failed deleting '$entry' of '$name' ($id): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
        }
    }

    $after = & $recheck
    $remaining = if ($null -ne $after.Row) {
        [long]$after.Row.SizeBytes 
    }
    else {
        [long]0 
    }
    $freed = [math]::Max([long]0, [long]$row.SizeBytes - $remaining)
    if ($failed -gt 0) {
        Write-Log "StorageRemove of '$name' ($id) left $failed entry(ies) behind: $removed removed, $freed byte(s) freed, $remaining byte(s) remain" -Severity Warning
        return (& $outcome $false $false 'PartiallyRemoved' $removed $failed $freed $remaining $lastError (Get-WindowsErrorCode -Exception $lastError))
    }
    Write-Log "StorageRemove succeeded on '$name' ($id): $removed entry(ies) removed, $freed byte(s) freed, $remaining byte(s) remain" -Severity Success
    return (& $outcome $true $false $null $removed 0 $freed $remaining $null 0)
}
