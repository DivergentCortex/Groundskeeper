function New-KeeperFailure {
    <#
    .SYNOPSIS
        Log a failed operation and return its reason to the caller.
    #>
    param([string]$Reason, $Failure)
    if ($Failure) {
        $Reason += " failed at line $($Failure.InvocationInfo.ScriptLineNumber) ($($Failure.Exception.GetType().Name)): $($Failure.Exception.Message)"
    }
    Write-Log $Reason -Severity Error -WriteBackToHost $true
    [pscustomobject]@{ Success=$false; Reason=$Reason }
}

function Resolve-KeeperLiteralPath {
    <#
    .SYNOPSIS
        Resolve a filesystem path while refusing linked ancestors and roots.
    #>
    param([string]$Text)
    Write-Log "Starting path resolution on $Text" -Severity Verbose
    try {
        if ([string]::IsNullOrWhiteSpace($Text)) { return New-KeeperFailure 'An empty path is not a destination.' }
        $provider = $null
        $drive = $null
        $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Text, [ref]$provider, [ref]$drive)
        if ($provider.Name -ne 'FileSystem') { return New-KeeperFailure 'Only filesystem paths are supported.' }
        $path = [IO.Path]::GetFullPath($path)
        if ($path -eq [IO.Path]::GetPathRoot($path)) { return New-KeeperFailure 'Refusing a drive root.' }
        $path = $path.TrimEnd([IO.Path]::DirectorySeparatorChar)
        for ($part = $path; $part; $part = [IO.Path]::GetDirectoryName($part)) {
            $item = Get-Item -LiteralPath $part -Force -ErrorAction Ignore
            if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                return New-KeeperFailure "Refusing linked path $part."
            }
        }
        Write-Log "Resolved $path" -Severity Verbose
        return $path
    } catch {
        return New-KeeperFailure "path resolution on $Text" $_
    }
}

function Assert-KeeperSource {
    <#
    .SYNOPSIS
        Check the test boundary, mounts and optional open-file evidence.
    #>
    param([string]$Source, [switch]$CheckUse, [switch]$Recoverable)
    Write-Log "Starting source check on $Source" -Severity Verbose
    try {
        if (-not (Test-KeeperTestBoundary -Path $Source).Allowed) { return New-KeeperFailure 'Source outside test boundary.' }
        $resolved = Resolve-KeeperLiteralPath $Source
        if ($resolved -isnot [string]) { return $resolved }
        $mounts = @(Get-KeeperMountPoint)
        if ($IsLinux -and !$mounts.Count) { return New-KeeperFailure 'Mount table unavailable.' }
        $prefix = $Source + [IO.Path]::DirectorySeparatorChar
        foreach ($protected in @($HOME) + $mounts) {
            if ($protected -eq $Source -or $protected.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                return New-KeeperFailure "Refusing home or a mounted filesystem at $protected."
            }
        }
        if ($CheckUse) {
            $held = Get-KeeperActiveProcessPath -RootPrefix @($Source)
            if (!$held.Success) { return New-KeeperFailure 'Could not check open files.' }
            if ($held.Paths.Count) {
                $holder = if ($held.Holder) { $held.Holder } else { 'unknown program' }
                if ($IsLinux -and !$held.Holder) {
                    foreach ($processFolder in [IO.Directory]::GetDirectories('/proc')) {
                        if ([IO.Path]::GetFileName($processFolder) -notmatch '^\d+$') { continue }
                        $ref = Get-KeeperProcessReference -ProcDirectory $processFolder -RootPrefix @($Source)
                        if ($ref.Paths.Count) { $holder = "$($ref.ProgramName) PID $([IO.Path]::GetFileName($processFolder))"; break }
                    }
                }
                return New-KeeperFailure "In use by $holder. Close the program and retry."
            }
            if (!$Recoverable -and ($held.Reduced -or $held.Unreadable)) {
                return New-KeeperFailure "Incomplete open-file check for $Source ($($held.Unreadable) unreadable). Original retained."
            }
        }
        Write-Log "Source checks passed for $Source" -Severity Verbose
    } catch {
        return New-KeeperFailure "source check on $Source" $_
    }
}

