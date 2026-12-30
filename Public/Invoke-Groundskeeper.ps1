
function Invoke-Groundskeeper {
    <#
    .SYNOPSIS
        Shows what can be cleaned and, with -Apply, cleans what is judged safe.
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
        -Confirm:$false, and it does not ask. Places in the Investigate group are never touched,
        a place a running program has open is skipped and named, and every place is checked
        again right before its delete. Only the contents of known cleanup folders are removed;
        the folders stay, links are removed without being followed, and models and downloads
        are never in the Safe to clean group. Every removal is logged.
    .PARAMETER Apply
        Delete the contents of ready cleanup locations after confirmation.
        Use -Apply -WhatIf to see proposed deletions. Deleted contents cannot be
        restored by this command. A later application run may download data again.
    .PARAMETER Force
        With -Apply, skips the questions only. Without -Apply it changes nothing. A place in
        use is still skipped and named, and nothing outside the known cleanup folders is touched.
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
    .OUTPUTS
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
    [CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
    [OutputType([pscustomobject])]
    param(
        [switch]$Apply,
        [switch]$Force,
        [string]$CatalogPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),
        [string[]]$ItemId=@()
    )

    Write-Log "Starting Invoke-Groundskeeper (apply=$([bool]$Apply), force=$([bool]$Force), catalog='$CatalogPath')" -Severity Info
    if ($Force -and $Apply -and -not $PSBoundParameters.ContainsKey('Confirm')) { $ConfirmPreference = 'None' }
    Invoke-KeeperStorageCleanup -Apply:$Apply -Force:$Force -CatalogPath $CatalogPath -ItemId $ItemId
}
