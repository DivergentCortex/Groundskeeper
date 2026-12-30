

function Get-KeeperDirectoryScan {
    <#
    .SYNOPSIS
        Scans one or more folder trees once on the shared runspace pool and returns the sizes of every folder in them.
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
        Adapted from Dowser: Public/Measure-DowserDiskUsage.ps1 (sizes, large files, extension totals).
    .DESCRIPTION
        Runs the trees in waves. Each wave hands a list of folders to Read-KeeperDirectoryWorker on
        the shared pool; every worker opens a few levels itself and returns the folders it did not
        open, which become the next wave. The main thread merges each wave into one model, checks
        the pool errors and chunk status after every wave, and rolls the sizes up from the leaves
        to each root. Links are never followed and, by default, folders on another filesystem are
        not entered. Every link, boundary and unreadable entry is returned, so nothing is left out
        without being listed. A failed or incomplete wave stops the scan, keeps what was read and
        reports Complete as false with the reason. Roots that do not exist are returned in
        MissingRoot; the scan fails only when none of them exists. Roots must not sit inside one
        another.
    .PARAMETER Path
        The folders to scan, each the root of its own tree.
    .PARAMETER Levels
        Folder levels each worker opens before handing the rest back to the next wave.
    .PARAMETER LargeFileBytes
        Files at least this big are kept by name for the ranked list.
    .PARAMETER StayOnFilesystem
        When true, a folder that is a mount point of another filesystem is listed and not entered.
    .PARAMETER ProgressActivity
        The title of the progress bar the pool shows for each wave.
    .PARAMETER NameSet
        Folder names to report wherever they occur (NameHit), matched without case.
    .PARAMETER MarkerSet
        File names that mark their folder (MarkerHit); a CACHEDIR.TAG counts only with a valid signature.
    .PARAMETER ExpectedBytes
        The bytes the scan is expected to find, such as the used space of the drive. When above zero the
        main thread shows one progress bar for the whole scan with the percent found and the time left;
        it stays below 100 percent until the scan ends.
    .PARAMETER OnDisk
        Sizes are the space the files really use on disk, with hard links counted once. When the native
        reader cannot load, or this is false, sizes are file lengths and DiskSizeSource says so.
    .EXAMPLE
        $scan = Get-KeeperDirectoryScan -Path $HOME

        Scans the home folder and returns the model; FolderTotalBytes[0] is the size of the root.
    .OUTPUTS
        PSCustomObject with Success, Complete, Reason, RootPath, RootIndex, MissingRoot, Seconds,
        WaveCount, DirectoryCount, TotalBytes, TotalFiles, WorkerFailureCount, the parallel Folder
        arrays (path, parent index, own and total bytes, own and total files, own and total newest
        write time in UTC ticks), LargeFile, Extension, Link, Boundary and Unreadable with counts.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path,

        [ValidateRange(1, 16)]
        [int]$Levels = 4,

        [ValidateRange(1, 9223372036854775807)]
        [long]$LargeFileBytes = 1048576,

        [bool]$StayOnFilesystem = $true,

        [ValidateNotNullOrEmpty()]
        [string]$ProgressActivity = 'Scanning folders',

        [string[]]$NameSet = @(),

        [string[]]$MarkerSet = @(),

        [bool]$OnDisk = $true,

        [ValidateRange(0, 9223372036854775807)]
        [long]$ExpectedBytes = 0
    )

    $maxWaveCount = 512
    $overallShown = $false
    $keptListCap = 5000
    $keptLargeFileCap = 500
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $reason = ''
    $complete = $false
    $ignoreCase = -not ($IsLinux -or $IsMacOS)
    $comparer = if ($ignoreCase) {
        [System.StringComparer]::OrdinalIgnoreCase 
    }
    else {
        [System.StringComparer]::Ordinal 
    }
    $root = [System.Collections.Generic.List[string]]::new()
    $missingRoot = [System.Collections.Generic.List[string]]::new()
    $boundaryPath = @()
    $diskSource = 'FileLength'
    $model = [pscustomobject]@{
        Index           = [System.Collections.Generic.Dictionary[string, int]]::new($comparer)
        ParentOf        = @{}
        FolderPath      = [System.Collections.Generic.List[string]]::new()
        FolderParent    = [System.Collections.Generic.List[int]]::new()
        OwnBytes        = [System.Collections.Generic.List[long]]::new()
        OwnLength       = [System.Collections.Generic.List[long]]::new()
        OwnFiles        = [System.Collections.Generic.List[int]]::new()
        OwnNewest       = [System.Collections.Generic.List[long]]::new()
        ScannedBytes    = [long]0
        HardSeen        = [System.Collections.Generic.HashSet[string]]::new()
        LargeFile       = [System.Collections.Generic.List[object]]::new()
        Extension       = @{}
        Link            = [System.Collections.Generic.List[string]]::new()
        LinkCount       = 0
        Boundary        = [System.Collections.Generic.List[string]]::new()
        BoundaryCount   = 0
        Unreadable      = [System.Collections.Generic.List[object]]::new()
        UnreadableCount = 0
        NameHit         = [System.Collections.Generic.List[object]]::new()
        MarkerHit       = [System.Collections.Generic.List[object]]::new()
    }
    $waveCount = 0
    $workerFailureCount = 0
    $separator = [System.IO.Path]::DirectorySeparatorChar

    foreach ($candidate in $Path) {
        try {
            Write-Log "Attempting RootResolve for '$candidate'" -Severity Verbose
            $full = [System.IO.Path]::GetFullPath($candidate)
            $trimmed = $full.TrimEnd([char[]]@('/', '\'))
            $resolved = if ($trimmed.Length -eq 0 -or $trimmed.EndsWith(':')) {
                $full 
            }
            else {
                $trimmed 
            }
            if ([System.IO.Directory]::Exists($resolved)) {
                if (-not $root.Contains($resolved)) {
                    $root.Add($resolved) 
                }
            }
            else {
                $missingRoot.Add($resolved)
                Write-Log "DirectoryScan root '$resolved' is not a folder that exists and is left out" -Severity Verbose
            }
        }
        catch {
            $missingRoot.Add([string]$candidate)
            Write-Log "RootResolve failed for '$candidate': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }
    if ($root.Count -eq 0) {
        $reason = 'RootMissing'
        Write-Log "DirectoryScan cannot start: none of $($Path.Count) root(s) is a folder that exists" -Severity Warning
    }

    if ($reason -eq '' -and $StayOnFilesystem) {
        $prefix = @($root | ForEach-Object { $_.TrimEnd([char[]]@('/', '\')) + $separator })
        $boundaryPath = @(Get-KeeperMountPoint | Where-Object {
                $mount = $_
                $mountPrefix = $mount + $separator
                @($prefix | Where-Object { $mountPrefix.StartsWith($_, [System.StringComparison]::Ordinal) }).Count -gt 0
            })
    }

    if ($reason -eq '' -and $OnDisk) {
        $native = Initialize-KeeperDiskNative
        if ($native.Success) {
            $diskSource = 'OnDisk' 
        }
    }

    if ($reason -eq '') {
        Write-Log "DirectoryScan starting on $($root.Count) root(s) ($($root[0])): $Levels level(s) per wave, stay on one filesystem $StayOnFilesystem, $($boundaryPath.Count) other-filesystem folder(s) under them" -Severity Info
        foreach ($item in $root) {
            $model.ParentOf[$item] = ''
        }
        $argument = @{ Levels = $Levels; BoundaryPath = [string[]]$boundaryPath; LargeFileBytes = $LargeFileBytes; IgnoreCase = $ignoreCase; NameSet = [string[]]$NameSet; MarkerSet = [string[]]$MarkerSet; OnDisk = ($diskSource -eq 'OnDisk') }
        $wave = @($root)
        while ($wave.Count -gt 0 -and $reason -eq '') {
            if ($waveCount -ge $maxWaveCount) {
                $reason = 'WaveLimitReached'
                Write-Log "DirectoryScan stopped after $waveCount wave(s) with $($wave.Count) folder(s) still queued, so the totals are partial" -Severity Warning
                break
            }
            $waveCount++
            try {
                Write-Log "Attempting DirectoryWave $waveCount for $($wave.Count) folder(s)" -Severity Verbose
                $records = @(Invoke-RunspacePool -InputObject $wave -WorkerName 'Read-KeeperDirectoryWorker' -Argument $argument `
                        -ProgressActivity "$ProgressActivity (wave $waveCount, $($wave.Count) folders)" -SyncHash $script:SyncHash)
                Write-Log "DirectoryWave $waveCount returned $($records.Count) read(s)" -Severity Verbose
            }
            catch {
                $reason = 'WaveFailed'
                Write-Log "DirectoryWave $waveCount failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
                break
            }

            $failures = @($script:SyncHash['InvokeRunspacePool_Errors'])
            $chunkStatus = @($script:SyncHash['InvokeRunspacePool_WorkerStatus'].Values)
            $chunksNotComplete = @($chunkStatus | Where-Object { $_ -ne 'Complete' }).Count
            if ($failures.Count -gt 0 -or $chunksNotComplete -gt 0 -or $chunkStatus.Count -eq 0 -or $records.Count -ne $wave.Count) {
                $workerFailureCount += $failures.Count
                $reason = 'WaveIncomplete'
                Write-Log "DirectoryWave $waveCount incomplete: $($failures.Count) worker failure(s), $chunksNotComplete of $($chunkStatus.Count) chunk(s) not Complete, $($records.Count) of $($wave.Count) folder reads returned. First failure: $((($failures | Select-Object -First 1) | Out-String).Trim())" -Severity Warning
                break
            }

            # a wave that is only half added would give wrong sizes, so a failure here ends the scan
            try {
                Write-Log "Adding DirectoryWave $waveCount to the model" -Severity Verbose
                $nextWave = @(Add-KeeperScanWave -Model $model -Record $records -ListCap $keptListCap -LargeFileCap $keptLargeFileCap)
                Write-Log "DirectoryWave $waveCount read $($wave.Count) folder(s), $($nextWave.Count) more queued, $($model.FolderPath.Count) folder(s) in the model" -Severity Verbose
            }
            catch {
                $reason = 'WaveFailed'
                Write-Log "DirectoryWave $waveCount could not be added: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
                break
            }
            $wave = $nextWave

            if ($ExpectedBytes -gt 0) {
                $percent = [int][math]::Min(99, [math]::Floor(100.0 * $model.ScannedBytes / $ExpectedBytes))
                $remaining = if ($percent -gt 0) { [int]($timer.Elapsed.TotalSeconds * (100 - $percent) / $percent) } else { -1 }
                $status = "$($model.FolderPath.Count) folders, $(Format-KeeperSize -DataValue $model.ScannedBytes) found of about $(Format-KeeperSize -DataValue $ExpectedBytes) in use"
                Write-Progress -Id 1 -Activity "$ProgressActivity, whole drive" -Status $status -PercentComplete $percent -SecondsRemaining $remaining
                $overallShown = $true
            }
        }
        if ($reason -eq '') {
            $complete = $true 
        }
        if ($overallShown) {
            Write-Progress -Id 1 -Activity "$ProgressActivity, whole drive" -Completed
        }
    }

    $count = $model.FolderPath.Count
    $folderParent = $model.FolderParent
    $totalBytes = $model.OwnBytes.ToArray()
    $totalLength = $model.OwnLength.ToArray()
    $totalFiles = [long[]]$model.OwnFiles.ToArray()
    $totalNewest = $model.OwnNewest.ToArray()
    for ($i = $count - 1; $i -ge 1; $i--) {
        $parentIndex = $folderParent[$i]
        if ($parentIndex -ge 0) {
            $totalBytes[$parentIndex] += $totalBytes[$i]
            $totalLength[$parentIndex] += $totalLength[$i]
            $totalFiles[$parentIndex] += $totalFiles[$i]
            if ($totalNewest[$i] -gt $totalNewest[$parentIndex]) {
                $totalNewest[$parentIndex] = $totalNewest[$i] 
            }
        }
    }
    $rootIndex = [System.Collections.Generic.List[int]]::new()
    $rootBytes = [long]0
    $rootFiles = [long]0
    foreach ($item in $root) {
        $at = -1
        if ($model.Index.TryGetValue($item, [ref]$at)) {
            $rootIndex.Add($at)
            $rootBytes += $totalBytes[$at]
            $rootFiles += $totalFiles[$at]
        }
        else {
            $rootIndex.Add(-1)
        }
    }
    $timer.Stop()
    $seconds = [math]::Round($timer.Elapsed.TotalSeconds, 2)
    if ($complete) {
        Write-Log "DirectoryScan completed on $($root.Count) root(s) ($($root[0])): $count folder(s), $rootFiles file(s), $rootBytes byte(s), $waveCount wave(s), $($model.LinkCount) link(s) not followed, $($model.BoundaryCount) other-filesystem folder(s) not entered, $($missingRoot.Count) missing root(s), $($model.UnreadableCount) unreadable, $workerFailureCount worker failure(s), $seconds s" -Severity Success
    }
    elseif ($reason -ne '') {
        Write-Log "DirectoryScan ended early with reason $reason after $seconds s: $count folder(s) kept, $workerFailureCount worker failure(s)" -Severity Warning
    }

    [pscustomobject]@{
        Success            = $complete
        Complete           = $complete
        Reason             = $reason
        RootPath           = $root.ToArray()
        RootIndex          = $rootIndex.ToArray()
        MissingRoot        = $missingRoot.ToArray()
        Seconds            = $seconds
        WaveCount          = $waveCount
        DirectoryCount     = $count
        TotalBytes         = $rootBytes
        TotalFiles         = $rootFiles
        WorkerFailureCount = $workerFailureCount
        FolderPath         = $model.FolderPath.ToArray()
        FolderParent       = $folderParent.ToArray()
        FolderOwnBytes     = $model.OwnBytes.ToArray()
        FolderOwnFiles     = $model.OwnFiles.ToArray()
        FolderOwnLength    = $model.OwnLength.ToArray()
        FolderTotalLength  = $totalLength
        DiskSizeSource     = $diskSource
        FolderTotalBytes   = $totalBytes
        FolderTotalFiles   = $totalFiles
        FolderNewestTicks  = $totalNewest
        LargeFile          = @($model.LargeFile | Sort-Object -Property Bytes -Descending | Select-Object -First $keptLargeFileCap)
        Extension          = $model.Extension
        Link               = $model.Link.ToArray()
        LinkCount          = $model.LinkCount
        Boundary           = $model.Boundary.ToArray()
        BoundaryCount      = $model.BoundaryCount
        Unreadable         = $model.Unreadable.ToArray()
        UnreadableCount    = $model.UnreadableCount
        NameHit            = $model.NameHit.ToArray()
        MarkerHit          = $model.MarkerHit.ToArray()
        Index              = $model.Index
    }
}
