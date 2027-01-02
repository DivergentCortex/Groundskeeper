function Set-KeeperPathPlan {
    <#
    .SYNOPSIS
        Validate a named operation and measure content when needed.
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
        Resolves the destination and checks overlap before asking for confirmation.
    #>
    param($State, $SourceText, $Operation, $Destination)
    Write-Log "Planning $Operation for $SourceText" -Severity Verbose
    if ($Operation -in 'BackupTo','VerifyBackup','Archive' -and $PSVersionTable.PSVersion -lt [version]'7.3') {
        $reason = 'Use PowerShell 7.3 or later for verified local backups and project archives.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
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
            if (!(Test-Path -LiteralPath $source -ErrorAction Ignore)) {
                $reason = "Missing path $source"
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            return
        }
        'Archive' { $failure = Set-KeeperArchiveDestination $state
            if ($failure) { return $failure } }
        'GoogleDrive' {
            if ($Destination -notmatch '^([a-zA-Z0-9_][a-zA-Z0-9_ .-]*:)([^:\r\n]*)$' -or $Destination -match '(^|[:/\\])\.\.([/\\]|$)') {
                $reason = 'Use a configured Google Drive remote:folder.'
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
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
                $reason = 'Source and destination overlap.'
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            if (![IO.Directory]::Exists([IO.Path]::GetDirectoryName($dest))) {
                $reason = 'Mount the target and provide an existing parent directory.'
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            $exists = Test-Path -LiteralPath $dest
            if ($Operation -eq 'BackupTo' -and $exists) {
                $reason = 'Destination exists. Use -VerifyBackup to compare it without overwriting.'
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
            if ($Operation -eq 'VerifyBackup' -and !$exists) {
                $reason = 'Backup not found.'
                Write-Log $reason -Severity Error -WriteBackToHost $true
                return [pscustomobject]@{Success=$false; Reason=$reason}
            }
        }
        default {
            $reason = 'Unknown operation.'
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
    }
    if ($Operation -in 'Archive','BackupTo','VerifyBackup' -and !(Test-KeeperTestBoundary -Path $state.Destination).Allowed) {
        $reason = 'Destination outside test boundary.'
        Write-Log $reason -Severity Error -WriteBackToHost $true
        return [pscustomobject]@{Success=$false; Reason=$reason}
    }
    Write-Progress -Activity 'Measuring source' -Status $source
    $tree = Get-KeeperTransferTree $source
    if ($tree -isnot [Collections.IDictionary]) { return $tree }
    $state.Tree = $tree
    foreach ($entry in $tree.get_Values()) {
        if ($Operation -eq 'Archive' -and [IO.Path]::GetFileName($entry.Path) -in '.git','.archive') {
            $reason = "Refusing nested project storage at $($entry.Path)"
            Write-Log $reason -Severity Error -WriteBackToHost $true
            return [pscustomobject]@{Success=$false; Reason=$reason}
        }
        if ($entry.Kind -eq 'Link' -and $state.Links -is [Collections.Generic.List[object]]) {
            $state.Links.Add([pscustomobject]@{Path=$entry.Key;Target=$entry.Target})
        }
        if ($entry.Kind -eq 'File') { $state.Bytes += $entry.Length; $state.Files++ }
    }
    Write-Log "Measured $($state.Files) files for $Operation" -Severity Verbose
}

function New-KeeperBackupPlan {
    <#
    .SYNOPSIS
        Measure all requested inputs before any backup begins.
    .DESCRIPTION
        Multiple sources share a destination directory. Reject overlaps and
        duplicate destinations and reserve enough free space for the entire run.
    #>
    param([string[]]$Path, [string]$Operation, [string]$Destination)
    $required = 0L
    $plans = [Collections.Generic.List[object]]::new()
    $conflict = ''
    $separator = [IO.Path]::DirectorySeparatorChar
    Write-Log "Planning $($Path.Count) local backups under $Destination" -Severity Info
    foreach ($source in $Path) {
        $state = @{Source=$source; Destination=$Destination; Bytes=0L; Files=0; Links=[Collections.Generic.List[object]]::new()}
        $plans.Add($state)
        if ($Path.Count -gt 1) {
            $resolved = Resolve-KeeperLiteralPath $source
            if ($resolved -isnot [string]) { $state.Failure = $resolved; continue }
            $state.Destination = [IO.Path]::Combine($Destination, [IO.Path]::GetFileName($resolved))
        }
        $state.Failure = Set-KeeperPathPlan $state $source $Operation $state.Destination
        if ($state.Failure) { continue }
        if ($Operation -eq 'BackupTo') { $required += $state.Bytes }
        foreach ($other in $plans) {
            if ($other -eq $state -or $other.Failure) { continue }
            if ($state.Destination -eq $other.Destination) { $conflict = "Duplicate destination $($state.Destination)" }
            foreach ($pair in @(@($state.Source,$other.Source),@($state.Source,$other.Destination),@($state.Destination,$other.Source))) {
                $left = $pair[0] + $separator
                $right = $pair[1] + $separator
                if ($left.StartsWith($right,[StringComparison]::OrdinalIgnoreCase) -or $right.StartsWith($left,[StringComparison]::OrdinalIgnoreCase)) {
                    $conflict = "Overlapping backup paths $left and $right"
                }
            }
        }
    }
    $valid = $plans | Where-Object { !$_.Failure } | Select-Object -First 1
    if ($valid) {
        $parent = [IO.Path]::GetDirectoryName($valid.Destination)
        $space = Get-KeeperDriveTestSpace -Path $parent
        if (!$space.Success) { $conflict = "Cannot measure free space at $parent. $($space.Reason)" }
        elseif ($required -gt $space.FreeBytes) { $conflict = "Insufficient space at $parent. Required $required bytes, available $($space.FreeBytes) bytes." }
        else { Write-Log "Backup requires $required bytes, available $($space.FreeBytes) bytes at $parent" -Severity Info -WriteBackToHost $true }
        foreach ($state in $plans) {
            $state.RequiredBytes = $required
            $state.AvailableBytes = $space.FreeBytes
            if ($conflict -and !$state.Failure) { $state.Failure = [pscustomobject]@{Success=$false;Reason=$conflict} }
        }
    }
    if ($conflict) { Write-Log $conflict -Severity Error -WriteBackToHost $true }
    return $plans
}

function Invoke-KeeperPathAction {
    <#
    .SYNOPSIS
        Preview or apply one named operation and report its final state.
    .DESCRIPTION
        Emits transfer verification records followed by one final outcome.
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    param([string]$SourceText, [string]$Operation, [string]$Destination, [switch]$Apply, [switch]$Force, [switch]$KeepSource, $Plan, $DriveQueue)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $state = @{
        Source=$SourceText; Destination=$(if ($Operation -notin 'Archive','Trash') { $Destination }); Phase='Planning'; Bytes=0L
        Files=0; Results=[Collections.Generic.List[object]]::new(); Timer=[Diagnostics.Stopwatch]::new(); Buffer=$null
    }
    $status = 'Cancelled'
    $failure = $null
    $verified = $false
    $removing = !$KeepSource
    Write-Log "Starting $Operation for $SourceText" -Severity Info
    try {
        if ($Plan) {
            foreach ($key in $Plan.Keys) { $state[$key] = $Plan[$key] }
            $failure = $Plan.Failure
        } else {
            $failure = Set-KeeperPathPlan $state $SourceText $Operation $Destination
        }
        if ($failure) { return }
        $source = $state.Source
        $tree = $state.Tree
        $action = switch ($Operation) {
            'GoogleDrive' {
                if ($KeepSource) { 'Upload and verify, keep original' }
                else { 'Upload, verify and remove original' }
            }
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
            if (!$failure) {
                $verified = $true
                $status = 'Uploaded'
                if ($removing) {
                    $state.Buffer = $null
                    $DriveQueue.Add($state)
                }
            }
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
        if ($state.RecoveryPath) { $reason += " Inspect original at $($state.RecoveryPath)." }
        if ($state.PartialPath) { $reason += " Check staging path $($state.PartialPath)." }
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
            RequiredBytes=$state.RequiredBytes; AvailableBytes=$state.AvailableBytes
            Links=$state.Links; PartialPath=$state.PartialPath; RecoveryPath=$state.RecoveryPath
            SourceRemoved=$(if ($Operation -eq 'GoogleDrive') { $false })
            Verified=$verified; Reason=$reason; Duration=$clock.Elapsed; LogPath=$script:KeeperLogPath
        }
    }
}
