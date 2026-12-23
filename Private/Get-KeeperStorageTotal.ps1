function Get-KeeperStorageTotal {
    <#
    .SYNOPSIS
        Builds the two group total rows (Investigate, Safe to clean) for a list of storage findings.
    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    .DESCRIPTION
        One row per group with the place count, the size in raw bytes, and the bytes that are
        ready to clean (a place counts as ready only when CanClean is true).
    .PARAMETER Finding
        Records from Get-KeeperStorageFinding.
    .EXAMPLE
        Get-KeeperStorageTotal -Finding $found.Finding

        Returns the Investigate row and the Safe to clean row.
    .OUTPUTS
        PSCustomObject rows with RecordType StorageTotal.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]]$Finding = @()
    )

    foreach ($group in 'Investigate', 'Safe to clean') {
        $member = @($Finding | Where-Object { $_.Group -eq $group })
        $ready = [long]0
        $size = [long]0
        foreach ($item in $member) {
            $size += $item.SizeBytes
            if ($item.CanClean) { $ready += $item.SizeBytes }
        }
        $total = [pscustomobject]@{
            RecordType = 'StorageTotal'
            Group      = $group
            PlaceCount = $member.Count
            SizeBytes  = $size
            ReadyBytes = $ready
        }
        $total.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageTotal')
        $total.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        $total
    }
}
