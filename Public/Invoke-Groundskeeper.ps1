
function Invoke-Groundskeeper {
    <#
    .SYNOPSIS
        Shows what can be cleaned and, with -Apply, cleans it or deletes the paths you name.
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
        Run without -Apply to preview eligible locations, their sizes and status.
        Check the Id and Path before selecting a location. Add -Apply and every place in the Safe to clean group that is
        ready is emptied, asking about each one first. Add -Force as well, or pass
        -Confirm:$false, and it does not ask. Left to itself it empties nothing in the
        Investigate group, and it skips and names a place a running program has open.

        To delete anything else, name it. -Path deletes a file or a whole folder, and -ItemId
        empties a catalog place, whatever group it is in. Your choice is not second-guessed.
        Four things cannot be named: a whole drive, the home folder or a folder that holds it,
        a folder with another drive mounted inside it, and a link (name the real file or folder).
        Links inside a folder are removed without being followed, every place is checked again
        right before its delete, and every removal is logged.
    .PARAMETER Apply
        Delete after confirmation. Use -Apply -WhatIf to see proposed deletions. Deleted data
        cannot be restored by this command. A later application run may download caches again.
    .PARAMETER Force
        With -Apply, skips Safe prompts. Permanent deletion of a literal path or Investigate ID
        requires YES even with -Confirm:$false. Without -Apply it changes nothing. A place you named
        with -Path or -ItemId is removed even when a running program has it open. With nothing
        named, a place in use is still skipped. Backup, archive and Trash operations
        refuse to remove a busy source even with -Force.
    .PARAMETER Path
        Literal paths. Without a destination switch, -Apply permanently deletes the named items.
        For multiple sources, name an existing destination folder. Preview is the default for every operation.
    .PARAMETER BackupTo
        Copy one source to a new exact path or several to distinct names under an existing folder. Verify every file with SHA-256
        before replacing the source with a symbolic link. Use -KeepSource for a copy only. Links inside folders are recorded without traversal.
    .PARAMETER VerifyBackup
        Check an existing copy or the matching names in a destination folder. With -Apply replace the source with a
        link only on a full match. Include -KeepSource to check without removing anything.
    .PARAMETER KeepSource
        Retain the original after a local backup, comparison or Google Drive upload.
    .PARAMETER GoogleDrive
        Upload under a configured rclone Google Drive remote:folder. Show live transfer
        statistics and verify each file by size and MD5. On apply, remove verified originals unless you specify -KeepSource.
    .PARAMETER Archive
        Create a new ZIP in the nearest project .archive folder, read back every entry
        and keep the source. A Git root can start a new archive.
    .PARAMETER RemoveSource
        With -Archive, remove the source after verifying the ZIP and rechecking the original.
    .PARAMETER Trash
        Move each named path to system Trash or the Recycle Bin. There is no permanent fallback.
    .PARAMETER CatalogPath
        Path to a trusted catalog. Defaults to Config/StorageCatalog.psd1.
        Review custom entries before allowing removal.
    .PARAMETER ItemId
        Limits the cleanup to these catalog ids. Each value must match an id in the selected
        catalog. With no values, all ready places in the Safe to clean group are considered.
    .EXAMPLE
        Invoke-Groundskeeper

        Shows what could be cleaned, largest first, and removes nothing.
    .EXAMPLE
        Invoke-Groundskeeper -Apply

        Cleans the Safe to clean places, asking before each one.
    .EXAMPLE
        Invoke-Groundskeeper -ItemId NpmCache -Apply -WhatIf

        Preview deletion of just the Node package cache. Other locations stay out of scope.
    .EXAMPLE
        Invoke-Groundskeeper -ItemId NpmCache -Apply -Confirm

        Ask before emptying the selected cache. A cache in use is still skipped.
    .EXAMPLE
        Invoke-Groundskeeper -Path ~/vm/old-server.vmdk, ~/Videos/raw -Apply

        Deletes one file and one folder, asking about each, and logs what went.
    .EXAMPLE
        Invoke-Groundskeeper -Path ./reports -GoogleDrive 'work:Backups' -KeepSource -Apply
        Upload with rclone progress and check the remote files. Keep local reports.
    .EXAMPLE
        Invoke-Groundskeeper -Path ./notes -Archive -Apply
        Verify a new project ZIP and keep the notes.
    .OUTPUTS
        Destination operations return a PathAction record with Status, Verified, Reason,
        LogPath and source SizeBytes. Drive verification also reports each file.
        PSCustomObject. Preview lists findings, totals and drive space. With -Apply,
        inspect each Status and the CleanupTotal record. SizeBytes reports space freed.
        FailedCount, SkippedCount and DeclinedCount explain incomplete cleanup.
    .INPUTS
        None. This command does not accept pipeline input.
    .LINK
        Get-Groundskeeper
    .LINK
        Show-Groundskeeper
    #>
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High', DefaultParameterSetName='Catalog')]
    [OutputType([pscustomobject])]
    param(
        [switch]$Apply,
        [switch]$Force,
        [Parameter(Mandatory=$true, ParameterSetName='Path')]
        [Parameter(Mandatory=$true, ParameterSetName='BackupTo')]
        [Parameter(Mandatory=$true, ParameterSetName='VerifyBackup')]
        [Parameter(Mandatory=$true, ParameterSetName='GoogleDrive')]
        [Parameter(Mandatory=$true, ParameterSetName='Archive')]
        [Parameter(Mandatory=$true, ParameterSetName='Trash')]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path,
        [Parameter(Mandatory=$true, ParameterSetName='BackupTo')]
        [ValidateNotNullOrEmpty()]
        [string]$BackupTo,
        [Parameter(Mandatory=$true, ParameterSetName='VerifyBackup')]
        [ValidateNotNullOrEmpty()]
        [string]$VerifyBackup,
        [Parameter(Mandatory=$true, ParameterSetName='GoogleDrive')]
        [ValidateNotNullOrEmpty()]
        [string]$GoogleDrive,
        [Parameter(Mandatory=$true, ParameterSetName='Archive')]
        [switch]$Archive,

        [Parameter(ParameterSetName='Archive')]
        [switch]$RemoveSource,
        [Parameter(Mandatory=$true, ParameterSetName='Trash')]
        [switch]$Trash,
        [Parameter(ParameterSetName='BackupTo')]
        [Parameter(ParameterSetName='VerifyBackup')]
        [Parameter(ParameterSetName='GoogleDrive')]
        [switch]$KeepSource,
        [Parameter(ParameterSetName='Catalog')]
        [string]$CatalogPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),
        [Parameter(ParameterSetName='Catalog')]
        [string[]]$ItemId=@()
    )

    $operation = $PSCmdlet.ParameterSetName
    if ($operation -notin 'Catalog', 'Path') {
        Write-Log "Starting Invoke-Groundskeeper $operation for $($Path.Count) paths" -Severity Info
        if ($PSBoundParameters[$operation] -is [switch] -and -not $PSBoundParameters[$operation]) {
            Write-Log "Invoke-Groundskeeper disabled action $operation. No files changed." -Severity Warning -WriteBackToHost $true
            return
        }
        if ($operation -eq 'Archive') { $KeepSource = !$RemoveSource }
        if ($Force -and $Apply -and !$PSBoundParameters.ContainsKey('Confirm')) { $ConfirmPreference = 'None' }
        $destination = if ($operation -notin 'Archive','Trash') { $PSBoundParameters[$operation] }
        $failed = 0
        $completed = 0
        $declined = 0
        $plans = @()
        if ($operation -in 'BackupTo','VerifyBackup') {
            $plans = @(New-KeeperBackupPlan -Path $Path -Operation $operation -Destination $destination)
            if ($plans.Count -ne $Path.Count) {
                Write-Log 'Invoke-Groundskeeper could not plan every backup. Nothing changed.' -Severity Error
                return
            }
        }
        $driveQueue = [Collections.Generic.List[object]]::new()
        $driveResults = [Collections.Generic.List[object]]::new()
        $index = 0
        foreach ($sourceText in $Path) {
            $plan = if ($plans.Count) { $plans[$index++] }
            $rows = Invoke-KeeperPathAction -DriveQueue $driveQueue -Plan $plan -SourceText $sourceText -Operation $operation -Destination $destination -KeepSource:$KeepSource -Apply:$Apply -Force:$Force
            if ($operation -eq 'GoogleDrive' -and !$KeepSource -and $Apply) {
                foreach ($row in $rows) { $driveResults.Add($row) }
            } else { $rows }
            if (@($rows)[-1].Status -in 'Verified','Archived','Uploaded','Trashed','Linked') { $completed++ }
            if (@($rows)[-1].Status -eq 'Declined') { $declined++ }
            if (!$rows -or @($rows)[-1].Status -in 'Failed','Cancelled','CleanupIncomplete') { $failed++ }
        }
        if ($driveResults.Count) {
            if ($driveQueue.Count -eq $Path.Count) {
                $actions = @($driveResults | Where-Object RecordType -eq PathAction)
                Complete-KeeperDriveBatch $driveQueue $actions
                $failed = @($actions | Where-Object Status -ne Uploaded).Count
            } else {
                Write-Log 'Drive batch incomplete. All originals retained.' -Severity Warning -WriteBackToHost $true
            }
            $driveResults
        }
        if ($failed) { Write-Log "Invoke-Groundskeeper $operation failed for $failed paths" -Severity Error }
        elseif ($declined) { Write-Log "Invoke-Groundskeeper $operation declined $declined of $($Path.Count) paths" -Severity Warning }
        elseif ($completed -eq $Path.Count) { Write-Log "Invoke-Groundskeeper $operation completed for $completed paths" -Severity Success }
        else { Write-Log "Invoke-Groundskeeper $operation completed $completed of $($Path.Count) paths" -Severity Info }
        return
    }

    Write-Log "Starting Invoke-Groundskeeper (apply=$([bool]$Apply), force=$([bool]$Force), catalog='$CatalogPath')" -Severity Info
    if ($Force -and $Apply -and -not $PSBoundParameters.ContainsKey('Confirm')) { $ConfirmPreference = 'None' }
    $selection = @{ CatalogPath=$CatalogPath; ItemId=$ItemId }
    $expected = @($ItemId | Select-Object -Unique).Count
    if ($operation -eq 'Path') {
        $full = foreach ($text in $Path) {
            try {
                Write-Log "Resolving the named path '$text'" -Severity Verbose
                $resolved = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($text))
                $root = [System.IO.Path]::GetPathRoot($resolved)
                if ($resolved.Length -gt $root.Length) { $resolved.TrimEnd([System.IO.Path]::DirectorySeparatorChar) } else { $resolved }
                Write-Log "Resolved '$text' to '$resolved'" -Severity Verbose
            }
            catch {
                Write-Log "'$text' is not a usable path and was left out: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning -WriteBackToHost $true
            }
        }
        if (!$full) {
            Write-Log 'Invoke-Groundskeeper found no usable paths. Nothing was removed.' -Severity Warning
            return
        }
        $selection = @{Path=@($full | Select-Object -Unique)}
        $expected = $selection.Path.Count
    }
    $records = @(Invoke-KeeperStorageCleanup -Apply:$Apply -Force:$Force @selection)
    $records
    $places = @($records | Where-Object RecordType -eq StorageFinding).Count
    $total = $records | Where-Object RecordType -eq CleanupTotal
    if (!$records.Count -or ($Apply -and !$total)) {
        Write-Log 'Invoke-Groundskeeper returned no verified cleanup result.' -Severity Warning
    } elseif ($places -lt $expected -or $total.FailedCount -or $total.SkippedCount -or $total.DeclinedCount) {
        Write-Log "Invoke-Groundskeeper incomplete. Found $places of $expected requested, removed $($total.PlaceCount), failed $($total.FailedCount), skipped $($total.SkippedCount), declined $($total.DeclinedCount)." -Severity Warning
    } elseif ($Apply -and !$WhatIfPreference) {
        Write-Log "Invoke-Groundskeeper completed. Removed $($total.PlaceCount) places, freed $($total.SizeBytes) bytes." -Severity Success
    } else {
        Write-Log "Invoke-Groundskeeper preview completed for $places places." -Severity Success
    }
}
