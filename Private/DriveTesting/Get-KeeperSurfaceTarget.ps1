function Get-KeeperSurfaceTarget {
    <#
    .SYNOPSIS
        Resolves only whole, directly named disk devices for read-only scanning.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if ($IsLinux -and $Path -cmatch '^/dev/(sd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)$') {
        $node = Join-Path '/sys/block' $Matches[1]
        if (-not [System.IO.Directory]::Exists((Join-Path $node 'device'))) { throw 'Not a physical disk' }
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($item.UnixStat.ItemType -ne 'BlockDevice') { throw 'Expected a block device' }
        $bytes = [long]([System.IO.File]::ReadAllText((Join-Path $node 'size')).Trim()) * 512
    }
    elseif (($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') -and $Path -match '^\\\\\.\\PhysicalDrive([0-9]+)$') {
        $disk = Get-Disk -Number ([int]$Matches[1]) -ErrorAction Stop
        if ($disk.IsOffline -or $disk.BusType -in 'Virtual','File Backed Virtual','Spaces') {
            throw 'Expected an online physical disk'
        }
        $bytes = [long]$disk.Size
    }
    else { throw 'Specify a whole disk such as /dev/sdb or \\.\PhysicalDrive2' }
    if ($bytes -le 0) { throw 'Unknown disk size' }
    [pscustomobject]@{ Path = $Path; SizeBytes = $bytes }
}
