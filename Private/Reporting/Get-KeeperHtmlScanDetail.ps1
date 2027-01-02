function Get-KeeperHtmlScanDetail {
    <#
    .SYNOPSIS
        Builds the report sections with the drives and what the scan skipped.
    .DESCRIPTION
        Lists drive space and scan exclusions separately so skipped paths remain visible.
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
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan.
    .PARAMETER Drive
        The DriveSpace records from Get-KeeperDriveSpace.
    .OUTPUTS
        System.String. One item for each line of HTML.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Scan,
        [AllowEmptyCollection()][object[]]$Drive = @()
    )

    $enc = { param($text) [System.Net.WebUtility]::HtmlEncode([string]$text) }
    Write-Log "Rendering scan detail for $($Drive.Count) drives" -Severity Verbose
    $namedLimit = 20

    '<section><h2>Drives</h2><table><thead><tr><th>Drive</th><th>Format</th><th class="num">Size</th><th class="num">Used</th><th class="num">Free</th><th>Used</th></tr></thead><tbody>'
    foreach ($space in $Drive) {
        $sizes = foreach ($bytes in $space.TotalBytes, $space.UsedBytes, $space.FreeBytes) {
            "<td class=""num"">$(Format-KeeperSize -DataValue $bytes)</td>"
        }
        "<tr><td>$(& $enc $space.Mount)</td><td>$(& $enc $space.Format)</td>$(-join $sizes)<td>$(Get-KeeperHtmlBar -Part $space.UsedBytes -Whole $space.TotalBytes -Class 'bar used')</td></tr>"
    }
    if ($Drive.Count -eq 0) {
        '<tr><td colspan="6" class="muted">No drive could be read.</td></tr>'
    }
    '</tbody></table></section>'

    '<section><h2>What the scan skipped</h2><ul class="skipped">'
    "<li>$([long]$Scan.LinkCount) link(s) were counted and not followed.</li>"
    "<li>$([long]$Scan.BoundaryCount) folder(s) on another filesystem were not entered.</li>"
    "<li>$([long]$Scan.UnreadableCount) place(s) could not be read.</li>"
    "<li>$([long]$Scan.WorkerFailureCount) scan worker(s) failed.</li>"
    foreach ($skipped in @($Scan.Unreadable | Select-Object -First $namedLimit)) {
        "<li class=""muted""><code>$(& $enc $skipped.Path)</code> ($(& $enc $skipped.ExceptionType))</li>"
    }
    '</ul></section>'
}
