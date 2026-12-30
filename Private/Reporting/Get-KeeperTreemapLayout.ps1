
function Get-KeeperTreemapLayout {
    <#
    .SYNOPSIS
        Lays values out as a squarified treemap and returns one rectangle per positive value.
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
        Bruls, Huizing and van Wijk squarified layout. Values are placed largest first in rows along
        the shorter side of the space left, and a row grows while adding the next value keeps the
        worst tile at least as square. The rectangles fill the width and height exactly, so each
        tile's area is its value's share of the total. A value of zero or less gets no rectangle.
    .PARAMETER Value
        The sizes to lay out, in any order.
    .PARAMETER Width
        The width of the space; 100 gives percentages.
    .PARAMETER Height
        The height of the space; 100 gives percentages.
    .EXAMPLE
        Get-KeeperTreemapLayout -Value 6, 6, 4, 3, 2, 2, 1 -Width 600 -Height 400

        Returns seven rectangles, each with the index of its value, X, Y, Width and Height.
    .OUTPUTS
        PSCustomObject with Index (the position of the value in the input), X, Y, Width, Height.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [double[]]$Value,

        [ValidateRange(0.000001, 1000000000)]
        [double]$Width = 100,

        [ValidateRange(0.000001, 1000000000)]
        [double]$Height = 100
    )

    $order = @(0..($Value.Count - 1) | Where-Object { $Value[$_] -gt 0 } | Sort-Object -Property @{ Expression = { $Value[$_] }; Descending = $true }, @{ Expression = { $_ } })
    if ($order.Count -eq 0) {
        return 
    }
    $sum = 0.0
    foreach ($at in $order) {
        $sum += $Value[$at] 
    }
    $scale = ($Width * $Height) / $sum

    $worst = {
        param($areaList, $side)
        $rowSum = 0.0
        $high = 0.0
        $low = [double]::MaxValue
        foreach ($area in $areaList) {
            $rowSum += $area
            if ($area -gt $high) {
                $high = $area 
            }
            if ($area -lt $low) {
                $low = $area 
            }
        }
        $squared = $side * $side
        $rowSquared = $rowSum * $rowSum
        [Math]::Max(($squared * $high / $rowSquared), ($rowSquared / ($squared * $low)))
    }

    $left = 0.0
    $top = 0.0
    $freeWidth = $Width
    $freeHeight = $Height
    $rowIndex = [System.Collections.Generic.List[int]]::new()
    $rowArea = [System.Collections.Generic.List[double]]::new()

    $placeRow = {
        $rowTotal = 0.0
        foreach ($area in $rowArea) {
            $rowTotal += $area 
        }
        if ($freeWidth -ge $freeHeight) {
            $columnWidth = $rowTotal / $freeHeight
            $offset = $top
            for ($k = 0; $k -lt $rowIndex.Count; $k++) {
                $tileHeight = $rowArea[$k] / $columnWidth
                [pscustomobject]@{ Index = $rowIndex[$k]; X = $left; Y = $offset; Width = $columnWidth; Height = $tileHeight }
                $offset += $tileHeight
            }
            Set-Variable -Name left -Value ($left + $columnWidth) -Scope 1
            Set-Variable -Name freeWidth -Value ($freeWidth - $columnWidth) -Scope 1
        }
        else {
            $rowHeight = $rowTotal / $freeWidth
            $offset = $left
            for ($k = 0; $k -lt $rowIndex.Count; $k++) {
                $tileWidth = $rowArea[$k] / $rowHeight
                [pscustomobject]@{ Index = $rowIndex[$k]; X = $offset; Y = $top; Width = $tileWidth; Height = $rowHeight }
                $offset += $tileWidth
            }
            Set-Variable -Name top -Value ($top + $rowHeight) -Scope 1
            Set-Variable -Name freeHeight -Value ($freeHeight - $rowHeight) -Scope 1
        }
        $rowIndex.Clear()
        $rowArea.Clear()
    }

    foreach ($at in $order) {
        $area = $Value[$at] * $scale
        $side = [Math]::Min($freeWidth, $freeHeight)
        if ($rowArea.Count -gt 0) {
            $before = & $worst $rowArea $side
            $candidate = [System.Collections.Generic.List[double]]::new($rowArea)
            $candidate.Add($area)
            $after = & $worst $candidate $side
            if ($after -gt $before) {
                & $placeRow 
            }
        }
        $rowIndex.Add($at)
        $rowArea.Add($area)
    }
    if ($rowArea.Count -gt 0) {
        & $placeRow 
    }
}
