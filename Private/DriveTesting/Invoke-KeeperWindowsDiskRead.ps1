function Invoke-KeeperWindowsDiskRead {
    <#
    .SYNOPSIS
        Retry a denied disk read in a separate Windows UAC process.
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
        Uses system Windows PowerShell and a one-way pipe. Only the operation, a disk number
        and a size cross into the elevated process.
    .PARAMETER Operation
        Query one disk, read reliability counters for all disks or read every byte of one disk.
    .PARAMETER Number
        Numeric disk identifier from Windows Storage.
    .PARAMETER SizeBytes
        Expected size for a whole-disk read.
    .PARAMETER DeviceId
        Disks named in the approval question for reliability counters.
    .OUTPUTS
        Success, Reason, Message, BytesRead and the requested Windows Storage data.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Surface','Reliability','DiskLookup')][string]$Operation,
        [uint32]$Number,
        [long]$SizeBytes,
        [string[]]$DeviceId
    )

    $label = if ($Operation -eq 'Reliability') { "Windows disk $($DeviceId -join ', ')" } else { "Windows disk $Number" }
    $result = [pscustomobject]@{
        Success = $false; Reason = 'ElevationUnavailable'; BytesRead = 0L; Data = $null
        Message = "$label could not be read with administrator access."
    }
    if (-not $IsWindows -or ($Operation -ne 'Reliability' -and -not $PSBoundParameters.ContainsKey('Number'))) {
        Write-Log "Windows disk number unavailable for $Operation" -Severity Warning
        return $result
    }
    $approval = Request-KeeperDriveAccess -Device $label -Operation $Operation
    if (-not $approval.Success) {
        $result.Reason = $approval.Reason
        $result.Message = $approval.Message
        return $result
    }

    # no module import, user paths or writable result files in the elevated process
    $worker = {
        param($PipeName, $Action, [uint32]$DiskNumber, [long]$Expected)
        $ErrorActionPreference = 'Stop'
        $env:PSModulePath = [IO.Path]::Combine($PSHOME, 'Modules')
        $pipe = [IO.Pipes.NamedPipeClientStream]::new('.', $PipeName, [IO.Pipes.PipeDirection]::Out,
            [IO.Pipes.PipeOptions]::None, [Security.Principal.TokenImpersonationLevel]::Anonymous)
        $pipe.Connect(10000)
        $writer = [IO.StreamWriter]::new($pipe)
        $reply = @{ Success = $false; Reason = 'ElevatedQueryFailed'; Data = $null; BytesRead = 0L; Detail = $null }
        $stream = $null
        try {
            if ($Action -eq 'Reliability') {
                # one drive without counters must not hide the others
                $reply.Data = @(Get-PhysicalDisk | ForEach-Object {
                        $id = [string]$_.DeviceId
                        $_ | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue -ErrorVariable missed |
                            Select-Object @{ n = 'DeviceId'; e = { $id } },Temperature,PowerOnHours,PowerCycleCount,Wear
                        if ($missed) { $reply.Detail += "Disk ${id}: $($missed[0].Exception.Message) " }
                    })
                $reply.Success = $reply.Data.Count -gt 0
            }
            else {
                $disk = Get-Disk -Number $DiskNumber
                if ($Action -eq 'DiskLookup') {
                    $reply.Data = $disk | Select-Object Size,IsOffline,@{ n = 'BusType'; e = { [string]$_.BusType } },Number
                    $reply.Success = $null -ne $reply.Data
                }
                elseif ($Expected -le 0 -or $disk.Size -ne $Expected -or $disk.IsOffline -or
                    $disk.BusType -in 'Virtual','File Backed Virtual','Spaces') {
                    $reply.Reason = 'InvalidSurfaceTarget'
                }
                else {
                    $reply.Reason = 'SurfaceOpenFailed'
                    $stream = [IO.File]::Open('\\.\PhysicalDrive' + $DiskNumber, 'Open', 'Read', 'ReadWrite')
                    $reply.Reason = 'SurfaceReadFailed'
                    $buffer = [byte[]]::new(1MB)
                    $timer = [Diagnostics.Stopwatch]::StartNew()
                    while ($reply.BytesRead -lt $Expected) {
                        $read = $stream.Read($buffer, 0, [int][math]::Min([long]1MB, ($Expected - $reply.BytesRead)))
                        if (-not $read) {
                            $reply.Reason = 'UnexpectedEndOfDevice'
                            break
                        }
                        $reply.BytesRead += $read
                        if ($timer.ElapsedMilliseconds -ge 1000) {
                            $writer.WriteLine([string]$reply.BytesRead)
                            $writer.Flush()
                            $timer.Restart()
                        }
                    }
                    if ($reply.BytesRead -eq $Expected) {
                        $reply.Reason = 'DeviceChanged'
                        $reply.Success = (Get-Disk -Number $DiskNumber).Size -eq $Expected
                    }
                }
            }
            if ($reply.Success) { $reply.Reason = $null }
        }
        catch {
            $reply.Success = $false
            $reply.Detail = "$($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
        }
        finally {
            if ($stream) { $stream.Dispose() }
            $writer.WriteLine(($reply | ConvertTo-Json -Depth 4 -Compress))
            $writer.Dispose()
            $pipe.Dispose()
        }
    }

    $name = 'KeeperRead' + [guid]::NewGuid().ToString('N')
    $system = [Environment]::GetFolderPath('System')
    $exe = [IO.Path]::Combine($system,'WindowsPowerShell\v1.0\powershell.exe')
    try {
        Write-Log "Opening private result pipe for $Operation on $label" -Severity Verbose
        $server = [IO.Pipes.NamedPipeServerStream]::new($name, [IO.Pipes.PipeDirection]::In, 1,
            [IO.Pipes.PipeTransmissionMode]::Byte, [IO.Pipes.PipeOptions]::Asynchronous)
        Write-Log "Created result pipe for $label" -Severity Verbose
    }
    catch {
        $result.Reason = 'ElevationFailed'
        Write-Log "Opening pipe for $label failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    # indentation is dropped because Windows limits the command line length
    $source = "& {$("$worker" -replace '(?m)^[ \t]+')} $name $Operation $Number $SizeBytes"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($source))
    $result.Reason = 'ElevationFailed'
    try {
        Write-Log "Requesting Windows approval for $Operation on $label" -Severity Info
        $child = Start-Process -FilePath $exe -WorkingDirectory $system -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop -ArgumentList @(
            '-NoProfile','-NonInteractive','-NoLogo','-EncodedCommand',$encoded
        )
        Write-Log "Started read-only Windows worker for $label, PID=$($child.Id)" -Severity Verbose
    }
    catch {
        $server.Dispose()
        $result.Message = "Windows could not start the administrator read, so $label was not read. This says nothing about the drive's condition."
        if ($_.Exception.GetBaseException().NativeErrorCode -eq 1223) {
            $result.Reason = 'ElevationDeclined'
            $result.Message = "The Windows prompt was declined, so $label was not read. This says nothing about the drive's condition."
        }
        Write-Log "UAC launch failed for $label ($($result.Reason)): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }

    $reader = $null
    $activity = "Surface scan of $label"
    $result.Message = "The administrator reader did not answer, so $label was not read. This says nothing about the drive's condition."
    try {
        Write-Log "Waiting for Windows read results for $label" -Severity Verbose
        $connection = $server.BeginWaitForConnection($null,$null)
        if (-not $connection.AsyncWaitHandle.WaitOne(20000)) {
            Write-Log "No Windows worker connected for $label in 20 seconds" -Severity Warning
            return $result
        }
        $server.EndWaitForConnection($connection)
        $reader = [IO.StreamReader]::new($server)
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while ($null -ne ($line = $reader.ReadLine())) {
            if ($line -match '^\d+$') {
                $result.BytesRead = [long]$line
                if ($result.BytesRead -gt 0 -and $result.BytesRead -le $SizeBytes) {
                    $eta = $clock.Elapsed.TotalSeconds * ($SizeBytes - $result.BytesRead) / $result.BytesRead
                    $status = '{0:N1} of {1:N1} GiB read' -f ($result.BytesRead / 1GB), ($SizeBytes / 1GB)
                    Write-Progress -Id 5 -Activity $activity -Status $status -PercentComplete ([int](100.0 * $result.BytesRead / $SizeBytes)) -SecondsRemaining ([int][math]::Min([int]::MaxValue, $eta))
                }
                continue
            }
            $reply = ConvertFrom-Json -InputObject $line -ErrorAction Stop
            $result.BytesRead = [long]$reply.BytesRead
            if ($reply.Success -is [bool] -and $reply.Success -and ($Operation -ne 'Surface' -or $result.BytesRead -eq $SizeBytes)) {
                $result.Success = $true
                $result.Reason = $result.Message = $null
                $result.Data = $reply.Data
                if ($reply.Detail) {
                    Write-Log "Windows $Operation returned no data for some drives. $($reply.Detail)" -Severity Warning
                }
                Write-Log "Windows $Operation completed for $label, bytes read=$($result.BytesRead)" -Severity Success
                return $result
            }
            $result.Reason = [string]$reply.Reason
            $result.Message = if ($Operation -eq 'Surface') {
                "Reading $label stopped after $($result.BytesRead) of $SizeBytes bytes. $(Get-KeeperReasonText -Reason $result.Reason -Target $label)"
            }
            else {
                "Windows returned no data for $label."
            }
            Write-Log "Windows $Operation failed for $label ($($reply.Reason)) $($reply.Detail)" -Severity Warning
            return $result
        }
        if ($result.BytesRead -gt 0) {
            $result.Reason = 'ReaderStopped'
            $result.Message = "The scan of $label was stopped after $($result.BytesRead) of $SizeBytes bytes. The drive did not report a read error."
        }
        Write-Log "Windows worker ended without a result for $label" -Severity Warning
    }
    catch {
        Write-Log "Reading Windows response for $label failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        if ($reader) { $reader.Dispose() }
        $child.Dispose()
        $server.Dispose()
        Write-Progress -Id 5 -Activity $activity -Completed
    }
    return $result
}
