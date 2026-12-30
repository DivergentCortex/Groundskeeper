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
        Without Apply it returns the same rows as Get-Groundskeeper and removes nothing. With
        Apply every Safe to clean place that is Ready is offered one at a time through
        ShouldProcess, so each one is asked about unless the caller passed -Confirm:$false. A
        Investigate place, a place in use, and a place whose check failed are never removed. Each
        removal re-checks the place right before the delete (Remove-KeeperStorageItem). The rows
        come back with Status set to what happened (Removed, Declined, In use, Failed), then one
        CleanupTotal row, then the drives measured after the work.
    .PARAMETER Apply
        Removes what is judged safe. Without it nothing is removed.
    .PARAMETER Force
        Records that the caller skips the questions; the caller also passes -Confirm:$false.
    .PARAMETER CatalogPath
        The storage catalog.
    .PARAMETER ItemId
        Limits the work to these catalog ids.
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

        [string[]]$ItemId = @()
    )

    Write-Log "Starting storage cleanup (apply=$([bool]$Apply), force=$([bool]$Force), catalog='$CatalogPath')" -Severity Info
    if ($Force -and -not $Apply) {
        Write-Log 'Force given without Apply: showing the list only, nothing is removed' -Severity Info
    }
    elseif ($Force) {
        Write-Log 'Force given: applying every safe place without asking' -Severity Info
    }
    if ($Apply) {
        $boundary = Test-KeeperTestBoundary -Path $CatalogPath
        if (-not $boundary.Allowed) {
            Write-Log "Storage cleanup refused, nothing was removed: a test run must use a catalog under '$($boundary.Root)' and '$CatalogPath' is outside it" -Severity Error
            return
        }
    }
    $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath -ItemId $ItemId
    if ($found.Reason -like 'ScanIncomplete*' -or $found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems') {
        Write-Log "Storage cleanup could not measure this machine, so nothing was removed: $($found.Reason)" -Severity Warning
        return
    }
    $finding = @($found.Finding)
    $removedPlaces = 0
    $freedBytes = [long]0
    $failedPlaces = 0
    $skippedPlaces = 0
    $declinedPlaces = 0
    $exitCode = 0
    if ($Apply) {
        foreach ($row in $finding) {
            if (-not $row.CanClean) {
                if ($row.Group -eq 'Safe to clean') {
                    $skippedPlaces++ 
                }
                continue
            }
            $size = Format-KeeperSize -DataValue $row.SizeBytes
            if (-not $PSCmdlet.ShouldProcess("$($row.Name) ($size in $($row.FileCount) files at $($row.Path))", 'Delete the contents')) {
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
            $result = Remove-KeeperStorageItem -Finding $row -CatalogPath $CatalogPath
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
            }
            elseif ($result.Success) {
                $row.Status = 'Removed'
                $removedPlaces++
                $freedBytes += [long]$result.FreedBytes
            }
            else {
                $row.Status = 'Failed'
                $failedPlaces++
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
            Group         = 'Safe to clean'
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
    else {
        Get-KeeperStorageTotal -Finding $finding
    }
    $space = Get-KeeperDriveSpace
    $space.Drive
    if ($failedPlaces -gt 0) {
        Write-Log "Storage cleanup finished with failures: $removedPlaces removed, $failedPlaces failed, $skippedPlaces skipped, $declinedPlaces declined, $freedBytes byte(s) freed" -Severity Warning
    }
    else {
        Write-Log "Storage cleanup completed: apply=$([bool]$Apply), $($finding.Count) place(s), $removedPlaces removed, $skippedPlaces skipped, $declinedPlaces declined, $freedBytes byte(s) freed" -Severity Success
    }
}
