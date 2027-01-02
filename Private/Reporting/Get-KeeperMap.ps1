
function Get-KeeperMap {
    <#
    .SYNOPSIS
        Prints a folder tree of this machine's storage, largest first, marking the places Groundskeeper can clean.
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
        Adapted from Dowser: Public/Get-DowserMap.ps1 (tree characters, markers, trunk, annotations and
        summary), Public/Measure-DowserDiskUsage.ps1 (the scan) and Private/Format-DowserSize.ps1.
    .DESCRIPTION
        Prints the same tree Get-DowserMap prints: the path down to the mapped folder, then box-drawing
        connectors, a marker per folder and file, folder names ending in the directory separator and
        a bracket after the name with the size, file count or age chosen with -Show. Groundskeeper
        changes the order to largest first at every level, colours the size by its share of the
        mapped folder when the console can show colour, and adds a bracket at the end of each line
        for a place on the cleanup list: [safe to clean] or [investigate]. Those places are always
        listed, however deep. Nothing is left out without a line: a level shows its largest folders and
        folds the rest into one line with their count and size, files below one MiB are folded into
        one "other files" line per folder, and links and folders on other filesystems are listed and
        not followed. Nothing is changed on disk.
    .PARAMETER Path
        The folder to map. The default is the home folder.
    .PARAMETER MaxDepth
        The deepest level listed; 0 lists only the folder's immediate contents. The default is 2, so
        a home folder fits on a screen; folders at or above 1 percent of the total are named at any level shown.
    .PARAMETER Top
        The most folders, and the most large files, listed in one folder before the roll-up line.
    .PARAMETER Show
        What each bracket shows: Size, Count (files) and Modified (age of the newest file).
    .PARAMETER Ascii
        Uses plain ASCII characters instead of box-drawing characters.
    .PARAMETER EmitSummary
        Adds the totals under the tree: folders, files, links, other filesystems, unreadable
        places, total size, the largest folders and the cleanup list totals.
    .PARAMETER NoColor
        Turns colour off. Colour is also off when the output is redirected or NO_COLOR is set.
    .PARAMETER CatalogPath
        The storage catalog that names the cleanup list places.
    .PARAMETER Scan
        A model already returned by Get-KeeperDirectoryScan; the folder is not scanned again.
    .PARAMETER Finding
        Cleanup list records already returned by Get-KeeperStorageFinding; the catalog is not read again.
    .EXAMPLE
        Get-KeeperMap -Path ~ -MaxDepth 2 -EmitSummary

        Maps the home folder two levels down, largest first, with the totals under the tree.
    .OUTPUTS
        System.String, one line per row.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Path = $HOME,

        [Alias('Max')]
        [ValidateRange(0, 64)]
        [int]$MaxDepth = 2,

        [ValidateRange(1, 100000)]
        [int]$Top = 12,

        [ValidateSet('Size', 'Modified', 'Count')]
        [string[]]$Show = @('Size'),

        [switch]$Ascii,
        [switch]$EmitSummary,
        [switch]$NoColor,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [pscustomobject]$Scan,

        [pscustomobject[]]$Finding
    )

    Write-Log "Starting Get-KeeperMap for '$Path' (MaxDepth=$MaxDepth, Top=$Top, Show=$($Show -join ','))" -Severity Info
    $showSize = $Show -contains 'Size'
    $showCount = $Show -contains 'Count'
    $showModified = $Show -contains 'Modified'

    $modelArgument = @{ Path = $Path; MaxDepth = $MaxDepth; Top = $Top; CatalogPath = $CatalogPath }
    if ($null -ne $Scan) {
        $modelArgument.Scan = $Scan 
    }
    if ($null -ne $Finding) {
        $modelArgument.Finding = $Finding 
    }
    $built = Get-KeeperMapModel @modelArgument
    if (-not $built.Success) {
        Write-Log "Get-KeeperMap has nothing to draw for '$Path': $($built.Reason)" -Severity Warning
        return
    }
    $Scan = $built.Scan
    $Finding = @($built.Finding)
    $rootIndex = $built.RootIndex
    $rootPath = $built.RootPath
    $rootBytes = $built.RootBytes

    try {
        if (-not $Ascii) {
            $isUtf8 = ([Console]::OutputEncoding.WebName -eq 'utf-8')
            if (-not $isUtf8) {
                [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) 
            }
        }
    }
    catch {
        Write-Log "ConsoleEncoding could not be set to UTF-8, the tree may show odd characters: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
    }
    if ($Ascii) {
        $branch = '+-'; $last = '\-'; $pipe = '| '; $space = '  '
        $fileChar = '-'; $folderChar = '+'; $linkChar = '>'; $targetChar = '~'
    }
    else {
        $branch = [string][char]0x251C + [char]0x2500
        $last = [string][char]0x2514 + [char]0x2500
        $pipe = [string][char]0x2502 + ' '
        $space = '  '
        $fileChar = [string][char]0x00B7
        $folderChar = [string][char]0x25A0
        $linkChar = [string][char]0x2192
        $targetChar = [string][char]0x21B3
    }
    $separator = [string][System.IO.Path]::DirectorySeparatorChar

    $useColor = -not $NoColor -and -not $env:NO_COLOR
    if ($useColor) {
        try {
            $useColor = (-not [Console]::IsOutputRedirected) -and $Host.UI.SupportsVirtualTerminal 
        }
        catch {
            $useColor = $false
            Write-Log "ColorCheck could not read the console state, colour is off: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
        }
    }
    $esc = [string][char]27
    $paint = {
        param($text, $code)
        if ($useColor -and $code) {
            "$esc[${code}m$text$esc[0m" 
        }
        else {
            $text 
        }
    }
    $sizeCode = {
        param($bytes)
        if ($null -eq $bytes -or $rootBytes -le 0) {
            return '' 
        }
        $share = [double]$bytes / [double]$rootBytes
        if ($share -ge 0.25) {
            '91' 
        }
        elseif ($share -ge 0.10) {
            '93' 
        }
        else {
            '' 
        }
    }
    $nowUtc = [datetime]::UtcNow
    $annotate = {
        param($bytes, $files, $ticks)
        $text = ''
        if ($showSize -and $null -ne $bytes) {
            $text += " [$(Format-KeeperSize -DataValue $bytes)]" 
        }
        if ($showCount -and $null -ne $files) {
            $text += " [$files files]" 
        }
        if ($showModified -and $ticks -gt 0) {
            $age = Format-KeeperAge -Timestamp ([datetime]::new([long]$ticks, [System.DateTimeKind]::Utc)) -Now $nowUtc
            if ($age) {
                $text += " [$age]" 
            }
        }
        $text
    }

    $line = [System.Collections.Generic.List[string]]::new()
    $segment = @()
    if ($rootPath -match '^(\\\\|//)([^\\/]+)[\\/]+([^\\/]+)[\\/]*(.*)') {
        $segment += $Matches[2]; $segment += $Matches[3]
        if ($Matches[4]) {
            $segment += $Matches[4] -split '[\\/]' 
        }
    }
    elseif ($rootPath -match '^([a-zA-Z]:)[\\/]*(.*)') {
        $segment += $Matches[1]
        if ($Matches[2]) {
            $segment += $Matches[2] -split '[\\/]' 
        }
    }
    else {
        $segment += $rootPath -split '[\\/]'
    }
    $segment = @($segment | Where-Object { $_ -ne '' })
    $trunkIndent = ''
    for ($i = 0; $i -lt $segment.Count; $i++) {
        $slash = if ($i -lt $segment.Count - 1) {
            $separator 
        }
        else {
            '' 
        }
        $rootNote = ''
        if ($i -eq $segment.Count - 1) {
            $rootNote = & $annotate $rootBytes $Scan.FolderTotalFiles[$rootIndex] $Scan.FolderNewestTicks[$rootIndex]
        }
        $line.Add("$trunkIndent$last $folderChar $($segment[$i])$slash$rootNote")
        $trunkIndent += '    '
    }

    $prefixAt = @{ 0 = $trunkIndent }
    $tagged = 0
    foreach ($node in $built.Node) {
        $prefix = [string]$prefixAt[$node.Depth]
        $connector = if ($node.IsLast) {
            $last 
        }
        else {
            $branch 
        }
        $prefixAt[$node.Depth + 1] = $prefix + $(if ($node.IsLast) {
                $space 
            }
            else {
                $pipe 
            })
        $note = ''
        $marker = $folderChar
        $name = $node.Name
        switch ($node.Kind) {
            'Folder' {
                $name = "$($node.Name)$separator"; $note = & $annotate $node.Bytes $node.Files $node.NewestTicks 
            }
            'Boundary' {
                $name = "$($node.Name)$separator"; $note = ' [other filesystem, not entered]' 
            }
            'FolderRollup' {
                $note = & $annotate $node.Bytes $node.Files 0 
            }
            'File' {
                $marker = $fileChar; $note = & $annotate $node.Bytes $null 0 
            }
            'FileRollup' {
                $marker = $fileChar; $note = & $annotate $node.Bytes $null 0 
            }
            'Link' {
                $marker = $linkChar; $note = ' [link, not followed]' 
            }
            'LinkRollup' {
                $marker = $linkChar 
            }
        }
        $text = & $paint "$name$note" (& $sizeCode $node.Bytes)
        $mark = ''
        if ($node.Tag) {
            $tagged++
            $markCode = if ($node.Tag -eq 'safe to clean') {
                '32' 
            }
            else {
                '36' 
            }
            $mark = ' ' + (& $paint "[$($node.Tag)]" $markCode)
        }
        $line.Add("$prefix$connector $marker $text$mark")
        if ($node.Kind -eq 'Link') {
            $target = ''
            try {
                Write-Log "Reading link target '$($node.Path)'" -Severity Verbose
                $target = [string]@((Get-Item -LiteralPath $node.Path -Force -ErrorAction Stop).Target)[0]
                Write-Log "Read link target '$($node.Path)'" -Severity Verbose
            }
            catch {
                Write-Log "LinkTarget could not read '$($node.Path)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
            if ($target) {
                $line.Add("$($prefixAt[$node.Depth + 1]) $targetChar $target") 
            }
        }
    }

    if ($EmitSummary) {
        $line.Add('Summary:')
        $line.Add("  Scan: MaxDepth=$MaxDepth, Top=$Top, other filesystems and links are listed, not followed")
        if (-not $Scan.Complete) {
            $line.Add("  Scan stopped early: $($Scan.Reason); the totals cover what was read") 
        }
        $line.Add("  Folders: $($Scan.DirectoryCount)")
        $line.Add("  Files: $($Scan.TotalFiles)")
        if ($Scan.LinkCount -gt 0) {
            $line.Add("  Symlinks: $($Scan.LinkCount) (not followed)") 
        }
        if ($Scan.BoundaryCount -gt 0) {
            $line.Add("  Other filesystems: $($Scan.BoundaryCount) (not entered)") 
        }
        if ($Scan.UnreadableCount -gt 0) {
            $line.Add("  Skipped: $($Scan.UnreadableCount) place(s) could not be read")
            foreach ($skipped in @($Scan.Unreadable | Select-Object -First 5)) {
                $line.Add("    $($skipped.Path) ($($skipped.ExceptionType))") 
            }
        }
        $line.Add("  Total size: $(Format-KeeperSize -DataValue $rootBytes)")
        $line.Add("  Scanned in: $($Scan.Seconds) s")
        $line.Add('  Largest folders:')
        foreach ($big in @($built.Node | Where-Object { $_.Kind -eq 'Folder' -and $_.Depth -eq 0 } | Select-Object -First 10)) {
            $line.Add(('    {0,9}  {1}' -f (Format-KeeperSize -DataValue $big.Bytes), $big.Name))
        }
        $total = @(Get-KeeperStorageTotal -Finding @($Finding))
        foreach ($row in $total) {
            $line.Add(('  {0}: {1} in {2} place(s), {3} ready to clean' -f $row.Group, (Format-KeeperSize -DataValue $row.SizeBytes), $row.PlaceCount, (Format-KeeperSize -DataValue $row.ReadyBytes)))
        }
    }

    $line.ToArray()
    Write-Log "Get-KeeperMap completed for '$rootPath': $($line.Count) line(s), $($Scan.DirectoryCount) folder(s), $($Scan.TotalFiles) file(s), $(Format-KeeperSize -DataValue $rootBytes), $tagged cleanup place(s) marked" -Severity Success
}
