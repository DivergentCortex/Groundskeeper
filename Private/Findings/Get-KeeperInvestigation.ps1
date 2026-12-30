

function Get-KeeperInvestigation {
    <#
    .SYNOPSIS
        Looks inside a place or folder and lists what holds its space: sub-folders, largest files and kinds of file.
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
        The target is a folder path (a leading ~ and %VAR% are expanded) or the words of a place
        name, id or path as the finder lists it. A path to a file is read as its folder. Each folder
        is scanned once and read-only. The records are an overview of the folder, its largest
        sub-folders, the files it holds directly, its largest files and its biggest kinds of file,
        all with raw byte sizes and the age of the newest file. Nothing is changed.
    .PARAMETER Target
        A folder path, or text matched against the names, ids and paths of the finder's places.
    .PARAMETER Top
        The most sub-folders, files and kinds listed for each folder.
    .PARAMETER CatalogPath
        The storage catalog used when the target is a name and the places have to be found first.
    .PARAMETER Finding
        Records from Get-KeeperStorageFinding; the finder runs when they are not given and the target is not a folder.
    .EXAMPLE
        Get-KeeperInvestigation -Target '~/.cache/huggingface'

        Returns what holds the space inside that folder.
    .OUTPUTS
        PSCustomObject with Success, Reason, Message, Matched and Record. Each record is typed
        Groundskeeper.Investigation and Groundskeeper.StorageRow.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Target,

        [ValidateRange(1, 200)]
        [int]$Top = 15,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [object[]]$Finding = $null
    )

    $outcome = {
        param($success, $reason, $message, $matched, $record)
        [pscustomobject]@{ Success = $success; Reason = $reason; Message = $message; Matched = @($matched); Record = @($record) }
    }
    $listFloor = 1048576
    $nowTicks = [datetime]::UtcNow.Ticks
    $dayTicks = [System.TimeSpan]::TicksPerDay
    $trim = [char[]]@('/', '\')
    Write-Log "Investigation starting for '$Target'" -Severity Info

    $spot = [System.Collections.Generic.List[object]]::new()
    $matched = [System.Collections.Generic.List[string]]::new()
    $expanded = Expand-KeeperCatalogPath -Text $Target
    if ($expanded.Success -and [System.IO.File]::Exists($expanded.Path)) {
        $expanded = [pscustomobject]@{ Success = $true; Path = [System.IO.Path]::GetDirectoryName($expanded.Path) }
    }
    if ($expanded.Success -and [System.IO.Directory]::Exists($expanded.Path)) {
        $spot.Add([pscustomobject]@{ Name = [System.IO.Path]::GetFileName($expanded.Path.TrimEnd($trim)); Why = ''; Folder = $expanded.Path })
        $matched.Add($expanded.Path)
    }
    else {
        if ($null -eq $Finding) {
            $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath
            if ($found.Reason -like 'ScanIncomplete*' -or $found.Reason -in 'CatalogMissing', 'CatalogUnreadable', 'NoItems') {
                Write-Log "Investigation of '$Target' could not find the places: $($found.Reason)" -Severity Warning
                return (& $outcome $false $found.Reason "the places could not be found: $($found.Reason)" @() @())
            }
            $Finding = @($found.Finding)
        }
        $pattern = "*$Target*"
        $hit = @($Finding | Where-Object { $_.RecordType -eq 'StorageFinding' -and ($_.Name -like $pattern -or $_.Id -like $pattern -or $_.Path -like $pattern) } | Select-Object -First 3)
        foreach ($row in $hit) {
            foreach ($path in @($row.PathList | Select-Object -First 3)) {
                $folder = if ([System.IO.File]::Exists([string]$path)) { [System.IO.Path]::GetDirectoryName([string]$path) } else { [string]$path }
                if ([System.IO.Directory]::Exists($folder)) {
                    $spot.Add([pscustomobject]@{ Name = $row.Name; Why = $row.Why; Folder = $folder })
                    $matched.Add($row.Name)
                }
            }
        }
    }
    if ($spot.Count -eq 0) {
        Write-Log "Investigation found no folder or place for '$Target'" -Severity Warning
        return (& $outcome $false 'NoMatch' "no folder or place matches '$Target'" @() @())
    }

    $record = [System.Collections.Generic.List[object]]::new()
    $make = {
        param($recordType, $group, $name, $bytes, $length, $files, $newest, $status, $why)
        $age = if ($newest -gt 0) { [int][math]::Floor(($nowTicks - $newest) / $dayTicks) } else { $null }
        $row = [pscustomobject]@{
            RecordType  = $recordType
            Group       = $group
            Name        = $name
            SizeBytes   = [long]$bytes
            LengthBytes = [long]$length
            FileCount   = [long]$files
            AgeDays     = $age
            Status      = $status
            What        = $why
            IfGone      = ''
            Why         = $why
        }
        $row.PSObject.TypeNames.Insert(0, 'Groundskeeper.Investigation')
        $row.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        $row
    }
    foreach ($item in $spot) {
        $scan = Get-KeeperDirectoryScan -Path @($item.Folder) -Levels 4 -LargeFileBytes $listFloor -ProgressActivity "Looking inside $($item.Name)"
        if (-not $scan.Success) {
            Write-Log "Investigation of '$($item.Folder)' ended early: $($scan.Reason)" -Severity Warning
            return (& $outcome $false "ScanIncomplete:$($scan.Reason)" "the folder could not be measured: $($scan.Reason)" $matched $record)
        }
        $rootAt = [int]$scan.RootIndex[0]
        if ($rootAt -lt 0) { continue }
        $rootBytes = [double][math]::Max([long]1, [long]$scan.FolderTotalBytes[$rootAt])
        $prefix = $item.Folder.TrimEnd($trim) + [System.IO.Path]::DirectorySeparatorChar
        $overview = "$($scan.FolderTotalFiles[$rootAt]) file(s) in $($scan.DirectoryCount) folder(s), $($item.Folder). $($item.Why)".Trim()
        $record.Add((& $make 'Investigation' 'Investigate' $item.Name $scan.FolderTotalBytes[$rootAt] $scan.FolderTotalLength[$rootAt] $scan.FolderTotalFiles[$rootAt] $scan.FolderNewestTicks[$rootAt] 'Overview' $overview))
        $child = [System.Collections.Generic.List[int]]::new()
        for ($i = 0; $i -lt $scan.DirectoryCount; $i++) { if ($scan.FolderParent[$i] -eq $rootAt) { $child.Add($i) } }
        $largest = @($child | Sort-Object -Property { $scan.FolderTotalBytes[$_] } -Descending | Select-Object -First $Top)
        foreach ($i in $largest) {
            $share = [math]::Round(100.0 * $scan.FolderTotalBytes[$i] / $rootBytes, 1)
            $name = [string]$scan.FolderPath[$i]
            if ($name.StartsWith($prefix)) { $name = $name.Substring($prefix.Length) }
            $record.Add((& $make 'Investigation' 'Folder' $name $scan.FolderTotalBytes[$i] $scan.FolderTotalLength[$i] $scan.FolderTotalFiles[$i] $scan.FolderNewestTicks[$i] "$share% of it" "$($scan.FolderTotalFiles[$i]) file(s) inside."))
        }
        if ($scan.FolderOwnFiles[$rootAt] -gt 0) {
            $record.Add((& $make 'Investigation' 'Folder' '(files directly in it)' $scan.FolderOwnBytes[$rootAt] $scan.FolderOwnLength[$rootAt] $scan.FolderOwnFiles[$rootAt] 0 "$([math]::Round(100.0 * $scan.FolderOwnBytes[$rootAt] / $rootBytes, 1))% of it" "$($scan.FolderOwnFiles[$rootAt]) file(s) sit directly in this folder."))
        }
        foreach ($file in @($scan.LargeFile | Select-Object -First $Top)) {
            $name = [string]$file.Path
            if ($name.StartsWith($prefix)) { $name = $name.Substring($prefix.Length) }
            $length = if ($file.PSObject.Properties['Length']) { $file.Length } else { $file.Bytes }
            $kind = [System.IO.Path]::GetExtension($name).ToLowerInvariant()
            $record.Add((& $make 'Investigation' 'File' $name $file.Bytes $length 1 ([long]$file.Written) $(if ($kind) { $kind } else { 'no extension' }) 'One of the largest files in it.'))
        }
        $kindTop = @($scan.Extension.GetEnumerator() | Sort-Object -Property { $_.Value[0] } -Descending | Select-Object -First 5)
        foreach ($entry in $kindTop) {
            $record.Add((& $make 'Investigation' 'Kind' $entry.Key $entry.Value[0] $entry.Value[0] $entry.Value[1] 0 "$($entry.Value[1]) file(s)" "Files of this kind hold $([math]::Round(100.0 * $entry.Value[0] / $rootBytes, 1))% of it."))
        }
        Write-Log "Investigation of '$($item.Folder)' listed $($largest.Count) folder(s) and $(@($scan.LargeFile).Count) large file(s) of $($scan.FolderTotalFiles[$rootAt]) file(s)" -Severity Verbose
    }
    Write-Log "Investigation completed for '$Target': $($spot.Count) folder(s), $($record.Count) record(s)" -Severity Success
    return (& $outcome $true $null $null $matched $record)
}
