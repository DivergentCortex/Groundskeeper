function Set-KeeperPathPlan {
    <#
    .SYNOPSIS
        Validate a named operation and measure content when needed.
    #>
    param($State, $SourceText, $Operation, $Destination)
    Write-Log "Planning $Operation for $SourceText" -Severity Verbose
    try {
        if ($Operation -in 'BackupTo','VerifyBackup','Archive' -and $PSVersionTable.PSVersion -lt [version]'7.3') {
            return New-KeeperFailure 'Use PowerShell 7.3 or later for verified local backups and project archives.'
        }
        $source = Resolve-KeeperLiteralPath $SourceText
        if ($source -isnot [string]) { return $source }
        $state.Source = $source
        $failure = Assert-KeeperSource $source
        if ($failure) { return $failure }
        $separator = [IO.Path]::DirectorySeparatorChar
        switch ($Operation) {
            'Trash' {
                $state.Destination = 'System Trash'
                if (!(Test-Path -LiteralPath $source -ErrorAction Stop)) { return New-KeeperFailure "Missing path $source" }
                return
            }
            'Archive' { $failure = Set-KeeperArchiveDestination $state
                if ($failure) { return $failure } }
            'GoogleDrive' {
                if ($Destination -notmatch '^([a-zA-Z0-9_][a-zA-Z0-9_ .-]*:)([^:\r\n]*)$' -or $Destination -match '(^|[:/\\])\.\.([/\\]|$)') {
                    return New-KeeperFailure 'Use a configured Google Drive remote:folder.'
                }
                $remote = $Destination.Substring(0, $Destination.IndexOf(':') + 1)
                $state.Rclone = Get-KeeperDriveRemote $remote
                if ($state.Rclone -isnot [string]) { return $state.Rclone }
                $folder = $Destination.Substring($remote.Length).Trim('/')
                $state.Destination = $remote + $(if ($folder) { "$folder/" }) + [IO.Path]::GetFileName($source)
            }
            { $_ -in 'BackupTo','VerifyBackup' } {
                $dest = Resolve-KeeperLiteralPath $Destination
                if ($dest -isnot [string]) { return $dest }
                $state.Destination = $dest
                if (($dest + $separator).StartsWith($source + $separator, [StringComparison]::OrdinalIgnoreCase) -or
                    ($source + $separator).StartsWith($dest + $separator, [StringComparison]::OrdinalIgnoreCase)) {
                    return New-KeeperFailure 'Source and destination overlap.'
                }
                if (![IO.Directory]::Exists([IO.Path]::GetDirectoryName($dest))) { return New-KeeperFailure 'Mount the target and provide an existing parent directory.' }
                $exists = Test-Path -LiteralPath $dest
                if ($Operation -eq 'BackupTo' -and $exists) { return New-KeeperFailure 'Destination exists. Use -VerifyBackup to compare it without overwriting.' }
                if ($Operation -eq 'VerifyBackup' -and !$exists) { return New-KeeperFailure 'Backup not found.' }
            }
            default { return New-KeeperFailure 'Unknown operation.' }
        }
        if ($Operation -in 'Archive','BackupTo','VerifyBackup' -and !(Test-KeeperTestBoundary -Path $state.Destination).Allowed) {
            return New-KeeperFailure 'Destination outside test boundary.'
        }
        Write-Progress -Activity 'Measuring source' -Status $source
        $tree = Get-KeeperTransferTree $source
        if ($tree -isnot [Collections.IDictionary]) { return $tree }
        $state.Tree = $tree
        foreach ($entry in $tree.get_Values()) {
            if ($Operation -eq 'Archive' -and [IO.Path]::GetFileName($entry.Path) -in '.git','.archive') {
                return New-KeeperFailure "Refusing nested project storage at $($entry.Path)"
            }
            if ($entry.Kind -eq 'File') { $state.Bytes += $entry.Length; $state.Files++ }
        }
        Write-Log "Measured $($state.Files) files for $Operation" -Severity Verbose
    } catch { return New-KeeperFailure "Plan $Operation for $SourceText" $_ }
}

