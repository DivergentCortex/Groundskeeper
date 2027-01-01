
function Get-KeeperChosenPath {
    <#
    .SYNOPSIS
        Checks and measures files and folders the user named for deletion.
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
        The user decides what goes, so the cleanup groups play no part here. Each path is taken
        literally, links above it are resolved to the real folder, and a link named directly is
        only ever removed as a link. Three things are refused because they reach past the path
        that was named: a whole drive, the home folder or a folder that holds it, and a folder
        with another drive mounted inside it. A path a running program has open is marked In use.
        Nothing is deleted.
    .PARAMETER Path
        The files or folders, taken literally. Wildcards are not expanded.
    .PARAMETER Id
        Id for the records. The real path is used when it is not given.
    .PARAMETER Name
        Name for the records. The last two parts of the path are used when it is not given.
    .PARAMETER Group
        Group shown for the records.
    .PARAMETER KeepFolder
        Only the contents of a folder will go, so a mounted folder such as /tmp is accepted.
    .EXAMPLE
        Get-KeeperChosenPath -Path '/data/vm/disk.vmdk'

        Returns one record with the size and whether it can be deleted now.
    .OUTPUTS
        PSCustomObject, one per path, typed Groundskeeper.ChosenPath and Groundskeeper.StorageRow.
        Status is Ready, In use, Not checked, Not found or Refused, and Reason says why.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path,

        [string]$Id = '',

        [string]$Name = '',

        [string]$Group = 'Chosen',

        [switch]$KeepFolder
    )

    $separator = [System.IO.Path]::DirectorySeparatorChar
    $trim = [char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $comparison = if ($IsLinux) { [System.StringComparison]::Ordinal } else { [System.StringComparison]::OrdinalIgnoreCase }
    $maximumLinkDepth = 40
    # only the folders above are resolved, the last part stays as named so a link is never followed
    $resolveAbove = {
        param($full)
        for ($pass = 0; $pass -lt $maximumLinkDepth; $pass++) {
            $linked = $null
            $above = [System.IO.Path]::GetDirectoryName($full)
            while ($above -and -not $linked) {
                $item = Get-Item -LiteralPath $above -Force -ErrorAction SilentlyContinue
                if ($item -and $item.LinkType -and $item.Target) { $linked = $item }
                else { $above = [System.IO.Path]::GetDirectoryName($above) }
            }
            if (-not $linked) { break }
            $target = [string]@($linked.Target)[0]
            if (-not [System.IO.Path]::IsPathRooted($target)) {
                $target = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($above), $target)
            }
            $full = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($target, $full.Substring($above.Length).TrimStart($trim)))
        }
        $full
    }

    $realHome = [System.IO.Path]::GetDirectoryName((& $resolveAbove ([System.IO.Path]::Combine([System.IO.Path]::GetFullPath($HOME), 'x'))))
    $mount = @(Get-KeeperMountPoint)
    $target = [System.Collections.Generic.List[object]]::new()
    foreach ($text in $Path) {
        $entry = [pscustomobject]@{ Named = $text; Real = ''; IsFolder = $false; IsLink = $false; Status = ''; Reason = ''; Bytes = [long]0; Length = [long]0; Files = [long]0; Newest = [long]0 }
        $target.Add($entry)
        try {
            Write-Log "Resolving the named path '$text'" -Severity Verbose
            $full = [System.IO.Path]::GetFullPath($PSCmdlet.GetUnresolvedProviderPathFromPSPath($text))
            $entry.Real = & $resolveAbove $full
            Write-Log "Resolved '$text' to '$($entry.Real)'" -Severity Verbose
        }
        catch {
            $entry.Status = 'Not found'
            $entry.Reason = "it is not a usable path: $($_.Exception.Message)"
            Write-Log "Resolving '$text' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            continue
        }
        $root = [System.IO.Path]::GetPathRoot($entry.Real)
        if ($entry.Real.Length -gt $root.Length) { $entry.Real = $entry.Real.TrimEnd($trim) }
        try {
            Write-Log "Reading the attributes of '$($entry.Real)'" -Severity Verbose
            $attribute = [System.IO.File]::GetAttributes($entry.Real)
            $entry.IsLink = ($attribute -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
            $entry.IsFolder = ($attribute -band [System.IO.FileAttributes]::Directory) -ne 0
            Write-Log "Read the attributes of '$($entry.Real)': $attribute" -Severity Verbose
        }
        catch {
            $entry.Status = 'Not found'
            $entry.Reason = $_.Exception.Message
            Write-Log "Reading the attributes of '$($entry.Real)' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            continue
        }
        if ($entry.IsLink) { continue }

        $prefix = $entry.Real.TrimEnd($trim) + $separator
        $mountInside = @($mount | Where-Object { $_.StartsWith($prefix, $comparison) })
        if (($realHome.TrimEnd($trim) + $separator).StartsWith($prefix, $comparison)) {
            $entry.Status = 'Refused'
            $entry.Reason = 'it is the home folder or holds it'
        }
        elseif (-not $KeepFolder -and ($entry.Real -eq $root -or @($mount | Where-Object { $_.Equals($entry.Real, $comparison) }).Count -gt 0)) {
            $entry.Status = 'Refused'
            $entry.Reason = 'it is a whole drive, name the folders on it instead'
        }
        elseif ($entry.IsFolder -and $mountInside.Count -gt 0) {
            $entry.Status = 'Refused'
            $entry.Reason = "another drive is mounted inside it at '$($mountInside[0])'"
        }
        elseif ($entry.IsFolder -and $IsLinux -and $mount.Count -eq 0) {
            $entry.Status = 'Refused'
            $entry.Reason = 'the mount table could not be read, so another drive could be mounted inside it'
        }
        if ($entry.Status) { continue }

        if ($entry.IsFolder) {
            $scan = Get-KeeperDirectoryScan -Path $entry.Real -ProgressActivity "Measuring $($entry.Real)"
            if ($scan.Success) {
                $entry.Bytes = [long]$scan.FolderTotalBytes[0]
                $entry.Length = [long]$scan.FolderTotalLength[0]
                $entry.Files = [long]$scan.FolderTotalFiles[0]
                $entry.Newest = [long]$scan.FolderNewestTicks[0]
            }
            else {
                $entry.Status = 'Not checked'
                $entry.Reason = "it could not be measured ($($scan.Reason))"
            }
        }
        else {
            $file = [System.IO.FileInfo]::new($entry.Real)
            $entry.Files = 1
            $entry.Length = $file.Length
            $entry.Newest = $file.LastWriteTimeUtc.Ticks
            $entry.Bytes = if ((Initialize-KeeperDiskNative).Success) { [KeeperDiskNative]::Allocated($entry.Real, $file.Length, [long[]]::new(3)) } else { $file.Length }
        }
    }

    $checked = @($target | Where-Object { -not $_.Status -and -not $_.IsLink })
    if ($checked.Count -gt 0) {
        $holder = Get-KeeperActiveProcessPath -RootPrefix @($checked | ForEach-Object { $_.Real })
        foreach ($entry in $checked) {
            if (-not $holder.Success) {
                $entry.Status = 'Not checked'
                $entry.Reason = 'the running programs could not be read'
            }
            elseif (@($holder.Paths | Where-Object { $_.IndexOf($entry.Real, $comparison) -ge 0 }).Count -gt 0) {
                $entry.Status = 'In use'
                $entry.Reason = 'a running program has it open'
            }
        }
    }

    $now = [datetime]::UtcNow
    foreach ($entry in $target) {
        $status = if ($entry.Status) { $entry.Status } else { 'Ready' }
        $shown = if ($entry.Real) { $entry.Real } else { $entry.Named }
        $written = if ($entry.Newest -gt 0) { [datetime]::new($entry.Newest, [System.DateTimeKind]::Utc) } else { $null }
        $kind = if ($entry.IsLink) { 'Link' } elseif ($entry.IsFolder) { 'Folder' } else { 'File' }
        $record = [pscustomobject]@{
            RecordType  = 'StorageFinding'
            Group       = $Group
            Id          = if ($Id) { $Id } else { $shown }
            Name        = if ($Name) { $Name } else { @($shown.Trim($trim).Split($trim) | Select-Object -Last 2) -join '/' }
            Kind        = $kind
            Why         = if ($entry.Reason) { "$($shown): $($entry.Reason)" } else { $shown }
            What        = $shown
            IfGone      = 'Deleted for good'
            SizeBytes   = $entry.Bytes
            LengthBytes = $entry.Length
            FileCount   = $entry.Files
            LastUsed    = if ($written) { $written.ToLocalTime() } else { $null }
            AgeDays     = if ($written -and $written -le $now) { [int][math]::Floor(($now - $written).TotalDays) } else { $null }
            Status      = $status
            Reason      = $entry.Reason
            InUse       = $status -eq 'In use'
            CanClean    = $status -eq 'Ready'
            KeepFolder  = [bool]$KeepFolder
            Path        = $shown
            PathList    = @($shown)
        }
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.ChosenPath')
        $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
        Write-Log "Named path '$shown' ($kind): $($entry.Bytes) byte(s) in $($entry.Files) file(s), status $status $($entry.Reason)" -Severity Info
        $record
    }
}
