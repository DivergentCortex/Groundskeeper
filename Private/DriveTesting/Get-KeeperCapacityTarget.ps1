function Get-KeeperCapacityTarget {
    <#
    .SYNOPSIS
        Identifies a directly mounted, writable, single-volume USB disk.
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
        Distinguishes an absent mount from failed discovery and an unsafe USB layout.
        The stable identity excludes the device number, which can change on reconnect.
    .PARAMETER Path
        Exact filesystem root on the USB disk.
    .OUTPUTS
        Success, Reason and mount identity with byte counts. MountAbsent permits polling.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $result = [pscustomobject]@{ Success = $false; Reason = 'InventoryFailed'; Identity = $null }
    Write-Log "Checking USB layout at '$Path'" -Severity Verbose
    if ($IsLinux) {
        if ($Path -eq '/' -or -not $Path.StartsWith('/')) {
            $result.Reason = 'A non-root USB mount is required'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        $listing = Invoke-KeeperNativeCommand -FilePath '/usr/bin/lsblk' -ArgumentList @(
            '--json', '--bytes', '--tree', '--output', 'NAME,TYPE,SIZE,RO,TRAN,UUID,FSTYPE,MOUNTPOINTS'
        ) -TimeoutSeconds 15 -Label 'USB capacity test inventory'
        if (-not $listing.Success) {
            $result.Reason = 'Block inventory unavailable'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        try {
            Write-Log "Attempting ParseBlockInventory on '$Path'" -Severity Verbose
            $inventory = ConvertFrom-Json -InputObject $listing.StandardOutput -ErrorAction Stop
            Write-Log "ParseBlockInventory completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "ParseBlockInventory failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
        if (-not $inventory.blockdevices) {
            $result.Reason = 'Empty block inventory'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        $found = [System.Collections.Generic.List[object]]::new()
        foreach ($disk in $inventory.blockdevices) {
            if ($disk.type -ne 'disk') {
                continue
            }
            $volumes = @($disk.children | Where-Object { $null -ne $_ })
            if (-not $volumes.Count) {
                $volumes = @($disk)
            }
            foreach ($volume in $volumes) {
                if ($volume.mountpoints -cnotcontains $Path) {
                    continue
                }
                if ($disk.size -notmatch '^\d{1,18}$' -or $volume.size -notmatch '^\d{1,18}$' -or
                    $disk.tran -ne 'usb' -or $disk.ro -or $volume.ro -or $volumes.Count -ne 1 -or
                    $volume.type -notin 'disk', 'part' -or $volume.children -or
                    @($volume.mountpoints).Count -ne 1 -or ($volume.type -eq 'part' -and
                        @($disk.mountpoints | Where-Object { $_ }).Count)) {
                    $result.Reason = 'Unsafe USB layout'
                    Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
                    return $result
                }
                $found.Add([pscustomobject]@{
                    Device = '/dev/' + $disk.name; VolumeId = $volume.uuid; Format = $volume.fstype
                    DiskBytes = [long]$disk.size; PartitionBytes = [long]$volume.size
                })
            }
        }
        if ($found.Count -eq 0) {
            $result.Reason = 'MountAbsent'
            Write-Log "No volume mounted at '$Path'" -Severity Verbose
            return $result
        }
        if ($found.Count -ne 1) {
            $result.Reason = 'Ambiguous USB mount'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        $target = $found[0]
    }
    elseif ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') {
        if ($Path -notmatch '^[A-Za-z]:\\$') {
            $result.Reason = 'Use the USB drive letter root'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        if (-not [System.IO.Directory]::Exists($Path)) {
            $result.Reason = 'MountAbsent'
            Write-Log "No volume mounted at '$Path'" -Severity Verbose
            return $result
        }
        try {
            Write-Log "Attempting PartitionLookup on '$Path'" -Severity Verbose
            $partition = Get-Partition -DriveLetter $Path[0] -ErrorAction Stop
            Write-Log "PartitionLookup completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "PartitionLookup failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
        try {
            Write-Log "Attempting DiskLookup on '$Path'" -Severity Verbose
            $disk = Get-Disk -Number $partition.DiskNumber -ErrorAction Stop
            Write-Log "DiskLookup completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "DiskLookup failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
        try {
            Write-Log "Attempting PartitionInventory on '$Path'" -Severity Verbose
            $partitions = @(Get-Partition -DiskNumber $disk.Number -ErrorAction Stop)
            Write-Log "PartitionInventory completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "PartitionInventory failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
        if ($disk.BusType -ne 'USB' -or $disk.IsSystem -or $disk.IsBoot -or $disk.IsOffline -or
            $disk.IsReadOnly -or $partition.IsReadOnly -or $partition.IsBoot -or $partition.IsSystem -or
            $partitions.Count -ne 1) {
            $result.Reason = 'Unsafe USB layout'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        try {
            Write-Log "Attempting VolumeLookup on '$Path'" -Severity Verbose
            $volume = Get-Volume -DriveLetter $Path[0] -ErrorAction Stop
            Write-Log "VolumeLookup completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "VolumeLookup failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
        $target = [pscustomobject]@{
            Device = "Disk $($disk.Number)"; VolumeId = $volume.UniqueId; Format = $volume.FileSystem
            DiskBytes = [long]$disk.Size; PartitionBytes = [long]$partition.Size
        }
    }
    else {
        $result.Reason = 'Unsupported capacity test platform'
        Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
        return $result
    }

    if ([string]::IsNullOrWhiteSpace($target.VolumeId) -or $target.Format -notin 'vfat', 'FAT', 'FAT32', 'exfat', 'ntfs', 'ntfs3', 'ext4' -or
        $target.DiskBytes -le 0 -or $target.PartitionBytes -lt (0.95 * $target.DiskBytes)) {
        $result.Reason = 'Expected one identifiable filesystem occupying the USB disk'
        Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
        return $result
    }
    $space = Get-KeeperDriveTestSpace -Path $Path
    if (-not $space.Success) {
        $result.Reason = 'DriveSpaceUnknown'
        return $result
    }
    $size = $space.VolumeBytes
    if ($size -lt 0.90 * $target.DiskBytes -or $size -gt $target.DiskBytes) {
        $result.Reason = 'Filesystem and disk sizes disagree'
        Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
        return $result
    }
    Write-Log "Verified USB mount '$Path' on '$($target.Device)', disk bytes=$($target.DiskBytes), free bytes=$($space.FreeBytes)" -Severity Verbose
    [pscustomobject]@{
        Success = $true; Reason = $null
        Path = $Path; Device = $target.Device; Identity = "$($target.VolumeId)/$($target.DiskBytes)/$size"
        DiskBytes = $target.DiskBytes; VolumeBytes = $size; FreeBytes = [long]$space.FreeBytes
    }
}
