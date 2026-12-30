function New-KeeperFoundPlace {
    <#
    .SYNOPSIS
        Builds the record of one place found by size or name.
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
        Every place found this way is Investigate, so no command ever cleans it.
    .PARAMETER Id
        Stable id of the place.
    .PARAMETER Folder
        The folders or files the place covers.
    .PARAMETER Name
        Shown name. Without it the last two parts of the first path are used.
    .PARAMETER Kind
        Short label for the kind of place.
    .PARAMETER What
        One line on what was found.
    .PARAMETER Measured
        Bytes, Length, Files and NewestTicks, or null to use the scan sizes.
    .OUTPUTS
        One place record.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string[]]$Folder,
        [string]$Name,
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$What,
        [hashtable]$Measured
    )

    if (-not $Name) {
        $trim = [char[]]@('/', '\')
        $full = $Folder[0].TrimEnd($trim)
        $Name = [System.IO.Path]::GetFileName($full)
        $above = [System.IO.Path]::GetFileName(([string][System.IO.Path]::GetDirectoryName($full)).TrimEnd($trim))
        if ($above) {
            $Name = "$above/$Name"
        }
    }
    [pscustomobject]@{
        Id         = $Id
        Name       = $Name
        Group      = 'Investigate'
        Mode       = 'None'
        Kind       = $Kind
        What       = $What
        IfGone     = ''
        Volatility = ''
        Cleaner    = ''
        Source     = ''
        Folder     = $Folder
        Measured   = $Measured
    }
}
