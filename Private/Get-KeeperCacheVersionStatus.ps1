function Get-KeeperCacheVersionStatus {
    <#
    .SYNOPSIS
        Turns one cache version row into a status and a reason a person can act on.
    .DESCRIPTION
        A removal candidate is Removal candidate. A kept version that is the installed one is
        Current. Any other kept version is Protected. The reason names each protector in words,
        including the seat agent id and process id when a running process holds the version.
    .PARAMETER Row
        A row from Get-KeeperCacheVersionPlan with Decision, Reasons and Holders.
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

    if ($Row.Decision -eq 'Remove') {
        return [pscustomobject]@{
            Status = 'Removal candidate'
            Reason = 'stale version: not installed, not in use by a running seat and not among the newest versions the rule keeps'
        }
    }

    $holders = @($Row.Holders)
    $holderText = if ($holders.Count -gt 0) { $holders -join ', ' } else { 'a running process' }
    $phrases = foreach ($code in @($Row.Reasons)) {
        switch ($code) {
            'Installed' { 'current installed version' }
            'Newest' { 'one of the newest versions the rule keeps' }
            'InUse' { "in use by $holderText" }
            'InUseByStart' { "loaded at start by $holderText" }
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
    $status = if (@($Row.Reasons) -contains 'Installed') { 'Current' } else { 'Protected' }
    return [pscustomobject]@{ Status = $status; Reason = (@($phrases) -join '; ') }
}
