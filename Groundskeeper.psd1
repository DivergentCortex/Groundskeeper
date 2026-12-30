#Requires -Version 5.1
<#
.SYNOPSIS
    Module manifest for Groundskeeper, a storage finder and cleaner.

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
        'Show-Groundskeeper',
        'Test-GroundskeeperDrive'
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
