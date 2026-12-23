

function Get-KeeperStorageFinding {
    <#
    .SYNOPSIS
        Measures the places in the storage catalog and judges which are safe to clean.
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
        Reads the catalog, keeps the entries for this operating system, expands each path, drops
        paths that do not exist, are links, or (for a removable entry) are the home folder, a drive
        root or a folder that holds the home folder. Every remaining folder is sized in one scan on
        the shared pool. Each removable entry is then checked against the running processes; an
        entry a process holds a file in is In use, and when the process list cannot be read the
        entry is Not checked, so it is never offered for removal. Entries in the Investigate group
        are only measured. Empty folders are left out. The records come largest first inside each
        group, Investigate before Safe to clean.
    .PARAMETER CatalogPath
        The catalog file.
    .PARAMETER ItemId
        Limits the result to these catalog ids.
    .EXAMPLE
        Get-KeeperStorageFinding

        Returns Success and the findings for this machine.
    .OUTPUTS
        PSCustomObject with Success, Finding, Rejected, Reason, ScanSeconds, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [string[]]$ItemId = @()
    )

    $outcome = {
        param($success, $finding, $rejected, $reason, $seconds, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Finding       = @($finding)
            Rejected      = @($rejected)
            Reason        = $reason
            ScanSeconds   = $seconds
            ExceptionType = if ($exception) { $exception.Exception.GetType().Name } else { $null }
            Message       = if ($exception) { $exception.Exception.Message } else { $reason }
            ExitCode      = $code
        }
    }
    $separator = [System.IO.Path]::DirectorySeparatorChar
    $groupText = @{ Safe = 'Safe to clean'; Investigate = 'Investigate' }
    $platform = if ($IsLinux) { 'Linux' } elseif ($IsWindows) { 'Windows' } else { 'Other' }

    Write-Log "StorageFinding starting from '$CatalogPath' for $platform" -Severity Info
    $data = $null
    if (-not (Test-Path -LiteralPath $CatalogPath -PathType Leaf)) {
        Write-Log "CatalogRead found no catalog at '$CatalogPath'" -Severity Error
        return (& $outcome $false @() @() 'CatalogMissing' 0 $null (Get-WindowsErrorCode -HResult 0x80070002))
    }
    try {
        Write-Log "Attempting CatalogRead on '$CatalogPath'" -Severity Verbose
        $data = Import-PowerShellDataFile -LiteralPath $CatalogPath -ErrorAction Stop
    }
    catch {
        Write-Log "CatalogRead failed on '$CatalogPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false @() @() 'CatalogUnreadable' 0 $_ (Get-WindowsErrorCode -Exception $_))
    }
    if ($null -eq $data -or -not $data.ContainsKey('Items')) {
        Write-Log "CatalogRead found no Items entry in '$CatalogPath'" -Severity Error
        return (& $outcome $false @() @() 'NoItems' 0 $null (Get-WindowsErrorCode -HResult 0x8007000D))
    }

    $homeFull = [System.IO.Path]::GetFullPath($HOME).TrimEnd([char[]]@('/', '\'))
    $entry = [System.Collections.Generic.List[object]]::new()
    $rejected = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($item in @($data.Items)) {
        $id = [string]$item.Id
        $problem = $null
        if ($id -notmatch '^[A-Za-z0-9]+$') { $problem = 'Id must be letters and digits' }
        elseif (-not $seen.Add($id)) { $problem = 'Id is used twice' }
        elseif ([string]::IsNullOrWhiteSpace([string]$item.Name)) { $problem = 'Name is missing' }
        elseif ($item.Group -notin @('Safe', 'Investigate')) { $problem = 'Group must be Safe or Investigate' }
        elseif ($item.Mode -notin @('Contents', 'None')) { $problem = 'Mode must be Contents or None' }
        elseif ($item.Group -eq 'Investigate' -and $item.Mode -ne 'None') { $problem = 'an Investigate entry must have Mode None' }
        elseif ($item.Platform -notin @('Linux', 'Windows', 'Any')) { $problem = 'Platform must be Linux, Windows or Any' }
        elseif (@($item.Path | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -eq 0) { $problem = 'Path is missing' }
        if ($problem) {
            $rejected.Add($id)
            Write-Log "CatalogRead rejected entry '$id' in '$CatalogPath': $problem" -Severity Warning
            continue
        }
        if ($item.Platform -ne 'Any' -and $item.Platform -ne $platform) { continue }
        if (@($ItemId).Count -gt 0 -and $ItemId -notcontains $id) { continue }

        $folders = [System.Collections.Generic.List[string]]::new()
        foreach ($text in @($item.Path)) {
            try {
                $expanded = [System.Environment]::ExpandEnvironmentVariables([string]$text)
                if ($expanded -eq '~' -or $expanded -like '~/*' -or $expanded -like '~\*') {
                    $expanded = Join-Path $HOME $expanded.Substring(1).TrimStart('/', '\')
                }
                if ($expanded.Contains('%')) {
                    Write-Log "CatalogRead left out '$text' of '$id': it names an environment variable that is not set" -Severity Verbose
                    continue
                }
                $full = [System.IO.Path]::GetFullPath($expanded)
                $trimmed = $full.TrimEnd([char[]]@('/', '\'))
                $full = if ($trimmed.Length -eq 0 -or $trimmed.EndsWith(':')) { $full } else { $trimmed }
                if ($item.Group -eq 'Safe') {
                    $isRoot = [System.IO.Path]::GetPathRoot($full).TrimEnd([char[]]@('/', '\')) -eq $full.TrimEnd([char[]]@('/', '\'))
                    $holdsHome = ($homeFull + $separator).StartsWith($full.TrimEnd([char[]]@('/', '\')) + $separator, [System.StringComparison]::OrdinalIgnoreCase)
                    if ($isRoot -or $holdsHome) {
                        Write-Log "CatalogRead refused '$full' of '$id': a removable entry may not be a drive root, the home folder or a folder that holds it" -Severity Warning
                        continue
                    }
                }
                if (-not [System.IO.Directory]::Exists($full)) { continue }
                if ([System.IO.DirectoryInfo]::new($full).Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                    Write-Log "CatalogRead left out '$full' of '$id': it is a link" -Severity Verbose
                    continue
                }
                if (-not $folders.Contains($full)) { $folders.Add($full) }
            }
            catch {
                Write-Log "CatalogRead failed on path '$text' of '$id': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
        }
        if ($folders.Count -gt 0) {
            $entry.Add([pscustomobject]@{ Id = $id; Name = [string]$item.Name; Group = [string]$groupText[[string]$item.Group]; Mode = [string]$item.Mode; What = [string]$item.What; IfGone = [string]$item.IfGone; Folder = $folders.ToArray() })
        }
    }
    if ($entry.Count -eq 0) {
        Write-Log "StorageFinding completed: none of the catalog entries for $platform exist on this machine, $($rejected.Count) entry(ies) rejected" -Severity Success
        return (& $outcome ($rejected.Count -eq 0) @() $rejected.ToArray() $(if ($rejected.Count -gt 0) { 'EntryRejected' } else { $null }) 0 $null $(if ($rejected.Count -gt 0) { Get-WindowsErrorCode -HResult 0x8007000D } else { 0 }))
    }

    $allFolder = @($entry | ForEach-Object { $_.Folder })
    $scan = Get-KeeperDirectoryScan -Path $allFolder -Levels 4 -ProgressActivity 'Measuring known cleanup places'
    if (-not $scan.Success) {
        Write-Log "StorageFinding cannot size the catalog places: scan ended with $($scan.Reason)" -Severity Warning
        return (& $outcome $false @() $rejected.ToArray() "ScanIncomplete:$($scan.Reason)" $scan.Seconds $null (Get-WindowsErrorCode -HResult 0x8007001F))
    }
    $at = @{}
    for ($i = 0; $i -lt $scan.RootPath.Count; $i++) { $at[$scan.RootPath[$i]] = $scan.RootIndex[$i] }

    $held = @()
    $holdKnown = $true
    $removable = @($entry | Where-Object { $_.Group -eq $groupText['Safe'] -and $_.Mode -eq 'Contents' })
    if ($removable.Count -gt 0) {
        $holders = Get-KeeperActiveProcessPath -RootPrefix @($removable | ForEach-Object { $_.Folder })
        if ($holders.Success) { $held = @($holders.Paths) } else { $holdKnown = $false }
    }

    $finding = [System.Collections.Generic.List[object]]::new()
    $reference = [datetime]::UtcNow
    foreach ($item in $entry) {
        $bytes = [long]0
        $files = [long]0
        $newest = [long]0
        foreach ($folder in $item.Folder) {
            $position = $at[$folder]
            if ($null -ne $position -and $position -ge 0) {
                $bytes += $scan.FolderTotalBytes[$position]
                $files += $scan.FolderTotalFiles[$position]
                if ($scan.FolderNewestTicks[$position] -gt $newest) { $newest = $scan.FolderNewestTicks[$position] }
            }
        }
        if ($files -eq 0) { continue }
        $newestDate = if ($newest -gt 0) { [datetime]::new($newest, [System.DateTimeKind]::Utc).ToLocalTime() } else { $null }
        $ageDays = if ($newest -gt 0) { [int][math]::Floor(($reference - [datetime]::new($newest, [System.DateTimeKind]::Utc)).TotalDays) } else { $null }
        $inUse = $false
        $status = 'Investigate'
        if ($item.Group -eq $groupText['Safe'] -and $item.Mode -eq 'Contents') {
            if (-not $holdKnown) { $inUse = $true; $status = 'Not checked' }
            else {
                $inUse = @($held | Where-Object { $text = $_; @($item.Folder | Where-Object { $text.IndexOf($_, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count -gt 0 }).Count -gt 0
                $status = if ($inUse) { 'In use' } else { 'Ready' }
            }
        }
        $record = [pscustomobject]@{
            RecordType     = 'StorageFinding'
            Group          = $item.Group
            Id             = $item.Id
            Name           = $item.Name
            What           = $item.What
            IfGone         = $item.IfGone
            SizeBytes      = $bytes
            FileCount      = $files
            LastUsed       = $newestDate
            AgeDays        = $ageDays
            Status         = $status
            InUse          = $inUse
            CanClean       = ($item.Group -eq $groupText['Safe'] -and $item.Mode -eq 'Contents' -and -not $inUse)
            Path           = ($item.Folder -join '; ')
            PathList       = $item.Folder
        }
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageFinding')
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        $finding.Add($record)
        Write-Log "StorageFinding '$($item.Id)' $($item.Group): $bytes bytes in $files file(s), status $status" -Severity Verbose
    }
    $ordered = @($finding | Sort-Object @{ Expression = { if ($_.Group -eq $groupText['Investigate']) { 0 } else { 1 } } }, @{ Expression = 'SizeBytes'; Descending = $true })
    $safeBytes = [long]0
    foreach ($row in $ordered) { if ($row.CanClean) { $safeBytes += $row.SizeBytes } }
    Write-Log "StorageFinding completed: $($ordered.Count) place(s) with data, $safeBytes byte(s) ready to clean, $($rejected.Count) entry(ies) rejected, scan $($scan.Seconds) s" -Severity Success
    return (& $outcome ($rejected.Count -eq 0) $ordered $rejected.ToArray() $(if ($rejected.Count -gt 0) { 'EntryRejected' } else { $null }) $scan.Seconds $null $(if ($rejected.Count -gt 0) { Get-WindowsErrorCode -HResult 0x8007000D } else { 0 }))
}
