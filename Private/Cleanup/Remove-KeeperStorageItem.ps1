function Remove-KeeperStorageItem {
    <#
    .SYNOPSIS
        Empties one catalog place, or deletes one named path, after checking it again right before the delete.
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
        not held open by a running process. The caller chose the place, so its group plays no part
        here. The contents of a catalog folder are deleted and the folder itself stays. A file or
        folder the user named by path goes completely. A link
        inside the folder is removed without being followed. The place is measured again
        afterwards, so FreedBytes is what actually left the disk. When that second measurement
        fails, nothing is claimed as freed. A place with another filesystem mounted inside it is
        refused, because deleting would reach into that drive. The caller owns the question
        whether to proceed. A place in use is skipped and named, never an error, unless Force is given.
    .PARAMETER Finding
        A record from Get-KeeperStorageFinding. Only its Id and Name are used; everything else is read again.
    .PARAMETER CatalogPath
        The catalog the finding came from.
    .PARAMETER Force
        Removes a place even when a program has it open or that could not be checked.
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
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [switch]$Force,
        [switch]$ReviewConfirmed
    )

    $id = [string]$Finding.Id
    $name = [string]$Finding.Name
    $byPath = $id.StartsWith('Named:', [System.StringComparison]::Ordinal)
    $lookup = if ($byPath) { @{ Path = $id.Substring('Named:'.Length) } } else { @{ CatalogPath = $CatalogPath; ItemId = $id } }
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
        $found = Get-KeeperStorageFinding @lookup -Quiet
        $row = @($found.Finding | Where-Object { $_.Id -eq $id }) | Select-Object -First 1
        # no row means empty only when the scan itself worked
        $failed = $null -eq $row -and ($found.Reason -like 'ScanIncomplete*' -or $found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems')
        [pscustomobject]@{ Found = $found; Row = $row; Failed = $failed }
    }

    Write-Log "Attempting StorageRemove check of '$name' ($id) in '$CatalogPath'" -Severity Info
    $before = & $recheck
    if ($null -eq $before.Row) {
        if ($before.Failed) {
            Write-Log "StorageRemove cannot check '$name' ($id): $($before.Found.Reason)" -Severity Warning
            return (& $outcome $false $true "CheckFailed:$($before.Found.Reason)" 0 0 0 0 $null $before.Found.ExitCode)
        }
        Write-Log "StorageRemove found '$name' ($id) already empty or gone" -Severity Info
        return (& $outcome $true $true 'AlreadyEmpty' 0 0 0 0 $null 0)
    }
    $row = $before.Row
    if (($byPath -or $row.Group -eq 'Investigate') -and !$ReviewConfirmed) {
        Write-Log "StorageRemove refused '$name' ($id) without explicit confirmation" -Severity Warning
        return (& $outcome $false $true 'ConfirmationRequired' 0 0 0 $row.SizeBytes $null 1)
    }
    if (-not $row.CanClean -and -not $Force) {
        Write-Log "StorageRemove skipped '$name' ($id): status '$($row.Status)'" -Severity Info
        return (& $outcome $true $true 'InUse' 0 0 0 $row.SizeBytes $null 0)
    }

    # Linux always has mounts besides the root, so an empty list there means the table was unreadable
    $mount = @(Get-KeeperMountPoint)
    if ($IsLinux -and -not $mount.Count) {
        Write-Log "StorageRemove refused '$name' ($id): the mount table could not be read, so another drive could be mounted inside it" -Severity Warning
        return (& $outcome $false $true 'MountTableUnreadable' 0 0 0 $row.SizeBytes $null (Get-WindowsErrorCode -HResult 0x80070005))
    }
    foreach ($folder in @($row.PathList)) {
        $boundary = Test-KeeperTestBoundary -Path $folder
        if (-not $boundary.Allowed) {
            Write-Log "StorageRemove refused '$name' ($id): a test run may only change files under '$($boundary.Root)' and '$folder' is outside it" -Severity Error
            return (& $outcome $false $true 'TestBoundary' 0 0 0 $row.SizeBytes $null (Get-WindowsErrorCode -HResult 0x80070005))
        }
        $inside = @($mount | Where-Object { $_.StartsWith("$($folder.TrimEnd('/'))/", [System.StringComparison]::Ordinal) })
        if ($inside.Count) {
            Write-Log "StorageRemove refused '$name' ($id): another filesystem is mounted inside it at '$($inside[0])'" -Severity Warning
            return (& $outcome $false $true 'MountInside' 0 0 0 $row.SizeBytes $null (Get-WindowsErrorCode -HResult 0x80070005))
        }
    }

    $removed = 0
    $failed = 0
    $lastError = $null
    Write-Log "Attempting StorageRemove on '$name' ($id): $($row.SizeBytes) byte(s) in $($row.FileCount) file(s) under $($row.Path), status $($row.Status), force=$([bool]$Force)" -Severity Info
    foreach ($folder in @($row.PathList)) {
        $child = @()
        try {
            Write-Log "Listing '$folder' of '$name' ($id)" -Severity Verbose
            # a path the user named goes as a whole, a catalog folder stays and loses its contents
            $child = if ($byPath) { @($folder) } else { @([System.IO.Directory]::GetFileSystemEntries($folder)) }
            Write-Log "Listed $($child.Count) entry(ies) in '$folder'" -Severity Verbose
        }
        catch {
            $failed++
            $lastError = $_
            Write-Log "StorageRemove failed listing '$folder' of '$name' ($id): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            continue
        }
        foreach ($entry in $child) {
            try {
                Write-Log "Deleting '$entry'" -Severity Verbose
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

    $after = if ($byPath -and $failed -eq 0) { [pscustomobject]@{ Found = $null; Row = $null; Failed = $false } } else { & $recheck }
    if ($after.Failed) {
        $reason = if ($failed) { 'PartiallyRemoved' } else { 'FreedSizeUnknown' }
        Write-Log "StorageRemove deleted $removed entry(ies) of '$name' ($id), $failed failed, but the place could not be measured again ($($after.Found.Reason)), so no freed space is reported" -Severity Warning
        return (& $outcome $false $false $reason $removed $failed 0 $row.SizeBytes $lastError $after.Found.ExitCode)
    }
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
