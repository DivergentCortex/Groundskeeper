
function Test-KeeperOrphanOnlyFolder {
    <#
    .SYNOPSIS
        Tells whether a cache version folder holds nothing but the orphan marker Claude leaves behind.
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
        When a plugin version is uninstalled, Claude writes a small .orphaned_at file into its
        version folder and removes the rest. A folder with exactly that one entry is not an
        install: nothing in it can be loaded. A folder that cannot be listed is reported as not
        orphan-only, so it keeps its normal protections.
    .PARAMETER Path
        The version folder.
    .EXAMPLE
        Test-KeeperOrphanOnlyFolder -Path ~/.claude/plugins/cache/divergentcortex/cortex-toolbox/2026.11.19.2719

        Returns true when the folder holds only .orphaned_at.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    try {
        Write-Log "Attempting OrphanMarkerRead on '$Path'" -Severity Verbose
        $entries = @([System.IO.Directory]::GetFileSystemEntries($Path))
        return ($entries.Count -eq 1 -and [System.IO.Path]::GetFileName($entries[0]) -eq '.orphaned_at')
    }
    catch {
        Write-Log "OrphanMarkerRead failed on '$Path', so the folder keeps its normal protections: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $false
    }
}
