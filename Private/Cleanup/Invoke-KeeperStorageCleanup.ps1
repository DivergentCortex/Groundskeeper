function Invoke-KeeperStorageCleanup {
    <#
    .SYNOPSIS
        Lists what the storage catalog can clean and, with Apply, empties the places that are safe.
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
        Without Apply it returns the rows and removes nothing. With Apply each ready place is
        offered one at a time through ShouldProcess, so each one is asked about unless the caller
        passed -Confirm:$false. With nothing named, that is every Safe to clean place. A path or an
        id the caller names is the caller's decision and goes whatever group it is in. A named
        place in use needs Force. Each removal re-checks the place right before the delete. The rows
        come back with Status set to what happened (Removed, Declined, In use, Failed), then one
        CleanupTotal row, then the drives measured after the work.
    .PARAMETER Apply
        Removes the places. Without it nothing is removed.
    .PARAMETER Force
        The caller skips the questions and also passes -Confirm:$false. A place named by Path or
        ItemId goes even when a program has it open.
    .PARAMETER CatalogPath
        The storage catalog.
    .PARAMETER ItemId
        Limits the work to these catalog ids, whatever group they are in.
    .PARAMETER Path
        Full paths of files or folders to delete, whatever group they are in.
    .EXAMPLE
        Invoke-KeeperStorageCleanup -Apply -Confirm:$false

        Empties every safe place that is ready, without asking.
    .OUTPUTS
        PSCustomObject rows: StorageFinding, StorageTotal, CleanupTotal and DriveSpace, all with the Groundskeeper.StorageRow type name.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [switch]$Apply,

        [switch]$Force,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [string[]]$ItemId = @(),

        [string[]]$Path = @()
    )

    $byPath = $Path.Count -gt 0
    $named = $byPath -or $ItemId.Count -gt 0
    Write-Log "Starting storage cleanup (apply=$([bool]$Apply), force=$([bool]$Force), catalog='$CatalogPath', ids='$($ItemId -join "', '")', paths='$($Path -join "', '")')" -Severity Info
    if ($Force -and -not $Apply) {
        Write-Log 'Force given without Apply: showing the list only, nothing is removed' -Severity Info
    }
    elseif ($Force) {
        Write-Log "Force given: removing $(if ($named) { 'what was named' } else { 'every safe place' }) without asking" -Severity Info
    }
    if ($Apply -and -not $byPath) {
        $boundary = Test-KeeperTestBoundary -Path $CatalogPath
        if (-not $boundary.Allowed) {
            Write-Log "Storage cleanup refused, nothing was removed: a test run must use a catalog under '$($boundary.Root)' and '$CatalogPath' is outside it" -Severity Error
            return
        }
    }
    $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath -ItemId $ItemId -Path $Path
    if ($found.Reason -like 'ScanIncomplete*' -or $found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems') {
        Write-Log "Storage cleanup could not measure this machine, so nothing was removed: $($found.Reason)" -Severity Warning -WriteBackToHost $true
        return
    }
    $finding = @($found.Finding)
    foreach ($wanted in @($ItemId) + @($Path | ForEach-Object { "Named:$_" })) {
        if (@($finding | ForEach-Object { $_.Id }) -notcontains $wanted) {
            Write-Log "Nothing to remove for '$($wanted -replace '^Named:')': it was refused, is empty or is not there" -Severity Warning -WriteBackToHost $true
        }
    }
    $removedPlaces = 0
    $freedBytes = [long]0
    $failedPlaces = 0
    $skippedPlaces = 0
    $declinedPlaces = 0
    $exitCode = 0
    if ($Apply) {
        foreach ($row in $finding) {
            # a place the user named goes with Force even while it is in use
            if (-not $row.CanClean -and -not ($named -and $Force)) {
                if ($named -or $row.Group -eq 'Safe to clean') {
                    $skippedPlaces++ 
                    Write-Log "Skipped '$($row.Name)' at '$($row.Path)': $(if ($row.Status -eq 'In use') { 'a running program is using it' } else { 'the running programs could not be checked' })$(if ($named) { '. Add -Force to remove it anyway' })" -Severity Warning -WriteBackToHost $true
                }
                continue
            }
            $size = Format-KeeperSize -DataValue $row.SizeBytes
            $action = if ($byPath) { 'Delete for good' } else { 'Delete the contents' }
            if (-not $PSCmdlet.ShouldProcess("$($row.Name) ($size in $($row.FileCount) files at $($row.Path))", $action)) {
                $row.Status = if ($WhatIfPreference) {
                    'Preview' 
                }
                else {
                    'Declined' 
                }
                if (-not $WhatIfPreference) {
                    $declinedPlaces++ 
                }
                Write-Log "Storage cleanup left '$($row.Name)' ($($row.Id)) alone: $($row.Status)" -Severity Info
                continue
            }
            Write-Log "Removing '$($row.Name)' at '$($row.Path)' ($size)" -Severity Info -WriteBackToHost $true
            $result = Remove-KeeperStorageItem -Finding $row -CatalogPath $CatalogPath -Force:($named -and $Force)
            Add-Member -InputObject $row -NotePropertyName FreedBytes -NotePropertyValue ([long]$result.FreedBytes) -Force
            if ($result.Skipped) {
                $row.Status = if ($result.Reason -eq 'InUse') {
                    'In use' 
                }
                elseif ($result.Reason -eq 'AlreadyEmpty') {
                    'Already empty' 
                }
                else {
                    'Not removed' 
                }
                $skippedPlaces++
                Write-Log "Did not remove '$($row.Name)' at '$($row.Path)': $($result.Message)" -Severity Warning -WriteBackToHost $true
            }
            elseif ($result.Success) {
                $row.Status = 'Removed'
                $removedPlaces++
                $freedBytes += [long]$result.FreedBytes
            }
            else {
                $row.Status = 'Failed'
                $failedPlaces++
                Write-Log "Could not remove all of '$($row.Name)' at '$($row.Path)': $($result.Message)" -Severity Error -WriteBackToHost $true
                $freedBytes += [long]$result.FreedBytes
                if ([int]$result.ExitCode -gt $exitCode) {
                    $exitCode = [int]$result.ExitCode 
                }
            }
            $row.CanClean = $false
        }
    }

    $finding
    if ($Apply) {
        $cleanup = [pscustomobject]@{
            RecordType    = 'CleanupTotal'
            Group         = if ($named) { 'Chosen' } else { 'Safe to clean' }
            PlaceCount    = $removedPlaces
            SizeBytes     = $freedBytes
            ReadyBytes    = [long]0
            FailedCount   = $failedPlaces
            SkippedCount  = $skippedPlaces
            DeclinedCount = $declinedPlaces
            ExitCode      = $exitCode
        }
        $cleanup.PSObject.TypeNames.Insert(0, 'Groundskeeper.CleanupTotal')
        $cleanup.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        $cleanup
    }
    elseif (-not $byPath) {
        Get-KeeperStorageTotal -Finding $finding
    }
    $space = Get-KeeperDriveSpace
    $space.Drive
    $tally = "$removedPlaces removed, $failedPlaces failed, $skippedPlaces skipped, $declinedPlaces declined, $(Format-KeeperSize -DataValue $freedBytes) freed"
    if ($failedPlaces -gt 0) {
        Write-Log "Storage cleanup finished with failures: $tally. The record is in '$script:KeeperLogPath'" -Severity Warning -WriteBackToHost $true
    }
    elseif ($Apply) {
        Write-Log "Storage cleanup completed: $tally. The record is in '$script:KeeperLogPath'" -Severity Success -WriteBackToHost $true
    }
    else {
        Write-Log "Storage cleanup completed: $($finding.Count) place(s) shown, nothing was removed. Add -Apply to remove" -Severity Success -WriteBackToHost $true
    }
}
