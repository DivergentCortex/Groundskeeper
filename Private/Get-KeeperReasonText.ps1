
function Get-KeeperReasonText {
    <#
    .SYNOPSIS
        Turns an internal reason code into a plain sentence for the health report.
    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    .DESCRIPTION
        Plugin inventories report why a version is known or unknown as a short code. The health
        report shows people, so each known code is replaced by a sentence. Text that is not a
        known code, including text that is already a sentence, is returned unchanged, and an
        empty value stays empty.
    .PARAMETER Code
        A reason code or a finished sentence.
    .EXAMPLE
        Get-KeeperReasonText -Code 'UnversionedCopy'

        Returns the sentence that says the installed copy has no version in its manifest.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Code
    )

    if ([string]::IsNullOrWhiteSpace($Code)) { return $Code }
    switch ($Code) {
        'MarketplaceRootUnavailable' { return 'the marketplace folder could not be found, so the available version is unknown' }
        'RegisteredCatalogUnavailable' { return 'the marketplace has no catalog file, so the available version is unknown' }
        'RegisteredCatalogInvalid' { return 'the marketplace catalog could not be read or does not match the marketplace name' }
        'AmbiguousCatalogEntry' { return 'the marketplace catalog lists this plugin more than once' }
        'NotListedInRegisteredMarketplace' { return 'the registered marketplace does not list this plugin' }
        'SourceNotLocallyResolved' { return 'the catalog source is not a folder inside the marketplace, so its version cannot be read' }
        'SourceOutsideRegisteredRoot' { return 'the catalog source points outside the marketplace folder, so it was not read' }
        'SourcePathInvalid' { return 'the catalog source path is not valid' }
        'SourceManifestUnreadable' { return 'the source plugin manifest could not be read' }
        'SourceManifestInvalid' { return 'the source plugin manifest is not valid' }
        'RegisteredSourceManifest' { return 'available version read from the marketplace source manifest' }
        'RegisteredCatalogEntry' { return 'available version read from the marketplace catalog entry' }
        'RegisteredSourceVersionUnavailable' { return 'the marketplace source has no version' }
        'StagedCopyBehindSource' { return 'the staged copy a fresh install delivers is older than its source' }
        'ManifestInvalid' { return 'the installed plugin manifest could not be read' }
        'UnversionedCopy' { return 'the installed copy has no version in its manifest while the marketplace source has one' }
        'ContentMatchesSource' { return 'the installed copy has no version, and its content is identical to the marketplace source, so it is current' }
        'ContentDiffersFromSource' { return 'the installed copy has no version, and its content differs from the marketplace source' }
        'NoComparableContent' { return 'the installed copy has no version and the marketplace source has no skills, agents, commands or hooks to compare' }
        'InstalledOlderThanSource' { return 'the installed copy is older than the marketplace source' }
        'NoRegisteredMarketplace' { return 'no registered marketplace lists this plugin' }
        'ShipsWithAntigravity' { return 'ships inside Antigravity and has no version of its own' }
        'NotListedByAntigravity' { return 'folder is not listed by the Antigravity loader, so it is not loaded' }
        'NoRootPluginJson' { return 'folder has no plugin.json at its root, so Antigravity does not load it' }
        'GeminiInventoryUnavailable' { return 'the Antigravity plugin list could not be read' }
        'AntigravityCliMissing' { return 'the Antigravity command (agy) was not found' }
        'AntigravityPluginListFailed' { return 'the Antigravity plugin list command failed' }
        'AntigravityPluginListInvalid' { return 'the Antigravity plugin list returned output that could not be read' }
        'MarketplacesInventoryUnavailable' { return 'the provider marketplace list could not be read' }
        'InstalledInventoryUnavailable' { return 'the provider installed plugin list could not be read' }
        'InventoryUnavailable' { return 'the provider plugin inventory could not be read' }
        'ProviderExecutableMissing' { return 'the provider command was not found' }
        'ProviderHasNoCatalog' { return 'this provider keeps no marketplace catalog, so no available version is known' }
        'ProviderNotEnabled' { return 'the provider is not enabled in the configuration' }
        default { return $Code }
    }
}
