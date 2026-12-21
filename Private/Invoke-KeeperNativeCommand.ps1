
function Invoke-KeeperNativeCommand {
    <#
    .SYNOPSIS
        Runs a provider command-line program and gives up when it does not finish in time.
    .DESCRIPTION
        Starts the program with its output captured, waits up to TimeoutSeconds and ends the
        process when the wait runs out. A program that hangs therefore costs a bounded wait and
        a Warning that names it, never an open-ended stall. Output is read as plain text:
        StandardOutput holds what the program wrote to stdout, StandardError what it wrote to
        stderr. A missing program, a start failure, a timeout and a non-zero exit are all
        returned as a failed result with a reason, so the caller decides what to do.
    .PARAMETER FilePath
        Full path of the program to run.
    .PARAMETER ArgumentList
        Arguments passed to the program, one element per argument.
    .PARAMETER Environment
        Environment variables set for the child process only.
    .PARAMETER TimeoutSeconds
        Longest wait for the program to finish. The default is 60 seconds.
    .PARAMETER Label
        Short name used in log lines, such as "codex plugin list".
    .EXAMPLE
        Invoke-KeeperNativeCommand -FilePath /usr/bin/codex -ArgumentList 'plugin', 'list', '--json' -Label 'codex plugin list'

        Returns Success, ExitCode, StandardOutput, StandardError, TimedOut, ElapsedMilliseconds
        and Reason.
    .OUTPUTS
        PSCustomObject with Success, ExitCode, StandardOutput, StandardError, TimedOut,
        ElapsedMilliseconds, Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [hashtable]$Environment = @{},

        [ValidateRange(1, 3600)]
        [int]$TimeoutSeconds = 60,

        [ValidateNotNullOrEmpty()]
        [string]$Label = 'native command'
    )

    $result = [pscustomobject]@{
        Success = $false; ExitCode = 13; StandardOutput = ''; StandardError = ''
        TimedOut = $false; ElapsedMilliseconds = 0; Reason = 'NativeCommandNotStarted'
    }
    $quoted = foreach ($argument in $ArgumentList) {
        if ($argument -match '[\s"]') { '"' + ($argument -replace '"', '\"') + '"' } else { $argument }
    }
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($FilePath)
    $startInfo.Arguments = $quoted -join ' '
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true
    foreach ($name in $Environment.Keys) { $startInfo.EnvironmentVariables[[string]$name] = [string]$Environment[$name] }

    $process = $null
    $drained = $false
    $ended = $false
    $limitMilliseconds = $TimeoutSeconds * 1000
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        Write-Log "Attempting to start '$Label' with a $TimeoutSeconds second limit" -Severity Verbose
        $process = [System.Diagnostics.Process]::Start($startInfo)
        Write-Log "'$Label' started" -Severity Verbose
    }
    catch {
        $result.Reason = 'NativeCommandNotStarted'
        Write-Log "'$Label' could not run '$FilePath' after $([int]$clock.ElapsedMilliseconds) ms: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }

    if ($process) {
        try {
            $stdoutTask = $process.StandardOutput.ReadToEndAsync()
            $stderrTask = $process.StandardError.ReadToEndAsync()
            $exited = $process.WaitForExit($limitMilliseconds)
            # a child can hold the pipes open past the exit, so the reads share the deadline
            $readRemaining = [Math]::Max(1, $limitMilliseconds - [int]$clock.ElapsedMilliseconds)
            $drained = $exited -and [System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($stdoutTask, $stderrTask), $readRemaining)
            if ($drained) {
                $result.StandardOutput = $stdoutTask.GetAwaiter().GetResult()
                $result.StandardError = $stderrTask.GetAwaiter().GetResult()
                $result.ExitCode = $process.ExitCode
                $result.Success = $process.ExitCode -eq 0
                $result.Reason = if ($result.Success) { $null } else { 'NativeCommandFailed' }
            }
            else {
                $result.TimedOut = $true
                $result.ExitCode = 258
                $result.Reason = 'NativeCommandTimedOut'
            }
        }
        catch {
            $result.Reason = 'NativeCommandWaitFailed'
            Write-Log "'$Label' failed while waiting for it after $([int]$clock.ElapsedMilliseconds) ms: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }

    if ($process -and -not $drained -and -not $result.Success) {
        try {
            if (-not $process.HasExited) {
                Write-Log "Attempting to end '$Label' (process $($process.Id))" -Severity Verbose
                # the tree overload ends children too where the runtime has it
                if ($PSVersionTable.PSVersion.Major -ge 6) { $process.Kill($true) } else { $process.Kill() }
                $ended = $true
                Write-Log "'$Label' was ended after $([int]$clock.ElapsedMilliseconds) ms" -Severity Info
            }
        }
        catch {
            Write-Log "'$Label' could not be ended: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }
    $clock.Stop()
    $result.ElapsedMilliseconds = [int]$clock.ElapsedMilliseconds
    if ($process) {
        try {
            Write-Log "Attempting to release the process handle of '$Label'" -Severity Verbose
            $process.Dispose()
            Write-Log "Released the process handle of '$Label'" -Severity Verbose
        }
        catch {
            Write-Log "'$Label' process handle could not be released: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }

    if ($result.TimedOut) {
        $outcome = if ($ended) { 'ended' } else { 'left alone, it had already exited and a child it started may still hold its output' }
        Write-Log "'$Label' did not finish within $TimeoutSeconds second(s); gave up after $($result.ElapsedMilliseconds) ms and the program was $outcome" -Severity Warning
    }
    elseif ($result.Success) {
        Write-Log "'$Label' finished in $($result.ElapsedMilliseconds) ms" -Severity Verbose
    }
    elseif ($result.Reason -eq 'NativeCommandFailed') {
        Write-Log "'$Label' exited with $($result.ExitCode) after $($result.ElapsedMilliseconds) ms" -Severity Warning
    }
    return $result
}
