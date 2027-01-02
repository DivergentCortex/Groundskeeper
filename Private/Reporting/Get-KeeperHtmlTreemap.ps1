function Get-KeeperHtmlTreemap {
    <#
    .SYNOPSIS
        Builds the report section that draws the biggest places as tiles.
    .DESCRIPTION
        Links each treemap tile to the matching tree entry and identifies its cleanup category.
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
    .PARAMETER Node
        The tree lines from Get-KeeperMapNode. Only the top level is drawn.
    .OUTPUTS
        System.String. One item for each line of HTML.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()][object[]]$Node = @())

    $enc = { param($text) [System.Net.WebUtility]::HtmlEncode([string]$text) }
    $classOf = @{ 'safe to clean' = ' safe'; 'investigate' = ' call' }
    Write-Log "Selecting treemap tiles from $($Node.Count) nodes" -Severity Verbose
    $smallestLabel = 1.5

    $value = [System.Collections.Generic.List[double]]::new()
    $nodeIndex = [System.Collections.Generic.List[int]]::new()
    for ($i = 0; $i -lt $Node.Count; $i++) {
        if ($Node[$i].Depth -eq 0 -and [long]$Node[$i].Bytes -gt 0) {
            $value.Add([double]$Node[$i].Bytes)
            $nodeIndex.Add($i)
        }
    }

    '<section><h2>Biggest places</h2><div class="treemap">'
    foreach ($tile in @(Get-KeeperTreemapLayout -Value $value.ToArray() -Width 100 -Height 100)) {
        $at = $nodeIndex[$tile.Index]
        $item = $Node[$at]
        $name = & $enc $item.Name
        $size = Format-KeeperSize -DataValue $item.Bytes
        $href = if ($item.Kind -in 'Folder', 'File') { " href=""#n$at""" }
        # width and height are percentages, so this is the tile's percent of the whole map
        $label = if (($tile.Width * $tile.Height / 100.0) -ge $smallestLabel) { "<b>$name</b>$size" }
        $position = [string]::Format([cultureinfo]::InvariantCulture, 'left:{0:F3}%;top:{1:F3}%;width:{2:F3}%;height:{3:F3}%', $tile.X, $tile.Y, $tile.Width, $tile.Height)
        "<a class=""tile$($classOf[[string]$item.Tag])""$href style=""$position"" title=""${name}: $size"">$label</a>"
    }
    '</div><div class="legend muted"><span class="mark safe">Safe to clean</span> <span class="mark call">Investigate</span> Click a tile to open it in the tree.</div></section>'
}
