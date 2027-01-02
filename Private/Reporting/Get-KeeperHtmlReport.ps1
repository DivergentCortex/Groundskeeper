
function Get-KeeperHtmlReport {
    <#
    .SYNOPSIS
        Scans a folder, builds the HTML storage report and writes it to a file.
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
        Checks the file name first, then builds the page with Get-KeeperHtmlPage and writes it as UTF-8
        without a byte order mark. The file name must end in .html or .htm, so the report can never
        replace some other kind of file. The parent folder is created when it is missing. Without
        -OutFile the report goes to a time-stamped file in the ReportFolder named in Config/Settings.psd1
        (reports inside the Groundskeeper folder by default).
    .PARAMETER Path
        The folder to map. The default is the home folder.
    .PARAMETER MaxDepth
        The deepest level of the tree; places on the cleanup list are always shown.
    .PARAMETER Top
        The most folders, and the most large files, listed in one folder before the roll-up line.
    .PARAMETER OutFile
        The report file to write.
    .PARAMETER CatalogPath
        The storage catalog that names the cleanup list places.
    .PARAMETER Scan
        A model already returned by Get-KeeperDirectoryScan.
    .PARAMETER Finding
        Cleanup list records already returned by Get-KeeperStorageFinding.
    .PARAMETER SettingsPath
        The settings file that names the default report folder.
    .EXAMPLE
        Get-KeeperHtmlReport -Path $HOME -MaxDepth 3 -OutFile ~/keeper.html

        Writes the report and returns Success and the report record.
    .OUTPUTS
        PSCustomObject with Success, Report, Reason, ExceptionType, Message, ExitCode. Report has
        Path, SizeBytes, RootPath, RootBytes, Folders, Files, CleanupPlaces, ReadyBytes, Complete,
        GeneratedAt.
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

        [string]$OutFile,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [pscustomobject]$Scan,

        [pscustomobject[]]$Finding,

        [ValidateNotNullOrEmpty()]
        [string]$SettingsPath
    )

    $outcome = {
        param($success, $report, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Report        = $report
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
    if ([string]::IsNullOrWhiteSpace($OutFile)) {
        $settingArgument = @{}
        if ($PSBoundParameters.ContainsKey('SettingsPath')) {
            $settingArgument.SettingsPath = $SettingsPath 
        }
        $folderName = [string](Get-KeeperSetting @settingArgument).Setting.ReportFolder
        if ($folderName -eq '~' -or $folderName -like '~/*' -or $folderName -like '~\*') {
            $folderName = Join-Path $HOME $folderName.Substring(1).TrimStart('/', '\')
        }
        $reportFolder = if ([System.IO.Path]::IsPathRooted($folderName)) {
            $folderName 
        }
        else {
            Join-Path $script:KeeperRoot $folderName 
        }
        $OutFile = Join-Path $reportFolder ('Groundskeeper-{0}.html' -f (Get-Date).ToString('yyyyMMdd-HHmmss'))
    }
    $full = $OutFile
    try {
        Write-Log "Resolving the report path '$OutFile'" -Severity Verbose
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
        Write-Log "Resolved the report path to '$full'" -Severity Verbose
    }
    catch {
        Write-Log "HtmlReport could not resolve '$OutFile': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false $null 'OutFileUnresolved' $_ (Get-WindowsErrorCode -Exception $_))
    }
    if ([System.IO.Path]::GetExtension($full) -notin '.html', '.htm') {
        Write-Log "HtmlReport refused '$full': the report file name must end in .html or .htm" -Severity Error
        return (& $outcome $false $null 'OutFileNotHtml' $null (Get-WindowsErrorCode -HResult 0x80070057))
    }
    $boundary = Test-KeeperTestBoundary -Path $full
    if (-not $boundary.Allowed) {
        Write-Log "HtmlReport refused '$full': a test run may only write under its TestDrive" -Severity Error
        return (& $outcome $false $null 'TestBoundary' $null (Get-WindowsErrorCode -HResult 0x80070005))
    }

    $pageArgument = @{ Path = $Path; MaxDepth = $MaxDepth; Top = $Top; CatalogPath = $CatalogPath }
    if ($PSBoundParameters.ContainsKey('Scan')) {
        $pageArgument.Scan = $Scan 
    }
    if ($PSBoundParameters.ContainsKey('Finding')) {
        $pageArgument.Finding = $Finding 
    }
    $page = Get-KeeperHtmlPage @pageArgument
    if (-not $page.Success) {
        return (& $outcome $false $null $page.Reason $null $page.ExitCode)
    }
    $model = $page.Model

    $folder = [System.IO.Path]::GetDirectoryName($full)
    try {
        Write-Log "Preparing report directory '$folder'" -Severity Info
        $directory = [System.IO.Directory]::CreateDirectory($folder)
        Write-Log "Report directory ready at '$($directory.FullName)'" -Severity Success
    }
    catch {
        Write-Log "HtmlReport could not prepare '$folder': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false $null 'WriteFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    $encoding = [System.Text.UTF8Encoding]::new($false)
    try {
        Write-Log "Writing HTML report '$full'" -Severity Info
        [System.IO.File]::WriteAllText($full, $page.Html, $encoding)
        Write-Log "Closed HTML report '$full' for verification" -Severity Verbose
    }
    catch {
        Write-Log "HtmlReport write failed on '$full': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false $null 'WriteFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    try {
        Write-Log "Reading HTML report size for '$full'" -Severity Verbose
        $size = ([System.IO.FileInfo]::new($full)).Length
        Write-Log "Read $size bytes of report length for '$full'" -Severity Verbose
    }
    catch {
        Write-Log "HtmlReport could not verify '$full': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false $null 'WriteFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }
    if ($size -ne $encoding.GetByteCount($page.Html)) {
        Write-Log "HtmlReport size mismatch for '$full': found $size bytes" -Severity Error
        return (& $outcome $false $null 'WriteFailed' $null (Get-WindowsErrorCode -HResult 0x8007000D))
    }

    $ready = [long]0
    foreach ($row in $page.Total) {
        $ready += [long]$row.ReadyBytes 
    }
    $report = [pscustomobject]@{
        RecordType    = 'HtmlReport'
        Path          = $full
        SizeBytes     = $size
        RootPath      = $model.RootPath
        RootBytes     = [long]$model.RootBytes
        Folders       = [long]$model.Scan.DirectoryCount
        Files         = [long]$model.Scan.TotalFiles
        CleanupPlaces = @($model.Finding).Count
        ReadyBytes    = $ready
        Complete      = [bool]$model.Scan.Complete
        GeneratedAt   = $page.GeneratedAt
    }
    $report.PSObject.TypeNames.Insert(0, 'Groundskeeper.HtmlReport')
    Write-Log "HtmlReport wrote '$full' ($size bytes) for '$($model.RootPath)': $($report.Folders) folder(s), $($report.CleanupPlaces) cleanup place(s)" -Severity Success
    return (& $outcome $true $report '' $null 0)
}