function Read-KeeperTransferWorker {
    <#
    .SYNOPSIS
        Inspect, copy or hash one path and queue diagnostics for the pool.
    #>
    param($Item, $SyncHash, $Root, $Mode, $State, $Target)
    $path = $Item
    $SyncHash.LogQueue.Enqueue(@{Severity='Verbose'; Message="$Mode starting for $path"})
    try {
        if ($Mode -eq 'Inspect') {
            $children = @()
            $entry = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            $key = $path.Substring($Root.Length).TrimStart([IO.Path]::DirectorySeparatorChar)
            $kind = if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { 'Link' }
                    elseif ($entry.PSIsContainer) { 'Directory' } else { 'File' }
            $target = ''
            $length = 0L
            if ($kind -eq 'Link') {
                $target = $entry.LinkTarget
                if (!$key -or !$target -or [IO.Path]::IsPathRooted($target)) { return [pscustomobject]@{Success=$false;Reason="Unsafe link $path"} }
                $real = [IO.Path]::GetFullPath([IO.Path]::Combine([IO.Path]::GetDirectoryName($path), $target))
                if (!$real.StartsWith($Root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::Ordinal)) {
                    return [pscustomobject]@{Success=$false;Reason="Link outside the source tree at $path"}
                }
            } elseif ($kind -eq 'Directory') {
                $children = [IO.Directory]::GetFileSystemEntries($path)
            } else {
                if ($IsLinux -and $entry.UnixStat -and $entry.UnixStat.ItemType -ne 'File') {
                    return [pscustomobject]@{Success=$false;Reason="Unsupported special file $path"}
                }
                $length = $entry.Length
            }
            $result = [pscustomobject]@{ Children=$children; Success=$true;
                Path=$path; Key=$key; Kind=$kind; Length=$length; Target=$target
                Stamp=$entry.LastWriteTimeUtc.Ticks; Hash=$null
            }
        } else {
            $reader = [IO.File]::OpenRead($path)
            $writer = $null
            $digest = $null
            try {
                if ($Mode -eq 'Copy') {
                    $writer = [IO.File]::Open($Target[$path], 'CreateNew', 'Write', 'None')
                }
                $algorithm = if ($Mode -eq 'MD5') { 'MD5' } else { 'SHA256' }
                $digest = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::new($algorithm))
                $buffer = [byte[]]::new(1MB)
                while (($n = $reader.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $digest.AppendData($buffer, 0, $n)
                    if ($writer) { $writer.Write($buffer, 0, $n) }
                    [Threading.Monitor]::Enter($State)
                    try {
                        $State.Done += $n
                        $ms = $State.Timer.ElapsedMilliseconds
                        if ($ms -ge $State.Next) {
                            $State.Next = $ms + 1000
                            $eta = [math]::Max(0, [int]($ms / 1000 * ($State.Bytes / $State.Done - 1)))
                            $SyncHash.LogQueue.Enqueue(@{Severity='Info';Message="$($State.Phase) $path $($State.Done)/$($State.Bytes) bytes elapsed $($State.Timer.Elapsed) ETA $eta s"})
                        }
                    } finally { [Threading.Monitor]::Exit($State) }
                }
                if ($writer) { $writer.Flush($true) }
                $result = [pscustomobject]@{Success=$true; Path=$path; Hash=[BitConverter]::ToString($digest.GetHashAndReset()).Replace('-', '')}
            } finally {
                if ($digest) { $digest.Dispose() }
                $reader.Dispose()
                if ($writer) { $writer.Dispose() }
            }
            if ($Mode -eq 'Copy') {
                $out = $Target[$path]
                [IO.File]::SetLastWriteTimeUtc($out, [IO.File]::GetLastWriteTimeUtc($path))
                if ($IsLinux) { [IO.File]::SetUnixFileMode($out, [IO.File]::GetUnixFileMode($path)) }
            }
        }
        $SyncHash.LogQueue.Enqueue(@{Severity='Verbose'; Message="$Mode completed for $path"})
        return $result
    } catch {
        $message = "$Mode on $path failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        $SyncHash.LogQueue.Enqueue(@{Severity='Error'; Message=$message})
        return [pscustomobject]@{Success=$false; Reason=$message}
    }
}

