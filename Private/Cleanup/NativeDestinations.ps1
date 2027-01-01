function Get-KeeperDriveRemote {
    <#
    .SYNOPSIS
        Resolve rclone and verify the configured remote type.
    #>
    param([string]$Remote)
    Write-Log "Starting rclone listremotes on $Remote" -Severity Verbose
    try {
        $exe = Get-Command rclone -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if (!$exe) { return New-KeeperFailure 'Install rclone and use rclone config to add Google Drive.' }
        $names = @(& $exe.Source listremotes --type drive --exact --ask-password=false 2>&1)
        if ($LASTEXITCODE -ne 0) {
            return New-KeeperFailure "rclone listremotes failed for $Remote (exit $LASTEXITCODE) $(Get-KeeperRedactedTail -Text ($names -join ' '))"
        }
        if ($names -cnotcontains $Remote) {
            return New-KeeperFailure "No Google Drive remote '$Remote'. Use rclone config to configure one."
        }
        Write-Log "Identified Drive remote $Remote" -Severity Verbose
        return $exe.Source
    } catch {
        return New-KeeperFailure "rclone listremotes on $Remote" $_
    }
}

function Send-KeeperDriveContent {
    <#
    .SYNOPSIS
        Copy immutable content with foreground transfer statistics.
    #>
    param($State)
    Write-Log "Starting rclone copy on $($State.Destination)" -Severity Verbose
    try {
        $verb = 'copyto'
        $flags = @('--progress', '--stats=1s', '--checksum', '--immutable', '--retries=1', '--ask-password=false')
        if ([IO.Directory]::Exists($State.Source)) {
            $verb = 'copy'
            $flags += '--create-empty-src-dirs'
        }
        $lastLine = ''
        & $State.Rclone $verb $State.Source $State.Destination @flags 2>&1 | ForEach-Object {
            $lastLine = Get-KeeperRedactedTail -Text "$lastLine $_"
            $_ | Out-Host
        }
        if ($LASTEXITCODE -ne 0) { return New-KeeperFailure "rclone upload failed (exit $LASTEXITCODE). Local source retained. $lastLine" }
        Write-Log "rclone $verb completed for $($State.Destination)" -Severity Success
    } catch {
        return New-KeeperFailure "rclone copy on $($State.Destination)" $_
    }
}

function Get-KeeperDriveContent {
    <#
    .SYNOPSIS
        Read file sizes and MD5 values from rclone.
    #>
    param($State, [bool]$Folder)
    Write-Log "Starting rclone lsjson on $($State.Destination)" -Severity Verbose
    try {
        [string[]]$options = if ($Folder) { '--recursive','--files-only' } else { '--stat' }
        $response = & $State.Rclone lsjson $State.Destination --hash-type MD5 --ask-password=false @options 2>&1
        if ($LASTEXITCODE -ne 0) { return New-KeeperFailure "Cannot verify Google Drive upload (exit $LASTEXITCODE) $(Get-KeeperRedactedTail -Text ($response -join ' '))." }
        $json = @($response | Where-Object { $_ -is [string] })
        $items = ConvertFrom-Json -InputObject ($json -join [Environment]::NewLine) -ErrorAction Stop
        Write-Log "Read Drive hashes at $($State.Destination)" -Severity Verbose
        return $items
    } catch {
        return New-KeeperFailure "rclone lsjson on $($State.Destination)" $_
    }
}

