# Native tools keep their progress and diagnostics on the operator's terminal.
function Get-KeeperDriveRemote {
    param([string]$Remote)
    $exe = Get-Command rclone -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (!$exe) { Write-Error 'Install rclone and use rclone config to add Google Drive.' -ErrorAction Stop }
    $names = @(& $exe.Source listremotes --type drive --exact --ask-password=false)
    if ($LASTEXITCODE -ne 0 -or $names -cnotcontains $Remote) {
        Write-Error "No Google Drive remote $Remote Use rclone config to configure one." -ErrorAction Stop
    }
    return $exe.Source
}

function Send-KeeperDriveContent {
    param($State)
    $verb = 'copyto'
    $flags = @('--progress', '--stats=1s', '--checksum', '--immutable', '--retries=1', '--ask-password=false')
    if ([IO.Directory]::Exists($State.Source)) {
        $verb = 'copy'
        $flags += '--create-empty-src-dirs'
    }
    & $State.Rclone $verb $State.Source $State.Destination @flags | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Error "rclone upload failed (exit $LASTEXITCODE). Local source retained." -ErrorAction Stop }
}

function Get-KeeperDriveContent {
    param($State, [bool]$Folder)
    [string[]]$options = if ($Folder) { '--recursive','--files-only' } else { '--stat' }
    $response = & $State.Rclone lsjson $State.Destination --hash-type MD5 --ask-password=false @options
    if ($LASTEXITCODE -ne 0) { Write-Error "Cannot verify Google Drive upload (exit $LASTEXITCODE)." -ErrorAction Stop }
    ConvertFrom-Json -InputObject ($response -join [Environment]::NewLine) -ErrorAction Stop
}

function Send-KeeperVerifiedUpload {
    param($State, $Tree)
    $folder = $Tree[''].Kind -eq 'Directory'
    if ($Tree.get_Values().Kind -contains 'Link') { Write-Error 'Drive upload refuses links.' -ErrorAction Stop }
    Start-KeeperTransferPhase $State 'Uploading to Google Drive'
    Send-KeeperDriveContent $State
    Start-KeeperTransferPhase $State 'Verifying Drive file sizes and MD5 checksums'
    $remote = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($item in @(Get-KeeperDriveContent $State $folder)) {
        $key = if ($folder) { $item.Path } else { '' }
        $remote.Add($key, $item)
    }
    $failures = 0
    foreach ($file in $Tree.get_Values()) {
        if ($file.Kind -ne 'File') { continue }
        $key = $file.Key.Replace('\','/')
        $uploaded = $remote[$key]
        $hash = Get-KeeperStreamHash $State $file -Algorithm MD5
        $matched = $null -ne $uploaded -and $uploaded.Size -eq $file.Length -and $uploaded.Hashes.MD5 -eq $hash
        if (!$matched) { $failures++ }
        Write-Log "Drive verification file='$($file.Path)' bytes=$($file.Length) matched=$matched" -Severity Info
        [pscustomobject]@{
            RecordType='DriveUploadFile'; Source=$file.Path; Destination=($State.Destination + '/' + $key).TrimEnd('/')
            SizeBytes=$file.Length; Matched=$matched; LocalMD5=$hash; RemoteMD5=$uploaded.Hashes.MD5
        }
    }
    Compare-KeeperTransferTree $Tree (Get-KeeperTransferTree $State.Source) -CheckStamp
    if ($failures) { Write-Error "$failures Google Drive files missing or mismatched." -ErrorAction Stop }
}

function Move-KeeperToTrash {
    param([string]$Source)
    if ($IsLinux) {
        $gio = Get-Command gio -CommandType Application -ErrorAction Stop | Select-Object -First 1
        & $gio.Source trash -- $Source | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Error "Trash failed (gio exit $LASTEXITCODE)." -ErrorAction Stop }
    } elseif ($IsWindows -or $env:OS -eq 'Windows_NT') {
        # Shell automation is limited to the Recycle Bin action. Never call a delete fallback.
        $shell = New-Object -ComObject Shell.Application -ErrorAction Stop
        $bin = $shell.NameSpace(10)
        $bin.MoveHere($Source, 0x400)
    } else { Write-Error 'System Trash is unavailable on this platform.' -ErrorAction Stop }
    if (Test-Path -LiteralPath $Source) { Write-Error 'Move to Trash was not confirmed.' -ErrorAction Stop }
}
