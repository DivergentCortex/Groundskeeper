function Complete-KeeperDiskReader {
    <#
    .SYNOPSIS
        Turns the end of a disk reader into a result.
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
        Only an error dd reports while reading counts against the drive. A refused sign-in, a
        disk that would not open and a scan someone stopped each get their own reason.
    .PARAMETER Reader
        A reader from Start-KeeperDiskReader that has closed its output.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][pscustomobject]$Reader)

    $path = $Reader.Path
    $size = $Reader.SizeBytes
    $detail = $Reader.Detail
    $result = $Reader.Result
    $Reader.Process.WaitForExit()
    $code = $Reader.Process.ExitCode
    $result.DurationMilliseconds = $Reader.Clock.ElapsedMilliseconds

    if ($code -eq 0 -and $result.BytesRead -eq $size) {
        $result.Success = $true
        $result.Reason = $null
        Write-Log "Read $size bytes from '$path', duration_ms=$($result.DurationMilliseconds)" -Severity Success
        return
    }
    if ($result.BytesRead -eq 0 -and $detail -match '^sudo') {
        $result.Reason = 'ElevationFailed'
        $result.Message = "sudo did not approve the read, so $path was not read. This says nothing about the drive's condition."
    }
    elseif ($result.BytesRead -eq 0 -and $detail -match 'failed to open|denied|not permitted') {
        $result.Reason = 'SurfaceOpenFailed'
        $result.Message = "The system could not open $path. Nothing was read. $detail"
    }
    elseif ($code -eq 0) {
        $result.Reason = 'UnexpectedEndOfDevice'
        $result.Message = "$path ended after $($result.BytesRead) of $size bytes."
    }
    elseif ($detail -match '^(/usr/bin/)?dd: ') {
        $result.Reason = 'SurfaceReadFailed'
        $result.Message = "Reading $path failed after $($result.BytesRead) of $size bytes. $detail"
    }
    else {
        $result.Reason = 'ReaderStopped'
        $result.Message = "The scan of $path was stopped after $($result.BytesRead) of $size bytes. The drive did not report a read error."
    }
    Write-Log "Disk reader stopped on '$path' ($($result.Reason)), exit=$code, read=$($result.BytesRead) of $size" -Severity Warning
}
