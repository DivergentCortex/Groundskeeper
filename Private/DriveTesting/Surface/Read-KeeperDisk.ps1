function Read-KeeperDisk {
    <#
    .SYNOPSIS
        Reads whole disks with the current account. Each stops at its first error.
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
        On Linux with dd, all disks are read at the same time. Elsewhere they are read one after
        another. A disk that refuses the account is reported as SurfaceAccessDenied.
    .PARAMETER Path
        Validated disk paths.
    .PARAMETER SizeBytes
        Bytes to read from each disk, in the order of Path.
    .OUTPUTS
        Success, Reason, Message, BytesRead and DurationMilliseconds for each disk, in the order of Path.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string[]]$Path,
        [Parameter(Mandatory)][long[]]$SizeBytes
    )

    $results = [object[]]::new($Path.Count)
    $together = [System.Collections.Generic.List[int]]::new()
    $useReader = $IsLinux -and [System.IO.File]::Exists('/usr/bin/dd')
    for ($n = 0; $n -lt $Path.Count; $n++) {
        $disk = Open-KeeperDisk -Path $Path[$n]
        if (-not $disk.Stream) {
            $results[$n] = [pscustomobject]@{ Success = $false; Reason = $disk.Reason; Message = $null; BytesRead = 0L; DurationMilliseconds = 0L }
        }
        elseif ($useReader) {
            $disk.Stream.Dispose()
            $together.Add($n)
        }
        else {
            $results[$n] = Read-KeeperOpenDisk -Stream $disk.Stream -Path $Path[$n] -SizeBytes $SizeBytes[$n]
        }
    }
    if ($together.Count -gt 0) {
        Write-Log "Reading $($together.Count) disk(s) with the current account" -Severity Verbose
        $reads = @(Read-KeeperDiskStream -Path $Path[$together] -SizeBytes $SizeBytes[$together])
        for ($n = 0; $n -lt $together.Count; $n++) {
            $results[$together[$n]] = $reads[$n]
        }
    }
    return $results
}
