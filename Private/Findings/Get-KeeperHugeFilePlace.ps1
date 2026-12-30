function Get-KeeperHugeFilePlace {
    <#
    .SYNOPSIS
        Lists the largest single files that no other place covers.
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
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan. LargeFile is ordered largest first.
    .PARAMETER Map
        The map from Get-KeeperFoundFolderMap. Each listed file is marked in it.
    .PARAMETER Limit
        The limits set by Get-KeeperFoundPlace.
    .OUTPUTS
        One place record for each file.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scan,
        [Parameter(Mandatory)][pscustomobject]$Map,
        [Parameter(Mandatory)][pscustomobject]$Limit
    )

    $taken = 0
    foreach ($file in @($Scan.LargeFile)) {
        if ($file.Bytes -lt $Limit.HugeFileBytes -or $taken -ge $Limit.HugeFileCount) {
            break
        }
        $path = [string]$file.Path
        $directory = [System.IO.Path]::GetDirectoryName($path)
        $at = -1
        if (-not $directory -or -not $Scan.Index.TryGetValue($directory, [ref]$at) -or $Map.Claimed[$at] -or $Map.Blocked[$at]) {
            continue
        }
        Add-KeeperListedSize -Map $Map -Index $at -Bytes $file.Bytes -Files 1
        $taken++
        $written = [long]$file.Written
        $measured = @{
            Bytes       = [long]$file.Bytes
            Length      = [long]$file.Length
            Files       = 1
            NewestTicks = $written
        }
        $age = if ($written -gt 0) { "$([math]::Floor(($Limit.NowTicks - $written) / [timespan]::TicksPerDay)) days ago" } else { 'at an unknown time' }
        New-KeeperFoundPlace -Id "Found:$path" -Folder $path -Kind 'Huge file' -Measured $measured -What "One file of $(Format-KeeperSize -DataValue $file.Bytes), last written $age."
    }
}
