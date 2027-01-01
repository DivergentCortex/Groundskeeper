# A named operation has one source, one destination and one foreground lifetime.
# An error ends that operation. It must never fall through to catalog cleanup.
function Resolve-KeeperLiteralPath {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { Write-Error 'An empty path is not a destination.' -ErrorAction Stop }
    $provider = $null
    $drive = $null
    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Text, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') { Write-Error 'Only filesystem paths are supported.' -ErrorAction Stop }
    $path = [IO.Path]::GetFullPath($path)
    if ($path -eq [IO.Path]::GetPathRoot($path)) { Write-Error 'Refusing a drive root.' -ErrorAction Stop }
    $path = $path.TrimEnd([IO.Path]::DirectorySeparatorChar)
    for ($part = $path; $part; $part = [IO.Path]::GetDirectoryName($part)) {
        $item = Get-Item -LiteralPath $part -Force -ErrorAction Ignore
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Write-Error "Refusing linked path $part." -ErrorAction Stop
        }
    }
    return $path
}

function Assert-KeeperSource {
    param([string]$Source, [switch]$CheckUse)
    if (-not (Test-KeeperTestBoundary -Path $Source).Allowed) { Write-Error 'Source outside test boundary.' -ErrorAction Stop }
    $null = Resolve-KeeperLiteralPath $Source
    $mounts = @(Get-KeeperMountPoint)
    if ($IsLinux -and !$mounts.Count) { Write-Error 'Mount table unavailable.' -ErrorAction Stop }
    $prefix = $Source + [IO.Path]::DirectorySeparatorChar
    foreach ($protected in @($HOME) + $mounts) {
        if ($protected -eq $Source -or $protected.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            Write-Error "Refusing home or a mounted filesystem at $protected." -ErrorAction Stop
        }
    }
    if ($CheckUse) {
        $held = Get-KeeperActiveProcessPath -RootPrefix @($Source)
        if (!$held.Success) { Write-Error 'Could not check open files.' -ErrorAction Stop }
        if ($held.Paths.Count) {
            $holder = 'unknown program'
            if ($IsLinux) {
                foreach ($processFolder in [IO.Directory]::GetDirectories('/proc')) {
                    if ([IO.Path]::GetFileName($processFolder) -notmatch '^\d+$') { continue }
                    $ref = Get-KeeperProcessReference -ProcDirectory $processFolder -RootPrefix @($Source)
                    if ($ref.Paths.Count) { $holder = "$($ref.ProgramName) PID $([IO.Path]::GetFileName($processFolder))"; break }
                }
            }
            Write-Error "In use by $holder. Close the program and retry." -ErrorAction Stop
        }
    }
}

function Get-KeeperTransferTree {
    param([string]$Root)
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($Root)
    $tree = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $elapsed = [Diagnostics.Stopwatch]::StartNew()
    $next = 500
    while ($pending.Count) {
        if ($elapsed.ElapsedMilliseconds -ge $next) {
            $next = $elapsed.ElapsedMilliseconds + 500
            Write-Progress -Id 4798 -Activity 'Reading tree' -Status "$($tree.get_Count()) entries, elapsed $($elapsed.Elapsed)" -CurrentOperation $pending.Peek()
        }
        $path = $pending.Pop()
        $entry = Get-Item -LiteralPath $path -Force -ErrorAction Stop
        $key = $path.Substring($Root.Length).TrimStart([IO.Path]::DirectorySeparatorChar)
        $kind = if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { 'Link' }
                elseif ($entry.PSIsContainer) { 'Directory' } else { 'File' }
        $target = ''
        $length = 0L
        if ($kind -eq 'Link') {
            $target = $entry.LinkTarget
            if (!$key -or !$target -or [IO.Path]::IsPathRooted($target)) { Write-Error "Unsafe link $path" -ErrorAction Stop }
            $real = [IO.Path]::GetFullPath([IO.Path]::Combine([IO.Path]::GetDirectoryName($path), $target))
            if (!$real.StartsWith($Root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::Ordinal)) {
                Write-Error "Link outside the source tree at $path" -ErrorAction Stop
            }
        } elseif ($kind -eq 'Directory') {
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($path)) { $pending.Push($child) }
        } else {
            if ($IsLinux -and $entry.UnixStat -and $entry.UnixStat.ItemType -ne 'File') {
                Write-Error "Unsupported special file $path" -ErrorAction Stop
            }
            $length = $entry.Length
        }
        $tree.Add($key, [pscustomobject]@{
            Path=$path; Key=$key; Kind=$kind; Length=$length; Target=$target
            Stamp=$entry.LastWriteTimeUtc.Ticks; Hash=$null
        })
    }
    return $tree
}

function Compare-KeeperTransferTree {
    param($Original, $Current, [switch]$CheckStamp)
    if ($Original.get_Count() -ne $Current.get_Count()) { Write-Error 'Tree changed or entry count differs.' -ErrorAction Stop }
    foreach ($pair in $Original.GetEnumerator()) {
        $a = $pair.Value
        $b = $Current[$pair.Key]
        if (!$b -or $a.Kind -ne $b.Kind -or $a.Length -ne $b.Length -or $a.Target -cne $b.Target -or
            ($CheckStamp -and $a.Stamp -ne $b.Stamp)) {
            Write-Error "Changed or missing entry $($a.Path)" -ErrorAction Stop
        }
    }
}

function Start-KeeperTransferPhase {
    param($State, [string]$Phase)
    $State.Phase = $Phase
    $State.Done = 0L
    $State.Timer.Restart()
    $State.Next = 0L
    Write-Log "$Phase $($State.Source) ($($State.Bytes) bytes)" -Severity Info -WriteBackToHost $true
}

function Copy-KeeperVerifiedStream {
    # One stream at a time. ZIP entries share a cursor and must be closed in order.
    param($State, [string]$Name, [IO.Stream]$Reader, [IO.Stream]$Writer, [string]$Algorithm='SHA256')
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
                Write-Progress -Id 4798 -Activity $State.Phase -CurrentOperation $Name -Status "$($State.Done) / $($State.Bytes) bytes, elapsed $($State.Timer.Elapsed.ToString('hh\:mm\:ss'))" -PercentComplete ([math]::Min(100.0, 100 * $fraction)) -SecondsRemaining $eta
            }
        } while ($count)
        return [BitConverter]::ToString($digest.GetHashAndReset()).Replace('-', '')
    } finally { $digest.Dispose() }
}

function Get-KeeperStreamHash {
    param($State, $File, [IO.Stream]$Writer, [string]$Algorithm='SHA256')
    $reader = [IO.File]::OpenRead($File.Path)
    try { Copy-KeeperVerifiedStream $State $File.Path $reader $Writer $Algorithm }
    finally { $reader.Dispose() }
}

function Test-KeeperFileHashes {
    param($State, $Tree, $Other)
    foreach ($file in $Tree.get_Values()) {
        if ($file.Kind -ne 'File') { continue }
        $hash = Get-KeeperStreamHash $State $Other[$file.Key]
        if ($file.Hash -ne $hash) { Write-Error "Checksum mismatch for $($file.Path)" -ErrorAction Stop }
    }
}
