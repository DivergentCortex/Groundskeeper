function Get-KeeperOldFilePlace {
    <#
    .SYNOPSIS
        Groups large files nobody has written to for a long time, one place for each kind of file.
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
        The result of Get-KeeperDirectoryScan.
    .PARAMETER Map
        The map from Get-KeeperFoundFolderMap.
    .PARAMETER Limit
        The limits set by Get-KeeperFoundPlace.
    .PARAMETER ListedPath
        Files and folders already listed. Nothing in them is listed again.
    .OUTPUTS
        One place record for each kind of file, largest first.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scan,
        [Parameter(Mandatory)][pscustomobject]$Map,
        [Parameter(Mandatory)][pscustomobject]$Limit,
        [string[]]$ListedPath = @()
    )

    if ($Limit.OldFileBytes -le 0) {
        return
    }
    $kindOf = @{
        '.iso' = 'disk image'; '.img' = 'disk image'; '.vhd' = 'disk image'; '.vhdx' = 'disk image'; '.vmdk' = 'disk image'; '.qcow2' = 'disk image'; '.vdi' = 'disk image'
        '.zip' = 'archive'; '.7z' = 'archive'; '.rar' = 'archive'; '.tar' = 'archive'; '.gz' = 'archive'; '.tgz' = 'archive'; '.bz2' = 'archive'; '.xz' = 'archive'; '.zst' = 'archive'
        '.mp4' = 'video'; '.mkv' = 'video'; '.mov' = 'video'; '.avi' = 'video'; '.wmv' = 'video'
        '.sql' = 'database dump'; '.dump' = 'database dump'; '.bak' = 'database dump'; '.db' = 'database'; '.sqlite' = 'database'; '.mdf' = 'database'
    }
    $separator = [System.IO.Path]::DirectorySeparatorChar
    $ignoreCase = [System.StringComparison]::OrdinalIgnoreCase
    $newestAllowed = $Limit.NowTicks - ($Limit.StaleDays * [timespan]::TicksPerDay)

    $group = @{}
    foreach ($file in @($Scan.LargeFile)) {
        $written = [long]$file.Written
        if ($file.Bytes -lt $Limit.OldFileBytes -or $written -le 0 -or $written -gt $newestAllowed) {
            continue
        }
        $path = [string]$file.Path
        $directory = [System.IO.Path]::GetDirectoryName($path)
        $at = -1
        if (-not $directory -or -not $Scan.Index.TryGetValue($directory, [ref]$at) -or $Map.Claimed[$at] -or $Map.Blocked[$at]) {
            continue
        }
        $covered = $false
        foreach ($listed in $ListedPath) {
            if ($path.Equals($listed, $ignoreCase) -or $path.StartsWith("$listed$separator", $ignoreCase)) {
                $covered = $true
                break
            }
        }
        if ($covered) {
            continue
        }
        $extension = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
        $label = if ($kindOf.ContainsKey($extension)) { $kindOf[$extension] } elseif ($extension) { $extension } else { 'extensionless' }
        if (-not $group.ContainsKey($label)) {
            $group[$label] = @{ Bytes = 0L; Length = 0L; Files = 0L; Newest = 0L; Path = [System.Collections.Generic.List[string]]::new() }
        }
        $sum = $group[$label]
        $sum.Bytes += [long]$file.Bytes
        $sum.Length += [long]$file.Length
        $sum.Files++
        $sum.Newest = [math]::Max($sum.Newest, $written)
        $sum.Path.Add($path)
    }

    foreach ($label in @($group.Keys | Sort-Object { $group[$_].Bytes } -Descending)) {
        $sum = $group[$label]
        $days = [math]::Floor(($Limit.NowTicks - $sum.Newest) / [timespan]::TicksPerDay)
        $measured = @{ Bytes = $sum.Bytes; Length = $sum.Length; Files = $sum.Files; NewestTicks = $sum.Newest }
        $what = "$($sum.Files) large $label file(s) totalling $(Format-KeeperSize -DataValue $sum.Bytes); the newest was written $days days ago."
        New-KeeperFoundPlace -Id "OldFiles:$label" -Name "Old $label files" -Folder $sum.Path.ToArray() -Kind 'Old large files' -What $what -Measured $measured
    }
}
