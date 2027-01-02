
function Get-KeeperHtmlPage {
    <#
    .SYNOPSIS
        Scans a folder and returns the HTML storage report as text, without writing a file.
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
        Runs Get-KeeperMapModel once, reads the group totals and the drives, loads the style and script
        assets from the module and builds the page with ConvertTo-KeeperHtmlReport. The file report and
        the live page both start here, so they draw from the same scan.
    .PARAMETER Path
        The folder to map. The default is the home folder.
    .PARAMETER MaxDepth
        The deepest level of the tree; places on the cleanup list are always shown.
    .PARAMETER Top
        The most folders, and the most large files, listed in one folder before the roll-up line.
    .PARAMETER CatalogPath
        The storage catalog that names the cleanup list places.
    .PARAMETER Scan
        A model already returned by Get-KeeperDirectoryScan.
    .PARAMETER Finding
        Cleanup list records already returned by Get-KeeperStorageFinding.
    .PARAMETER Live
        Builds the page for the local live server: it carries the Clean now panel and may call back to its own origin.
    .EXAMPLE
        Get-KeeperHtmlPage -Path $HOME -MaxDepth 3

        Returns Success, the page text in Html and the model it was drawn from.
    .OUTPUTS
        PSCustomObject with Success, Html, Model, Total, GeneratedAt, Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Path = $HOME,

        [ValidateRange(0, 64)]
        [int]$MaxDepth = 3,

        [ValidateRange(1, 100000)]
        [int]$Top = 12,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [pscustomobject]$Scan,

        [pscustomobject[]]$Finding,

        [switch]$Live
    )

    $outcome = {
        param($success, $html, $model, $total, $generated, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Html          = $html
            Model         = $model
            Total         = @($total)
            GeneratedAt   = $generated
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
    $generated = Get-Date
    $modelArgument = @{ Path = $Path; MaxDepth = $MaxDepth; Top = $Top; CatalogPath = $CatalogPath }
    if ($PSBoundParameters.ContainsKey('Scan')) {
        $modelArgument.Scan = $Scan 
    }
    if ($PSBoundParameters.ContainsKey('Finding')) {
        $modelArgument.Finding = $Finding 
    }
    $model = Get-KeeperMapModel @modelArgument
    if (-not $model.Success) {
        Write-Log "HtmlPage has nothing to draw for '$Path': $($model.Reason)" -Severity Warning
        return (& $outcome $false '' $null @() $generated $model.Reason $null $model.ExitCode)
    }
    $total = @(Get-KeeperStorageTotal -Finding @($model.Finding))
    $space = Get-KeeperDriveSpace

    $assetRoot = Join-Path $script:KeeperRoot 'Assets'
    $assets = @{}
    foreach ($name in 'report.css', 'report.js') {
        $file = Join-Path $assetRoot $name
        try {
            Write-Log "Reading report asset '$file'" -Severity Verbose
            $assets[$name] = Get-Content -LiteralPath $file -Raw -ErrorAction Stop
            if ([string]::IsNullOrWhiteSpace($assets[$name])) {
                Write-Log "HtmlPage required asset '$file' is empty" -Severity Error
                return (& $outcome $false '' $model $total $generated 'AssetUnreadable' $null (Get-WindowsErrorCode -HResult 0x8007000D))
            }
            Write-Log "Read report asset '$file'" -Severity Verbose
        }
        catch {
            Write-Log "HtmlPage could not read '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
            return (& $outcome $false '' $model $total $generated 'AssetUnreadable' $_ (Get-WindowsErrorCode -Exception $_))
        }
    }
    $pageStyle = $assets['report.css']
    $pageScript = $assets['report.js']

    $built = ConvertTo-KeeperHtmlReport -Model $model -Total $total -Drive @($space.Drive) -Style $pageStyle -Script $pageScript -GeneratedAt $generated -Live:$Live
    if (-not $built.Success) {
        return (& $outcome $false '' $model $total $generated $built.Reason $null $built.ExitCode)
    }
    return (& $outcome $true $built.Html $model $total $generated '' $null 0)
}
