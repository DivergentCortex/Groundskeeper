function Get-KeeperHtmlBar {
    <#
    .SYNOPSIS
        Builds the bar that shows how much of a whole one part takes.
    .DESCRIPTION
        Renders the fraction as an invariant CSS width so the bar works in every locale.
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
    .PARAMETER Part
        Bytes of the part.
    .PARAMETER Whole
        Bytes of the whole. Zero draws an empty bar.
    .PARAMETER Class
        CSS class of the bar.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][long]$Part,
        [Parameter(Mandatory)][long]$Whole,
        [string]$Class = 'bar'
    )

    Write-Log "Rendering '$Class' bar for $Part of $Whole" -Severity Verbose
    $percent = if ($Whole -gt 0) { [math]::Min(100.0, [math]::Max(0.0, 100.0 * $Part / $Whole)) } else { 0.0 }
    # css needs a point even where the system writes a comma
    "<span class=""$Class""><i style=""width:$($percent.ToString('F1', [cultureinfo]::InvariantCulture))%""></i></span>"
}
