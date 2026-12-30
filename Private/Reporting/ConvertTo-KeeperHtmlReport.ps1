
function ConvertTo-KeeperHtmlReport {
    <#
    .SYNOPSIS
        Builds the self-contained HTML storage report from a map model, the cleanup list totals and the drives.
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
        Returns one HTML document as text: the header totals, the cleanup list with a checkbox on every
        place that is safe to clean and ready, a box that builds the Invoke-Groundskeeper command from the
        ticked places with a Copy button, a treemap of the top level, the collapsible folder tree with the
        cleanup places marked and opened, the drives, and a note for everything the scan skipped. The
        style and the script are inlined and nothing is loaded from outside, which a content security
        policy in the page enforces. Every name, path and message is HTML-encoded. The page runs no
        cleanup; the command it builds is run by the person who copies it.
    .PARAMETER Model
        The record returned by Get-KeeperMapModel for a model that succeeded.
    .PARAMETER Total
        The StorageTotal rows from Get-KeeperStorageTotal.
    .PARAMETER Drive
        The DriveSpace records from Get-KeeperDriveSpace.
    .PARAMETER Style
        The text of Assets/report.css.
    .PARAMETER Script
        The text of Assets/report.js.
    .PARAMETER GeneratedAt
        The time shown in the header; it is also the reference for the ages.
    .PARAMETER Live
        Builds the page served by Show-Groundskeeper: it adds a Clean now section whose buttons talk to
        the local server of the same address, and lets the page connect back to its own origin only.
    .EXAMPLE
        ConvertTo-KeeperHtmlReport -Model $model -Total $total -Drive $drive -Style $css -Script $js -GeneratedAt (Get-Date)

        Returns Success and the page text in Html.
    .OUTPUTS
        PSCustomObject with Success, Html, Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [pscustomobject]$Model,

        [AllowEmptyCollection()]
        [object[]]$Total = @(),

        [AllowEmptyCollection()]
        [object[]]$Drive = @(),

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Style,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Script,

        [datetime]$GeneratedAt = (Get-Date),

        [switch]$Live
    )

    $outcome = {
        param($success, $html, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Html          = $html
            Reason        = $reason
            ExceptionType = if ($exception) {
                $exception.Exception.GetType().Name 
            }
            else {
                $null 
            }
            Message       = if ($exception) {
                $exception.Exception.Message 
            }
            else {
                $reason 
            }
            ExitCode      = $code
        }
    }
    if (-not $Model.Success) {
        Write-Log "HtmlReport has no model to draw: $($Model.Reason)" -Severity Warning
        return (& $outcome $false '' 'ModelFailed' $null (Get-WindowsErrorCode -HResult 0x8007000D))
    }

    $invariant = [System.Globalization.CultureInfo]::InvariantCulture
    $enc = { param($text) [System.Net.WebUtility]::HtmlEncode([string]$text) }
    $percent = { param($part, $whole) if ($whole -gt 0) {
            [Math]::Min(100.0, [Math]::Max(0.0, 100.0 * $part / $whole)).ToString('F1', $invariant) 
        }
        else {
            '0.0' 
        } }
    $tagClass = { param($text) switch ($text) {
            'safe to clean' {
                'safe' 
            } 'investigate' {
                'call' 
            } default {
                '' 
            } 
        } }
    $markText = { param($text) switch ($text) {
            'safe' {
                'Safe to clean' 
            } 'call' {
                'Investigate' 
            } default {
                '' 
            } 
        } }
    $ageText = {
        param($ticks)
        if ([long]$ticks -gt 0) {
            Format-KeeperAge -Timestamp ([datetime]::new([long]$ticks, [System.DateTimeKind]::Utc).ToLocalTime()) -Now $GeneratedAt 
        }
        else {
            '' 
        }
    }

    try {
        Write-Log "Attempting HtmlReport build for '$($Model.RootPath)' ($(@($Model.Node).Count) tree line(s), $(@($Model.Finding).Count) cleanup place(s))" -Severity Verbose
        $scan = $Model.Scan
        $rootBytes = [long]$Model.RootBytes
        $html = [System.Text.StringBuilder]::new(65536)
        $null = $html.AppendLine('<!DOCTYPE html>')
        $null = $html.AppendLine('<html lang="en"><head><meta charset="utf-8">')
        $null = $html.AppendLine('<meta name="viewport" content="width=device-width, initial-scale=1">')
        $connectPolicy = if ($Live) {
            "; connect-src 'self'" 
        }
        else {
            '' 
        }
        if ($Live) {
            $null = $html.AppendLine('<meta name="keeper-live" content="1">') 
        }
        $null = $html.AppendLine("<meta http-equiv=""Content-Security-Policy"" content=""default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'$connectPolicy"">")
        $null = $html.AppendLine("<title>Groundskeeper report: $(& $enc $Model.RootPath)</title>")
        $null = $html.AppendLine('<style>')
        $null = $html.AppendLine(($Style -replace '</style', '<\/style'))
        $null = $html.AppendLine('</style></head><body><main>')

        $safeTotal = @($Total | Where-Object { $_.Group -eq 'Safe to clean' })[0]
        $callTotal = @($Total | Where-Object { $_.Group -eq 'Investigate' })[0]
        $safeReady = if ($safeTotal) {
            [long]$safeTotal.ReadyBytes 
        }
        else {
            [long]0 
        }
        $callBytes = if ($callTotal) {
            [long]$callTotal.SizeBytes 
        }
        else {
            [long]0 
        }
        $null = $html.AppendLine('<section><h1>Groundskeeper storage report</h1>')
        $null = $html.AppendLine("<div class=""muted"">Folder <code>$(& $enc $Model.RootPath)</code>, scanned $(& $enc $GeneratedAt.ToString('yyyy-MM-dd HH:mm')) in $(& $enc ([double]$scan.Seconds).ToString('F1', $invariant)) s. Nothing was changed.</div>")
        if (-not $scan.Complete) {
            $null = $html.AppendLine("<div class=""warn"">The scan ended early ($(& $enc $scan.Reason)); the sizes below cover only what was read.</div>")
        }
        $null = $html.AppendLine('<div class="stats">')
        foreach ($stat in @(
                @('Folder size', (Format-KeeperSize -DataValue $rootBytes)),
                @('Folders', ('{0:N0}' -f [long]$scan.DirectoryCount)),
                @('Files', ('{0:N0}' -f [long]$scan.TotalFiles)),
                @('Safe to clean, ready', (Format-KeeperSize -DataValue $safeReady)),
                @('Investigate', (Format-KeeperSize -DataValue $callBytes)))) {
            $null = $html.AppendLine("<div class=""stat""><span class=""muted"">$(& $enc $stat[0])</span><b>$(& $enc $stat[1])</b></div>")
        }
        $null = $html.AppendLine('</div></section>')

        $null = $html.AppendLine('<section><h2>Cleanup list</h2>')
        $null = $html.AppendLine('<p class="muted">Safe to clean places are rebuilt or downloaded again by the program that owns them. Investigate places are never cleaned by Groundskeeper.</p>')
        $null = $html.AppendLine('<table><thead><tr><th><input type="checkbox" id="pickall" title="Tick every place that can be cleaned"></th><th>Group</th><th>Place</th><th>If it goes</th><th class="num">Size</th><th class="num">Files</th><th class="num">Last used</th><th>Status</th></tr></thead><tbody>')
        foreach ($item in @($Model.Finding)) {
            $itemClass = if ($item.Group -eq 'Safe to clean') {
                'safe' 
            }
            else {
                'call' 
            }
            $box = if ($item.CanClean) {
                "<input type=""checkbox"" class=""pick"" data-id=""$(& $enc $item.Id)"" data-bytes=""$([long]$item.SizeBytes)"">" 
            }
            else {
                '' 
            }
            $age = if ($null -ne $item.LastUsed) {
                Format-KeeperAge -Timestamp ([datetime]$item.LastUsed) -Now $GeneratedAt 
            }
            else {
                '' 
            }
            $null = $html.AppendLine("<tr class=""$itemClass""><td>$box</td><td><span class=""mark $itemClass"">$(& $enc $item.Group)</span></td><td><b>$(& $enc $item.Name)</b><br><span class=""muted"">$(& $enc $item.What)</span></td><td>$(& $enc $item.IfGone)</td><td class=""num"">$(& $enc (Format-KeeperSize -DataValue $item.SizeBytes))</td><td class=""num"">$(& $enc ('{0:N0}' -f [long]$item.FileCount))</td><td class=""num"">$(& $enc $age)</td><td>$(& $enc $item.Status)</td></tr>")
        }
        if (@($Model.Finding).Count -eq 0) {
            $null = $html.AppendLine('<tr><td colspan="8" class="muted">No place on the cleanup list holds any data.</td></tr>')
        }
        $null = $html.AppendLine('</tbody></table></section>')

        $null = $html.AppendLine('<section><h2>Build the command</h2>')
        $null = $html.AppendLine('<p class="muted">Tick the places above. The page runs nothing: copy the command and run it in PowerShell.</p>')
        $null = $html.AppendLine('<label><input type="checkbox" id="force"> Skip the questions (-Force)</label> <span id="selected" class="muted">nothing ticked</span>')
        $null = $html.AppendLine('<pre class="command mono" id="command"></pre><button id="copy" type="button">Copy</button></section>')
        if ($Live) {
            $null = $html.AppendLine('<section id="live"><h2>Clean now</h2>')
            $null = $html.AppendLine('<p class="muted">Tick places in the cleanup list, press Clean ticked places, check the list the program sends back, and confirm once. Only Safe to clean places that are ready can be cleaned, and each one is checked again just before it is emptied.</p>')
            $null = $html.AppendLine('<button id="clean" type="button">Clean ticked places</button> <button id="finish" type="button">Finish and close</button>')
            $null = $html.AppendLine('<div id="confirm" hidden><p id="confirmText"></p><ul id="confirmList"></ul><button id="confirmYes" type="button">Yes, clean these</button> <button id="confirmNo" type="button">No, cancel</button></div>')
            $null = $html.AppendLine('<div id="result" class="muted" role="status"></div></section>')
        }

        $nodeList = @($Model.Node)
        $tileValue = [System.Collections.Generic.List[double]]::new()
        $tileNode = [System.Collections.Generic.List[int]]::new()
        for ($i = 0; $i -lt $nodeList.Count; $i++) {
            if ($nodeList[$i].Depth -eq 0 -and $null -ne $nodeList[$i].Bytes -and [long]$nodeList[$i].Bytes -gt 0) {
                $tileValue.Add([double]$nodeList[$i].Bytes)
                $tileNode.Add($i)
            }
        }
        $null = $html.AppendLine('<section><h2>Biggest places</h2><div class="treemap">')
        foreach ($tile in @(Get-KeeperTreemapLayout -Value $tileValue.ToArray() -Width 100 -Height 100)) {
            $at = $tileNode[$tile.Index]
            $node = $nodeList[$at]
            $class = ('tile ' + (& $tagClass $node.Tag)).Trim()
            $href = if ($node.Kind -in 'Folder', 'File') {
                " href=""#n$at""" 
            }
            else {
                '' 
            }
            $label = if (($tile.Width * $tile.Height / 100.0) -ge 1.5) {
                "<b>$(& $enc $node.Name)</b>$(& $enc (Format-KeeperSize -DataValue $node.Bytes))" 
            }
            else {
                '' 
            }
            $position = 'left:{0}%;top:{1}%;width:{2}%;height:{3}%' -f $tile.X.ToString('F3', $invariant), $tile.Y.ToString('F3', $invariant), $tile.Width.ToString('F3', $invariant), $tile.Height.ToString('F3', $invariant)
            $null = $html.AppendLine("<a class=""$class""$href style=""$position"" title=""$(& $enc $node.Name): $(& $enc (Format-KeeperSize -DataValue $node.Bytes))"">$label</a>")
        }
        $null = $html.AppendLine('</div><div class="legend muted"><span class="mark safe">Safe to clean</span> <span class="mark call">Investigate</span> Click a tile to open it in the tree.</div></section>')

        $carry = New-Object 'bool[]' ($nodeList.Count + 3)
        $hasTag = New-Object 'bool[]' ([Math]::Max(1, $nodeList.Count))
        for ($i = $nodeList.Count - 1; $i -ge 0; $i--) {
            $depth = [int]$nodeList[$i].Depth
            $mine = (-not [string]::IsNullOrEmpty($nodeList[$i].Tag)) -or $carry[$depth + 1]
            $hasTag[$i] = $mine
            $carry[$depth + 1] = $false
            if ($mine) {
                $carry[$depth] = $true 
            }
        }

        $null = $html.AppendLine("<section><h2>Folder tree</h2><div class=""tools""><button id=""expand"" type=""button"">Expand all</button><button id=""collapse"" type=""button"">Collapse all</button></div><div id=""tree"">")
        $open = [System.Collections.Generic.List[int]]::new()
        $openBytes = [System.Collections.Generic.List[long]]::new()
        for ($i = 0; $i -lt $nodeList.Count; $i++) {
            $node = $nodeList[$i]
            $depth = [int]$node.Depth
            while ($open.Count -gt 0 -and $open[$open.Count - 1] -ge $depth) {
                $null = $html.AppendLine('</details>')
                $open.RemoveAt($open.Count - 1)
                $openBytes.RemoveAt($openBytes.Count - 1)
            }
            $parentBytes = if ($openBytes.Count -gt 0) {
                $openBytes[$openBytes.Count - 1] 
            }
            else {
                $rootBytes 
            }
            $tag = & $tagClass $node.Tag
            $name = switch ($node.Kind) {
                'Link' {
                    "$($node.Name) (link, not followed)" 
                }
                'Boundary' {
                    "$($node.Name) (other filesystem, not entered)" 
                }
                default {
                    $node.Name 
                }
            }
            $barCell = if ($null -ne $node.Bytes) {
                "<span class=""bar""><i style=""width:$(& $percent ([long]$node.Bytes) $parentBytes)%""></i></span>" 
            }
            else {
                '<span></span>' 
            }
            $sizeCell = if ($null -ne $node.Bytes) {
                "<span class=""num"">$(& $enc (Format-KeeperSize -DataValue $node.Bytes))</span>" 
            }
            else {
                '<span></span>' 
            }
            $filesCell = if ($null -ne $node.Files) {
                "<span class=""num files"">$(& $enc ('{0:N0}' -f [long]$node.Files)) $(if ([long]$node.Files -eq 1) { 'file' } else { 'files' })</span>" 
            }
            else {
                '<span></span>' 
            }
            $ageCell = "<span class=""num age"">$(& $enc (& $ageText $node.NewestTicks))</span>"
            $markCell = if ($tag) {
                "<span class=""mark $tag"">$(& $markText $tag)</span>" 
            }
            else {
                '<span></span>' 
            }
            $cells = "<span class=""name"" title=""$(& $enc $node.Path)"">$(& $enc $name)</span>$barCell$sizeCell$filesCell$ageCell$markCell"
            $hasChild = ($node.Kind -eq 'Folder') -and ($i + 1 -lt $nodeList.Count) -and ([int]$nodeList[$i + 1].Depth -gt $depth)
            if ($hasChild) {
                $openAttribute = if ($hasTag[$i]) {
                    ' open' 
                }
                else {
                    '' 
                }
                $null = $html.AppendLine("<details$openAttribute><summary class=""row"" id=""n$i"">$cells</summary>")
                $open.Add($depth)
                $openBytes.Add([long]$node.Bytes)
            }
            else {
                $dim = if ($node.Kind -in 'Folder', 'File') {
                    '' 
                }
                else {
                    ' dim' 
                }
                $null = $html.AppendLine("<div class=""row leaf$dim"" id=""n$i"">$cells</div>")
            }
        }
        while ($open.Count -gt 0) {
            $null = $html.AppendLine('</details>')
            $open.RemoveAt($open.Count - 1)
        }
        $null = $html.AppendLine('</div></section>')

        $null = $html.AppendLine('<section><h2>Drives</h2><table><thead><tr><th>Drive</th><th>Format</th><th class="num">Size</th><th class="num">Used</th><th class="num">Free</th><th>Used</th></tr></thead><tbody>')
        foreach ($space in @($Drive)) {
            $null = $html.AppendLine("<tr><td>$(& $enc $space.Mount)</td><td>$(& $enc $space.Format)</td><td class=""num"">$(& $enc (Format-KeeperSize -DataValue $space.TotalBytes))</td><td class=""num"">$(& $enc (Format-KeeperSize -DataValue $space.UsedBytes))</td><td class=""num"">$(& $enc (Format-KeeperSize -DataValue $space.FreeBytes))</td><td><span class=""bar used""><i style=""width:$(& $percent ([long]$space.UsedBytes) ([long]$space.TotalBytes))%""></i></span></td></tr>")
        }
        if (@($Drive).Count -eq 0) {
            $null = $html.AppendLine('<tr><td colspan="6" class="muted">No drive could be read.</td></tr>') 
        }
        $null = $html.AppendLine('</tbody></table></section>')

        $null = $html.AppendLine('<section><h2>What the scan skipped</h2><ul class="skipped">')
        $null = $html.AppendLine("<li>$([long]$scan.LinkCount) link(s) were counted and not followed.</li>")
        $null = $html.AppendLine("<li>$([long]$scan.BoundaryCount) folder(s) on another filesystem were not entered.</li>")
        $null = $html.AppendLine("<li>$([long]$scan.UnreadableCount) place(s) could not be read.</li>")
        $null = $html.AppendLine("<li>$([long]$scan.WorkerFailureCount) scan worker(s) failed.</li>")
        foreach ($skipped in @($scan.Unreadable | Select-Object -First 20)) {
            $null = $html.AppendLine("<li class=""muted""><code>$(& $enc $skipped.Path)</code> ($(& $enc $skipped.ExceptionType))</li>")
        }
        $null = $html.AppendLine('</ul></section>')

        $null = $html.AppendLine('</main><script>')
        $null = $html.AppendLine(($Script -replace '</script', '<\/script'))
        $null = $html.AppendLine('</script></body></html>')
        $page = $html.ToString()
    }
    catch {
        Write-Log "HtmlReport build failed for '$($Model.RootPath)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false '' 'HtmlBuildFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    Write-Log "HtmlReport built $($page.Length) character(s) for '$($Model.RootPath)'" -Severity Verbose
    return (& $outcome $true $page '' $null 0)
}
