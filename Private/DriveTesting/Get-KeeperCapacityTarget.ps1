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
        Returns no target when the mount is absent. Ambiguous or unsafe storage is refused.
        The stable identity excludes the device number, which can change on reconnect.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if ($IsLinux) {
        if ($Path -eq '/' -or -not $Path.StartsWith('/')) {
            throw 'A non-root USB mount is required' 
        }
        $listing = Invoke-KeeperNativeCommand -FilePath '/usr/bin/lsblk' -ArgumentList @(
            '--json', '--bytes', '--tree', '--output', 'NAME,TYPE,SIZE,RO,TRAN,UUID,FSTYPE,MOUNTPOINTS'
        ) -TimeoutSeconds 15 -Label 'USB capacity test inventory'
        if (-not $listing.Success) {
            throw 'Block inventory unavailable' 
        }
        $inventory = ConvertFrom-Json -InputObject $listing.StandardOutput -ErrorAction Stop
        if (-not $inventory.blockdevices) {
            throw 'Empty block inventory' 
        }
        $found = @(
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
                    if ($disk.tran -ne 'usb' -or $disk.ro -or $volume.ro -or $volumes.Count -ne 1 -or
                        $volume.type -notin 'disk', 'part' -or $volume.children -or
                        @($volume.mountpoints).Count -ne 1 -or ($volume.type -eq 'part' -and
                            @($disk.mountpoints | Where-Object { $_ }).Count)) {
                        throw 'Unsafe USB layout' 
                    }
                    [pscustomobject]@{
                        Device = '/dev/' + $disk.name; VolumeId = $volume.uuid; Format = $volume.fstype
                        DiskBytes = [long]$disk.size; PartitionBytes = [long]$volume.size
                    }
                }
            }
        )
        if ($found.Count -eq 0) {
            return 
        }
        if ($found.Count -ne 1) {
            throw 'Ambiguous USB mount' 
        }
        $target = $found[0]
    }
    elseif ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') {
        if ($Path -notmatch '^[A-Za-z]:\\$') {
            throw 'Use the USB drive letter root' 
        }
        if (-not [System.IO.Directory]::Exists($Path)) {
            return 
        }
        $partition = Get-Partition -DriveLetter $Path[0] -ErrorAction Stop
        $disk = Get-Disk -Number $partition.DiskNumber -ErrorAction Stop
        if ($disk.BusType -ne 'USB' -or $disk.IsSystem -or $disk.IsBoot -or $disk.IsOffline -or
            $disk.IsReadOnly -or $partition.IsReadOnly -or $partition.IsBoot -or $partition.IsSystem -or
            @(Get-Partition -DiskNumber $disk.Number -ErrorAction Stop).Count -ne 1) {
            throw 'Unsafe USB layout' 
        }
        $volume = Get-Volume -DriveLetter $Path[0] -ErrorAction Stop
        $target = [pscustomobject]@{
            Device = "Disk $($disk.Number)"; VolumeId = $volume.UniqueId; Format = $volume.FileSystem
            DiskBytes = [long]$disk.Size; PartitionBytes = [long]$partition.Size
        }
    }
    else {
        throw 'Unsupported capacity test platform' 
    }

    if ([string]::IsNullOrWhiteSpace($target.VolumeId) -or $target.Format -notin 'vfat', 'FAT', 'FAT32', 'exfat', 'ntfs', 'ntfs3', 'ext4' -or
        $target.DiskBytes -le 0 -or $target.PartitionBytes -lt (0.95 * $target.DiskBytes)) {
        throw 'Expected one identifiable filesystem occupying the USB disk'
    }
    $free = Get-KeeperDriveTestSpace -Path $Path
    if ($null -eq $free) {
        throw 'Could not verify available space' 
    }
    $size = [System.IO.DriveInfo]::new($Path).TotalSize
    if ($size -lt 0.90 * $target.DiskBytes -or $size -gt $target.DiskBytes) {
        throw 'Filesystem and disk sizes disagree' 
    }
    [pscustomobject]@{
        Path = $Path; Device = $target.Device; Identity = "$($target.VolumeId)/$($target.DiskBytes)/$size"
        DiskBytes = $target.DiskBytes; VolumeBytes = $size; FreeBytes = [long]$free
    }
}
    if ($size -lt 0.90 * $target.DiskBytes -or $size -gt $target.DiskBytes) { throw 'Filesystem and disk sizes disagree' }
    [pscustomobject]@{
        Path = $Path; Device = $target.Device; Identity = "$($target.VolumeId)/$($target.DiskBytes)/$size"
        DiskBytes = $target.DiskBytes; VolumeBytes = $size; FreeBytes = [long]$free
    }
}
