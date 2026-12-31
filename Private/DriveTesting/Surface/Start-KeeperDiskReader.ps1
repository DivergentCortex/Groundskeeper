function Start-KeeperDiskReader {
    <#
    .SYNOPSIS
        Starts dd as a read-only reader for one disk.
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
        Output always goes to the null device. Reads skip the memory cache, so every byte comes
        from the disk. The drive splits each large block and works on the parts together, which
        is as fast as several readers and keeps a hard drive reading in order.
    .PARAMETER Path
        Validated disk path.
    .PARAMETER SizeBytes
        Bytes to read.
    .PARAMETER Launcher
        Program and leading arguments that start dd, such as sudo. Empty runs dd directly.
    .OUTPUTS
        The reader. Process is null when dd could not start.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][long]$SizeBytes,
        [string[]]$Launcher = @()
    )

    $reader = [pscustomobject]@{
        Path      = $Path
        SizeBytes = $SizeBytes
        Process   = $null
        Line      = $null
        Detail    = $null
        Clock     = [System.Diagnostics.Stopwatch]::StartNew()
        Result    = [pscustomobject]@{ Success = $false; Reason = 'ReaderNotStarted'; Message = $null; BytesRead = 0L; DurationMilliseconds = 0L }
    }
    $command = @($Launcher) + @('/usr/bin/dd', "if=$Path", 'of=/dev/null', 'bs=16M', 'iflag=direct,count_bytes', "count=$SizeBytes", 'status=progress')
    $start = [System.Diagnostics.ProcessStartInfo]::new($command[0])
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.Environment['LC_ALL'] = 'C'
    foreach ($argument in $command[1..($command.Count - 1)]) {
        $start.ArgumentList.Add($argument)
    }
    try {
        Write-Log "Starting disk reader for '$Path', $SizeBytes bytes" -Severity Info
        $reader.Process = [System.Diagnostics.Process]::Start($start)
        Write-Log "Started disk reader for '$Path', PID=$($reader.Process.Id)" -Severity Verbose
    }
    catch {
        $reader.Result.Message = "The disk reader for $Path could not start. Nothing was read."
        Write-Log "Starting disk reader for '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $reader
    }
    $reader.Process.StandardInput.Close()
    $reader.Line = $reader.Process.StandardError.ReadLineAsync()
    return $reader
}
