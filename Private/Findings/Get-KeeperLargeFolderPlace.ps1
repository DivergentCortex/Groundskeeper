function Get-KeeperLargeFolderPlace {
    <#
    .SYNOPSIS
        Lists the large, old, backup-like, log and copy folders, deepest first.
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
        A folder is left out when the places listed inside it already hold ContainerShare of its
        size. Otherwise it shows only the part those places do not hold. The home folder and the
        folders above it are never listed.
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan.
    .PARAMETER Map
        The map from Get-KeeperFoundFolderMap. Each listed folder is marked in it.
    .PARAMETER Limit
        The limits set by Get-KeeperFoundPlace.
    .OUTPUTS
        One place record for each folder.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scan,
        [Parameter(Mandatory)][pscustomobject]$Map,
        [Parameter(Mandatory)][pscustomobject]$Limit
    )

    $separator = [System.IO.Path]::DirectorySeparatorChar
    $trim = [char[]]@('/', '\')
    $ignoreCase = [System.StringComparison]::OrdinalIgnoreCase
    $homePrefix = "$("$HOME".TrimEnd($trim))$separator"

    # the scan puts a folder before its contents, so going backwards lists the inner ones first
    for ($c = $Map.Candidate.Count - 1; $c -ge 0; $c--) {
        $i = $Map.Candidate[$c]
        $full = [string]$Scan.FolderPath[$i]
        $prefix = "$($full.TrimEnd($trim))$separator"
        if ($homePrefix.StartsWith($prefix, $ignoreCase)) {
            continue
        }
        $bytes = [long]$Scan.FolderTotalBytes[$i]
        $newest = [long]$Scan.FolderNewestTicks[$i]
        $listed = $Map.ListedBytes[$i]
        $ownBytes = $bytes - $listed
        $ownFiles = [long]$Scan.FolderTotalFiles[$i] - $Map.ListedFiles[$i]
        $reason = Get-KeeperFolderReason -Name ([System.IO.Path]::GetFileName($full.TrimEnd($trim))) -Bytes $bytes -NewestTicks $newest -OwnBytes $ownBytes -OwnFiles $ownFiles -Limit $Limit
        if (-not $reason) {
            continue
        }
        if ($listed -gt 0 -and $listed -ge ($bytes * $Limit.ContainerShare) -and -not $reason.ManySmall) {
            continue
        }

        $measured = $null
        $sizeText = Format-KeeperSize -DataValue $bytes
        if ($listed -gt 0) {
            $measured = @{
                Bytes       = $ownBytes
                Length      = [long][math]::Round([double]$Scan.FolderTotalLength[$i] * ([double]$ownBytes / [double]$bytes))
                Files       = $ownFiles
                NewestTicks = $newest
            }
            $sizeText = "$(Format-KeeperSize -DataValue $ownBytes) not counting the places listed on their own"
        }
        $what = "$sizeText. $($reason.Text)"
        $largest = @($Scan.LargeFile | Where-Object { ([string]$_.Path).StartsWith($prefix, $ignoreCase) } | Select-Object -First 3 |
                ForEach-Object { "$([System.IO.Path]::GetFileName([string]$_.Path)) ($(Format-KeeperSize -DataValue $_.Bytes))" })
        if ($largest.Count -gt 0) {
            $what = "$what Largest files: $($largest -join ', ')."
        }
        New-KeeperFoundPlace -Id "Found:$full" -Folder $full -Kind $reason.Kind -What $what -Measured $measured
        Add-KeeperListedSize -Map $Map -Index $Map.Parent[$i] -Bytes $ownBytes -Files $ownFiles
    }
}
