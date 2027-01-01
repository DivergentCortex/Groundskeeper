

function Get-KeeperStorageFinding {
    <#
    .SYNOPSIS
        Finds the places on this machine that hold cleanable or reviewable storage, measures each one and judges which are safe to clean.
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
        Reads the catalog, turns its items, tool rules and child rules into folders that exist on
        this machine, then scans every local fixed drive in one pass on the shared pool with the
        folder names and marker files of the name and marker rules. What the scan finds becomes
        places too, and every place is measured from that one scan. Each removable entry is then
        checked against the running processes; an entry a process holds a file in is In use, and
        when the process list cannot be read the entry is Not checked, so it is never offered for
        removal. Without ItemId or Path, only a catalog item or tool rule that is Safe to clean can
        be Ready; a place the scan found is shown as Found, and Investigate entries are only
        measured. Anything named by ItemId or Path was chosen by the user, so it can be Ready
        whatever group it is in. Empty folders are left out unless they were named by path.
        The records come largest first inside each group, Investigate before Safe to clean.
    .PARAMETER CatalogPath
        The catalog file.
    .PARAMETER ItemId
        Limits the result to these catalog ids and measures only those folders.
    .PARAMETER Path
        Full paths of files or folders the user named. Only these are measured and the catalog is
        not read.
    .PARAMETER Quiet
        Keeps the step lines off the screen, for a repeated check of the same place.
    .PARAMETER CatalogOnly
        Measures only the folders the catalog names and scans nothing else.
    .PARAMETER ScanRoot
        The folders to scan instead of every local fixed drive. A catalog folder outside them is
        measured as well.
    .EXAMPLE
        Get-KeeperStorageFinding

        Returns Success and the findings for this machine.
    .OUTPUTS
        PSCustomObject with Success, Finding, Rejected, Reason, UsedBytes (the used space of the scanned drives), ScanSeconds, Scan, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [string[]]$ItemId = @(),

        [switch]$CatalogOnly,

        [string[]]$ScanRoot = @(),

        [string[]]$Path = @(),

        [switch]$Quiet
    )

    $outcome = {
        param($success, $finding, $rejected, $reason, $seconds, $exceptionType, $message, $code, $scan, $used)
        [pscustomobject]@{
            UsedBytes     = [long]$used
            Success       = $success
            Finding       = @($finding)
            Rejected      = @($rejected)
            Reason        = $reason
            ScanSeconds   = $seconds
            Scan          = $scan
            ExceptionType = $exceptionType
            Message       = $message
            ExitCode      = $code
        }
    }
    $separator = [System.IO.Path]::DirectorySeparatorChar
    $comparison = if ($IsLinux -or $IsMacOS) {
        [System.StringComparison]::Ordinal 
    }
    else {
        [System.StringComparison]::OrdinalIgnoreCase 
    }
    $groupText = @{ Safe = 'Safe to clean'; Investigate = 'Investigate'; Chosen = 'Chosen' }
    $byPath = @($Path).Count -gt 0
    $byName = $byPath -or @($ItemId).Count -gt 0
    $platform = if ($IsLinux) {
        'Linux' 
    }
    elseif ($IsWindows) {
        'Windows' 
    }
    else {
        'Other' 
    }
    # a Pester run never scans the real drives unless it names the folders to scan
    $testRun = (Test-KeeperTestBoundary -Path $HOME).UnderTest -and @($ScanRoot).Count -eq 0
    $catalogOnlyRun = $CatalogOnly.IsPresent -or $byName -or $testRun
    $underRoot = {
        param($folder, $rootList)
        foreach ($candidate in $rootList) {
            $trimmed = $candidate.TrimEnd([char[]]@('/', '\'))
            if ($folder.Equals($trimmed, $comparison) -or $folder.StartsWith($trimmed + $separator, $comparison)) {
                return $true 
            }
        }
        return $false
    }

    $source = if ($byPath) { "the named path(s) '$($Path -join "', '")'" } else { "'$CatalogPath'" }
    Write-Log "StorageFinding starting from $source for $platform, $(if ($catalogOnlyRun) { 'these places only' } else { 'every local drive' })" -Severity Info
    $catalog = if ($byPath) {
        # a named path becomes a catalog entry of its own, so it gets every check a listed place gets
        $entry = foreach ($full in @($Path | Sort-Object -Property Length)) {
            @{ Id = "Named:$full"; Name = @($full -split '[\\/]' | Where-Object { $_ } | Select-Object -Last 2) -join '/'; Group = 'Chosen'; Mode = 'Contents'; Platform = 'Any'; Kind = 'Named path'; What = $full; Path = @($full) }
        }
        [pscustomobject]@{ Success = $true; Reason = $null; Rejected = @(); Item = @($entry); ToolRule = @(); ChildRule = @() }
    }
    else {
        Read-KeeperCatalog -CatalogPath $CatalogPath
    }
    if (-not $catalog.Success -and $catalog.Reason -ne 'EntryRejected') {
        return (& $outcome $false @() @() $catalog.Reason 0 $catalog.ExceptionType $catalog.Message $catalog.ExitCode $null)
    }
    $rejected = @($catalog.Rejected)
    $rejectedReason = if ($rejected.Count -gt 0) {
        'EntryRejected' 
    }
    else {
        $null 
    }
    $rejectedCode = if ($rejected.Count -gt 0) {
        Get-WindowsErrorCode -HResult 0x8007000D 
    }
    else {
        0 
    }

    $place = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @(Get-KeeperCatalogPlace -Catalog $catalog -ItemId $ItemId -Platform $platform)) {
        $item | Add-Member -NotePropertyName Origin -NotePropertyValue 'Catalog'
        # the scan measures folders, so a single named file is measured here
        if ($byPath -and [System.IO.File]::Exists($item.Folder[0])) {
            $file = [System.IO.FileInfo]::new($item.Folder[0])
            $onDisk = if ((Initialize-KeeperDiskNative).Success) { [KeeperDiskNative]::Allocated($file.FullName, $file.Length, [long[]]::new(3)) } else { $file.Length }
            $item | Add-Member -NotePropertyName Measured -NotePropertyValue @{ Bytes = $onDisk; Length = $file.Length; Files = 1; NewestTicks = $file.LastWriteTimeUtc.Ticks }
        }
        $place.Add($item)
    }
    if ($place.Count -eq 0 -and $catalogOnlyRun) {
        Write-Log "StorageFinding completed: none of the places asked for exist on this machine, $($rejected.Count) entry(ies) rejected" -Severity Success
        return (& $outcome ($rejected.Count -eq 0) @() $rejected $rejectedReason 0 $null $rejectedReason $rejectedCode $null)
    }

    $root = [System.Collections.Generic.List[string]]::new()
    $nameSet = @()
    $markerSet = @()
    $activity = 'Measuring known cleanup places'
    $usedBytes = [long]0
    $scanOption = @{}
    if ($catalogOnlyRun) {
        foreach ($item in $place) {
            foreach ($folder in $item.Folder) {
                $covered = $byPath -and ($item.PSObject.Properties['Measured'] -or (& $underRoot $folder $root))
                if (-not $covered -and -not $root.Contains($folder)) {
                    $root.Add($folder) 
                } 
            } 
        }
    }
    else {
        $activity = 'Scanning drives'
        $written = @($ScanRoot)
        if ($written.Count -eq 0) {
            $space = Get-KeeperDriveSpace
            $written = @($space.Drive | ForEach-Object { $_.Mount })
            foreach ($drive in @($space.Drive)) {
                $usedBytes += [long]$drive.UsedBytes 
            }
        }
        foreach ($text in $written) {
            $expanded = Expand-KeeperCatalogPath -Text ([string]$text)
            if ($expanded.Success -and [System.IO.Directory]::Exists($expanded.Path) -and -not $root.Contains($expanded.Path)) {
                $root.Add($expanded.Path) 
            }
        }
        if ($root.Count -eq 0) {
            Write-Log 'StorageFinding found no drive or folder to scan' -Severity Warning
            return (& $outcome $false @() $rejected 'NoScanRoot' 0 $null 'no local drive or scan folder could be read' (Get-WindowsErrorCode -HResult 0x80070003) $null)
        }
        $scanned = @($root)
        foreach ($item in $place) {
            foreach ($folder in $item.Folder) {
                if (-not (& $underRoot $folder $scanned) -and -not (& $underRoot $folder @($root | Where-Object { $scanned -notcontains $_ }))) {
                    $root.Add($folder) 
                }
            }
        }
        $nameSet = @($catalog.NameRule | ForEach-Object { $_['Names'] } | Where-Object { $_ } | Sort-Object -Unique)
        $markerSet = @($catalog.MarkerRule | ForEach-Object { $_['Marker'] } | Where-Object { $_ } | Sort-Object -Unique)
        $scanOption['LargeFileBytes'] = [long]$catalog.Review['LargeFileListBytes']
        if ($usedBytes -gt 0) {
            $scanOption['ExpectedBytes'] = $usedBytes 
        }
    }

    # the step lines print even when the console echo is off, so a long run never looks stuck
    if ($catalogOnlyRun) {
        Write-Log "Measuring $($place.Count) place(s)" -Severity Info -WriteBackToHost (-not $Quiet)
    }
    else {
        Write-Log "Reading every folder on $($root -join ', '). This is the slow part and can take a few minutes on a full drive" -Severity Info -WriteBackToHost $true
    }
    $scan = if ($root.Count -eq 0) {
        [pscustomobject]@{ Success = $true; Seconds = 0 }
    }
    else {
        Get-KeeperDirectoryScan -Path $root.ToArray() -Levels 4 -NameSet $nameSet -MarkerSet $markerSet -ProgressActivity $activity @scanOption
    }
    if (-not $scan.Success) {
        Write-Log "StorageFinding cannot size the places: scan ended with $($scan.Reason)" -Severity Warning
        return (& $outcome $false @() $rejected "ScanIncomplete:$($scan.Reason)" $scan.Seconds $null "ScanIncomplete:$($scan.Reason)" (Get-WindowsErrorCode -HResult 0x8007001F) $scan)
    }
    if (-not $catalogOnlyRun) {
        Write-Log "Read $('{0:N0}' -f $scan.DirectoryCount) folders and $('{0:N0}' -f $scan.TotalFiles) files in $([int]$scan.Seconds) s. Picking out the caches, large folders and old files" -Severity Info -WriteBackToHost $true
        $claimedFolder = @($place | ForEach-Object { $_.Folder })
        $claimedGroup = @($place | ForEach-Object { $group = $_.Group; foreach ($folder in $_.Folder) {
                    $group 
                } })
        foreach ($item in @(Get-KeeperHitPlace -Catalog $catalog -Scan $scan -ClaimedFolder $claimedFolder -ClaimedGroup $claimedGroup)) {
            $item | Add-Member -NotePropertyName Origin -NotePropertyValue 'Scan'
            $place.Add($item)
        }
        $claimedFolder = @($place | ForEach-Object { $_.Folder })
        foreach ($item in @(Get-KeeperFoundPlace -Catalog $catalog -Scan $scan -ClaimedFolder $claimedFolder -UsedBytes $usedBytes)) {
            $item | Add-Member -NotePropertyName Origin -NotePropertyValue 'Scan'
            $place.Add($item)
        }
    }

    $held = @()
    $holdKnown = $true
    $removable = @($place | Where-Object { $_.Origin -eq 'Catalog' -and ($byName -or ($_.Group -eq 'Safe' -and $_.Mode -eq 'Contents')) })
    if ($removable.Count -gt 0) {
        Write-Log "Checking whether a running program is using any of the $($removable.Count) place(s) that can be cleaned" -Severity Info -WriteBackToHost (-not $Quiet)
        $holders = Get-KeeperActiveProcessPath -RootPrefix @($removable | ForEach-Object { $_.Folder })
        if ($holders.Success) {
            $held = @($holders.Paths) 
        }
        else {
            $holdKnown = $false 
        }
    }

    $finding = [System.Collections.Generic.List[object]]::new()
    $reference = [datetime]::UtcNow
    foreach ($item in $place) {
        $bytes = [long]0
        $length = [long]0
        $files = [long]0
        $newest = [long]0
        if ($item.PSObject.Properties['Measured'] -and $item.Measured) {
            $bytes = [long]$item.Measured['Bytes']
            $length = [long]$item.Measured['Length']
            $files = [long]$item.Measured['Files']
            $newest = [long]$item.Measured['NewestTicks']
        }
        else {
            foreach ($folder in $item.Folder) {
                $position = -1
                if ($scan.Index.TryGetValue($folder, [ref]$position) -and $position -ge 0) {
                    $bytes += $scan.FolderTotalBytes[$position]
                    $length += $scan.FolderTotalLength[$position]
                    $files += $scan.FolderTotalFiles[$position]
                    if ($scan.FolderNewestTicks[$position] -gt $newest) {
                        $newest = $scan.FolderNewestTicks[$position] 
                    }
                }
            }
        }
        if ($files -eq 0 -and -not $byPath) {
            continue 
        }
        $newestDate = if ($newest -gt 0) {
            [datetime]::new($newest, [System.DateTimeKind]::Utc).ToLocalTime() 
        }
        else {
            $null 
        }
        # a file dated in the future has no age, LastUsed still carries its date
        $ageDays = if ($newest -gt 0 -and $newest -le $reference.Ticks) {
            [int][math]::Floor(($reference - [datetime]::new($newest, [System.DateTimeKind]::Utc)).TotalDays) 
        }
        else {
            $null 
        }
        $isSafe = $byName -or ($item.Group -eq 'Safe' -and $item.Mode -eq 'Contents')
        $inUse = $false
        $status = 'Investigate'
        if ($isSafe -and $item.Origin -ne 'Catalog') {
            $status = 'Found' 
        }
        elseif ($isSafe) {
            if (-not $holdKnown) {
                $inUse = $true; $status = 'Not checked' 
            }
            else {
                $inUse = @($held | Where-Object { $text = $_; @($item.Folder | Where-Object { $text.IndexOf($_, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count -gt 0 }).Count -gt 0
                $status = if ($inUse) {
                    'In use' 
                }
                elseif ($item.Origin -eq 'Catalog') {
                    'Ready' 
                }
                else {
                    'Found' 
                }
            }
        }
        $record = [pscustomobject]@{
            RecordType  = 'StorageFinding'
            Group       = $groupText[$item.Group]
            Id          = $item.Id
            Name        = $item.Name
            Kind        = $item.Kind
            Why         = ("$($item.What) $($item.IfGone)").Trim()
            What        = $item.What
            IfGone      = $item.IfGone
            Volatility  = $item.Volatility
            Cleaner     = $item.Cleaner
            SizeBytes   = $bytes
            LengthBytes = $length
            FileCount   = $files
            LastUsed    = $newestDate
            AgeDays     = $ageDays
            Status      = $status
            InUse       = $inUse
            CanClean    = ($isSafe -and -not $inUse -and $item.Origin -eq 'Catalog')
            Path        = if (@($item.Folder).Count -gt 3) {
                "$(@($item.Folder)[0]) and $(@($item.Folder).Count - 1) more" 
            }
            else {
                ($item.Folder -join '; ') 
            }
            PathList    = $item.Folder
        }
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageFinding')
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        $finding.Add($record)
        Write-Log "StorageFinding '$($item.Id)' $($record.Group): $bytes bytes in $files file(s), status $status" -Severity Verbose
    }
    $ordered = @($finding | Sort-Object @{ Expression = { if ($_.Group -eq $groupText['Investigate']) {
                    0 
                }
                else {
                    1 
                } } 
        }, @{ Expression = 'SizeBytes'; Descending = $true })
    $safeBytes = [long]0
    foreach ($row in $ordered) {
        if ($row.CanClean) {
            $safeBytes += $row.SizeBytes 
        } 
    }
    Write-Log "StorageFinding completed: $($ordered.Count) place(s) with data, $safeBytes byte(s) ready to clean, $($rejected.Count) entry(ies) rejected, scan $($scan.Seconds) s" -Severity Success
    return (& $outcome ($rejected.Count -eq 0) $ordered $rejected $rejectedReason $scan.Seconds $null $rejectedReason $rejectedCode $scan $usedBytes)
}
