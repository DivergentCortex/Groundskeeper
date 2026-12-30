function Get-KeeperActiveProcessPath {
    <#
    .SYNOPSIS
        Collects every path under the given folders that a running process started on or has open, and the running seats with their start times.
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
        On Linux every /proc/<pid> is read through Get-KeeperProcessReference for its working
        directory, executable, open descriptors, mapped files, command line and environment. On
        Windows and macOS only the executable path (and, on Windows, the command line) of each
        process is read, which is a reduced check and is reported as Reduced. When the process
        list itself cannot be read the result is Success false, and the caller must treat every
        folder as in use. Processes the user may not inspect are counted in Unreadable and
        reported once.

        A seat is a running process whose program name is one of -SeatName. A seat may hold no
        file under the folder open, so the paths alone cannot show what it loaded; its start
        time can, and each seat is returned with it. StartKnown is false for a seat whose start
        time could not be read, and the caller must then treat the folder as in use.
    .PARAMETER RootPrefix
        Folder paths to look for in each process, in every spelling a process might use.
    .PARAMETER SeatName
        Program names that count as a seat, such as tool.
    .EXAMPLE
        Get-KeeperActiveProcessPath -RootPrefix '/home/me/.cache/tool' -SeatName tool

        Returns the process-held strings under that folder and each running tool with its start time.
    .OUTPUTS
        PSCustomObject with Success, Paths, Seats, Holders (ProcessId, ProgramName, AgentId, Path),
        ProcessCount, Unreadable, Reduced, Reason,
        ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$RootPrefix,

        [string[]]$SeatName = @()
    )

    $outcome = {
        param($success, $paths, $seats, $count, $unreadable, $reduced, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Paths         = @($paths)
            Seats         = @($seats)
            Holders       = @($holders)
            ProcessCount  = $count
            Unreadable    = $unreadable
            Reduced       = $reduced
            Reason        = $reason
            ExceptionType = if ($exception) {
                $exception.Exception.GetType().Name 
            }
            else {
                $null 
            }
            Message       = if ($exception) {
                $exception.Exception.Message 
            }
            else {
                $reason 
            }
            ExitCode      = $code
        }
    }

    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $held = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $seats = [System.Collections.Generic.List[object]]::new()
    $holders = [System.Collections.Generic.List[object]]::new()
    $unreadable = 0
    $count = 0
    $reduced = $false

    if ($IsWindows -eq $false -and (Test-Path -LiteralPath '/proc' -PathType Container)) {
        $processFolders = @()
        $bootTimeUtc = $null
        try {
            Write-Log "Attempting ProcessScan on /proc for $($RootPrefix.Count) root(s), seat names: $($SeatName -join ', ')" -Severity Info
            $processFolders = @([System.IO.Directory]::GetDirectories('/proc') | Where-Object { [System.IO.Path]::GetFileName($_) -match '^\d+$' })
            Write-Log "Listed $($processFolders.Count) process(es) in /proc" -Severity Verbose
        }
        catch {
            Write-Log "ProcessScan failed listing /proc: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return (& $outcome $false @() @() 0 0 $false 'ProcessListUnreadable' $_ (Get-WindowsErrorCode -Exception $_))
        }
        if ($SeatName.Count -gt 0) {
            try {
                Write-Log 'Attempting BootTimeRead on /proc/stat' -Severity Verbose
                $bootLine = [System.IO.File]::ReadLines('/proc/stat') | Where-Object { $_ -like 'btime *' } | Select-Object -First 1
                $bootTimeUtc = [System.DateTimeOffset]::FromUnixTimeSeconds([long]($bootLine.Split(' ')[1])).UtcDateTime
                Write-Log "Read the boot time $($bootTimeUtc.ToString('s'))Z from /proc/stat" -Severity Verbose
            }
            catch {
                Write-Log "BootTimeRead failed on /proc/stat, so no seat start time can be known: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
        }
        $workerArgument = @{ RootPrefix = $RootPrefix; SeatName = $SeatName }
        if ($null -ne $bootTimeUtc) {
            $workerArgument['BootTimeUtc'] = $bootTimeUtc 
        }
        $references = @(Invoke-RunspacePool -InputObject $processFolders -WorkerName 'Read-KeeperProcessWorker' -Argument $workerArgument `
                -ProgressActivity 'Scanning /proc for programs holding the folders' -SyncHash $script:SyncHash)
        $workerFailures = @($script:SyncHash['InvokeRunspacePool_Errors'])
        $chunkStatus = @($script:SyncHash['InvokeRunspacePool_WorkerStatus'].Values)
        $chunksNotComplete = @($chunkStatus | Where-Object { $_ -ne 'Complete' }).Count
        if ($workerFailures.Count -gt 0 -or $chunksNotComplete -gt 0 -or $chunkStatus.Count -eq 0 -or $references.Count -ne $processFolders.Count) {
            $reason = "$($workerFailures.Count) worker failure(s), $chunksNotComplete of $($chunkStatus.Count) chunk(s) not Complete, $($references.Count) of $($processFolders.Count) process reads returned"
            Write-Log "ProcessScan incomplete, so every folder counts as in use: $reason" -Severity Warning
            return (& $outcome $false @() @() 0 0 $false 'ProcessScanIncomplete' $null (Get-WindowsErrorCode -HResult 0x8007001F))
        }
        foreach ($reference in $references) {
            $count++
            $unreadable += $reference.Unreadable
            foreach ($text in $reference.Paths) {
                [void]$held.Add($text)
                $holders.Add([pscustomobject]@{
                        ProcessId   = $reference.ProcessId
                        ProgramName = $reference.ProgramName
                        AgentId     = $reference.AgentId
                        Path        = $text
                    })
            }
            if ($null -ne $reference.SeatName) {
                $seats.Add([pscustomobject]@{
                        ProcessId  = $reference.ProcessId
                        Name       = $reference.SeatName
                        StartKnown = $reference.SeatStartKnown
                        StartUtc   = $reference.SeatStartUtc
                        AgentId    = $reference.AgentId
                    })
                if (-not $reference.SeatStartKnown) {
                    Write-Log "ProcessStartRead failed for $($reference.SeatName) pid $($reference.ProcessId), so every version is kept: $($reference.SeatStartReason)" -Severity Warning
                }
            }
            if ($reference.Paths.Count -gt 0 -or $reference.Unreadable -gt 0) {
                Write-Log "ProcessScan pid $($reference.ProcessId) program '$($reference.ProgramName)' seat '$($reference.AgentId)' holds $($reference.Paths.Count) path(s), $($reference.Unreadable) unreadable read(s)" -Severity Verbose
            }
        }
    }
    else {
        $reduced = $true
        $seatProcess = [System.Collections.Generic.List[object]]::new()
        try {
            Write-Log "Attempting ProcessScan through Get-Process for $($RootPrefix.Count) root(s)" -Severity Verbose
            foreach ($process in Get-Process -ErrorAction Stop) {
                $count++
                foreach ($text in @($process.Path)) {
                    if ($text) {
                        foreach ($prefix in $RootPrefix) {
                            if ($text.IndexOf($prefix, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                                [void]$held.Add($text) 
                            }
                        }
                    }
                }
                if ($SeatName -contains $process.ProcessName) {
                    $seatProcess.Add($process)
                }
            }
            if ($IsWindows -ne $false) {
                foreach ($cim in Get-CimInstance -ClassName Win32_Process -ErrorAction Stop) {
                    foreach ($prefix in $RootPrefix) {
                        if ($cim.CommandLine -and $cim.CommandLine.IndexOf($prefix, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                            [void]$held.Add($cim.CommandLine) 
                        }
                    }
                }
            }
        }
        catch {
            Write-Log "ProcessScan failed through Get-Process: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return (& $outcome $false @() @() 0 0 $true 'ProcessListUnreadable' $_ (Get-WindowsErrorCode -Exception $_))
        }
        foreach ($process in $seatProcess) {
            $started = $null
            try {
                Write-Log "Reading the start time of $($process.ProcessName) pid $($process.Id)" -Severity Verbose
                $started = $process.StartTime.ToUniversalTime()
                Write-Log "$($process.ProcessName) pid $($process.Id) started at $($started.ToString('s'))Z" -Severity Verbose
            }
            catch {
                Write-Log "ProcessStartRead failed for $($process.ProcessName) pid $($process.Id), so every version is kept: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
            $seats.Add([pscustomobject]@{ ProcessId = [string]$process.Id; Name = $process.ProcessName; StartKnown = ($null -ne $started); StartUtc = $started })
        }
    }

    # other users' processes are always unreadable, so only a reduced scan is worth a warning
    $severity = 'Success'
    if ($reduced) {
        $severity = 'Warning' 
    }
    $unknownStarts = @($seats | Where-Object { -not $_.StartKnown }).Count
    Write-Log "ProcessScan succeeded: $count process(es) scanned, $($held.Count) held path(s), $($seats.Count) seat(s) matched ($unknownStarts with an unknown start time), $unreadable unreadable read(s) skipped, reduced=$reduced, duration_ms=$([int]$timer.ElapsedMilliseconds)" -Severity $severity
    return (& $outcome $true @($held) $seats.ToArray() $count $unreadable $reduced $null $null 0)
}
