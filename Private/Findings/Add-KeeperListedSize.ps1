function Add-KeeperListedSize {
    <#
    .SYNOPSIS
        Marks bytes as already listed in a folder and in every folder above it.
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
        This is what keeps a byte from being counted in two places.
    .PARAMETER Map
        The map from Get-KeeperFoundFolderMap.
    .PARAMETER Index
        First folder to mark. A negative index marks nothing.
    .PARAMETER Bytes
        Bytes to add.
    .PARAMETER Files
        Files to add.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Map,
        [Parameter(Mandatory)][int]$Index,
        [Parameter(Mandatory)][long]$Bytes,
        [Parameter(Mandatory)][long]$Files
    )

    $at = $Index
    while ($at -ge 0) {
        $Map.ListedBytes[$at] += $Bytes
        $Map.ListedFiles[$at] += $Files
        $at = $Map.Parent[$at]
    }
}
