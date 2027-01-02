function Get-KeeperDriveRemote {
    <#
    .SYNOPSIS
        Resolve rclone and verify the configured remote type.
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
        Only accepts remotes listed as the exact drive type.
    #>
    param([string]$Remote)
    Write-Log "Starting rclone listremotes on $Remote" -Severity Verbose
    $exe = Get-Command rclone -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (!$exe) {
        $reason = 'Install rclone and use rclone config to add Google Drive.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Write-Log "Starting listremotes for $Remote" -Severity Verbose
    try {
        $names = @(& $exe.Source listremotes --type drive --exact --ask-password=false --contimeout=15s --timeout=1m 2>&1)
    } catch {
        $reason = "listremotes for $Remote failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }

    if ($LASTEXITCODE -ne 0) {
        $reason = "rclone listremotes failed for $Remote (exit $LASTEXITCODE) $(Get-KeeperRedactedTail -Text ($names -join ' '))"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    if ($names -cnotcontains $Remote) {
        $reason = "No Google Drive remote '$Remote'. Use rclone config to configure one."
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Write-Log "Identified Drive remote $Remote" -Severity Verbose
    return $exe.Source
}

function Send-KeeperDriveContent {
    <#
    .SYNOPSIS
        Copy immutable content with foreground transfer statistics.
    .DESCRIPTION
        Streams foreground rclone statistics without removing local sources.
    #>
    param($State)
    Write-Log "Starting rclone copy on $($State.Destination)" -Severity Info
    $verb = 'copyto'
    $flags = @('--progress', '--stats=1s', '--checksum', '--immutable', '--retries=1', '--ask-password=false')
    if ([IO.Directory]::Exists($State.Source)) {
        $verb = 'copy'
        $flags += '--create-empty-src-dirs'
    }
    $lastLine = ''
    Write-Log "Starting rclone $verb to $($State.Destination)" -Severity Verbose
    try {
        & $State.Rclone $verb $State.Source $State.Destination @flags 2>&1 | ForEach-Object {
            $lastLine = Get-KeeperRedactedTail -Text "$lastLine $_"
            $_ | Out-Host
        }
    } catch {
        $reason = "rclone $verb to $($State.Destination) failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }

    if ($LASTEXITCODE -ne 0) {
        $reason = "rclone upload failed (exit $LASTEXITCODE). Local source retained. $lastLine"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Write-Log "rclone $verb completed for $($State.Destination)" -Severity Success
}

function Get-KeeperDriveContent {
    <#
    .SYNOPSIS
        Read file sizes and MD5 values from rclone.
    .DESCRIPTION
        Uses stat for one file and a recursive listing for a directory.
    #>
    param($State, [bool]$Folder)
    [string[]]$options = if ($Folder) { '--recursive' } else { '--stat' }
    Write-Log "Starting rclone lsjson on $($State.Destination)" -Severity Verbose
    try {
        $response = & $State.Rclone lsjson $State.Destination --hash-type MD5 --ask-password=false --contimeout=15s --timeout=1m @options 2>&1
    } catch {
        $reason = "rclone lsjson on $($State.Destination) failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }

    if ($LASTEXITCODE -ne 0) {
        $reason = "Cannot verify Google Drive upload (exit $LASTEXITCODE) $(Get-KeeperRedactedTail -Text ($response -join ' '))."
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    $json = @($response | Where-Object { $_ -is [string] })
    try {
        Write-Log "Starting parse Drive metadata at $($State.Destination)" -Severity Verbose
        $items = ConvertFrom-Json -InputObject ($json -join [Environment]::NewLine) -ErrorAction Stop
        Write-Log "Completed parse Drive metadata at $($State.Destination)" -Severity Verbose
    } catch {
        $reason = "parse Drive metadata at $($State.Destination) failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Write-Log "Read Drive hashes at $($State.Destination)" -Severity Verbose
    return $items
}

function Send-KeeperVerifiedUpload {
    <#
    .SYNOPSIS
        Compare local files with Drive and preserve per-file outcomes.
    .DESCRIPTION
        Keeps a result for each file even when verification fails.
    #>
    param($State, $Tree)
    Write-Log "Starting Drive verification on $($State.Destination)" -Severity Verbose
    $folder = $Tree[''].Kind -eq 'Directory'
    if ($Tree.get_Values().Kind -contains 'Link') {
        $reason = 'Drive upload refuses links.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Start-KeeperTransferPhase $State 'Uploading to Google Drive'
    $failure = Send-KeeperDriveContent $State
    if ($failure) { return $failure }
    Test-KeeperDriveCopy $State $Tree
}

function Test-KeeperDriveCopy {
    <#
    .SYNOPSIS
        Check the Drive listing and the local content against the original upload.
    .DESCRIPTION
        Reject missing directories and changed hashes before committing any removal.
    #>
    param($State, $Tree, [switch]$Recheck)
    $folder = $Tree[''].Kind -eq 'Directory'
    Start-KeeperTransferPhase $State 'Verifying Drive file sizes and MD5 checksums'
    $remote = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($item in @(Get-KeeperDriveContent $State $folder)) {
        if ($item.Success -eq $false) { return $item }
        $key = if ($folder) { $item.Path } else { '' }
        if ($remote.ContainsKey($key)) {
            $reason = "Duplicate Drive entry $key"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        $remote.Add($key, $item)
    }
    $failures = 0
    $files = @($Tree.get_Values() | Where-Object Kind -eq File)
    $hashes = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    if ($files.Count -gt 1) {
        $batch = Invoke-KeeperTransferBatch $files.Path MD5 $State.Source $State
        if (!$batch.Success) { return $batch }
        foreach ($record in $batch.Records) { $hashes.Add($record.Path, $record.Hash) }
    }
    foreach ($file in $Tree.get_Values()) {
        $key = $file.Key.Replace([IO.Path]::DirectorySeparatorChar, [char]'/')
        if ($file.Kind -eq 'Directory') {
            if ($key -and !$remote[$key].IsDir) {
                $failures++
                Write-Log "Missing Drive directory $key" -Severity Warning
            }
            continue
        }
        $uploaded = $remote[$key]
        $hash = if ($files.Count -gt 1) { $hashes[$file.Path] } else { Get-KeeperStreamHash $State $file -Algorithm MD5 }
        if ($hash -isnot [string]) { return $hash }
        $matched = $null -ne $uploaded -and !$uploaded.IsDir -and $null -ne $uploaded.Size -and $hash -match '^[0-9a-f]{32}$' -and $uploaded.Size -eq $file.Length -and $uploaded.Hashes.MD5 -eq $hash
        if ($Recheck) { $matched = $matched -and $file.Hash -eq $hash }
        else { $file.Hash = $hash }
        if (!$matched) {
            $failures++
            Write-Log "Missing or mismatched Drive file $($file.Path) at $($State.Destination)" -Severity Warning
        }
        Write-Log "Drive verification file='$($file.Path)' bytes=$($file.Length) matched=$matched" -Severity Verbose
        if ($Recheck) { continue }
        $State.Results.Add([pscustomobject]@{
            RecordType='DriveUploadFile'; Source=$file.Path; Destination=($State.Destination + '/' + $key).TrimEnd('/')
            SizeBytes=$file.Length; Matched=$matched; LocalMD5=$hash; RemoteMD5=$uploaded.Hashes.MD5
        })
    }
    $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $State.Source) -CheckStamp
    if ($failure) { return $failure }
    if ($failures) {
        $reason = "$failures Google Drive entries missing or mismatched."
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Write-Log "Verified Drive files at $($State.Destination)" -Severity Success
}

function Move-KeeperToTrash {
    <#
    .SYNOPSIS
        Request native recoverable removal and verify the outcome.
    .DESCRIPTION
        Never substitutes permanent deletion when the system move fails.
    #>
    param([string]$Source)
    Write-Log "Starting system Trash on $Source" -Severity Info
    if ($IsLinux) {
        Write-Log "Running gio trash for $Source" -Severity Info
        try {
            Write-Log "Starting locate gio for $Source" -Severity Verbose
            $gio = Get-Command gio -CommandType Application -ErrorAction Stop | Select-Object -First 1
            Write-Log "Completed locate gio for $Source" -Severity Verbose
        } catch {
            $reason = "locate gio for $Source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        Write-Log "Starting gio trash at $Source" -Severity Info
        try {
            $output = @(& $gio.Source trash -- $Source 2>&1)
        } catch {
            $reason = "gio trash at $Source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }

        if ($LASTEXITCODE -ne 0) {
            $reason = "gio trash failed for $Source (exit $LASTEXITCODE) $(Get-KeeperRedactedTail -Text ($output -join ' '))"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    } elseif ($IsWindows) {
        try {
            Write-Log "Starting identify volume of $Source" -Severity Verbose
            $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Source))
            Write-Log "Completed identify volume of $Source" -Severity Verbose
        } catch {
            $reason = "identify volume of $Source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        if ($drive.DriveType -ne 'Fixed') {
            $reason = "No fixed local Recycle Bin for $Source"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        try {
            Write-Log "Starting inspect Recycle Bin for $Source" -Severity Verbose
            $bin = (New-Object -ComObject Shell.Application -ErrorAction Stop).NameSpace(10)
            $prior = @($bin.Items() | ForEach-Object Path)
            Write-Log "Completed inspect Recycle Bin for $Source" -Severity Verbose
        } catch {
            $reason = "inspect Recycle Bin for $Source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        Write-Log "Requesting Recycle Bin move for $Source" -Severity Info
        Write-Log "Starting request Recycle Bin move for $Source" -Severity Verbose
        try {
            $bin.MoveHere($Source, 0x400)
        } catch {
            $reason = "request Recycle Bin move for $Source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }

        try {
            Write-Log "Starting verify Recycle Bin entry for $Source" -Severity Verbose
            $timer = [Diagnostics.Stopwatch]::StartNew()
            do {
                $found = @($bin.Items() | Where-Object {
                    $_.Path -notin $prior -and $_.ExtendedProperty('System.Recycle.DeletedFrom') -eq [IO.Path]::GetDirectoryName($Source) -and
                    $_.ExtendedProperty('System.FileName') -eq [IO.Path]::GetFileName($Source)
                })
                if ($found.Count -and !(Test-Path -LiteralPath $Source -ErrorAction Stop)) { break }
                Start-Sleep -Milliseconds 200
            } while ($timer.Elapsed.TotalSeconds -lt 30)
            Write-Log "Completed verify Recycle Bin entry for $Source" -Severity Verbose
        } catch {
            $reason = "verify Recycle Bin entry for $Source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        if (!$found.Count) {
            $reason = "Recycle Bin move not confirmed for $Source"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    } else {
        $reason = 'System Trash is unavailable on this platform.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    try {
        Write-Log "Starting verify absence of $Source" -Severity Verbose
        if (Test-Path -LiteralPath $Source -ErrorAction Stop) {
            $reason = "Trash move not confirmed for $Source"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        Write-Log "Completed verify absence of $Source" -Severity Verbose
    } catch {
        $reason = "verify absence of $Source failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Write-Log "System Trash accepted $Source" -Severity Success
}

function Complete-KeeperDriveBatch {
    <#
    .SYNOPSIS
        Verify the entire Drive batch before removing its first source.
    .DESCRIPTION
        Reject overlaps and repeat the checks at each reversible rename.
    #>
    param($Queue, $Actions)
    $buffer = [byte[]]::new(2MB)
    $failure = $null
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $separator = [IO.Path]::DirectorySeparatorChar
    try {
        foreach ($state in $Queue) {
            $state.Buffer = $buffer
            if (!$seen.Add($state.Destination) -or !$state.Files) {
                $failure = [pscustomobject]@{Reason="Duplicate destination or no files to verify at $($state.Destination)"}
                break
            }
            foreach ($other in $Queue) {
                if ([object]::ReferenceEquals($state,$other)) { continue }
                if (($state.Source + $separator).StartsWith($other.Source + $separator,[StringComparison]::OrdinalIgnoreCase)) {
                    $failure = [pscustomobject]@{Reason="Overlapping Drive sources at $($state.Source)"}
                    break
                }
            }
            if ($failure) { break }
            $failure = Test-KeeperDriveCopy $state $state.Tree -Recheck
            if ($failure) { break }
            $failure = Assert-KeeperSource $state.Source -CheckUse
            if ($failure) { break }
        }
        for ($i = 0; $i -lt $Queue.Count; $i++) {
            $state = $Queue[$i]
            $row = $Actions[$i]
            if (!$failure) {
                $failure = Complete-KeeperVerifiedRemoval -State $state -Tree $state.Tree -Drive
            }
            if (!$failure) {
                $row.SourceRemoved = $true
                Write-Log "Drive verified at $($state.Destination). Removed $($state.Source)" -Severity Success -WriteBackToHost $true
                continue
            }
            $row.Status = if ($state.CleanupStarted) { 'CleanupIncomplete' } else { 'Failed' }
            $row.Verified = [bool]$state.CleanupStarted
            $row.RecoveryPath = $state.RecoveryPath
            $row.Reason = "Drive removal stopped for $($state.Source). $($failure.Reason)"
            if ($state.RecoveryPath) { $row.Reason += " Inspect original at $($state.RecoveryPath)." }
            Write-Log $row.Reason -Severity Error -WriteBackToHost $true
        }
    } finally {
        Write-Progress -Activity 'Verifying Drive batch' -Completed
    }
}
