function Get-KeeperHtmlTree {
    <#
    .SYNOPSIS
        Builds the report section with the collapsible folder tree.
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
        A folder that holds a cleanup place starts open, so the place is visible at once.
    .PARAMETER Node
        The tree lines from Get-KeeperMapNode, each folder before its contents.
    .PARAMETER RootBytes
        Size of the scanned folder.
    .PARAMETER GeneratedAt
        Reference time for the ages.
    .OUTPUTS
        System.String. One item for each line of HTML.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()][object[]]$Node = @(),
        [Parameter(Mandatory)][long]$RootBytes,
        [Parameter(Mandatory)][datetime]$GeneratedAt
    )

    $enc = { param($text) [System.Net.WebUtility]::HtmlEncode([string]$text) }
    $markOf = @{
        'safe to clean' = '<span class="mark safe">Safe to clean</span>'
        'investigate'   = '<span class="mark call">Investigate</span>'
    }
    $noteOf = @{ Link = ' (link, not followed)'; Boundary = ' (other filesystem, not entered)' }
    $empty = '<span></span>'

    # going backwards, a tag below a folder is known before the folder itself
    $holdsTag = [bool[]]::new($Node.Count)
    $tagAtDepth = @{}
    for ($i = $Node.Count - 1; $i -ge 0; $i--) {
        $depth = [int]$Node[$i].Depth
        $holdsTag[$i] = [bool]$Node[$i].Tag -or [bool]$tagAtDepth[$depth + 1]
        $tagAtDepth[$depth + 1] = $false
        if ($holdsTag[$i]) {
            $tagAtDepth[$depth] = $true
        }
    }

    '<section><h2>Folder tree</h2><div class="tools"><button id="expand" type="button">Expand all</button><button id="collapse" type="button">Collapse all</button></div><div id="tree">'
    $open = [System.Collections.Generic.Stack[object]]::new()
    for ($i = 0; $i -lt $Node.Count; $i++) {
        $item = $Node[$i]
        $depth = [int]$item.Depth
        while ($open.Count -gt 0 -and $open.Peek().Depth -ge $depth) {
            '</details>'
            $null = $open.Pop()
        }
        $parentBytes = if ($open.Count -gt 0) { [long]$open.Peek().Bytes } else { $RootBytes }

        $bar = $size = $files = $empty
        if ($null -ne $item.Bytes) {
            $bar = Get-KeeperHtmlBar -Part $item.Bytes -Whole $parentBytes
            $size = "<span class=""num"">$(Format-KeeperSize -DataValue $item.Bytes)</span>"
        }
        if ($null -ne $item.Files) {
            $word = if ([long]$item.Files -eq 1) { 'file' } else { 'files' }
            $files = "<span class=""num files"">$('{0:N0}' -f [long]$item.Files) $word</span>"
        }
        $age = if ([long]$item.NewestTicks -gt 0) {
            Format-KeeperAge -Timestamp ([datetime]::new([long]$item.NewestTicks, [System.DateTimeKind]::Utc).ToLocalTime()) -Now $GeneratedAt
        }
        $mark = $markOf[[string]$item.Tag]
        if (-not $mark) {
            $mark = $empty
        }
        $cells = "<span class=""name"" title=""$(& $enc $item.Path)"">$(& $enc "$($item.Name)$($noteOf[[string]$item.Kind])")</span>$bar$size$files<span class=""num age"">$age</span>$mark"

        if ($item.Kind -eq 'Folder' -and $i + 1 -lt $Node.Count -and [int]$Node[$i + 1].Depth -gt $depth) {
            $state = if ($holdsTag[$i]) { ' open' }
            "<details$state><summary class=""row"" id=""n$i"">$cells</summary>"
            $open.Push($item)
        }
        else {
            $dim = if ($item.Kind -notin 'Folder', 'File') { ' dim' }
            "<div class=""row leaf$dim"" id=""n$i"">$cells</div>"
        }
    }
    foreach ($folder in $open) {
        '</details>'
    }
    '</div></section>'
}
