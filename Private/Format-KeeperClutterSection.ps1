
function Format-KeeperClutterSection {
    <#
    .SYNOPSIS
        Orders the clutter rows of a health report and adds the closing total row.
    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    .DESCRIPTION
        Rows whose assessment failed come first so a failure is never buried. The measured rows
        follow, largest first. The last row, Clutter total, holds the bytes that removing every
        measured row would free and says once that clutter is only reported, never removed
        automatically. Sizes stay raw bytes in the records. With no measured row the total is
        zero and says nothing stale was found.
    .PARAMETER Row
        Clutter health rows from New-KeeperHealthRow.
    .EXAMPLE
        Format-KeeperClutterSection -Row $clutterRows

        Returns the rows in report order followed by the total row.
    .OUTPUTS
        PSCustomObject typed Groundskeeper.HealthReportRow.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]]$Row = @()
    )

    $failed = @($Row | Where-Object { $_.Status -eq 'Assessment failed' })
    $measured = @($Row | Where-Object { $_.Status -ne 'Assessment failed' } | Sort-Object -Property @{ Expression = { [long]$_.SizeBytes }; Descending = $true })
    $totalBytes = [long]0
    $unmeasured = 0
    foreach ($item in $measured) {
        if ($null -eq $item.SizeBytes) { $unmeasured++ } else { $totalBytes += [long]$item.SizeBytes }
    }
    $reason = if ($measured.Count -eq 0) { 'nothing stale was found in the clutter folders' }
    else { 'what removing all of the rows above would free; clutter is only reported, nothing is removed automatically' }
    if ($unmeasured -gt 0) { $reason += "; $unmeasured row(s) could not be sized and are not counted" }

    $failed
    $measured
    New-KeeperHealthRow -Section 'Clutter health' -Status 'Report only' -Metric 'Clutter total' -Value $measured.Count -Unit 'folders' -SizeBytes $totalBytes -Reason $reason
}
