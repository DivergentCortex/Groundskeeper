function Resolve-KeeperLiteralPath {
    <#
    .SYNOPSIS
        Resolve a filesystem path while refusing linked ancestors and roots.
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
        Checks each parent before accepting the resolved filesystem path.
    #>
    param([string]$Text)
    try {
        Write-Log "Starting path resolution on $Text" -Severity Verbose
        if ([string]::IsNullOrWhiteSpace($Text)) {
            $reason = 'An empty path is not a destination.'
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        $provider = $null
        $drive = $null
        $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Text, [ref]$provider, [ref]$drive)
        if ($provider.Name -ne 'FileSystem') {
            $reason = 'Only filesystem paths are supported.'
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        $path = [IO.Path]::GetFullPath($path)
        if ($path -eq [IO.Path]::GetPathRoot($path)) {
            $reason = 'Refusing a drive root.'
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        $path = $path.TrimEnd([IO.Path]::DirectorySeparatorChar)
        $parts = [Collections.Generic.Stack[string]]::new()
        for ($part = $path; $part; $part = [IO.Path]::GetDirectoryName($part)) {
            $parts.Push($part)
        }
        Write-Log "Resolved provider path $path" -Severity Verbose
    } catch {
        $reason = "Path resolution on $Text failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log -Message $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    foreach ($part in $parts) {
        try {
            Write-Log "Checking path component $part" -Severity Verbose
            $attributes = [IO.File]::GetAttributes($part)
            Write-Log "Read path component $part ($attributes)" -Severity Verbose
        } catch [IO.FileNotFoundException] {
            if ($part -ceq $path) {
                Write-Log "No existing item at $part" -Severity Verbose
                continue
            }
            $reason = "Missing parent $part at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log -Message $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        } catch {
            $reason = "Cannot inspect $part at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log -Message $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        if ($attributes -band [IO.FileAttributes]::ReparsePoint) {
            $reason = "Refusing linked path $part."
            Write-Log -Message $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    }
    Write-Log "Resolved $path" -Severity Verbose
    return $path
}

function Assert-KeeperSource {
    <#
    .SYNOPSIS
        Check the test boundary, mounts and optional open-file evidence.
    .DESCRIPTION
        Protects mounted filesystems and refuses unsafe process evidence before removal.
    #>
    param([string]$Source, [switch]$CheckUse, [switch]$Recoverable)
    Write-Log "Starting source check on $Source" -Severity Verbose
    if (-not (Test-KeeperTestBoundary -Path $Source).Allowed) {
        $reason = 'Source outside test boundary.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    $resolved = Resolve-KeeperLiteralPath $Source
    if ($resolved -isnot [string]) { return $resolved }
    $mounts = @(Get-KeeperMountPoint)
    if ($IsLinux -and !$mounts.Count) {
        $reason = 'Mount table unavailable.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    $prefix = $Source + [IO.Path]::DirectorySeparatorChar
    foreach ($protected in @($HOME) + $mounts) {
        if ($protected -eq $Source -or $protected.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $reason = "Refusing home or a mounted filesystem at $protected."
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    }
    if ($CheckUse) {
        $held = Get-KeeperActiveProcessPath -RootPrefix @($Source)
        if (!$held.Success) {
            $reason = 'Could not check open files.'
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        if ($held.Paths.Count) {
            $holder = if ($held.Holder) { $held.Holder } else { 'unknown program' }
            $reason = "In use by $holder. Close the program and retry."
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        if (!$Recoverable -and $held.Reduced) {
            $reason = "Reduced process scan cannot establish open handles for $Source. Original retained."
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        if (!$Recoverable -and $held.Unreadable) {
            if (!$IsLinux -or !$held.ProcessCount -or $held.RelevantUnreadable) {
                $reason = "Incomplete open-file check for $Source ($($held.Unreadable) unreadable). Original retained."
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            Write-Log "Process scan skipped $($held.Unreadable) unrelated reads for $Source" -Severity Verbose
        }
    }
    Write-Log "Source checks passed for $Source" -Severity Verbose
}

function Read-KeeperTransferWorker {
    <#
    .SYNOPSIS
        Inspect, copy or hash one path and queue diagnostics for the pool.
    .DESCRIPTION
        Reports status and failures to the shared runspace diagnostics table.
    #>
    param($Item, $SyncHash, $Root, $Mode)
    $path = $Item
    $SyncHash.'Read-KeeperTransferWorker_WorkerStatus'[$path] = 'Running'
    $result = $null
    $progress = $SyncHash.'Read-KeeperTransferWorker_Progress'
    $Target = $SyncHash.'Read-KeeperTransferWorker_Target'
    $SyncHash.LogQueue.Enqueue(@{Severity='Verbose'; Message="$Mode starting for $path"})
    try {
        if ($Mode -eq 'Inspect') {
            try {
                $children = @()
                $entry = Get-Item -LiteralPath $path -Force -ErrorAction Stop
                $key = $path.Substring($Root.Length).TrimStart([IO.Path]::DirectorySeparatorChar)
                $kind = if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { 'Link' }
                        elseif ($entry.PSIsContainer) { 'Directory' } else { 'File' }
                $target = ''
                $length = 0L
                if ($kind -eq 'Link') {
                    $target = $entry.LinkTarget
                    if (!$key -or !$target -or $entry.LinkType -ne 'SymbolicLink') { $result = [pscustomobject]@{Success=$false;Reason="Unsafe link $path"}; return $result }
                } elseif ($kind -eq 'Directory') {
                    $children = [IO.Directory]::GetFileSystemEntries($path)
                } else {
                    if ($IsLinux -and $entry.UnixStat -and $entry.UnixStat.ItemType -ne 'File') {
                        $result = [pscustomobject]@{Success=$false;Reason="Unsupported special file $path"}; return $result
                    }
                    $length = $entry.Length
                }
                $result = [pscustomobject]@{ Children=$children; Success=$true;
                    Path=$path; Key=$key; Kind=$kind; Length=$length; Target=$target
                    Stamp=$entry.LastWriteTimeUtc.Ticks; Hash=$null
                }
            } catch {
                $result = [pscustomobject]@{Success=$false; Reason="Inspect $path failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"}
                return $result
            }
        } else {
            try {
                $reader = [IO.File]::OpenRead($path)
            } catch {
                $result = [pscustomobject]@{Success=$false; Reason="Open $path failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"}
                return $result
            }
            $writer = $null
            $digest = $null
            try {
                try {
                    if ($Mode -eq 'Copy') {
                        $writer = [IO.File]::Open($Target[$path], 'CreateNew', 'Write', 'None')
                    }
                } catch {
                    $result = [pscustomobject]@{Success=$false; Reason="Create copy of $path failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"}
                    return $result
                }
                try {
                    $algorithm = if ($Mode -eq 'MD5') { 'MD5' } else { 'SHA256' }
                    $digest = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::new($algorithm))
                    $buffer = [byte[]]::new(1MB)
                    while (($n = $reader.Read($buffer, 0, $buffer.Length)) -gt 0) {
                        $digest.AppendData($buffer, 0, $n)
                        if ($writer) { $writer.Write($buffer, 0, $n) }
                        [Threading.Monitor]::Enter($progress)
                        try {
                            $progress.Done = $progress.Done + $n
                            $ms = $progress.Timer.ElapsedMilliseconds
                            if ($ms -ge $progress.Next) {
                                $progress.Next = $ms + 1000
                                $eta = [math]::Max(0, [int]($ms / 1000 * ($progress.Bytes / $progress.Done - 1)))
                                $SyncHash.LogQueue.Enqueue(@{Severity='Verbose';Message="$($progress.Phase) $path $($progress.Done)/$($progress.Bytes) bytes elapsed $($progress.Timer.Elapsed) ETA $eta s"})
                            }
                        } finally { [Threading.Monitor]::Exit($progress) }
                    }
                    if ($writer) { $writer.Flush($true) }
                    $result = [pscustomobject]@{Success=$true; Path=$path; Hash=[BitConverter]::ToString($digest.GetHashAndReset()).Replace('-', '')}
                } catch {
                    $result = [pscustomobject]@{Success=$false; Reason="Stream $path failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"}
                    return $result
                }
            } finally {
                if ($digest) { $digest.Dispose() }
                $reader.Dispose()
                if ($writer) { $writer.Dispose() }
            }
            try {
                if ($Mode -eq 'Copy') {
                    $out = $Target[$path]
                    [IO.File]::SetLastWriteTimeUtc($out, [IO.File]::GetLastWriteTimeUtc($path))
                    if ($IsLinux) { [IO.File]::SetUnixFileMode($out, [IO.File]::GetUnixFileMode($path)) }
                }
            } catch {
                $result = [pscustomobject]@{Success=$false; Reason="Preserve metadata for $path failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"}
                return $result
            }
        }
        return $result
    } finally {
        if ($result.Success) {
            $SyncHash.'Read-KeeperTransferWorker_Results'[$path] = $result
            $SyncHash.'Read-KeeperTransferWorker_WorkerStatus'[$path] = 'Complete'
            $SyncHash.LogQueue.Enqueue(@{Severity='Verbose';Message="$Mode completed for $path"})
        } else {
            $SyncHash.'Read-KeeperTransferWorker_Errors'.Enqueue([pscustomobject]@{Operation=$Mode;Target=$path;Message=$result.Reason})
            $SyncHash.'Read-KeeperTransferWorker_WorkerStatus'[$path] = 'Failed'
            $SyncHash.LogQueue.Enqueue(@{Severity='Error';Message=$result.Reason})
        }
    }
}

function Invoke-KeeperTransferBatch {
    <#
    .SYNOPSIS
        Run a bounded batch and check its results before accepting any entry.
    .DESCRIPTION
        Checks returned counts and retained worker diagnostics before accepting the data.
    #>
    param($Paths, $Mode, $Root, $State, $Target)
    Write-Log "$Mode starting for $($Paths.Count) entries under $Root" -Severity Verbose
    $sync = $script:SyncHash
    $sync.'Read-KeeperTransferWorker_Input' = $Paths
    $sync.'Read-KeeperTransferWorker_Target' = $Target
    $sync.'Read-KeeperTransferWorker_Steps' = @($Mode)
    $sync.'Read-KeeperTransferWorker_Results' = [Collections.Concurrent.ConcurrentDictionary[string,object]]::new([StringComparer]::Ordinal)
    $sync.'Read-KeeperTransferWorker_WorkerStatus' = [Collections.Concurrent.ConcurrentDictionary[string,string]]::new([StringComparer]::Ordinal)
    $sync.'Read-KeeperTransferWorker_Errors' = [Collections.Concurrent.ConcurrentQueue[object]]::new()
    $sync.'Read-KeeperTransferWorker_Progress' = [hashtable]::Synchronized(@{Done=0L;Next=0L;Phase=$State.Phase;Timer=$State.Timer;Bytes=$State.Bytes})
    $arguments = @{Mode=$Mode;Root=$Root}
    try {
        $records = @(Invoke-RunspacePool -InputObject $Paths -WorkerName Read-KeeperTransferWorker -Argument $arguments `
            -ThreadCount 4 -ProgressActivity "$Mode $Root" -SyncHash $sync -ErrorAction Stop)
    } catch {
        $reason = "$Mode under $Root failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    if ($sync.InvokeRunspacePool_Errors.Count) {
        $reason = "Incomplete $Mode under $Root"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    if ($sync.'Read-KeeperTransferWorker_Errors'.Count) {
        $first = $sync.'Read-KeeperTransferWorker_Errors'.ToArray()[0]
        $reason = "$($first.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    if ($sync.'Read-KeeperTransferWorker_Results'.Count -ne $Paths.Count -or
        $sync.'Read-KeeperTransferWorker_WorkerStatus'.Count -ne $Paths.Count -or
        $sync.'Read-KeeperTransferWorker_WorkerStatus'.Values -contains 'Failed') {
        $reason = "Incomplete worker evidence for $Mode under $Root"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    if ($records.Count -ne $Paths.Count) {
        $reason = "Missing $Mode results under $Root"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    foreach ($record in $records) {
        if (!$record.Success) {
            $reason = $record.Reason
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    }
    Write-Log "$Mode verified $($records.Count) results under $Root" -Severity Verbose
    return [pscustomobject]@{Success=$true;Records=$records}
}

function Get-KeeperTransferTree {
    <#
    .SYNOPSIS
        Collect exact relative names, lengths, stamps and link targets.
    .DESCRIPTION
        Enumerates in waves without following symbolic links.
    #>
    param([string]$Root)
    Write-Log "Reading tree at $Root" -Severity Verbose
    $tree = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $paths = @($Root)
    while ($paths.Count) {
        Write-Progress -Activity 'Reading tree' -Status "$($tree.get_Count()) entries" -CurrentOperation $paths[0]
        $batch = Invoke-KeeperTransferBatch $paths Inspect $Root
        if (!$batch.Success) { return $batch }
        $next = [Collections.Generic.List[string]]::new()
        foreach ($entry in $batch.Records) {
            if ($tree.ContainsKey($entry.Key)) {
                $reason = "Duplicate path $($entry.Path)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            $tree.Add($entry.Key, $entry)
            foreach ($child in $entry.Children) { $next.Add($child) }
            $entry.Children = $null
        }
        $paths = $next.ToArray()
    }
    Write-Log "Read $($tree.get_Count()) entries at $Root" -Severity Verbose
    return $tree
}

function Compare-KeeperTransferTree {
    <#
    .SYNOPSIS
        Require matching entries and optionally matching timestamps.
    .DESCRIPTION
        Returns a failure for the first changed or missing entry.
    #>
    param($Original, $Current, [switch]$CheckStamp)
    if ($Current -isnot [Collections.IDictionary]) { return $Current }
    Write-Log "Comparing $($Original[''].Path) with $($Current[''].Path)" -Severity Verbose
    if ($Original.get_Count() -ne $Current.get_Count()) {
        $reason = 'Tree changed or entry count differs.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    foreach ($pair in $Original.GetEnumerator()) {
        $a = $pair.Value
        $b = $Current[$pair.Key]
        if (!$b -or $a.Kind -ne $b.Kind -or $a.Length -ne $b.Length -or $a.Target -cne $b.Target -or
            ($CheckStamp -and $a.Stamp -ne $b.Stamp)) {
            $reason = "Changed or missing entry $($a.Path)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    }
    Write-Log "Tree matched $($Original[''].Path)" -Severity Verbose
}

function Start-KeeperTransferPhase {
    <#
    .SYNOPSIS
        Reset byte counters for the next foreground operation.
    .DESCRIPTION
        Starts elapsed time measurement for the new phase.
    #>
    param($State, [string]$Phase)
    $State.Phase = $Phase
    $State.Done = 0L
    $State.Timer.Restart()
    $State.Next = 0L
    Write-Log "$Phase $($State.Source) ($($State.Bytes) bytes)" -Severity Info -WriteBackToHost $true
}

function Copy-KeeperVerifiedStream {
    <#
    .SYNOPSIS
        Hash a stream and optionally copy it while reporting progress.
    .DESCRIPTION
        Uses a bounded buffer shared by sequential reads of the same operation.
    #>
    param($State, [string]$Name, [IO.Stream]$Reader, [IO.Stream]$Writer, [string]$Algorithm='SHA256')
    Write-Log "Starting stream processing on $Name" -Severity Verbose
    try {
        $digest = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::new($Algorithm))
        try {
            do {
                $count = $Reader.Read($State.Buffer, 0, $State.Buffer.Length)
                if ($count) {
                    $digest.AppendData($State.Buffer, 0, $count)
                    if ($Writer) { $Writer.Write($State.Buffer, 0, $count) }
                    $State.Done += $count
                }
                $ms = $State.Timer.ElapsedMilliseconds
                if ($ms -ge $State.Next) {
                    $State.Next = $ms + 400
                    $fraction = $State.Done / [math]::Max(1L, $State.Bytes)
                    $eta = if ($fraction -gt 0) { [int][math]::Min(2147483647, [math]::Max(0, $ms / 1000 * (1 / $fraction - 1))) } else { -1 }
                    Write-Progress -Activity $State.Phase -CurrentOperation $Name -Status "$($State.Done) / $($State.Bytes) bytes, elapsed $($State.Timer.Elapsed.ToString('hh\:mm\:ss'))" -PercentComplete ([math]::Min(100.0, 100 * $fraction)) -SecondsRemaining $eta
                }
            } while ($count)
            Write-Log "Stream read complete for $Name" -Severity Verbose
            return [BitConverter]::ToString($digest.GetHashAndReset()).Replace('-', '')
        } finally { $digest.Dispose() }
    } catch {
        $reason = "stream processing on $Name failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
}

function Get-KeeperStreamHash {
    <#
    .SYNOPSIS
        Open a file for a single streaming digest.
    .DESCRIPTION
        Closes the source after computing the requested digest.
    #>
    param($State, $File, [IO.Stream]$Writer, [string]$Algorithm='SHA256')
    try {
        Write-Log "Opening $($File.Path) for $Algorithm" -Severity Verbose
        $reader = [IO.File]::OpenRead($File.Path)
        Write-Log "Opened $($File.Path) for $Algorithm" -Severity Verbose
    }
    catch {
        $reason = "Open $($File.Path) failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    try { $hash = Copy-KeeperVerifiedStream $State $File.Path $reader $Writer $Algorithm }
    finally { $reader.Dispose() }
    if ($hash -isnot [string]) { return $hash }
    Write-Log "$Algorithm complete for $($File.Path)" -Severity Verbose
    return $hash
}

function Test-KeeperFileHashes {
    <#
    .SYNOPSIS
        Compare recorded digest values with a new read of every file.
    .DESCRIPTION
        Dispatches independent files to the shared pool and compares their digests.
    #>
    param($State, $Tree, $Other, [ValidateSet('SHA256','MD5')][string]$Algorithm='SHA256')
    Write-Log "Checking file hashes under $($Other[''].Path)" -Severity Verbose
    $paths = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($file in $Tree.get_Values()) {
        if ($file.Kind -eq 'File') { $paths.Add($Other[$file.Key].Path, $file) }
    }
    if ($paths.Count -gt 1) {
        $mode = if ($Algorithm -eq 'MD5') { 'MD5' } else { 'Hash' }
        $batch = Invoke-KeeperTransferBatch @($paths.Keys) $mode $Other[''].Path $State
        if (!$batch.Success) { return $batch }
        foreach ($record in $batch.Records) {
            if ($paths[$record.Path].Hash -ne $record.Hash) {
                $reason = "Checksum mismatch for $($record.Path)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
        }
    } elseif ($paths.Count) {
        $file = @($paths.Values)[0]
        $hash = Get-KeeperStreamHash $State $Other[$file.Key] -Algorithm $Algorithm
        if ($hash -isnot [string]) { return $hash }
        if ($file.Hash -ne $hash) {
            $reason = "Checksum mismatch for $($file.Path)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    }
    Write-Log "Verified $($paths.Count) file hashes at $($Other[''].Path)" -Severity Verbose
}
