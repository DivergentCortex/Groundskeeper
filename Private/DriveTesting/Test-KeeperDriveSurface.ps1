function Test-KeeperDriveSurface {
    <#
    .SYNOPSIS
        Reads physical disks from byte zero to their reported end. Each stops at its first failed range.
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
        Checks every path first, then reads the valid disks. On Linux they are read at the same
        time, so several disks take about as long as the slowest one, and administrator access
        is asked for once. On Windows they are read one after another.
    .PARAMETER Path
        Whole disk paths.
    .OUTPUTS
        One DriveTest record for each path, in the same order.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Path)

    $scans = @(foreach ($item in $Path) {
            $record = New-KeeperDriveTestRecord -TestMode SurfaceScan -Path $item -Reason InvalidSurfaceTarget
            $target = Get-KeeperSurfaceTarget -Path $item
            $scan = [pscustomobject]@{ Record = $record; Valid = $target.Success; Link = $null; Read = $null }
            if ($target.Success) {
                $record.Device = $item
                $record.SizeBytes = $target.SizeBytes
                $scan.Link = Get-KeeperDiskLink -Path $item
            }
            $scan
        })
    $valid = @($scans | Where-Object { $_.Valid })
    if ($valid.Count -eq 0) {
        return $scans.Record
    }

    $started = [datetimeoffset]::Now
    Write-Log "Reading every byte of $($valid.Record.Path -join ', ')" -Severity Info
    $reads = @(Read-KeeperDisk -Path $valid.Record.Path -SizeBytes $valid.Record.SizeBytes)
    for ($n = 0; $n -lt $valid.Count; $n++) {
        $valid[$n].Read = $reads[$n]
        $valid[$n].Record.AccessDenied = $reads[$n].Reason -eq 'SurfaceAccessDenied'
    }

    $denied = @($valid | Where-Object { $_.Record.AccessDenied })
    if ($denied.Count -gt 0 -and $IsLinux) {
        $reads = @(Invoke-KeeperLinuxDiskRead -Device $denied.Record.Path -Operation Surface -SizeBytes $denied.Record.SizeBytes)
        for ($n = 0; $n -lt $denied.Count; $n++) {
            $denied[$n].Read = $reads[$n]
        }
    }
    elseif ($IsWindows) {
        foreach ($scan in $denied) {
            if ($scan.Record.Path -match '\A\\\\\.\\PhysicalDrive([0-9]{1,9})\z') {
                $scan.Read = Invoke-KeeperWindowsDiskRead -Operation Surface -Number ([uint32]$Matches[1]) -SizeBytes $scan.Record.SizeBytes
            }
        }
    }

    foreach ($scan in $valid) {
        Complete-KeeperSurfaceRecord -Record $scan.Record -Read $scan.Read -Link $scan.Link -Started $started
    }
    return $scans.Record
}
