function New-KeeperLocalBackup {
    <#
    .SYNOPSIS
        Copy or compare an exact destination and verify all file hashes.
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
        Only publishes a fresh destination after comparing the staged contents.
    #>
    param($State, $Tree, [switch]$Existing)
    Write-Log "Starting New-KeeperLocalBackup on $($State.Source) -> $($State.Destination)" -Severity Verbose
    $destination = $State.Destination
    $stage = "$destination.partial-$([guid]::NewGuid().ToString('N'))"
    $target = if ($Existing) { $destination } else { $stage }
    if (!$Existing) {
        $State.PartialPath = $stage
        Write-Log "Creating partial backup at $stage" -Severity Info
    }
    Start-KeeperTransferPhase $State $(if ($Existing) { 'Hashing source' } else { 'Copying and hashing' })
    $paths = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $byPath = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $files = @($Tree.get_Values() | Where-Object Kind -eq 'File')
    foreach ($file in $Tree.get_Values()) {
        $out = if ($file.Key) { [IO.Path]::Combine($target, $file.Key) } else { $target }
        if ($file.Kind -eq 'File' -and $files.Count -gt 1) {
            $paths.Add($file.Path, $out)
            $byPath.Add($file.Path, $file)
            continue
        }
        Write-Log "Preparing $out for $($file.Path)" -Severity Verbose
        if (!$Existing -and $file.Kind -eq 'Directory') {
            try {
                Write-Log "Starting create directory $out" -Severity Verbose
                if ($IsLinux) { $null = [IO.Directory]::CreateDirectory($out, [IO.UnixFileMode]448) }
                else { $null = [IO.Directory]::CreateDirectory($out) }
                Write-Log "Completed create directory $out" -Severity Verbose
            } catch {
                $reason = "create directory $out failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
        }
        if (!$Existing -and $file.Kind -eq 'Link') {
            try {
                Write-Log "Starting create link $out" -Severity Verbose
                $null = [IO.File]::CreateSymbolicLink($out, $file.Target)
                Write-Log "Completed create link $out" -Severity Verbose
            } catch {
                $reason = "create link $out failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
        }
        if ($file.Kind -eq 'File') {
            $writer = $null
            if (!$Existing) {
                try {
                    Write-Log "Starting open backup $out" -Severity Verbose
                    $writer = [IO.File]::Open($out, 'CreateNew', 'Write', 'None')
                    Write-Log "Completed open backup $out" -Severity Verbose
                } catch {
                    $reason = "open backup $out failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                    Write-Log $reason -Severity Error -WriteBackToHost $true
                    return [pscustomobject]@{Success=$false; Reason=$reason}
                }
            }
            try {
                $file.Hash = Get-KeeperStreamHash $State $file $writer
                if ($file.Hash -isnot [string]) { return $file.Hash }
                try {
                    Write-Log "Starting flush backup $out" -Severity Verbose
                    if ($writer) { $writer.Flush($true) }
                    Write-Log "Completed flush backup $out" -Severity Verbose
                } catch {
                    $reason = "flush backup $out failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                    Write-Log $reason -Severity Error -WriteBackToHost $true
                    return [pscustomobject]@{Success=$false; Reason=$reason}
                }
            } finally { if ($writer) { $writer.Dispose() } }
            if (!$Existing) {
                try {
                    Write-Log "Starting apply file metadata to $out" -Severity Verbose
                    [IO.File]::SetLastWriteTimeUtc($out, [datetime]::new($file.Stamp, [DateTimeKind]::Utc))
                    if ($IsLinux) { [IO.File]::SetUnixFileMode($out, [IO.File]::GetUnixFileMode($file.Path)) }
                    Write-Log "Completed apply file metadata to $out" -Severity Verbose
                } catch {
                    $reason = "apply file metadata to $out failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                    Write-Log $reason -Severity Error -WriteBackToHost $true
                    return [pscustomobject]@{Success=$false; Reason=$reason}
                }
            }
        }
        Write-Log "Prepared $out" -Severity Verbose
    }
    if ($paths.Count) {
        $mode = if ($Existing) { 'Hash' } else { 'Copy' }
        $batch = Invoke-KeeperTransferBatch @($paths.Keys) $mode $State.Source $State $paths
        if (!$batch.Success) { return $batch }
        foreach ($record in $batch.Records) { $byPath[$record.Path].Hash = $record.Hash }
    }
    if (!$Existing -and $IsLinux) {
        foreach ($dir in @($Tree.get_Values() | Where-Object Kind -eq Directory | Sort-Object { $_.Key.Length } -Descending)) {
            try {
                Write-Log "Starting apply directory permissions for $($dir.Path)" -Severity Verbose
                [IO.File]::SetUnixFileMode([IO.Path]::Combine($target, $dir.Key), [IO.File]::GetUnixFileMode($dir.Path))
                Write-Log "Completed apply directory permissions for $($dir.Path)" -Severity Verbose
            } catch {
                $reason = "apply directory permissions for $($dir.Path) failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
        }
    }
    Start-KeeperTransferPhase $State 'Verifying backup SHA-256'
    $copy = Get-KeeperTransferTree $target
    $failure = Compare-KeeperTransferTree $Tree $copy
    if ($failure) { return $failure }
    $failure = Test-KeeperFileHashes $State $Tree $copy
    if ($failure) { return $failure }
    $failure = Compare-KeeperTransferTree $copy (Get-KeeperTransferTree $target) -CheckStamp
    if ($failure) { return $failure }
    if (!$Existing) {
        try {
            Write-Log "Starting publish backup $stage to $destination" -Severity Verbose
            if ($Tree[''].Kind -eq 'Directory') { [IO.Directory]::Move($stage, $destination) }
            else { [IO.File]::Move($stage, $destination) }
            Write-Log "Completed publish backup $stage to $destination" -Severity Verbose
        } catch {
            $reason = "publish backup $stage to $destination failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    }
    if (!(Test-Path -LiteralPath $destination)) {
        $reason = "Missing backup at $destination"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    $State.PartialPath = $null
    Write-Log "Verified backup at $destination" -Severity Success
    return $copy
}

function Set-KeeperArchiveDestination {
    <#
    .SYNOPSIS
        Locate the nearest project archive without following linked directories.
    .DESCRIPTION
        Searches parent folders and refuses recursive archive paths.
    #>
    param($State)
    Write-Log "Starting Set-KeeperArchiveDestination on $($State.Source) -> $($State.Destination)" -Severity Verbose
    if ($State.Source -match '(^|[\\/])(\.archive|\.git)([\\/]|$)') {
        $reason = 'Refusing archive storage or Git metadata.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    try {
        Write-Log "Starting locate project for $($State.Source)" -Severity Verbose
        $folder = [IO.Directory]::GetParent($State.Source)
        Write-Log "Completed locate project for $($State.Source)" -Severity Verbose
    } catch {
        $reason = "locate project for $($State.Source) failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    while ($folder) {
        if ($folder.Name -in '.archive', '.git') {
            $reason = 'Cannot archive archive storage or Git metadata.'
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        $archive = [IO.Path]::Combine($folder.FullName, '.archive')
        if ([IO.Directory]::Exists($archive) -or (Test-Path -LiteralPath ([IO.Path]::Combine($folder.FullName, '.git')))) {
            $resolved = Resolve-KeeperLiteralPath $archive
            if ($resolved -isnot [string]) { return $resolved }
            $relative = [IO.Path]::GetRelativePath($folder.FullName, $State.Source).Replace('\','/')
            if ($relative -match '(^|/)(\.archive|\.git)(/|$)') {
                $reason = 'Refusing recursive archive.'
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            $stamp = Get-Date
            $State.Prefix = $stamp.ToString('HHmmss_fff') + '/' + $relative
            $State.Destination = [IO.Path]::Combine($archive, $stamp.ToString("'.archive_'yyyy-MM-dd_HHmmss_fff'.zip'"))
            Write-Log "Selected $($State.Destination)" -Severity Verbose
            return
        }
        $folder = $folder.Parent
    }
    $reason = 'No enclosing project .archive or Git root found.'
    Write-Log $reason -Severity Error -WriteBackToHost $true
    return [pscustomobject]@{Success=$false; Reason=$reason}
}

function New-KeeperProjectArchive {
    <#
    .SYNOPSIS
        Write a private ZIP and verify its entries before publication.
    .DESCRIPTION
        Writes one entry at a time and reopens the completed ZIP for hashing.
    #>
    param($State, $Tree)
    Write-Log "Starting New-KeeperProjectArchive on $($State.Source) -> $($State.Destination)" -Severity Verbose
    $destination = $State.Destination
    try {
        Write-Log "Starting prepare archive folder for $destination" -Severity Verbose
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        Write-Log "Completed prepare archive folder for $destination" -Severity Verbose
    } catch {
        $reason = "prepare archive folder for $destination failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    $stage = "$destination.partial-$([guid]::NewGuid().ToString('N'))"
    $expected = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    Start-KeeperTransferPhase $State 'Writing project ZIP'
    $State.PartialPath = $stage
    Write-Log "Creating partial archive at $stage" -Severity Info
    try {
        Write-Log "Starting create private ZIP $stage" -Severity Verbose
        $options = [IO.FileStreamOptions]@{Mode='CreateNew'; Access='Write'; Share='None'}
        if ($IsLinux) { $options.UnixCreateMode = [IO.UnixFileMode]384 }
        $stream = [IO.FileStream]::new($stage, $options)
        Write-Log "Completed create private ZIP $stage" -Severity Verbose
    } catch {
        $reason = "create private ZIP $stage failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    try {
        try {
            Write-Log "Starting open ZIP writer $stage" -Severity Verbose
            $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create, $true)
            Write-Log "Completed open ZIP writer $stage" -Severity Verbose
        } catch {
            $reason = "open ZIP writer $stage failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        try {
            foreach ($file in $Tree.get_Values()) {
                if ($IsLinux -and $file.Path.Contains('\')) {
                    $reason = "Cannot encode backslash in ZIP path $($file.Path)"
                    Write-Log $reason -Severity Error -WriteBackToHost $true
                    return [pscustomobject]@{Success=$false; Reason=$reason}
                }
                $name = $State.Prefix
                if ($file.Key) { $name += '/' + $file.Key.Replace('\','/') }
                if ($file.Kind -eq 'Directory') { $name += '/' }
                Write-Log "Writing ZIP entry $name" -Severity Verbose
                try {
                    Write-Log "Starting open ZIP entry $name" -Severity Verbose
                    $entry = $zip.CreateEntry($name)
                    $stamp = [datetime]::new($file.Stamp, [DateTimeKind]::Utc).ToLocalTime()
                    if ($stamp.Year -lt 1980 -or $stamp.Year -gt 2107) {
                        Write-Log "Clamping ZIP time for $name from $($stamp.ToString('o'))" -Severity Warning
                        $stamp = if ($stamp.Year -lt 1980) { [datetime]::new(1980,1,1) } else { [datetime]::new(2107,12,31,23,59,58) }
                    }
                    $entry.LastWriteTime = [datetimeoffset]$stamp
                    if ($IsLinux -and $file.Kind -ne 'Link') {
                        $entry.ExternalAttributes = [int][IO.File]::GetUnixFileMode($file.Path) -shl 16
                    }
                    $writer = $entry.Open()
                    Write-Log "Completed open ZIP entry $name" -Severity Verbose
                } catch {
                    $reason = "open ZIP entry $name failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                    Write-Log $reason -Severity Error -WriteBackToHost $true
                    return [pscustomobject]@{Success=$false; Reason=$reason}
                }
                try {
                    if ($file.Kind -eq 'File') {
                        $file.Hash = Get-KeeperStreamHash $State $file $writer
                        if ($file.Hash -isnot [string]) { return $file.Hash }
                        $expected.Add($name, $file.Hash)
                    } else {
                        try {
                            Write-Log "Starting write marker $name" -Severity Verbose
                            $bytes = [byte[]]::new(0)
                            if ($file.Kind -eq 'Link') { $bytes = [Text.Encoding]::UTF8.GetBytes("symlink -> $($file.Target)" + [char]10) }
                            $writer.Write($bytes, 0, $bytes.Length)
                            $sha = [Security.Cryptography.SHA256]::Create()
                            try { $expected.Add($name, [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')) }
                            finally { $sha.Dispose() }
                            Write-Log "Completed write marker $name" -Severity Verbose
                        } catch {
                            $reason = "write marker $name failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                            Write-Log $reason -Severity Error -WriteBackToHost $true
                            return [pscustomobject]@{Success=$false; Reason=$reason}
                        }
                    }
                } finally { $writer.Dispose() }
                Write-Log "Wrote ZIP entry $name" -Severity Verbose
            }
        } finally { $zip.Dispose() }
        try {
            Write-Log "Starting flush ZIP $stage" -Severity Verbose
            $stream.Flush($true)
            Write-Log "Completed flush ZIP $stage" -Severity Verbose
        } catch {
            $reason = "flush ZIP $stage failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    } finally { $stream.Dispose() }
    Start-KeeperTransferPhase $State 'Reading back project ZIP'
    try {
        Write-Log "Starting reopen ZIP $stage" -Severity Verbose
        $zip = [IO.Compression.ZipFile]::OpenRead($stage)
        Write-Log "Completed reopen ZIP $stage" -Severity Verbose
    } catch {
        $reason = "reopen ZIP $stage failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    try {
        foreach ($entry in $zip.Entries) {
            try {
                Write-Log "Starting read ZIP entry $($entry.FullName)" -Severity Verbose
                $reader = $entry.Open()
                Write-Log "Completed read ZIP entry $($entry.FullName)" -Severity Verbose
            } catch {
                $reason = "read ZIP entry $($entry.FullName) failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            try { $hash = Copy-KeeperVerifiedStream $State $entry.FullName $reader $null }
            finally { $reader.Dispose() }
            if ($hash -isnot [string]) { return $hash }
            if ($hash -ne $expected[$entry.FullName] -or !$expected.Remove($entry.FullName)) {
                $reason = "Invalid ZIP entry $($entry.FullName)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
        }
        if ($expected.Count) {
            $reason = 'Incomplete project ZIP.'
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    } finally { $zip.Dispose() }
    try {
        Write-Log "Starting publish ZIP $stage to $destination" -Severity Verbose
        [IO.File]::Move($stage, $destination)
        Write-Log "Completed publish ZIP $stage to $destination" -Severity Verbose
    } catch {
        $reason = "publish ZIP $stage to $destination failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    $copy = Get-KeeperTransferTree $destination
    if ($copy -isnot [Collections.IDictionary]) { return $copy }
    $State.PartialPath = $null
    Write-Log "Verified archive at $destination" -Severity Success
    return $copy
}

function Complete-KeeperVerifiedRemoval {
    <#
    .SYNOPSIS
        Recheck both trees and replace the original only after verification.
    .DESCRIPTION
        Stages a reversible rename before committing a verified removal.
    #>
    param($State, $Tree, $Copy, [switch]$Link, [switch]$Drive)
    Write-Log "Starting Complete-KeeperVerifiedRemoval on $($State.Source) -> $($State.Destination)" -Severity Verbose
    $source = $State.Source
    $destination = $State.Destination
    $directory = $Tree[''].Kind -eq 'Directory'
    $holding = "$source.verified-$([guid]::NewGuid().ToString('N'))"
    $algorithm = if ($Drive) { 'MD5' } else { 'SHA256' }
    Start-KeeperTransferPhase $State "Rechecking original $algorithm"
    $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $source) -CheckStamp
    if ($failure) { return $failure }
    $failure = Test-KeeperFileHashes $State $Tree $Tree -Algorithm $algorithm
    if ($failure) { return $failure }
    $failure = Assert-KeeperSource $source -CheckUse
    if ($failure) { return $failure }
    if ($Drive) {
        $failure = Test-KeeperDriveCopy $State $Tree -Recheck
        if ($failure) { return $failure }
    } else {
        $resolved = Resolve-KeeperLiteralPath $destination
        if ($resolved -isnot [string]) { return $resolved }
        $failure = Compare-KeeperTransferTree $Copy (Get-KeeperTransferTree $destination) -CheckStamp
        if ($failure) { return $failure }
    }
    $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $source) -CheckStamp
    if ($failure) { return $failure }

    Write-Log "Staging original at $holding before removal" -Severity Info
    $committed = $false
    $linked = $false
    try {
        try {
            Write-Log "Starting rename $source to $holding" -Severity Verbose
            if ($directory) { [IO.Directory]::Move($source, $holding) }
            else { [IO.File]::Move($source, $holding) }
            Write-Log "Completed rename $source to $holding" -Severity Verbose
        } catch {
            $reason = "rename $source to $holding failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $holding) -CheckStamp
        if ($failure) { return $failure }
        if ($Drive) {
            $held = Get-KeeperTransferTree $holding
            $failure = Compare-KeeperTransferTree $Tree $held -CheckStamp
            if ($failure) { return $failure }
            $failure = Test-KeeperFileHashes $State $Tree $held -Algorithm MD5
            if ($failure) { return $failure }
        }
        if ($Link) {
            try {
                Write-Log "Starting link $source to $destination" -Severity Verbose
                if ($directory) { $null = [IO.Directory]::CreateSymbolicLink($source, $destination) }
                else { $null = [IO.File]::CreateSymbolicLink($source, $destination) }
                $linked = $true
                Write-Log "Completed link $source to $destination" -Severity Verbose
            } catch {
                $reason = "link $source to $destination failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
        }
        try {
            Write-Log "Starting check link at $source" -Severity Verbose
            if ($Link -and (Get-Item -LiteralPath $source -Force -ErrorAction Stop).LinkTarget -cne $destination) {
                $reason = "Unverified replacement link at $source"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            Write-Log "Completed check link at $source" -Severity Verbose
        } catch {
            $reason = "check link at $source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        Write-Log "Verified holding path $holding and replacement policy link=$Link" -Severity Verbose
        $committed = $true
    } finally {
        if (!$committed -and (Test-Path -LiteralPath $holding)) {
            $State.RecoveryPath = $holding
            if ($linked) {
                try {
                    Write-Log "Removing unverified replacement link at $source for recovery from $holding" -Severity Warning
                    if ($directory) { [IO.Directory]::Delete($source) }
                    else { [IO.File]::Delete($source) }
                    Write-Log "Removed replacement link at $source" -Severity Verbose
                } catch {
                    Write-Log "Unlink $source for restore from $holding failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)" -Severity Error
                }
            }
            try {
                Write-Log "Restoring $source from $holding" -Severity Warning
                if ($directory) { [IO.Directory]::Move($holding, $source) }
                else { [IO.File]::Move($holding, $source) }
                if ((Test-Path -LiteralPath $source) -and !(Test-Path -LiteralPath $holding)) {
                    $State.RecoveryPath = $null
                    Write-Log "Restored $source" -Severity Success
                } else {
                    Write-Log "Could not verify restore of $source from $holding" -Severity Error
                }
            } catch {
                Write-Log "Recovery of $source from $holding failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)" -Severity Error
            }
        }
    }
    $State.CleanupStarted = $true
    try {
        Write-Log "Verified $destination. Removing original at $holding" -Severity Info
        if ($directory) { [IO.Directory]::Delete($holding, $true) }
        else { [IO.File]::Delete($holding) }
        if (Test-Path -LiteralPath $holding -ErrorAction Stop) {
            $reason = "Original remains at $holding"
            Write-Log -Message $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        Write-Log "Completed verified removal of $source" -Severity Success
    } catch {
        $reason = "Backup verified at $destination. Final cleanup incomplete at $holding failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log -Message $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
}
