function Remove-KeeperCapacityData {
    <#
    .SYNOPSIS
        Removes the files one capacity test created.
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
        Confirms that the original drive is still mounted before every file. Each file is
        removed only when Remove-KeeperDriveTestFile recognizes it as written by this test.
    .PARAMETER Run
        State of this capacity test. TemporaryFileRemoved on Record is updated in place.
    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Run)

    $record = $Run.Record
    $root = $record.Path
    $total = $Run.File.Count
    if (-not $total) {
        return
    }
    $activity = 'Removing capacity test files'
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $removed = 0
    Write-Log "Removing $total capacity file(s) at '$root'" -Severity Info
    for ($i = 0; $i -lt $total; $i++) {
        $current = Get-KeeperCapacityTarget -Path $root
        if (-not $current.Success -or $current.Identity -cne $Run.Target.Identity) {
            Write-Log "Stopped cleanup at '$root' because the original drive could not be confirmed there" -Severity Warning
            break
        }
        $file = $Run.File[$i]
        $cleanup = Remove-KeeperDriveTestFile -Path $file.Path -Length $file.Length -Prefix $file.Prefix -Incomplete:(-not $file.Complete)
        if ($cleanup.Success) {
            $removed++
        }
        $eta = $clock.Elapsed.TotalSeconds * ($total - $i - 1) / ($i + 1)
        Write-Progress -Id 6 -Activity $activity -Status "$($i + 1) of $total" -PercentComplete (100 * ($i + 1) / $total) -SecondsRemaining ([int]$eta)
    }
    Write-Progress -Id 6 -Activity $activity -Completed
    $record.TemporaryFileRemoved = $removed -eq $total
    if ($record.TemporaryFileRemoved) {
        Write-Log "Removed all $removed capacity file(s) at '$root'" -Severity Success
        return
    }
    if (-not $record.Reason) {
        $record.Reason = 'CapacityCleanupFailed'
    }
    Write-Log "Removed $removed of $total capacity file(s) named '$($record.TestFilePrefix)' at '$root'" -Severity Warning
}
