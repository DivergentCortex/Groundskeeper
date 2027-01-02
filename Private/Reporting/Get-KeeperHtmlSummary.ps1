function Get-KeeperHtmlSummary {
    <#
    .SYNOPSIS
        Builds the report section with the scanned folder and the main totals.
    .DESCRIPTION
        Renders the root path and scan totals as an HTML summary with encoded labels.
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
    .PARAMETER Model
        The record from Get-KeeperMapModel.
    .PARAMETER Total
        The StorageTotal rows from Get-KeeperStorageTotal.
    .PARAMETER GeneratedAt
        The time shown in the header.
    .OUTPUTS
        System.String. One item for each line of HTML.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Model,
        [AllowEmptyCollection()][object[]]$Total = @(),
        [Parameter(Mandatory)][datetime]$GeneratedAt
    )

    $enc = { param($text) [System.Net.WebUtility]::HtmlEncode([string]$text) }
    Write-Log "Rendering storage summary for $($Total.Count) groups" -Severity Verbose
    $scan = $Model.Scan
    $safe = @($Total | Where-Object { $_.Group -eq 'Safe to clean' })[0]
    $investigate = @($Total | Where-Object { $_.Group -eq 'Investigate' })[0]

    '<section><h1>Groundskeeper storage report</h1>'
    "<div class=""muted"">Folder <code>$(& $enc $Model.RootPath)</code>, scanned $($GeneratedAt.ToString('yyyy-MM-dd HH:mm')) in $(([double]$scan.Seconds).ToString('F1', [cultureinfo]::InvariantCulture)) s. Nothing was changed.</div>"
    if (-not $scan.Complete) {
        "<div class=""warn"">The scan ended early ($(& $enc $scan.Reason)); the sizes below cover only what was read.</div>"
    }
    '<div class="stats">'
    $stats = [ordered]@{
        'Folder size'          = Format-KeeperSize -DataValue ([long]$Model.RootBytes)
        'Folders'              = '{0:N0}' -f [long]$scan.DirectoryCount
        'Files'                = '{0:N0}' -f [long]$scan.TotalFiles
        'Safe to clean, ready' = Format-KeeperSize -DataValue ([long]$safe.ReadyBytes)
        'Investigate'          = Format-KeeperSize -DataValue ([long]$investigate.SizeBytes)
    }
    foreach ($name in $stats.Keys) {
        "<div class=""stat""><span class=""muted"">$name</span><b>$(& $enc $stats[$name])</b></div>"
    }
    '</div></section>'
}