function Send-KeeperVerifiedUpload {
    <#
    .SYNOPSIS
        Compare local files with Drive and preserve per-file outcomes.
    #>
    param($State, $Tree)
    Write-Log "Starting Drive verification on $($State.Destination)" -Severity Verbose
    try {
        $folder = $Tree[''].Kind -eq 'Directory'
        if ($Tree.get_Values().Kind -contains 'Link') { return New-KeeperFailure 'Drive upload refuses links.' }
        Start-KeeperTransferPhase $State 'Uploading to Google Drive'
        $failure = Send-KeeperDriveContent $State
        if ($failure) { return $failure }
        Start-KeeperTransferPhase $State 'Verifying Drive file sizes and MD5 checksums'
        $remote = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
        foreach ($item in @(Get-KeeperDriveContent $State $folder)) {
            if ($item.Success -eq $false) { return $item }
            $key = if ($folder) { $item.Path } else { '' }
            if ($remote.ContainsKey($key)) { return New-KeeperFailure "Duplicate Drive entry $key" }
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
            if ($file.Kind -ne 'File') { continue }
            $key = $file.Key.Replace('\','/')
            $uploaded = $remote[$key]
            $hash = if ($files.Count -gt 1) { $hashes[$file.Path] } else { Get-KeeperStreamHash $State $file -Algorithm MD5 }
            if ($hash -isnot [string]) { return $hash }
            $matched = $null -ne $uploaded -and $uploaded.Size -eq $file.Length -and $uploaded.Hashes.MD5 -eq $hash
            if (!$matched) {
                $failures++
                Write-Log "Missing or mismatched Drive file $($file.Path) at $($State.Destination)" -Severity Warning
            }
            Write-Log "Drive verification file='$($file.Path)' bytes=$($file.Length) matched=$matched" -Severity Verbose
            $State.Results.Add([pscustomobject]@{
                RecordType='DriveUploadFile'; Source=$file.Path; Destination=($State.Destination + '/' + $key).TrimEnd('/')
                SizeBytes=$file.Length; Matched=$matched; LocalMD5=$hash; RemoteMD5=$uploaded.Hashes.MD5
            })
        }
        $failure = Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $State.Source) -CheckStamp
        if ($failure) { return $failure }
        if ($failures) { return New-KeeperFailure "$failures Google Drive files missing or mismatched." }
        Write-Log "Verified Drive files at $($State.Destination)" -Severity Success
    } catch {
        return New-KeeperFailure "Drive verification on $($State.Destination)" $_
    }
}

function Move-KeeperToTrash {
    <#
    .SYNOPSIS
        Request native recoverable removal and verify the outcome.
    #>
    param([string]$Source)
    Write-Log "Starting system Trash on $Source" -Severity Verbose
    try {
        if ($IsLinux) {
            Write-Log "Running gio trash for $Source" -Severity Verbose
            $gio = Get-Command gio -CommandType Application -ErrorAction Stop | Select-Object -First 1
            $output = @(& $gio.Source trash -- $Source 2>&1)
            if ($LASTEXITCODE -ne 0) { return New-KeeperFailure "gio trash failed for $Source (exit $LASTEXITCODE) $(Get-KeeperRedactedTail -Text ($output -join ' '))" }
        } elseif ($IsWindows) {
            $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Source))
            if ($drive.DriveType -ne 'Fixed') { return New-KeeperFailure "No fixed local Recycle Bin for $Source" }
            $bin = (New-Object -ComObject Shell.Application -ErrorAction Stop).NameSpace(10)
            $prior = @($bin.Items() | ForEach-Object Path)
            Write-Log "Requesting Recycle Bin move for $Source" -Severity Verbose
            $bin.MoveHere($Source, 0x400)
            $timer = [Diagnostics.Stopwatch]::StartNew()
            do {
                $found = @($bin.Items() | Where-Object {
                    $_.Path -notin $prior -and $_.ExtendedProperty('System.Recycle.DeletedFrom') -eq [IO.Path]::GetDirectoryName($Source) -and
                    $_.ExtendedProperty('System.FileName') -eq [IO.Path]::GetFileName($Source)
                })
                if ($found.Count -and !(Test-Path -LiteralPath $Source -ErrorAction Stop)) { break }
                Start-Sleep -Milliseconds 200
            } while ($timer.Elapsed.TotalSeconds -lt 30)
            if (!$found.Count) { return New-KeeperFailure "Recycle Bin move not confirmed for $Source" }
        } else { return New-KeeperFailure 'System Trash is unavailable on this platform.' }
        if (Test-Path -LiteralPath $Source -ErrorAction Stop) { return New-KeeperFailure "Trash move not confirmed for $Source" }
        Write-Log "System Trash accepted $Source" -Severity Success
    } catch {
        return New-KeeperFailure "system Trash on $Source" $_
    }
}