function Invoke-KeeperPathAction {
    <#
    .SYNOPSIS
        Preview or apply one named operation and report its final state.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    param([string]$SourceText, [string]$Operation, [string]$Destination, [switch]$Apply, [switch]$Force, [switch]$KeepSource)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $state = @{
        Source=$SourceText; Destination=$(if ($Operation -notin 'Archive','Trash') { $Destination }); Phase='Planning'; Bytes=0L
        Files=0; Results=[Collections.Generic.List[object]]::new(); Timer=[Diagnostics.Stopwatch]::new(); Buffer=$null
    }
    $status = 'Cancelled'
    $failure = $null
    $verified = $false
    $removing = !$KeepSource -and $Operation -ne 'GoogleDrive'
    Write-Log "Starting $Operation for $SourceText" -Severity Info
    try {
        $failure = Set-KeeperPathPlan $state $SourceText $Operation $Destination
        if ($failure) { return }
        $source = $state.Source
        $tree = $state.Tree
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
        $summary = "$source -> $($state.Destination)"
        if ($tree) { $summary += " ($($state.Files) files, $($state.Bytes) bytes)" }
        Write-Log "$action $summary" -Severity Info -WriteBackToHost $true
        if (!$Apply -or !$PSCmdlet.ShouldProcess($summary, $action)) {
            $status = if (!$Apply -or $WhatIfPreference) { 'Preview' } else { 'Declined' }
            return
        }
        $state.Buffer = [byte[]]::new(2MB)
        $failure = Assert-KeeperSource $source -CheckUse:$removing -Recoverable:($Operation -eq 'Trash')
        if ($failure) { return }
        if ($Operation -eq 'Trash') {
            $failure = Move-KeeperToTrash $source
            if (!$failure) { $status = 'Trashed' }
            return
        }
        if ($Operation -eq 'GoogleDrive') {
            $failure = Send-KeeperVerifiedUpload $state $tree
            if (!$failure) { $verified = $true; $status = 'Uploaded' }
            return
        }
        $archive = $Operation -eq 'Archive'
        if ($archive) { $copy = New-KeeperProjectArchive $state $tree }
        else { $copy = New-KeeperLocalBackup $state $tree -Existing:($Operation -eq 'VerifyBackup') }
        if ($copy -isnot [Collections.IDictionary]) { $failure = $copy; return }
        $verified = $true
        if ($removing) {
            $failure = Complete-KeeperVerifiedRemoval $state $tree $copy -Link:(!$archive)
            $status = if ($archive) { 'Archived' } else { 'Linked' }
        } else {
            $failure = Compare-KeeperTransferTree $tree (Get-KeeperTransferTree $source) -CheckStamp
            $status = 'Verified'
        }
        if ($failure -and !$state.CleanupStarted) { $verified = $false }
    } finally {
        Write-Progress -Activity $state.Phase -Completed
        $reason = ''
        if ($failure) { $status = 'Failed'; $reason = $failure.Reason }
        if ($failure -and $state.CleanupStarted) { $status = 'CleanupIncomplete' }
        $severity = switch ($status) {
            CleanupIncomplete { 'Error' }
            Failed { 'Error' }
            Cancelled { 'Warning' }
            Declined { 'Warning' }
            Preview { 'Info' }
            default { 'Success' }
        }
        Write-Log "$Operation $status source='$($state.Source)' destination='$($state.Destination)' verified=$verified files=$($state.Files) bytes=$($state.Bytes) elapsed=$($clock.Elapsed) log='$script:KeeperLogPath' $reason" -Severity $severity -WriteBackToHost $true
        $state.Results
        [pscustomobject]@{
            RecordType='PathAction'; Operation=$Operation; Status=$status; Source=$state.Source
            Destination=$state.Destination; SizeBytes=$state.Bytes; FileCount=$state.Files
            Verified=$verified; Reason=$reason; Duration=$clock.Elapsed; LogPath=$script:KeeperLogPath
        }
    }
}
