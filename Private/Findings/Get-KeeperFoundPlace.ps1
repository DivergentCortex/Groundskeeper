


function Get-KeeperFoundPlace {
    <#
    .SYNOPSIS
        Names the large, old, backup-like, log and copy folders and the huge files a scan measured, so nothing big goes unnamed.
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
        Reads the folder sizes of one scan and lists, always as Investigate, every folder that is
        large (a share of the drive's used space), old and big, named like a backup or snapshot,
        a big log folder or a copy, and every single file over the huge-file limit. Limits come
        from the catalog Review settings. A folder is left out when the places listed inside it
        already hold ContainerShare of its size, so a container and its contents are never both
        shown; a folder that is listed shows only the part the places inside it do not hold. Drive
        roots, the home folder, folders that hold the home folder and anything inside an already
        claimed place are never listed.
    .PARAMETER Catalog
        The result of Read-KeeperCatalog.
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan.
    .PARAMETER ClaimedFolder
        Folders of places that already exist; they and everything inside them are left to those places.
    .PARAMETER UsedBytes
        The used space of the scanned drives. The scan total is used when this is zero.
    .EXAMPLE
        Get-KeeperFoundPlace -Catalog $catalog -Scan $scan -ClaimedFolder $claimed -UsedBytes $used

        Returns the places the size and name checks found in the scan.
    .OUTPUTS
        PSCustomObject with Id, Name, Group, Mode, Kind, What, IfGone, Volatility, Cleaner, Source,
        Folder and Measured (Bytes, Length, Files, NewestTicks, or null to use the scan sizes).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Catalog,

        [Parameter(Mandatory = $true)]
        [pscustomobject]$Scan,

        [string[]]$ClaimedFolder = @(),

        [long]$UsedBytes = 0
    )

    $found = [System.Collections.Generic.List[object]]::new()
    try {
        $count = @($Scan.FolderPath).Count
        if ($count -eq 0) {
            return @() 
        }
        $separator = [System.IO.Path]::DirectorySeparatorChar
        $trim = [char[]]@('/', '\')
        $review = $Catalog.Review
        $folderPath = $Scan.FolderPath
        $folderParent = $Scan.FolderParent
        $totalBytes = $Scan.FolderTotalBytes
        $totalLength = $Scan.FolderTotalLength
        $totalFiles = $Scan.FolderTotalFiles
        $totalNewest = $Scan.FolderNewestTicks
        $homeFull = [System.IO.Path]::GetFullPath($HOME).TrimEnd($trim)
        $nowTicks = [datetime]::UtcNow.Ticks
        $dayTicks = [System.TimeSpan]::TicksPerDay
        $usedBase = if ($UsedBytes -gt 0) {
            $UsedBytes 
        }
        else {
            [long]$Scan.TotalBytes 
        }
        $largeBytes = [long][math]::Max([double]$review['ShareMinimumBytes'], [math]::Floor($usedBase * [double]$review['ShareOfDriveUsedPercent'] / 100))
        $staleBytes = [long]$review['StaleMinimumBytes']
        $staleDays = [int]$review['StaleDays']
        $backupBytes = [long]$review['BackupMinimumBytes']
        $backupDays = [int]$review['BackupMinimumAgeDays']
        $logBytes = [long]$review['LogFolderBytes']
        $copyBytes = [long]$review['CopyMinimumBytes']
        $hugeBytes = [long]$review['HugeFileBytes']
        $containerShare = [double]$review['ContainerShare']
        $largestCount = [int]$review['LargestFileCount']
        $manyFiles = [long]$review['ManySmallFilesCount']
        $smallAverage = [long]$review['SmallFileAverageBytes']
        $floor = [long]($largeBytes, $staleBytes, $backupBytes, $logBytes, $copyBytes | Measure-Object -Minimum).Minimum
        $backupName = '(^|[^a-z])(backups?|bak|preflight|snapshots?|archives?|dumps?|old)([^a-z]|$)'
        $copyName = '(\bcopy\b|\(\d+\)$)'

        $isClaimed = [bool[]]::new($count)
        foreach ($folder in $ClaimedFolder) {
            $at = -1
            if ($Scan.Index.TryGetValue($folder, [ref]$at)) {
                $isClaimed[$at] = $true 
            }
        }
        $listed = [long[]]::new($count)
        $listedFiles = [long[]]::new($count)
        $blocked = [bool[]]::new($count)
        $candidate = [System.Collections.Generic.List[int]]::new()
        for ($i = 0; $i -lt $count; $i++) {
            $up = $folderParent[$i]
            if ($up -lt 0) {
                continue 
            }
            $blocked[$i] = $blocked[$up] -or $isClaimed[$up]
            if ($blocked[$i]) {
                continue 
            }
            if ($isClaimed[$i]) {
                $walk = $up
                $amount = [long]$totalBytes[$i]
                $fileAmount = [long]$totalFiles[$i]
                while ($walk -ge 0) {
                    $listed[$walk] += $amount; $listedFiles[$walk] += $fileAmount; $walk = $folderParent[$walk] 
                }
                continue
            }
            if ($totalBytes[$i] -ge $floor -or ($manyFiles -gt 0 -and $totalFiles[$i] -ge $manyFiles)) {
                $candidate.Add($i) 
            }
        }

        $size = { param($bytes) Format-KeeperSize -DataValue $bytes }
        $ageText = { param($ticks) if ($ticks -gt 0) {
                "$([int][math]::Floor(($nowTicks - $ticks) / $dayTicks)) days ago" 
            }
            else {
                'at an unknown time' 
            } }
        $make = {
            param($id, $name, $kind, $what, $folder, $measured)
            [pscustomobject]@{
                Id         = $id
                Name       = $name
                Group      = 'Investigate'
                Mode       = 'None'
                Kind       = $kind
                What       = $what
                IfGone     = ''
                Volatility = ''
                Cleaner    = ''
                Source     = ''
                Folder     = @($folder)
                Measured   = $measured
            }
        }
        $shortName = {
            param($full)
            $leaf = [System.IO.Path]::GetFileName($full.TrimEnd($trim))
            $above = [System.IO.Path]::GetFileName(([System.IO.Path]::GetDirectoryName($full.TrimEnd($trim))).TrimEnd($trim))
            if ([string]::IsNullOrEmpty($above)) {
                $leaf 
            }
            else {
                "$above/$leaf" 
            }
        }

        $fileTaken = 0
        foreach ($file in @($Scan.LargeFile)) {
            if ($file.Bytes -lt $hugeBytes -or $fileTaken -ge $largestCount) {
                break 
            }
            $directory = [System.IO.Path]::GetDirectoryName([string]$file.Path)
            $at = -1
            if (-not $directory -or -not $Scan.Index.TryGetValue($directory, [ref]$at)) {
                continue 
            }
            if ($isClaimed[$at] -or $blocked[$at]) {
                continue 
            }
            $listed[$at] += [long]$file.Bytes
            $listedFiles[$at] += 1
            $walk = $folderParent[$at]
            while ($walk -ge 0) {
                $listed[$walk] += [long]$file.Bytes; $listedFiles[$walk] += 1; $walk = $folderParent[$walk] 
            }
            $fileLength = if ($file.PSObject.Properties['Length']) {
                [long]$file.Length 
            }
            else {
                [long]$file.Bytes 
            }
            $measured = @{ Bytes = [long]$file.Bytes; Length = $fileLength; Files = 1; NewestTicks = [long]$file.Written }
            $what = "One file of $(& $size $file.Bytes), last written $(& $ageText ([long]$file.Written))."
            $found.Add((& $make "Found:$($file.Path)" (& $shortName ([string]$file.Path)) 'Huge file' $what ([string]$file.Path) $measured))
            $fileTaken++
        }

        for ($c = $candidate.Count - 1; $c -ge 0; $c--) {
            $i = $candidate[$c]
            $bytes = [long]$totalBytes[$i]
            $full = [string]$folderPath[$i]
            $leaf = [System.IO.Path]::GetFileName($full.TrimEnd($trim)).ToLowerInvariant()
            $newest = [long]$totalNewest[$i]
            $age = if ($newest -gt 0) {
                [int][math]::Floor(($nowTicks - $newest) / $dayTicks) 
            }
            else {
                -1 
            }
            $reason = [System.Collections.Generic.List[string]]::new()
            $kind = $null
            if ($bytes -ge $backupBytes -and $age -ge $backupDays -and $leaf -match $backupName) {
                $reason.Add("The name looks like a backup or snapshot and nothing in it changed for $age days.")
                $kind = 'Backup or snapshot'
            }
            if ($bytes -ge $logBytes -and $leaf -match '^(logs?|logging)$') {
                $reason.Add('A log folder this big usually means a program is writing without a limit.')
                if (-not $kind) {
                    $kind = 'Log folder' 
                }
            }
            if ($bytes -ge $copyBytes -and $leaf -match $copyName) {
                $reason.Add('The name says copy, so it may repeat data held elsewhere.')
                if (-not $kind) {
                    $kind = 'Copy' 
                }
            }
            if ($bytes -ge $staleBytes -and $age -ge $staleDays -and $kind -ne 'Backup or snapshot') {
                $reason.Add("Nothing in it changed for $age days.")
                if (-not $kind) {
                    $kind = 'Old data' 
                }
            }
            if ($bytes -ge $largeBytes) {
                $percent = [math]::Round(100.0 * $bytes / [math]::Max([long]1, $usedBase), 1)
                $reason.Add("It holds $percent% of the used space.")
                if (-not $kind) {
                    $kind = 'Large folder' 
                }
            }
            $ownFiles = [long]$totalFiles[$i] - $listedFiles[$i]
            $manySmall = $false
            if ($manyFiles -gt 0 -and $ownFiles -ge $manyFiles -and (($bytes - $listed[$i]) / $ownFiles) -lt $smallAverage) {
                $manySmall = $true
                $reason.Add("It holds $ownFiles files averaging $(& $size ([long][math]::Floor(($bytes - $listed[$i]) / $ownFiles))), which is slow to scan, copy and back up.")
                if (-not $kind) {
                    $kind = 'Many small files' 
                }
            }
            if ($reason.Count -eq 0) {
                continue 
            }
            if ($homeFull.Equals($full.TrimEnd($trim), [System.StringComparison]::OrdinalIgnoreCase) -or ($homeFull + $separator).StartsWith($full.TrimEnd($trim) + $separator, [System.StringComparison]::OrdinalIgnoreCase)) {
                continue 
            }
            $below = $listed[$i]
            if ($below -gt 0 -and $below -ge ($bytes * $containerShare) -and -not $manySmall) {
                continue 
            }
            $own = $bytes - $below
            $measured = $null
            $sizeText = & $size $bytes
            if ($below -gt 0) {
                $ownLength = [long][math]::Round([double]$totalLength[$i] * ([double]$own / [double]$bytes))
                $measured = @{ Bytes = $own; Length = $ownLength; Files = $ownFiles; NewestTicks = $newest }
                $sizeText = "$(& $size $own) not counting the places listed on their own"
            }
            $prefix = "$full$separator"
            $topFile = @($Scan.LargeFile | Where-Object { ([string]$_.Path).StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 3 | ForEach-Object { "$([System.IO.Path]::GetFileName([string]$_.Path)) ($(& $size $_.Bytes))" })
            $what = "$sizeText. $($reason -join ' ')"
            if ($topFile.Count -gt 0) {
                $what = "$what Largest files: $($topFile -join ', ')." 
            }
            $found.Add((& $make "Found:$full" (& $shortName $full) $kind $what $full $measured))
            $walk = $folderParent[$i]
            while ($walk -ge 0) {
                $listed[$walk] += $own; $listedFiles[$walk] += $ownFiles; $walk = $folderParent[$walk] 
            }
        }
        $kindOf = @{
            '.iso' = 'disk image'; '.img' = 'disk image'; '.vhd' = 'disk image'; '.vhdx' = 'disk image'; '.vmdk' = 'disk image'; '.qcow2' = 'disk image'; '.vdi' = 'disk image'
            '.zip' = 'archive'; '.7z' = 'archive'; '.rar' = 'archive'; '.tar' = 'archive'; '.gz' = 'archive'; '.tgz' = 'archive'; '.bz2' = 'archive'; '.xz' = 'archive'; '.zst' = 'archive'
            '.mp4' = 'video'; '.mkv' = 'video'; '.mov' = 'video'; '.avi' = 'video'; '.wmv' = 'video'
            '.sql' = 'database dump'; '.dump' = 'database dump'; '.bak' = 'database dump'; '.db' = 'database'; '.sqlite' = 'database'; '.mdf' = 'database'
        }
        $oldFloor = [long]$review['LargeFileListBytes']
        $oldGroup = @{}
        foreach ($file in @($Scan.LargeFile)) {
            $written = [long]$file.Written
            if ($oldFloor -le 0 -or $file.Bytes -lt $oldFloor -or $written -le 0 -or ($nowTicks - $written) -lt ($staleDays * $dayTicks)) {
                continue 
            }
            $name = [string]$file.Path
            $directory = [System.IO.Path]::GetDirectoryName($name)
            $at = -1
            if (-not $directory -or -not $Scan.Index.TryGetValue($directory, [ref]$at) -or $isClaimed[$at] -or $blocked[$at]) {
                continue 
            }
            $under = $false
            foreach ($place in $found) {
                foreach ($listedPath in $place.Folder) {
                    if ($name.Equals($listedPath, [System.StringComparison]::OrdinalIgnoreCase) -or $name.StartsWith("$listedPath$separator", [System.StringComparison]::OrdinalIgnoreCase)) {
                        $under = $true; break 
                    }
                }
                if ($under) {
                    break 
                }
            }
            if ($under) {
                continue 
            }
            $extension = [System.IO.Path]::GetExtension($name).ToLowerInvariant()
            $label = if ($kindOf.ContainsKey($extension)) {
                $kindOf[$extension] 
            }
            elseif ($extension) {
                $extension 
            }
            else {
                'extensionless' 
            }
            if (-not $oldGroup.ContainsKey($label)) {
                $oldGroup[$label] = @{ Bytes = [long]0; Length = [long]0; Files = [long]0; Newest = [long]0; Path = [System.Collections.Generic.List[string]]::new() } 
            }
            $group = $oldGroup[$label]
            $group.Bytes += [long]$file.Bytes
            $group.Length += if ($file.PSObject.Properties['Length']) {
                [long]$file.Length 
            }
            else {
                [long]$file.Bytes 
            }
            $group.Files += 1
            if ($written -gt $group.Newest) {
                $group.Newest = $written 
            }
            $group.Path.Add($name)
        }
        foreach ($label in @($oldGroup.Keys | Sort-Object { $oldGroup[$_].Bytes } -Descending)) {
            $group = $oldGroup[$label]
            $measured = @{ Bytes = $group.Bytes; Length = $group.Length; Files = $group.Files; NewestTicks = $group.Newest }
            $what = "$($group.Files) large $label file(s) totalling $(& $size $group.Bytes); the newest was written $(& $ageText $group.Newest)."
            $found.Add((& $make "OldFiles:$label" "Old $label files" 'Old large files' $what $group.Path.ToArray() $measured))
        }
        Write-Log "FoundPlace listed $($found.Count) place(s) from $($candidate.Count) candidate folder(s), $fileTaken huge file(s), large folder limit $largeBytes byte(s)" -Severity Verbose
    }
    catch {
        Write-Log "FoundPlace stopped after $($found.Count) place(s), so the list is incomplete: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    return $found.ToArray()
}
