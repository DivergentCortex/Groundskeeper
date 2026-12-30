
function Read-KeeperDirectoryWorker {
    <#
    .SYNOPSIS
        Lists one folder and a few levels below it for the storage scan, inside the shared runspace pool.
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
        Walks the folder breadth first down to Levels levels and returns one record: a size and
        file count for every folder it visited, the folders it did not open yet (the frontier the
        caller queues for the next wave), the larger files, a per-extension total, and everything
        it left out with the reason: links (never followed), folders on another filesystem and
        entries it could not read. Nothing is skipped without being listed. The function calls no
        other function and never calls Write-Log, because it runs in a pool runspace that sees
        only registered functions; the caller reports what it returns.
    .PARAMETER Item
        The folder to list.
    .PARAMETER SyncHash
        The pool SyncHash. Present because the pool passes it to every worker.
    .PARAMETER Levels
        How many folder levels this call opens before it hands the rest back as frontier.
    .PARAMETER BoundaryPath
        Folders that are mount points of another filesystem; they are listed and not opened.
    .PARAMETER LargeFileBytes
        Files at least this big are returned by name so the caller can rank them.
    .PARAMETER IgnoreCase
        Compare boundary paths without case, for Windows.
    .PARAMETER NameSet
        Folder names the caller wants reported wherever they occur, matched without case.
    .PARAMETER MarkerSet
        File names that mark their folder, matched without case. A CACHEDIR.TAG is reported valid
        only when it starts with the signature of the cache directory tagging standard.
    .PARAMETER OnDisk
        Count the space files take on disk instead of their length.
    .OUTPUTS
        PSCustomObject with Root, Path, Parent, DirectBytes, DirectFiles, DirectNewest (UTC ticks of
        the newest file written directly in each folder, 0 for none), Frontier, LargeFile (Path,
        Bytes, Written ticks), Extension, Link, Boundary, Unreadable, NameHit (path and name pairs)
        and MarkerHit (folder, marker name and valid flag).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Item,

        $SyncHash,

        [int]$Levels = 4,

        [string[]]$BoundaryPath = @(),

        [long]$LargeFileBytes = 1048576,

        [bool]$IgnoreCase = $false,

        [string[]]$NameSet = @(),

        [string[]]$MarkerSet = @(),

        [bool]$OnDisk = $false
    )

    $comparer = if ($IgnoreCase) {
        [System.StringComparer]::OrdinalIgnoreCase 
    }
    else {
        [System.StringComparer]::Ordinal 
    }
    $boundary = [System.Collections.Generic.HashSet[string]]::new([string[]]@($BoundaryPath), $comparer)
    $nameLookup = [System.Collections.Generic.HashSet[string]]::new([string[]]@($NameSet), [System.StringComparer]::OrdinalIgnoreCase)
    $markerLookup = [System.Collections.Generic.HashSet[string]]::new([string[]]@($MarkerSet), [System.StringComparer]::OrdinalIgnoreCase)
    $markerLength = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($text in $MarkerSet) {
        $null = $markerLength.Add($text.Length) 
    }
    $cacheTagSignature = 'Signature: 8a477f597d28d172789f06886806bc55'
    $nameHit = [System.Collections.Generic.List[object]]::new()
    $markerHit = [System.Collections.Generic.List[object]]::new()
    $hardLink = [System.Collections.Generic.List[object]]::new()
    $lengthList = [System.Collections.Generic.List[long]]::new()
    $native = if ($OnDisk) {
        'KeeperDiskNative' -as [type] 
    }
    else {
        $null 
    }
    $meta = [long[]]::new(3)
    $reparse = [System.IO.FileAttributes]::ReparsePoint
    $paths = [System.Collections.Generic.List[string]]::new()
    $parents = [System.Collections.Generic.List[string]]::new()
    $bytesList = [System.Collections.Generic.List[long]]::new()
    $filesList = [System.Collections.Generic.List[int]]::new()
    $newestList = [System.Collections.Generic.List[long]]::new()
    $frontier = [System.Collections.Generic.List[object]]::new()
    $largeFile = [System.Collections.Generic.List[object]]::new()
    $extension = @{}
    $link = [System.Collections.Generic.List[string]]::new()
    $boundaryFound = [System.Collections.Generic.List[string]]::new()
    $unreadable = [System.Collections.Generic.List[object]]::new()
    $queue = [System.Collections.Generic.Queue[object]]::new()
    $queue.Enqueue(@($Item, '', 0))

    while ($queue.Count -gt 0) {
        $entry = $queue.Dequeue()
        $path = [string]$entry[0]
        $depth = [int]$entry[2]
        $directBytes = [long]0
        $directLength = [long]0
        $directFiles = 0
        $directNewest = [long]0
        if ($null -ne $native) {
            $directBytes += $native::Allocated($path, 0, $meta) 
        }
        # AddRange keeps what was listed before an error, so a partly readable folder still counts
        $children = [System.Collections.Generic.List[System.IO.FileSystemInfo]]::new()
        $cacheTag = [System.Collections.Generic.List[System.IO.FileSystemInfo]]::new()
        try {
            $children.AddRange([System.IO.DirectoryInfo]::new($path).EnumerateFileSystemInfos())
        }
        catch {
            $unreadable.Add([pscustomobject]@{ Path = $path; Operation = 'DirectoryList'; ExceptionType = $_.Exception.GetType().Name; Message = $_.Exception.Message })
        }
        foreach ($child in $children) {
            try {
                if ($child.Attributes -band $reparse) {
                    $link.Add($child.FullName)
                    continue
                }
                if ($child -is [System.IO.DirectoryInfo]) {
                    if ($nameLookup.Contains($child.Name)) {
                        $nameHit.Add(@($child.FullName, $child.Name))
                    }
                    if ($boundary.Contains($child.FullName)) {
                        $boundaryFound.Add($child.FullName)
                    }
                    elseif ($depth + 1 -lt $Levels) {
                        $queue.Enqueue(@($child.FullName, $path, ($depth + 1)))
                    }
                    else {
                        $frontier.Add(@($child.FullName, $path))
                    }
                    continue
                }
                $length = [long]$child.Length
                $disk = $length
                if ($null -ne $native) {
                    $disk = $native::Allocated($child.FullName, $length, $meta)
                    if ($meta[0] -gt 1) {
                        $hardLink.Add(@($paths.Count, ('{0}:{1}' -f $meta[2], $meta[1]), $disk, $length))
                    }
                }
                $directBytes += $disk
                $directLength += $length
                $directFiles++
                $written = $child.LastWriteTimeUtc.Ticks
                if ($written -gt $directNewest) {
                    $directNewest = $written
                }
                if ($markerLength.Contains($child.Name.Length) -and $markerLookup.Contains($child.Name)) {
                    if ($child.Name -eq 'CACHEDIR.TAG') {
                        $cacheTag.Add($child)
                    }
                    else {
                        $markerHit.Add(@($path, $child.Name, $true))
                    }
                }
                $key = $child.Extension.ToLowerInvariant()
                if ([string]::IsNullOrEmpty($key)) {
                    $key = '<none>'
                }
                if ($extension.ContainsKey($key)) {
                    $extension[$key][0] += $disk
                    $extension[$key][1] += 1
                }
                else {
                    $extension[$key] = [long[]]@($disk, 1)
                }
                if ($disk -ge $LargeFileBytes) {
                    $largeFile.Add([pscustomobject]@{ Path = $child.FullName; Bytes = $disk; Length = $length; Written = $written; Links = $meta[0] })
                }
            }
            catch {
                $unreadable.Add([pscustomobject]@{ Path = $child.FullName; Operation = 'EntryRead'; ExceptionType = $_.Exception.GetType().Name; Message = $_.Exception.Message })
            }
        }
        foreach ($tag in $cacheTag) {
            $valid = $false
            $stream = $null
            try {
                $stream = [System.IO.File]::OpenRead($tag.FullName)
                $head = [byte[]]::new($cacheTagSignature.Length)
                $got = $stream.Read($head, 0, $head.Length)
                $valid = ($got -eq $head.Length) -and ([System.Text.Encoding]::ASCII.GetString($head) -ceq $cacheTagSignature)
            }
            catch {
                $unreadable.Add([pscustomobject]@{ Path = $tag.FullName; Operation = 'CacheTagRead'; ExceptionType = $_.Exception.GetType().Name; Message = $_.Exception.Message })
            }
            finally {
                if ($null -ne $stream) {
                    $stream.Dispose()
                }
            }
            $markerHit.Add(@($path, $tag.Name, $valid))
        }
        $paths.Add($path)
        $parents.Add([string]$entry[1])
        $bytesList.Add($directBytes)
        $lengthList.Add($directLength)
        $filesList.Add($directFiles)
        $newestList.Add($directNewest)
    }

    if ($largeFile.Count -gt 400) {
        $largeFile = [System.Collections.Generic.List[object]]@($largeFile | Sort-Object -Property Bytes -Descending | Select-Object -First 200)
    }

    [pscustomobject]@{
        Root         = $Item
        Path         = $paths.ToArray()
        Parent       = $parents.ToArray()
        DirectBytes  = $bytesList.ToArray()
        DirectLength = $lengthList.ToArray()
        HardLink     = $hardLink.ToArray()
        DirectFiles  = $filesList.ToArray()
        DirectNewest = $newestList.ToArray()
        Frontier     = $frontier.ToArray()
        LargeFile    = $largeFile.ToArray()
        Extension    = $extension
        Link         = $link.ToArray()
        Boundary     = $boundaryFound.ToArray()
        Unreadable   = $unreadable.ToArray()
        NameHit      = $nameHit.ToArray()
        MarkerHit    = $markerHit.ToArray()
    }
}
