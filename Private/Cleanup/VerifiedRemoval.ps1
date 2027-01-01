function New-KeeperLocalBackup {
    <#
    .SYNOPSIS
        Copy or compare an exact destination and verify all file hashes.
    #>
    param($State, $Tree, [switch]$Existing)
    Write-Log "Starting New-KeeperLocalBackup on $($State.Source) -> $($State.Destination)" -Severity Verbose
    try {
        $destination = $State.Destination
        $stage = "$destination.partial-$([guid]::NewGuid().ToString('N'))"
        $target = if ($Existing) { $destination } else { $stage }
        if (!$Existing) { Write-Log "Creating partial backup at $stage" -Severity Info }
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
            $writer = $null
            try {
                if (!$Existing) {
                    if ($file.Kind -eq 'Directory') { if ($IsLinux) { $null = [IO.Directory]::CreateDirectory($out, [IO.UnixFileMode]448) }
                        else { $null = [IO.Directory]::CreateDirectory($out) } }
                    elseif ($file.Kind -eq 'Link') { $null = [IO.File]::CreateSymbolicLink($out, $file.Target) }
                    else { $writer = [IO.File]::Open($out, 'CreateNew', 'Write', 'None') }
                }
                if ($file.Kind -eq 'File') {
                    $file.Hash = Get-KeeperStreamHash $State $file $writer
                    if ($file.Hash -isnot [string]) { return $file.Hash }
                    if ($writer) { $writer.Flush($true) }
                }
            } finally { if ($writer) { $writer.Dispose() } }
            if (!$Existing -and $file.Kind -eq 'File') {
                [IO.File]::SetLastWriteTimeUtc($out, [datetime]::new($file.Stamp, [DateTimeKind]::Utc))
                if ($IsLinux) { [IO.File]::SetUnixFileMode($out, [IO.File]::GetUnixFileMode($file.Path)) }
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
                [IO.File]::SetUnixFileMode([IO.Path]::Combine($target, $dir.Key), [IO.File]::GetUnixFileMode($dir.Path))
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
            if ($Tree[''].Kind -eq 'Directory') { [IO.Directory]::Move($stage, $destination) }
            else { [IO.File]::Move($stage, $destination) }
        }
        if (!(Test-Path -LiteralPath $destination)) { return New-KeeperFailure "Missing backup at $destination" }
        Write-Log "Verified backup at $destination" -Severity Success
        return $copy
    } catch {
        return New-KeeperFailure "New-KeeperLocalBackup on $($State.Source) -> $($State.Destination)" $_
    }
}

