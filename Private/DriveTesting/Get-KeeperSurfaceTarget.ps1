function Get-KeeperSurfaceTarget {
    <#
    .SYNOPSIS
        Resolves only whole, directly named disk devices for read-only scanning.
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
        Checks the disk type and obtains its reported length without opening it for writing.
    .PARAMETER Path
        Whole Linux disk node or Windows physical drive path.
    .OUTPUTS
        Success, Reason, Path and SizeBytes.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $result = [pscustomobject]@{ Success = $false; Reason = 'DiskLookupFailed'; Path = $Path; SizeBytes = $null }
    Write-Log "Resolving whole disk '$Path'" -Severity Verbose
    if ($IsLinux -and $Path -cmatch '^/dev/(sd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)$') {
        $node = Join-Path '/sys/block' $Matches[1]
        if (-not [System.IO.Directory]::Exists((Join-Path $node 'device'))) {
            $result.Reason = 'Not a physical disk'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        try {
            Write-Log "Attempting BlockDeviceLookup on '$Path'" -Severity Verbose
            $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
            Write-Log "BlockDeviceLookup completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "BlockDeviceLookup failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
        if ($item.UnixStat.ItemType -ne 'BlockDevice') {
            $result.Reason = 'Expected a block device'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        try {
            Write-Log "Attempting DiskSizeRead on '$Path'" -Severity Verbose
            $bytes = [long]([System.IO.File]::ReadAllText((Join-Path $node 'size')).Trim()) * 512
            Write-Log "DiskSizeRead completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "DiskSizeRead failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
    }
    elseif (($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') -and $Path -match '^\\\\\.\\PhysicalDrive([0-9]+)$') {
        try {
            Write-Log "Attempting PhysicalDiskLookup on '$Path'" -Severity Verbose
            $diskNumber = [int]$Matches[1]
            $disk = Get-Disk -Number $diskNumber -ErrorAction Stop
            Write-Log "PhysicalDiskLookup completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "PhysicalDiskLookup failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            if (-not (Test-KeeperAccessDenied -ErrorRecord $_)) {
                return $result
            }
            $retry = Invoke-KeeperWindowsDiskRead -Operation DiskLookup -Number $diskNumber
            if (-not $retry.Success) {
                $result.Reason = $retry.Reason
                Write-Log $retry.Message -Severity Warning -WriteBackToHost $true
                return $result
            }
            $disk = $retry.Data
        }
        if ($disk.IsOffline -or $disk.BusType -in 'Virtual', 'File Backed Virtual', 'Spaces') {
            $result.Reason = 'Expected an online physical disk'
            Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
            return $result
        }
        $bytes = [long]$disk.Size
    }
    else {
        $result.Reason = 'Specify a whole disk such as /dev/sdb or \\.\PhysicalDrive2'
        Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
        return $result
    }
    if ($bytes -le 0) {
        $result.Reason = 'Unknown disk size'
        Write-Log "Rejected '$Path': $($result.Reason)" -Severity Warning
        return $result
    }
    $result.SizeBytes = $bytes
    $result.Success = $true
    $result.Reason = $null
    Write-Log "Resolved disk '$Path', bytes=$bytes" -Severity Verbose
    return $result
}
