
function Get-KeeperCacheVersionStatus {
    <#
    .SYNOPSIS
        Turns one cache version row into a status and a reason a person can act on.
    .DESCRIPTION
        A removal candidate is Removal candidate. A kept version that is the installed one is
        Current. Any other kept version is Protected. The reason names each protector in words.
        A running process that holds a file under the version is named as in use. A seat that
        only started near the version is named as one that may have it in use, because its start
        time is the only evidence and no load was observed. A folder that holds only Claude's
        orphan marker is said to be that, and a retired plugin is said to be retired.
    .PARAMETER Row
        A row from Get-KeeperCacheVersionPlan with Decision, Reasons and Holders, and optionally
        OrphanOnly and Retired.
    .EXAMPLE
        Get-KeeperCacheVersionStatus -Row $row

        Returns Status and Reason for the row.
    .OUTPUTS
        PSCustomObject with Status and Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Row
    )

    $isOrphan = $null -ne $Row.PSObject.Properties['OrphanOnly'] -and [bool]$Row.OrphanOnly
    $isRetired = $null -ne $Row.PSObject.Properties['Retired'] -and [bool]$Row.Retired

    if ($Row.Decision -eq 'Remove') {
        $reason = 'stale version: not installed, not in use by a running seat and not among the newest versions the rule keeps'
        if ($isOrphan) { $reason = 'Claude marked this version orphaned (uninstalled) and only its .orphaned_at marker remains, so it is not a real install' }
        elseif ($isRetired) { $reason = 'retired plugin: no longer published, not installed and not held by a running seat' }
        return [pscustomobject]@{ Status = 'Removal candidate'; Reason = $reason }
    }

    $holders = @($Row.Holders)
    $holderText = if ($holders.Count -gt 0) { $holders -join ', ' } else { 'a running process' }
    $phrases = foreach ($code in @($Row.Reasons)) {
        switch ($code) {
            'Installed' { 'current installed version' }
            'Newest' { 'one of the newest versions the rule keeps' }
            'InUse' { "in use by $holderText" }
            'InUseByStart' { "may be in use: $holderText started while this version was the newest or the one before it, so it could have loaded it" }
            'Symlink' { 'symlink, never followed or removed' }
            'ParentSymlink' { 'under a linked folder, never removed' }
            'UnrankableVersion' { 'version name has no dotted-number order' }
            'ProcessScanFailed' { 'process scan failed, so nothing is proved unused' }
            'InstalledManifestUnreadable' { 'installed manifest unreadable, so nothing is proved unused' }
            'SeatStartUnknown' { 'a running seat has no known start time' }
            'BirthTimeUnknown' { 'a version folder has no known creation time' }
            'Unmeasured' { 'size could not be measured' }
            'RecentlyWritten' { 'written inside the quiet window' }
            default { [string]$code }
        }
    }
    $text = @($phrases) -join '; '
    if ($isOrphan) { $text = 'orphaned marker folder, not a real install; ' + $text }
    if ($isRetired) { $text = 'retired plugin, kept only because: ' + $text }
    $status = if (@($Row.Reasons) -contains 'Installed') { 'Current' } else { 'Protected' }
    return [pscustomobject]@{ Status = $status; Reason = $text }
}