function Invoke-KeeperTransferBatch {
    <#
    .SYNOPSIS
        Run a bounded batch and check its results before accepting any entry.
    #>
    param($Paths, $Mode, $Root, $State, $Target)
    Write-Log "$Mode starting for $($Paths.Count) entries under $Root" -Severity Verbose
    $arguments = @{Mode=$Mode;Root=$Root;State=$State;Target=$Target}
    try {
        if ($Mode -eq 'Inspect' -and $Paths.Count -lt 8) {
            $local = @{LogQueue=[Collections.Concurrent.ConcurrentQueue[object]]::new()}
            $records = @(foreach ($path in $Paths) { Read-KeeperTransferWorker -Item $path -SyncHash $local @arguments })
            foreach ($line in $local.LogQueue) { Write-Log $line.Message -Severity $line.Severity }
        } else {
            $records = @(Invoke-RunspacePool -InputObject $Paths -WorkerName Read-KeeperTransferWorker -Argument $arguments `
                -ThreadCount 4 -ProgressActivity "$Mode $Root" -SyncHash $script:SyncHash -ErrorAction Stop)
            if ($script:SyncHash.InvokeRunspacePool_Errors.Count) { return New-KeeperFailure "Incomplete $Mode under $Root" }
        }
    } catch { return New-KeeperFailure "$Mode under $Root" $_ }
    if ($records.Count -ne $Paths.Count) { return New-KeeperFailure "Missing $Mode results under $Root" }
    foreach ($record in $records) {
        if (!$record.Success) { return New-KeeperFailure $record.Reason }
    }
    Write-Log "$Mode verified $($records.Count) results under $Root" -Severity Verbose
    return [pscustomobject]@{Success=$true;Records=$records}
}

function Get-KeeperTransferTree {
    <#
    .SYNOPSIS
        Collect exact relative names, lengths, stamps and link targets.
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
            if ($tree.ContainsKey($entry.Key)) { return New-KeeperFailure "Duplicate path $($entry.Path)" }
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
    #>
    param($Original, $Current, [switch]$CheckStamp)
    if ($Current -isnot [Collections.IDictionary]) { return $Current }
    Write-Log "Comparing $($Original[''].Path) with $($Current[''].Path)" -Severity Verbose
    if ($Original.get_Count() -ne $Current.get_Count()) { return New-KeeperFailure 'Tree changed or entry count differs.' }
    foreach ($pair in $Original.GetEnumerator()) {
        $a = $pair.Value
        $b = $Current[$pair.Key]
        if (!$b -or $a.Kind -ne $b.Kind -or $a.Length -ne $b.Length -or $a.Target -cne $b.Target -or
            ($CheckStamp -and $a.Stamp -ne $b.Stamp)) {
            return New-KeeperFailure "Changed or missing entry $($a.Path)"
        }
    }
    Write-Log "Tree matched $($Original[''].Path)" -Severity Verbose
}

function Start-KeeperTransferPhase {
    <#
    .SYNOPSIS
        Reset byte counters for the next foreground operation.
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
        return New-KeeperFailure "stream processing on $Name" $_
    }
}

function Get-KeeperStreamHash {
    <#
    .SYNOPSIS
        Open a file for a single streaming digest.
    #>
    param($State, $File, [IO.Stream]$Writer, [string]$Algorithm='SHA256')
    Write-Log "Opening $($File.Path) for $Algorithm" -Severity Verbose
    try { $reader = [IO.File]::OpenRead($File.Path) }
    catch { return New-KeeperFailure "Open $($File.Path)" $_ }
    try { $hash = Copy-KeeperVerifiedStream $State $File.Path $reader $Writer $Algorithm }
    finally { $reader.Dispose() }
    if ($hash -isnot [string]) { return $hash }
    Write-Log "$Algorithm complete for $($File.Path)" -Severity Verbose
    return $hash
}

function Test-KeeperFileHashes {
    <#
    .SYNOPSIS
        Compare recorded SHA-256 values with a new read of every file.
    #>
    param($State, $Tree, $Other)
    Write-Log "Checking file hashes under $($Other[''].Path)" -Severity Verbose
    $paths = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($file in $Tree.get_Values()) {
        if ($file.Kind -eq 'File') { $paths.Add($Other[$file.Key].Path, $file) }
    }
    if ($paths.Count -gt 1) {
        $batch = Invoke-KeeperTransferBatch @($paths.Keys) Hash $Other[''].Path $State
        if (!$batch.Success) { return $batch }
        foreach ($record in $batch.Records) {
            if ($paths[$record.Path].Hash -ne $record.Hash) { return New-KeeperFailure "Checksum mismatch for $($record.Path)" }
        }
    } elseif ($paths.Count) {
        $file = @($paths.Values)[0]
        $hash = Get-KeeperStreamHash $State $Other[$file.Key]
        if ($hash -isnot [string]) { return $hash }
        if ($file.Hash -ne $hash) { return New-KeeperFailure "Checksum mismatch for $($file.Path)" }
    }
    Write-Log "Verified $($paths.Count) file hashes at $($Other[''].Path)" -Severity Verbose
}
