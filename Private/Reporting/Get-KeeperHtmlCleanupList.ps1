function Get-KeeperHtmlCleanupList {
    <#
    .SYNOPSIS
        Builds the report sections with the cleanup places and the command they produce.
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
        Only a place that can be cleaned gets a checkbox.
    .PARAMETER Finding
        The finding records of the scan.
    .PARAMETER GeneratedAt
        Reference time for the ages.
    .PARAMETER Live
        Adds the Clean now section of the page Show-Groundskeeper serves.
    .OUTPUTS
        System.String. One item for each line of HTML.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()][object[]]$Finding = @(),
        [Parameter(Mandatory)][datetime]$GeneratedAt,
        [switch]$Live
    )

    $enc = { param($text) [System.Net.WebUtility]::HtmlEncode([string]$text) }

    '<section><h2>Cleanup list</h2>'
    '<p class="muted">Safe to clean places are rebuilt or downloaded again by the program that owns them. Investigate places are never cleaned by Groundskeeper.</p>'
    '<table><thead><tr><th><input type="checkbox" id="pickall" title="Tick every place that can be cleaned"></th><th>Group</th><th>Place</th><th>If it goes</th><th class="num">Size</th><th class="num">Files</th><th class="num">Last used</th><th>Status</th></tr></thead><tbody>'
    foreach ($item in $Finding) {
        $class = if ($item.Group -eq 'Safe to clean') { 'safe' } else { 'call' }
        $box = if ($item.CanClean) { "<input type=""checkbox"" class=""pick"" data-id=""$(& $enc $item.Id)"" data-bytes=""$([long]$item.SizeBytes)"">" }
        $cells = @(
            "<td>$box</td>"
            "<td><span class=""mark $class"">$(& $enc $item.Group)</span></td>"
            "<td><b>$(& $enc $item.Name)</b><br><span class=""muted"">$(& $enc $item.What)</span></td>"
            "<td>$(& $enc $item.IfGone)</td>"
            "<td class=""num"">$(& $enc (Format-KeeperSize -DataValue $item.SizeBytes))</td>"
            "<td class=""num"">$('{0:N0}' -f [long]$item.FileCount)</td>"
            "<td class=""num"">$(Format-KeeperAge -Timestamp $item.LastUsed -Now $GeneratedAt)</td>"
            "<td>$(& $enc $item.Status)</td>"
        )
        "<tr class=""$class"">$(-join $cells)</tr>"
    }
    if ($Finding.Count -eq 0) {
        '<tr><td colspan="8" class="muted">No place on the cleanup list holds any data.</td></tr>'
    }
    '</tbody></table></section>'

    '<section><h2>Build the command</h2>'
    '<p class="muted">Tick the places above. The page runs nothing: copy the command and run it in PowerShell.</p>'
    '<label><input type="checkbox" id="force"> Skip the questions (-Force)</label> <span id="selected" class="muted">nothing ticked</span>'
    '<pre class="command mono" id="command"></pre><button id="copy" type="button">Copy</button></section>'
    if ($Live) {
        '<section id="live"><h2>Clean now</h2>'
        '<p class="muted">Tick places in the cleanup list, press Clean ticked places, check the list the program sends back, and confirm once. Only Safe to clean places that are ready can be cleaned, and each one is checked again just before it is emptied.</p>'
        '<button id="clean" type="button">Clean ticked places</button> <button id="finish" type="button">Finish and close</button>'
        '<div id="confirm" hidden><p id="confirmText"></p><ul id="confirmList"></ul><button id="confirmYes" type="button">Yes, clean these</button> <button id="confirmNo" type="button">No, cancel</button></div>'
        '<div id="result" class="muted" role="status"></div></section>'
    }
}
