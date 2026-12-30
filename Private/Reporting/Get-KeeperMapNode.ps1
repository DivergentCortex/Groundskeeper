
function Get-KeeperMapNode {
    <#
    .SYNOPSIS
        Turns a directory scan model into the ordered lines of a storage tree, largest first at every level.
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
        Adapted from Dowser: Public/Get-DowserMap.ps1 (folders first, then files, one line each).
    .DESCRIPTION
        Walks the model from one root and lists, inside each folder, its sub-folders largest first,
        then its large files, then its links and the folders on other filesystems it did not enter.
        A level shows at most Top sub-folders and Top large files; the rest is folded into one
        roll-up line that carries their count and size, so nothing is dropped without a line. A
        folder on the cleanup list, and every folder above one, is always listed whatever the depth
        or the limit. Files below the large-file size are folded into one "other files" line per
        folder.
    .PARAMETER Scan
        The model returned by Get-KeeperDirectoryScan.
    .PARAMETER RootIndex
        The index in the model of the folder to list. The default is the first root.
    .PARAMETER MaxDepth
        The deepest level listed; 0 lists only the root's immediate contents.
    .PARAMETER Top
        The most sub-folders, and the most large files, listed in one folder before the roll-up line.
    .PARAMETER NameShare
        The share of the root's total size at or above which a folder is always listed by name, even
        past Top, so a large folder never hides inside a roll-up line. 0 turns it off.
    .PARAMETER TagByPath
        Folder path to the short tag shown at the end of its line.
    .EXAMPLE
        Get-KeeperMapNode -Scan $scan -MaxDepth 2

        Returns Success and the Node list for the first root of the scan.
    .OUTPUTS
        PSCustomObject with Success, Node, Reason, ExceptionType, Message, ExitCode. Each node has
        Depth, Kind (Folder, File, FolderRollup, FileRollup, LinkRollup, Link, Boundary), Name, Path, Bytes, Files, NewestTicks,
        Tag, IsLast.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [pscustomobject]$Scan,

        [int]$RootIndex = -2,

        [ValidateRange(0, 64)]
        [int]$MaxDepth = 3,

        [ValidateRange(1, 100000)]
        [int]$Top = 12,

        [ValidateRange(0.0, 1.0)]
        [double]$NameShare = 0.01,

        [hashtable]$TagByPath = @{}
    )

    $outcome = {
        param($success, $node, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Node          = @($node)
            Reason        = $reason
            ExceptionType = if ($exception) {
                $exception.Exception.GetType().Name 
            }
            else {
                $null 
            }
            Message       = if ($exception) {
                $exception.Exception.Message 
            }
            else {
                $reason 
            }
            ExitCode      = $code
        }
    }
    $ignoreCase = -not ($IsLinux -or $IsMacOS)
    $comparer = if ($ignoreCase) {
        [System.StringComparer]::OrdinalIgnoreCase 
    }
    else {
        [System.StringComparer]::Ordinal 
    }
    $trimChars = [char[]]@('/', '\')
    $count = @($Scan.FolderPath).Count
    $start = $RootIndex
    if ($start -eq -2) {
        $start = if (@($Scan.RootIndex).Count -gt 0) {
            [int]@($Scan.RootIndex)[0] 
        }
        else {
            -1 
        }
    }
    if ($count -eq 0 -or $start -lt 0 -or $start -ge $count) {
        Write-Log "MapNode found no folder at index $start in a model of $count folder(s)" -Severity Warning
        return (& $outcome $false @() 'RootNotInModel' $null (Get-WindowsErrorCode -HResult 0x80070002))
    }

    $nodes = [System.Collections.Generic.List[object]]::new()
    $indexByPath = [System.Collections.Generic.Dictionary[string, int]]::new($comparer)
    $child = [System.Collections.Generic.Dictionary[int, System.Collections.Generic.List[int]]]::new()
    $fileIn = [System.Collections.Generic.Dictionary[int, System.Collections.Generic.List[object]]]::new()
    $linkIn = [System.Collections.Generic.Dictionary[int, System.Collections.Generic.List[string]]]::new()
    $boundaryIn = [System.Collections.Generic.Dictionary[int, System.Collections.Generic.List[string]]]::new()
    $forced = [System.Collections.Generic.HashSet[int]]::new()
    $tag = [System.Collections.Generic.Dictionary[string, string]]::new($comparer)
    $folderPath = $Scan.FolderPath
    $folderParent = $Scan.FolderParent
    $totalBytes = $Scan.FolderTotalBytes
    $nameBytes = if ($NameShare -gt 0) {
        [long][math]::Ceiling([double]$totalBytes[$start] * $NameShare) 
    }
    else {
        [long]::MaxValue 
    }
    $totalFiles = $Scan.FolderTotalFiles
    $newestTicks = $Scan.FolderNewestTicks
    $ownBytes = $Scan.FolderOwnBytes
    $ownFiles = $Scan.FolderOwnFiles

    $leaf = {
        param($path)
        $trimmed = ([string]$path).TrimEnd($trimChars)
        $name = [System.IO.Path]::GetFileName($trimmed)
        if ([string]::IsNullOrEmpty($name)) {
            $trimmed 
        }
        else {
            $name 
        }
    }

    $addLevel = {
        param($index, $depth)
        $level = [System.Collections.Generic.List[object]]::new()
        $folderItem = [System.Collections.Generic.List[object]]::new()
        $kid = $null
        if ($child.TryGetValue($index, [ref]$kid)) {
            $ordered = @($kid | Sort-Object -Property @{ Expression = { $totalBytes[$_] }; Descending = $true }, @{ Expression = { $folderPath[$_] } })
            $shown = 0
            $rolledCount = 0
            $rolledBytes = [long]0
            $rolledFiles = [long]0
            foreach ($at in $ordered) {
                $isForced = $forced.Contains($at)
                $isLarge = $depth -le $MaxDepth -and [long]$totalBytes[$at] -ge $nameBytes
                if ($isForced -or $isLarge -or ($depth -le $MaxDepth -and $shown -lt $Top)) {
                    if (-not $isForced) {
                        $shown++ 
                    }
                    $tagText = $null
                    if (-not $tag.TryGetValue($folderPath[$at], [ref]$tagText)) {
                        $tagText = '' 
                    }
                    $folderItem.Add([pscustomobject]@{
                            Depth = $depth; Kind = 'Folder'; Name = (& $leaf $folderPath[$at]); Path = $folderPath[$at]
                            Bytes = [long]$totalBytes[$at]; Files = [long]$totalFiles[$at]; NewestTicks = [long]$newestTicks[$at]
                            Tag = $tagText; IsLast = $false; Index = $at
                        })
                }
                else {
                    $rolledCount++
                    $rolledBytes += $totalBytes[$at]
                    $rolledFiles += $totalFiles[$at]
                }
            }
            foreach ($item in $folderItem) {
                $level.Add($item) 
            }
            if ($rolledCount -gt 0 -and $depth -le $MaxDepth) {
                $word = if ($rolledCount -eq 1) {
                    'smaller folder' 
                }
                else {
                    'smaller folders' 
                }
                $level.Add([pscustomobject]@{
                        Depth = $depth; Kind = 'FolderRollup'; Name = "$rolledCount $word"; Path = ''
                        Bytes = $rolledBytes; Files = $rolledFiles; NewestTicks = [long]0
                        Tag = ''; IsLast = $false; Index = -1
                    })
            }
        }
        if ($depth -le $MaxDepth) {
            $listedBytes = [long]0
            $listedFiles = 0
            $big = $null
            if ($fileIn.TryGetValue($index, [ref]$big)) {
                $bigSorted = @($big | Sort-Object -Property Bytes -Descending)
                foreach ($file in ($bigSorted | Select-Object -First $Top)) {
                    $listedBytes += $file.Bytes
                    $listedFiles++
                    $level.Add([pscustomobject]@{
                            Depth = $depth; Kind = 'File'; Name = (& $leaf $file.Path); Path = $file.Path
                            Bytes = [long]$file.Bytes; Files = [long]1; NewestTicks = [long]0
                            Tag = ''; IsLast = $false; Index = -1
                        })
                }
            }
            $otherFiles = [long]$ownFiles[$index] - $listedFiles
            if ($otherFiles -gt 0) {
                $word = if ($otherFiles -eq 1) {
                    'other file' 
                }
                else {
                    'other files' 
                }
                $level.Add([pscustomobject]@{
                        Depth = $depth; Kind = 'FileRollup'; Name = "$otherFiles $word"; Path = ''
                        Bytes = [long]$ownBytes[$index] - $listedBytes; Files = $otherFiles; NewestTicks = [long]0
                        Tag = ''; IsLast = $false; Index = -1
                    })
            }
            foreach ($pair in @(@('Link', $linkIn), @('Boundary', $boundaryIn))) {
                $kindName = $pair[0]
                $store = $pair[1]
                $listed = $null
                if ($store.TryGetValue($index, [ref]$listed)) {
                    foreach ($entry in ($listed | Select-Object -First $Top)) {
                        $level.Add([pscustomobject]@{
                                Depth = $depth; Kind = $kindName; Name = (& $leaf $entry); Path = $entry
                                Bytes = $null; Files = $null; NewestTicks = [long]0
                                Tag = ''; IsLast = $false; Index = -1
                            })
                    }
                    if ($listed.Count -gt $Top) {
                        $more = $listed.Count - $Top
                        $level.Add([pscustomobject]@{
                                Depth = $depth; Kind = 'LinkRollup'; Name = "$more more $($kindName.ToLowerInvariant())(s)"; Path = ''
                                Bytes = $null; Files = $null; NewestTicks = [long]0
                                Tag = ''; IsLast = $false; Index = -1
                            })
                    }
                }
            }
        }
        if ($level.Count -gt 0) {
            $level[$level.Count - 1].IsLast = $true 
        }
        foreach ($item in $level) {
            $nodes.Add($item)
            if ($item.Kind -eq 'Folder') {
                & $addLevel $item.Index ($depth + 1) 
            }
        }
    }

    try {
        Write-Log "Attempting MapNode build for '$($folderPath[$start])' (MaxDepth=$MaxDepth, Top=$Top, $count folder(s) in the model)" -Severity Verbose
        for ($i = 0; $i -lt $count; $i++) {
            $indexByPath[$folderPath[$i]] = $i
            $parentIndex = $folderParent[$i]
            if ($parentIndex -ge 0) {
                $list = $null
                if (-not $child.TryGetValue($parentIndex, [ref]$list)) {
                    $list = [System.Collections.Generic.List[int]]::new()
                    $child[$parentIndex] = $list
                }
                $list.Add($i)
            }
        }
        $parentOf = {
            param($path)
            $trimmed = ([string]$path).TrimEnd($trimChars)
            $parent = [System.IO.Path]::GetDirectoryName($trimmed)
            $at = -1
            if (-not [string]::IsNullOrEmpty($parent) -and $indexByPath.TryGetValue($parent, [ref]$at)) {
                $at 
            }
            else {
                -1 
            }
        }
        foreach ($file in @($Scan.LargeFile)) {
            $at = & $parentOf $file.Path
            if ($at -ge 0) {
                if (-not $fileIn.ContainsKey($at)) {
                    $fileIn[$at] = [System.Collections.Generic.List[object]]::new() 
                }
                $fileIn[$at].Add($file)
            }
        }
        foreach ($entry in @($Scan.Link)) {
            $at = & $parentOf $entry
            if ($at -ge 0) {
                if (-not $linkIn.ContainsKey($at)) {
                    $linkIn[$at] = [System.Collections.Generic.List[string]]::new() 
                }
                $linkIn[$at].Add([string]$entry)
            }
        }
        foreach ($entry in @($Scan.Boundary)) {
            $at = & $parentOf $entry
            if ($at -ge 0) {
                if (-not $boundaryIn.ContainsKey($at)) {
                    $boundaryIn[$at] = [System.Collections.Generic.List[string]]::new() 
                }
                $boundaryIn[$at].Add([string]$entry)
            }
        }
        foreach ($key in $TagByPath.Keys) {
            $tag[[string]$key] = [string]$TagByPath[$key]
            $at = -1
            if ($indexByPath.TryGetValue([string]$key, [ref]$at)) {
                while ($at -ge 0 -and $at -ne $start -and $forced.Add($at)) {
                    $at = $folderParent[$at] 
                }
            }
        }
        & $addLevel $start 0
    }
    catch {
        Write-Log "MapNode build failed for '$($folderPath[$start])': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false @() 'MapNodeFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    Write-Log "MapNode listed $($nodes.Count) line(s) under '$($folderPath[$start])' from $count folder(s), $($forced.Count) folder(s) forced by the cleanup list" -Severity Verbose
    return (& $outcome $true $nodes.ToArray() '' $null 0)
}
