function Add-KeeperScanWave {
    <#
    .SYNOPSIS
        Adds the folders one scan wave read to the scan model and returns the folders still to read.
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
        A file with several hard links is counted once. A folder returned twice, or without a
        known parent, is counted as unreadable so the totals never hide it.
    .PARAMETER Model
        The scan model from Get-KeeperDirectoryScan. It is changed in place.
    .PARAMETER Record
        The records Read-KeeperDirectoryWorker returned for the wave.
    .PARAMETER ListCap
        The most links, boundaries and unreadable entries kept by name. All of them are counted.
    .PARAMETER LargeFileCap
        The most large files kept.
    .OUTPUTS
        System.String. The folders of the next wave.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Model,
        [Parameter(Mandatory)][object[]]$Record,
        [Parameter(Mandatory)][int]$ListCap,
        [Parameter(Mandatory)][int]$LargeFileCap
    )

    # locals keep the loop over every folder fast
    $index = $Model.Index
    $folderPath = $Model.FolderPath
    $folderParent = $Model.FolderParent
    $ownBytes = $Model.OwnBytes
    $ownLength = $Model.OwnLength
    $ownFiles = $Model.OwnFiles
    $ownNewest = $Model.OwnNewest
    $extension = $Model.Extension
    $scanned = [long]0

    $addUnreadable = {
        param($entry)
        $Model.UnreadableCount++
        if ($Model.Unreadable.Count -lt $ListCap) {
            $Model.Unreadable.Add($entry)
        }
    }

    foreach ($read in $Record) {
        $globalAt = [int[]]::new(@($read.Path).Count)
        $position = -1
        foreach ($path in $read.Path) {
            $position++
            $globalAt[$position] = -1
            $parentPath = if ($position -eq 0) { [string]$Model.ParentOf[[string]$read.Root] } else { [string]$read.Parent[$position] }
            $parentIndex = -1
            if ($parentPath -ne '' -and -not $index.TryGetValue($parentPath, [ref]$parentIndex)) {
                $parentIndex = -1
                & $addUnreadable ([pscustomobject]@{ Path = $path; Operation = 'ParentMissing'; ExceptionType = ''; Message = "parent '$parentPath' was not in the model" })
            }
            if ($index.ContainsKey($path)) {
                & $addUnreadable ([pscustomobject]@{ Path = $path; Operation = 'DuplicatePath'; ExceptionType = ''; Message = 'the same folder was returned twice and was counted once' })
                continue
            }
            $index[$path] = $folderPath.Count
            $globalAt[$position] = $folderPath.Count
            $folderPath.Add([string]$path)
            $folderParent.Add($parentIndex)
            $ownBytes.Add([long]$read.DirectBytes[$position])
            $ownLength.Add([long]$read.DirectLength[$position])
            $ownFiles.Add([int]$read.DirectFiles[$position])
            $ownNewest.Add([long]$read.DirectNewest[$position])
            $scanned += [long]$read.DirectBytes[$position]
        }
        foreach ($linked in $read.HardLink) {
            $at = $globalAt[[int]$linked[0]]
            if (-not $Model.HardSeen.Add([string]$linked[1]) -and $at -ge 0) {
                $ownBytes[$at] -= [long]$linked[2]
                $ownLength[$at] -= [long]$linked[3]
            }
        }
        foreach ($key in $read.Extension.Keys) {
            if (-not $extension.ContainsKey($key)) {
                $extension[$key] = [long[]]::new(2)
            }
            $extension[$key][0] += $read.Extension[$key][0]
            $extension[$key][1] += $read.Extension[$key][1]
        }
        foreach ($file in $read.LargeFile) {
            $Model.LargeFile.Add($file)
        }
        if ($Model.LargeFile.Count -gt ($LargeFileCap * 2)) {
            $Model.LargeFile = [System.Collections.Generic.List[object]]@($Model.LargeFile | Sort-Object -Property Bytes -Descending | Select-Object -First $LargeFileCap)
        }
        foreach ($path in $read.Link) {
            $Model.LinkCount++
            if ($Model.Link.Count -lt $ListCap) {
                $Model.Link.Add([string]$path)
            }
        }
        foreach ($path in $read.Boundary) {
            $Model.BoundaryCount++
            if ($Model.Boundary.Count -lt $ListCap) {
                $Model.Boundary.Add([string]$path)
            }
        }
        foreach ($entry in $read.Unreadable) {
            & $addUnreadable $entry
        }
        foreach ($hit in $read.NameHit) {
            $Model.NameHit.Add($hit)
        }
        foreach ($hit in $read.MarkerHit) {
            $Model.MarkerHit.Add($hit)
        }
        foreach ($pair in $read.Frontier) {
            $Model.ParentOf[[string]$pair[0]] = [string]$pair[1]
            [string]$pair[0]
        }
    }
    $Model.ScannedBytes += $scanned
}
