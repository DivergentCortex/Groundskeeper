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

    $result = [pscustomobject]@{ Success = $false; Html = ''; Reason = ''; ExceptionType = $null; Message = ''; ExitCode = 0 }
    if (-not $Model.Success) {
        $result.Reason = $result.Message = 'ModelFailed'
        $result.ExitCode = Get-WindowsErrorCode -HResult 0x8007000D
        Write-Log "HtmlReport has no model to draw: $($Model.Reason)" -Severity Warning
        return $result
    }

    $nodes = @($Model.Node)
    $findings = @($Model.Finding)
    try {
        Write-Log "Attempting HtmlReport build for '$($Model.RootPath)' ($($nodes.Count) tree line(s), $($findings.Count) cleanup place(s))" -Severity Verbose
        $body = @(
            Get-KeeperHtmlSummary -Model $Model -Total $Total -GeneratedAt $GeneratedAt
            Get-KeeperHtmlCleanupList -Finding $findings -GeneratedAt $GeneratedAt -Live:$Live
            Get-KeeperHtmlTreemap -Node $nodes
            Get-KeeperHtmlTree -Node $nodes -RootBytes $Model.RootBytes -GeneratedAt $GeneratedAt
            Get-KeeperHtmlScanDetail -Scan $Model.Scan -Drive $Drive
        )
        Write-Log "HtmlReport built $($body.Count) line(s) for '$($Model.RootPath)'" -Severity Verbose
    }
    catch {
        $result.Reason = 'HtmlBuildFailed'
        $result.ExceptionType = $_.Exception.GetType().Name
        $result.Message = $_.Exception.Message
        $result.ExitCode = Get-WindowsErrorCode -Exception $_
        Write-Log "HtmlReport build failed for '$($Model.RootPath)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return $result
    }

    $connect = if ($Live) { "; connect-src 'self'" }
    $page = @(
        '<!DOCTYPE html>'
        '<html lang="en"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        if ($Live) { '<meta name="keeper-live" content="1">' }
        "<meta http-equiv=""Content-Security-Policy"" content=""default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'$connect"">"
        "<title>Groundskeeper report: $([System.Net.WebUtility]::HtmlEncode($Model.RootPath))</title>"
        '<style>'
        $Style -replace '</style', '<\/style'
        '</style></head><body><main>'
        $body
        '</main><script>'
        $Script -replace '</script', '<\/script'
        '</script></body></html>'
    )
    $result.Success = $true
    $result.Html = ($page -join [Environment]::NewLine) + [Environment]::NewLine
    return $result
}
