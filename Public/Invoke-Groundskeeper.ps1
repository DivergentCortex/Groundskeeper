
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
        With nothing after it, Invoke-Groundskeeper shows the same list as Get-Groundskeeper
        and removes nothing. Add -Apply and every place in the Safe to clean group that is
        ready is emptied, asking about each one first. Add -Force as well, or pass
        -Confirm:$false, and it does not ask. Places in the Investigate group are never touched,
        a place a running program has open is skipped and named, and every place is checked
        again right before its delete. Only the contents of known cleanup folders are removed;
        the folders stay, links are removed without being followed, and models and downloads
        are never in the Safe to clean group. Every removal is logged.
    .PARAMETER Apply
        Changes things. Without it only a preview is shown.
    .PARAMETER Force
        With -Apply, skips the questions only. Without -Apply it changes nothing. A place in
        use is still skipped and named, and nothing outside the known cleanup folders is touched.
    .PARAMETER CatalogPath
        The storage catalog for the storage cleanup.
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
        Invoke-Groundskeeper -Apply -Force

        Cleans the Safe to clean places without asking.
    .OUTPUTS
        Rows with the Groundskeeper.StorageRow type name (places, totals, drives).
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
