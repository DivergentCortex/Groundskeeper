function Invoke-KeeperPathAction {
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    param([string]$SourceText, [string]$Operation, [string]$Destination, [switch]$Apply, [switch]$Force, [switch]$KeepSource)
    $ErrorActionPreference = 'Stop'
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $state = @{
        Source=$SourceText; Destination=$(if ($Operation -notin 'Archive','Trash') { $Destination }); Phase='Planning'; Bytes=0L
        Timer=[Diagnostics.Stopwatch]::new(); Buffer=$null
    }
    $status = 'Cancelled'
    $reason = ''
    $files = 0
    $verified = $false
    $removing = !$KeepSource -and $Operation -ne 'GoogleDrive'
    try {
        $source = Resolve-KeeperLiteralPath $SourceText
        $state.Source = $source
        Assert-KeeperSource $source
        $separator = [IO.Path]::DirectorySeparatorChar
        switch ($Operation) {
            'Trash' { $state.Destination = 'System Trash' }
            'Archive' { Set-KeeperArchiveDestination $state }
            'GoogleDrive' {
                if ($Destination -notmatch '^([a-zA-Z0-9_][a-zA-Z0-9_ .-]*:)([^:\r\n]*)$' -or $Destination -match '(^|[:/\\])\.\.([/\\]|$)') {
                    Write-Error 'Use a configured Google Drive remote:folder.'
                }
                $remote = $Destination.Substring(0, $Destination.IndexOf(':') + 1)
                $state.Rclone = Get-KeeperDriveRemote $remote
                $folder = $Destination.Substring($remote.Length).Trim('/')
                $state.Destination = $remote + $(if ($folder) { "$folder/" }) + [IO.Path]::GetFileName($source)
            }
            { $_ -in 'BackupTo','VerifyBackup' } {
                $dest = Resolve-KeeperLiteralPath $Destination
                $state.Destination = $dest
                if (($dest + $separator).StartsWith($source + $separator, [StringComparison]::OrdinalIgnoreCase) -or
                    ($source + $separator).StartsWith($dest + $separator, [StringComparison]::OrdinalIgnoreCase)) {
                    Write-Error 'Source and destination overlap.'
                }
                if (![IO.Directory]::Exists([IO.Path]::GetDirectoryName($dest))) { Write-Error 'Mount the target and provide an existing parent directory.' }
                $exists = Test-Path -LiteralPath $dest
                if ($Operation -eq 'BackupTo' -and $exists) { Write-Error 'Destination exists. Use -VerifyBackup to compare it without overwriting.' }
                if ($Operation -eq 'VerifyBackup' -and !$exists) { Write-Error 'Backup not found.' }
            }
            default { Write-Error 'Unknown operation.' }
        }
        if ($Operation -in 'Archive','BackupTo','VerifyBackup' -and !(Test-KeeperTestBoundary -Path $state.Destination).Allowed) {
            Write-Error 'Destination outside test boundary.'
        }
        Write-Progress -Id 4798 -Activity 'Measuring source' -Status $source
        $tree = Get-KeeperTransferTree $source
        foreach ($entry in $tree.get_Values()) {
            if ($entry.Kind -eq 'File') { $state.Bytes += $entry.Length; $files++ }
        }
        $action = switch ($Operation) {
            'GoogleDrive' { 'Upload and verify, keep original' }
            'Archive' {
                if ($KeepSource) { 'Create and verify project ZIP, keep original' }
                else { 'Create and verify project ZIP, remove original' }
            }
            'Trash' { 'Move to system Trash' }
            default {
                if ($KeepSource) { "$Operation and retain source" }
                else { "$Operation and replace original with a link after verification" }
            }
        }
        $summary = "$source -> $($state.Destination) ($files files, $($state.Bytes) bytes)"
        Write-Log "$action $summary" -Severity Info -WriteBackToHost $true
        if ($Force -and !$WhatIfPreference) { $ConfirmPreference = 'None' }
        if (!$Apply -or !$PSCmdlet.ShouldProcess($summary, $action)) {
            $status = if (!$Apply -or $WhatIfPreference) { 'Preview' } else { 'Declined' }
        } else {
            $state.Buffer = [byte[]]::new(2MB)
            Assert-KeeperSource $source -CheckUse:$removing
            if ($Operation -eq 'Trash') {
                Compare-KeeperTransferTree $tree (Get-KeeperTransferTree $source) -CheckStamp
                Move-KeeperToTrash $source
                $status = 'Trashed'
            } elseif ($Operation -eq 'GoogleDrive') {
                Send-KeeperVerifiedUpload $state $tree
                $verified = $true
                $status = 'Uploaded'
            } else {
                $archive = $Operation -eq 'Archive'
                if ($archive) { $copy = New-KeeperProjectArchive $state $tree }
                else { $copy = New-KeeperLocalBackup $state $tree -Existing:($Operation -eq 'VerifyBackup') }
                if ($removing) {
                    Complete-KeeperVerifiedRemoval $state $tree $copy -Link:(!$archive)
                    $status = if ($archive) { 'Archived' } else { 'Linked' }
                } else {
                    Compare-KeeperTransferTree $tree (Get-KeeperTransferTree $source) -CheckStamp
                    $status = 'Verified'
                }
                $verified = $true
            }
        }
    } catch {
        $status = 'Failed'
        $reason = $_.Exception.Message
        Write-Log "$Operation failed during $($state.Phase) at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $reason" -Severity Error -WriteBackToHost $true
    } finally {
        Write-Progress -Id 4798 -Activity $state.Phase -Completed
        Write-Log "$Operation $status source='$($state.Source)' destination='$($state.Destination)' verified=$verified files=$files bytes=$($state.Bytes) elapsed=$($clock.Elapsed) log='$script:KeeperLogPath'" -Severity Info -WriteBackToHost $true
    }
    [pscustomobject]@{
        RecordType='PathAction'; Operation=$Operation; Status=$status; Source=$state.Source
        Destination=$state.Destination; SizeBytes=$state.Bytes; FileCount=$files
        Verified=$verified; Reason=$reason; Duration=$clock.Elapsed; LogPath=$script:KeeperLogPath
    }
}
