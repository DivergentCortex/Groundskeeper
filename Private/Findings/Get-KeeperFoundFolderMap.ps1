function Get-KeeperFoundFolderMap {
    <#
    .SYNOPSIS
        Marks the folders other places already cover and picks the ones worth a closer look.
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
        A claimed folder and everything inside it belongs to the place that claimed it. Its size
        is marked as listed in every folder above it. Drive roots are never candidates.
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan.
    .PARAMETER ClaimedFolder
        Folders of places that already exist.
    .PARAMETER MinimumBytes
        A folder this big is a candidate.
    .PARAMETER MinimumFiles
        A folder with this many files is a candidate. Zero turns this off.
    .OUTPUTS
        Parent, Claimed, Blocked, ListedBytes and ListedFiles by folder index, and Candidate.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scan,
        [string[]]$ClaimedFolder = @(),
        [Parameter(Mandatory)][long]$MinimumBytes,
        [long]$MinimumFiles = 0
    )

    $parent = $Scan.FolderParent
    $totalBytes = $Scan.FolderTotalBytes
    $totalFiles = $Scan.FolderTotalFiles
    $count = @($Scan.FolderPath).Count
    $claimed = [bool[]]::new($count)
    $blocked = [bool[]]::new($count)
    $candidate = [System.Collections.Generic.List[int]]::new()
    $map = [pscustomobject]@{
        Parent      = $parent
        Claimed     = $claimed
        Blocked     = $blocked
        ListedBytes = [long[]]::new($count)
        ListedFiles = [long[]]::new($count)
        Candidate   = $candidate
    }
    foreach ($folder in $ClaimedFolder) {
        $at = -1
        if ($Scan.Index.TryGetValue($folder, [ref]$at)) {
            $claimed[$at] = $true
        }
    }
    # a parent always comes before its folders in the scan
    for ($i = 0; $i -lt $count; $i++) {
        $up = $parent[$i]
        if ($up -lt 0) {
            continue
        }
        $blocked[$i] = $blocked[$up] -or $claimed[$up]
        if ($blocked[$i]) {
            continue
        }
        if ($claimed[$i]) {
            Add-KeeperListedSize -Map $map -Index $up -Bytes $totalBytes[$i] -Files $totalFiles[$i]
            continue
        }
        if ($totalBytes[$i] -ge $MinimumBytes -or ($MinimumFiles -gt 0 -and $totalFiles[$i] -ge $MinimumFiles)) {
            $candidate.Add($i)
        }
    }
    return $map
}