function Set-KeeperArchiveDestination {
    <#
    .SYNOPSIS
        Locate the nearest project archive without following linked directories.
    #>
    param($State)
    Write-Log "Starting Set-KeeperArchiveDestination on $($State.Source) -> $($State.Destination)" -Severity Verbose
    try {
        if ($State.Source -match '(^|[\\/])(\.archive|\.git)([\\/]|$)') { return New-KeeperFailure 'Refusing archive storage or Git metadata.' }
        $folder = [IO.Directory]::GetParent($State.Source)
        while ($folder) {
            if ($folder.Name -in '.archive', '.git') { return New-KeeperFailure 'Cannot archive archive storage or Git metadata.' }
            $archive = [IO.Path]::Combine($folder.FullName, '.archive')
            if ([IO.Directory]::Exists($archive) -or (Test-Path -LiteralPath ([IO.Path]::Combine($folder.FullName, '.git')))) {
                $resolved = Resolve-KeeperLiteralPath $archive
                if ($resolved -isnot [string]) { return $resolved }
                $relative = [IO.Path]::GetRelativePath($folder.FullName, $State.Source).Replace('\','/')
                if ($relative -match '(^|/)(\.archive|\.git)(/|$)') { return New-KeeperFailure 'Refusing recursive archive.' }
                $stamp = Get-Date
                $State.Prefix = $stamp.ToString('HHmmss_fff') + '/' + $relative
                $State.Destination = [IO.Path]::Combine($archive, $stamp.ToString("'.archive_'yyyy-MM-dd_HHmmss_fff'.zip'"))
                Write-Log "Selected $($State.Destination)" -Severity Verbose
                return
            }
            $folder = $folder.Parent
        }
        return New-KeeperFailure 'No enclosing project .archive or Git root found.'
    } catch {
        return New-KeeperFailure "Set-KeeperArchiveDestination on $($State.Source) -> $($State.Destination)" $_
    }
}

function New-KeeperProjectArchive {
    <#
    .SYNOPSIS
        Write a private ZIP and verify its entries before publication.
    #>
    param($State, $Tree)
    Write-Log "Starting New-KeeperProjectArchive on $($State.Source) -> $($State.Destination)" -Severity Verbose
    try {
        $destination = $State.Destination
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        $stage = "$destination.partial-$([guid]::NewGuid().ToString('N'))"
        $expected = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        Start-KeeperTransferPhase $State 'Writing project ZIP'
        Write-Log "Creating partial archive at $stage" -Severity Info
        $options = [IO.FileStreamOptions]@{Mode='CreateNew'; Access='Write'; Share='None'}
        if ($IsLinux) { $options.UnixCreateMode = [IO.UnixFileMode]384 }
        $stream = [IO.FileStream]::new($stage, $options)
        try {
            $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create, $true)
            try {
                foreach ($file in $Tree.get_Values()) {
                    if ($IsLinux -and $file.Path.Contains('\')) { return New-KeeperFailure "Cannot encode backslash in ZIP path $($file.Path)" }
                    $name = $State.Prefix
                    if ($file.Key) { $name += '/' + $file.Key.Replace('\','/') }
                    if ($file.Kind -eq 'Directory') { $name += '/' }
                    Write-Log "Writing ZIP entry $name" -Severity Verbose
                    $entry = $zip.CreateEntry($name)
                    $stamp = [datetime]::new($file.Stamp, [DateTimeKind]::Utc)
                    if ($stamp.Year -ge 1980 -and $stamp.Year -le 2107) { $entry.LastWriteTime = [datetimeoffset]$stamp }
                    else { return New-KeeperFailure "Timestamp outside ZIP range for $name" }
                    if ($IsLinux -and $file.Kind -ne 'Link') {
                        $entry.ExternalAttributes = [int][IO.File]::GetUnixFileMode($file.Path) -shl 16
                    }
                    $writer = $entry.Open()
                    try {
                        if ($file.Kind -eq 'File') {
                            $file.Hash = Get-KeeperStreamHash $State $file $writer
                            if ($file.Hash -isnot [string]) { return $file.Hash }
                            $expected.Add($name, $file.Hash)
                        } else {
                            $bytes = [byte[]]::new(0)
                            if ($file.Kind -eq 'Link') { $bytes = [Text.Encoding]::UTF8.GetBytes("symlink -> $($file.Target)" + [char]10) }
                            $writer.Write($bytes, 0, $bytes.Length)
                            $sha = [Security.Cryptography.SHA256]::Create()
                            try { $expected.Add($name, [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')) }
                            finally { $sha.Dispose() }
                        }
                    } finally { $writer.Dispose() }
                    Write-Log "Wrote ZIP entry $name" -Severity Verbose
                }
            } finally { $zip.Dispose() }
            $stream.Flush($true)
        } finally { $stream.Dispose() }
        Start-KeeperTransferPhase $State 'Reading back project ZIP'
        $zip = [IO.Compression.ZipFile]::OpenRead($stage)
        try {
            foreach ($entry in $zip.Entries) {
                $reader = $entry.Open()
                try { $hash = Copy-KeeperVerifiedStream $State $entry.FullName $reader $null }
                finally { $reader.Dispose() }
                if ($hash -isnot [string]) { return $hash }
                if ($hash -ne $expected[$entry.FullName] -or !$expected.Remove($entry.FullName)) {
                    return New-KeeperFailure "Invalid ZIP entry $($entry.FullName)"
                }
            }
            if ($expected.Count) { return New-KeeperFailure 'Incomplete project ZIP.' }
        } finally { $zip.Dispose() }
        [IO.File]::Move($stage, $destination)
        $copy = Get-KeeperTransferTree $destination
        if ($copy -isnot [Collections.IDictionary]) { return $copy }
        Write-Log "Verified archive at $destination" -Severity Success
        return $copy
    } catch {
        return New-KeeperFailure "New-KeeperProjectArchive on $($State.Source) -> $($State.Destination)" $_
    }
}

function Complete-KeeperVerifiedRemoval {
    <#
    .SYNOPSIS
        Recheck both trees and replace the original only after verification.
    #>
    param($State, $Tree, $Copy, [switch]$Link)
    Write-Log "Starting Complete-KeeperVerifiedRemoval on $($State.Source) -> $($State.Destination)" -Severity Verbose
    try {
        $source = $State.Source
        $destination = $State.Destination
        $directory = $Tree[''].Kind -eq 'Directory'
        $holding = "$source.verified-$([guid]::NewGuid().ToString('N'))"
        Start-KeeperTransferPhase $State 'Rechecking original SHA-256'
        $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $source) -CheckStamp
        if ($failure) { return $failure }
        $failure = Test-KeeperFileHashes $State $Tree $Tree
        if ($failure) { return $failure }
        $failure = Assert-KeeperSource $source -CheckUse
        if ($failure) { return $failure }
        $resolved = Resolve-KeeperLiteralPath $destination
        if ($resolved -isnot [string]) { return $resolved }
        $failure = Compare-KeeperTransferTree $Copy (Get-KeeperTransferTree $destination) -CheckStamp
        if ($failure) { return $failure }
        $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $source) -CheckStamp
        if ($failure) { return $failure }

        Write-Log "Staging original at $holding before removal" -Severity Info
        $committed = $false
        $linked = $false
        try {
            if ($directory) { [IO.Directory]::Move($source, $holding) }
            else { [IO.File]::Move($source, $holding) }
            $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $holding) -CheckStamp
            if ($failure) { return $failure }
            if ($Link) {
                if ($directory) { $null = [IO.Directory]::CreateSymbolicLink($source, $destination) }
                else { $null = [IO.File]::CreateSymbolicLink($source, $destination) }
                $linked = $true
            }
            if ($Link -and (Get-Item -LiteralPath $source -Force -ErrorAction Stop).LinkTarget -cne $destination) {
                return New-KeeperFailure "Unverified replacement link at $source"
            }
            Write-Log "Verified holding path $holding and replacement policy link=$Link" -Severity Verbose
            $committed = $true
        } finally {
            if (!$committed -and (Test-Path -LiteralPath $holding)) {
                if ($linked) { [IO.File]::Delete($source) }
                if ($directory) { [IO.Directory]::Move($holding, $source) }
                else { [IO.File]::Move($holding, $source) }
            }
        }
        $State.CleanupStarted = $true
        Write-Log "Verified $destination. Removing original at $holding" -Severity Info
        try {
            if ($directory) { [IO.Directory]::Delete($holding, $true) }
            else { [IO.File]::Delete($holding) }
        } catch {
            return New-KeeperFailure "Backup verified at $destination. Final cleanup incomplete at $holding" $_
        }
        if (Test-Path -LiteralPath $holding) { return New-KeeperFailure "Original remains at $holding" }
        Write-Log "Completed verified removal of $source" -Severity Success
    } catch {
        return New-KeeperFailure "Complete-KeeperVerifiedRemoval on $($State.Source) -> $($State.Destination)" $_
    }
}
