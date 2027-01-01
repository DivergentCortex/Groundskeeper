# BackupTo always creates an exact new destination. VerifyBackup never writes to it.
function New-KeeperLocalBackup {
    param($State, $Tree, [switch]$Existing)
    $destination = $State.Destination
    $stage = "$destination.partial-$([guid]::NewGuid().ToString('N'))"
    $target = if ($Existing) { $destination } else { $stage }
    if (!$Existing) { Write-Log "Creating partial backup at $stage" -Severity Info }
    Start-KeeperTransferPhase $State $(if ($Existing) { 'Hashing source' } else { 'Copying and hashing' })
    foreach ($file in $Tree.get_Values()) {
        $out = if ($file.Key) { [IO.Path]::Combine($target, $file.Key) } else { $target }
        $writer = $null
        try {
            if (!$Existing) {
                if ($file.Kind -eq 'Directory') { $null = [IO.Directory]::CreateDirectory($out) }
                elseif ($file.Kind -eq 'Link') { $null = [IO.File]::CreateSymbolicLink($out, $file.Target) }
                else { $writer = [IO.File]::Open($out, 'CreateNew', 'Write', 'None') }
            }
            if ($file.Kind -eq 'File') {
                $file.Hash = Get-KeeperStreamHash $State $file $writer
                if ($writer) { $writer.Flush($true) }
            }
        } finally { if ($writer) { $writer.Dispose() } }
        if (!$Existing -and $file.Kind -eq 'File') {
            [IO.File]::SetLastWriteTimeUtc($out, [datetime]::new($file.Stamp, [DateTimeKind]::Utc))
            if ($IsLinux) { [IO.File]::SetUnixFileMode($out, [IO.File]::GetUnixFileMode($file.Path)) }
        }
    }
    Start-KeeperTransferPhase $State 'Verifying backup SHA-256'
    $copy = Get-KeeperTransferTree $target
    Compare-KeeperTransferTree $Tree $copy
    Test-KeeperFileHashes $State $Tree $copy
    Compare-KeeperTransferTree $copy (Get-KeeperTransferTree $target) -CheckStamp
    if (!$Existing) {
        if ($Tree[''].Kind -eq 'Directory') { [IO.Directory]::Move($stage, $destination) }
        else { [IO.File]::Move($stage, $destination) }
    }
    return $copy
}

function Set-KeeperArchiveDestination {
    param($State)
    if ($State.Source -match '(^|[\\/])(\.archive|\.git)([\\/]|$)') { Write-Error 'Refusing archive storage or Git metadata.' -ErrorAction Stop }
    $folder = [IO.Directory]::GetParent($State.Source)
    while ($folder) {
        if ($folder.Name -in '.archive', '.git') { Write-Error 'Cannot archive archive storage or Git metadata.' -ErrorAction Stop }
        $archive = [IO.Path]::Combine($folder.FullName, '.archive')
        if ([IO.Directory]::Exists($archive) -or (Test-Path -LiteralPath ([IO.Path]::Combine($folder.FullName, '.git')))) {
            $null = Resolve-KeeperLiteralPath $archive
            $relative = $State.Source.Substring($folder.FullName.Length + 1).Replace('\','/')
            if ($relative -match '(^|/)(\.archive|\.git)(/|$)') { Write-Error 'Refusing recursive archive.' -ErrorAction Stop }
            $stamp = Get-Date
            $State.Prefix = $stamp.ToString('HHmmss_fff') + '/' + $relative
            $State.Destination = [IO.Path]::Combine($archive, $stamp.ToString("'.archive_'yyyy-MM-dd_HHmmss_fff'.zip'"))
            return
        }
        $folder = $folder.Parent
    }
    Write-Error 'No enclosing project .archive or Git root found.' -ErrorAction Stop
}

function New-KeeperProjectArchive {
    param($State, $Tree)
    $destination = $State.Destination
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
    $stage = "$destination.partial-$([guid]::NewGuid().ToString('N'))"
    $expected = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    Start-KeeperTransferPhase $State 'Writing project ZIP'
    Write-Log "Creating partial archive at $stage" -Severity Info
    $zip = [IO.Compression.ZipFile]::Open($stage, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $Tree.get_Values()) {
            $name = $State.Prefix
            if ($file.Key) { $name += '/' + $file.Key.Replace('\','/') }
            if ($file.Kind -eq 'Directory') { $name += '/' }
            $entry = $zip.CreateEntry($name)
            if ($IsLinux -and $file.Kind -ne 'Link') {
                $entry.ExternalAttributes = [int][IO.File]::GetUnixFileMode($file.Path) -shl 16
            }
            $writer = $entry.Open()
            try {
                if ($file.Kind -eq 'File') {
                    $file.Hash = Get-KeeperStreamHash $State $file $writer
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
        }
    } finally { $zip.Dispose() }
    Start-KeeperTransferPhase $State 'Reading back project ZIP'
    $zip = [IO.Compression.ZipFile]::OpenRead($stage)
    try {
        foreach ($entry in $zip.Entries) {
            $reader = $entry.Open()
            try { $hash = Copy-KeeperVerifiedStream $State $entry.FullName $reader $null }
            finally { $reader.Dispose() }
            if ($hash -ne $expected[$entry.FullName] -or !$expected.Remove($entry.FullName)) {
                Write-Error "Invalid ZIP entry $($entry.FullName)" -ErrorAction Stop
            }
        }
        if ($expected.Count) { Write-Error 'Incomplete project ZIP.' -ErrorAction Stop }
    } finally { $zip.Dispose() }
    [IO.File]::Move($stage, $destination)
    return Get-KeeperTransferTree $destination
}

function Complete-KeeperVerifiedRemoval {
    param($State, $Tree, $Copy, [switch]$Link)
    $source = $State.Source
    $destination = $State.Destination
    $directory = $Tree[''].Kind -eq 'Directory'
    $holding = "$source.verified-$([guid]::NewGuid().ToString('N'))"
    Start-KeeperTransferPhase $State 'Rechecking original SHA-256'
    Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $source) -CheckStamp
    Test-KeeperFileHashes $State $Tree $Tree
    Assert-KeeperSource $source -CheckUse
    $null = Resolve-KeeperLiteralPath $destination
    Compare-KeeperTransferTree $Copy (Get-KeeperTransferTree $destination) -CheckStamp
    Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $source) -CheckStamp

    # Rename within the source filesystem. A link failure restores the original name.
    $committed = $false
    $linked = $false
    try {
        if ($directory) { [IO.Directory]::Move($source, $holding) }
        else { [IO.File]::Move($source, $holding) }
        Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $holding) -CheckStamp
        if ($Link) {
            if ($directory) { $null = [IO.Directory]::CreateSymbolicLink($source, $destination) }
            else { $null = [IO.File]::CreateSymbolicLink($source, $destination) }
            $linked = $true
        }
        $committed = $true
    } finally {
        if (!$committed -and (Test-Path -LiteralPath $holding)) {
            if ($linked) { [IO.File]::Delete($source) }
            if ($directory) { [IO.Directory]::Move($holding, $source) }
            else { [IO.File]::Move($holding, $source) }
        }
    }
    Write-Log "Verified $destination. Removing original at $holding" -Severity Info
    try {
        if ($directory) { [IO.Directory]::Delete($holding, $true) }
        else { [IO.File]::Delete($holding) }
    } catch {
        Write-Error "Backup verified at $destination. Final cleanup incomplete at $holding. $($_.Exception.Message)" -ErrorAction Stop
    }
}
