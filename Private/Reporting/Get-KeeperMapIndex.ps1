function Get-KeeperMapIndex {
    <#
    .SYNOPSIS
        Groups the folders, large files, links and mount points of a scan by the folder that holds them.
    .DESCRIPTION
        Indexes scan records by parent path so tree rendering can look up each folder's children.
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
        The model returned by Get-KeeperDirectoryScan.
    .PARAMETER Comparer
        String comparer for paths on this system.
    .OUTPUTS
        ByPath (path to folder index), and Child, File, Link and Boundary by folder index.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scan,
        [Parameter(Mandatory)][System.StringComparer]$Comparer
    )

    $byPath = [System.Collections.Generic.Dictionary[string, int]]::new($Comparer)
    $child = [System.Collections.Generic.Dictionary[int, System.Collections.Generic.List[int]]]::new()
    $count = @($Scan.FolderPath).Count
    Write-Log "Indexing $count scanned folder paths" -Severity Verbose
    for ($i = 0; $i -lt $count; $i++) {
        $byPath[$Scan.FolderPath[$i]] = $i
        $parent = $Scan.FolderParent[$i]
        if ($parent -lt 0) {
            continue
        }
        if (-not $child.ContainsKey($parent)) {
            $child[$parent] = [System.Collections.Generic.List[int]]::new()
        }
        $child[$parent].Add($i)
    }

    $trim = [char[]]@('/', '\')
    $groupByFolder = {
        param($entries, $pathOf)
        $group = [System.Collections.Generic.Dictionary[int, System.Collections.Generic.List[object]]]::new()
        foreach ($entry in $entries) {
            $folder = [System.IO.Path]::GetDirectoryName(([string](& $pathOf $entry)).TrimEnd($trim))
            $at = -1
            if (-not $folder -or -not $byPath.TryGetValue($folder, [ref]$at)) {
                continue
            }
            if (-not $group.ContainsKey($at)) {
                $group[$at] = [System.Collections.Generic.List[object]]::new()
            }
            $group[$at].Add($entry)
        }
        # the comma keeps an empty dictionary from unrolling to nothing
        , $group
    }
    [pscustomobject]@{
        ByPath   = $byPath
        Child    = $child
        File     = & $groupByFolder @($Scan.LargeFile) { param($file) $file.Path }
        Link     = & $groupByFolder @($Scan.Link) { param($path) $path }
        Boundary = & $groupByFolder @($Scan.Boundary) { param($path) $path }
    }
}
