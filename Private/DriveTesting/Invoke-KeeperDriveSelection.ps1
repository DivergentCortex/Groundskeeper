function Invoke-KeeperDriveSelection {
    <#
    .SYNOPSIS
        Lists disks or runs the chosen read-only drive checks.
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
        Inventory skips SMART queries until selection. A batch scan asks for one
        confirmation for all selected disks.
    .PARAMETER List
        Return inventory without prompting.
    .PARAMETER All
        Check every detected drive.
    .PARAMETER SurfaceScan
        Request read-only whole-disk scans.
    .OUTPUTS
        Inventory, health or surface records for the selected disks.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param([switch]$List, [switch]$All, [switch]$SurfaceScan)

    Write-Log 'Discovering drives for read-only testing' -Severity Info
    $inventory = Get-KeeperDriveHealth -InventoryOnly
    if (-not $inventory.Success -or -not $inventory.Drive.Count) {
        Write-Log "No drives available for testing ($($inventory.Reason))" -Severity Warning -WriteBackToHost $true
        return
    }
    $drives = @($inventory.Drive | Sort-Object Device)
    if ($List -or (-not $All -and ([Console]::IsInputRedirected -or -not [Environment]::UserInteractive))) {
        Write-Log "Listed $($drives.Count) drives without starting a test" -Severity Success
        foreach ($disk in $drives) {
            [pscustomobject]@{
                PSTypeName = 'Groundskeeper.Drive'; Device = $disk.Device; Name = $disk.Name
                Model = $disk.Model; BusType = $disk.BusType; SizeBytes = $disk.SizeBytes
            }
        }
        return
    }
    $selection = Select-KeeperDriveTest -Drive $drives -All:$All -SurfaceScan:$SurfaceScan
    if (-not $selection.Success) {
        Write-Log "Drive selection ended ($($selection.Reason))" -Severity Info
        return
    }
    $ids = @($selection.Drive.Device)
    $targets = $ids -join ', '
    if ($selection.Mode -eq 'Health') {
        Write-Log "Checking health of $targets" -Severity Info
        $health = Get-KeeperDriveHealth -DeviceId $ids
        if (-not $health.Success -or $health.Drive.Count -ne $ids.Count) {
            Write-Log "Incomplete health inventory for $targets ($($health.Reason))" -Severity Warning -WriteBackToHost $true
        }
        else {
            Write-Log "Retrieved $($health.Drive.Count) health records for $targets" -Severity Success
        }
        $health.Drive | Complete-KeeperDriveRecord -TypeName Groundskeeper.DriveHealth
        return
    }

    Write-Log "Read-only surface scan of $targets can take hours and stress failing drives. Recover important data first." -Severity Warning -WriteBackToHost $true
    if (-not $PSCmdlet.ShouldProcess($targets, 'read every addressable byte on the selected disks')) {
        Write-Log "Surface scans previewed or declined for $targets" -Severity Info
        return
    }
    $unmapped = [System.Collections.Generic.List[object]]::new()
    $paths = @(foreach ($disk in $selection.Drive) {
        $path = $disk.Device
        if ($disk.Source -eq 'WindowsStorage') {
            $path = $null
            if ($disk.UniqueId) {
                try {
                    Write-Log "Resolving Windows disk number for '$($disk.Device)'" -Severity Verbose
                    $matchesById = @(Get-Disk -UniqueId $disk.UniqueId -ErrorAction Stop)
                    if ($matchesById.Count -eq 1 -and $null -ne $matchesById[0].Number -and $matchesById[0].Size -eq $disk.SizeBytes) {
                        $path = '\\.\PhysicalDrive' + $matchesById[0].Number
                        Write-Log "Resolved '$($disk.Device)' to '$path'" -Severity Verbose
                    }
                }
                catch {
                    Write-Log "Disk lookup failed for '$($disk.Device)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                }
            }
        }
        if ($path) {
            $path
        }
        else {
            Write-Log "No unambiguous whole-disk path for '$($disk.Device)'" -Severity Warning -WriteBackToHost $true
            $unmapped.Add((New-KeeperDriveTestRecord -TestMode SurfaceScan -Path $disk.Device -Reason DiskMappingUnavailable))
        }
    })
    $results = @($unmapped) + @(if ($paths.Count -gt 0) { Test-KeeperDriveSurface -Path $paths })
    $passed = 0
    foreach ($result in $results) {
        if ($result.Success) {
            $passed++
            Write-Log "Surface scan passed for '$($result.Path)', bytes read=$($result.BytesRead)" -Severity Success
        }
        else {
            Write-Log "Surface scan did not pass for '$($result.Path)' ($($result.Reason)), bytes read=$($result.BytesRead)" -Severity Warning
        }
    }
    $results | Complete-KeeperDriveRecord -TypeName Groundskeeper.DriveTest
    $severity = if ($passed -eq $ids.Count) { 'Success' } else { 'Warning' }
    Write-Log "Surface scans for $targets finished, $passed of $($ids.Count) passed" -Severity $severity
}
