#Requires -Version 5.1
<#
.SYNOPSIS
    Module manifest for Groundskeeper, a storage finder and cleaner.

.NOTES
    =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
   
    =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    -  Author:        Curtis Leggett                                  -
    =  Copyright:     2026 Divergent Cortex                           =
    -  Organization:  Divergent Cortex                                -
    =  Version:       See docs/CHANGELOG.md                           =
    =-=-                       =-=-=-=-=-=-=-=                     -=-=
    -  it is not water they seek, but the truth beneath the trees     -
    =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

    .DESCRIPTION
        Declares the exported command surface and module metadata. Loading logic
        lives in Groundskeeper.psm1.
#>

@{
    RootModule        = 'Groundskeeper.psm1'
    ModuleVersion     = '2026.12.23.095'
    GUID              = 'f2088fcb-8e06-4816-83fc-fbc0cc92d5ca'
    Author            = 'Curtis Leggett'
    CompanyName       = 'Divergent Cortex'
    Copyright         = '(c) 2026 Curt Leggett. Licensed under the MIT License.'
    Description       = 'Groundskeeper - finds where a machine''s storage went, flags the folders worth investigating and cleans only places that are known to rebuild themselves. Preview by default. Linux and Windows.'
    PowerShellVersion = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FunctionsToExport = @(
        'Get-Groundskeeper',
        'Get-GroundskeeperDriveHealth',
        'Invoke-Groundskeeper',
        'Show-Groundskeeper'
    )
    FormatsToProcess = @('Groundskeeper.Format.ps1xml')
    AliasesToExport   = @()
    CmdletsToExport   = @()
    VariablesToExport = @('SyncHash')
    PrivateData = @{
        PSData = @{
            Tags = @('storage','disk-space','cleanup','cache','powershell','cross-platform')
            ProjectUri = 'https://github.com/DivergentCortex/Groundskeeper'
        }
    }
}
