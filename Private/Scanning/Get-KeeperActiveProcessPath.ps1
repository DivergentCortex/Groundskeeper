function Get-KeeperActiveProcessPath {
    <#
    .SYNOPSIS
        Collects every path under the given folders that a running process started on or has open.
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
    .PARAMETER RootPrefix
        Folder paths to look for in each process, in every spelling a process might use.
    .EXAMPLE
        Get-KeeperActiveProcessPath -RootPrefix '/home/me/.cache/tool'

        Returns the strings that running processes hold under that folder.
    .OUTPUTS
        PSCustomObject with Success, Paths, ProcessCount, Unreadable, Reduced, Reason,
        ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$RootPrefix
    )

    $outcome = {
        param($success, $paths, $count, $unreadable, $reduced, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Holder        = $holder
            Paths         = @($paths)
            ProcessCount  = $count
            Unreadable    = $unreadable
            RelevantUnreadable = $relevantUnreadable
            Reduced       = $reduced
            Reason        = $reason
            ExceptionType = if ($exception) { $exception.Exception.GetType().Name } else { $null }
            Message       = if ($exception) { $exception.Exception.Message } else { $reason }
            ExitCode      = $code
        }
    }

    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $held = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $relevantUnreadable = 0
    $holder = ''
    $unreadable = 0
    $count = 0
    $reduced = $false

    if ($IsWindows -eq $false -and (Test-Path -LiteralPath '/proc' -PathType Container)) {
        $processFolders = @()
        try {
            Write-Log "Attempting ProcessScan on /proc for $($RootPrefix.Count) root(s)" -Severity Info
            $processFolders = @([System.IO.Directory]::GetDirectories('/proc') | Where-Object { [System.IO.Path]::GetFileName($_) -match '^\d+$' })
            Write-Log "Listed $($processFolders.Count) process(es) in /proc" -Severity Verbose
        }
        catch {
            Write-Log "ProcessScan failed listing /proc: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return (& $outcome $false @() 0 0 $false 'ProcessListUnreadable' $_ (Get-WindowsErrorCode -Exception $_))
        }
        $references = @(Invoke-RunspacePool -InputObject $processFolders -WorkerName 'Read-KeeperProcessWorker' -Argument @{ RootPrefix = $RootPrefix } `
                -ProgressActivity 'Scanning /proc for programs holding the folders' -SyncHash $script:SyncHash)
        $workerFailures = @($script:SyncHash['InvokeRunspacePool_Errors'])
        $chunkStatus = @($script:SyncHash['InvokeRunspacePool_WorkerStatus'].Values)
        $chunksNotComplete = @($chunkStatus | Where-Object { $_ -ne 'Complete' }).Count
        if ($workerFailures.Count -gt 0 -or $chunksNotComplete -gt 0 -or $chunkStatus.Count -eq 0 -or $references.Count -ne $processFolders.Count) {
            $reason = "$($workerFailures.Count) worker failure(s), $chunksNotComplete of $($chunkStatus.Count) chunk(s) not Complete, $($references.Count) of $($processFolders.Count) process reads returned"
            Write-Log "ProcessScan incomplete, so every folder counts as in use: $reason" -Severity Warning
            return (& $outcome $false @() 0 0 $false 'ProcessScanIncomplete' $null (Get-WindowsErrorCode -HResult 0x8007001F))
        }
        foreach ($reference in $references) {
            $count++
            $unreadable += $reference.Unreadable
            if ($reference.Unreadable) {
                $proc = Get-Item -LiteralPath "/proc/$($reference.ProcessId)" -Force -ErrorAction Ignore
                if ($proc -and (!$proc.User -or $proc.User -eq [Environment]::UserName -or $reference.Paths.Count)) {
                    $relevantUnreadable += $reference.Unreadable
                }
            }
            foreach ($text in $reference.Paths) {
                [void]$held.Add($text)
                $holder = "$($reference.ProgramName) PID $($reference.ProcessId)"
            }
            if ($reference.Paths.Count -gt 0 -or $reference.Unreadable -gt 0) {
                Write-Log "ProcessScan pid $($reference.ProcessId) program '$($reference.ProgramName)' holds $($reference.Paths.Count) path(s), $($reference.Unreadable) unreadable read(s)" -Severity Verbose
            }
        }
    }
    else {
        $reduced = $true
        try {
            Write-Log "Attempting ProcessScan through Get-Process for $($RootPrefix.Count) root(s)" -Severity Verbose
            foreach ($process in Get-Process -ErrorAction Stop) {
                $count++
                foreach ($prefix in $RootPrefix) {
                    if ($process.Path -and $process.Path.IndexOf($prefix, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        [void]$held.Add($process.Path)
                        $holder = "$($process.ProcessName) PID $($process.Id)"
                    }
                }
            }
            if ($IsWindows -ne $false) {
                foreach ($cim in Get-CimInstance -ClassName Win32_Process -ErrorAction Stop) {
                    foreach ($prefix in $RootPrefix) {
                        if ($cim.CommandLine -and $cim.CommandLine.IndexOf($prefix, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                            [void]$held.Add($cim.CommandLine)
                            $holder = "$($cim.Name) PID $($cim.ProcessId)"
                        }
                    }
                }
            }
        }
        catch {
            Write-Log "ProcessScan failed through Get-Process: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return (& $outcome $false @() 0 0 $true 'ProcessListUnreadable' $_ (Get-WindowsErrorCode -Exception $_))
        }
    }

    # other users' processes are always unreadable, so only a reduced scan is worth a warning
    $severity = if ($reduced) { 'Warning' } else { 'Success' }
    Write-Log "ProcessScan succeeded: $count process(es) scanned, $($held.Count) held path(s), $unreadable unreadable read(s) skipped, reduced=$reduced, duration_ms=$([int]$timer.ElapsedMilliseconds)" -Severity $severity
    return (& $outcome $true @($held) $count $unreadable $reduced $null $null 0)
}
