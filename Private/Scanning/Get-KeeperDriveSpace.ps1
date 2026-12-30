

function Get-KeeperDriveSpace {
    <#
    .SYNOPSIS
        Lists free and total space of every real drive on the machine.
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
        Reads every ready fixed drive. On Linux the kernel's memory and virtual filesystems are
        left out, drives under 1 GiB are left out, and a mount that repeats another mount's
        format and size with free space within 256 MiB (a bind mount) is listed once. A drive that cannot be read is
        named in Unreadable with its error, never dropped silently.
    .EXAMPLE
        Get-KeeperDriveSpace

        Returns Success and one record per drive.
    .OUTPUTS
        PSCustomObject with Success, Drive, Unreadable and Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $virtual = @('tmpfs', 'devtmpfs', 'proc', 'sysfs', 'cgroup', 'cgroup2', 'overlay', 'squashfs', 'efivarfs', 'devpts', 'securityfs', 'pstore', 'bpf', 'tracefs', 'debugfs', 'configfs', 'fusectl', 'mqueue', 'hugetlbfs', 'ramfs', 'autofs', 'binfmt_misc', 'nsfs', 'fuse.gvfsd-fuse', 'fuse.portal')
    $minimum = [long]1073741824
    $drive = [System.Collections.Generic.List[object]]::new()
    $unreadable = [System.Collections.Generic.List[string]]::new()
    $sameDriveFreeTolerance = [long]268435456
    $list = @()
    try {
        Write-Log 'Attempting DriveList' -Severity Verbose
        $list = @([System.IO.DriveInfo]::GetDrives())
        Write-Log "DriveList returned $($list.Count) mount(s)" -Severity Verbose
    }
    catch {
        Write-Log "DriveList failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return [pscustomobject]@{ Success = $false; Drive = @(); Unreadable = @(); Reason = 'DriveListFailed' }
    }
    foreach ($item in $list) {
        $name = $item.Name
        try {
            if (-not $item.IsReady -or $item.DriveType -ne [System.IO.DriveType]::Fixed) { continue }
            $format = [string]$item.DriveFormat
            if ($format -in $virtual) { continue }
            $total = [long]$item.TotalSize
            $free = [long]$item.AvailableFreeSpace
            Write-Log "Read '$name': $total byte(s), $free free" -Severity Verbose
        }
        catch {
            $unreadable.Add($name)
            Write-Log "DriveRead failed on '$name': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            continue
        }
        if ($total -lt $minimum) { continue }
        $repeat = $false
        foreach ($known in $drive) {
            if ($known.Format -eq $format -and $known.TotalBytes -eq $total -and [math]::Abs($known.FreeBytes - $free) -lt $sameDriveFreeTolerance) { $repeat = $true; break }
        }
        if ($repeat) { continue }
        $record = [pscustomobject]@{
            RecordType = 'DriveSpace'
            Mount      = $name
            Format     = $format
            TotalBytes = $total
            FreeBytes  = $free
            UsedBytes  = ($total - $free)
        }
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.DriveSpace')
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        $drive.Add($record)
    }
    Write-Log "DriveList found $($drive.Count) drive(s), $($unreadable.Count) unreadable" -Severity Verbose
    return [pscustomobject]@{ Success = ($unreadable.Count -eq 0); Drive = $drive.ToArray(); Unreadable = $unreadable.ToArray(); Reason = $(if ($unreadable.Count -gt 0) { 'DriveUnreadable' } else { $null }) }
}
