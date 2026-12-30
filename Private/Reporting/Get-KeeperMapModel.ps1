
function Get-KeeperMapModel {
    <#
    .SYNOPSIS
        Scans a folder once, reads the cleanup list and returns what the console tree and the HTML report both draw.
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
        Runs Get-KeeperDirectoryScan on the folder unless a model is given, runs
        Get-KeeperStorageFinding unless the findings are given, maps every cleanup place to its short
        tag and builds the ordered node list with Get-KeeperMapNode. A cleanup list that cannot be read
        is a warning, not a failure: the tree is still returned, without marks. A scan that stopped
        early is returned with Complete false so the caller can say so.
    .PARAMETER Path
        The folder to map.
    .PARAMETER MaxDepth
        The deepest level listed; 0 lists only the folder's immediate contents.
    .PARAMETER Top
        The most folders, and the most large files, listed in one folder before the roll-up line.
    .PARAMETER CatalogPath
        The storage catalog that names the cleanup list places.
    .PARAMETER Scan
        A model already returned by Get-KeeperDirectoryScan.
    .PARAMETER Finding
        Cleanup list records already returned by Get-KeeperStorageFinding.
    .EXAMPLE
        Get-KeeperMapModel -Path $HOME -MaxDepth 2

        Returns Success, the scan, the findings and the node list for the home folder.
    .OUTPUTS
        PSCustomObject with Success, Scan, Finding, TagByPath, Node, RootIndex, RootPath, RootBytes,
        Reason, ExceptionType, Message, ExitCode.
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

        [pscustomobject[]]$Finding
    )

    $outcome = {
        param($success, $scanModel, $findingList, $tagMap, $nodeList, $index, $rootPath, $rootBytes, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Scan          = $scanModel
            Finding       = @($findingList)
            TagByPath     = $tagMap
            Node          = @($nodeList)
            RootIndex     = $index
            RootPath      = $rootPath
            RootBytes     = $rootBytes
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

    if (-not $PSBoundParameters.ContainsKey('Scan')) {
        $Scan = Get-KeeperDirectoryScan -Path $Path -ProgressActivity 'Mapping folders'
    }
    if (@($Scan.RootIndex).Count -eq 0 -or [int]@($Scan.RootIndex)[0] -lt 0) {
        Write-Log "MapModel found nothing to map: '$Path' is not a folder that exists (reason $($Scan.Reason))" -Severity Warning
        return (& $outcome $false $Scan @() @{} @() -1 '' 0 'RootMissing' $null (Get-WindowsErrorCode -HResult 0x80070002))
    }
    if (-not $Scan.Complete) {
        Write-Log "MapModel scan ended early with reason $($Scan.Reason); the tree shows what was read" -Severity Warning
    }

    if (-not $PSBoundParameters.ContainsKey('Finding')) {
        $found = Get-KeeperStorageFinding -CatalogPath $CatalogPath -CatalogOnly
        if ($found.Success) {
            $Finding = @($found.Finding) 
        }
        else {
            $Finding = @()
            Write-Log "MapModel lists no cleanup marks: $($found.Reason)" -Severity Warning
        }
    }
    $tagByPath = @{}
    foreach ($item in @($Finding)) {
        $tagText = ([string]$item.Group).ToLowerInvariant()
        $placeList = if ($null -ne $item.PathList -and @($item.PathList).Count -gt 0) {
            @($item.PathList) 
        }
        else {
            @($item.Path) 
        }
        foreach ($place in $placeList) {
            $tagByPath[[string]$place] = $tagText 
        }
    }

    $rootIndex = [int]@($Scan.RootIndex)[0]
    $rootPath = [string]$Scan.FolderPath[$rootIndex]
    $rootBytes = [long]$Scan.FolderTotalBytes[$rootIndex]
    $built = Get-KeeperMapNode -Scan $Scan -RootIndex $rootIndex -MaxDepth $MaxDepth -Top $Top -TagByPath $tagByPath
    if (-not $built.Success) {
        Write-Log "MapModel could not list '$rootPath': $($built.Reason)" -Severity Warning
        return (& $outcome $false $Scan $Finding $tagByPath @() $rootIndex $rootPath $rootBytes $built.Reason $null $built.ExitCode)
    }
    return (& $outcome $true $Scan $Finding $tagByPath $built.Node $rootIndex $rootPath $rootBytes '' $null 0)
}
