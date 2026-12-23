# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
# -  Module: DivergentCortex.Invoke-Runspaces                       -
# =                                                                 =
# -  Created on:    04/23/2024                                      -
# =  Author:        Curtis Leggett                                  =
# -  Copyright:     2026 Divergent Cortex                           -
# =  Organization:  Divergent Cortex                                =
# -  Version:       2026.12.20.2237                                 -
# =-=-                       =-=-=-=-=-=-=-=                     -=-=
# -       Order is an illusion.                                     -
# =                It began with the assumption,                    =
# -                        that everything must take its turn.      -
# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
@{
    RootModule           = 'DivergentCortex.Witness.psm1'
    ModuleVersion        = '2026.11.30.067'
    GUID                 = 'b4e2f1c3-8d47-4a9e-b5f0-3c6a1e2d8b9f'
    Author               = 'Curtis Leggett'
    CompanyName          = 'Divergent Cortex'
    Copyright            = '(c) 2026 Divergent Cortex. All rights reserved.'
    Description          = 'The logging backbone of an entire PowerShell fleet - a hardened, cross-platform, CMTrace-compatible logging module for Windows PowerShell 5.1 and PowerShell 7.'

    PowerShellVersion    = '5.1'

    CompatiblePSEditions = @('Desktop', 'Core')

    # explicit names and never a wildcard
    FunctionsToExport    = @(
        'Write-Log'
        'Initialize-Log'
        'Finalize-Log'
    )

    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags         = @('Logging', 'CMTrace', 'Cross-Platform', 'Structured-Logging', 'PowerShell', 'DivergentCortex', 'Witness')
            ProjectUri   = 'https://github.com/DivergentCortex/Witness'
            LicenseUri   = 'https://github.com/DivergentCortex/Witness/blob/main/LICENSE'
            ReleaseNotes = 'See docs/CHANGELOG.md in the repository.'
        }
    }
}
